import { describe, expect, it, vi } from "vitest"

import { cleanCsvMappedRow } from "./csvCleaning"
import { matchCsvWines } from "./csvWineMatching"
import { applyCsvCommonLibraryMatches, previewCsvCommonLibraryMatches } from "./csvCommonLibraryMatching"
import type { WineCatalogEntry } from "./wineCatalog"

const wine: WineCatalogEntry = {
  id: "wine-1", household_id: "cellar", producer: "Domaine Astral", cuvee: "Les Caillerets",
  vintage: 2022, color: "red", format_ml: 750, area: "Bourgogne", appellation: "Volnay",
}
function row(recordNumber: number) {
  return cleanCsvMappedRow({
    recordNumber, sourceLineStart: recordNumber, sourceLineEnd: recordNumber, unmapped: [],
    fields: { producer: "Astral", cuvee: "Caillerets", vintage: "2022", color: "red", formatMl: "750", quantity: "1" },
  })
}

describe("common-library spreadsheet reconciliation", () => {
  it("uses the shared matcher to reuse an existing household wine", async () => {
    const base = matchCsvWines([row(2)], [wine], "cellar")
    expect(base[0].classification).toBe("new")
    const rpc = vi.fn().mockResolvedValue({ data: [{ record_number: 2, candidate_wine_ids: ["wine-1"] }], error: null })
    const matches = await previewCsvCommonLibraryMatches("cellar", base, { rpc })
    expect(applyCsvCommonLibraryMatches(base, matches, [wine], "cellar")[0]).toMatchObject({
      classification: "existing", candidates: [{ id: "wine-1" }],
    })
    expect(rpc).toHaveBeenCalledWith("preview_common_library_import_matches", expect.objectContaining({ p_household_id: "cellar" }))
  })

  it("leaves multiple wines ambiguous and refuses stale or other-household IDs", () => {
    const base = matchCsvWines([row(2)], [wine], "cellar")
    const second = { ...wine, id: "wine-2" }
    expect(applyCsvCommonLibraryMatches(base, [{ recordNumber: 2, wineIds: ["wine-1", "wine-2"] }],
      [wine, second], "cellar")[0].classification).toBe("ambiguous")
    expect(() => applyCsvCommonLibraryMatches(base, [{ recordNumber: 2, wineIds: ["wine-private"] }],
      [{ ...wine, id: "wine-private", household_id: "other" }], "cellar")).toThrow("catalog changed")
  })

  it("rejects unexpected rows and batches large imports", async () => {
    const base = matchCsvWines(Array.from({ length: 101 }, (_, index) => row(index + 2)), [], "cellar")
    const rpc = vi.fn().mockImplementation((_name: string, params: Record<string, unknown>) => {
      const rows = params.p_rows as { record_number: number }[]
      return Promise.resolve({ data: rows.map((item) => ({ record_number: item.record_number, candidate_wine_ids: [] })), error: null })
    })
    await expect(previewCsvCommonLibraryMatches("cellar", base, { rpc })).resolves.toHaveLength(101)
    expect(rpc).toHaveBeenCalledTimes(2)
    const invalid = vi.fn().mockResolvedValue({ data: [{ record_number: 999, candidate_wine_ids: [] }], error: null })
    await expect(previewCsvCommonLibraryMatches("cellar", base.slice(0, 1), { rpc: invalid })).rejects.toThrow("Invalid")
  })
})
