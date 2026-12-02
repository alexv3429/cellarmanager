interface Options { rpc?: (name: string, args: Record<string, unknown>) => PromiseLike<{ data?: unknown; error: { message: string } | null }> }
function object(value: unknown): Record<string, unknown> {
  if (!value || typeof value !== "object" || Array.isArray(value)) throw new Error("Invalid common fact comparison")
  return value as Record<string, unknown>
}
function text(value: unknown): string {
  if (typeof value !== "string" || !value.trim()) throw new Error("Invalid common fact comparison")
  return value
}
function optionalText(value: unknown): string | null { return value === null || value === undefined ? null : text(value) }
function optionalYear(value: unknown): number | null {
  if (value === null || value === undefined) return null
  if (typeof value !== "number" || !Number.isInteger(value)) throw new Error("Invalid common fact comparison")
  return value
}
async function call(name: string, args: Record<string, unknown>, options: Options = {}): Promise<Record<string, unknown>> {
  let rpc = options.rpc
  if (!rpc) { const { supabase } = await import("./supabase"); rpc = supabase.rpc.bind(supabase) }
  const result = await rpc(name, args)
  if (result.error) throw new Error(result.error.message)
  return object(result.data)
}
export async function getFactRemoval(id: string, options: Options = {}): Promise<{ id: string; fingerprint: string }> {
  const result = await call("get_common_library_fact_removal", { p_revision_id: id }, options)
  const fingerprint = text(result.content_sha256)
  if (result.published !== true || !/^[0-9a-f]{64}$/.test(fingerprint)) throw new Error("Invalid common fact comparison")
  return { id: text(result.revision_id), fingerprint }
}
export async function prepareFactRemoval(candidate: { id: string; fingerprint: string }, reason: string, requestId: string,
  options: Options = {}): Promise<string> {
  const result = await call("prepare_common_library_fact_removal", { p_request_id: requestId, p_revision_id: candidate.id,
    p_expected_sha256: candidate.fingerprint, p_reason: reason }, options)
  return text(result.version_id)
}
export interface FactComparisonDetail {
  id: string; subjectName: string; origin: string; firstVintage: number | null; lastVintage: number | null; color: string | null
  values: { label: string; value: string }[]
  sources: { name: string; url: string | null; role: string; status: string; rights: string }[]
}
const narrativeLabels: Record<string, string> = { history_text: "History", terroir_text: "Terroir", vinification_text: "Winemaking",
  ageing_text: "Ageing", service_text: "Serving", pairing_text: "Pairing advice", style_text: "Wine style" }
const structureLabels: Record<string, string> = { body: "Body", acidity: "Acidity", tannin: "Tannin", sweetness: "Sweetness",
  alcohol: "Alcohol", freshness: "Freshness", savory: "Savory", concentration: "Concentration" }
