// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { expect, it, vi } from "vitest"
import { WineDetailView } from "./WineDetailView"
import { LibraryContext, emptyLibrary } from "./useLibrary"
import { getWineMaturity } from "../data/wineMaturity"
import { LanguageContext } from "../i18n/LanguageContext"
import { translate } from "../i18n/messages"

const fixture = vi.hoisted(() => ({ occupied: 0, pending: false }))
vi.mock("@powersync/react", () => ({ useQuery: (query: string, args: unknown[]) => {
  const wine = { id: "wine", household_id: "household", producer: "Synthetic", cuvee: "Cliff", vintage: 2020,
    color: "white", format_ml: 750, appellation: null, area: null, merged_into_wine_id: null }
  const other = { ...wine, id: "other", cuvee: "Other" }
  const holding = { id: "holding", household_id: "household", wine_id: "wine", location_id: "aging", location_code: "A",
    producer: wine.producer, cuvee: wine.cuvee, vintage: wine.vintage, color: wine.color, format_ml: 750,
    quantity: 2, held_quantity: 0, revision: 1 }
  const locations = [{ id: "aging", household_id: "household", cellar_id: "cellar", code: "A", cellar_name: "Synthetic",
    capacity: null, hard_capacity: null, allowed_formats_ml: null, active: 1 },
    { id: "service", household_id: "household", cellar_id: "cellar", code: "S", cellar_name: "Synthetic",
      capacity: null, hard_capacity: 1, allowed_formats_ml: "[750]", active: 1 }]
  if (query.includes("as placement_occupied")) return { data: [{ id: "service", storage_purpose: "service", hard_capacity: 1,
    allowed_formats_ml: "[750]", is_active: 1, cellar_active: 1, placement_occupied: fixture.occupied, placement_pending: Number(fixture.pending) }], error: null, isLoading: false }
  if (query.includes("with scope(home, wine, manage)")) {
    const rows = [{ kind: "holding", wine_id: "wine", household_id: "household", value: JSON.stringify(holding) }]
    if (args?.[1] == null && fixture.pending) rows.push({ kind: "operation", wine_id: "other", household_id: "household", value: JSON.stringify({
      id: "pending-other", household_id: "household", wine_id: "other", operation_type: "ADD", status: "PENDING", quantity: 1,
      destination_location_id: "service", source_location_id: null, created_at_client: "2026-01-01T00:00:00Z" }) })
    return { data: rows, error: null, isLoading: false }
  }
  if (query.includes("from locations l join cellars")) return { data: locations, error: null, isLoading: false }
  if (query.includes("from wines")) return { data: args?.includes("wine") ? [wine] : [wine, other], error: null, isLoading: false }
  return { data: [], error: null, isLoading: false }
} }))
vi.mock("../data/powersync/inventoryOperations", () => ({ queueAdd: vi.fn(), queueMove: vi.fn(), queueRemove: vi.fn() }))
vi.mock("./WineOverrideRecovery", () => ({ WineOverrideRecovery: () => null }))
vi.mock("./LibrarySearch", () => ({ LibraryWineLink: () => null }))
vi.mock("../data/wineCatalogMutations", () => ({ updateWineCatalog: vi.fn() }))
vi.mock("../data/wineMaturity", async (original) => ({ ...await original<typeof import("../data/wineMaturity")>(),
  getWineMaturity: vi.fn(), supportsThreeMilestoneManualOverrides: vi.fn().mockResolvedValue(false) }))
vi.mock("../data/profileReviews", async (original) => ({ ...await original<typeof import("../data/profileReviews")>(),
  getProfileReviewInbox: vi.fn().mockResolvedValue({ items: [] }), getWineProfileReviewTargets: vi.fn().mockResolvedValue([]) }))
