import { mkdir, readFile, writeFile } from "node:fs/promises";
import { renderToStaticMarkup, renderToString } from "react-dom/server";
import { App } from "./App";
import { legalPages, type Legal } from "./legal";
import { guides, repo, siteName, type Guide } from "./guides";

const origin = "https://wraeforge.jandavidhoffmann.com";
const description =
  "Wraeforge is a free PoE2 build planner for Windows. Import PoB builds, optimize passives and gems, compare drops, build regex searches and check trade prices.";
const software = {
  "@id": origin + "/#software",
  "@type": "SoftwareApplication",
  name: "Wraeforge",
  alternateName: [siteName, "Atlasforge"],
  url: origin + "/",
  description,
  applicationCategory: "UtilitiesApplication",
  operatingSystem: "Windows x64",
  downloadUrl: origin + "/download",
  screenshot: origin + "/home.webp",
  sameAs: repo,
  license: repo + "/blob/dev/LICENSE",
  offers: { "@type": "Offer", price: 0, priceCurrency: "USD" },
};

const structuredData = {
  "@context": "https://schema.org",
  "@graph": [
    {
      "@type": "WebSite",
      "@id": origin + "/#website",
      name: siteName,
      alternateName: "Wraeforge",
      url: origin + "/",
      about: { "@id": software["@id"] },
    },
    software,
  ],
};

function Metadata({ page, url }: { page: Guide | Legal | undefined; url: string }) {
  const guide = page && "image" in page ? page : undefined;
  const title = page ? page.title + " | Wraeforge" : siteName + " — Free Build Planner & Optimizer";
  const summary = page?.description ?? description;
  const image = origin + (guide?.image ?? "/home.webp");
  const alt = guide?.alt ?? "Wraeforge build overview with gear, skills and character stats";
  return (
    <>
      <title>{title}</title>
      <meta name="description" content={summary} />
      <link rel="canonical" href={url} />
      <meta property="og:type" content={guide ? "article" : "website"} />
      <meta property="og:site_name" content={siteName} />
      <meta property="og:url" content={url} />
      <meta property="og:title" content={title} />
      <meta property="og:description" content={summary} />
      <meta property="og:image" content={image} />
      <meta property="og:image:alt" content={alt} />
      <meta name="twitter:card" content="summary_large_image" />
      <meta name="twitter:title" content={title} />
      <meta name="twitter:description" content={summary} />
      <meta name="twitter:image" content={image} />
      <meta name="twitter:image:alt" content={alt} />
      {!page && (
        <>
          <link rel="preload" href="/moonrise.webp" as="image" />
          <script type="application/ld+json">{JSON.stringify(structuredData)}</script>
        </>
      )}
    </>
  );
}

const html = await readFile("dist/index.html", "utf8");
const shell = '<div id="root"></div>';
const title = "<title>Wraeforge</title>";
if (!html.includes(shell) || !html.includes(title)) throw new Error("Missing prerender template");
const urls = [];
const pages: { path: string; guide?: Guide; legal?: Legal }[] = [
  { path: "/" },
  ...guides.map((guide) => ({ path: guide.path, guide })),
  ...legalPages.map((legal) => ({ path: legal.path, legal })),
];
for (const { path, guide, legal } of pages) {
  const url = origin + path;
  if (!legal) urls.push(url);
  const head = renderToStaticMarkup(<Metadata page={guide ?? legal} url={url} />);
  const body = renderToString(<App guide={guide} legal={legal} />);
  await mkdir("dist" + path, { recursive: true });
  await writeFile(
    "dist" + path + "index.html",
    html.replace(title, () => head).replace(shell, () => '<div id="root">' + body + "</div>"),
  );
}
await writeFile(
  "dist/sitemap.xml",
  `<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
${urls.map((url) => `  <url><loc>${url}</loc></url>`).join("\n")}
</urlset>
`,
);
await writeFile(
  "dist/robots.txt",
  `User-agent: *
Allow: /

Sitemap: ${origin}/sitemap.xml
`,
);
