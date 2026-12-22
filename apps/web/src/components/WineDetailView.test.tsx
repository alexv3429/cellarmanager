// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { describe, expect, it, vi } from "vitest"
import { WineDetailView } from "./WineDetailView"
import { getWineDishReferences } from "../data/winePairing"
import { LibraryContext, emptyLibrary } from "./useLibrary"

vi.mock("../data/winePairing", async (original) => ({
  ...await original<typeof import("../data/winePairing")>(), getWineDishReferences: vi.fn(),
}))
vi.mock("@powersync/react", () => ({ useQuery: (query: string) => ({ data: query.includes("from wines\n") ? [{
  id: "wine", household_id: "household", producer: "Producer", cuvee: "Cuvée", vintage: 2022,
  color: "red", appellation: "Morgon", format_ml: 750,
}] : [], error: null, isLoading: false }) }))
vi.mock("../data/powersync/inventoryOperations", () => ({ queueAdd: vi.fn(), queueMove: vi.fn(), queueRemove: vi.fn() }))
vi.mock("../data/wineCatalogMutations", () => ({ updateWineCatalog: vi.fn() }))
vi.mock("./WineFactsPanel", () => ({ WineFactsPanel: () => <section data-testid="facts">Facts</section> }))
vi.mock("./WineMaturityPanel", () => ({ WineMaturityPanel: () => <section data-testid="maturity">Maturity</section> }))
vi.mock("./WinePersonalGuidancePanel", () => ({ WinePersonalGuidancePanel: () => <section data-testid="guidance">Service</section> }))
vi.mock("./WineAcquisitionsPanel", () => ({ WineAcquisitionsPanel: () => <section data-testid="acquisitions">Acquisitions</section> }))
vi.mock("./WineLibraryKnowledge", () => ({ WineLibraryKnowledge: () => null }))
vi.mock("./WineReferenceMatchReview", () => ({ WineReferenceMatchReview: () => null }))
vi.mock("./WineIdentityReviewPanel", () => ({ WineIdentityReviewPanel: () => null }))
vi.mock("./WineAgeingGroupReviewPanel", () => ({ WineAgeingGroupReviewPanel: () => null }))
vi.mock("./SharedWindowCandidatePanel", () => ({ SharedWindowCandidatePanel: () => null }))

describe("wine detail priorities", () => {
  it("puts stock and maturity first, and keeps administrative details and acquisitions folded", async () => {
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
    const container = document.createElement("div")
    const root = createRoot(container)
    await act(async () => root.render(<WineDetailView canManageCellar householdId="household" isOnline
      deviceRegistration={{ deviceIdByHousehold: {} } as never} onBack={() => undefined} onOpenMergedWine={() => undefined}
      returnView="inventory" userId="user" wineId="wine" />))
    const main = container.querySelector("main")!
    const stock = container.querySelector(".wine-detail-stock")!
    const maturity = container.querySelector('[data-testid="maturity"]')!
    const facts = container.querySelector('[data-testid="facts"]')!
    const guidance = container.querySelector('[data-testid="guidance"]')!
    expect(main.querySelector("h1")?.textContent).toBe("Cuvée 2022")
    expect(main.querySelector("header .wine-glass")?.getAttribute("data-tint")).toBe("red")
    expect(main.querySelector("header .wine-producer")?.textContent).toBe("Producer")
    const dates = main.querySelector("details.window-details") as HTMLDetailsElement
    expect(dates.open).toBe(false)
    expect(dates.contains(maturity)).toBe(true)
    expect(stock.closest("details")).toBeNull()
    expect(stock.compareDocumentPosition(facts) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy()
    expect(maturity.compareDocumentPosition(facts) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy()
    expect(facts.compareDocumentPosition(guidance) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy()
    expect(main.querySelector("header")?.textContent).toContain("Morgon")
    const advanced = container.querySelector("details.wine-detail-advanced") as HTMLDetailsElement
    expect(advanced.open).toBe(false)
    expect(advanced.querySelector('[data-testid="acquisitions"]')).not.toBeNull()
    expect(advanced.querySelector(".wine-detail-reference")).not.toBeNull()
    await act(async () => root.unmount())
    vi.unstubAllGlobals()
  })
})

it("withholds a previously permitted dish until a fresh online rights read completes", async () => {
  vi.clearAllMocks()
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  const proof = ["Producer", "Cuvée", 2022, 750, "red", null, "Morgon", null,
    null, null, null, null, null, null, null, null]
  const pending = Promise.withResolvers<Awaited<ReturnType<typeof getWineDishReferences>>>()
  vi.mocked(getWineDishReferences).mockResolvedValueOnce([{ id: "dish", names: { en: "Synthetic restricted dish" },
    sourceNames: [], profileKey: null, wineIdentity: proof, wineEditToken: "v1",
    pairing: { polarity: "positive", evidence: [{ strength: "strong", reason: "Synthetic reason", sources: [] }] } }])
    .mockReturnValueOnce(pending.promise)
  const lib = { ...emptyLibrary, identity_tokens: { wine: "v1" }, receipts: [], pending: 0, limited: false,
    retrying: false, failed: false, deposit: async () => {}, refresh: () => {} }
  const container = document.createElement("div")
  const root = createRoot(container)
  const open = vi.fn()
  const show = (online: boolean) => act(async () => root.render(<LibraryContext.Provider value={lib}>
    <WineDetailView canManageCellar householdId="household" isOnline={online}
      deviceRegistration={{ deviceIdByHousehold: {} } as never} onBack={() => undefined} onOpenMergedWine={() => undefined}
      onOpenPairing={open} returnView="inventory" userId="user" wineId="wine" />
  </LibraryContext.Provider>))
  try {
    await show(true)
    expect(container.textContent).toContain("Synthetic restricted dish")
    await show(false)
    expect(container.textContent).not.toContain("Synthetic restricted dish")
    await show(true)
    expect(container.textContent).not.toContain("Synthetic restricted dish")
    await act(async () => pending.resolve([]))
    expect(container.textContent).not.toContain("Synthetic restricted dish")
  } finally {
    await act(async () => root.unmount())
    vi.resetAllMocks()
    vi.unstubAllGlobals()
  }
})
