use std::path::{Path, PathBuf};
use std::time::Instant;
use std::sync::{Arc, atomic::{AtomicBool, Ordering}};

use mlua::{FromLuaMulti, Function, IntoLuaMulti, Lua, LuaOptions, LuaSerdeExt, StdLib, Value};

use crate::codec;
use crate::{Attribute, BuildStats, Error, GemInfo, ItemEdit, ItemEditResult, ItemRef, ItemTooltip, Items, GemOptions, GemRanking, GemRef, GemTooltip, NodeChoice, NodePreview, NodeToggle, Result, SkillEdit, SkillEditResult, Skills, TreeAllocation, TreeLayout};

const UTF8_SHIM: &str = include_str!("../lua/utf8_shim.lua");
const BOOT: &str = include_str!("../lua/boot.lua");
const API: &str = include_str!("../lua/api.lua");

/// Where to find Path of Building and where it may write its settings.
#[derive(Debug, Clone)]
pub struct EngineConfig {
    /// The PathOfBuilding-PoE2 checkout (the `engine/pob2` submodule).
    pub engine_dir: PathBuf,
    /// Folder PoB uses as its "user path" (settings, caches). Never inside the submodule.
    pub user_dir: PathBuf,
}

impl EngineConfig {
    pub fn new(engine_dir: impl Into<PathBuf>) -> Self {
        Self { engine_dir: engine_dir.into(), user_dir: default_user_dir() }
    }
}

impl Default for EngineConfig {
    fn default() -> Self {
        Self::new(default_engine_dir())
    }
}

pub fn engine_snapshot(root: &Path, version: &str) -> PathBuf {
    root.join("atlasforge-updates").join(version).join("pob2")
}

pub fn installed_engine_dir(root: &Path) -> PathBuf {
    let installed = engine_snapshot(root, env!("CARGO_PKG_VERSION"));
    if installed.is_dir() {
        installed
    } else {
        root.join("pob2")
    }
}

/// Explicit override, installed engine, or the development checkout.
pub fn default_engine_dir() -> PathBuf {
    if let Some(dir) = std::env::var_os("ATLASFORGE_ENGINE_DIR") {
        return dir.into();
    }
    if let Ok(exe) = std::env::current_exe() {
        if let Some(root) = exe.parent() {
            let engine = installed_engine_dir(root);
            if engine.is_dir() || root.join("uninstall.exe").is_file() {
                return engine;
            }
        }
    }
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../../engine/pob2")
}

/// `%LOCALAPPDATA%\Atlasforge\pob`, falling back to the temp folder.
pub fn default_user_dir() -> PathBuf {
    std::env::var_os("LOCALAPPDATA")
        .map(PathBuf::from)
        .unwrap_or_else(std::env::temp_dir)
        .join("Atlasforge")
        .join("pob")
}

/// One running Path of Building engine.
///
/// PoB resolves its files relative to the working directory, so creating an
/// engine sets the process working directory to `engine_dir/src`. Use one
/// engine per process, and absolute paths everywhere else.
pub struct Engine {
    lua: Lua,
    search_id: u32,
    preview: Option<(String, Function)>,
    pub(crate) document: Option<crate::document::Document>,
}

impl Engine {
    pub fn simulate_rotation(&mut self, plan: &crate::Rotation) -> Result<crate::RotationResult> {
        self.preview = None;
        plan.simulate(|step, component, conditions| {
            let conditions = self.lua.to_value(conditions)?;
            let value: Value = self.call("af_hit_sample", (step.group, step.skill, component.stat_set, component.part, conditions))?;
            Ok(self.lua.from_value(value)?)
        })
    }

    pub fn base_details(&self, name: &str) -> Result<crate::BaseDetails> {
        let value: Value = self.call("af_base_details", name)?;
        Ok(self.lua.from_value(value)?)
    }

    pub fn ascendancy(&self, name: &str) -> Result<Vec<crate::AscendancyNode>> {
        let value: Value = self.call("af_ascendancy", name)?;
        Ok(self.lua.from_value(value)?)
    }

    pub fn regex_affixes(&mut self, base: &str, similar: bool) -> Result<crate::RegexAffixes> {
        let value: Value = self.call("af_regex_affixes", (base, similar))?;
        Ok(self.lua.from_value(value)?)
    }

    pub fn item_bases(&mut self, slot: Option<&str>) -> Result<Vec<String>> {
        let value: Value = self.call("af_item_bases", slot)?;
        Ok(self.lua.from_value(value)?)
    }

