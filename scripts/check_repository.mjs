#!/usr/bin/env node

import { execFileSync } from "node:child_process"
import { existsSync, readFileSync, statSync } from "node:fs"
import { fileURLToPath } from "node:url"
import { dirname, join, relative, resolve } from "node:path"

const root = resolve(dirname(fileURLToPath(import.meta.url)), "..")

const requiredFiles = [
  ".node-version",
  ".github/workflows/ci.yml",
  ".github/dependabot.yml",
  "CONTRIBUTING.md",
  "README.md",
  "package.json",
  "package-lock.json",
  "scripts/check_release.mjs",
  "scripts/release/cli.mjs",
  "scripts/release/database.sql",
  "docs/release-safety.md",
  "docs/drinking-window-release-plan.md",
  "scripts/protect_main.sh",
  "supabase/config.toml",
  "wrangler.jsonc",
]

const retiredPaths = [
  ".patches/",
  "backend/",
  "docker/",
  "frontend/",
  "scripts/v01_",
]

const forbiddenNames = new Set([
  ".coverage",
  ".env",
  "coverage.xml",
])

const forbiddenSuffixes = [
  ".db",
  ".db-shm",
  ".db-wal",
  ".key",
  ".pem",
  ".sqlite",
  ".sqlite3",
]

function trackedFiles() {
  return execFileSync("git", ["ls-files"], {
    cwd: root,
    encoding: "utf8",
  })
    .split("\n")
    .filter(Boolean)
}

const errors = []

// Vite copies ignored files under public too. A pre-ADR 007 checkout can
// otherwise put the retired Tesseract runtime back in the offline cache.
for (const version of ["1.0.0", "7.0.0"]) {
  const path = `apps/web/public/ocr/${version}`
  if (existsSync(join(root, path))) {
    errors.push(`move retired OCR assets outside apps/web/public before building: ${path}`)
  }
}

for (const path of requiredFiles) {
  try {
    if (!statSync(join(root, path)).isFile()) {
      errors.push(`missing required workflow file: ${path}`)
    }
  } catch {
    errors.push(`missing required workflow file: ${path}`)
  }
}

for (const path of trackedFiles()) {
  const name = path.split("/").at(-1)

  if (forbiddenNames.has(name)) {
    errors.push(`forbidden generated or secret file is tracked: ${path}`)
  }

  if (path.startsWith(".patch-backups/")) {
    errors.push(`patch backup is tracked: ${path}`)
  }

  if (retiredPaths.some((prefix) => path.startsWith(prefix))) {
    errors.push(`retired v0.1 path is tracked: ${path}`)
  }

  if (forbiddenSuffixes.some((suffix) => path.endsWith(suffix))) {
    errors.push(`database or possible private key is tracked: ${path}`)
  }
}

try {
  const lockText = readFileSync(join(root, "package-lock.json"), "utf8")
  const lock = JSON.parse(lockText)
  if (lock.lockfileVersion !== 3) {
    errors.push("package-lock.json must use lockfileVersion 3")
  }
} catch (error) {
  errors.push(`package-lock.json is invalid: ${error.message}`)
}

try {
  const workflowPath = join(root, ".github/workflows/ci.yml")
  const workflow = readFileSync(workflowPath, "utf8")
  const steps = new Set(workflow.split(/\r?\n/).map((line) => line.trim()))
  for (const required of [
    "pull_request:",
    "merge_group:",
    "name: CI Gate",
    "npm run repository:check",
    "npm run release:check",
    "npm run release:test",
    "npm run release:catalog",
    "npm run v01:test",
    "npm run lwin:test",
    "npm run drinking-window:test",
    "npm run enrichment:test",
    "python3 -B -m unittest import_archives_test import_remote_test",
    "npm run invitations:test",
    "check_release_plan.mjs --base",
    "npm run workers:test",
    "npm run web:ci",
    "npm run supabase -- test db",
    "npm run inventory:test",
    "npm run inventory:acceptance",
    "npm run membership:acceptance",
    "npm run reference:acceptance",
    "npm run audit",
    "npm run audit:all",
  ]) {
    const isCommand = required.startsWith("npm ") || required.startsWith("python3 ")
    if (isCommand ? !steps.has(`run: ${required}`) : !workflow.includes(required)) {
      errors.push(`CI workflow is missing: ${required}`)
    }
  }
} catch (error) {
  errors.push(`unable to validate CI workflow: ${error.message}`)
}

if (errors.length > 0) {
  console.error("Repository policy checks failed:")
  for (const error of errors) {
    console.error(`- ${error}`)
  }
  process.exitCode = 1
} else {
  console.log(
    `Repository policy checks passed (${trackedFiles().length} tracked files from ${relative(process.cwd(), root) || "."}).`,
  )
}
