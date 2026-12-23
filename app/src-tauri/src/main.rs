// No console window in release builds on Windows.
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod approvals;
mod gem_icons;
mod export;
mod updates;
mod placement;

use gem_icons::IconError;
use wraeforge_core::DocumentSource;

use std::path::{Path, PathBuf};
use std::time::Instant;
use std::sync::{Arc, Mutex, atomic::{AtomicBool, Ordering}};

use wraeforge_core::{
    Attribute, BuildLibrary, BuildStats, Engine, EngineConfig, EngineHandle, GemInfo, GemOptions, GemRanking, GemRef, GemTooltip, ItemEdit, ItemRef, ItemTooltip, Items, NodeChoice, NodePreview,
    Calculations, ConfigEdit, Configuration, SkillEdit, Skills, StatChange, TreeAllocation, TreeLayout,
};
use serde::{Deserialize, Serialize};
use tauri::http::{header, Response};
use tauri::State;

/// What every calculating command returns to the UI.
#[derive(Serialize, specta::Type)]
struct CalcResult {
    variants: Vec<wraeforge_core::BuildVariant>,
    notes: Vec<wraeforge_core::BuildNote>,
    build_name: String,
    build_path: Option<PathBuf>,
    stats: BuildStats,
    /// Allocated passive nodes, so the tree redraws with every change.
    allocation: TreeAllocation,
    /// Time the engine spent on the action (load + calculate), in milliseconds.
    elapsed_ms: f64,
}

/// What clicking a passive node did: the recalculated build, or the choices the node asks for,
/// or why PoB refused.
#[derive(Serialize, specta::Type)]
struct NodeClick {
    result: Option<CalcResult>,
    choices: Vec<NodeChoice>,
    message: Option<String>,
}

impl CalcResult {
    fn after_edit(engine: &mut Engine, started: Instant) -> wraeforge_core::Result<Self> {
        engine.autosave()?;
        Self::read(engine, started)
    }

    fn read(engine: &mut Engine, started: Instant) -> wraeforge_core::Result<Self> {
        let elapsed_ms = started.elapsed().as_secs_f64() * 1000.0;
        Ok(CalcResult { variants: engine.variants()?, notes: engine.notes()?, build_name: engine.document_name()?, build_path: engine.document_path().map(Path::to_owned), stats: engine.stats()?, allocation: engine.tree_allocation()?, elapsed_ms })
    }
}

fn user_error(error: wraeforge_core::Error) -> String {
    use wraeforge_core::Error;
    match error {
        Error::Lua(message) => {
            eprintln!("{message}");
            let line = message.lines().next().unwrap_or_default();
            let reason = line.strip_prefix("runtime error: ").unwrap_or(line);
            reason.split_once(".lua:").and_then(|(_, rest)| rest.split_once(": "))
                .map_or(reason, |(_, text)| text).to_owned()
        }
        Error::BuildCode(message) if ["not valid base64", "could not decompress", "decoded "]
            .iter().any(|prefix| message.starts_with(prefix)) =>
            "Couldn’t read this build. Copy the complete Path of Building code, link or XML and try again.".into(),
        Error::BuildCode(message) => message,
        other => other.to_string(),
    }
}

/// Runs blocking work off the UI threads and gives the page the error as text.
async fn blocking<T, F>(work: F) -> Result<T, String>
where
    T: Send + 'static,
    F: FnOnce() -> wraeforge_core::Result<T> + Send + 'static,
{
    tauri::async_runtime::spawn_blocking(work).await.map_err(|e| e.to_string())?.map_err(user_error)
}

/// Runs an engine action on the engine's thread. Every command that uses the engine goes through here.
async fn run<T, F>(engine: &EngineHandle, action: F) -> Result<T, String>
where
    T: Send + 'static,
    F: FnOnce(&mut Engine) -> wraeforge_core::Result<T> + Send + 'static,
{
    let engine = engine.clone();
    blocking(move || engine.call(action)).await
}

