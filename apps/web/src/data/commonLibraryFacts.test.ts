import { describe, expect, it, vi } from "vitest"
import { attachFactSource, createGrapeDraft, createNarrativeDraft, createStructureDraft, getCommonSubjectFacts, getFactSources, reviewFact } from "./commonLibraryFacts"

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

describe("common fact curation client", () => {
  it("creates a scoped correction without publishing it", async () => {
    const rpc = vi.fn().mockResolvedValue({ data: { revision_id: "revision", published: false }, error: null })
    await expect(createNarrativeDraft({ requestId: "request", kind: "producer", subjectId: "producer",
      origin: "producer_statement", category: "history", content: "History", language: "fr", predecessorId: "old",
      firstVintage: 2020, lastVintage: 2022, color: "red", confidence: 0.8 }, { rpc })).resolves.toBe("revision")
    expect(rpc).toHaveBeenCalledWith("create_common_library_narrative_draft", expect.objectContaining({
      p_request_id: "request", p_subject_id: "producer", p_predecessor_id: "old", p_first: 2020,
      p_last: 2022, p_color: "red", p_confidence: 0.8 }))
  })
  it("offers scoped sources and attaches the explicit selection", async () => {
    const rpc = vi.fn().mockResolvedValueOnce({ data: { items: [{ id: "source", name: "Source", url: null }], has_more: false }, error: null })
      .mockResolvedValueOnce({ data: { published: false }, error: null })
    expect((await getFactSources("revision", { rpc })).items[0].name).toBe("Source")
    await attachFactSource("revision", "source", { rpc })
    expect(rpc).toHaveBeenLastCalledWith("attach_common_library_fact_evidence", { p_revision_id: "revision", p_evidence_id: "source", p_role: "supports" })
  })
  it("creates typed grape and sensory facts without publishing", async () => {
    const rpc = vi.fn().mockResolvedValue({ data: { revision_id: "revision", published: false }, error: null })
    const scope = { requestId: "request", kind: "product" as const, subjectId: "product", origin: "editorial_estimate" as const }
    await createGrapeDraft({ ...scope, grape: "Synthetic grape", percentage: 40 }, { rpc })
    expect(rpc).toHaveBeenLastCalledWith("create_common_library_grape_draft", expect.objectContaining({ p_grape_name: "Synthetic grape", p_percentage: 40 }))
    await createStructureDraft({ ...scope, dimensions: { acidity: 4, body: 2 } }, { rpc })
    expect(rpc).toHaveBeenLastCalledWith("create_common_library_structure_draft", expect.objectContaining({ p_acidity: 4, p_body: 2, p_tannin: null }))
  })
  it("submits the fingerprint of the information the curator reviewed", async () => {
    const rpc = vi.fn().mockResolvedValue({ data: { published: false }, error: null })
    await reviewFact("revision", "observed-fingerprint", "Reviewed with sources", { rpc })
    expect(rpc).toHaveBeenCalledWith("review_common_library_fact", { p_revision_id: "revision",
      p_expected_sha256: "observed-fingerprint", p_reason: "Reviewed with sources" })
  })
})