    pub fn item_draft(&mut self, draft: &crate::ItemDraft) -> Result<crate::ItemPreview> {
        let draft = self.lua.to_value(draft)?;
        let value: Value = self.call("af_item_draft", draft)?;
        Ok(self.lua.from_value(value)?)
    }

    pub fn rank_runes(&mut self, draft: &crate::ItemDraft, index: u32, sort: &str) -> Result<Vec<String>> {
        let draft = self.lua.to_value(draft)?;
        let value: Value = self.call("af_rank_runes", (draft, index, sort))?;
        Ok(self.lua.from_value(value)?)
    }

    pub fn compare_drop(&mut self, text: &str) -> Result<crate::DropComparison> {
        let value: Value = self.call("af_compare_drop", text)?;
        Ok(self.lua.from_value(value)?)
    }

    pub fn item_stat_gains(&mut self, slot: &str, sort: &str) -> Result<crate::ItemAdvice> {
        self.item_stat_gains_for_base(slot, sort, None)
    }

    pub fn item_stat_gains_for_base(&mut self, slot: &str, sort: &str, base: Option<&str>) -> Result<crate::ItemAdvice> {
        let value: Value = self.call("af_item_stat_gains", (slot, sort, base))?;
        Ok(self.lua.from_value(value)?)
    }

    pub fn item_catalog(&mut self, slot: &str, rare: bool, sort: &str) -> Result<Vec<crate::CatalogItem>> {
        let value: Value = self.call("af_item_catalog", (slot, rare, sort))?;
        Ok(self.lua.from_value(value)?)
    }

    pub fn catalog_tooltip(&mut self, slot: &str, name: &str, rare: bool) -> Result<ItemTooltip> {
        let value: Value = self.call("af_catalog_tooltip", (slot, name, rare))?;
        Ok(self.lua.from_value(value)?)
    }

    /// Boots PoB: loads all game data and the mod cache. Takes a few seconds.
    pub fn new(config: &EngineConfig) -> Result<Self> {
        let engine_dir = std::path::absolute(&config.engine_dir)?;
        let src_dir = engine_dir.join("src");
        if !src_dir.join("HeadlessWrapper.lua").is_file() {
            return Err(Error::EngineNotFound(engine_dir));
        }
        std::fs::create_dir_all(&config.user_dir)?;
        let user_dir = std::path::absolute(&config.user_dir)?;
        std::env::set_current_dir(&src_dir)?;

        // SAFETY: PoB is trusted code and expects the full LuaJIT standard
        // library (jit, bit, ffi, debug), as in its own runtime.
        let lua = unsafe { Lua::unsafe_new_with(StdLib::ALL, LuaOptions::default()) };

        let globals = lua.globals();
        globals.set("print", lua.create_function(|_, values: mlua::Variadic<Value>| {
            let parts = values.iter().map(Value::to_string).collect::<mlua::Result<Vec<_>>>()?;
            eprintln!("{}", parts.join("\t"));
            Ok(())
        })?)?;
        globals.set("__af_src_dir", lua_path(&src_dir))?;
        globals.set("__af_runtime_lua_dir", lua_path(&engine_dir.join("runtime").join("lua")))?;
        globals.set("__af_user_path", format!("{}/", lua_path(&user_dir)))?;
        globals.set(
            "__af_inflate",
            lua.create_function(|lua, data: mlua::LuaString| match codec::inflate(&data.as_bytes()) {
                Ok(out) => Ok(Value::String(lua.create_string(&out)?)),
                Err(_) => Ok(Value::Nil),
            })?,
        )?;
        globals.set(
            "__af_deflate",
            lua.create_function(|lua, (data, gzip): (mlua::LuaString, Option<bool>)| {
                let out = codec::deflate(&data.as_bytes(), gzip.unwrap_or(false))
                    .map_err(mlua::Error::external)?;
                lua.create_string(&out)
            })?,
        )?;
        globals.set("__af_dds_info", lua.create_function(|_, path: String| {
            let header = crate::dds::Header::read(std::fs::File::open(path)?)?;
            let (cols, rows) = header.grid();
            Ok((header.width, header.height, header.layers, cols, rows))
        })?)?;
        let started = Instant::now();
        globals.set(
            "__af_get_time",
            lua.create_function(move |_, ()| Ok(started.elapsed().as_millis() as f64))?,
        )?;

        lua.load(UTF8_SHIM).set_name("@atlasforge/utf8_shim.lua").exec()?;
        lua.load(BOOT).set_name("@atlasforge/boot.lua").exec()?;
        lua.load(API).set_name("@atlasforge/api.lua").exec()?;

        Ok(Self { lua, document: None, search_id: 0, preview: None })
    }