/// Runs an engine action and returns the recalculated build.
async fn calculate<F>(engine: &EngineHandle, action: F) -> Result<CalcResult, String>
where
    F: FnOnce(&mut Engine) -> wraeforge_core::Result<()> + Send + 'static,
{
    run(engine, move |engine| {
        let started = Instant::now();
        action(engine)?;
        CalcResult::after_edit(engine, started)
    })
    .await
}

#[tauri::command]
async fn edit_variant(engine: State<'_, EngineHandle>, edit: wraeforge_core::VariantEdit) -> Result<CalcResult, String> {
    calculate(&engine, move |engine| engine.edit_variant(&edit)).await
}

#[tauri::command]
async fn edit_note(engine: State<'_, EngineHandle>, target: wraeforge_core::NoteTarget, text: String) -> Result<CalcResult, String> {
    calculate(&engine, move |engine| engine.edit_note(&target, &text)).await
}

async fn open_document(engine: &EngineHandle, source: DocumentSource) -> Result<CalcResult, String> {
    run(engine, move |engine| {
        let started = Instant::now();
        engine.open_document(source)?;
        CalcResult::read(engine, started)
    }).await
}

#[derive(Default)]
struct SearchState(Mutex<Option<(String, Arc<AtomicBool>)>>);

#[tauri::command]
async fn optimize(engine: State<'_, EngineHandle>, search: State<'_, SearchState>, token: String, request: wraeforge_core::SearchRequest) -> Result<wraeforge_core::SearchResult, String> {
    let cancel = Arc::new(AtomicBool::new(false));
    {
        let mut current = search.0.lock().map_err(|e| e.to_string())?;
        if let Some((_, previous)) = current.replace((token.clone(), cancel.clone())) {
            previous.store(true, Ordering::Relaxed);
        }
    }
    let result = run(&engine, move |engine| engine.optimize(&request, cancel)).await;
    let mut current = search.0.lock().map_err(|e| e.to_string())?;
    if current.as_ref().is_some_and(|(id, _)| id == &token) {
        current.take();
    }
    result
}

#[tauri::command]
fn cancel_search(search: State<'_, SearchState>, token: String) -> Result<(), String> {
    let current = search.0.lock().map_err(|e| e.to_string())?;
    if let Some((_, cancel)) = current.as_ref().filter(|(id, _)| id == &token) {
        cancel.store(true, Ordering::Relaxed);
    }
    Ok(())
}

#[tauri::command]
async fn set_character_level(engine: State<'_, EngineHandle>, level: u32) -> Result<CalcResult, String> {
    calculate(&engine, move |engine| engine.set_level(level)).await
}

#[tauri::command]
async fn apply_optimization(engine: State<'_, EngineHandle>, search_id: u32, index: u32) -> Result<CalcResult, String> {
    calculate(&engine, move |engine| engine.apply_optimization(search_id, index)).await
}

#[tauri::command]
async fn latest_tree_layout(engine: State<'_, EngineHandle>) -> Result<TreeLayout, String> {
    run(&engine, |engine| engine.latest_tree_layout()).await
}

#[tauri::command]
async fn create_build(engine: State<'_, EngineHandle>, name: String, class_id: u32, ascendancy: Option<String>) -> Result<CalcResult, String> {
    open_document(&engine, DocumentSource::Create { name, class_id, ascendancy }).await
}

/// Loads a PoB build code or build XML.
#[tauri::command]
async fn load_build(engine: State<'_, EngineHandle>, code: String) -> Result<CalcResult, String> {
    open_document(&engine, DocumentSource::Import(code)).await
}

#[tauri::command]
async fn build_libraries() -> Result<Vec<BuildLibrary>, String> {
    blocking(wraeforge_core::build_libraries).await
}

#[tauri::command]
async fn open_saved_build(engine: State<'_, EngineHandle>, path: PathBuf) -> Result<CalcResult, String> {
    open_document(&engine, DocumentSource::Open(path)).await
}

#[tauri::command]
async fn rename_build(engine: State<'_, EngineHandle>, path: PathBuf, modified: Option<u64>, name: String) -> Result<Option<PathBuf>, String> {
    run(&engine, move |engine| engine.rename_build(&path, modified, &name)).await
}

