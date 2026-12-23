import { test, expect, type Page } from "@playwright/test";
import { installerUrl } from "../download";
import { kofi } from "../src/guides";

test("a late font cannot resize the headline or download links", async ({ page }) => {
  let releaseFont!: () => void;
  const font = new Promise<void>((resolve) => {
    releaseFont = resolve;
  });
  await page.route("**/*.woff2", async (route) => {
    await font;
    await route.continue();
  });
  await page.goto("/", { waitUntil: "domcontentloaded" });
  await page.waitForFunction(() => performance.getEntriesByName("first-contentful-paint").length);
  const widths = () =>
    page
      .locator('h1, a[href="/download"]')
      .evaluateAll((elements) => elements.map((element) => element.getBoundingClientRect().width));
  const before = await widths();
  releaseFont();
  const loaded = await page.evaluate(
    async () => (await document.fonts.load('700 80px "Inter Variable"')).length,
  );
  expect(loaded).toBe(1);
  expect(await widths()).toEqual(before);
});

test("download follows the latest full installer and ignores the updater URL", async () => {
  const releases = "https://github.com/janhoff2000/wraeforge/releases";
  for (const [version, installer] of [
    ["0.1.8", undefined],
    ["1.10.2", "Wraeforge-1.10.2-setup.exe"],
  ] as const) {
    const url = await installerUrl(async (url) => {
      expect(url).toBe(releases + "/latest/download/latest.json");
      return Response.json({
        version,
        installer,
        platforms: {
          "windows-x86_64": { url: releases + "/download/v" + version + "/update.exe" },
        },
      });
    });
    expect(url).toBe(
      releases + "/download/v" + version + "/" + (installer ?? "Atlasforge-0.1.8-setup.exe"),
    );
  }
  expect(
    await installerUrl(async () => Response.json({ version: "1.0.0", installer: "../update.exe" })),
  ).toBe(releases + "/latest");
  expect(await installerUrl(async () => new Response(null, { status: 503 }))).toBe(
    releases + "/latest",
  );
});

test("both buttons start an installer download without scripts", async ({ browser, baseURL }) => {
  const page = await browser.newPage({ javaScriptEnabled: false });
  await page.route("**/download", (route) =>
    route.fulfill({
      headers: { "Content-Disposition": "attachment; filename=Wraeforge-test-setup.exe" },
      contentType: "application/octet-stream",
      body: "test fixture",
    }),
  );
  await page.goto(String(baseURL));
  for (const name of ["Download", "Download for Windows"]) {
    const link = page.getByRole("link", { name, exact: true });
    await expect(link).toHaveAttribute("href", "/download");
    const received = page.waitForEvent("download");
    await link.click();
    expect((await received).suggestedFilename()).toBe("Wraeforge-test-setup.exe");
    expect(page.url()).toBe(new URL("/", baseURL).href);
  }
  await page.close();
});
test("browse the planner and FAQ", async ({ page }, info) => {
  const errors: string[] = [];
  page.on("pageerror", (err) => errors.push(err.message));
  page.on("console", (msg) => {
    if (msg.type() === "error") errors.push(msg.text());
  });
  await page.goto("/");
  await page.evaluate(() => document.fonts.ready);
  await expect(page.getByRole("heading", { level: 1 })).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
  await page.screenshot({ path: info.outputPath("landing.png"), fullPage: true });
  for (const name of ["Overview", "Drops", "Regex", "Trade", "Optimize", "Passive tree"]) {
    const tab = page.getByRole("button", { name, exact: true });
    await tab.click();
    await expect(tab).toHaveAttribute("aria-pressed", "true");
    await page.getByRole("button", { name: "Expand screenshot" }).click();
    const viewer = page.getByRole("dialog", { name });
    await expect(viewer).toBeVisible();
    await viewer.getByRole("img").evaluate((img: HTMLImageElement) => img.decode());
    await viewer.getByRole("button", { name: "Close screenshot" }).click();
    await expect(viewer).toBeHidden();
  }
  await page.getByRole("link", { name: "FAQ" }).click();
  await expect(page.getByRole("heading", { name: "Frequently asked questions" })).toBeInViewport();
  for (const question of await page.locator("summary").all()) {
    await question.click();
    await expect(page.locator("details[open]")).toHaveCount(1);
    await question.press("Enter");
    await expect(page.locator("details[open]")).toHaveCount(0);
  }
  await page.getByText("Is Wraeforge free?").click();
  await expect(page.getByText(/Yes. Wraeforge is free/)).toBeVisible();
  expect(errors).toEqual([]);
});

