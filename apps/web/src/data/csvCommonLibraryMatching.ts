import type { CsvWineMatchResult } from "./csvWineMatching"
import type { WineCatalogEntry } from "./wineCatalog"

type Rpc = (name: string, parameters: Record<string, unknown>) => PromiseLike<{
  data?: unknown
  error: { message: string } | null
}>

interface CommonMatch {
  recordNumber: number
  wineIds: string[]
}

function eligible(result: CsvWineMatchResult): boolean {
  const { producer, cuvee, color, formatMl, area, appellation } = result.row.fields
  return result.classification === "new" && !!producer && producer.length <= 200 && !!cuvee && cuvee.length <= 200 &&
    !!color && color.length <= 80 && formatMl !== null && formatMl > 0 && formatMl <= 30000 &&
    (area?.length ?? 0) <= 200 && (appellation?.length ?? 0) <= 200
}

export function hasCommonLibraryImportCandidates(results: CsvWineMatchResult[]): boolean {
  return results.some(eligible)
}

export async function previewCsvCommonLibraryMatches(
  householdId: string,
  results: CsvWineMatchResult[],
  options: { rpc?: Rpc } = {},
): Promise<CommonMatch[]> {
  const rows = results.filter(eligible).map(({ row }) => ({
    record_number: row.recordNumber,
    producer: row.fields.producer,
    cuvee: row.fields.cuvee,
    vintage: row.fields.vintage,
    color: row.fields.color,
    format_ml: row.fields.formatMl,
    area: row.fields.area,
    appellation: row.fields.appellation,
  }))
  if (rows.length === 0) return []
  let rpc = options.rpc
  if (!rpc) {
    const { supabase } = await import("./supabase")
    rpc = supabase.rpc.bind(supabase)
  }
  const output: CommonMatch[] = []
  for (let offset = 0; offset < rows.length; offset += 100) {
    const batch = rows.slice(offset, offset + 100)
    const { data, error } = await rpc("preview_common_library_import_matches", {
      p_household_id: householdId,
      p_rows: batch,
    })
    if (error) throw new Error(error.message)
    if (!Array.isArray(data) || data.length !== batch.length) throw new Error("Invalid common library import response")
    const expected = new Set(batch.map((row) => row.record_number))
    const seen = new Set<number>()
    for (const value of data) {
      if (!value || typeof value !== "object" || Array.isArray(value)) throw new Error("Invalid common library import response")
      const item = value as Record<string, unknown>
      const recordNumber = Number(item.record_number)
      if (!Number.isInteger(recordNumber) || !expected.has(recordNumber) || seen.has(recordNumber) ||
          !Array.isArray(item.candidate_wine_ids) || item.candidate_wine_ids.some((id) => typeof id !== "string") ||
          new Set(item.candidate_wine_ids).size !== item.candidate_wine_ids.length) {
        throw new Error("Invalid common library import response")
      }
      seen.add(recordNumber)
      output.push({ recordNumber, wineIds: item.candidate_wine_ids as string[] })
    }
  }
  return output
}

export function applyCsvCommonLibraryMatches(
  results: CsvWineMatchResult[],
  matches: CommonMatch[],
  wines: WineCatalogEntry[],
  householdId: string,
): CsvWineMatchResult[] {
  const byRecord = new Map(matches.map((match) => [match.recordNumber, match.wineIds]))
  const byWine = new Map(wines.filter((wine) => wine.household_id === householdId && !wine.merged_into_wine_id)
    .map((wine) => [wine.id, wine]))
  return results.map((result) => {
    if (result.classification !== "new") return result
    const ids = byRecord.get(result.row.recordNumber) ?? []
    const candidates = ids.map((id) => byWine.get(id)).filter((wine): wine is WineCatalogEntry => !!wine)
    // A stale or inconsistent response must not silently become a new wine.
    if (candidates.length !== ids.length) throw new Error("The cellar catalog changed; refresh it before importing")
    if (candidates.length === 0) return result
    return { ...result, candidates, classification: candidates.length === 1 ? "existing" : "ambiguous" }
  })
}