vi.mock("../data/winePairing", async (original) => ({ ...await original<typeof import("../data/winePairing")>(), getWineDishReferences: vi.fn().mockResolvedValue([]) }))
vi.mock("./WineFactsPanel", () => ({ WineFactsPanel: () => null }))
vi.mock("./WinePersonalGuidancePanel", () => ({ WinePersonalGuidancePanel: () => null }))
vi.mock("./WineAcquisitionsPanel", () => ({ WineAcquisitionsPanel: () => null }))
vi.mock("./WineLibraryKnowledge", () => ({ WineLibraryKnowledge: () => null }))
vi.mock("./WineReferenceMatchReview", () => ({ WineReferenceMatchReview: () => null }))
vi.mock("./WineIdentityReviewPanel", () => ({ WineIdentityReviewPanel: () => null }))
vi.mock("./WineAgeingGroupReviewPanel", () => ({ WineAgeingGroupReviewPanel: () => null }))
vi.mock("./SharedWindowCandidatePanel", () => ({ SharedWindowCandidatePanel: () => null }))

it.each([
  ["en", "Check available locations, space and bottle format before moving."],
  ["fr", "Vérifiez les emplacements disponibles, leur capacité et le format des bouteilles avant de les déplacer."],
] as const)("withdraws a mounted placement during an unsettled move in %s", async (language, expected) => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  const identity = ["Synthetic", "Cliff", 2020, 750, "white", null, null, null, null, null, null, null, null, null, null, null]
  const message = "Check available locations, space and bottle format before moving."
  const storage = { agingBottles: 2, serviceBottles: 0, totalBottles: 2, purpose: "split-service-and-aging", message: "Move 1 bottle to service storage.",
    move: { needed: true, possible: true, quantity: 1, toPurpose: "service", message: "Move 1 bottle to service storage." } }
  const data = { wineId: "wine", wineIdentity: identity, wineEditToken: "session", effectiveSource: "reviewed_reference", override: null,
    projection: null, reference: { firstTrialYear: 2025, bestStartYear: 2028, bestEndYear: 2035, matchedScope: "release", versionNumber: 1 },
    effectiveMaturity: { wineId: "wine", effectiveSource: "reviewed_reference", state: "ready", firstTrialYear: 2025, bestStartYear: 2028,
      bestEndYear: 2035, asOfDate: "2031-02-01", asOfYear: 2031, isPersonalized: false, personalYearShift: 0 }, effectiveStorage: storage }
  const blocked = { ...data, effectiveStorage: { ...storage, message, move: { ...storage.move, needed: false, possible: false, message } } }
  const delayed = Promise.withResolvers<typeof data>()
  vi.mocked(getWineMaturity).mockResolvedValueOnce(data as never).mockReturnValueOnce(delayed.promise as never).mockResolvedValue(blocked as never)
  const target = document.createElement("div")
  const root = createRoot(target)
  const library = { ...emptyLibrary, identity_tokens: { wine: "session" }, receipts: [], pending: 0, limited: false,
    retrying: false, failed: false, deposit: async () => {}, refresh: () => {} }
  const render = (online: boolean) => <LanguageContext.Provider value={{ language, preference: language, setSavedPreference: vi.fn(),
    t: (key, values) => translate(language, key, values) }}><LibraryContext.Provider value={library}><WineDetailView canManageCellar householdId="household" isOnline={online}
    deviceRegistration={{ deviceIdByHousehold: {} } as never} onBack={() => undefined} onOpenMergedWine={() => undefined}
    returnView="inventory" userId="user" wineId="wine" /></LibraryContext.Provider></LanguageContext.Provider>
  try {
    await act(async () => root.render(render(true)))
    expect(target.querySelector(".wine-maturity__storage")?.textContent).toContain(translate(language, "Move 1 bottle to service storage."))
    fixture.pending = true
    await act(async () => root.render(render(true)))
    expect(target.querySelector(".wine-maturity__storage")).toBeNull()
    fixture.pending = false
    fixture.occupied = 1
    await act(async () => root.render(render(true)))
    expect(target.querySelector(".wine-maturity__storage")?.textContent).toContain(expected)
    await act(async () => delayed.resolve(data))
    expect(target.querySelector(".wine-maturity__storage")?.textContent).toContain(expected)
    await act(async () => root.render(render(false)))
    expect(target.querySelector(".wine-maturity__storage")).toBeNull()
  } finally { await act(async () => root.unmount()); fixture.occupied = 0; fixture.pending = false; vi.clearAllMocks(); vi.unstubAllGlobals() }
})
