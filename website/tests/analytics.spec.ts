import { test, expect } from "@playwright/test";
import worker from "../download";

const env = {
  POSTHOG_HOST: "https://example.invalid",
  POSTHOG_PROJECT_TOKEN: "test-only",
  ASSETS: { fetch: async () => new Response("ok") },
};
const original = globalThis.fetch;
test.afterEach(() => {
  globalThis.fetch = original;
});

test("snapshot counts all pages of installers and excludes updaters", async () => {
  const events: unknown[] = [];
  const assets = [
    { name: "Atlasforge-0.1.8-setup.exe", download_count: 3 },
    { name: "update.exe", download_count: 99 },
  ];
  globalThis.fetch = async (url, options) => {
    if (String(url).endsWith("page=1"))
      return Response.json([{ assets }, ...Array(99).fill({ assets: [] })]);
    if (String(url).endsWith("page=2"))
      return Response.json([
        { assets: [{ name: "Wraeforge-0.1.10-setup.exe", download_count: 10 }] },
      ]);
    expect(url).toBe(env.POSTHOG_HOST + "/i/v0/e/");
    events.push(JSON.parse(String(options?.body)));
    return Response.json({ status: 1 });
  };
  await worker.scheduled({}, env);
  expect(events).toEqual([
    {
      api_key: "test-only",
      event: "github_installer_snapshot",
      properties: {
        distinct_id: "wraeforge-website",
        $geoip_disable: true,
        $process_person_profile: false,
        downloads: 13,
      },
    },
  ]);
});

test("failed release pages never send partial totals", async () => {
  globalThis.fetch = async (url) => {
    if (String(url).endsWith("page=1"))
      return Response.json(
        Array(100).fill({ assets: [{ name: "Wraeforge-1.0.0-setup.exe", download_count: 1 }] }),
      );
    expect(String(url)).toContain("page=2");
    return new Response(null, { status: 403 });
  };
  await expect(worker.scheduled({}, env)).rejects.toThrow("GitHub releases failed");
});

test("only installer GETs send events and analytics failure preserves the redirect", async () => {
  const tasks: Promise<void>[] = [];
  const ctx = {
    waitUntil(task: Promise<void>) {
      tasks.push(task);
    },
  };
  const installer = "Wraeforge-1.0.0-setup.exe";
  globalThis.fetch = async (url, options) => {
    if (String(url).endsWith("latest.json")) return Response.json({ version: "1.0.0", installer });
    expect(JSON.parse(String(options?.body))).toMatchObject({
      event: "website_installer_requested",
      properties: { installer },
    });
    return new Response(null, { status: 503 });
  };
  for (const method of ["HEAD", "GET"]) {
    const response = await worker.fetch(
      new Request("https://example.invalid/download", { method }),
      env,
      ctx,
    );
    expect(response.status).toBe(302);
    expect(response.headers.get("Location")).toContain(installer);
    expect(tasks).toHaveLength(method === "GET" ? 1 : 0);
  }
  await expect(tasks[0]).rejects.toThrow("PostHog capture failed");
});
