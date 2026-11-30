import type { CommonPage, CommonSubjectKind } from "./commonLibrary"

export interface CommonFact {
  id: string; family: "narrative" | "grape" | "structure"; origin: string; status: string; published: boolean
  predecessorId: string | null; firstVintage: number | null; lastVintage: number | null; color: string | null
  values: { label: string; value: string }[]
  sources: { name: string; url: string | null; role: string; status: string; rights: string }[]
}
interface Options { rpc?: (name: string, args: Record<string, unknown>) => PromiseLike<{ data?: unknown; error: { message: string } | null }> }
function object(value: unknown): Record<string, unknown> {
  if (!value || typeof value !== "object" || Array.isArray(value)) throw new Error("Invalid common fact response")
  return value as Record<string, unknown>
}
function text(value: unknown): string {
  if (typeof value !== "string" || !value.trim()) throw new Error("Invalid common fact response")
  return value
}
function nullableText(value: unknown): string | null { return value === null ? null : text(value) }
function nullableYear(value: unknown): number | null {
  if (value === null) return null
  if (typeof value !== "number" || !Number.isInteger(value)) throw new Error("Invalid common fact response")
  return value
}
const narrativeFields: Record<string, string> = { history: "History", terroir: "Terroir", vinification: "Winemaking",
  ageing: "Ageing", service: "Serving", pairing: "Pairing advice", style: "Wine style" }
const structureFields: Record<string, string> = { body: "Body", acidity: "Acidity", tannin: "Tannin",
  sweetness: "Sweetness", alcohol: "Alcohol", freshness: "Freshness", savory: "Savory" }
function fact(value: unknown): CommonFact {
  const row = object(value)
  if (row.family !== "narrative" && row.family !== "grape" && row.family !== "structure") throw new Error("Invalid common fact response")
  if (typeof row.published !== "boolean" || !Array.isArray(row.sources)) throw new Error("Invalid common fact response")
  const values: CommonFact["values"] = []
  if (row.family === "narrative") {
    const narrative = object(row.narrative)
    for (const [key, label] of Object.entries(narrativeFields)) if (narrative[key] !== null) values.push({ label, value: text(narrative[key]) })
    if (values.length !== 1) throw new Error("Invalid common fact response")
  } else if (row.family === "grape") {
    const grape = object(row.grape)
    values.push({ label: "Grape", value: text(grape.name) })
    if (grape.percentage !== null) {
      if (typeof grape.percentage !== "number" || !Number.isFinite(grape.percentage)) throw new Error("Invalid common fact response")
      values.push({ label: "Proportion", value: `${grape.percentage} %` })
    }
  } else {
    const structure = object(row.structure)
    for (const [key, label] of Object.entries(structureFields)) if (structure[key] !== null) {
      if (typeof structure[key] !== "number" || !Number.isFinite(structure[key])) throw new Error("Invalid common fact response")
      values.push({ label, value: `${structure[key]} / 5` })
    }
    if (!values.length) throw new Error("Invalid common fact response")
  }
  return { id: text(row.id), family: row.family, origin: text(row.origin), status: text(row.status), published: row.published,
    predecessorId: nullableText(row.predecessor_id), firstVintage: nullableYear(row.first_vintage_year),
    lastVintage: nullableYear(row.last_vintage_year), color: nullableText(row.wine_color), values,
    sources: row.sources.map((value) => { const source = object(value); return { name: text(source.name), url: nullableText(source.url),
      role: text(source.role), status: text(source.review_status), rights: text(source.reuse_right) } }) }
}
export async function getCommonSubjectFacts(kind: CommonSubjectKind, id: string, offset = 0, options: Options = {}): Promise<CommonPage<CommonFact>> {
  let rpc = options.rpc
  if (!rpc) { const { supabase } = await import("./supabase"); rpc = supabase.rpc.bind(supabase) }
  const result = await rpc("get_common_library_subject_facts", { p_kind: kind, p_subject_id: id, p_limit: 50, p_offset: offset })
  if (result.error) throw new Error(result.error.message)
  const page = object(result.data)
  if (!Array.isArray(page.items) || typeof page.has_more !== "boolean") throw new Error("Invalid common fact response")
  return { items: page.items.map(fact), hasMore: page.has_more }
}