#[tauri::command]
async fn recycle_build(engine: State<'_, EngineHandle>, path: PathBuf, modified: Option<u64>) -> Result<bool, String> {
    run(&engine, move |engine| {
        let libraries = wraeforge_core::build_libraries()?;
        let file = libraries.iter().find_map(|library| library.listed_file(&path, modified))
            .ok_or_else(|| wraeforge_core::Error::Io("The build changed or moved. Refresh the list and try again.".into()))?;
        trash::delete(file).map_err(|error| wraeforge_core::Error::Io(error.to_string()))?;
        Ok(engine.close_if_open(file))
    }).await
}

#[tauri::command]
async fn compare(engine: State<'_, EngineHandle>, view: String, edit: wraeforge_core::CompareEdit) -> Result<(wraeforge_core::Comparison, Option<CalcResult>), String> {
    use wraeforge_core::CompareEdit::*;
    run(&engine, move |engine| {
        let started = Instant::now();
        let changed = match &edit {
            CopyTree { .. } | UndoTreeCopy | CopyItem { .. } | CopyConfig | Config { other: false, .. } | Calc { other: false, .. } => true,
            Choose { id, .. } => id.starts_with("primary"),
            _ => false,
        };
        let data = engine.compare(&view, edit)?;
        Ok((data, changed.then(|| CalcResult::after_edit(engine, started)).transpose()?))
    }).await
}

#[tauri::command]
async fn build_url(engine: State<'_, EngineHandle>, link: String) -> Result<String, String> {
    run(&engine, move |engine| engine.build_url(&link)).await
}

#[tauri::command]
async fn comparison_tree(engine: State<'_, EngineHandle>) -> Result<TreeLayout, String> {
    run(&engine, |engine| engine.comparison_tree()).await
}

#[tauri::command]
async fn comparison_search(engine: State<'_, EngineHandle>, query: String) -> Result<Vec<u32>, String> {
    run(&engine, move |engine| engine.comparison_search(&query)).await
}

#[tauri::command]
fn open_trade_search(url: String) -> Result<(), String> {
    if !url.starts_with("https://www.pathofexile.com/trade2/search/") {
        return Err("Expected a PoE 2 trade search link".into());
    }
    open::that(url).map_err(|error| error.to_string())
}

#[tauri::command]
async fn price_check(engine: State<'_, EngineHandle>, text: String, league: String, status: u32, preset: wraeforge_core::TradePreset, filters: Vec<wraeforge_core::TradeFilter>) -> Result<wraeforge_core::TradeSearch, String> {
    run(&engine, move |engine| engine.price_check(&text, &league, status, preset, &filters)).await
}

#[tauri::command]
async fn trade_search(engine: State<'_, EngineHandle>, other: bool, slot: String, league: String, status: u32, preset: wraeforge_core::TradePreset, filters: Vec<wraeforge_core::TradeFilter>) -> Result<wraeforge_core::TradeSearch, String> {
    run(&engine, move |engine| engine.trade_search(other, &slot, &league, status, Some(preset), &filters)).await
}

/// The passive tree of the current build's tree version, laid out as PoB draws it.
#[tauri::command]
async fn tree_layout(engine: State<'_, EngineHandle>) -> Result<TreeLayout, String> {
    run(&engine, |engine| engine.tree_layout()).await
}

/// What hovering a passive node shows: its path and the stat changes it brings.
#[tauri::command]
async fn node_preview(engine: State<'_, EngineHandle>, id: u32) -> Result<NodePreview, String> {
    run(&engine, move |engine| engine.node_preview(id)).await
}

/// Clicks a passive node as in PoB's tree. `choice` picks an option from `node_choices`;
/// `attribute` picks an attribute node's attribute by name, as PoB's hotkeys do.
#[tauri::command]
async fn toggle_node(
    engine: State<'_, EngineHandle>,
    id: u32,
    choice: Option<u32>,
    attribute: Option<Attribute>,
) -> Result<NodeClick, String> {
    run(&engine, move |engine| {
        let started = Instant::now();
        let toggle = match attribute {
            Some(attribute) => engine.toggle_node_with_attribute(id, attribute)?,
            None => engine.toggle_node(id, choice)?,
        };
        let result = if toggle.changed { Some(CalcResult::after_edit(engine, started)?) } else { None };
        Ok(NodeClick { result, choices: toggle.choices, message: toggle.message })
    })
    .await
}

