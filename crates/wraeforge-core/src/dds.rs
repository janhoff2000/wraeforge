//! Shared layout for PoB's zstd-compressed DX10 texture arrays.
use std::io::{self, Read};

pub const HEADER_BYTES: usize = 148;

pub struct Header {
    pub width: usize,
    pub height: usize,
    pub layers: usize,
}

impl Header {
    pub fn read(file: impl Read) -> io::Result<Self> {
        let mut header = [0; HEADER_BYTES];
        zstd::Decoder::new(file)?.read_exact(&mut header)?;
        Self::parse(&header)
    }

    pub fn parse(bytes: &[u8]) -> io::Result<Self> {
        if bytes.len() < HEADER_BYTES || &bytes[..4] != b"DDS " || &bytes[84..88] != b"DX10" {
            return Err(io::Error::new(
                io::ErrorKind::InvalidData,
                "expected a DDS DX10 header",
            ));
        }
        let field = |at: usize| u32::from_le_bytes(bytes[at..at + 4].try_into().unwrap()) as usize;
        let header = Self {
            width: field(16),
            height: field(12),
            layers: field(140),
        };
        if header.width == 0 || header.height == 0 || header.layers == 0 {
            return Err(io::Error::new(
                io::ErrorKind::InvalidData,
                "empty DDS array",
            ));
        }
        Ok(header)
    }

    /// Layers are numbered from one in PoB and packed left to right.
    pub fn grid(&self) -> (usize, usize) {
        let columns = (self.layers as f64).sqrt().ceil() as usize;
        (columns, self.layers.div_ceil(columns))
    }
}
