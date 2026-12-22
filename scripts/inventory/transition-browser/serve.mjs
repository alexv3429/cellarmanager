import { execFileSync, spawn } from "node:child_process"
import { copyFileSync, mkdtempSync, rmSync, symlinkSync, writeFileSync } from "node:fs"
import { tmpdir } from "node:os"
import { join, resolve } from "node:path"
import { fileURLToPath } from "node:url"

const root = fileURLToPath(new URL("../../../", import.meta.url))
const source = resolve(root, "scripts/inventory/transition-browser")
const dir = mkdtempSync(join(tmpdir(), "cellarmanager-client-transition-"))
for (const name of ["index.html", "main.ts"]) copyFileSync(join(source, name), join(dir, name))
copyFileSync(join(root, "apps/web/src/data/powersync/AppSchema.ts"), join(dir, "phase3.ts"))
writeFileSync(join(dir, "phase2.ts"), execFileSync("git", ["show", "755b2727939ba1674c4f877b717c2277198ebb1e:apps/web/src/data/powersync/AppSchema.ts"], { cwd: root }))
symlinkSync(join(root, "node_modules"), join(dir, "node_modules"))
console.log("Open http://127.0.0.1:61713/ in a Chromium browser. Press Ctrl-C when finished.")
console.log("This uses a random synthetic localhost database and never connects to a service.")
const child = spawn(join(root, "node_modules/.bin/vite"), ["--host", "127.0.0.1", "--port", "61713", "--strictPort"],
  { cwd: dir, stdio: "inherit" })
process.on("SIGINT", () => child.kill("SIGINT"))
process.on("SIGTERM", () => child.kill("SIGTERM"))
child.on("exit", code => {
  rmSync(dir, { recursive: true, force: true })
  process.exitCode = code ?? 0
})