/// What a change on the Skills tab did: the recalculated build and the groups as they are now,
/// or why PoB refused.
#[derive(Serialize, specta::Type)]
struct SkillsChange {
    result: Option<CalcResult>,
    skills: Skills,
    message: Option<String>,
}

#[tauri::command]
async fn party_exports(engine: State<'_, EngineHandle>, code: String) -> Result<Vec<String>, String> {
    run(&engine, move |engine| engine.party_exports(&code)).await
}

#[tauri::command]
async fn party(engine: State<'_, EngineHandle>, edit: wraeforge_core::PartyEdit) -> Result<(wraeforge_core::Party, Option<CalcResult>), String> {
    use wraeforge_core::PartyEdit;
    run(&engine, move |engine| {
        let started = Instant::now();
        let changed = !matches!(edit, PartyEdit::Read);
        let data = engine.party(edit)?;
        Ok((data, changed.then(|| CalcResult::after_edit(engine, started)).transpose()?))
    }).await
}

#[tauri::command]
async fn configuration(engine: State<'_, EngineHandle>) -> Result<Configuration, String> {
    run(&engine, Engine::configuration).await
}

#[tauri::command]
async fn configuration_preview(engine: State<'_, EngineHandle>, id: String, value: String) -> Result<Vec<StatChange>, String> {
    run(&engine, move |engine| engine.configuration_preview(&id, &value)).await
}

#[tauri::command]
async fn edit_configuration(engine: State<'_, EngineHandle>, edit: ConfigEdit) -> Result<CalcResult, String> {
    calculate(&engine, move |engine| engine.edit_configuration(&edit)).await
}

#[tauri::command]
async fn calculations(engine: State<'_, EngineHandle>) -> Result<Calculations, String> {
    run(&engine, Engine::calculations).await
}

#[tauri::command]
async fn edit_calcs(engine: State<'_, EngineHandle>, field: String, value: String) -> Result<CalcResult, String> {
    calculate(&engine, move |engine| engine.edit_calcs(&field, &value)).await
}

/// The Skills tab's socket groups and main skill.
#[tauri::command]
async fn skills(engine: State<'_, EngineHandle>) -> Result<Skills, String> {
    run(&engine, |engine| engine.skills()).await
}

/// The gems PoB's gem picker offers.
#[tauri::command]
async fn gem_list(engine: State<'_, EngineHandle>) -> Result<Vec<GemInfo>, String> {
    run(&engine, |engine| engine.gem_list()).await
}

/// PoB's Gem Options.
#[tauri::command]
async fn gem_options(engine: State<'_, EngineHandle>) -> Result<GemOptions, String> {
    run(&engine, |engine| engine.gem_options()).await
}

/// Changes PoB's Gem Options, and returns them as PoB keeps them.
#[tauri::command]
async fn set_gem_options(engine: State<'_, EngineHandle>, options: GemOptions) -> Result<CalcResult, String> {
    calculate(&engine, move |engine| engine.set_gem_options(&options).map(|_| ())).await
}

/// What each gem would do to the sort stat if it were added to a group.
#[tauri::command]
async fn rank_gems(engine: State<'_, EngineHandle>, group: Option<u32>, supports: bool) -> Result<GemRanking, String> {
    run(&engine, move |engine| engine.rank_gems(group, supports)).await
}

/// PoB's tooltip for a gem in a socket group, or for any gem as the gem picker would add it.
#[tauri::command]
async fn gem_tooltip(engine: State<'_, EngineHandle>, gem: GemRef) -> Result<GemTooltip, String> {
    run(&engine, move |engine| engine.gem_tooltip(&gem)).await
}

