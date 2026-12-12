import { parseFactComparisonChange, type FactComparisonChange } from "./commonLibraryFactRevisions"
import { parseEditorialInformation, type EditorialInformation } from "./drinkingWindowEditorialText"

interface RpcOptions {
  rpc?: (name: string, parameters: Record<string, unknown>) => PromiseLike<{ data?: unknown; error: { message: string } | null }>
}

async function call(name: string, parameters: Record<string, unknown>, options: RpcOptions = {}): Promise<unknown> {
  let rpc = options.rpc
  if (!rpc) {
    const { supabase } = await import("./supabase")
    rpc = supabase.rpc.bind(supabase)
  }
  const result = await rpc(name, parameters)
  if (result.error) throw new Error(result.error.message)
  return result.data
}

function object(value: unknown): Record<string, unknown> {
  if (!value || typeof value !== "object" || Array.isArray(value)) throw new Error("Invalid selective reference response")
  return value as Record<string, unknown>
}
function text(value: unknown): string {
  if (typeof value !== "string" || !value.trim()) throw new Error("Invalid selective reference response")
  return value
}
function optionalText(value: unknown): string | null { return value === null || value === undefined ? null : text(value) }
function number(value: unknown): number {
  if (!Number.isInteger(value)) throw new Error("Invalid selective reference response")
  return value as number
}
function hash(value: unknown): string {
  const result = text(value)
  if (!/^[0-9a-f]{64}$/.test(result)) throw new Error("Invalid selective reference response")
  return result
}

export interface SelectiveCandidate {
  id: string; sha256: string; profileKind: string; profileId: string
  previousId: string | null; previousSha256: string | null; unchanged: boolean
  first: number; bestStart: number; bestEnd: number
  previousFirst: number | null; previousBestStart: number | null; previousBestEnd: number | null
}
export interface SelectiveVersion { id: string; number: number; kind: string; profileId: string; name: string; changeCount: number; revisionType?: "window" | "fact" | "mixed" }
export interface SelectiveDates { first: number; bestStart: number; bestEnd: number; vintage: number; formatMl: number | null }
export interface SelectiveChange {
  id: string; action: "add" | "modify" | "remove"; producer: string | null; product: string | null
  appellation: string | null; region: string | null; reason: string | null
  previous: SelectiveDates | null; candidate: SelectiveDates | null
  previousRationale?: string | null; candidateRationale?: string | null
  previousEditorial?: EditorialInformation | null; candidateEditorial?: EditorialInformation | null
  sources: { name: string; url: string | null; part: string; role: string; reviewStatus: string; reuseRight: string }[]
}
export interface SelectivePreview {
  versionId: string; sha256: string; changes: SelectiveChange[]
  issues: { check: string; code: string }[]
}
export interface SelectiveImpact { additions: number; corrections: number; removals: number; unchanged: number }
export interface WindowRemoval { id: string; sha256: string; first: number; bestStart: number; bestEnd: number }
export interface PublicationHistoryItem { id: string; number: number; status: "active" | "superseded"; publishedAt: string | null; windowCount: number; factCount?: number }
export interface PendingRestore { id: string; targetNumber: number; reason: string }
export interface RestorePreview {
  versionId: string; sha256: string; summary: SelectiveImpact; issues: string[]
  changes: { action: "add" | "modify" | "remove"; identity: string; previous: SelectiveDates | null; target: SelectiveDates | null }[]
  factAware?: boolean; factSummary?: SelectiveImpact; factChanges?: FactComparisonChange[]
}
export interface HistoricalComparison {
  summary: SelectiveImpact
  changes: RestorePreview["changes"]
  factSummary: SelectiveImpact
  factChanges: FactComparisonChange[]
}

function dates(value: unknown): SelectiveDates | null {
  if (value === null) return null
  const row = object(value)
  return { first: number(row.first_trial_year), bestStart: number(row.best_start_year), bestEnd: number(row.best_end_year),
    vintage: number(row.vintage_year), formatMl: row.format_ml === null ? null : number(row.format_ml) }
}
function parseImpact(value: unknown): SelectiveImpact {
  const row = object(value)
  return { additions: number(row.additions), corrections: number(row.corrections), removals: number(row.removals), unchanged: number(row.unchanged) }
}
function parseRestoreChanges(value: unknown): RestorePreview["changes"] {
  if (!Array.isArray(value)) throw new Error("Invalid selective reference response")
  return value.map((value) => {
    const row = object(value)
    if (row.action !== "add" && row.action !== "modify" && row.action !== "remove") throw new Error("Invalid selective reference response")
    const previous = dates(row.previous), target = dates(row.target)
    const identity = [row.producer_name, row.product_name, row.appellation_name, row.region_name, target?.vintage ?? previous?.vintage]
      .filter((part) => part !== null && part !== undefined && part !== "").join(" · ")
    return { action: row.action, identity, previous, target }
  })
}

