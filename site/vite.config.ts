import { defineConfig } from "vite";

// Relative base so the built site works from a subpath (GitHub Pages) as well
// as a domain root, with no config change at deploy time.
export default defineConfig({
  base: "./",
  build: { target: "es2020", cssMinify: "lightningcss" },
});
