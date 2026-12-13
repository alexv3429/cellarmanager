import { parseEditorialInformation, type EditorialInformation } from "./drinkingWindowEditorialText"

export type CommonSubjectKind = "producer" | "product" | "release" | "package" | "appellation" | "region"
export type CommonSearchKind = CommonSubjectKind | "all" | "place"

export interface CommonSubject {
  id: string
  kind: CommonSubjectKind
  name: string
  detail: string | null
  parentId: string | null
}

export interface CommonPage<T> { items: T[]; hasMore: boolean }

export interface CommonWindow {
  id: string
  versionId: string
  versionNumber: number
  versionStatus: "draft" | "active"
  subjectHash: string | null
  scope: string
  vintage: number
  color: string
  formatMl: number | null
  producerName: string | null
  productName: string | null
  appellationName: string | null
  regionName: string | null
  firstTrialYear: number
  bestStartYear: number
  bestEndYear: number
  rationale: string
  editorial?: EditorialInformation | null
  sources: { name: string; url: string | null; part: string; role: string; reviewStatus: string; reuseRight: string }[]
}

export interface CommonSubjectDetails {
  subject: CommonSubject
  aliases: string[]
  children: CommonPage<CommonSubject>
  windows: CommonPage<CommonWindow> & { publishedCount: number; draftCount: number }
}

interface Options {
  rpc?: (name: string, args: Record<string, unknown>) => PromiseLike<{ data?: unknown; error: { message: string } | null }>
}

const kinds: CommonSubjectKind[] = ["producer", "product", "release", "package", "appellation", "region"]

function object(value: unknown): Record<string, unknown> {
  if (!value || typeof value !== "object" || Array.isArray(value)) throw new Error("Invalid common library response")
  return value as Record<string, unknown>
}
function text(value: unknown): string {
  if (typeof value !== "string" || !value.trim()) throw new Error("Invalid common library response")
  return value
}
function nullableText(value: unknown): string | null {
  return value === null ? null : text(value)
}
function number(value: unknown): number {
  if (!Number.isInteger(value)) throw new Error("Invalid common library response")
  return value as number
}
function list<T>(value: unknown, parse: (item: unknown) => T): CommonPage<T> {
  const page = object(value)
  if (!Array.isArray(page.items) || typeof page.has_more !== "boolean") throw new Error("Invalid common library response")
  return { items: page.items.map(parse), hasMore: page.has_more }
}
function subject(value: unknown): CommonSubject {
  const item = object(value)
  const kind = text(item.kind) as CommonSubjectKind
  if (!kinds.includes(kind)) throw new Error("Invalid common library subject")
  return { id: text(item.id), kind, name: text(item.name),
    detail: nullableText(item.detail ?? item.parent_name ?? null), parentId: nullableText(item.parent_id ?? null) }
}
function windowRow(value: unknown): CommonWindow {
  const row = object(value)
  if (row.version_status !== "draft" && row.version_status !== "active") throw new Error("Invalid common library window status")
  if (row.version_status === "draft" ? typeof row.subject_hash !== "string" || !/^[0-9a-f]{64}$/.test(row.subject_hash)
    : row.subject_hash !== null) throw new Error("Invalid common library window hash")
  if (!Array.isArray(row.sources)) throw new Error("Invalid common library sources")
  return {
    id: text(row.id), versionId: text(row.version_id), versionNumber: number(row.version_number),
    versionStatus: row.version_status, scope: text(row.scope), vintage: number(row.vintage_year), color: text(row.wine_color),
    subjectHash: nullableText(row.subject_hash),
    formatMl: row.format_ml === null ? null : number(row.format_ml),
    producerName: nullableText(row.producer_name), productName: nullableText(row.product_name),
    appellationName: nullableText(row.appellation_name), regionName: nullableText(row.region_name),
    firstTrialYear: number(row.first_trial_year), bestStartYear: number(row.best_start_year), bestEndYear: number(row.best_end_year),
    rationale: text(row.rationale), ...(row.editorial == null ? {} : { editorial: parseEditorialInformation(row.editorial) }), sources: row.sources.map((entry) => {
      const source = object(entry)
      return { name: text(source.name), url: nullableText(source.url), part: text(source.part), role: text(source.role),
        reviewStatus: text(source.review_status), reuseRight: text(source.reuse_right) }
    }),
  }
}
async function call(name: string, args: Record<string, unknown>, options: Options): Promise<unknown> {
  let rpc = options.rpc
  if (!rpc) {
    const { supabase } = await import("./supabase")
    rpc = supabase.rpc.bind(supabase)
  }
  const result = await rpc(name, args)
  if (result.error) throw new Error(result.error.message)
  return result.data
}

export async function searchCommonLibrary(kind: CommonSearchKind, query: string,
  parentId: string | null = null, offset = 0, options: Options = {}): Promise<CommonPage<CommonSubject>> {
  return list(await call("search_common_library_subjects", {
    p_kind: kind, p_query: query, p_parent_id: parentId, p_limit: 30, p_offset: offset,
  }, options), subject)
}

export async function getCommonLibrarySubject(kind: CommonSubjectKind, id: string,
  windowOffset = 0, options: Options = {}): Promise<CommonSubjectDetails> {
  const result = object(await call("get_common_library_subject", {
    p_kind: kind, p_id: id, p_window_limit: 50, p_window_offset: windowOffset,
  }, options))
  if (!Array.isArray(result.aliases)) throw new Error("Invalid common library aliases")
  const selected = subject(result.subject)
  if (selected.id !== id || selected.kind !== kind) throw new Error("Common library subject mismatch")
  const windows = object(result.windows)
  return { subject: selected, aliases: result.aliases.map(text), children: list(result.children, subject),
    windows: { ...list(windows, windowRow), publishedCount: number(windows.published_count), draftCount: number(windows.draft_count) } }
}
