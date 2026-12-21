use wraeforge_core::{Engine, EngineConfig};

#[test]
fn dds_layers_and_crops_map_to_the_packed_tree_sheets() -> wraeforge_core::Result<()> {
    let mut engine = Engine::new(&EngineConfig::default())?;
    engine.new_build()?;
    let layout = engine.tree_layout()?;
    for sprite in layout.sprites.values() {
        assert!(0.0 <= sprite.u0 && sprite.u0 < sprite.u1 && sprite.u1 <= 1.0);
        assert!(0.0 <= sprite.v0 && sprite.v0 < sprite.v1 && sprite.v1 <= 1.0);
    }

    // Layer 187 of 199, in a 15-column sheet. Use the colour icon even
    // though PoB also ships a disabled icon under the same key.
    let dex = &layout.sprites["Art/2DArt/SkillIcons/passives/plusdexterity.dds"];
    assert_eq!(dex.file, "skills_64_64_BC1.dds.zst");
    assert_eq!(
        (dex.u0, dex.v0, dex.u1, dex.v1),
        (6. / 15., 12. / 14., 7. / 15., 13. / 14.)
    );

    // Frames use cropped rectangles inside padded layers.
    let frame = &layout.sprites["Abyssal LichFrameSmallCanAllocate"];
    assert_eq!((frame.w, frame.h), (159., 160.));
    assert_eq!((frame.u0, frame.v0), (1. / 3., 0.));
    assert!((frame.u1 - 327. / 504.).abs() < 1e-10);
    assert!((frame.v1 - 160. / 344.).abs() < 1e-10);
    Ok(())
}
