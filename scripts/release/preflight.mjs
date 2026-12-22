import { createHash } from "node:crypto"
import { createReadStream, statSync } from "node:fs"
import { isAbsolute } from "node:path"
import { isDeepStrictEqual } from "node:util"
import { databaseIssues } from "./database.mjs"
import { syncIssues } from "./sync.mjs"

export const project = "sxdqcvnjtayfxinyospb"
export const commitId = /^[a-f0-9]{40}$/
const versionId = /^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/
const jobs = ["Web application", "Supabase database tests", "Dependency audit", "CI Gate"]
const buildSettings = {
  productionBranch: "main", automatic: true, nonProduction: true, pending: false, root: "/",
  buildCommand: "npm run web:build", deployCommand: "npx wrangler versions upload",
  versionCommand: "npx wrangler versions upload", cron: "*/15 * * * *",
  route: "cellarmanager.cellarcloud.workers.dev",
}

export function affectsQueues(files) {
  return files.some(file => /^apps\/web\/src\/(?:data\/(?:powersync\/|libraryOutbox|libraryDeposit|inventory)|components\/LibraryProvider)/.test(file))
}

function passed(check, sha) {
  return check?.head_sha === sha && check.status === "completed" && check.conclusion === "success"
}

export function checkCI(sha, run, result) {
  if (!passed(run, sha) || run.event !== "push" || run.head_branch !== "main" ||
      !Number.isSafeInteger(run.run_attempt) || !result?.jobs?.length ||
      result.total_count !== result.jobs.length ||
      !result.jobs.every(job => passed(job, sha) && job.run_attempt === run.run_attempt) ||
      !jobs.every(name => result.jobs.some(job => job.name === name))) {
    throw new Error("Missing, incomplete or failed main CI for the exact release commit")
  }
}

// The GitHub App associates a particular uploaded version with a Git commit.
// A version's position in Wrangler's history does not identify its source.
export function buildVersion(sha, response) {
  const builds = response.check_runs.filter(check => check.app?.slug === "cloudflare-workers-and-pages" &&
    check.name === "Workers Builds: cellarmanager")
  const [build] = builds
  const ids = build?.output?.summary?.match(/^Version ID: .*$/gm) ?? []
  const id = ids[0]?.slice("Version ID: ".length)
  if (response.total_count !== response.check_runs.length || builds.length !== 1 ||
      !passed(build, sha) || ids.length !== 1 || !versionId.test(id)) {
    throw new Error(`Missing, ambiguous or unsuccessful Cloudflare build for ${sha}`)
  }
  return id
}

export function checkTraffic(deployment, id) {
  const versions = deployment?.versions
  if (!versionId.test(id) || !deployment?.id || versions?.length !== 1 ||
      versions[0].version_id !== id || versions[0].percentage !== 100) {
    throw new Error("Unexpected production version or traffic split")
  }
}

function bindings(version) {
  return version.resources.bindings.map(b => b.name + "/" + b.type).sort()
}

function compatibleWorker(active, candidate, config) {
  const required = ["AI/ai", "ASSETS/assets", "SMTP_PASSWORD/secret_text", "SMTP_USER/plain_text",
    "SUPABASE_URL/secret_text", "SUPABASE_SECRET_KEY/secret_text", "TAVILY_API_KEY/secret_text"]
  const runtime = candidate.resources.script_runtime
  return config.name === "cellarmanager" && isDeepStrictEqual(config.triggers?.crons, [buildSettings.cron]) &&
    required.every(binding => bindings(candidate).includes(binding)) &&
    isDeepStrictEqual(bindings(active), bindings(candidate)) &&
    isDeepStrictEqual(active.resources.script_runtime, runtime) &&
    runtime.compatibility_date === config.compatibility_date &&
    isDeepStrictEqual(runtime.compatibility_flags, config.compatibility_flags)
}

// A restored archive and its recovery point must belong to this upgrade.
// Stream the digest so no dump data or credentials enter the report.
async function verifiedBackup(backup, from, to, now) {
  const taken = Date.parse(backup?.takenAt)
  const restored = Date.parse(backup?.restoredAt)
  if (backup?.project !== project || backup.from !== from || backup.to !== to ||
      !(now - taken <= 24 * 3600_000 && taken <= restored && restored <= now) ||
      backup.restorationVerified !== true || !isAbsolute(backup.path ?? "")) return false
  try {
    const file = statSync(backup.path)
    if (!file.isFile() || file.size < 512) return false
    const hash = createHash("sha256")
    let first = true
    for await (const chunk of createReadStream(backup.path)) {
      if (first && chunk.toString("ascii", 0, 5) !== "PGDMP") return false
      first = false
      hash.update(chunk)
    }
    return hash.digest("hex") === backup.sha256
  } catch {
    return false
  }
}

export async function preflight(state, now = Date.now()) {
  const { sha, evidence, active, candidate, config, database, required, sync, changes } = state
  const issues = [...databaseIssues(database, required), ...syncIssues(database, evidence.streams, sync)]
  const age = now - Date.parse(evidence.observedAt)
  if (evidence.commit !== sha || evidence.activeVersion !== active.id ||
      evidence.candidateVersion !== candidate.id || evidence.buildBranch !== "main" ||
      !(age >= 0 && age <= 30 * 60_000)) issues.push("Stale or unrelated deployment observations")
  if (!Object.entries(buildSettings).every(([key, value]) => evidence.builds?.[key] === value)) {
    issues.push("Unexpected Cloudflare settings, pending build or missing deployment evidence")
  }
  if (!compatibleWorker(active, candidate, config)) issues.push("Worker bindings, runtime or cron mismatch")
  if (changes.backend && !await verifiedBackup(evidence.backup, evidence.activeCommit, sha, now)) {
    issues.push("Missing or unverified recovery archive for this upgrade")
  }
  if ((changes.backend || changes.queue) &&
      (evidence.replay?.commit !== sha || evidence.replay?.from !== evidence.activeCommit ||
       evidence.replay?.legacyClient !== true || evidence.replay?.pendingRetry !== true)) {
    issues.push("Missing isolated legacy client and queued retry evidence for this upgrade")
  }
  if (issues.length) throw new Error(issues.join("\n"))
  return candidate.id
}

export async function release(state, authorization, promote) {
  const id = await preflight(state)
  if (authorization === undefined) return id
  if (!versionId.test(id) || authorization !== id || id === state.active.id) {
    throw new Error("Promotion requires explicit authorization for the exact inactive Worker version")
  }
  await promote(id)
  return id
}
