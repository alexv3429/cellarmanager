import { execFileSync } from "node:child_process"
import { readFileSync, realpathSync } from "node:fs"
import { resolve, sep } from "node:path"
import { fileURLToPath } from "node:url"
import { databaseIssues, databaseRequirements, databaseSql } from "./database.mjs"
import { publicationIssues, syncIssues, syncRequirements } from "./sync.mjs"
import { affectsQueues, buildVersion, checkCI, checkTraffic, commitId, project, release } from "./preflight.mjs"

const root = realpathSync(fileURLToPath(new URL("../../", import.meta.url)))
const worker = ["--name", "cellarmanager"]
const env = { ...process.env, WRANGLER_SEND_METRICS: "false", GH_PROMPT_DISABLED: "1" }

function run(command, ...args) {
  try {
    return execFileSync(command, args, {
      cwd: root, env, encoding: "utf8", stdio: ["ignore", "pipe", "pipe"], timeout: 60_000,
    }).trim()
  } catch {
    // CLI diagnostics may include account metadata or sensitive values.
    throw new Error(`${command} ${args[0]} failed. Check authentication, target and connectivity. Verify remote state before retrying.`)
  }
}

function json(command, ...args) {
  const result = run(command, ...args)
  try {
    return JSON.parse(result)
  } catch {
    throw new Error(`Invalid response from ${command}`)
  }
}

const git = (...args) => run("git", ...args)
const github = path => json("gh", "api", "--hostname", "github.com", "-X", "GET",
  "repos/alexv3429/cellarmanager/" + path)
const wrangler = (...args) => json("node_modules/.bin/wrangler", ...args, ...worker, "--json")
const status = () => wrangler("deployments", "status")

function checkMain(sha) {
  if (github("commits/main").sha !== sha) throw new Error("Candidate must match current GitHub main")
  const [run] = github(`actions/workflows/ci.yml/runs?branch=main&event=push&head_sha=${sha}&per_page=1`).workflow_runs
  checkCI(sha, run, run && github(`actions/runs/${run.id}/jobs?filter=latest&per_page=100`))
  return run.id
}

function version(sha) {
  const id = buildVersion(sha, github(`commits/${sha}/check-runs?filter=all&per_page=100`))
  const result = wrangler("versions", "view", id)
  if (result.id !== id) throw new Error("Unexpected Cloudflare version")
  return result
}

function catalog(local = false) {
  // The local CLI uses a single prepared statement. The linked SQL endpoint
  // also accepts the explicit read-only transaction and fixed search path.
  const sql = `begin read only; set local search_path = pg_catalog, public, extensions;\n${databaseSql}\ncommit;`
  const target = local ? ["--local", "-f", "scripts/release/database.sql"] : ["--linked", "--project-ref", project, sql]
  const result = json("node_modules/.bin/supabase", "db", "query", "-o", "json", ...target)
  if (result.rows?.length !== 1) throw new Error("Could not verify the PostgreSQL catalog")
  return result.rows[0]
}

function requirements(sha, active) {
  git("merge-base", "--is-ancestor", active, sha)
  const tree = commit => git("ls-tree", "-r", "--name-only", commit, "--", "supabase/migrations").split("\n")
  const files = tree(sha)
  const previous = tree(active)
  const changed = git("diff", "--no-renames", "--name-only", active, sha, "--").split("\n")
  if (previous.some((file, i) => file !== files[i] || changed.includes(file))) {
    throw new Error("Migration history must be append-only")
  }
  if (changed.includes("wrangler.jsonc")) throw new Error("Worker configuration changes require separate review")
  const yaml = git("show", sha + ":powersync/sync-streams.yaml")
  const changes = {
    backend: previous.length !== files.length || changed.includes("powersync/sync-streams.yaml"),
    queue: affectsQueues(changed),
  }
  return {
    changes, required: databaseRequirements(files), sync: syncRequirements(yaml, files),
    config: JSON.parse(git("show", sha + ":wrangler.jsonc")),
  }
}

async function main([mode, sha, path, flag, authorization, ...rest]) {
  if (mode === "local") {
    const { required, sync } = requirements("HEAD", "HEAD")
    const database = catalog(true)
    console.log("Local database fingerprint", database.definitionHash)
    const issues = [...databaseIssues(database, required), ...publicationIssues(database, sync)]
    if (issues.length) throw new Error(issues.join("\n"))
    console.log("Local migration ledger, effective definitions and publication verified.")
    return
  }
  const promoting = mode === "promote"
  if (!commitId.test(sha) || !path || rest.length || (promoting
    ? flag !== "--owner-authorized" || !authorization || process.env.CI
    : mode !== "check" || flag !== undefined)) {
    throw new Error("Use release:preflight -- <full-main-sha> <external-evidence.json>. See docs/release-safety.md")
  }
  const file = realpathSync(resolve(path))
  if (file.startsWith(root + sep)) throw new Error("Keep observations outside the repository")
  let evidence
  try {
    evidence = JSON.parse(readFileSync(file, "utf8"))
  } catch {
    throw new Error("Cannot read observations as JSON")
  }
  if (evidence.commit !== sha || !commitId.test(evidence.activeCommit)) throw new Error("Commit evidence mismatch")
  if (promoting && (git("rev-parse", "HEAD") !== sha || git("status", "--porcelain"))) {
    throw new Error("Promotion requires a clean checkout of the exact candidate")
  }
  const contract = requirements(sha, evidence.activeCommit)
  const ci = checkMain(sha)
  const deployment = status()
  const active = version(evidence.activeCommit)
  checkTraffic(deployment, active.id)
  const candidate = sha === evidence.activeCommit ? active : version(sha)
  const database = catalog()
  console.log(`Main ${sha} • CI ${ci} • candidate ${candidate.id}`)
  console.log(`Production ${active.id} at 100% • deployment ${deployment.id}`)
  console.log(`PostgreSQL ${project} • ${database.migrations?.length}/${contract.required.migrations.length} migrations • ${database.definitionHash}`)
  console.log(`PowerSync v${evidence.streams?.version} • ${Object.keys(contract.sync.columns).length} required tables • recovery archive ${contract.changes.backend ? "required" : "not required"}`)

  await release({ ...contract, sha, evidence, active, candidate, database }, authorization, id => {
    // Re-read volatile state immediately before the only write. Never build,
    // migrate, upload, update triggers, or choose a fallback version here.
    if (checkMain(sha) !== ci || buildVersion(sha, github(`commits/${sha}/check-runs?filter=all&per_page=100`)) !== id) {
      throw new Error("Release candidate changed")
    }
    const latest = catalog()
    const issues = [...databaseIssues(latest, contract.required), ...syncIssues(latest, evidence.streams, contract.sync)]
    if (issues.length) throw new Error(issues.join("\n"))
    const current = status()
    checkTraffic(current, active.id)
    if (current.id !== deployment.id) throw new Error("Deployment changed during preflight")
    run("node_modules/.bin/wrangler", "versions", "deploy", id + "@100%", ...worker, "--yes")
    checkTraffic(status(), id)
  })
  console.log(promoting ? "Traffic verified. Complete the application and sync checks." : "Preflight passed. No changes made.")
}

main(process.argv.slice(2)).catch(error => {
  console.error("Release stopped. " + error.message)
  process.exitCode = 1
})
