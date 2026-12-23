import { expect, test, type Page } from "@playwright/test";
import { readFileSync } from "node:fs";
import type { TreeLayout } from "../src/engine";

const code = readFileSync("e2e/duelist.pob", "utf8").trim();

async function capture(page: Page, step: string, keepPointer = false) {
  const info = test.info();
  const file = `${step}-${info.project.name}.png`;
  if (!keepPointer) await page.mouse.move(0, 0);
  await page.evaluate(() => document.fonts.ready);
  if (!info.project.metadata.review) return;
  await page.screenshot({ path: info.outputPath(file), animations: "disabled" });
  await info.attach(file, { path: info.outputPath(file), contentType: "image/png" });
}

test.beforeEach(async ({ page }) => {
  if (test.info().tags.includes("@supports")) {
    await page.route("**/review/data.json", async route => {
      const response = await route.fetch();
      const data = await response.json();
      await route.fulfill({ response, json: { ...data, skills: data.supported } });
    });
  }
  await page.goto("/");
  await expect(page.getByText("Duelist 1.0", { exact: true })).toBeVisible();
  await capture(page, "library");
  await page.getByRole("button", { name: "Paste build code" }).click();
  await page.getByLabel("Build code", { exact: true }).fill(code);
  await page.getByRole("button", { name: "Load build", exact: true }).click();
  await expect(page.getByRole("main", { name: "Home" })).toBeVisible();
  await expect(page.getByLabel("Skill the stats are for")).toContainText("Parry");

  // Wait for the class artwork to be drawn, not just for React to mount a blank canvas.
  const portrait = page.getByRole("navigation").locator("canvas");
  await expect.poll(() => portrait.evaluate((canvas: HTMLCanvasElement) =>
    canvas.getContext("2d")?.getImageData(0, 0, canvas.width, canvas.height).data.some(v => v > 0),
  )).toBe(true);
});

test.afterEach(async ({ page }) => {
  expect(await page.evaluate(() => Reflect.get(window, "unexpected"))).toEqual([]);
  expect(await page.pageErrors()).toEqual([]);
});

test("Import the 1.0 Duelist build", async ({ page }) => {
  const home = page.getByRole("main", { name: "Home" });
  await expect(home.getByText("Master at Arms", { exact: true })).toBeVisible();
  await expect(home.getByLabel("Passive points")).toContainText("84 spent");
  await expect(home.getByText("Herald of Blood", { exact: true })).toBeVisible();
  await expect(page.getByLabel("Character stats")).toContainText("1,817");
  await capture(page, "home");
});

test("Show gem tiers in the skill list and details", { tag: "@supports" }, async ({ page }) => {
  await page.getByRole("navigation").getByRole("button", { name: "Skills", exact: true }).click();
  const list = page.getByRole("complementary", { name: "Skills" });
  const row = list.getByRole("button", { name: /Herald of Blood/ });
  await expect(row).toContainText("Lv 12 · Tier 4");
  await expect(row).toContainText("1 support · T1");
  await expect(list.getByRole("button", { name: /Parry/ })).not.toContainText("Tier");
  await row.getByText("1 support · T1").hover();
  await expect(page.getByRole("tooltip", { name: "Brutality I · Tier 1" })).toBeVisible();
  await row.click();
  await expect(page.getByText("Tier 4 · Requires character level 46")).toBeVisible();
  await expect(page.getByRole("listitem").filter({ hasText: "Brutality I" }).last()).toContainText("Tier 1");
  await capture(page, "skills");
});

