import type { CommonSubjectKind } from "./commonLibrary"

export interface CommonWorkItem { id: string; kind: CommonSubjectKind; subjectId: string; subjectName: string; family: string; hasSupport: boolean }
export interface CommonWorkPage { items: CommonWorkItem[]; total: number; withoutSupport: number; hasMore: boolean }
type Rpc = (name: string, args: Record<string, unknown>) => PromiseLike<{ data?: unknown; error: { message: string } | null }>
const kinds: string[] = ["producer", "product", "release", "package", "appellation", "region"]
export async function getCommonLibraryWork(offset = 0, rpc?: Rpc): Promise<CommonWorkPage> {
  if (!rpc) { const { supabase } = await import("./supabase"); rpc = supabase.rpc.bind(supabase) }
  const result = await rpc("get_common_library_work_queue", { p_offset: offset, p_limit: 50 })
  if (result.error) throw new Error(result.error.message)
  const page = result.data as Record<string, unknown> | null
  if (!page || !Array.isArray(page.items) || !Number.isInteger(page.total) || !Number.isInteger(page.without_support)
    || typeof page.has_more !== "boolean") throw new Error("Invalid common library work response")
  const items = page.items.map((value: unknown) => {
    if (!value || typeof value !== "object" || Array.isArray(value)) throw new Error("Invalid common library work response")
    const row = value as Record<string, unknown>
    if (typeof row.id !== "string" || typeof row.kind !== "string" || !kinds.includes(row.kind)
      || typeof row.subject_id !== "string" || typeof row.subject_name !== "string" || typeof row.family !== "string"
      || typeof row.has_support !== "boolean") throw new Error("Invalid common library work response")
    return { id: row.id, kind: row.kind as CommonSubjectKind, subjectId: row.subject_id,
      subjectName: row.subject_name, family: row.family, hasSupport: row.has_support }
  })
  return { items, total: page.total as number, withoutSupport: page.without_support as number, hasMore: page.has_more }
}
