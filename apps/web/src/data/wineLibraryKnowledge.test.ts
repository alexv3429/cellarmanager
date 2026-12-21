import { beforeEach, describe, expect, it, vi } from "vitest"
import { getWineLibraryKnowledge } from "./wineLibraryKnowledge"
import { getCommonSubjectFacts, getPublishedCommonSubjectFacts, getSharedEditorialSubjectFacts } from "./commonLibraryFacts"
import { getCommonLibrarySubject, searchCommonLibrary } from "./commonLibrary"
import { exportFullProfileExchange, getReviewedProfileMappings, listFullProfileExchanges } from "./drinkingWindowProfileExchange"
import { getWineMaturity } from "./wineMaturity"
import { getHouseholdProducerSources } from "./householdProducerPreferences"
import type { WineCatalogEntry } from "./wineCatalog"

vi.mock("./commonLibraryFacts", () => ({ getCommonSubjectFacts: vi.fn(), getPublishedCommonSubjectFacts: vi.fn(), getSharedEditorialSubjectFacts: vi.fn() }))
vi.mock("./supabase", () => ({ supabase: { rpc: vi.fn(async () => ({ data: {}, error: null })) } }))
vi.mock("./commonLibrary", () => ({ getCommonLibrarySubject: vi.fn(), searchCommonLibrary: vi.fn() }))
vi.mock("./drinkingWindowProfileExchange", () => ({ exportFullProfileExchange: vi.fn(), getReviewedProfileMappings: vi.fn(), listFullProfileExchanges: vi.fn() }))
vi.mock("./wineMaturity", () => ({ getWineMaturity: vi.fn() }))
vi.mock("./householdProducerPreferences", () => ({ getHouseholdProducerSources: vi.fn() }))

const wine: WineCatalogEntry = { id: "wine", household_id: "household", producer: "Example", cuvee: "Hill",
  vintage: 2022, color: "red", appellation: "Example appellation", area: "Example region", format_ml: 750,
  wine_reference_id: "release", wine_reference_type: "release" }
const profile = { id: "producer-profile", kind: "producer" as const, name: "Domaine Example", documentSha256: "x",
  schemaVersion: "1.1.0", datasetVersion: "1.0.0", releaseCount: 1, submittedAt: "" }
const empty = { items: [], hasMore: false }

beforeEach(() => {
  vi.resetAllMocks()
  vi.mocked(getWineMaturity).mockResolvedValue({ producerRules: { status: "ok", applicable: [], selected: null,
    context: { producerId: "producer", producerName: "Example", productId: "product", productName: "Hill",
      regionId: "region", regionName: "Example region", appellationId: "appellation", appellationName: "Example appellation" } } } as never)
  vi.mocked(getPublishedCommonSubjectFacts).mockResolvedValue(empty)
  vi.mocked(getSharedEditorialSubjectFacts).mockResolvedValue(empty)
  vi.mocked(getCommonSubjectFacts).mockResolvedValue(empty)
  vi.mocked(searchCommonLibrary).mockImplementation(async (kind) => ({ hasMore: false, items: [{
    id: kind === "region" ? "region" : "appellation", kind: kind as "region" | "appellation",
    name: kind === "region" ? "Example region" : "Example appellation", detail: null, parentId: null,
  }] }))
  vi.mocked(listFullProfileExchanges).mockResolvedValue([profile])
  vi.mocked(getReviewedProfileMappings).mockResolvedValue({ producer_id: "producer", cuvees: { hill: "product" } })
  vi.mocked(exportFullProfileExchange).mockResolvedValue({ language: "fr", producer: { general_style: "Producer style", source_ids: ["source"] },
    cuvees: [{ id: "hill", style_summary: "Cuvée style", site_description: "Hill terroir", grape: "Gamay", source_ids: ["source"] }],
    vintage_effects: [
      { vintage: 2022, color: "red", applies_to_cuvee_ids: ["hill"], producer_specific_observation: "2022 context", source_ids: ["source"] },
      { vintage: 2021, color: "red", applies_to_cuvee_ids: ["hill"], producer_specific_observation: "Wrong vintage" },
      { vintage: 2022, color: "white", applies_to_cuvee_ids: ["hill"], producer_specific_observation: "Wrong color" },
    ], sources: [{ id: "source", title: "Source", url: "https://example.test/" }] })
})