async function openWithDelayedVideo(page: Page) {
  let releaseVideo!: () => void;
  const paused = new Promise<void>((resolve) => {
    releaseVideo = resolve;
  });
  await page.route("**/glide.mp4", async (route) => {
    await paused;
    // Simulate a host that ignores Range and always sends the whole file.
    await route.fulfill({ status: 200, path: "public/glide.mp4", contentType: "video/mp4" });
  });
  const requested = page.waitForRequest("**/glide.mp4");
  await page.goto("/", { waitUntil: "domcontentloaded" });
  await requested;
  return releaseVideo;
}

test("hero uses a static poster on phones and scrolls on larger screens", async ({
  page,
  isMobile,
}) => {
  if (isMobile) {
    const videos: string[] = [];
    page.on("request", (request) => {
      if (request.url().endsWith(".mp4")) videos.push(request.url());
    });
    await page.goto("/");
    await page.getByRole("button", { name: "Overview", exact: true }).click();
    await expect(page.getByRole("button", { name: "Enlarge Overview" })).toBeVisible();
    for (const viewport of [
      { width: 390, height: 844 },
      { width: 844, height: 390 },
    ]) {
      await page.setViewportSize(viewport);
      await page.evaluate(() => window.scrollTo(0, 0));
      await expect(page.locator("video")).toHaveAttribute("poster", "/moonrise.webp");
      await expect(page.locator("video")).toHaveJSProperty("currentSrc", "");
      await expect(page.locator("main")).not.toHaveClass(/animated/);
    }
    expect(videos).toEqual([]);
    return;
  }
  const releaseVideo = await openWithDelayedVideo(page);
  await page.evaluate(async () => {
    await document.fonts.ready;
  });
  const layout = () =>
    page.evaluate(() =>
      [".hero", "h1", ".primary", ".skip-flight"].map((selector) =>
        document.querySelector(selector)?.getBoundingClientRect().toJSON(),
      ),
    );
  const posterLayout = await layout();
  releaseVideo();
  await page.waitForSelector("main.animated");
  expect(await layout()).toEqual(posterLayout);
  const video = page.locator("video");
  const pixels = () =>
    video.evaluate((source: HTMLVideoElement) => {
      if (source.seeking || source.readyState < 2) return null;
      const sample = document.createElement("canvas");
      sample.width = sample.height = 16;
      const ctx = sample.getContext("2d")!;
      ctx.drawImage(source, 0, 0, 16, 16);
      return sample.toDataURL();
    });
  const firstFrame = await pixels();
  const time = () => page.locator("video").evaluate((video: HTMLVideoElement) => video.currentTime);
  await page.evaluate(() => window.scrollTo(0, innerHeight));
  await expect.poll(time).toBeGreaterThan(2);
  await expect.poll(async () => (await pixels()) ?? firstFrame).not.toEqual(firstFrame);
  await expect(page.locator("video")).toHaveJSProperty("paused", true);
  await page.evaluate(() => window.scrollTo(0, 0));
  await expect.poll(time).toBeLessThan(0.05);
  await expect.poll(pixels).toEqual(firstFrame);
  await page.getByRole("link", { name: "Explore features" }).click();
  await expect(page.getByRole("button", { name: "Passive tree", exact: true })).toBeInViewport();
});
test("scrolling while the first frame loads still scrubs the hero", async ({ page }, info) => {
  test.skip(info.project.name !== "desktop");
  const releaseVideo = await openWithDelayedVideo(page);
  await page.evaluate(() => window.scrollTo(0, innerHeight / 4));
  releaseVideo();
  await expect(page.locator("main")).toHaveClass(/animated/);
  const video = page.locator("video");
  await expect
    .poll(() => video.evaluate((v: HTMLVideoElement) => (v.seeking ? 0 : v.currentTime)))
    .toBeGreaterThan(0.3);
});
test("reduced motion keeps the poster and skips video loading", async ({ page }) => {
  await page.emulateMedia({ reducedMotion: "reduce" });
  await page.goto("/");
  await expect(page.locator("video")).toHaveJSProperty("currentSrc", "");
  await expect(page.locator("main")).not.toHaveClass(/animated/);
  await expect(page.getByRole("link", { name: "Download for Windows" })).toBeInViewport();
});

