//! PNGs for the tree, skill icons and tooltip backgrounds. PoB ships them as
//! zstd-compressed DDS texture arrays, one picture per array layer.

use std::collections::HashMap;
use std::io::Read;
use std::path::Path;
use std::sync::{Arc, Mutex, MutexGuard, OnceLock, PoisonError};
use wraeforge_core::dds::{Header, HEADER_BYTES as DDS_HEADER_BYTES};

const DXGI_R8G8B8A8_UNORM: u32 = 28;
const DXGI_BC1_UNORM: u32 = 71;
const DXGI_BC7_UNORM: u32 = 98;
const DXGI_BC7_UNORM_SRGB: u32 = 99;

type Png = Arc<Vec<u8>>;

#[derive(Debug, PartialEq)]
pub enum IconError {
    /// PoB ships no such picture: an unknown atlas, or a layer past its end.
    NotFound,
    /// PoB's atlas is there but could not be read or decoded.
    Broken(String),
}

impl<E: std::fmt::Display> From<E> for IconError {
    fn from(err: E) -> Self {
        IconError::Broken(err.to_string())
    }
}

fn broken(what: &str) -> IconError {
    IconError::Broken(what.to_owned())
}

/// A cache stays usable after a panic elsewhere: it only ever holds finished pictures.
fn lock<T>(cache: &Mutex<T>) -> MutexGuard<'_, T> {
    cache.lock().unwrap_or_else(PoisonError::into_inner)
}

struct Atlas {
    header: Header,
    format: u32,
    mips: usize,
    pixels: Vec<u8>,
}

/// The picture at `layer` (counted from 1, as PoB's `SkillAssets.lua` counts) of `atlas`, a
/// `gem-icons_*.dds.zst` or `gem-backgrounds_*.dds.zst` file in PoB's `Data/Skills`, as PNG.
pub fn png(pob_src: &Path, atlas: &str, layer: usize) -> Result<Vec<u8>, IconError> {
    static PNGS: OnceLock<Mutex<HashMap<(String, usize), Png>>> = OnceLock::new();
    let key = (atlas.to_owned(), layer);
    let pngs = PNGS.get_or_init(Default::default);
    if let Some(png) = lock(pngs).get(&key) {
        return Ok(png.as_ref().clone());
    }
    let index = layer.checked_sub(1).ok_or(IconError::NotFound)?;
    let (rgba, width, height) = if atlas.starts_with("gem-backgrounds_") && known(atlas) {
        background_layer(pob_src, atlas, index)?
    } else {
        let atlas = load(pob_src, atlas)?;
        (atlas.layer_rgba(index)?, atlas.header.width, atlas.header.height)
    };
    let png = encode_png(&rgba, width, height)?;
    lock(pngs).insert(key, Arc::new(png.clone()));
    Ok(png)
}

fn load(pob_src: &Path, name: &str) -> Result<Arc<Atlas>, IconError> {
    static ATLASES: OnceLock<Mutex<HashMap<String, Arc<Atlas>>>> = OnceLock::new();
    let atlases = ATLASES.get_or_init(Default::default);
    if let Some(atlas) = lock(atlases).get(name) {
        return Ok(atlas.clone());
    }
    if !name.starts_with("gem-icons_") || !known(name) {
        return Err(IconError::NotFound);
    }
    let compressed = read_atlas(pob_src, name)?;
    let atlas = Arc::new(parse_dds(&zstd::decode_all(compressed.as_slice())?)?);
    lock(atlases).insert(name.to_owned(), atlas.clone());
    Ok(atlas)
}

fn read_atlas(pob_src: &Path, name: &str) -> Result<Vec<u8>, IconError> {
    std::fs::read(pob_src.join("Data").join("Skills").join(name)).map_err(|err| match err.kind() {
        std::io::ErrorKind::NotFound => IconError::NotFound,
        _ => err.into(),
    })
}

fn known(name: &str) -> bool {
    name.ends_with(".dds.zst") && name.chars().all(|c| c.is_ascii_alphanumeric() || "._-".contains(c))
}