describe("wine library knowledge", () => {
  it("reads beyond page one, keeps available facts on failure and recovers without resubmission", async () => {
    let interrupted = true
    const contribution = (id: string) => ({
      id, status: "editorial", published: false, color: null, firstVintage: null, lastVintage: null,
      values: [{ label: "History", value: id }], sources: [],
    })
    vi.mocked(getSharedEditorialSubjectFacts).mockImplementation(async (kind, _id, offset = 0) => {
      if (kind !== "product") return empty
      if (offset && interrupted) throw new Error("Connection interrupted")
      return { hasMore: !offset, items: [contribution(offset ? "Second pointer" : "First pointer")] as never }
    })
    const limited = await getWineLibraryKnowledge(wine, false)
    expect(limited.partial).toBe(true)
    expect(limited.items.map((item) => item.text)).toEqual(["First pointer"])
    interrupted = false
    const complete = await getWineLibraryKnowledge(wine, false)
    expect(complete.partial).toBe(false)
    expect(complete.items.map((item) => item.text)).toEqual(["First pointer", "Second pointer"])
    expect(getSharedEditorialSubjectFacts).toHaveBeenCalledWith("product", "product", 1)
    expect(listFullProfileExchanges).not.toHaveBeenCalled()
  })

  it("cannot establish unique place context or report absence from a stalled page", async () => {
    vi.mocked(listFullProfileExchanges).mockResolvedValue([{ ...profile, kind: "region", name: "Example region" }])
    vi.mocked(searchCommonLibrary).mockResolvedValue({
      hasMore: true, items: [{ id: "region", kind: "region", name: "Example region", detail: null, parentId: null }],
    })
    const result = await getWineLibraryKnowledge(wine, true)
    expect(result.partial).toBe(true)
    expect(result.items).toEqual([])
    expect(searchCommonLibrary).toHaveBeenCalledTimes(4)
  })

  it("uses only published readers for a non-curator", async () => {
    await getWineLibraryKnowledge(wine, false)
    expect(getPublishedCommonSubjectFacts).toHaveBeenCalledTimes(5)
    expect(getCommonSubjectFacts).not.toHaveBeenCalled()
    expect(listFullProfileExchanges).not.toHaveBeenCalled()
    expect(exportFullProfileExchange).not.toHaveBeenCalled()
  })

  it("makes authorized editorial facts available without reading curator-only documents", async () => {
    vi.mocked(getSharedEditorialSubjectFacts).mockImplementation(async (kind) => kind === "producer" ? {
      hasMore: false, items: [{ status: "editorial", published: false, color: null, firstVintage: null,
        lastVintage: null, language: "fr", values: [{ label: "Style", value: "Estimation éditoriale" }],
        sources: [{ name: "Profil éditorial", url: null }] }] as never,
    } : empty)
    const { items } = await getWineLibraryKnowledge(wine, false)
    expect(items).toEqual(expect.arrayContaining([expect.objectContaining({ text: "Estimation éditoriale",
      editorialShared: true, published: false, reviewed: false })]))
    expect(getCommonSubjectFacts).not.toHaveBeenCalled()
    expect(exportFullProfileExchange).not.toHaveBeenCalled()
  })

  it("uses reviewed producer and cuvée mappings and only the matching vintage and color", async () => {
    const { items } = await getWineLibraryKnowledge(wine, true)
    expect(items.map((item) => item.text)).toEqual(expect.arrayContaining(["Producer style", "Cuvée style", "Hill terroir", "Gamay", "2022 context"]))
    expect(items.map((item) => item.text)).not.toContain("Wrong vintage")
    expect(items.map((item) => item.text)).not.toContain("Wrong color")
    expect(items.every((item) => !item.published)).toBe(true)
    expect(items[0].sources).toEqual([{ name: "Source", url: "https://example.test/" }])
  })

  it("does not infer a producer or cuvée when the reviewed mapping disagrees", async () => {
    vi.mocked(getReviewedProfileMappings).mockResolvedValue({ producer_id: "other", cuvees: { hill: "product" } })
    expect((await getWineLibraryKnowledge(wine, true)).items).toEqual([])
    expect(exportFullProfileExchange).not.toHaveBeenCalled()
    vi.mocked(getReviewedProfileMappings).mockResolvedValue({ producer_id: "producer", cuvees: { hill: "other" } })
    const { items } = await getWineLibraryKnowledge(wine, true)
    expect(items.map((item) => item.text)).toEqual(["Producer style"])
  })

  it("rejects unsafe source links", async () => {
    vi.mocked(exportFullProfileExchange).mockResolvedValue({ language: "fr", producer: { general_style: "Style", source_ids: ["s"] },
      sources: [{ id: "s", title: "Source", url: "javascript:alert(1)" }] })
    expect((await getWineLibraryKnowledge(wine, true)).items[0].sources).toEqual([{ name: "Source", url: null }])
  })

  it("keeps available information when an unrelated profile fails", async () => {
    vi.mocked(getCommonSubjectFacts).mockRejectedValueOnce(new Error("unavailable"))
    const result = await getWineLibraryKnowledge(wine, true)
    expect(result.partial).toBe(true)
    expect(result.items.map((item) => item.text)).toContain("Cuvée style")
  })

  it("uses an already linked product even when the maturity identity is incomplete", async () => {
    vi.mocked(getWineMaturity).mockResolvedValue({ producerRules: { status: "region_not_confirmed", context: null, applicable: [], selected: null } } as never)
    vi.mocked(getCommonLibrarySubject).mockImplementation(async (kind, id) => ({ subject: {
      kind, id, name: kind === "producer" ? "Example" : "Hill", parentId: kind === "release" ? "product" : kind === "product" ? "producer" : null,
      detail: null }, aliases: [], children: empty, windows: { ...empty, publishedCount: 0, draftCount: 0 } }))
    const result = await getWineLibraryKnowledge(wine, true)
    expect(result.items.map((item) => item.text)).toContain("Cuvée style")
  })

  it("keeps vintage context for the matched cuvée without attributing another cuvée's details", async () => {
    vi.mocked(exportFullProfileExchange).mockResolvedValue({ language: "fr", producer: { general_style: "Style" },
      cuvees: [{ id: "hill", name: "Côte du Py", aliases: ["Py"], color: "red", grape: "Gamay" },
        { id: "james", name: "Côte du Py James", aliases: ["James"], color: "red" }],
      vintage_effects: [{ vintage: 2022, color: "red", applies_to_cuvee_ids: ["hill", "james"],
        producer_specific_observation: "Année chaude ; Côte du Py dense ; James a subi la grêle." }] })
    const result = await getWineLibraryKnowledge(wine, true)
    expect(result.items.map((item) => item.text)).toContain("Gamay")
    expect(result.items.map((item) => item.text)).toContain("Année chaude ; Côte du Py dense")
    expect(result.items.map((item) => item.text).join(" ")).not.toContain("James")
  })

  it("does not attribute a format-specific cuvée to another format", async () => {
    vi.mocked(exportFullProfileExchange).mockResolvedValue({ producer: { general_style: "Style" },
      cuvees: [{ id: "hill", grape: "Gamay", color: "red", format_constraint_ml: 1500 }] })
    const result = await getWineLibraryKnowledge(wine, true)
    expect(result.items.map((item) => item.text)).toEqual(["Style"])
  })

  it("reuses the cellar producer decision and labels an exact documentary cuvée match as unconfirmed", async () => {
    vi.mocked(getWineMaturity).mockResolvedValue({ producerRules: { status: "canonical_identity_required", context: null, applicable: [], selected: null } } as never)
    vi.mocked(getHouseholdProducerSources).mockResolvedValue([{ sourceText: "Example", normalized: "example", wineCount: 1,
      producerId: "producer", canonicalName: "Example", suggestions: [] }])
    vi.mocked(getReviewedProfileMappings).mockResolvedValue({ producer_id: "producer" })
    vi.mocked(exportFullProfileExchange).mockResolvedValue({ language: "fr", producer: { general_style: "Producer style" },
      cuvees: [{ id: "hill", name: "Hill", appellation: "Example appellation", color: "red", grape: "Gamay" }] })
    const result = await getWineLibraryKnowledge({ ...wine, wine_reference_id: null, wine_reference_type: null }, true, true)
    expect(result.items.find((item) => item.text === "Producer style")?.provisionalIdentity).toBeUndefined()
    expect(result.items.find((item) => item.text === "Gamay")?.provisionalIdentity).toBe(true)
  })

  it("does not match an old vintage to a cuvée name used only later", async () => {
    vi.mocked(getWineMaturity).mockResolvedValue({ producerRules: { status: "canonical_identity_required", context: null, applicable: [], selected: null } } as never)
    vi.mocked(getHouseholdProducerSources).mockResolvedValue([{ sourceText: "Example", normalized: "example", wineCount: 1,
      producerId: "producer", canonicalName: "Example", suggestions: [] }])
    vi.mocked(getReviewedProfileMappings).mockResolvedValue({ producer_id: "producer" })
    vi.mocked(exportFullProfileExchange).mockResolvedValue({ producer: { general_style: "Style" }, cuvees: [{ id: "hill", name: "Hill",
      appellation: "Example appellation", color: "red", grape: "Gamay", name_history: [{ name: "Hill", from_vintage: 2024 }] }] })
    const result = await getWineLibraryKnowledge({ ...wine, wine_reference_id: null, wine_reference_type: null }, true, true)
    expect(result.items.map((item) => item.text)).toEqual(["Style"])
  })

  it("does not choose between ambiguous exact documentary cuvées", async () => {
    vi.mocked(getWineMaturity).mockResolvedValue({ producerRules: { status: "canonical_identity_required", context: null, applicable: [], selected: null } } as never)
    vi.mocked(getHouseholdProducerSources).mockResolvedValue([{ sourceText: "Example", normalized: "example", wineCount: 1,
      producerId: "producer", canonicalName: "Example", suggestions: [] }])
    vi.mocked(getReviewedProfileMappings).mockResolvedValue({ producer_id: "producer" })
    vi.mocked(exportFullProfileExchange).mockResolvedValue({ producer: { general_style: "Style" }, cuvees: [
      { id: "a", name: "Hill", appellation: "Example appellation", color: "red", grape: "Gamay" },
      { id: "b", name: "Hill", appellation: "Example appellation", color: "red", grape: "Pinot" },
    ] })
    const result = await getWineLibraryKnowledge({ ...wine, wine_reference_id: null, wine_reference_type: null }, true, true)
    expect(result.items.map((item) => item.text)).toEqual(["Style"])
  })

  it("only prepares a documentary date estimate for a confirmed exact release and format", async () => {
    vi.mocked(exportFullProfileExchange).mockResolvedValue({ language: "fr", producer: { general_style: "Style" },
      cuvees: [{ id: "hill", name: "Hill", color: "red" }], exact_release_calibrations: [
        { cuvee_id: "hill", vintage: 2022, format_ml: 750, release_existence: { status: "confirmed_by_named_vintage_source" },
          proposal: { first_trial_year: 2025, best_start_year: 2028, best_end_year: 2040, rationale: "Documentary estimate", date_origin: "curator_model_estimate_not_source_fact" } },
        { cuvee_id: "hill", vintage: 2022, format_ml: 1500, release_existence: { status: "confirmed_by_named_vintage_source" },
          proposal: { first_trial_year: 2026, best_start_year: 2030, best_end_year: 2045, rationale: "Another format", date_origin: "curator_model_estimate_not_source_fact" } },
      ] })
    const result = await getWineLibraryKnowledge(wine, true)
    expect(result.items.find((item) => item.text === "Documentary estimate")?.window)
      .toEqual({ firstTrialYear: 2025, bestStartYear: 2028, bestEndYear: 2040 })
    expect(result.items.some((item) => item.text === "Another format")).toBe(false)
  })

  it("uses a single matching place fallback but refuses competing ageing groups", async () => {
    vi.mocked(listFullProfileExchanges).mockResolvedValue([{ ...profile, id: "place-profile", kind: "appellation", name: "Example appellation" }])
    const group = { color: "red", members: [{ kind: "place", name: "Example appellation" }], windows: [{ vintage: 2022,
      first_trial_year: 2025, best_start_year: 2028, best_end_year: 2040, rationale: "Regional estimate", date_origin: "curator_model_estimate_not_source_fact" }] }
    vi.mocked(exportFullProfileExchange).mockResolvedValue({ language: "fr", place: { name: "Example appellation", region: "Example region" }, ageing_groups: [group] })
    expect((await getWineLibraryKnowledge(wine, true)).items.find((item) => item.category === "drinking-window-candidate")?.scope).toBe("appellation")
    vi.mocked(exportFullProfileExchange).mockResolvedValue({ language: "fr", place: { name: "Example appellation", region: "Example region" }, ageing_groups: [group, group] })
    expect((await getWineLibraryKnowledge(wine, true)).items.some((item) => item.category === "drinking-window-candidate")).toBe(false)
  })

  it("extracts explicitly modelled service and pairing for the confirmed cuvée only", async () => {
    vi.mocked(exportFullProfileExchange).mockResolvedValue({ language: "fr", producer: { general_style: "Style" },
      cuvees: [{ id: "hill", name: "Hill", color: "red" }], pairing_profiles: [
        { cuvee_id: "hill", scope: "general_cuvee_not_release", hypothesis_basis: "structural_inference_not_directly_tasted",
          service: { temperature_c: [15, 17], young_aeration_minutes: [30, 60] }, pairings: [
            { dish_key: "duck_breast", rationale: "Fruit and freshness", evidence_basis: "structural_inference_not_directly_tasted" }] },
        { cuvee_id: "other", scope: "general_cuvee_not_release", hypothesis_basis: "structural_inference_not_directly_tasted",
          service: { temperature_c: [5, 8] } },
      ] })
    const result = await getWineLibraryKnowledge(wine, true)
    expect(result.items.find((item) => item.category === "editorial-service")?.service?.temperatureMinC).toBe(15)
    expect(result.items.find((item) => item.category === "editorial-pairing")?.dishKey).toBe("duck_breast")
    expect(result.items.some((item) => item.service?.temperatureMinC === 5)).toBe(false)
  })
})
