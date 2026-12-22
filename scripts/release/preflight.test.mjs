import assert from "node:assert/strict"
import { createHash } from "node:crypto"
import { mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"
import test from "node:test"
import { syntheticDatabase } from "./database-fixture.mjs"
import { databaseRequirements } from "./database.mjs"
import { affectsQueues, buildVersion, checkCI, checkTraffic, project, release } from "./preflight.mjs"
import { syncRequirements } from "./sync.mjs"

const files = readdirSync(new URL("../../supabase/migrations/", import.meta.url)).sort()
const yaml = readFileSync(new URL("../../powersync/sync-streams.yaml", import.meta.url), "utf8")
const sha = "a".repeat(40)
const from = "b".repeat(40)
const activeVersion = "781a127b-0000-4000-8000-000000000001"
const candidateVersion = "781a127b-0000-4000-8000-000000000002"
const success = { head_sha: sha, status: "completed", conclusion: "success", run_attempt: 1 }

function fixture() {
  const required = databaseRequirements(files)
  const sync = syncRequirements(yaml, files)
  const config = JSON.parse(readFileSync(new URL("../../wrangler.jsonc", import.meta.url)))
  const bindings = ["AI/ai", "ASSETS/assets", "SMTP_PASSWORD/secret_text", "SMTP_USER/plain_text",
    "SUPABASE_URL/secret_text", "SUPABASE_SECRET_KEY/secret_text", "TAVILY_API_KEY/secret_text"].map(pair => {
    const [name, type] = pair.split("/")
    return { name, type }
  })
  const { compatibility_date, compatibility_flags } = config
  const resources = { bindings, script_runtime: { compatibility_date, compatibility_flags } }
  return {
    sha, config, changes: { backend: false, queue: false }, required, sync,
    active: { id: activeVersion, resources },
    candidate: { id: candidateVersion, resources: structuredClone(resources) },
    database: { ...syntheticDatabase(required), published: structuredClone(sync.columns), replicationActive: true },
    evidence: {
      commit: sha, activeCommit: from, activeVersion, candidateVersion, buildBranch: "main",
      observedAt: new Date().toISOString(),
      builds: {
        productionBranch: "main", automatic: true, nonProduction: true, pending: false, root: "/",
        buildCommand: "npm run web:build", deployCommand: "npx wrangler versions upload",
        versionCommand: "npx wrangler versions upload", cron: "*/15 * * * *",
        route: "cellarmanager.cellarcloud.workers.dev",
      },
      streams: { status: "active", version: 1, source: sync.source, instanceId: sync.instanceId, yaml },
    },
  }
}

test("only a successful main push and all jobs on the same commit and attempt qualify", () => {
  const run = { ...success, event: "push", head_branch: "main" }
  const jobs = ["Web application", "Dependency audit", "Supabase database tests", "CI Gate"]
    .map(name => ({ name, ...success }))
  const result = { jobs, total_count: 4 }
  checkCI(sha, run, result)
  for (const change of [{ conclusion: "failure" }, { conclusion: "skipped" }, { status: "queued" },
    { status: "in_progress" }, { head_sha: from }, { run_attempt: 2 }]) {
    assert.throws(() => checkCI(sha, { ...run, ...change }, result))
    assert.throws(() => checkCI(sha, run, { ...result, jobs: jobs.with(1, { ...jobs[1], ...change }) }))
  }
  assert.throws(() => checkCI(sha, { ...run, event: "pull_request" }, result))
  assert.throws(() => checkCI(sha, run, { jobs: jobs.slice(1), total_count: 3 }))
  assert.throws(() => checkCI(sha, run, { jobs, total_count: 5 }))
  assert.throws(() => checkCI(sha, null, null))
})

test("pin the successful Cloudflare check, reject incomplete evidence and split traffic", () => {
  const check = { ...success, name: "Workers Builds: cellarmanager", app: { slug: "cloudflare-workers-and-pages" },
    output: { summary: "Build ID: example\nVersion ID: " + candidateVersion + "\n" } }
  const result = { check_runs: [check], total_count: 1 }
  assert.equal(buildVersion(sha, result), candidateVersion)
  for (const change of [{ head_sha: from }, { conclusion: "failure" }, { app: {} }, { output: {} },
    { output: { summary: check.output.summary.repeat(2) } }]) {
    assert.throws(() => buildVersion(sha, { ...result, check_runs: [{ ...check, ...change }] }))
  }
  assert.throws(() => buildVersion(sha, { check_runs: [check, check], total_count: 2 }))
  const active = { version_id: activeVersion, percentage: 100 }
  checkTraffic({ id: "deployment", versions: [active] }, activeVersion)
  for (const versions of [[], [active, active], [{ ...active, percentage: 90 }], [{ ...active, version_id: candidateVersion }]]) {
    assert.throws(() => checkTraffic({ id: "deployment", versions }, activeVersion))
  }
})

test("read-only checks and any failed precondition leave the active frontend untouched", async () => {
  const promotions = []
  const promote = id => promotions.push(id)
  await release(fixture(), undefined, promote)
  await assert.rejects(release(fixture(), activeVersion, promote))
  for (const mutate of [
    s => { s.evidence.observedAt = "2020-01-01" },
    s => { s.evidence.activeVersion = candidateVersion },
    s => { s.evidence.candidateVersion = activeVersion },
    s => { s.evidence.buildBranch = "feature" },
    s => { s.evidence.builds.deployCommand = "npx wrangler deploy" },
    s => { s.evidence.builds.pending = true },
    s => { s.evidence.builds.cron = "" },
    s => { s.evidence.builds.nonProduction = false },
    s => { s.candidate.resources.bindings.pop() },
    s => { s.database.routines.pop() },
    s => { delete s.database.extensions.pg_jsonschema },
    s => { delete s.database.published.holdings },
    s => { s.database.replicationActive = false },
    s => { delete s.evidence.streams },
    s => { s.evidence.streams.yaml = "" },
    s => { s.changes.queue = true },
  ]) {
    const state = fixture()
    mutate(state)
    await assert.rejects(release(state, candidateVersion, promote), undefined, mutate.toString())
  }
  assert.deepEqual(promotions, [])
  await release(fixture(), candidateVersion, promote)
  assert.deepEqual(promotions, [candidateVersion])
})

test("a partial upgrade retains the last frontend until recovery, backup and retry proof all pass", async t => {
  const dir = mkdtempSync(join(tmpdir(), "release-fixture-"))
  t.after(() => rmSync(dir, { recursive: true, force: true }))
  const path = join(dir, "synthetic.dump")
  const data = Buffer.from("PGDMP" + "0".repeat(512))
  writeFileSync(path, data, { mode: 0o600 })
  const state = fixture()
  state.changes.backend = true
  const evidence = state.evidence
  const now = new Date().toISOString()
  const backup = { path, project, from, to: sha, takenAt: now, restoredAt: now, restorationVerified: true,
    sha256: createHash("sha256").update(data).digest("hex") }
  let live = activeVersion
  const attempt = () => release(state, candidateVersion, id => { live = id })
  evidence.backup = backup
  await assert.rejects(attempt(), /retry evidence/)
  evidence.replay = { commit: sha, from, legacyClient: true, pendingRetry: true }
  for (const invalid of [null, { restorationVerified: false }, { path: dir }, { sha256: "wrong" },
    { project: "other" }, { to: from }, { takenAt: "2000-01-01" }, { restoredAt: undefined }]) {
    evidence.backup = invalid && { ...backup, ...invalid }
    await assert.rejects(attempt(), /archive/)
  }
  evidence.backup = backup
  const complete = state.database
  for (const count of [242, 244]) {
    state.database = { ...complete, ...syntheticDatabase(databaseRequirements(files.slice(0, count))) }
    await assert.rejects(attempt(), /Migration mismatch/)
  }
  assert.equal(live, activeVersion)
  state.database = complete
  await attempt()
  assert.equal(live, candidateVersion)
})

test("replay evidence covers offline inventory and documentary submission paths", () => {
  for (const path of ["data/libraryDeposit.ts", "data/libraryOutbox.ts", "components/LibraryProvider.tsx",
    "data/inventoryProjection.ts", "data/powersync/AppSchema.ts", "data/powersync/PowerSyncConnector.ts"]) {
    assert.equal(affectsQueues(["apps/web/src/" + path]), true)
  }
  assert.equal(affectsQueues(["docs/README.md"]), false)
})