test("enlarged screenshots cycle without scrolling the page", async ({ page }, info) => {
  await page.goto("/");
  await page.getByRole("link", { name: "Features", exact: true }).click();
  await page.getByRole("button", { name: "Enlarge Passive tree" }).click();
  const viewer = page.getByRole("dialog");
  await expect(viewer).toBeVisible();
  await expect(viewer.getByRole("img")).toBeFocused();
  await page.keyboard.press("Tab");
  await expect(viewer.getByRole("button", { name: "Close screenshot" })).toBeFocused();
  const scrollY = () => page.evaluate(() => window.scrollY);
  const position = await scrollY();
  await page.mouse.wheel(0, -550);
  await viewer.getByRole("button", { name: "Previous screenshot" }).click();
  await expect(viewer).toHaveAccessibleName("Optimize");
  await viewer.getByRole("button", { name: "Next screenshot" }).click();
  await expect(viewer).toHaveAccessibleName("Passive tree");
  await page.keyboard.press("ArrowRight");
  await expect(viewer).toHaveAccessibleName("Overview");
  await viewer.getByRole("img").evaluate((img: HTMLImageElement) => img.decode());
  await page.screenshot({ path: info.outputPath("viewer.png") });
  await page.keyboard.press("ArrowLeft");
  await expect(viewer).toHaveAccessibleName("Passive tree");
  expect(await scrollY()).toBe(position);
  await page.keyboard.press("Escape");
  await expect(viewer).toBeHidden();
  expect(await scrollY()).toBe(position);
  await page.mouse.wheel(0, -350);
  await expect.poll(scrollY).toBeLessThan(position);
});

test("FAQ answers fold open and closed, respecting reduced motion", async ({ page }) => {
  await page.goto("/");
  await page.getByRole("link", { name: "FAQ" }).click();
  const panel = page.locator("details").first();
  const answer = panel.locator(".answer");
  for (const opening of [true, false]) {
    const fraction = await panel.evaluate((details) => {
      const body = details.querySelector<HTMLElement>(".answer")!;
      details.querySelector("summary")!.click();
      const effect = body.getAnimations()[0]!;
      effect.pause();
      effect.currentTime = Number(effect.effect!.getTiming().duration) / 2;
      const ratio = body.getBoundingClientRect().height / body.scrollHeight;
      effect.finish();
      return ratio;
    });
    expect(fraction).toBeGreaterThan(0.25);
    expect(fraction).toBeLessThan(0.75);
    await expect(panel).toHaveJSProperty("open", opening);
    await expect.poll(() => answer.evaluate((el) => el.getAnimations().length)).toBe(0);
  }
  await page.emulateMedia({ reducedMotion: "reduce" });
  await panel.locator("summary").click();
  await expect(answer).toBeVisible();
  expect(await answer.evaluate((el) => el.getAnimations().length)).toBe(0);
});

test("the Ko-fi panel loads only after a click", async ({ page }, info) => {
  const requests: string[] = [];
  await page.route("https://ko-fi.com/**", (route) => {
    requests.push(route.request().url());
    return route.fulfill({ contentType: "text/html", body: "<h1>Ko-fi panel</h1>" });
  });
  await page.goto("/privacy/");
  await page.locator("footer").getByRole("link", { name: "Support" }).click();
  const section = page.locator("#support");
  await expect(section.getByRole("link", { name: "open the Ko-fi page" })).toHaveAttribute(
    "href",
    kofi,
  );
  await section.scrollIntoViewIfNeeded();
  await page.screenshot({ path: info.outputPath("support-closed.png") });
  await expect(section.locator("iframe")).toHaveCount(0);
  expect(requests).toEqual([]);
  await section.getByRole("button", { name: "Leave a tip" }).click();
  await expect(section.frameLocator("iframe").getByText("Ko-fi panel")).toBeVisible();
  expect(requests).toEqual([kofi + "/?hidefeed=true&widget=true&embed=true&preview=true"]);
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
  await section.screenshot({ path: info.outputPath("support-open.png") });
});

test("every page links to the Impressum and privacy policy", async ({ page }, info) => {
  const errors: string[] = [];
  page.on("pageerror", (error) => errors.push(error.message));
  for (const start of ["/", "/poe2-trade-search/", "/privacy/"]) {
    await page.goto(start);
    await page.locator("footer").getByRole("link", { name: "Impressum" }).click();
    await expect(page.getByRole("heading", { level: 1 })).toHaveText("Impressum");
  }
  for (const text of ["Bahnhofstraße 47", "48143 Münster", "me@jandavidhoffmann.com"])
    await expect(page.locator("article").getByText(text).first()).toBeVisible();
  await page.screenshot({ path: info.outputPath("impressum.png"), fullPage: true });
  await page.locator("footer").getByRole("link", { name: "Privacy" }).click();
  await expect(page.getByRole("heading", { level: 1 })).toHaveText("Privacy policy");
  await expect(page.getByRole("heading", { name: "Datenschutzerklärung" })).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
  await page.screenshot({ path: info.outputPath("privacy.png"), fullPage: true });
  expect(errors).toEqual([]);
});
