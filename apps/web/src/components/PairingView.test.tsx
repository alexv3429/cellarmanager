// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { expect, it, vi } from "vitest"
import { PairingView } from "./PairingView"
import { DinnerProvider } from "./DinnerProvider"
import { MaturityScope, WineMaturitySummary } from "./MaturityBadge"
import { useCellarStock } from "./useCellarStock"
import { LibraryContext, emptyLibrary } from "./useLibrary"
import { getDinnerPairings, getPairingDishProfiles, setPairingPreference } from "../data/winePairing"

vi.mock("./useCellarStock", () => ({ useCellarStock: vi.fn() }))
vi.mock("../data/powersync/inventoryOperations", () => ({ queueRemove: vi.fn() }))
vi.mock("../data/winePairing", async (importOriginal) => ({
  ...await importOriginal<typeof import("../data/winePairing")>(),
  getDinnerPairings: vi.fn(), getPairingDishProfiles: vi.fn(), setPairingPreference: vi.fn(),
}))

const dish = {
  offlineAllowed: true, key: "tomato-pasta", name: "Tomato pasta", confidence: 0.8, description: "Test", preference: null,
  attributes: { fat: 1, fish: 0, acidity: 3, intensity: 3, salt: 3, protein: 1, sweetness: 0, spice: 0, umami: 2 },
}
const locations = ["Patio", "Terrace"].map((id) => ({ id, cellar_name: id, cellar_id: id, code: id, household_id: "h" }))
const holdings = locations.flatMap(({ id }) => Array.from({ length: 5 }, (_, i) => ({
  wine_id: id + i, producer: "Hill", cuvee: id + i, vintage: 2011, format_ml: 750, color: "red",
  location_id: id, id: "holding" + id + i, quantity: 1, authoritative_quantity: 1, revision: 3,
})))
type Result = Awaited<ReturnType<typeof getDinnerPairings>>
function ranked(place: string, limit: number) {
  return {
    dish, totalCount: 5, status: "suggestions", unavailableProfiles: 0,
    suggestions: holdings.filter((row) => row.location_id === place).slice(0, limit).map((row) => ({
      offlineAllowed: true, wineId: row.wine_id, cuvee: row.cuvee, vintage: row.vintage, producer: row.producer, formatMl: row.format_ml,
      projectionId: row.wine_id, color: row.color, reasons: ["Reason"], cautions: [], scoreLabel: "Strong match",
      locations: [{ cellarId: place, locationId: place, quantity: 1, revision: 3 }],
      maturity: { offlineAllowed: true, wineId: row.wine_id, state: "ready", asOfDate: new Date().toISOString().slice(0, 10),
        bestStartYear: 2020, bestEndYear: 2042 },
    })),
  } as Result
}

