import { describe, expect, it } from "vitest"
import { getCommonLibrarySubject, searchCommonLibrary } from "./commonLibrary"

const producer = { id: "producer", kind: "producer", name: "Synthetic producer", detail: null, parent_id: null }
const draftWindow = { id: "row", version_id: "draft", version_number: 2, version_status: "draft", scope: "release",
  subject_hash: "a".repeat(64),
  vintage_year: 2022, wine_color: "red", format_ml: 750, producer_name: "Synthetic producer",
  product_name: "Synthetic cuvée", appellation_name: "Synthetic appellation", region_name: "Synthetic region",
  first_trial_year: 2025, best_start_year: 2028, best_end_year: 2035, rationale: "Synthetic example",
  sources: [{ name: "Synthetic source", url: "https://example.invalid/", part: "first_trial", role: "supports",
    review_status: "pending", reuse_right: "unknown" }] }
const details = { subject: producer, aliases: ["Alias"], children: { items: [], has_more: false },
  windows: { items: [draftWindow], has_more: false, published_count: 0, draft_count: 1 } }

describe("common library SQL boundary", () => {
  it("queries canonical entities without a household identifier", async () => {
    const rpc = async (name: string, args: Record<string, unknown>) => {
      expect(name).toBe("search_common_library_subjects")
      expect(args).toEqual({ p_kind: "producer", p_query: "Synthetic", p_parent_id: null, p_limit: 30, p_offset: 0 })
      return { data: { items: [producer], has_more: false }, error: null }
    }
    const result = await searchCommonLibrary("producer", "Synthetic", null, 0, { rpc })
    expect(result.items[0]).toMatchObject({ id: "producer", kind: "producer", name: "Synthetic producer" })
  })

  it("retains draft status, three dates and relational source attribution", async () => {
    const result = await getCommonLibrarySubject("producer", "producer", 0, { rpc: async () => ({ data: details, error: null }) })
    expect(result.windows.items[0]).toMatchObject({ versionStatus: "draft", firstTrialYear: 2025,
      bestStartYear: 2028, bestEndYear: 2035, sources: [{ name: "Synthetic source", reviewStatus: "pending" }] })
  })

  it("refuses mismatched identity and unexpected published states", async () => {
    await expect(getCommonLibrarySubject("region", "producer", 0, { rpc: async () => ({ data: details, error: null }) }))
      .rejects.toThrow("subject mismatch")
    await expect(getCommonLibrarySubject("producer", "producer", 0, { rpc: async () => ({ data: {
      ...details, windows: { items: [{ ...draftWindow, version_status: "untrusted" }], has_more: false, published_count: 0, draft_count: 1 },
    }, error: null }) })).rejects.toThrow("window status")
  })
})
