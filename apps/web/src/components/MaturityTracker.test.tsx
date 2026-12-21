// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { expect, it, vi } from "vitest"
import { MaturityTracker } from "./MaturityTracker"
import { useCellarStock } from "./useCellarStock"
import { useDinner } from "./DinnerContext"
import { getHouseholdMaturityOverview } from "../data/wineMaturity"

vi.mock("./useCellarStock", () => ({ useCellarStock: vi.fn() }))
vi.mock("./DinnerContext", () => ({ useDinner: vi.fn() }))
vi.mock("../data/wineMaturity", () => ({ getHouseholdMaturityOverview: vi.fn() }))

it("tracks only positive projected stock in selected cellars, groups positions, and links to the right wine", async () => {
  const position = (id: string, quantity: number, wine_id = "almond", household_id = "h") => ({
    wine_id, household_id, quantity, location_id: id, producer: "Marsh", cuvee: wine_id, vintage: null, format_ml: 1500,
  })
  const location = (id: string, cellar_id: string) => ({
    id, code: id, cellar_id, cellar_name: cellar_id, household_id: "h",
  })
  const locationsById = new Map([
    ["A3", location("A3", "stone")], ["A4", location("A4", "stone")], ["B1", location("B1", "lab")],
  ])
  const holdings = [
    position("A3", 2), position("A4", 3), position("A4", 1, "quartz"),
    position("A3", 0, "empty"), position("B1", 5), position("A3", 7, "private", "other"),
  ]
  vi.mocked(useCellarStock).mockReturnValue({ holdings, locationsById } as never)
  vi.mocked(useDinner).mockReturnValue({ cellarIds: ["stone"] } as never)
  vi.mocked(getHouseholdMaturityOverview).mockResolvedValue([{
    wineId: "almond", firstTrialYear: 2030, bestStartYear: 2031, bestEndYear: 2035,
    asOfDate: "2031-02-20", asOfYear: 2031, effectiveSource: "manual", state: "ready",
  }] as never)
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  const target = document.createElement("div")
  const root = createRoot(target)
  const onOpenWine = vi.fn()
  try {
    const render = () => act(async () => root.render(
      <MaturityTracker householdId="h" userId="A" canManageInventory isOnline onOpenWine={onOpenWine} />,
    ))
    await render()
    const rows = [...target.querySelectorAll("li")]
    expect(rows).toHaveLength(2)
    expect(rows[0].textContent).toContain("5 × 150 cl")
    expect(rows[0].textContent).toContain("stone · A3 × 2")
    expect(rows[0].textContent).toContain("stone · A4 × 3")
    expect(rows[0].textContent).toContain("At its best")
    expect(rows[0].textContent).toContain("Manual window · 2030 / 2031–2035")
    expect(rows[1].textContent).toContain("Guidance pending")
    expect(target.textContent).not.toContain("private")
    expect(target.textContent).not.toContain("B1")
    expect(target.textContent).not.toContain("empty")
    await act(async () => rows[0].querySelector("button")!.click())
    expect(onOpenWine).toHaveBeenCalledWith("almond")
    vi.mocked(useCellarStock).mockReturnValue({ holdings: [position("B1", 5)], locationsById } as never)
    await render()
    expect(target.querySelectorAll("li")).toHaveLength(0)
    expect(target.textContent).toContain("No bottles here.")
  } finally {
    await act(async () => root.unmount())
    vi.unstubAllGlobals()
  }
})