/// Makes a change on the Skills tab as PoB does, and recalculates.
#[tauri::command]
async fn edit_skills(engine: State<'_, EngineHandle>, edit: SkillEdit) -> Result<SkillsChange, String> {
    run(&engine, move |engine| {
        let started = Instant::now();
        let change = engine.edit_skills(&edit)?;
        let result = if change.changed { Some(CalcResult::after_edit(engine, started)?) } else { None };
        Ok(SkillsChange { result, skills: engine.skills()?, message: change.message })
    })
    .await
}

/// What a change on the Items tab did: the recalculated build and the items as they are now, or
/// why PoB refused.
#[derive(Serialize, specta::Type)]
struct ItemsChange {
    result: Option<CalcResult>,
    items: Items,
    message: Option<String>,
    /// The item a paste added.
    added: Option<u32>,
}

#[tauri::command]
async fn regex_affixes(engine: State<'_, EngineHandle>, base: String, similar: bool) -> Result<wraeforge_core::RegexAffixes, String> {
    run(&engine, move |engine| engine.regex_affixes(&base, similar)).await
}

#[tauri::command]
async fn item_bases(
    engine: State<'_, EngineHandle>,
    slot: Option<String>,
) -> Result<Vec<String>, String> {
    run(&engine, move |engine| engine.item_bases(slot.as_deref())).await
}

#[tauri::command]
async fn item_draft(engine: State<'_, EngineHandle>, draft: wraeforge_core::ItemDraft) -> Result<wraeforge_core::ItemPreview, String> {
    run(&engine, move |engine| engine.item_draft(&draft)).await
}

#[tauri::command]
async fn rank_runes(engine: State<'_, EngineHandle>, draft: wraeforge_core::ItemDraft, index: u32, sort: String) -> Result<Vec<String>, String> {
    run(&engine, move |engine| engine.rank_runes(&draft, index, &sort)).await
}

#[tauri::command]
async fn compare_drop(engine: State<'_, EngineHandle>, text: String) -> Result<wraeforge_core::DropComparison, String> {
    run(&engine, move |engine| engine.compare_drop(&text)).await
}

#[tauri::command]
async fn item_stat_gains(engine: State<'_, EngineHandle>, slot: String, sort: String, base: Option<String>) -> Result<wraeforge_core::ItemAdvice, String> {
    run(&engine, move |engine| engine.item_stat_gains_for_base(&slot, &sort, base.as_deref())).await
}

#[tauri::command]
async fn item_catalog(engine: State<'_, EngineHandle>, slot: String, rare: bool, sort: String) -> Result<Vec<wraeforge_core::CatalogItem>, String> {
    run(&engine, move |engine| engine.item_catalog(&slot, rare, &sort)).await
}

#[tauri::command]
async fn catalog_tooltip(engine: State<'_, EngineHandle>, slot: String, name: String, rare: bool) -> Result<ItemTooltip, String> {
    run(&engine, move |engine| engine.catalog_tooltip(&slot, &name, rare)).await
}

/// The Items tab's slots and items.
#[tauri::command]
async fn items(engine: State<'_, EngineHandle>) -> Result<Items, String> {
    run(&engine, |engine| engine.items()).await
}

/// PoB's tooltip for an item, with what equipping it would change.
#[tauri::command]
async fn item_tooltip(engine: State<'_, EngineHandle>, item: ItemRef) -> Result<ItemTooltip, String> {
    run(&engine, move |engine| engine.item_tooltip(&item)).await
}

/// Makes a change on the Items tab as PoB does, and recalculates.
#[tauri::command]
async fn edit_items(engine: State<'_, EngineHandle>, edit: ItemEdit) -> Result<ItemsChange, String> {
    run(&engine, move |engine| {
        let started = Instant::now();
        let change = engine.edit_items(&edit)?;
        let result = if change.changed { Some(CalcResult::after_edit(engine, started)?) } else { None };
        Ok(ItemsChange { result, items: engine.items()?, message: change.message, added: change.item })
    })
    .await
}

#[derive(Deserialize, specta::Type)]
#[serde(deny_unknown_fields, rename_all = "lowercase")]
enum TreeEdit {
    Reset,
    Undo,
    Redo,
    Class { id: u32, ascendancy: Option<String> },
}

