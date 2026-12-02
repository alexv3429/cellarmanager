import { describe, expect, it, vi } from "vitest"
import { checkFactRevision, getFactRevisionPreview, parseFactComparisonDetail, prepareFactRevision, publishFactRevision } from "./commonLibraryFactRevisions"
import { getRestorePreview } from "./selectiveReference"

const fact = { id: "f", subject_name: "Synthetic domain · Cuvée", subject_kind: "product", origin: "editorial_estimate",
  family: "narrative", first_vintage: 2022, last_vintage: 2022, color: "red", confidence: null,
  narrative: { language: "fr", history_text: "Synthetic history", terroir_text: null, vinification_text: null,
    ageing_text: null, service_text: null, pairing_text: null, style_text: null }, grape: null, structure: null,
  sources: [{ name: "Synthetic source", url: "https://example.invalid/", role: "supports", status: "reviewed", reuse_right: "allowed" }] }
describe("common fact release client", () => {
  it("parses the exact scoped fact comparison and sources", async () => {
    const rpc = vi.fn().mockResolvedValue({ data: { version_id: "v", content_sha256: "a".repeat(64), issues: [],
      fact_summary: { additions: 1, corrections: 0, removals: 0, unchanged: 2 }, unchanged_windows: 3,
      changes: [{ action: "add", previous: null, candidate: fact, reason: "Synthetic reason" }] }, error: null })
    const result = await getFactRevisionPreview("v", { rpc })
    expect(result.changes[0].candidate).toMatchObject({ subjectName: "Synthetic domain · Cuvée", firstVintage: 2022,
      values: [{ label: "History", value: "Synthetic history" }], sources: [{ name: "Synthetic source", rights: "allowed" }] })
  })
  it("passes the explicit review fingerprint and check identifier", async () => {
    const rpc = vi.fn().mockResolvedValueOnce({ data: { version_id: "v" }, error: null })
      .mockResolvedValueOnce({ data: { check_id: "check", issue_count: 0 }, error: null })
      .mockResolvedValueOnce({ data: {}, error: null })
    await prepareFactRevision("request", "f", "hash", "Synthetic reason", { rpc })
    await checkFactRevision("v", "sha", { rpc }); await publishFactRevision("v", "sha", "check", { rpc })
    expect(rpc).toHaveBeenNthCalledWith(1, "prepare_common_library_fact_revision", expect.objectContaining({ p_candidate_sha256: "hash" }))
    expect(rpc).toHaveBeenNthCalledWith(3, "publish_common_library_fact_revision", { p_version_id: "v", p_expected_sha256: "sha", p_check_id: "check" })
  })
  it("includes concentration, aromas and model status in the exact comparison", () => {
    const detail = parseFactComparisonDetail({ ...fact, family: "structure", structure: { body: 3, concentration: 4,
      aromas: ["fruit", "épices"], model_confidence: "low", interpretation: "modelled_hypothesis" } })
    expect(detail?.values).toContainEqual({ label: "Concentration", value: "4 / 5" })
    expect(detail?.values).toContainEqual({ label: "Aromas", value: "fruit, épices" })
    expect(detail?.values).toContainEqual({ label: "Nature", value: "Modelled hypothesis, not a measurement" })
  })
  it("requires fact differences whenever a restore is fact-aware", async () => {
    const response = { version_id: "r", content_sha256: "b".repeat(64), issues: [], changes: [],
      summary: { additions: 0, corrections: 0, removals: 0, unchanged: 0 }, fact_aware: true,
      fact_summary: { additions: 0, corrections: 1, removals: 0, unchanged: 1 },
      fact_changes: [{ action: "modify", previous: fact, target: { ...fact, id: "old" } }] }
    const rpc = vi.fn().mockResolvedValue({ data: response, error: null })
    const result = await getRestorePreview("r", { rpc })
    expect(result.factChanges?.[0].candidate?.id).toBe("old")
    expect(result.factSummary?.unchanged).toBe(1)
    rpc.mockResolvedValue({ data: { ...response, fact_changes: undefined }, error: null })
    await expect(getRestorePreview("r", { rpc })).rejects.toThrow("Invalid selective reference response")
  })
})