export function parseFactComparisonDetail(value: unknown): FactComparisonDetail | null {
  if (value === null) return null
  const row = object(value), values: FactComparisonDetail["values"] = []
  if (row.family === "narrative") {
    const data = object(row.narrative)
    for (const [key, label] of Object.entries(narrativeLabels)) if (data[key] !== null && data[key] !== undefined) values.push({ label, value: text(data[key]) })
    if (values.length !== 1) throw new Error("Invalid common fact comparison")
  } else if (row.family === "grape") {
    const data = object(row.grape); values.push({ label: "Grape", value: text(data.grape_name) })
    if (data.percentage !== null && data.percentage !== undefined) {
      if (typeof data.percentage !== "number" || !Number.isFinite(data.percentage)) throw new Error("Invalid common fact comparison")
      values.push({ label: "Proportion", value: `${data.percentage} %` })
    }
  } else if (row.family === "structure") {
    const data = object(row.structure)
    for (const [key, label] of Object.entries(structureLabels)) if (data[key] !== null && data[key] !== undefined) {
      if (typeof data[key] !== "number" || !Number.isFinite(data[key])) throw new Error("Invalid common fact comparison")
      values.push({ label, value: `${data[key]} / 5` })
    }
    if (data.interpretation === "modelled_hypothesis") {
      if (!Array.isArray(data.aromas) || !data.aromas.every((item) => typeof item === "string")) throw new Error("Invalid common fact comparison")
      if (data.aromas.length) values.push({ label: "Aromas", value: data.aromas.join(", ") })
      if (typeof data.model_confidence === "string") values.push({ label: "Confidence", value: data.model_confidence })
      values.push({ label: "Nature", value: "Modelled hypothesis, not a measurement" })
    }
    if (!values.length) throw new Error("Invalid common fact comparison")
  } else throw new Error("Invalid common fact comparison")
  if (!Array.isArray(row.sources)) throw new Error("Invalid common fact comparison")
  return { id: text(row.id), subjectName: text(row.subject_name), origin: text(row.origin), firstVintage: optionalYear(row.first_vintage),
    lastVintage: optionalYear(row.last_vintage), color: optionalText(row.color), values,
    sources: row.sources.map((entry) => { const source = object(entry); return { name: text(source.name), url: optionalText(source.url),
      role: text(source.role), status: text(source.status), rights: text(source.reuse_right) } }) }
}
export interface FactComparisonChange { action: "add" | "modify" | "remove"; reason: string | null; previous: FactComparisonDetail | null; candidate: FactComparisonDetail | null }
export function parseFactComparisonChange(value: unknown, targetKey: "candidate" | "target"): FactComparisonChange {
  const row = object(value)
  if (row.action !== "add" && row.action !== "modify" && row.action !== "remove") throw new Error("Invalid common fact comparison")
  return { action: row.action, reason: optionalText(row.reason), previous: parseFactComparisonDetail(row.previous),
    candidate: parseFactComparisonDetail(row[targetKey]) }
}
export interface FactRevisionPreview { versionId: string; sha256: string; issues: string[]; changes: FactComparisonChange[]
  summary: { additions: number; corrections: number; removals: number; unchanged: number }; unchangedWindows: number }
export async function prepareFactRevision(requestId: string, candidateId: string, fingerprint: string, reason: string, options: Options = {}): Promise<string> {
  return text((await call("prepare_common_library_fact_revision", { p_request_id: requestId, p_candidate_id: candidateId,
    p_candidate_sha256: fingerprint, p_rationale: reason }, options)).version_id)
}
export async function getFactRevisionPreview(versionId: string, options: Options = {}): Promise<FactRevisionPreview> {
  const row = await call("preview_common_library_fact_revision", { p_version_id: versionId }, options)
  if (!Array.isArray(row.issues) || !Array.isArray(row.changes)) throw new Error("Invalid common fact comparison")
  const summary = object(row.fact_summary)
  function count(value: unknown): number {
    if (typeof value !== "number" || !Number.isInteger(value) || value < 0) throw new Error("Invalid common fact comparison")
    return value
  }
  const sha256 = text(row.content_sha256)
  if (!/^[0-9a-f]{64}$/.test(sha256)) throw new Error("Invalid common fact comparison")
  return { versionId: text(row.version_id), sha256, issues: row.issues.map((value) => text(object(value).code)),
    summary: { additions: count(summary.additions), corrections: count(summary.corrections), removals: count(summary.removals), unchanged: count(summary.unchanged) },
    unchangedWindows: count(row.unchanged_windows),
    changes: row.changes.map((value) => parseFactComparisonChange(value, "candidate")) }
}
export async function checkFactRevision(versionId: string, sha256: string, options: Options = {}): Promise<{ id: string; issues: number }> {
  const row = await call("check_common_library_fact_revision", { p_version_id: versionId, p_expected_sha256: sha256 }, options)
  if (typeof row.issue_count !== "number" || !Number.isInteger(row.issue_count)) throw new Error("Invalid common fact comparison")
  return { id: text(row.check_id), issues: row.issue_count }
}
export async function publishFactRevision(versionId: string, sha256: string, checkId: string, options: Options = {}): Promise<void> {
  await call("publish_common_library_fact_revision", { p_version_id: versionId, p_expected_sha256: sha256, p_check_id: checkId }, options)
}