/// Applies a passive tree edit and returns the recalculated build.
/// `None` when there was nothing to do.
#[tauri::command]
async fn edit_tree(engine: State<'_, EngineHandle>, action: TreeEdit) -> Result<Option<CalcResult>, String> {
    run(&engine, move |engine| {
        let started = Instant::now();
        let changed = match action {
            TreeEdit::Reset => engine.reset_tree()?,
            TreeEdit::Undo => engine.undo_tree()?,
            TreeEdit::Redo => engine.redo_tree()?,
            TreeEdit::Class { id, ascendancy } => engine.change_class(id, ascendancy.as_deref())?,
        };
        if changed { CalcResult::after_edit(engine, started).map(Some) } else { Ok(None) }
    })
    .await
}

/// The nodes PoB's tree search highlights for `query`.
#[tauri::command]
async fn search_nodes(engine: State<'_, EngineHandle>, query: String) -> Result<Vec<u32>, String> {
    run(&engine, move |engine| engine.search_nodes(&query)).await
}

/// The options a node offers (attributes, a notable's variants), to change an allocated one.
#[tauri::command]
async fn node_choices(engine: State<'_, EngineHandle>, id: u32) -> Result<Vec<NodeChoice>, String> {
    run(&engine, move |engine| engine.node_choices(id)).await
}

/// Serves PoB's artwork (the passive tree's `TreeData`, the tooltips' `Assets` and skill icons
/// as `gem-icon/<atlas>/<layer>.png`) from the engine, so it is used where PoB ships it. The
/// page loads it from `http://pob.localhost/`.
fn pob_art(pob_src: &Path, path: &str) -> Response<Vec<u8>> {
    let relative = path.trim_start_matches('/');
    if let Some(icon) = relative.strip_prefix("gem-icon/") {
        let png = match icon.strip_suffix(".png").and_then(|icon| icon.rsplit_once('/')) {
            Some((atlas, layer)) => match layer.parse() {
                Ok(layer) => gem_icons::png(pob_src, atlas, layer),
                Err(_) => Err(IconError::NotFound),
            },
            None => Err(IconError::NotFound),
        };
        return art_response(path, png, "image/png");
    }
    let public = relative.starts_with("TreeData/") || relative.starts_with("Assets/");
    let safe = public && relative.split('/').all(|part| {
        !part.is_empty() && !part.starts_with('.') && part.chars().all(|c| c.is_ascii_alphanumeric() || "._-".contains(c))
    });
    let file = pob_src.join(relative);
    if safe && relative.starts_with("TreeData/") && relative.ends_with(".dds.zst") {
        return art_response(path, gem_icons::tree_png(&file), "image/png");
    }
    let content_type = match file.extension().and_then(|e| e.to_str()) {
        Some("webp") => "image/webp",
        Some("png") => "image/png",
        _ => "",
    };
    let body = if safe && !content_type.is_empty() {
        std::fs::read(&file).map_err(|err| match err.kind() {
            std::io::ErrorKind::NotFound => IconError::NotFound,
            _ => err.into(),
        })
    } else {
        Err(IconError::NotFound)
    };
    art_response(path, body, content_type)
}

fn art_response(path: &str, body: Result<Vec<u8>, IconError>, content_type: &str) -> Response<Vec<u8>> {
    let response = Response::builder().header(header::ACCESS_CONTROL_ALLOW_ORIGIN, "*");
    match body {
        Ok(bytes) => response
            .header(header::CONTENT_TYPE, content_type)
            .header(header::CACHE_CONTROL, "max-age=31536000, immutable")
            .body(bytes),
        Err(IconError::NotFound) => response.status(404).body(Vec::new()),
        Err(IconError::Broken(reason)) => {
            eprintln!("Could not serve PoB art {path}: {reason}");
            response.status(500).body(reason.into_bytes())
        }
    }
    .expect("static response parts are valid")
}