it("drops a changed wine's pairing and shared timing offline without losing the other wines", async () => {
  vi.clearAllMocks()
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  vi.mocked(getPairingDishProfiles).mockResolvedValue([dish])
  const delayed = Promise.withResolvers<Result>()
  const current = ranked("Patio", 3)
  const changed = current.suggestions[0]
  changed.vintage = 2024
  changed.maturity = { ...changed.maturity!, state: "hold", bestStartYear: 2043, bestEndYear: 2048 }
  vi.mocked(getDinnerPairings).mockResolvedValueOnce(ranked("Patio", 3))
    .mockReturnValueOnce(delayed.promise).mockResolvedValueOnce(ranked("Patio", 3)).mockResolvedValue(current)
  const target = document.createElement("div")
  document.body.appendChild(target)
  const root = createRoot(target)
  const identity = { householdId: "h", userId: "u" }
  const render = (rows: typeof holdings, isOnline: boolean) => {
    vi.mocked(useCellarStock).mockReturnValue({
      holdings: rows, wines: rows.map((row) => ({ ...row, id: row.wine_id })),
      locations, locationsById: new Map(locations.map((location) => [location.id, location])),
    } as never)
    return act(async () => root.render(<MaturityScope>
      <DinnerProvider {...identity}>
        <PairingView {...identity} active isOnline={isOnline} canManageInventory={false} onOpenWine={vi.fn()} />
        <aside><WineMaturitySummary {...identity} wineId="Patio0" isOnline={isOnline} /></aside>
        <footer><WineMaturitySummary {...identity} wineId="Patio1" isOnline={isOnline} /></footer>
      </DinnerProvider>
    </MaturityScope>))
  }
  const click = (selector: string) => act(async () => target.querySelector<HTMLButtonElement>(selector)!.click())
  try {
    await render(holdings, true)
    await click('[role="combobox"]')
    await click('[role="option"]')
    expect(target.querySelector("aside")?.textContent).toContain("2020–2042")
    await render(holdings, false)
    await render(holdings, true)
    expect(target.querySelector("#meal-wine-Patio0")).toBeNull()
    const updated = holdings.map((row) => row.wine_id === changed.wineId ? { ...row, vintage: changed.vintage! } : row)
    await render(updated, false)
    expect(target.querySelector(".dinner-match")).toBeNull()
    expect.soft(target.querySelector("aside .maturity-dot--pending")).toBeTruthy()
    expect.soft(target.querySelector("aside")?.textContent).not.toContain("2020–2042")
    expect(target.querySelector("footer .maturity-dot--ready time")).toBeTruthy()
    expect(getDinnerPairings).toHaveBeenCalledTimes(2)

    // Even a new request can return a suggestion for the previous vintage.
    await render(updated, true)
    expect(target.querySelector("#meal-wine-Patio0")).toBeNull()
    expect.soft(target.querySelector("aside .maturity-dot--pending")).toBeTruthy()
    await render(updated, false)
    await render(updated, true)
    await act(async () => delayed.resolve(ranked("Patio", 3)))
    expect(target.querySelector("#meal-wine-Patio0")?.textContent).toContain("2024")
    expect(target.querySelector(".dinner-match .maturity-dot--hold")).toBeTruthy()
    expect(target.querySelector("aside")?.textContent).toContain("2043–2048")
  } finally {
    await act(async () => root.unmount())
    target.remove()
    vi.resetAllMocks()
    vi.unstubAllGlobals()
  }
})

it("ranks only explicit dishes, ignores late scope responses and never reranks offline", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  vi.mocked(useCellarStock).mockReturnValue({
    holdings, locations, locationsById: new Map(locations.map((location) => [location.id, location])),
  } as never)
  vi.mocked(getPairingDishProfiles).mockResolvedValue([dish])
  const first = Promise.withResolvers<Result>()
  vi.mocked(getDinnerPairings).mockReturnValueOnce(first.promise)
    .mockImplementation(async (_h, _dish, _attributes, _colors, _style, ids, limit) => ranked(ids[0], limit!))
  const target = document.createElement("div")
  document.body.appendChild(target)
  const root = createRoot(target)
  const render = (online: boolean, owner = true) => act(async () => root.render(
    <DinnerProvider householdId="h" userId="u">
      <PairingView householdId="h" active userId="u" canManageInventory={owner} isOnline={online}
        onOpenWine={vi.fn()} deviceId="d" />
    </DinnerProvider>,
  ))
  const click = async (selector: string) => act(async () => target.querySelector<HTMLButtonElement>(selector)!.click())
  try {
    await render(true)
    const input = target.querySelector<HTMLInputElement>('[role="combobox"]')!
    const enter = (value: string) => act(async () => {
      Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")!.set!.call(input, value)
      input.dispatchEvent(new Event("input", { bubbles: true }))
    })
    const key = () => act(async () => {
      input.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", bubbles: true }))
    })
    await enter("unknown dish")
    await key()
    expect(getDinnerPairings).not.toHaveBeenCalled()
    await enter("pâtes")
    await key()
    expect(vi.mocked(getDinnerPairings).mock.calls[0].slice(5)).toEqual([[], 3])
    await click(".cellar-picker button:nth-child(2)")
    await act(async () => first.resolve(ranked("Terrace", 3)))
    expect(target.querySelectorAll(".dinner-match")).toHaveLength(3)
    expect(target.textContent).not.toContain("Terrace0")
    expect(target.textContent).toContain("Patio0")
    await click(".dinner-more")
    expect(vi.mocked(getDinnerPairings).mock.calls.at(-1)?.slice(5)).toEqual([["Patio"], 6])
    expect(target.querySelectorAll(".dinner-open")).toHaveLength(5)
    expect(target.querySelector(".dinner-more")).toBeNull()
    await render(false, false)
    expect(target.querySelectorAll(".dinner-match time")).toHaveLength(5)
    expect(target.querySelector(".dinner-open")).toBeNull()
    await click(".cellar-picker button:first-child")
    expect(target.querySelector(".dinner-match")).toBeNull()
    expect(getDinnerPairings).toHaveBeenCalledTimes(3)
    await render(true, false)
    expect(vi.mocked(getDinnerPairings).mock.calls.at(-1)?.slice(5)).toEqual([[], 3])
  } finally {
    await act(async () => root.unmount())
    target.remove()
    vi.unstubAllGlobals()
  }
})