    /// Replaces the current build with an empty level-1 character.
    pub fn new_build(&mut self) -> Result<()> {
        self.preview = None;
        self.call("af_new_build", ())
    }

    pub fn create_build(&mut self, name: &str, class_id: u32, ascendancy: Option<&str>) -> Result<()> {
        self.preview = None;
        self.call("af_new_build", (name, class_id, ascendancy))
    }

    /// Loads build XML (as saved by PoB) and calculates it.
    pub fn load_xml(&mut self, xml: &str, name: &str) -> Result<()> {
        self.preview = None;
        self.call("af_load_xml", (xml, name))
    }

    /// Loads a build file saved by PoB and calculates it, named after the file as PoB does.
    pub fn load_file(&mut self, path: &Path) -> Result<()> {
        let xml = std::fs::read_to_string(path)?;
        let name = path.file_stem().map(|s| s.to_string_lossy().into_owned()).unwrap_or_default();
        self.load_xml(&xml, &name)
    }

    /// Loads a PoB build code (or raw build XML) and calculates it.
    pub fn load_build_code(&mut self, code: &str) -> Result<()> {
        let xml = codec::decode_build_code(code)?;
        self.load_xml(&xml, "Imported build")
    }

    /// Recalculates the current build from scratch.
    pub fn recalculate(&mut self) -> Result<()> {
        self.call("af_recalc", ())
    }

    /// The current build's calculated stats.
    pub fn stats(&mut self) -> Result<BuildStats> {
        let value: Value = self.call("af_stats", ())?;
        Ok(self.lua.from_value(value)?)
    }

    /// The passive tree the current build uses, laid out as PoB draws it.
    pub fn tree_layout(&mut self) -> Result<TreeLayout> {
        let value: Value = self.call("af_tree", ())?;
        Ok(self.lua.from_value(value)?)
    }

    pub fn latest_tree_layout(&mut self) -> Result<TreeLayout> {
        let value: Value = self.call("af_tree", (false, true))?;
        Ok(self.lua.from_value(value)?)
    }

    /// What hovering a passive node shows in PoB: its tooltip, with the stat changes from
    /// allocating or removing it and its path, and the nodes PoB highlights.
    pub fn node_preview(&mut self, id: u32) -> Result<NodePreview> {
        let value: Value = self.call("af_node_preview", id)?;
        Ok(self.lua.from_value(value)?)
    }

    /// Clicks a passive node as in PoB's tree: removes an allocated node with the nodes that
    /// depend on it, or allocates a node along its path, then recalculates. A node that needs a
    /// choice first (an attribute, a notable's variant) returns its choices until `choice` picks
    /// one by [`NodeChoice::index`]; for an allocated node, a choice switches it instead.
    pub fn toggle_node(&mut self, id: u32, choice: Option<u32>) -> Result<NodeToggle> {
        let value: Value = self.call("af_toggle_node", (id, choice))?;
        Ok(self.lua.from_value(value)?)
    }

    /// Like [`Engine::toggle_node`], picking an attribute node's attribute by name
    /// ("Strength", "Dexterity", "Intelligence"), as PoB's hotkeys do.
    pub fn toggle_node_with_attribute(&mut self, id: u32, attribute: Attribute) -> Result<NodeToggle> {
        let value: Value = self.call("af_toggle_node", (id, attribute.name()))?;
        Ok(self.lua.from_value(value)?)
    }

    pub fn optimize(&mut self, request: &crate::SearchRequest, cancel: Arc<AtomicBool>) -> Result<crate::SearchResult> {
        self.preview = None;
        self.search_id = self.search_id.wrapping_add(1);
        let cancelled = self.lua.create_function(move |_, ()| Ok(cancel.load(Ordering::Relaxed)))?;
        let search: Function = self.lua.load(include_str!("../lua/search.lua")).set_name("@atlasforge/search.lua").eval()?;
        let (result, apply): (Value, Function) = self.call("af_optimize", (self.lua.to_value(request)?, search, cancelled, self.search_id))?;
        let report: crate::SearchResult = self.lua.from_value(result)?;
        if !report.plans.is_empty() {
            self.preview = Some((self.snapshot_xml()?, apply));
        }
        Ok(report)
    }