/// Every command the page can call. `app/src/bindings.ts` is generated from this list and the types
/// it uses; the `bindings_are_current` test regenerates it.
fn commands() -> tauri_specta::Builder<tauri::Wry> {
    tauri_specta::Builder::<tauri::Wry>::new()
        .commands(tauri_specta::collect_commands![
            approvals::watch_saves,
            approvals::answer_save,
            mcp_executable,
            updates::check_update,
            updates::download_update,
            updates::install_update,
            optimize,
            set_character_level,
            cancel_search,
            apply_optimization,
            latest_tree_layout,
            create_build,
            load_build,
            export::export_options,
            edit_variant,
            edit_note,
            export::export_code,
            export::share_code,
            export::planner_path,
            export::preview_planner,
            export::export_planner,
            export::open_planner_folder,
            build_libraries,
            open_saved_build,
            rename_build,
            recycle_build,
            compare,
            party,
            party_exports,
            build_url,
            comparison_tree,
            comparison_search,
            trade_search,
            price_check,
            open_trade_search,
            tree_layout,
            node_preview,
            toggle_node,
            node_choices,
            search_nodes,
            edit_tree,
            calculations,
            edit_calcs,
            configuration,
            configuration_preview,
            edit_configuration,
            skills,
            gem_list,
            edit_skills,
            gem_options,
            set_gem_options,
            rank_gems,
            gem_tooltip,
            items,
            item_tooltip,
            item_catalog,
            item_stat_gains,
            compare_drop,
            item_draft,
            rank_runes,
            item_bases,
            regex_affixes,
            catalog_tooltip,
            edit_items,
        ])
        .dangerously_cast_bigints_to_number()
        .semantic_types(specta_typescript::semantic::Configuration::empty().enable_lossless_floats())
}

fn mcp_path() -> PathBuf {
    updates::app_dir().join("atlasforge-mcp.exe")
}

#[tauri::command]
fn mcp_executable() -> Result<String, String> {
    let path = mcp_path();
    if !path.is_file() {
        return Err("The MCP server is missing. Install the latest Windows setup to connect an assistant.".into());
    }
    path.into_os_string().into_string().map_err(|_| "The installation path contains invalid Unicode.".into())
}

fn desktop_engine_config() -> EngineConfig {
    if cfg!(dev) {
        return EngineConfig::default();
    }
    EngineConfig::new(wraeforge_core::installed_engine_dir(&updates::app_dir()))
}

fn main() {
    let config = desktop_engine_config();
    let pob_src = config.engine_dir.join("src");
    // The engine boots on its own thread while the window opens.
    let engine = EngineHandle::spawn(config).expect("could not start the engine thread");

    tauri::Builder::default()
        .setup(placement::setup)
        .plugin(tauri_plugin_updater::Builder::new().build())
        .manage(updates::Updates::default())
        .manage(approvals::Approvals::default())
        .manage(engine)
        .manage(SearchState::default())
        .register_asynchronous_uri_scheme_protocol("pob", move |_ctx, request, responder| {
            let pob_src = pob_src.clone();
            let path = request.uri().path().to_owned();
            std::thread::spawn(move || responder.respond(pob_art(&pob_src, &path)));
        })
        .invoke_handler(commands().invoke_handler())
        .run(tauri::generate_context!())
        .expect("error while running PoE2 Wraeforge");
}

#[cfg(test)]
mod tests {
    use std::path::Path;

    #[test]
    fn bindings_are_current() {
        let path = Path::new(env!("CARGO_MANIFEST_DIR")).join("../src/bindings.ts");
        let fresh = std::env::temp_dir().join(format!("atlasforge-bindings-{}.ts", std::process::id()));
        super::commands()
            .export(specta_typescript::Typescript::default(), &fresh)
            .expect("export the TypeScript bindings");
        let read = |path: &Path| std::fs::read_to_string(path).unwrap_or_default().replace("\r\n", "\n");
        let generated = read(&fresh);
        if read(&path) != generated {
            std::fs::write(&path, &generated).expect("write the bindings");
            panic!(
                "app/src/bindings.ts did not match the Rust commands and types, so it was regenerated. \
                 Update the code that uses it, then run verify again."
            );
        }
    }
}