it("keeps preparation, style and colours consistent during a delayed save and reset", async () => {
  vi.clearAllMocks()
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  vi.mocked(useCellarStock).mockReturnValue({
    holdings, locations, locationsById: new Map(locations.map((location) => [location.id, location])),
  } as never)
  vi.mocked(getPairingDishProfiles).mockResolvedValue([dish])
  const first = Promise.withResolvers<Result>()
  const save = Promise.withResolvers<void>()
  const forget = Promise.withResolvers<void>()
  vi.mocked(setPairingPreference).mockReturnValueOnce(save.promise).mockReturnValueOnce(forget.promise)
  vi.mocked(getDinnerPairings).mockReturnValueOnce(first.promise).mockResolvedValue(ranked("Patio", 3))
  const target = document.createElement("div")
  document.body.appendChild(target)
  const root = createRoot(target)
  const find = (selector: string) => target.querySelector<HTMLInputElement>(selector)!
  const click = (selector: string) => act(async () => find(selector).click())
  const red = '.pairing-builder__colors input'
  const white = '.pairing-builder__colors label:nth-child(2) input'
  const style = '.pairing-builder__style select'
  const slider = '.pairing-builder__sliders input[aria-label="Intensity"]'
  const remember = '.pairing-builder__actions input'
  const expectLocked = () => {
    for (const selector of [red, white, style, slider, remember, '[role="combobox"]']) {
      expect(find(selector).matches(":disabled")).toBe(true)
    }
    expect(target.querySelector(".dinner-match")).toBeNull()
  }
  try {
    await act(async () => root.render(<DinnerProvider householdId="h" userId="u">
      <PairingView householdId="h" userId="u" active canManageInventory isOnline onOpenWine={vi.fn()} />
    </DinnerProvider>))
    await click('[role="combobox"]')
    await click('[role="option"]')
    await click('.dinner-preferences > summary')
    await click(red)
    await act(async () => {
      find(style).value = "light"
      find(style).dispatchEvent(new Event("change", { bubbles: true }))
      Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")!.set!.call(find(slider), "4")
      find(slider).dispatchEvent(new Event("input", { bubbles: true }))
    })
    await click(remember)
    await click('button[type="submit"].dinner-primary')
    expectLocked()
    await click(white)
    await act(async () => save.resolve())
    expect(find(white).checked).toBe(false)
    expect(find(red).checked).toBe(true)
    expect(vi.mocked(getDinnerPairings).mock.calls.at(-1)?.slice(2, 5))
      .toEqual([{ ...dish.attributes, intensity: 4 }, ["red"], "light"])
    await act(async () => first.resolve(ranked("Terrace", 3)))
    expect(target.textContent).not.toContain("Terrace0")
    expect(target.textContent).toContain("Patio0")
    await click(".pairing-builder__actions button")
    expectLocked()
    await click(white)
    await act(async () => forget.resolve())
    expect(find(style).value).toBe("")
    expect(find(red).checked || find(white).checked).toBe(false)
    expect(find(slider).value).toBe("4")
    expect(vi.mocked(getDinnerPairings).mock.calls.at(-1)?.slice(2, 5))
      .toEqual([{ ...dish.attributes, intensity: 4 }, [], null])
    expect(getDinnerPairings).toHaveBeenCalledTimes(3)
  } finally {
    await act(async () => root.unmount())
    target.remove()
    vi.unstubAllGlobals()
  }
})