/// One layer of a background atlas. Unpacked, those atlases are about a hundred megabytes each, so
/// this streams past the layers before it instead of keeping the atlas.
fn background_layer(pob_src: &Path, name: &str, layer: usize) -> Result<(Vec<u8>, usize, usize), IconError> {
    let file = std::fs::File::open(pob_src.join("Data").join("Skills").join(name)).map_err(|err| match err.kind() {
        std::io::ErrorKind::NotFound => IconError::NotFound,
        _ => err.into(),
    })?;
    let mut stream = zstd::stream::read::Decoder::new(file)?;
    let mut header = vec![0u8; DDS_HEADER_BYTES];
    stream.read_exact(&mut header)?;
    let atlas = parse_dds(&header)?;
    if layer >= atlas.header.layers {
        return Err(IconError::NotFound);
    }
    std::io::copy(&mut (&mut stream).take((layer * atlas.layer_stride()) as u64), &mut std::io::sink())?;
    let mut data = vec![0u8; atlas.mip_bytes(atlas.header.width, atlas.header.height)];
    stream.read_exact(&mut data)?;
    Ok((atlas.decode(&data, atlas.header.width, atlas.header.height)?, atlas.header.width, atlas.header.height))
}

/// Pack one DDS array into the grid used by the tree layout. Stream the mip chains
/// so even the large portrait array only needs one decoded layer at a time.
pub fn tree_png(path: &Path) -> Result<Vec<u8>, IconError> {
    let file = std::fs::File::open(path).map_err(|err| match err.kind() {
        std::io::ErrorKind::NotFound => IconError::NotFound,
        _ => err.into(),
    })?;
    let mut stream = zstd::Decoder::new(file)?;
    let mut header = [0; DDS_HEADER_BYTES];
    stream.read_exact(&mut header)?;
    let atlas = parse_dds(&header)?;
    let (cols, rows) = atlas.header.grid();
    // Choose a shipped mip that fits a 4096px WebGL texture. Normalised UVs
    // stay the same at every resolution.
    let mut skip = 0;
    let (mut w, mut h) = (atlas.header.width, atlas.header.height);
    let mut mip = 0;
    while w * cols > 4096 || h * rows > 4096 {
        mip += 1;
        if mip >= atlas.mips {
            return Err(broken("tree sheet exceeds texture size"));
        }
        skip += atlas.mip_bytes(w, h);
        w = (w / 2).max(1);
        h = (h / 2).max(1);
    }
    let (width, height) = (cols * w, rows * h);
    let mut sheet = vec![0; width * height * 4];
    let mut layer = vec![0; atlas.layer_stride()];
    for index in 0..atlas.header.layers {
        stream.read_exact(&mut layer)?;
        let rgba = atlas.decode(&layer[skip..skip + atlas.mip_bytes(w, h)], w, h)?;
        let x = index % cols * w;
        let y = index / cols * h;
        for (row, pixels) in rgba.chunks_exact(w * 4).enumerate() {
            let start = ((y + row) * width + x) * 4;
            sheet[start..start + pixels.len()].copy_from_slice(pixels);
        }
    }
    encode_png(&sheet, width, height)
}

/// Reads a DDS file with a DX10 header, the only kind PoB's skill atlases use.
fn parse_dds(bytes: &[u8]) -> Result<Atlas, IconError> {
    let u32_at = |offset: usize| {
        bytes.get(offset..offset + 4).map(|b| u32::from_le_bytes([b[0], b[1], b[2], b[3]])).ok_or_else(|| broken("DDS header is cut short"))
    };
    let atlas = Atlas {
        header: Header::parse(bytes)?,
        mips: (u32_at(28)? as usize).max(1),
        format: u32_at(128)?,
        pixels: bytes.get(DDS_HEADER_BYTES..).unwrap_or_default().to_vec(),
    };
    if !matches!(atlas.format, DXGI_BC1_UNORM | DXGI_BC7_UNORM | DXGI_BC7_UNORM_SRGB | DXGI_R8G8B8A8_UNORM) {
        return Err(IconError::Broken(format!("unsupported DXGI format {}", atlas.format)));
    }
    Ok(atlas)
}