    pub fn optimization_values(&self, request: &crate::SearchRequest) -> Result<Vec<Option<f64>>> {
        let value: Value = self.call("af_optimization_values", (self.lua.to_value(request)?, self.lua.null()))?;
        Ok(self.lua.from_value(value)?)
    }

    pub fn apply_optimization(&mut self, search_id: u32, index: u32) -> Result<()> {
        let stale = || Error::Lua("Build or search changed. Run Optimize again.".into());
        if self.search_id != search_id { return Err(stale()) }
        let (xml, apply) = self.preview.take().ok_or_else(stale)?;
        if xml != self.snapshot_xml()? { return Err(stale()) }
        if let Err(error) = apply.call::<()>(index) {
            if self.document.is_some() {
                self.restore_document()?;
            } else {
                self.load_xml(&xml, "Draft")?;
            }
            return Err(error.into())
        }
        Ok(())
    }

    pub fn snapshot_xml(&self) -> Result<String> {
        self.call("af_snapshot", ())
    }

    pub fn set_level(&mut self, level: u32) -> Result<()> {
        self.call("af_set_level", level)
    }

    pub fn change_class(&mut self, class_id: u32, ascendancy: Option<&str>) -> Result<bool> {
        self.call("af_change_class", (class_id, ascendancy))
    }

    /// PoB's "Reset Tree": removes every allocated node but the class start, then
    /// recalculates. It can be undone. Returns whether anything was allocated.
    pub fn reset_tree(&mut self) -> Result<bool> {
        self.call("af_reset_tree", ())
    }

    /// Undoes the last change to the tree (PoB's Ctrl+Z), then recalculates. Returns whether
    /// there was one.
    pub fn undo_tree(&mut self) -> Result<bool> {
        self.call("af_undo_tree", ())
    }

    /// Redoes the last undone change to the tree (PoB's Ctrl+Y), then recalculates. Returns
    /// whether there was one.
    pub fn redo_tree(&mut self) -> Result<bool> {
        self.call("af_redo_tree", ())
    }

    /// The options a node offers: attributes or a notable's variants. Empty for other nodes.
    pub fn node_choices(&mut self, id: u32) -> Result<Vec<NodeChoice>> {
        let value: Value = self.call("af_node_choices", id)?;
        Ok(self.lua.from_value(value)?)
    }

    pub fn build_url(&self, link: &str) -> Result<String> {
        self.call("af_build_url", link)
    }

    pub fn comparison_tree(&self) -> Result<TreeLayout> {
        let value: Value = self.call("af_tree", true)?;
        Ok(self.lua.from_value(value)?)
    }

    pub fn comparison_search(&self, query: &str) -> Result<Vec<u32>> {
        let value: Value = self.call("af_search_nodes", (query, true))?;
        Ok(self.lua.from_value(value)?)
    }

    pub fn price_check(&self, text: &str, league: &str, status: u32, preset: crate::TradePreset, filters: &[crate::TradeFilter]) -> Result<crate::TradeSearch> {
        let value: Value = self.call("af_trade_search", (false, "", league, status, self.lua.to_value(filters)?, self.lua.to_value(&preset)?, text))?;
        Ok(self.lua.from_value(value)?)
    }

    pub fn trade_search(&self, other: bool, slot: &str, league: &str, status: u32, preset: Option<crate::TradePreset>, filters: &[crate::TradeFilter]) -> Result<crate::TradeSearch> {
        let value: Value = self.call("af_trade_search", (other, slot, league, status, self.lua.to_value(filters)?, self.lua.to_value(&preset)?))?;
        Ok(self.lua.from_value(value)?)
    }

    pub fn compare(&mut self, view: &str, edit: crate::CompareEdit) -> Result<crate::Comparison> {
        let edit = match edit {
            crate::CompareEdit::Saved { path, name } => crate::CompareEdit::Import {
                code: std::fs::read_to_string(path)?, name,
            },
            crate::CompareEdit::Import { code, name } => crate::CompareEdit::Import {
                code: codec::decode_build_code(&code)?, name,
            },
            other => other,
        };
        let value: Value = self.call("af_compare", (view, self.lua.to_value(&edit)?))?;
        Ok(self.lua.from_value(value)?)
    }