it("withholds a server-ahead pairing until the actual local catalog catches up", async () => {
  vi.clearAllMocks()
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  const target = document.createElement("div")
  const root = createRoot(target)
  const local = { id: "one", household_id: "h", producer: "Synthetic Estate", cuvee: "Cliff", vintage: 2020,
    format_ml: 750, color: "white", appellation: null, area: null }
  const newer = { ...local, vintage: 2024 }
  const loc = { id: "rack", cellar_id: "home", cellar_name: "Home", code: "C2", household_id: "h" }
  const proof = [newer.producer, newer.cuvee, newer.vintage, newer.format_ml, newer.color, null, null, null,
    null, null, null, null, null, null, null, null]
  const response = { dish, totalCount: 1, status: "suggestions", unavailableProfiles: 0,
    suggestions: [{ wineId: "one", producer: newer.producer, cuvee: newer.cuvee, vintage: newer.vintage,
      color: newer.color, formatMl: newer.format_ml, projectionId: "result", reasons: [], cautions: [], scoreLabel: "Strong match",
      locations: [{ cellarId: "home", locationId: "rack", quantity: 1, revision: 1 }],
      maturity: { wineId: "one", state: "ready", asOfDate: new Date().toISOString().slice(0, 10),
        wineIdentity: proof, wineEditToken: "v2" } }] } as unknown as Result
  const lib = { ...emptyLibrary, identity_tokens: { one: "v2" }, receipts: [], pending: 0, limited: false,
    retrying: false, failed: false, deposit: async () => {}, refresh: () => {} }
  vi.mocked(getPairingDishProfiles).mockResolvedValue([dish])
  vi.mocked(getDinnerPairings).mockResolvedValue(response)
  const show = (wine: typeof local) => {
    const holding = { ...wine, wine_id: wine.id, id: "holding", location_id: "rack", revision: 1,
      quantity: 1, authoritative_quantity: 1 }
    vi.mocked(useCellarStock).mockReturnValue({ catalog: [wine], wines: [wine], holdings: [holding],
      locations: [loc], locationsById: new Map([[loc.id, loc]]) } as never)
    return act(async () => root.render(<LibraryContext.Provider value={lib}><MaturityScope>
      <DinnerProvider householdId="h" userId="u"><PairingView householdId="h" userId="u" active isOnline
        canManageInventory={false} onOpenWine={vi.fn()} /></DinnerProvider>
    </MaturityScope></LibraryContext.Provider>))
  }
  try {
    await show(local)
    await act(async () => target.querySelector<HTMLInputElement>('[role="combobox"]')!.focus())
    await act(async () => target.querySelector<HTMLButtonElement>('[role="option"]')!.click())
    expect(target.querySelector(".dinner-match")).toBeNull()
    await show(newer)
    expect(target.querySelector(".dinner-match")?.textContent).toContain("2024")
  } finally {
    await act(async () => root.unmount())
    vi.resetAllMocks()
    vi.unstubAllGlobals()
  }
})

it("preserves typed dish words while the connection changes", async () => {
  vi.clearAllMocks()
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  vi.mocked(getPairingDishProfiles).mockResolvedValue([dish])
  vi.mocked(useCellarStock).mockReturnValue({ holdings: [], locations: [], locationsById: new Map() } as never)
  const target = document.createElement("div")
  const root = createRoot(target)
  const show = (online: boolean) => act(async () => root.render(<DinnerProvider householdId="h" userId="u">
    <PairingView householdId="h" userId="u" active isOnline={online} canManageInventory={false} onOpenWine={vi.fn()} />
  </DinnerProvider>))
  try {
    await show(true)
    const input = target.querySelector<HTMLInputElement>('[role="combobox"]')!
    await act(async () => {
      Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")!.set!.call(input, "unusual preparation")
      input.dispatchEvent(new Event("input", { bubbles: true }))
      input.blur()
    })
    await show(false)
    expect(target.querySelector<HTMLInputElement>('[role="combobox"]')?.value).toBe("unusual preparation")
    expect(getDinnerPairings).not.toHaveBeenCalled()
  } finally {
    await act(async () => root.unmount())
    vi.resetAllMocks()
    vi.unstubAllGlobals()
  }
})