export async function comparePublishedVersions(targetId: string, options: RpcOptions = {}): Promise<HistoricalComparison> {
  const response = object(await call("compare_common_library_versions", { p_target_version_id: targetId }, options))
  if (!Array.isArray(response.fact_changes)) throw new Error("Invalid selective reference response")
  return { summary: parseImpact(response.summary), changes: parseRestoreChanges(response.changes),
    factSummary: parseImpact(response.fact_summary), factChanges: response.fact_changes.map((value) => parseFactComparisonChange(value, "target")) }
}

export async function getSelectiveCandidate(id: string, options: RpcOptions = {}): Promise<SelectiveCandidate> {
  const row = object(await call("get_common_library_revision_candidate", { p_row_id: id }, options))
  if (typeof row.unchanged !== "boolean") throw new Error("Invalid selective reference response")
  return { id: text(row.candidate_id), sha256: hash(row.candidate_sha256), profileKind: text(row.profile_kind),
    profileId: text(row.profile_id), previousId: optionalText(row.previous_id),
    previousSha256: row.previous_sha256 === null ? null : hash(row.previous_sha256), unchanged: row.unchanged,
    first: number(row.first_trial_year), bestStart: number(row.best_start_year), bestEnd: number(row.best_end_year),
    previousFirst: row.previous_first_trial_year === null ? null : number(row.previous_first_trial_year),
    previousBestStart: row.previous_best_start_year === null ? null : number(row.previous_best_start_year),
    previousBestEnd: row.previous_best_end_year === null ? null : number(row.previous_best_end_year) }
}

export async function getWindowRemoval(id: string, options: RpcOptions = {}): Promise<WindowRemoval> {
  const row = object(await call("get_common_library_window_removal", { p_row_id: id }, options))
  if (row.published !== true) throw new Error("Invalid selective reference response")
  return { id: text(row.row_id), sha256: hash(row.subject_sha256), first: number(row.first_trial_year),
    bestStart: number(row.best_start_year), bestEnd: number(row.best_end_year) }
}
export async function prepareWindowRemoval(candidate: WindowRemoval, reason: string, requestId: string, options: RpcOptions = {}): Promise<string> {
  const result = object(await call("prepare_common_library_window_removal", { p_request_id: requestId, p_row_id: candidate.id,
    p_expected_sha256: candidate.sha256, p_reason: reason }, options))
  return text(result.version_id)
}

export async function prepareEditorialCorrection(candidate: WindowRemoval, versionId: string, requestId: string,
  options: RpcOptions = {}): Promise<{ versionId: string; rowId: string }> {
  const result = object(await call("prepare_drinking_window_editorial_correction", {
    p_request_id: requestId, p_source_version_id: versionId, p_source_row_id: candidate.id,
    p_expected_sha256: candidate.sha256,
  }, options))
  return { versionId: text(result.version_id), rowId: text(result.row_id) }
}

export async function listSelectiveVersions(options: RpcOptions = {}): Promise<SelectiveVersion[]> {
  const result = object(await call("get_common_library_selective_revisions", {}, options))
  if (!Array.isArray(result.items)) throw new Error("Invalid selective reference response")
  return result.items.map((value) => {
    const item = object(value)
    if (item.revision_type !== undefined && item.revision_type !== "window" && item.revision_type !== "fact" && item.revision_type !== "mixed")
      throw new Error("Invalid selective reference response")
    return { id: text(item.version_id), number: number(item.version_number), kind: text(item.profile_kind),
      profileId: text(item.profile_id), name: text(item.profile_name), changeCount: number(item.change_count),
      revisionType: item.revision_type ?? "window" }
  })
}

export async function prepareSelectiveCandidate(candidate: SelectiveCandidate, rationale: string, versionId: string | null,
  requestId: string, options: RpcOptions = {}): Promise<string> {
  const common = { p_candidate_id: candidate.id, p_candidate_sha256: candidate.sha256,
    p_previous_id: candidate.previousId, p_previous_sha256: candidate.previousSha256, p_rationale: rationale }
  const result = object(await call(versionId ? "add_common_library_revision_candidate" : "prepare_common_library_revision",
    versionId ? { ...common, p_version_id: versionId } : { ...common, p_request_id: requestId }, options))
  return text(result.version_id)
}

export async function getSelectivePreview(id: string, options: RpcOptions = {}): Promise<SelectivePreview> {
  const result = object(await call("preview_common_library_revision", { p_version_id: id }, options))
  if (!Array.isArray(result.changes) || !Array.isArray(result.readiness_issues)) throw new Error("Invalid selective reference response")
  return { versionId: text(result.version_id), sha256: hash(result.preflight_sha256),
    issues: result.readiness_issues.map((value) => { const item = object(value); return { check: text(item.check_name), code: text(item.issue_code) } }),
    changes: result.changes.map((value) => {
      const item = object(value)
      if (item.action !== "add" && item.action !== "modify" && item.action !== "remove") throw new Error("Invalid selective reference response")
      if (!Array.isArray(item.sources)) throw new Error("Invalid selective reference response")
      return { id: text(item.change_id), action: item.action, producer: optionalText(item.producer_name), product: optionalText(item.product_name),
        appellation: optionalText(item.appellation_name), region: optionalText(item.region_name), reason: optionalText(item.change_reason),
        previousRationale: item.previous == null ? null : optionalText(object(item.previous).rationale),
        candidateRationale: item.candidate == null ? null : optionalText(object(item.candidate).rationale),
        previousEditorial: parseEditorialInformation(item.previous_editorial), candidateEditorial: parseEditorialInformation(item.candidate_editorial),
        previous: dates(item.previous), candidate: dates(item.candidate), sources: item.sources.map((source) => {
          const row = object(source)
          return { name: text(row.name), url: optionalText(row.url), part: text(row.part), role: text(row.role),
            reviewStatus: text(row.review_status), reuseRight: text(row.reuse_right) }
        }) }
    }) }
}

