//! Wraeforge core: runs the Path of Building (PoE2) calculation engine
//! headless inside Rust, and exposes builds and their stats as plain data.
//!
//! - [`Engine`] owns one Lua state running PoB. It is not thread-safe and
//!   changes the process working directory, so use one per process.
//! - [`EngineHandle`] runs an `Engine` on its own thread and is what apps
//!   (the desktop UI, the MCP server) should use.

mod calcs;
pub mod dds;
mod document;
pub use document::{create_build_file, update_build_file, DocumentSource};
pub use calcs::*;
mod codec;
mod compare;
mod party;
pub use party::*;
pub use compare::*;
mod configuration;
pub use configuration::*;
mod crafting;
pub use crafting::*;
pub use items::{CatalogItem, DropComparison, DropOption, ItemAdvice, ItemMetric, ItemStatGain};
mod engine;
mod export;
pub use export::*;
mod error;
mod handle;
mod items;
mod optimizer;
pub use optimizer::*;
mod planning;
pub use planning::*;
mod saved_builds;
mod skills;
mod stats;
mod tree;

pub use codec::{decode_build_code, encode_build_code};
pub use engine::{default_engine_dir, default_user_dir, engine_snapshot, installed_engine_dir, Engine, EngineConfig};
pub use error::{Error, Result};
pub use handle::EngineHandle;
pub use items::{ItemComparison, ItemEdit, ItemEditResult, ItemEntry, ItemRef, ItemSet, ItemSlot, ItemSummary, ItemTooltip, Items};
pub use saved_builds::{build_libraries, list_saved_builds, pob_build_dir, BuildLibrary, SavedBuild};
pub use skills::{
    ColorRun, Corruption, DefaultGemLevel, Gem, GrantedBy, GemBackground, GemInfo, GemOptions, GemRanking, GemRef, GemTooltip, GroupSkill, RankedGem,
    SkillEdit, SkillEditResult, TooltipLine,
    Skills, SocketGroup, Spirit, SupportFilter, WeaponSet,
};
pub use stats::{BuildStats, CharacterInfo, DisplayStat};
pub use tree::{
    AllocatedNode, AscendancyArt, Attribute, ChosenNode, ClassArt, ClassBackground, Decoration, NodeFrames, NodeChoice, NodePreview, NodeToggle, NodeTooltip, PassivePoints, PointCount, Sprite, StatChange,
    LineState, TreeAllocation, TreeConnector, TreeLayout, TreeNode,
};