it("shows a documented conflict beside a scored wine and retains both reasons on demand", async () => {
  vi.clearAllMocks()
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  vi.mocked(getPairingDishProfiles).mockResolvedValue([dish])
  const response = ranked("Patio", 3)
  response.suggestions[0] = { ...response.suggestions[0], scoreLabel: "Conflicting pairing evidence",
    structuredPairing: { polarity: "conflict", evidence: [
      { strength: "strong", reason: "Synthetic positive evidence.", sources: ["Source one"] },
      { strength: "avoid", reason: "Synthetic caution evidence.", sources: ["Source two"] },
    ] } }
  vi.mocked(getDinnerPairings).mockResolvedValue(response)
  vi.mocked(useCellarStock).mockReturnValue({ holdings, wines: holdings.map((row) => ({ ...row, id: row.wine_id })),
    locations, locationsById: new Map(locations.map((location) => [location.id, location])) } as never)
  const target = document.createElement("div")
  const root = createRoot(target)
  try {
    await act(async () => root.render(<MaturityScope><DinnerProvider householdId="h" userId="u">
      <PairingView householdId="h" userId="u" active isOnline canManageInventory={false} onOpenWine={vi.fn()} />
    </DinnerProvider></MaturityScope>))
    await act(async () => target.querySelector<HTMLInputElement>('[role="combobox"]')!.focus())
    await act(async () => target.querySelector<HTMLButtonElement>('[role="option"]')!.click())
    const card = target.querySelector(".dinner-match")!
    expect(card.querySelector('[role="status"]')?.textContent).toBe("Conflicting pairing evidence")
    expect(card.querySelector("details")?.textContent).toContain("Synthetic positive evidence.")
    expect(card.querySelector("details")?.textContent).toContain("Synthetic caution evidence.")
    expect(card.querySelector("details")?.textContent).toContain("Source two")
  } finally {
    await act(async () => root.unmount())
    vi.resetAllMocks()
    vi.unstubAllGlobals()
  }
})

it("does not keep a cached dish profile past the UTC source-rights day", async () => {
  vi.clearAllMocks()
  vi.useFakeTimers()
  vi.setSystemTime(new Date("2031-02-01T23:59:59.000Z"))
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  vi.mocked(getPairingDishProfiles).mockResolvedValue([dish])
  vi.mocked(getDinnerPairings).mockResolvedValue(ranked("Patio", 3))
  vi.mocked(useCellarStock).mockReturnValue({ holdings, wines: holdings.map((row) => ({ ...row, id: row.wine_id })),
    locations, locationsById: new Map(locations.map((location) => [location.id, location])) } as never)
  const target = document.createElement("div")
  const root = createRoot(target)
  const show = (online: boolean) => act(async () => root.render(<MaturityScope><DinnerProvider householdId="h" userId="u">
    <PairingView householdId="h" userId="u" active isOnline={online} canManageInventory={false} onOpenWine={vi.fn()} />
  </DinnerProvider></MaturityScope>))
  try {
    await show(true)
    const input = target.querySelector<HTMLInputElement>('[role="combobox"]')!
    await act(async () => {
      input.focus()
      Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")!.set!.call(input, "pasta")
      input.dispatchEvent(new Event("input", { bubbles: true }))
    })
    await act(async () => target.querySelector<HTMLButtonElement>('[role="option"]')!.click())
    await show(false)
    expect(input.value).toBe("Tomato pasta")
    await act(async () => { await vi.advanceTimersByTimeAsync(1200) })
    expect(input.value).toBe("pasta")
    expect(target.querySelector(".dinner-match")).toBeNull()
    expect(getPairingDishProfiles).toHaveBeenCalledTimes(1)
  } finally {
    await act(async () => root.unmount())
    vi.resetAllMocks()
    vi.unstubAllGlobals()
    vi.useRealTimers()
  }
})