impl Atlas {
    fn mip_bytes(&self, width: usize, height: usize) -> usize {
        match self.format {
            DXGI_BC1_UNORM => width.div_ceil(4) * height.div_ceil(4) * 8,
            DXGI_BC7_UNORM | DXGI_BC7_UNORM_SRGB => width.div_ceil(4) * height.div_ceil(4) * 16,
            _ => width * height * 4,
        }
    }

    /// The bytes of one layer: each layer holds its whole mip chain.
    fn layer_stride(&self) -> usize {
        (0..self.mips)
            .map(|mip| self.mip_bytes((self.header.width >> mip).max(1), (self.header.height >> mip).max(1)))
            .sum()
    }

    /// One mip level as RGBA.
    fn decode(&self, data: &[u8], width: usize, height: usize) -> Result<Vec<u8>, IconError> {
        Ok(match self.format {
            DXGI_BC1_UNORM => decode_bc1(data, width, height),
            DXGI_BC7_UNORM | DXGI_BC7_UNORM_SRGB => {
                let mut pixels = vec![0u32; width * height];
                texture2ddecoder::decode_bc7(data, width, height, &mut pixels)?;
                pixels
                    .iter()
                    .flat_map(|pixel| {
                        let [b, g, r, a] = pixel.to_le_bytes();
                        [r, g, b, a]
                    })
                    .collect()
            }
            _ => data.to_vec(),
        })
    }

    fn layer_rgba(&self, layer: usize) -> Result<Vec<u8>, IconError> {
        if layer >= self.header.layers {
            return Err(IconError::NotFound);
        }
        let start = layer * self.layer_stride();
        let data = self.pixels.get(start..start + self.mip_bytes(self.header.width, self.header.height)).ok_or_else(|| broken("atlas is shorter than its header says"))?;
        self.decode(data, self.header.width, self.header.height)
    }
}

fn decode_bc1(data: &[u8], width: usize, height: usize) -> Vec<u8> {
    let mut rgba = vec![0u8; width * height * 4];
    let blocks_wide = width.div_ceil(4);
    for (index, block) in data.as_chunks::<8>().0.iter().enumerate() {
        let (bx, by) = (index % blocks_wide * 4, index / blocks_wide * 4);
        let c0 = u16::from_le_bytes([block[0], block[1]]);
        let c1 = u16::from_le_bytes([block[2], block[3]]);
        let [r0, g0, b0] = rgb565(c0);
        let [r1, g1, b1] = rgb565(c1);
        let mix = |a: u8, b: u8, wa: u16, wb: u16| ((a as u16 * wa + b as u16 * wb) / (wa + wb)) as u8;
        let palette: [[u8; 4]; 4] = if c0 > c1 {
            [
                [r0, g0, b0, 255],
                [r1, g1, b1, 255],
                [mix(r0, r1, 2, 1), mix(g0, g1, 2, 1), mix(b0, b1, 2, 1), 255],
                [mix(r0, r1, 1, 2), mix(g0, g1, 1, 2), mix(b0, b1, 1, 2), 255],
            ]
        } else {
            [
                [r0, g0, b0, 255],
                [r1, g1, b1, 255],
                [mix(r0, r1, 1, 1), mix(g0, g1, 1, 1), mix(b0, b1, 1, 1), 255],
                [0, 0, 0, 0],
            ]
        };
        let indices = u32::from_le_bytes([block[4], block[5], block[6], block[7]]);
        for pixel in 0..16 {
            let (x, y) = (bx + pixel % 4, by + pixel / 4);
            if x < width && y < height {
                let color = palette[(indices >> (pixel * 2) & 0b11) as usize];
                rgba[(y * width + x) * 4..][..4].copy_from_slice(&color);
            }
        }
    }
    rgba
}

