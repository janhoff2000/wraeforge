const releases = "https://github.com/janhoff2000/wraeforge/releases";

// The updater feed points at update.exe. New installs need the full NSIS package.
export async function installerUrl(request = fetch): Promise<string> {
  try {
    const response = await request(releases + "/latest/download/latest.json", {
      headers: { "User-Agent": "Wraeforge-website" },
      signal: AbortSignal.timeout(6000),
    });
    if (response.ok) {
      const feed: { version?: unknown; installer?: unknown } = await response.json();
      const version = feed.version;
      if (typeof version === "string" && /^\d+\.\d+\.\d+$/.test(version)) {
        // Releases through 0.1.8 only advertised the updater and used the old setup name.
        const installer = feed.installer ?? `Atlasforge-${version}-setup.exe`;
        if (
          installer === `Wraeforge-${version}-setup.exe` ||
          installer === `Atlasforge-${version}-setup.exe`
        ) {
          return releases + "/download/v" + version + "/" + installer;
        }
      }
    }
  } catch (error) {
    console.error("Could not read the Wraeforge release feed", error);
  }
  return releases + "/latest";
}

type Analytics = { POSTHOG_HOST: string; POSTHOG_PROJECT_TOKEN: string };
type Environment = Analytics & { ASSETS: { fetch(request: Request): Promise<Response> } };
type Context = { waitUntil(task: Promise<void>): void };

async function capture(env: Analytics, event: string, properties: Record<string, string | number>) {
  if (!env.POSTHOG_PROJECT_TOKEN) throw new Error("Missing PostHog secret");
  const response = await fetch(env.POSTHOG_HOST + "/i/v0/e/", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      api_key: env.POSTHOG_PROJECT_TOKEN,
      event,
      properties: {
        distinct_id: "wraeforge-website",
        $geoip_disable: true,
        $process_person_profile: false,
        ...properties,
      },
    }),
    signal: AbortSignal.timeout(10000),
  });
  if (!response.ok) throw new Error(`PostHog capture failed (${response.status})`);
}

async function snapshot(env: Analytics) {
  let downloads = 0;
  let installers = 0;
  for (let page = 1; ; page++) {
    const response = await fetch(
      `https://api.github.com/repos/janhoff2000/wraeforge/releases?per_page=100&page=${page}`,
      { headers: { "User-Agent": "Wraeforge-website" }, signal: AbortSignal.timeout(10000) },
    );
    if (!response.ok) throw new Error(`GitHub releases failed (${response.status})`);
    const releases: { assets: { name: string; download_count: number }[] }[] =
      await response.json();
    for (const release of releases) {
      for (const asset of release.assets) {
        if (!/^(Wraeforge|Atlasforge)-.+-setup\.exe$/.test(asset.name)) continue;
        if (!Number.isSafeInteger(asset.download_count) || asset.download_count < 0)
          throw new Error("Invalid GitHub download count");
        downloads += asset.download_count;
        installers++;
      }
    }
    if (releases.length < 100) break;
  }
  if (!installers) throw new Error("No GitHub installers found");
  await capture(env, "github_installer_snapshot", { downloads });
}

export default {
  async scheduled(_controller: unknown, env: Analytics) {
    await snapshot(env);
  },
  async fetch(request: Request, env: Environment, ctx: Context) {
    if (new URL(request.url).pathname !== "/download") return env.ASSETS.fetch(request);
    if (request.method !== "GET" && request.method !== "HEAD") {
      return new Response(null, { status: 405, headers: { Allow: "GET, HEAD" } });
    }
    const location = await installerUrl();
    if (request.method === "GET" && location.endsWith("-setup.exe")) {
      const installer = location.slice(location.lastIndexOf("/") + 1);
      ctx.waitUntil(capture(env, "website_installer_requested", { installer }));
    }
    return new Response(null, {
      status: 302,
      headers: { Location: location, "Cache-Control": "no-store" },
    });
  },
};