    pub fn export_options(&self) -> Result<crate::ExportOptions> {
        let value: Value = self.call("af_export_options", ())?;
        Ok(self.lua.from_value(value)?)
    }

    pub fn export_code(&mut self, support: bool) -> Result<String> {
        let xml: String = self.call("af_export_xml", support)?;
        codec::encode_build_code(&xml)
    }

    pub fn share_site(&self, site: &str) -> Result<crate::ShareSite> {
        let value: Value = self.call("af_share_site", site)?;
        Ok(self.lua.from_value(value)?)
    }

    pub fn variants(&self) -> Result<Vec<crate::BuildVariant>> {
        let value: Value = self.call("af_variants", ())?;
        Ok(self.lua.from_value(value)?)
    }

    pub fn edit_variant(&mut self, edit: &crate::VariantEdit) -> Result<()> {
        self.call("af_edit_variant", self.lua.to_value(edit)?)
    }

    pub fn notes(&self) -> Result<Vec<crate::BuildNote>> {
        let value: Value = self.call("af_notes", ())?;
        Ok(self.lua.from_value(value)?)
    }

    pub fn edit_note(&mut self, target: &crate::NoteTarget, text: &str) -> Result<()> {
        self.call("af_edit_note", (self.lua.to_value(target)?, text))
    }

    pub fn planner_path(&self, name: &str, tree: u32) -> Result<String> {
        let filename: String = self.call("af_planner_filename", (name, tree))?;
        let dir = crate::export::planner_directory(
            dirs::document_dir(),
            dirs::home_dir().map(|home| home.join("Documents")),
        ).ok_or_else(|| crate::Error::Io("Could not locate the Documents folder.".into()))?;
        dir.join(filename).into_os_string().into_string()
            .map_err(|_| crate::Error::Io("The planner path contains invalid Unicode.".into()))
    }

    pub fn planner_files(&self, request: &crate::PlannerExport) -> Result<Vec<crate::PlannerFile>> {
        request.validate()?;
        let value: Value = self.call("af_planner_files", self.lua.to_value(request)?)?;
        Ok(self.lua.from_value(value)?)
    }

    pub fn party_exports(&mut self, code: &str) -> Result<Vec<String>> {
        let xml = codec::decode_build_code(code)?;
        let value: Value = self.call("af_party_exports", xml)?;
        Ok(self.lua.from_value(value)?)
    }

    pub fn party(&mut self, mut edit: crate::PartyEdit) -> Result<crate::Party> {
        if let crate::PartyEdit::Import { code } = &mut edit {
            *code = codec::decode_build_code(code)?;
        }
        let value: Value = self.call("af_party", self.lua.to_value(&edit)?)?;
        Ok(self.lua.from_value(value)?)
    }

    pub fn configuration(&mut self) -> Result<crate::Configuration> {
        let value: Value = self.call("af_configuration", ())?;
        Ok(self.lua.from_value(value)?)
    }

    pub fn configuration_preview(&mut self, id: &str, value: &str) -> Result<Vec<crate::StatChange>> {
        let changes: Value = self.call("af_configuration_preview", (id, value))?;
        Ok(self.lua.from_value(changes)?)
    }

    pub fn edit_configuration(&mut self, edit: &crate::ConfigEdit) -> Result<()> {
        let edit = self.lua.to_value(edit)?;
        self.call("af_edit_configuration", edit)
    }

    pub fn edit_calcs(&mut self, field: &str, value: &str) -> Result<()> {
        self.call("af_edit_calcs", (field, value))
    }

    pub fn calculations(&mut self) -> Result<crate::Calculations> {
        let value: Value = self.call("af_calculations", ())?;
        Ok(self.lua.from_value(value)?)
    }

    /// The Skills tab: every socket group of the active skill set and which one is the main skill.
    pub fn skills(&mut self) -> Result<Skills> {
        let value: Value = self.call("af_skills", ())?;
        Ok(self.lua.from_value(value)?)
    }

    /// The gems PoB's gem picker offers, by name.
    pub fn gem_list(&mut self) -> Result<Vec<GemInfo>> {
        let value: Value = self.call("af_gem_list", ())?;
        Ok(self.lua.from_value(value)?)
    }

    /// PoB's Gem Options, as saved with the build.
    pub fn gem_options(&mut self) -> Result<GemOptions> {
        let value: Value = self.call("af_gem_options", ())?;
        Ok(self.lua.from_value(value)?)
    }