fn rgb565(color: u16) -> [u8; 3] {
    let expand = |value: u16, bits: u32| ((value as u32 * 255 + ((1 << bits) - 1) / 2) / ((1 << bits) - 1)) as u8;
    [expand(color >> 11, 5), expand(color >> 5 & 0x3f, 6), expand(color & 0x1f, 5)]
}

fn encode_png(rgba: &[u8], width: usize, height: usize) -> Result<Vec<u8>, IconError> {
    let mut out = Vec::new();
    let mut encoder = png::Encoder::new(&mut out, width as u32, height as u32);
    encoder.set_color(png::ColorType::Rgba);
    encoder.set_depth(png::BitDepth::Eight);
    let mut writer = encoder.write_header()?;
    writer.write_image_data(rgba)?;
    writer.finish()?;
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn pob_src() -> std::path::PathBuf {
        Path::new(env!("CARGO_MANIFEST_DIR")).join("../../engine/pob2/src")
    }

    #[test]
    fn tree_sheet_preserves_the_pixels_of_each_array_layer() {
        let path = pob_src().join("TreeData/1_0/skills_64_64_BC1.dds.zst");
        let atlas = parse_dds(&zstd::decode_all(std::fs::File::open(&path).unwrap()).unwrap()).unwrap();
        let bytes = tree_png(&path).unwrap();
        let mut reader = png::Decoder::new(std::io::Cursor::new(bytes)).read_info().unwrap();
        let mut pixels = vec![0; reader.output_buffer_size().unwrap()];
        let info = reader.next_frame(&mut pixels).unwrap();
        assert_eq!((info.width, info.height), (15 * 64, 14 * 64));
        // Check row wrapping and the last partially filled row.
        for index in [0, 14, 15, 186, 198] {
            let layer = atlas.layer_rgba(index).unwrap();
            for (y, row) in layer.chunks_exact(64 * 4).enumerate() {
                let start = ((index / 15 * 64 + y) * info.width as usize + index % 15 * 64) * 4;
                assert_eq!(&pixels[start..start + row.len()], row);
            }
        }
    }

    #[test]
    fn decodes_skill_icons_from_pobs_atlas() {
        let atlas = load(&pob_src(), "gem-icons_64_64_BC1.dds.zst").expect("PoB ships the icon atlas");
        assert_eq!((atlas.header.width, atlas.header.height, atlas.format), (64, 64, DXGI_BC1_UNORM));
        let rgba = atlas.layer_rgba(215).expect("a layer");
        assert_eq!(rgba.len(), 64 * 64 * 4);
        let colours: std::collections::HashSet<&[u8]> = rgba.chunks(4).collect();
        assert!(colours.len() > 50, "an icon, not a flat colour: {} colours", colours.len());
        assert_eq!(atlas.layer_rgba(atlas.header.layers).err(), Some(IconError::NotFound));

        let icon = png(&pob_src(), "gem-icons_64_64_BC1.dds.zst", 216).expect("png");
        assert_eq!(&icon[1..4], b"PNG");
        assert_eq!(png(&pob_src(), "../act_str.lua", 1).err(), Some(IconError::NotFound), "only icon atlases are served");
        assert_eq!(png(&pob_src(), "gem-icons_64_64_BC1.dds.zst", 0).err(), Some(IconError::NotFound), "layers count from 1");
        assert_eq!(png(&pob_src(), "gem-icons_1_1_BC1.dds.zst", 1).err(), Some(IconError::NotFound), "a missing atlas is not found");
    }

    #[test]
    fn decodes_gem_backgrounds_from_pobs_atlas() {
        let (rgba, width, height) =
            background_layer(&pob_src(), "gem-backgrounds_708_380_BC7.dds.zst", 82).expect("Sunder's background");
        assert_eq!((width, height, rgba.len()), (708, 380, 708 * 380 * 4));
        let colours: std::collections::HashSet<&[u8]> = rgba.chunks(4).collect();
        assert!(colours.len() > 1000, "a picture, not a flat colour: {} colours", colours.len());
        let art = png(&pob_src(), "gem-backgrounds_708_380_BC7.dds.zst", 83).expect("png");
        assert_eq!(&art[1..4], b"PNG");
    }
}