export async function checkSelectiveRevision(versionId: string, sha256: string, options: RpcOptions = {}): Promise<number> {
  const result = object(await call("check_common_library_revision", { p_version_id: versionId, p_expected_sha256: sha256 }, options))
  return number(result.issue_count)
}
export async function getSelectiveImpact(versionId: string, sha256: string, options: RpcOptions = {}): Promise<SelectiveImpact> {
  const result = object(await call("preview_common_library_revision_impact", { p_version_id: versionId, p_expected_sha256: sha256 }, options))
  const summary = object(result.summary)
  return { additions: number(summary.additions), corrections: number(summary.corrections), removals: number(summary.removals), unchanged: number(summary.unchanged) }
}
export async function publishSelectiveRevision(versionId: string, sha256: string, options: RpcOptions = {}): Promise<void> {
  await call("publish_common_library_revision", { p_version_id: versionId, p_expected_sha256: sha256 }, options)
}

export async function getPublicationHistory(options: RpcOptions = {}): Promise<{ items: PublicationHistoryItem[]; restores: PendingRestore[] }> {
  const response = object(await call("get_common_library_publication_history", {}, options))
  if (!Array.isArray(response.items) || !Array.isArray(response.restores)) throw new Error("Invalid selective reference response")
  const items = response.items.map((value): PublicationHistoryItem => {
    const row = object(value)
    if (row.status !== "active" && row.status !== "superseded") throw new Error("Invalid selective reference response")
    return { id: text(row.version_id), number: number(row.version_number), status: row.status,
      publishedAt: optionalText(row.published_at), windowCount: number(row.window_count), factCount: row.fact_count === undefined ? 0 : number(row.fact_count) }
  })
  const restores = response.restores.map((value): PendingRestore => {
    const row = object(value)
    return { id: text(row.version_id), targetNumber: number(row.target_number), reason: text(row.rationale) }
  })
  return { items, restores }
}
export async function prepareRestore(targetId: string, reason: string, requestId: string, options: RpcOptions = {}): Promise<string> {
  const response = object(await call("prepare_common_library_restore", { p_target_version_id: targetId, p_rationale: reason, p_request_id: requestId }, options))
  return text(response.version_id)
}
export async function getRestorePreview(versionId: string, options: RpcOptions = {}): Promise<RestorePreview> {
  const response = object(await call("preview_common_library_restore", { p_version_id: versionId }, options))
  const summary = object(response.summary)
  if (!Array.isArray(response.changes) || !Array.isArray(response.issues)) throw new Error("Invalid selective reference response")
  if (response.fact_aware !== undefined && typeof response.fact_aware !== "boolean") throw new Error("Invalid selective reference response")
  let factSummary: SelectiveImpact | undefined, factChanges: FactComparisonChange[] | undefined
  if (response.fact_aware === true) {
    const facts = object(response.fact_summary)
    if (!Array.isArray(response.fact_changes)) throw new Error("Invalid selective reference response")
    factSummary = { additions: number(facts.additions), corrections: number(facts.corrections), removals: number(facts.removals), unchanged: number(facts.unchanged) }
    factChanges = response.fact_changes.map((value) => parseFactComparisonChange(value, "target"))
  }
  return { versionId: text(response.version_id), sha256: hash(response.content_sha256),
    factAware: response.fact_aware === true, factSummary, factChanges,
    summary: { additions: number(summary.additions), corrections: number(summary.corrections), removals: number(summary.removals), unchanged: number(summary.unchanged) },
    issues: response.issues.map((value) => text(object(value).issue_code)),
    changes: parseRestoreChanges(response.changes) }
}
export async function checkRestore(versionId: string, sha256: string, options: RpcOptions = {}): Promise<{ id: string; issues: number }> {
  const response = object(await call("check_common_library_restore", { p_version_id: versionId, p_expected_sha256: sha256 }, options))
  return { id: text(response.check_id), issues: number(response.issue_count) }
}
export async function publishRestore(versionId: string, sha256: string, checkId: string, options: RpcOptions = {}): Promise<void> {
  await call("publish_common_library_restore", { p_version_id: versionId, p_expected_sha256: sha256, p_check_id: checkId }, options)
}