test("Delete a filtered inventory row and undo", async ({ page }) => {
  await page.getByRole("navigation").getByRole("button", { name: "Items", exact: true }).click();
  const inventory = page.getByRole("button", { name: /^Inventory \(/ });
  await inventory.click();
  const list = page.getByRole("list", { name: "Inventory items" });
  const rows = list.getByRole("listitem");
  const count = await rows.count();
  expect(count).toBeGreaterThan(1);
  await expect(list.getByRole("button", { name: /^Delete / })).toHaveCount(count);
  await page.getByLabel("Search inventory").fill("Phoenix Dome");
  await expect(rows).toHaveCount(1);
  const remove = list.getByRole("button", { name: /Delete Phoenix Dome/ });
  await remove.scrollIntoViewIfNeeded();
  await capture(page, "inventory");
  await remove.click();
  await expect(inventory).toHaveText(`Inventory (${count - 1})`);
  await expect(remove).toHaveCount(0);
  await page.getByRole("button", { name: "Undo", exact: true }).click();
  await expect(inventory).toHaveText(`Inventory (${count})`);
  await expect(remove).toBeVisible();
});

test("Price check opens comparable listings and switches to equipped gear", async ({ page, context }) => {
  await context.grantPermissions(["clipboard-read", "clipboard-write"]);
  const { drop_text, prices } = JSON.parse(readFileSync("node_modules/.cache/wraeforge/data.json", "utf8"));
  await page.evaluate(text => navigator.clipboard.writeText(text), drop_text);
  await page.getByRole("navigation").getByRole("button", { name: "Trade", exact: true }).click();
  await page.getByRole("button", { name: "Paste item" }).click();
  await expect(page.getByRole("radio", { name: "Comparable" })).toBeChecked();
  const min = page.getByLabel("+90 to maximum Life min");
  await expect(min).toHaveValue("77");
  await expect(page.getByLabel("+90 to maximum Life max")).toHaveValue("103");
  await capture(page, "price-check");
  await page.getByRole("button", { name: "Open trade search" }).click();
  await expect.poll(() => page.evaluate(() => Reflect.get(window, "openedTrade"))).toBe(prices.Comparable.url);
  await page.getByRole("radio", { name: "Exact" }).click();
  await expect(min).toHaveValue("90");
  await page.getByLabel("League", { exact: true }).fill("Hardcore");
  await page.getByRole("radio", { name: "Buy similar" }).click();
  await expect(page.getByLabel("League", { exact: true })).toHaveValue("Hardcore");
  await expect(page.getByLabel("+145 to maximum Life min")).toBeVisible();
  await page.getByRole("radio", { name: "Price check" }).click();
  await page.getByRole("button", { name: "Clear", exact: true }).click();
  await page.keyboard.press("Control+v");
  await expect(min).toHaveValue("77");
});

test("Search PoE 2 Trade for equipped gear", async ({ page }) => {
  await page.getByRole("navigation").getByRole("button", { name: "Items", exact: true }).click();
  await page.getByRole("button", { name: "Buy similar" }).click();
  const dialog = page.getByRole("dialog", { name: "Buy similar" });
  await expect(dialog.getByLabel("League")).toHaveValue("Standard");
  const open = dialog.getByRole("button", { name: "Open trade search" });
  await expect(dialog.getByRole("radio", { name: "Similar" })).toBeChecked();
  for (const [name, rule] of [["Exact", "both limits"], ["Similar", "25%"], ["Budget", "10 Exalted Orbs"]]) {
    await dialog.getByRole("radio", { name }).hover();
    await expect(page.getByRole("tooltip").filter({ hasText: rule })).toBeVisible();
  }
  const base = dialog.getByRole("checkbox", { name: /Use specific base/ });
  await expect(base).not.toBeChecked();
  await dialog.getByRole("radio", { name: "Exact" }).click();
  await expect(base).toBeChecked();
  await expect(dialog.getByLabel("+145 to maximum Life max")).toHaveValue("145");
  await dialog.getByRole("radio", { name: "Budget" }).click();
  await expect(dialog.getByLabel("Max price (Exalted Orbs) max")).toHaveValue("10");
  await expect(dialog.getByRole("columnheader")).toHaveText(["Equipped item", "Search min", "Search max"]);
  const life = dialog.getByRole("row").filter({ hasText: "+145 to maximum Life" });
  await expect(life.getByRole("cell").nth(1).getByRole("spinbutton")).toHaveValue("87");
  await expect(dialog.getByRole("row").filter({ hasText: "Max price" }).getByRole("cell").nth(2).getByRole("spinbutton")).toHaveValue("10");
  await expect(base).not.toBeChecked();
  await expect(open).toBeEnabled();
  await expect(open).toBeInViewport({ ratio: 1 });
  await capture(page, "trade");
  await open.click();
  await expect.poll(() => page.evaluate(() => Reflect.get(window, "openedTrade")))
    .toContain("https://www.pathofexile.com/trade2/search/poe2/Standard/");
});

test("Allocate one passive and undo it", async ({ page }) => {
  await page.getByRole("navigation").getByRole("button", { name: "Tree", exact: true }).click();
  const tree = page.getByRole("main", { name: "Tree" });
  const points = tree.getByLabel("Passive points");
  const undo = tree.getByRole("button", { name: "Undo", exact: true });
  const redo = tree.getByRole("button", { name: "Redo", exact: true });
  await expect(points).toContainText("84 spent");
  await expect(undo).toBeDisabled();
  await expect(redo).toBeDisabled();

  const canvas = tree.getByLabel("Passive tree", { exact: true });
  const { nodes }: TreeLayout = await (await page.request.get("/review/layout.json")).json();
  const node = nodes.find(n => n.id === 97);
  if (!node) throw new Error("Missing Duelist Attack Speed passive");
  const box = await canvas.boundingBox();
  if (!box) throw new Error("Passive tree did not render");

  // Project the node into the initial fit-to-tree view. Zoom around it using the mouse.
  const xs = nodes.map(n => n.x);
  const ys = nodes.map(n => n.y);
  const width = Math.max(...xs) - Math.min(...xs);
  const height = Math.max(...ys) - Math.min(...ys);
  const scale = 0.95 * Math.min(box.width / width, box.height / height);
  const x = box.x + box.width / 2 + (node.x - Math.min(...xs) - width / 2) * scale;
  const y = box.y + box.height / 2 + (node.y - Math.min(...ys) - height / 2) * scale;
  await page.mouse.move(Math.round(x), Math.round(y));
  await page.mouse.wheel(0, -1800);
  await capture(page, "tree");
  await page.mouse.move(Math.round(x), Math.round(y));
  await expect(tree.getByText("Attack Speed", { exact: true })).toBeVisible();
  await page.mouse.click(Math.round(x), Math.round(y));
  await expect(points).toContainText("85 spent");
  await expect(undo).toBeEnabled();
  await capture(page, "allocated");
  await undo.click();
  await expect(points).toContainText("84 spent");
  await expect(undo).toBeDisabled();
  await expect(redo).toBeEnabled();
  await capture(page, "undo");
});

test("Compare, Optimize and Regex center within the workspace", async ({ page }) => {
  for (const [tab, title] of [["Compare", "Compare builds"], ["Optimize", "Optimize"], ["Regex", "Vendor regex"]]) {
    await page.getByRole("navigation").getByRole("button", { name: tab, exact: true }).click();
    const heading = page.getByRole("main", { name: tab }).getByRole("heading", { name: title, exact: true });
    await expect(heading).toBeVisible();
    const margins = await heading.evaluate(element => {
      const viewport = element.closest('[data-slot="scroll-area-viewport"]')!.getBoundingClientRect();
      const content = element.closest("section")!.getBoundingClientRect();
      return [content.left - viewport.left, viewport.right - content.right];
    });
    expect(margins[0]).toBeGreaterThanOrEqual(23);
    expect(Math.abs(margins[0] - margins[1])).toBeLessThan(1);
    await capture(page, tab.toLowerCase());
  }
});

test("Refine switches the passive budget to refunds", async ({ page }) => {
  await page.getByRole("navigation").getByRole("button", { name: "Optimize" }).click();
  const optimize = page.getByRole("main", { name: "Optimize" });
  const strategy = optimize.getByRole("radiogroup", { name: "Passive strategy" });
  const spend = optimize.getByRole("heading", { name: "Points to spend" });
  await expect(strategy.getByRole("radio", { name: "Extend" })).toBeChecked();
  await expect(spend).toBeVisible();

  const refine = strategy.getByRole("radio", { name: "Refine" });
  await strategy.evaluate(element => element.scrollIntoView({ block: "start" }));
  await capture(page, "extend");
  await refine.click();
  await expect(refine).toBeChecked();
  await expect(spend).toHaveCount(0);
  const refunds = optimize.getByRole("heading", { name: "Maximum refunds" });
  await expect(refunds).toBeVisible();
  await strategy.evaluate(element => element.scrollIntoView({ block: "start" }));
  await expect(refine).toBeInViewport();
  await expect(refunds).toBeInViewport();
  await capture(page, "refine");
});

test("Connect a local AI assistant", async ({ page }) => {
  const trigger = page.getByRole("button", { name: "AI assistants" });
  await trigger.click();
  const dialog = page.getByRole("dialog", { name: "Connect an AI assistant" });
  const path = String.raw`C:\Users\O'Neil\PoE2 Wraeforge\atlasforge-mcp.exe`;
  const quoted = "'" + path.replaceAll("'", "''") + "'";
  await expect(dialog.getByText(path, { exact: true })).toBeVisible();
  await expect(dialog.getByText("codex mcp add wraeforge -- " + quoted)).toBeVisible();
  await capture(page, "assistant");
  await dialog.getByRole("radio", { name: "Claude Desktop" }).click();
  await expect(dialog.getByText(JSON.stringify({ mcpServers: { wraeforge: { command: path } } }, null, 2))).toBeVisible();
  await dialog.getByRole("radio", { name: "Claude Code" }).click();
  await expect(dialog.getByText("claude mcp add --transport stdio --scope user wraeforge -- " + quoted)).toBeVisible();
  await dialog.getByRole("radio", { name: "Gemini CLI" }).click();
  await expect(dialog.getByText("gemini mcp add --scope user wraeforge " + quoted)).toBeVisible();
  await page.evaluate(() => {
    Object.defineProperty(navigator, "clipboard", { value: {
      writeText: async (value: string) => { Reflect.set(window, "copiedCommand", value); },
    } });
  });
  const copy = dialog.getByRole("button", { name: "Copy PowerShell command" });
  await expect(copy).toHaveText("");
  await copy.click();
  await expect(dialog.getByRole("button", { name: "Copied PowerShell command" })).toHaveText("");
  expect(await page.evaluate(() => Reflect.get(window, "copiedCommand"))).toBe("gemini mcp add --scope user wraeforge " + quoted);
  await page.keyboard.press("Escape");
  await expect(trigger).toBeFocused();
});

test("Rename from the header and library without changing the open build", async ({ page }) => {
  const dialog = page.getByRole("dialog", { name: "Rename build" });
  const input = dialog.getByLabel("Build name");
  await page.getByRole("button", { name: "Rename current build" }).click();
  await expect(input).toHaveValue("Imported build");
  await input.fill("   ");
  await expect(dialog.getByRole("button", { name: "Rename" })).toBeDisabled();
  await input.fill("Duelist 1.0");
  await input.press("Enter");
  await expect(dialog.getByRole("alert")).toContainText("already exists");
  await input.fill("League starter");
  await input.press("Enter");
  await expect(page.getByRole("heading", { name: "League starter", exact: true })).toBeVisible();
  await page.getByRole("navigation").getByRole("button", { name: "Open build", exact: true }).click();
  await page.getByRole("button", { name: "Rename Duelist 1.0 in Wraeforge" }).click();
  await input.fill("Another build");
  await dialog.getByRole("button", { name: "Rename" }).click();
  await expect(page.getByRole("button", { name: "Rename Another build in Wraeforge" })).toBeVisible();
  await expect(page.getByRole("heading", { name: "League starter", exact: true })).toBeVisible();
  await page.getByRole("button", { name: "Rename League starter in Wraeforge" }).click();
  await capture(page, "rename");
  await input.fill("Final build");
  await input.press("Enter");
  await expect(page.getByRole("heading", { name: "Final build", exact: true })).toBeVisible();
  await expect(page.getByRole("button", { name: "Rename Final build in Wraeforge" })).toBeVisible();
});

test("Assistant save approval", async ({ page }) => {
  const cases = [
    [1, "AI - Duelist.xml", "Save build", null],
    [2, "Duelist 1.0.xml", "Escape", null],
    [3, "Imported build.xml", "Replace build", "Imported build.xml"],
    [4, "Duelist 1.0.xml", "Replace build", "Imported build.xml"],
    [5, "AI - Duelist (2).xml", "Save and open", "AI - Duelist (2).xml"],
  ] as const;
  for (const [id, destination, action, opened] of cases) {
    await page.evaluate(({ id, destination }) => {
      Reflect.get(window, "requestSave")({
        id,
        request: {
          destination,
          replace_library: destination.startsWith("AI -") ? null : "Wraeforge",
          character: "Level 50 Duelist\nMain skill: Parry",
        },
      });
    }, { id, destination });
    const dialog = page.getByRole("dialog");
    await expect(dialog.getByText(destination)).toBeVisible();
    await expect(dialog.getByRole("button", { name: "Cancel" })).toBeFocused();
    if (id === 1 || id === 3) await capture(page, id === 1 ? "save" : "replace");
    if (action === "Escape") await page.keyboard.press("Escape");
    else await dialog.getByRole("button", { name: action }).click();
    await expect(dialog).toHaveCount(0);
    expect(await page.evaluate(() => Reflect.get(window, "saveAnswer"))).toEqual([id, action !== "Escape"]);
    expect(await page.evaluate(() => Reflect.get(window, "openedPath") ?? null)).toEqual(opened);
  }
  await expect(page.getByText("AI - Duelist (2)", { exact: true }).first()).toBeVisible();
});

test("Filled rune sockets show their effects", async ({ page }) => {
  await page.getByRole("navigation").getByRole("button", { name: "Items", exact: true }).click();
  const armour = page.getByRole("button", { name: /^Body Armour:/ });
  await armour.click();
  const sockets = page.getByRole("list", { name: "Rune sockets" });
  await sockets.scrollIntoViewIfNeeded();
  const socket = sockets.getByRole("listitem").first();
  await socket.hover();
  const tip = page.getByRole("tooltip", { name: /^Greater Glacial Rune/ });
  await expect(tip).toContainText("Greater Glacial Rune");
  await expect(tip).toContainText("Requires: Level 30");
  await expect(tip).toContainText("Cold Resistance");
  await capture(page, "rune", true);

  await page.keyboard.press("Escape");
  await page.mouse.move(0, 0);
  await expect(tip).toHaveCount(0);
  await socket.focus();
  await page.keyboard.press("Tab");
  await expect(page.getByRole("tooltip", { name: /^Lesser Glacial Rune/ })).toBeVisible();
  await page.keyboard.press("Shift+Tab");
  await expect(socket).toBeFocused();

  await expect(tip).toContainText("Greater Glacial Rune");
  await page.keyboard.press("Escape");
  await expect(tip).toHaveCount(0);
  await armour.locator('[data-slot="tooltip-trigger"]').first().hover();
  await expect(tip).toContainText("Greater Glacial Rune");
});

test("Empty weapon advice previews bases without equipping them", async ({ page }) => {
  await page.getByRole("navigation").getByRole("button", { name: "Items", exact: true }).click();
  const slot = page.getByRole("button", { name: "Weapon 1: empty", exact: true });
  await slot.click();
  await capture(page, "empty-weapon");
  await page.getByRole("button", { name: "Stats to look for" }).click();
  const dialog = page.getByRole("dialog");
  await expect(dialog.getByRole("checkbox", { checked: true }).first()).toBeVisible();
  await expect(dialog.getByText(/Testing modifiers on/)).toContainText("Blades of the Blackguard");
  await expect(dialog.getByRole("button", { name: "Help for equipped item" })).toHaveCount(0);
  await capture(page, "empty-advice");
  await dialog.getByRole("button", { name: "Help for optimization goal" }).hover();
  await expect(page.getByRole("tooltip", { name: "Choose a single stat" })).toBeVisible();
  const baseHelp = dialog.getByRole("button", { name: "Help for preview base" });
  await baseHelp.hover();
  await expect(page.getByRole("tooltip", { name: "Automatic picks a sample base" })).toBeVisible();
  await capture(page, "preview-base-help");
  await baseHelp.click();
  await expect(page.getByRole("dialog").filter({ hasText: "Automatic picks a sample base" }).last()).toBeVisible();
  await page.keyboard.press("Escape");
  await dialog.getByRole("button", { name: /Preview base/ }).click();
  await page.getByPlaceholder("Search bases…").fill("Piercing Crossbow");
  await page.getByRole("option", { name: "Piercing Crossbow", exact: true }).click();
  await expect(dialog.getByText(/Testing modifiers on/)).toContainText("Piercing Crossbow");
  await expect(dialog.getByRole("button", { name: "Copy regex" })).toBeEnabled();
  await dialog.getByRole("button", { name: "Close", exact: true }).click();
  await expect(slot).toBeVisible();
  await expect(page.getByText("Nothing equipped here")).toBeVisible();
});

test("Vendor regex from gear and custom stats", async ({ page, context }) => {
  await context.grantPermissions(["clipboard-read", "clipboard-write"]);
  const nav = page.getByRole("navigation");
  await nav.getByRole("button", { name: "Items", exact: true }).click();
  await page.getByRole("button", { name: "Stats to look for" }).click();
  const dialog = page.getByRole("dialog");
  await expect(dialog.getByRole("checkbox", { checked: true }).first()).toBeVisible();
  await expect(dialog.getByRole("heading", { name: "Prefixes" })).toBeVisible();
  await expect(dialog.getByRole("heading", { name: "Suffixes" })).toBeVisible();
  await expect(dialog.getByText(/Estimated item level 61/)).toBeAttached();
  await expect(dialog.getByText("Priority · Elemental resistance gap").first()).toBeVisible();
  await expect(dialog.locator("code")).toHaveText('"(ld|os) res|\\d.+m life"');
  await capture(page, "gear-regex");
  await dialog.getByRole("button", { name: "Help for equipped item" }).hover();
  await expect(page.getByRole("tooltip")).toContainText("Phoenix Dome equipped in Helmet");
  await expect(page.getByRole("tooltip")).toContainText("Goliath Greathelm base");
  await capture(page, "equipped-item-help", true);
  await dialog.getByRole("heading", { name: "Prefixes" }).hover();
  await expect(page.getByRole("tooltip")).toHaveCount(0);
  await expect(dialog).toBeVisible();
  await dialog.getByRole("button", { name: "Copy regex" }).click();
  await expect(dialog.getByText("Copied", { exact: true })).toBeVisible();
  expect(await page.evaluate(() => navigator.clipboard.readText())).toBe(await dialog.locator("code").innerText());
  await page.keyboard.press("Escape");
  await nav.getByRole("button", { name: "Regex", exact: true }).click();
  await page.getByRole("button", { name: "movement speed", exact: true }).click();
  const search = page.getByLabel("Find or add a stat");
  await search.fill("maximum life");
  const height = await search.evaluate(element => element.getBoundingClientRect().height);
  for (const name of ["Add phrase", "Clear"]) {
    const button = page.getByRole("button", { name, exact: true });
    expect(await button.evaluate(element => element.getBoundingClientRect().height)).toBe(height);
  }
  await page.getByRole("button", { name: "Add phrase" }).click();
  await page.getByRole("radio", { name: "Match all" }).click();
  await page.getByRole("button", { name: "Copy regex" }).click();
  await expect(page.getByText("Copied", { exact: true })).toBeVisible();
  expect(await page.evaluate(() => navigator.clipboard.readText())).toBe('"\\d+% i.+mov" "\\d.+m life"');
  await capture(page, "vendor-regex");
});

test("Compare drop checks both rings before changing gear", async ({ page, context }) => {
  await context.grantPermissions(["clipboard-read", "clipboard-write"]);
  const { drop_text } = JSON.parse(readFileSync("node_modules/.cache/wraeforge/data.json", "utf8"));
  await page.evaluate(text => navigator.clipboard.writeText(text), drop_text);
  await page.getByRole("navigation").getByRole("button", { name: "Items", exact: true }).click();
  const inventory = page.getByRole("button", { name: /^Inventory \(/ });
  const count = await inventory.innerText();
  const compare = page.getByRole("button", { name: "Compare drop" });
  const fire = await page.getByText("Fire", { exact: true }).first().evaluate(el => getComputedStyle(el).color);
  const intelligence = await page.getByText("Intelligence", { exact: true }).first().evaluate(el => getComputedStyle(el).color);
  await compare.click();
  const dialog = page.getByRole("dialog", { name: "Compare drop" });
  await expect(dialog.getByText("Storm Band", { exact: true })).toBeVisible();
  await expect(dialog.getByText(/Lightning resistance would be/)).toBeVisible();
  await expect(dialog.getByText("Entropy Band", { exact: true })).toBeVisible();
  await capture(page, "compare-drop");
  await dialog.getByRole("radio", { name: "Price check" }).click();
  await expect(page.getByLabel("+90 to maximum Life min")).toHaveValue("77");
  await page.getByRole("radio", { name: "Compare drop" }).click();
  await expect(dialog.getByText("Fire resistance", { exact: true })).toHaveCSS("color", fire);
  const details = dialog.getByRole("button", { name: "All stat changes", exact: true });
  await details.click();
  await expect(dialog.getByText("Intelligence", { exact: true })).toHaveCSS("color", intelligence);
  await expect(dialog.getByText("Fire Max Hit", { exact: true })).toHaveCSS("color", fire);
  await dialog.getByText("Lightning Res. Over Max", { exact: true }).scrollIntoViewIfNeeded();
  await capture(page, "stat-colors");
  await details.click();
  await dialog.getByRole("radio", { name: "Ring 2" }).click();
  await expect(dialog.getByText("Maelstrom Hold", { exact: true })).toBeVisible();
  await expect(dialog.getByText(/Lightning resistance would be/)).toHaveCount(0);
  await dialog.getByRole("button", { name: "Clear" }).click();
  await dialog.getByLabel("Paste a drop").press("Control+v");
  await expect(dialog.getByText("Storm Band", { exact: true })).toBeVisible();
  await dialog.getByRole("button", { name: "Close", exact: true }).click();
  await expect(inventory).toHaveText(count);
  await compare.click();
  await dialog.getByRole("radio", { name: "Ring 2" }).click();
  await dialog.getByRole("button", { name: "Equip in build" }).click();
  await expect(page.getByRole("button", { name: /Ring 2: Storm Band/ })).toBeVisible();
  await page.getByRole("button", { name: "Undo", exact: true }).click();
  await expect(page.getByRole("button", { name: /Ring 2: Maelstrom Hold/ })).toBeVisible();
});

test("Regex categories retain filters and produce trade searches", async ({ page }) => {
  await page.getByRole("navigation").getByRole("button", { name: "Regex", exact: true }).click();
  const panel = page.getByRole("main", { name: "Regex" });
  const button = (name: string) => panel.getByRole("button", { name, exact: true });
  const tab = (name: string) => panel.getByRole("radio", { name, exact: true }).click();
  const query = panel.locator("code");
  const trade = async () => {
    await button("Search trade").click();
    const url = await page.evaluate(() => Reflect.get(window, "openedTrade"));
    return JSON.parse(new URL(url).searchParams.get("q")!).query;
  };
  await tab("Waystones");
  await panel.getByLabel("Min tier").fill("14");
  await panel.getByLabel("Pack size", { exact: true }).fill("10");
  await panel.getByLabel("Filter modifiers").fill("armoured");
  await panel.getByRole("checkbox", { name: "Monsters are Armoured" }).click();
  await expect(query).toContainText("oure");
  expect((await trade()).filters.map_filters.filters.map_tier.min).toBe(14);
  await capture(page, "waystones");
  await tab("Tablets");
  await button("Breach").click();
  await panel.getByLabel("Minimum uses remaining").fill("10");
  await panel.getByLabel("Filter modifiers").fill("breaches in map have");
  await panel.getByRole("checkbox", { name: /Breaches in Map have .*Pack Size/ }).click();
  await expect(query).toContainText("breach tablet");
  expect((await trade()).type).toBe("Breach Tablet");
  await capture(page, "tablets");
  await tab("Relics");
  await panel.getByRole("checkbox", { name: "#% increased maximum Honour" }).click();
  await panel.getByRole("checkbox", { name: "+#% to Honour Resistance" }).click();
  await tab("One of each");
  await expect(query).toHaveText('"m honour$" "o ho"');
  await capture(page, "relics");
  await tab("Items");
  await button("Item base").click();
  await page.getByPlaceholder("Search item bases").fill("Piercing Crossbow");
  await page.getByRole("option", {name: "Piercing Crossbow", exact: true}).click();
  await panel.getByLabel("Filter modifiers").fill("lightning damage");
  await panel.getByRole("checkbox", {name: "Adds # to # Lightning Damage",exact:true}).first().click();
  await expect(query).toContainText("lightning");
  await capture(page, "item-regex");
  await tab("Waystones");
  await expect(query).toContainText("oure");
  await button("Favorites").click();
  await capture(page, "empty-favorites");
  await panel.getByLabel("Profile name").fill("Maps");
  await button("Save favorite").click();
  await button("Reset").click();
  await expect(query).not.toContainText("oure");
  await button("Waystones · Maps").click();
  await expect(query).toContainText("oure");
  await button("Update favorite").click();
  await panel.getByLabel("Profile name").fill("High tier maps");
  await panel.getByLabel("Profile name").press("Enter");
  await expect(button("Waystones · High tier maps")).toBeVisible();
  await expect(panel.getByText("Saved locally")).toHaveCount(0);
  await capture(page, "favorites");
  await button("Remove High tier maps").click();
  await expect(button("Waystones · High tier maps")).toHaveCount(0);
  await expect(button("Waystones · Maps")).toBeVisible();
});
