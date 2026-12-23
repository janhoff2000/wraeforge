//! Generate browser test data with the pinned PoB engine, without writing to a user library.
#[path = "../../../app/src-tauri/src/gem_icons.rs"]
mod gem_icons;

use wraeforge_core::{Engine, EngineConfig};
use serde_json::{json, Value};
use std::{fs, path::Path, time::Instant};

fn snapshot(engine: &mut Engine, started: Instant) -> wraeforge_core::Result<Value> {
    let mut allocation = engine.tree_allocation()?;
    allocation.nodes.sort_by_key(|node| node.id);
    Ok(json!({
        "build_name": "Imported build", "elapsed_ms": started.elapsed().as_secs_f64()*1000.0,
        "stats": engine.stats()?, "allocation": allocation,
        "variants": engine.variants()?, "notes": engine.notes()?,
    }))
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let app = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../app");
    let out = app.join("node_modules/.cache/wraeforge");
    fs::create_dir_all(&out)?;
    let code = fs::read_to_string(app.join("e2e/duelist.pob"))?;
    let user = tempfile::tempdir()?;
    let config = EngineConfig {
        user_dir: user.path().to_owned(),
        ..Default::default()
    };
    let mut engine = Engine::new(&config)?;
    let crossbow = engine.regex_affixes("Piercing Crossbow", true)?;
    let bases = engine.item_bases(None)?;
    let started = Instant::now();
    engine.load_build_code(&code)?;
    let build = snapshot(&mut engine, started)?;
    let skills = engine.skills()?;
    let gem_options = engine.gem_options()?;
    let catalog = engine.gem_list()?;
    let items = engine.items()?;
    let drop_text = "Item Class: Rings\nRarity: Rare\nStorm Band\nIron Ring\n--------\nItem Level: 46\n--------\n+90 to maximum Life\n+29% to Cold Resistance\n+20% to Fire Resistance";
    let comparison = engine.compare_drop(drop_text)?;
    let drop_edit = engine.edit_items(&wraeforge_core::ItemEdit::Craft {
        draft: wraeforge_core::ItemDraft {
            text: Some(drop_text.into()), slot: Some("Ring 2".into()), ..Default::default()
        },
    })?;
    let drop_items = engine.items()?;
    let drop_tooltip = engine.item_tooltip(&wraeforge_core::ItemRef { id: drop_edit.item.unwrap(), slot: Some("Ring 2".into()) })?;
    assert!(engine.edit_items(&wraeforge_core::ItemEdit::Undo)?.changed);
    let empty_weapon = engine.item_stat_gains("Weapon 1", "Build")?;
    let weapon_bases = engine.item_bases(Some("Weapon 1"))?;
    let crossbow_advice = engine.item_stat_gains_for_base("Weapon 1", "Build", Some("Piercing Crossbow"))?;
    let (slot, item) = items.slots.iter().find_map(|s| s.item.as_ref().map(|item| (&s.name, item))).unwrap();
    let mut tooltips = std::collections::BTreeMap::new();
    let gains = json!({
        "Build": engine.item_stat_gains(slot, "Build")?,
        "CombinedDPS": engine.item_stat_gains(slot, "CombinedDPS")?,
        "TotalEHP": engine.item_stat_gains(slot, "TotalEHP")?,
    });
    for slot in &items.slots {
        if let Some(item) = &slot.item {
            let target = wraeforge_core::ItemRef { id: item.id, slot: Some(slot.name.clone()) };
            tooltips.insert(slot.name.clone(), engine.item_tooltip(&target)?);
        }
    }
    use wraeforge_core::TradePreset::*;
    let mut trade = serde_json::Map::new();
    let mut prices = serde_json::Map::new();
    for preset in [Comparable, Exact, Similar] {
        let search = engine.price_check(drop_text, "Standard", 1, preset, &[])?;
        prices.insert(format!("{preset:?}"), json!(search));
    }
    for preset in [Exact, Similar, Budget] {
        let search = engine.trade_search(false, slot, "Standard", 1, Some(preset), &[])?;
        trade.insert(format!("{preset:?}"), json!(search));
    }
    let layout = engine.tree_layout()?;
    fs::write(out.join("layout.json"), serde_json::to_vec(&layout)?)?;

    let tree = Path::new("TreeData").join(&layout.version);
    fs::create_dir_all(out.join(&tree))?;
    let sheets: std::collections::BTreeSet<_> = layout.sprites.values().map(|sprite| &sprite.file).collect();
    for sheet in sheets.into_iter().filter(|file| file.ends_with(".dds.zst")) {
        let path = tree.join(sheet);
        let png = gem_icons::tree_png(&config.engine_dir.join("src").join(&path))
            .map_err(|error| format!("{sheet}: {error:?}"))?;
        fs::write(out.join(path), png)?;
    }

    for icon in skills
        .groups
        .iter()
        .flat_map(|group| &group.gems)
        .filter_map(|gem| gem.icon.as_ref())
    {
        let (atlas, layer) = icon.split_once('/').ok_or("invalid gem icon")?;
        let png = gem_icons::png(&config.engine_dir.join("src"), atlas, layer.parse()?)
            .map_err(|error| format!("{icon}: {error:?}"))?;
        fs::create_dir_all(out.join("gem-icon").join(atlas))?;
        fs::write(out.join("gem-icon").join(format!("{icon}.png")), png)?;
    }
    // Attack Speed next to the Duelist start on the 1.0 tree.
    let passive = 97;
    let preview = engine.node_preview(passive)?;
    assert_eq!(preview.points, 1);
    let started = Instant::now();
    let click = engine.toggle_node(passive, None)?;
    assert!(click.changed, "{click:?}");
    let allocated = snapshot(&mut engine, started)?;
    let removal = engine.node_preview(passive)?;
    let started = Instant::now();
    assert!(engine.undo_tree()?);
    let undone = snapshot(&mut engine, started)?;
    assert_eq!(build["allocation"]["nodes"], undone["allocation"]["nodes"]);
    let removed = engine.edit_items(&wraeforge_core::ItemEdit::Delete { item: item.id })?;
    assert!(removed.changed, "{removed:?}");
    let deleted = engine.items()?;
    assert!(engine.edit_items(&wraeforge_core::ItemEdit::Undo)?.changed);
    let restored = engine.items()?;
    let group = skills.groups.iter().position(|g| g.gems.iter().any(|gem| gem.name == "Herald of Blood")).unwrap();
    let support = catalog.iter().find(|gem| gem.name == "Brutality I").unwrap();
    engine.edit_skills(&wraeforge_core::SkillEdit::AddGem { group: group as u32, gem_id: support.id.clone() })?;
    let data = json!({
        "gains": gains, "prices": prices,
        "drop_text": drop_text, "comparison": comparison,
        "drop_items": drop_items, "drop_id": drop_edit.item, "drop_tooltip": drop_tooltip,
        "empty_weapon": empty_weapon,
        "weapon_bases": weapon_bases,
        "crossbow_advice": crossbow_advice,
        "bases": bases, "crossbow": crossbow,
        "supported": engine.skills()?,
        "deleted": deleted, "restored": restored, "deleted_id": item.id,
        "build": build, "skills": skills, "gem_options": gem_options, "catalog": catalog, "items": items, "tooltips": tooltips, "trade": trade, "slot": slot, "passive": passive,
        "preview": preview, "allocated": allocated, "removal": removal, "undone": undone,
    });
    fs::write(out.join("data.json"), serde_json::to_vec(&data)?)?;
    Ok(())
}
