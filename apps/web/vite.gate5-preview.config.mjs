import { resolve } from "node:path"
import { tmpdir } from "node:os"
import react from "@vitejs/plugin-react"
import { defineConfig } from "vite"

const root = new URL(".", import.meta.url).pathname
export default defineConfig({
  root,
  publicDir: false,
  plugins: [react(), {
    name: "isolated-gate5-data",
    enforce: "pre",
    resolveId(source, importer) {
      if (source === "./supabase" && importer?.includes("/src/data/")) {
        return resolve(root, "src/preview/supabase.ts")
      }
    },
  }],
  build: { outDir: process.env.GATE5_PREVIEW_OUT_DIR || resolve(tmpdir(), "cellarmanager-gate5-ux-static"), emptyOutDir: false,
    rollupOptions: { input: resolve(root, "gate5-preview.html") } },
})