    /// Changes PoB's Gem Options; returns them as PoB keeps them (quality is capped at 23).
    pub fn set_gem_options(&mut self, options: &GemOptions) -> Result<GemOptions> {
        let options = self.lua.to_value(options)?;
        let value: Value = self.call("af_set_gem_options", options)?;
        Ok(self.lua.from_value(value)?)
    }

    /// What each support (or, with `supports` false, each skill gem) would do to the sort stat if
    /// it were added to `group`, as PoB's gem picker works it out.
    pub fn rank_gems(&mut self, group: impl Into<Option<u32>>, supports: bool) -> Result<GemRanking> {
        let value: Value = self.call("af_rank_gems", (group.into(), supports))?;
        Ok(self.lua.from_value(value)?)
    }

    /// PoB's tooltip for a gem, as its Skills tab shows it on hover.
    pub fn gem_tooltip(&mut self, gem: &GemRef) -> Result<GemTooltip> {
        let gem = self.lua.to_value(gem)?;
        let value: Value = self.call("af_gem_tooltip", gem)?;
        Ok(self.lua.from_value(value)?)
    }

    /// Makes a change on the Skills tab as PoB's controls do, then recalculates. Every change can
    /// be undone with [`SkillEdit::Undo`].
    pub fn edit_skills(&mut self, edit: &SkillEdit) -> Result<SkillEditResult> {
        let edit = self.lua.to_value(edit)?;
        let value: Value = self.call("af_edit_skills", edit)?;
        Ok(self.lua.from_value(value)?)
    }

    /// The Items tab: the active item set's slots and the build's items.
    pub fn items(&mut self) -> Result<Items> {
        let value: Value = self.call("af_items", ())?;
        Ok(self.lua.from_value(value)?)
    }

    /// PoB's tooltip for an item, as hovering it on the Items tab shows it, with what equipping it
    /// would change.
    pub fn item_tooltip(&mut self, item: &ItemRef) -> Result<ItemTooltip> {
        let item = self.lua.to_value(item)?;
        let value: Value = self.call("af_item_tooltip", item)?;
        Ok(self.lua.from_value(value)?)
    }

    /// Makes a change on the Items tab as PoB's controls do, then recalculates. Every change can be
    /// undone with [`ItemEdit::Undo`].
    pub fn edit_items(&mut self, edit: &ItemEdit) -> Result<ItemEditResult> {
        let edit = self.lua.to_value(edit)?;
        let value: Value = self.call("af_edit_items", edit)?;
        Ok(self.lua.from_value(value)?)
    }

    /// The nodes PoB's tree search highlights: every word of `query` (or "quoted phrase") must
    /// appear in a node's name, stats, modifiers, type or ascendancy. Empty for an empty query.
    pub fn search_nodes(&mut self, query: &str) -> Result<Vec<u32>> {
        let value: Value = self.call("af_search_nodes", query)?;
        Ok(self.lua.from_value(value)?)
    }

    /// The passive nodes the current build has allocated.
    pub fn tree_allocation(&mut self) -> Result<TreeAllocation> {
        let value: Value = self.call("af_allocation", ())?;
        Ok(self.lua.from_value(value)?)
    }

    /// Bytes currently used by the Lua heap (the engine's data and state).
    pub fn lua_memory_bytes(&self) -> usize {
        self.lua.used_memory()
    }

    /// Runs a full garbage collection. PoB lets garbage grow to 4x before
    /// collecting, so call this after big one-off work like loading a build.
    pub fn collect_garbage(&self) -> Result<()> {
        Ok(self.lua.gc_collect()?)
    }

    /// Runs a Lua chunk inside the engine and returns its results as text. For debugging
    /// differences from PoB; apps go through the typed methods above.
    pub fn eval(&self, chunk: &str) -> Result<String> {
        let values: mlua::MultiValue = self.lua.load(chunk).set_name("=eval").eval()?;
        Ok(values
            .iter()
            .map(|v| v.to_string().unwrap_or_else(|_| format!("{v:?}")))
            .collect::<Vec<_>>()
            .join("\t"))
    }

    fn call<A: IntoLuaMulti, R: FromLuaMulti>(&self, name: &str, args: A) -> Result<R> {
        let func: Function = self.lua.globals().get(name)?;
        Ok(func.call(args)?)
    }
}

/// Lua-friendly path: forward slashes, no trailing separator.
fn lua_path(path: &Path) -> String {
    path.to_string_lossy().replace('\\', "/").trim_end_matches('/').to_owned()
}
