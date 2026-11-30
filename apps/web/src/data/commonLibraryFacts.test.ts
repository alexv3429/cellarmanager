import { describe, expect, it, vi } from "vitest"
import { getCommonSubjectFacts } from "./commonLibraryFacts"

const narrative = { id: "f1", family: "narrative", origin: "producer_statement", status: "reviewed", published: true,
  predecessor_id: null, first_vintage_year: null, last_vintage_year: null, wine_color: null,
  narrative: { language: "fr", history: "Synthetic history", terroir: null, vinification: null, ageing: null,
    service: null, pairing: null, style: null }, grape: null, structure: null, sources: [] }
describe("common typed facts reader", () => {
  it("returns typed facts without depending on household data", async () => {
    const rpc = vi.fn().mockResolvedValue({ data: { items: [narrative], has_more: false }, error: null })
    const result = await getCommonSubjectFacts("producer", "p", 0, { rpc })
    expect(rpc).toHaveBeenCalledWith("get_common_library_subject_facts", { p_kind: "producer", p_subject_id: "p", p_limit: 50, p_offset: 0 })
    expect(result.items[0].values).toEqual([{ label: "History", value: "Synthetic history" }])
    expect(result.items[0].published).toBe(true)
  })
  it("rejects malformed or ambiguous typed values", async () => {
    const rpc = vi.fn().mockResolvedValue({ data: { items: [{ ...narrative, narrative: { ...narrative.narrative, pairing: "Other" } }], has_more: false }, error: null })
    await expect(getCommonSubjectFacts("producer", "p", 0, { rpc })).rejects.toThrow("Invalid common fact response")
  })
})
