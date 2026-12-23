# Wraeforge for PoE2

Formerly **Atlasforge**. Existing builds stay in `Documents\Atlasforge\Builds`. Older Windows releases still use the Atlasforge name.

[Wraeforge](https://wraeforge.jandavidhoffmann.com/) is a free, open-source **Path of Exile 2 build planner and optimizer for Windows**. Import a PoB build, compare drops and rank passive paths and support gems with the Path of Building Community engine. You can also build vendor searches and check trade prices without loading a build.

**[Download for Windows x64](https://github.com/janhoff2000/wraeforge/releases/latest)** · [PoE2 build guides](https://wraeforge.jandavidhoffmann.com/#guides) · [Report a bug or suggest a feature](https://github.com/janhoff2000/wraeforge/issues/new/choose) · [Contribute](CONTRIBUTING.md)

![Level 61 Duelist overview with equipment, skills, key passives and character stats](website/public/home.webp)

Wraeforge includes an **[MCP server for AI assistants](https://wraeforge.jandavidhoffmann.com/poe2-mcp-server/)**. Open **AI assistants** to connect your go-to assistant, then ask questions about your saved build, like “How can I improve my cold resistance without losing Worldcutter damage?”

## Getting started

Download the file ending in `-setup.exe`. Wraeforge includes the [Path of Building for PoE2](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2) calculation engine. If Atlasforge 0.1.8 or earlier reports **Unexpected update location** after the rename, use the full installer once.

Select **Create build** to start fresh or **Open build** to load a save, PoB code or link. Wraeforge autosaves your edits and keeps original PoB saves intact.

## Should you equip that drop?

Hover over an identified item in PoE2 and press **Ctrl+C**. In Wraeforge, open **Items → Compare drop**. Use **Ctrl+V** to try another item. Use English item text for comparisons and price checks.

![Comparing Storm Band with the equipped ring and checking the Lightning Resistance warning](website/public/compare-drop.webp)

Try **Ring 1** and **Ring 2** before deciding. In this example, replacing one ring would cost you Lightning Resistance. The other swap avoids that warning. Expand **All stat changes** for the full comparison. **Equip in build** applies the swap to your planner, or you can switch to **Price check** without copying the item again.

[Walk through a ring comparison](https://wraeforge.jandavidhoffmann.com/poe2-compare-drops/)

## Find the stats your build needs

Select an equipment slot in **Items → Stats to look for**. **Your build** ranks prefixes and suffixes using PoB estimates, your character level, skill scaling, resistance gaps and unmet requirements. Priority labels explain why a modifier ranks higher. Even an empty slot works. **Automatic** picks a sample base you can change without equipping anything.

Select the modifiers you want and choose **Copy regex** to highlight matching items in a shop or your stash. To build a search from scratch, open **Regex → Vendor**. For boots, choose **movement speed** and **maximum Life**. **Match all** requires both, while **Match any** highlights either.

Use **Waystones** to exclude dangerous modifiers, **Tablets** to filter encounters and uses, **Relics** to combine prefixes and suffixes, or **Items** to search by base and minimum rolls. Save favorites and share profiles for searches you reuse.

[Choose gear stats for your build](https://wraeforge.jandavidhoffmann.com/poe2-gear-stats/) · [Build a vendor or stash search](https://wraeforge.jandavidhoffmann.com/poe2-regex/)

## Check a price on PoE2 Trade

Paste a copied item in **Trade → Price check**, choose your league and select **Open trade search**. **Comparable** starts with the same base and supported rolls within 15% of yours. For example, +90 maximum Life on an Iron Ring becomes +77 to +103.

![Price check for an Iron Ring with adjustable Life and resistance ranges](website/public/price-check.webp)

Choose **Exact** for tighter matches. If results are scarce, uncheck a less important stat or try **Similar**. Compare several listings before setting a price. These are asking prices and may differ from actual sales.

[Walk through a price check](https://wraeforge.jandavidhoffmann.com/poe2-price-check/)

## One build, multiple variants

Use **Variants** to keep leveling stages, budget gear and bossing setups in one build. Duplicate a variant to try changes safely. Switching variants updates your gear, runes, skills, passive tree, configuration and stats together.

Set guide levels such as **1–20** and **21–40** to combine compatible stages in one PoE2 `.build` file. Leave the levels blank to export an alternative separately.

## What you can do

| Screen | Features |
| --- | --- |
| **Home** | Review your main skill, gear, key passives and stats at a glance. |
| **Tree** | Search passives, preview stat changes and plan weapon sets. |
| **Skills & Items** | Compare supports and drops, edit gear and runes, and see suggested prefixes and suffixes for each slot. |
| **Notes** | Write formatted guides. Shift + right-click a passive, gem or equipment slot to add an in-game tip. |
| **Configuration** | Apply campaign presets, adjust quest rewards and buffs, or save your own preset. |
| **Calculators** | See how your damage and defences are calculated. |
| **Compare** | Compare builds side by side and overlay matching tree versions. |
| **Optimize** | Compare ranked plans for passives and supports. Lock gems, limit tiers and opt into Lineage gems. |
| **Regex** | Build and save searches for vendors, waystones, tablets, relics and items. |
| **Trade** | Check asking prices for a drop or find gear like an equipped item. |
| **Party** | Import a support build to see how party effects change your stats. |
| **Export build** | Share a PoB code or link, or save a guide to the detected PoE2 planner folder. |

## Find similar gear on PoE2 Trade

Open **Trade → Buy similar** and pick an equipped item. You can also start from **Items** or the item on the right in **Compare**. Enter your league.

- **Exact** keeps the base and matches supported rolls. Listings can have extra modifiers.
- **Similar** allows other bases and lowers minimum rolls by 25%.
- **Budget** starts with a 10 Exalted Orb price cap. Change it to fit your budget.

Adjust the modifiers you care about, then choose **Open trade search** to see listings on the official Path of Exile 2 Trade site or **Copy trade URL** to share the search.

[See the trade filters and an example search](https://wraeforge.jandavidhoffmann.com/poe2-trade-search/)

## Plan your next upgrade

![A Duelist’s allocated passive path with character stats on the right](website/public/tree.webp)

Hover over a passive to preview how it would change your stats before spending a point.

![Support gem search settings for Parry in Optimize](website/public/optimize.webp)

Compare ranked plans with your current build and review the exact gem changes before applying one.

Wraeforge checks for updates automatically. You can also select **Check for updates** in the sidebar.

## Contributing

Bug reports, ideas and pull requests are welcome. The maintainer decides what ships
and how the app looks and works. Before taking on a larger change, read
[how decisions are made](CONTRIBUTING.md#how-decisions-are-made) and open an issue to discuss it.

---

Wraeforge is in early development and is not affiliated with Grinding Gear Games or the Path of Building Community.

[MIT license](LICENSE) · [Third-party credits and licenses](THIRD_PARTY.md)
