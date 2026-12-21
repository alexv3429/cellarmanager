// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { describe, expect, it, vi } from "vitest"
import { WineDetailView } from "./WineDetailView"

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
