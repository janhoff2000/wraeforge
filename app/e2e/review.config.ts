import { readFileSync, createReadStream } from "node:fs";
import { resolve } from "node:path";
import { defineConfig, mergeConfig } from "vite";
import base from "../vite.config";

// Only this Vite entry point stands in for Tauri. Normal dev and production use the desktop IPC.
const cache = resolve("node_modules/.cache/wraeforge");
const pob = resolve("../engine/pob2/src");

export default mergeConfig(base, defineConfig({
  plugins: [{
    name: "wraeforge-browser-review",
    apply: "serve",
    transform(source, id) {
      if (id.endsWith("/src/main.tsx")) return 'import "/e2e/sample-build.ts";\n' + source;
      if (id.endsWith("/src/tree/renderer.ts") || id.endsWith("/src/engine.ts")) {
        return source.replaceAll("http://pob.localhost/", "/review/");
      }
    },
    configureServer(server) {
      const fixture = readFileSync(resolve(cache, "data.json"));
      server.middlewares.use("/review", (req, res, next) => {
        const path = req.url?.slice(1);
        if (path === "data.json") {
          res.setHeader("Content-Type", "application/json");
          res.end(fixture);
          return;
        }
        // Only serve the same public artwork directories and formats as the desktop protocol.
        const art = /^(TreeData|Assets|gem-icon)\/(?:[\w-][\w.-]*\/)*[\w-][\w.-]*\.(png|webp)$/;
        const sheet = path && /^TreeData\/[\w-]+\/[\w-]+\.dds\.zst$/.test(path);
        if (!path || (path !== "layout.json" && !sheet && !art.test(path))) return next();
        const root = sheet || path === "layout.json" || path.startsWith("gem-icon/") ? cache : pob;
        res.setHeader("Content-Type", path.endsWith(".json") ? "application/json" :
          sheet || path.endsWith(".png") ? "image/png" : "image/webp");
        createReadStream(resolve(root, path)).on("error", () => res.writeHead(404).end()).pipe(res);
      });
    },
  }],
}));
