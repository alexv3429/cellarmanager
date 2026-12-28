// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { beforeEach, expect, it, vi } from "vitest"
import { PairingView } from "./PairingView"
import { DinnerProvider } from "./DinnerProvider"
import { useDinner } from "./DinnerContext"
import { MaturityScope, WineMaturitySummary } from "./MaturityBadge"
import { useCellarStock } from "./useCellarStock"
import { LibraryContext, emptyLibrary } from "./useLibrary"
import { LanguageContext } from "../i18n/LanguageContext"
import { translate } from "../i18n/messages"
import { getDinnerPairings, getDishReferences, getDishOriginExplanation, getUnscoredDishSuggestions, getPairingDishProfiles, setPairingPreference } from "../data/winePairing"

vi.mock("./useCellarStock", () => ({ useCellarStock: vi.fn() }))
vi.mock("../data/powersync/inventoryOperations", () => ({ queueRemove: vi.fn() }))
vi.mock("../data/winePairing", async (importOriginal) => ({
  ...await importOriginal<typeof import("../data/winePairing")>(),
  getDinnerPairings: vi.fn(), getDishReferences: vi.fn(), getDishOriginExplanation: vi.fn(), getUnscoredDishSuggestions: vi.fn(), getPairingDishProfiles: vi.fn(), setPairingPreference: vi.fn(),
}))

beforeEach(() => {
  vi.mocked(getDishReferences).mockResolvedValue([])
  vi.mocked(getUnscoredDishSuggestions).mockResolvedValue({ generation: "g1", totalCount: 0, originReason: null, warnings: [], suggestions: [] })
})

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
    dish, totalCount: 5, status: "suggestions", unavailableProfiles: 0, originGeneration: "g1",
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

function SyntheticWineLink() {
  const { setPairingRequest } = useDinner()
  return <button type="button" onClick={() => setPairingRequest({ dishId: "opaque-dish", wineId: "unknown-wine" })}>Synthetic wine link</button>
}

it.each([false, true])("finds a documented unscored wine with active dish profile %s on both routes", async (profiled) => {
  vi.clearAllMocks()
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  const wine = { id: "unknown-wine", household_id: "h", producer: "Synthetic Hill", cuvee: "Cliff", vintage: 2020,
    format_ml: 750, color: "white", appellation: null, area: null }
  const proof = [wine.producer, wine.cuvee, wine.vintage, wine.format_ml, wine.color, null, null, null,
    null, null, null, null, null, null, null, null]
  const loc = { id: "rack", cellar_id: "home", cellar_name: "Home", code: "C2", household_id: "h" }
  const holding = { ...wine, wine_id: wine.id, id: "holding", location_id: "rack", revision: 1,
    quantity: 1, authoritative_quantity: 1 }
  vi.mocked(useCellarStock).mockReturnValue({ catalog: [wine], wines: [wine], holdings: [holding],
    locations: [loc], locationsById: new Map([[loc.id, loc]]) } as never)
  vi.mocked(getPairingDishProfiles).mockResolvedValue([dish])
  vi.mocked(getDishReferences).mockResolvedValue([{ hasEditorial: true, id: "opaque-dish", names: { en: "Grilled synthetic roots" },
    aliases: [{ language: "en", text: "Oven roots" }], sourceNames: [], profile: profiled ? dish : null }])
  vi.mocked(getDinnerPairings).mockResolvedValue({ dish, status: "not-assessed", totalCount: 0,
    assessedCandidates: 0, bestRejected: null, preferredColors: [], preferredStyle: null,
    stockWines: 1, suggestions: [], unavailableProfiles: 1, originGeneration: "g1" } as unknown as Result)
  vi.mocked(getDishOriginExplanation).mockResolvedValue({ reason: "profile-incomplete", generation: "g1", wineIdentity: proof, wineEditToken: "v1" })
  vi.mocked(getUnscoredDishSuggestions).mockResolvedValue({ generation: "g1", totalCount: 1, originReason: null, warnings: [], suggestions: [{
    wineId: wine.id, producer: wine.producer, cuvee: wine.cuvee, vintage: wine.vintage, color: wine.color,
    appellation: null, area: null, formatMl: 750, quantity: 1, quantityElsewhere: 0,
    locations: [{ cellar: "Home", location: "C2", cellarId: "home", locationId: "rack", quantity: 1, revision: 1 }],
    evidence: [{ strength: "strong", reason: "Synthetic documented reason.", sources: ["Synthetic source"] }],
    maturity: { wineId: wine.id, state: "ready", asOfDate: new Date().toISOString().slice(0, 10),
      wineIdentity: proof, wineEditToken: "v1" },
  }] })
  const lib = { ...emptyLibrary, identity_tokens: { [wine.id]: "v1" }, receipts: [], pending: 0, limited: false,
    retrying: false, failed: false, deposit: async () => {}, refresh: () => {} }
  const target = document.createElement("div")
  const root = createRoot(target)
  try {
    await act(async () => root.render(<LibraryContext.Provider value={lib}><MaturityScope>
      <DinnerProvider householdId="h" userId="u"><PairingView householdId="h" userId="u" active isOnline
        canManageInventory={false} onOpenWine={vi.fn()} /><SyntheticWineLink /></DinnerProvider>
    </MaturityScope></LibraryContext.Provider>))
    const input = target.querySelector<HTMLInputElement>('[role="combobox"]')!
    await act(async () => {
      input.focus()
      Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")!.set!.call(input, "oven-roo")
      input.dispatchEvent(new Event("input", { bubbles: true }))
    })
    await act(async () => target.querySelector<HTMLButtonElement>('[role="option"]')!.click())
    expect(target.textContent).toContain("Documented suggestion · no score")
    expect(target.textContent).toContain("Synthetic documented reason.")
    expect(target.querySelector("#documented-wine-unknown-wine")).toBeTruthy()
    if (profiled) expect(getDinnerPairings).toHaveBeenCalled()
    else expect(getDinnerPairings).not.toHaveBeenCalled()
    expect(vi.mocked(getUnscoredDishSuggestions).mock.calls.at(-1)?.slice(0, 5)).toEqual(["h", "opaque-dish", [], [], null])
    vi.mocked(useCellarStock).mockReturnValue({ wines: [wine], holdings: [holding],
      locations: [loc], locationsById: new Map([[loc.id, loc]]) } as never)
    await act(async () => root.render(<LibraryContext.Provider value={lib}><MaturityScope>
      <DinnerProvider householdId="h" userId="u"><PairingView householdId="h" userId="u" active isOnline
        canManageInventory={false} onOpenWine={vi.fn()} /><SyntheticWineLink /></DinnerProvider>
    </MaturityScope></LibraryContext.Provider>))
    expect(target.querySelector("#documented-wine-unknown-wine")).toBeNull()
    vi.mocked(useCellarStock).mockReturnValue({ catalog: [wine], wines: [wine], holdings: [holding],
      locations: [loc], locationsById: new Map([[loc.id, loc]]) } as never)
    await act(async () => root.render(<LibraryContext.Provider value={lib}><MaturityScope>
      <DinnerProvider householdId="h" userId="u"><PairingView householdId="h" userId="u" active isOnline
        canManageInventory={false} onOpenWine={vi.fn()} /><SyntheticWineLink /></DinnerProvider>
    </MaturityScope></LibraryContext.Provider>))
    expect(target.querySelector("#documented-wine-unknown-wine")).toBeTruthy()
    await act(async () => Array.from(target.querySelectorAll("button")).find((button) => button.textContent === "Synthetic wine link")!.click())
    expect(vi.mocked(getUnscoredDishSuggestions).mock.calls.at(-1)?.slice(0, 5)).toEqual(["h", "opaque-dish", [], [], "unknown-wine"])
    if (profiled) expect(getDinnerPairings).toHaveBeenCalled()
    else expect(getDinnerPairings).not.toHaveBeenCalled()
    expect(target.querySelector("#documented-wine-unknown-wine")).toBeTruthy()
  } finally {
    await act(async () => root.unmount())
    vi.resetAllMocks()
    vi.unstubAllGlobals()
  }
})

it("switches a mounted reference between editorial and refreshed scoring without stale requests", async () => {
  vi.clearAllMocks()
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  const target = document.createElement("div")
  const root = createRoot(target)
  let profile: typeof dish | null = null
  vi.mocked(useCellarStock).mockReturnValue({ catalog: [], wines: [], holdings: [], locations: [], locationsById: new Map() } as never)
  vi.mocked(getPairingDishProfiles).mockImplementation(async () => [profile ?? dish])
  vi.mocked(getDishReferences).mockImplementation(async () => [{ hasEditorial: true, id: "stable-reference", names: { en: "Synthetic preparation" },
    aliases: [{ language: "en", text: "Oven roots" }], sourceNames: [], profile }])
  vi.mocked(getUnscoredDishSuggestions).mockResolvedValue({ generation: "g1", totalCount: 0, originReason: null, warnings: [], suggestions: [] })
  vi.mocked(getDinnerPairings).mockImplementation(async (_household, key, attributes) => ({
    dish: { key, name: "Synthetic preparation", attributes }, status: "not-assessed", totalCount: 0,
    assessedCandidates: 0, bestRejected: null, preferredColors: [], preferredStyle: null,
    stockWines: 0, suggestions: [], unavailableProfiles: 0, originGeneration: "g1",
  }))
  const show = (version: string, isOnline = true) => {
    const lib = { ...emptyLibrary, version, receipts: [], pending: 0, limited: false,
      retrying: false, failed: false, deposit: async () => {}, refresh: () => {} }
    return act(async () => root.render(<LibraryContext.Provider value={lib}><MaturityScope>
      <DinnerProvider householdId="h" userId="u"><PairingView householdId="h" userId="u" active isOnline={isOnline}
        canManageInventory={false} onOpenWine={vi.fn()} /></DinnerProvider>
    </MaturityScope></LibraryContext.Provider>))
  }
  try {
    await show("v1")
    const input = target.querySelector<HTMLInputElement>('[role="combobox"]')!
    await act(async () => {
      input.focus()
      Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")!.set!.call(input, "Oven")
      input.dispatchEvent(new Event("input", { bubbles: true }))
    })
    await act(async () => target.querySelector<HTMLButtonElement>('[role="option"]')!.click())
    expect(getUnscoredDishSuggestions).toHaveBeenCalledTimes(1)
    expect(getDinnerPairings).not.toHaveBeenCalled()
    await show("v1", false)
    expect(target.querySelector<HTMLInputElement>('[role="combobox"]')?.value).toBe("Oven")
    await show("v1", true)
    expect(getUnscoredDishSuggestions).toHaveBeenCalledTimes(2)
    profile = dish
    await show("v2")
    expect(getDinnerPairings).toHaveBeenCalledTimes(1)
    profile = { ...dish, attributes: { ...dish.attributes, fish: 5 } }
    await show("v3")
    expect(vi.mocked(getDinnerPairings).mock.calls.at(-1)?.[2].fish).toBe(5)
    const scoresBeforeRetirement = vi.mocked(getDinnerPairings).mock.calls.length
    profile = null
    await show("v4")
    expect(vi.mocked(getDinnerPairings).mock.calls.length).toBe(scoresBeforeRetirement)
    expect(getUnscoredDishSuggestions).toHaveBeenCalledTimes(5)
  } finally {
    await act(async () => root.unmount())
    vi.resetAllMocks()
    vi.unstubAllGlobals()
  }
})

it("explains a scored wine with incomplete structure after navigation without changing filters", async () => {
  vi.clearAllMocks()
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  const wine = { id: "unknown-wine", household_id: "h", producer: "Synthetic Hill", cuvee: "Cliff", vintage: 2020,
    format_ml: 750, color: "white", appellation: null, area: null }
  const proof = [wine.producer, wine.cuvee, wine.vintage, wine.format_ml, wine.color, null, null, null,
    null, null, null, null, null, null, null, null]
  const loc = { id: "rack", cellar_id: "home", cellar_name: "Home", code: "C2", household_id: "h" }
  const holding = { ...wine, wine_id: wine.id, id: "holding", location_id: "rack", revision: 1,
    quantity: 1, authoritative_quantity: 1 }
  vi.mocked(useCellarStock).mockReturnValue({ catalog: [wine], wines: [wine], holdings: [holding],
    locations: [loc], locationsById: new Map([[loc.id, loc]]) } as never)
  vi.mocked(getPairingDishProfiles).mockResolvedValue([dish])
  vi.mocked(getDishReferences).mockResolvedValue([{ hasEditorial: true, id: "opaque-dish", names: { en: "Synthetic preparation" },
    aliases: [], sourceNames: [], profile: dish }])
  vi.mocked(getDinnerPairings).mockResolvedValue({ dish, status: "not-assessed", totalCount: 0,
    assessedCandidates: 0, bestRejected: null, preferredColors: [], preferredStyle: null,
    stockWines: 1, suggestions: [], unavailableProfiles: 1, originGeneration: "g1" } as unknown as Result)
  vi.mocked(getDishOriginExplanation).mockResolvedValue({ reason: "profile-incomplete", generation: "g1", wineIdentity: proof, wineEditToken: "v1" })
  const lib = { ...emptyLibrary, identity_tokens: { [wine.id]: "v1" }, receipts: [], pending: 0, limited: false,
    retrying: false, failed: false, deposit: async () => {}, refresh: () => {} }
  const target = document.createElement("div")
  const root = createRoot(target)
  try {
    await act(async () => root.render(<LibraryContext.Provider value={lib}><MaturityScope>
      <DinnerProvider householdId="h" userId="u"><PairingView householdId="h" userId="u" active isOnline
        canManageInventory={false} onOpenWine={vi.fn()} /><SyntheticWineLink /></DinnerProvider>
    </MaturityScope></LibraryContext.Provider>))
    await act(async () => Array.from(target.querySelectorAll("button")).find((button) => button.textContent === "Synthetic wine link")!.click())
    expect(target.textContent).toContain("Wine profile needs more information")
    expect(vi.mocked(getDinnerPairings).mock.calls.at(-1)?.slice(3, 5)).toEqual([[], null])
    expect(vi.mocked(getDishOriginExplanation).mock.calls.at(-1)).toEqual(["h", "opaque-dish", [], [], "unknown-wine"])
  } finally {
    await act(async () => root.unmount())
    vi.resetAllMocks()
    vi.unstubAllGlobals()
  }
})

it("retains an independently offline-authorized profile without retaining a reference label", async () => {
  vi.clearAllMocks()
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  vi.mocked(getPairingDishProfiles).mockResolvedValue([dish])
  vi.mocked(getDishReferences).mockResolvedValue([{ hasEditorial: false, id: "restricted-reference", names: { en: "Synthetic restricted reference" },
    aliases: [], sourceNames: [], profile: dish }])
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
    await act(async () => target.querySelector<HTMLInputElement>('[role="combobox"]')!.focus())
    await act(async () => target.querySelector<HTMLButtonElement>('[role="option"]')!.click())
    expect(target.querySelector<HTMLInputElement>('[role="combobox"]')?.value).toBe("Synthetic restricted reference")
    expect(target.querySelector(".dinner-match")).toBeTruthy()
    expect(getUnscoredDishSuggestions).not.toHaveBeenCalled()
    expect(target.textContent).not.toContain("Unable to load documented pairings")
    await show(false)
    expect(target.querySelector<HTMLInputElement>('[role="combobox"]')?.value).toBe("Tomato pasta")
    expect(target.textContent).not.toContain("Synthetic restricted reference")
    expect(target.querySelector(".dinner-match")).toBeTruthy()
  } finally {
    await act(async () => root.unmount())
    vi.resetAllMocks()
    vi.unstubAllGlobals()
  }
})

it("withholds a restricted alias during a failed authorization refresh and until a new reference read finishes", async () => {
  vi.clearAllMocks()
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  const pending = Promise.withResolvers<Awaited<ReturnType<typeof getDishReferences>>>()
  vi.mocked(getPairingDishProfiles).mockResolvedValue([dish])
  vi.mocked(getDishReferences).mockResolvedValueOnce([{ hasEditorial: true, id: "restricted", names: { en: "Synthetic restricted dish" },
    aliases: [{ language: "en", text: "Oven roots" }], sourceNames: [], profile: null }]).mockReturnValueOnce(pending.promise)
  vi.mocked(getUnscoredDishSuggestions).mockResolvedValue({ generation: "g1", totalCount: 0, originReason: null, warnings: [], suggestions: [] })
  vi.mocked(useCellarStock).mockReturnValue({ catalog: [], wines: [], holdings: [], locations: [], locationsById: new Map() } as never)
  const target = document.createElement("div")
  const root = createRoot(target)
  const show = (current: boolean) => {
    const lib = { ...emptyLibrary, authorizationCurrent: current, limited: !current, receipts: [], pending: 0,
      retrying: !current, failed: false, deposit: async () => {}, refresh: () => {} }
    return act(async () => root.render(<LibraryContext.Provider value={lib}><MaturityScope>
      <DinnerProvider householdId="h" userId="u"><PairingView householdId="h" userId="u" active isOnline
        canManageInventory={false} onOpenWine={vi.fn()} /></DinnerProvider>
    </MaturityScope></LibraryContext.Provider>))
  }
  try {
    await show(true)
    const input = target.querySelector<HTMLInputElement>('[role="combobox"]')!
    await act(async () => {
      input.focus()
      Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")!.set!.call(input, "Oven")
      input.dispatchEvent(new Event("input", { bubbles: true }))
    })
    await act(async () => target.querySelector<HTMLButtonElement>('[role="option"]')!.click())
    expect(input.value).toBe("Synthetic restricted dish")
    await show(false)
    expect(input.value).toBe("Oven")
    expect(target.textContent).not.toContain("Synthetic restricted dish")
    await show(true)
    expect(input.value).toBe("Oven")
    expect(target.textContent).not.toContain("Synthetic restricted dish")
    await act(async () => pending.resolve([]))
    expect(target.textContent).not.toContain("Synthetic restricted dish")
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
    expect(input.value).toBe("pasta")
    expect(target.querySelector(".dinner-match")).toBeTruthy()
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

it("waits for matching comparison generations and never duplicates a scored wine", async () => {
  vi.clearAllMocks()
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  const wine = { id: "generation-wine", household_id: "h", producer: "Synthetic Hill", cuvee: "Pebble", vintage: 2020,
    format_ml: 750, color: "white", appellation: null, area: null }
  const proof = [wine.producer, wine.cuvee, wine.vintage, wine.format_ml, wine.color, null, null, null,
    null, null, null, null, null, null, null, null]
  const loc = { id: "rack", cellar_id: "home", cellar_name: "Home", code: "C2", household_id: "h" }
  const holding = { ...wine, wine_id: wine.id, id: "holding", location_id: "rack", revision: 1,
    quantity: 1, authoritative_quantity: 1 }
  const maturity = { wineId: wine.id, state: "ready", asOfDate: new Date().toISOString().slice(0, 10),
    wineIdentity: proof, wineEditToken: "v1" }
  const locations = [{ cellar: "Home", location: "C2", cellarId: "home", locationId: "rack", quantity: 1, revision: 1 }]
  const rankedWine = { wineId: wine.id, producer: wine.producer, cuvee: wine.cuvee, vintage: wine.vintage, color: wine.color,
    formatMl: 750, appellation: null, area: null, locations, maturity, quantity: 1,
    reasons: ["Synthetic fit"], cautions: [], scoreLabel: "Good match", projectionId: "projection" }
  const documented = { ...rankedWine, quantityElsewhere: 0,
    evidence: [{ strength: "strong" as const, reason: "Synthetic source reason", sources: ["Synthetic source"] }] }
  vi.mocked(useCellarStock).mockReturnValue({ catalog: [wine], wines: [wine], holdings: [holding], locations: [loc],
    locationsById: new Map([[loc.id, loc]]) } as never)
  vi.mocked(getPairingDishProfiles).mockResolvedValue([dish])
  vi.mocked(getDishReferences).mockResolvedValue([{ hasEditorial: true, id: "reference", names: { en: "Synthetic meal" },
    aliases: [], sourceNames: [], profile: dish }])
  vi.mocked(getDinnerPairings).mockResolvedValue({ dish, status: "suggestions", totalCount: 1,
    assessedCandidates: 1, bestRejected: null, preferredColors: [], preferredStyle: null,
    stockWines: 1, suggestions: [rankedWine], unavailableProfiles: 0, originGeneration: "new" } as unknown as Result)
  vi.mocked(getUnscoredDishSuggestions).mockResolvedValueOnce({ generation: "old", totalCount: 1, originReason: null,
    warnings: [], suggestions: [documented] }).mockResolvedValue({ generation: "new", totalCount: 1, originReason: null,
    warnings: [], suggestions: [documented] })
  const lib = { ...emptyLibrary, identity_tokens: { [wine.id]: "v1" }, receipts: [], pending: 0, limited: false,
    retrying: false, failed: false, deposit: async () => {}, refresh: () => {} }
  const target = document.createElement("div")
  const root = createRoot(target)
  try {
    await act(async () => root.render(<LibraryContext.Provider value={lib}><MaturityScope>
      <DinnerProvider householdId="h" userId="u"><PairingView householdId="h" userId="u" active isOnline
        canManageInventory={false} onOpenWine={vi.fn()} /></DinnerProvider>
    </MaturityScope></LibraryContext.Provider>))
    await act(async () => target.querySelector<HTMLInputElement>('[role="combobox"]')!.focus())
    await act(async () => target.querySelector<HTMLButtonElement>('[role="option"]')!.click())
    expect(target.textContent).toContain("Pairing evidence changed. Please compare again.")
    expect(target.querySelectorAll(".dinner-match")).toHaveLength(0)
    await act(async () => [...target.querySelectorAll("button")].find(button => button.textContent === "Retry")!.click())
    expect(target.querySelectorAll(".dinner-match")).toHaveLength(1)
    expect(target.querySelector("#documented-wine-generation-wine")).toBeNull()
    expect(target.textContent).not.toContain("These bottles are no longer available here")
  } finally {
    await act(async () => root.unmount())
    vi.resetAllMocks()
    vi.unstubAllGlobals()
  }
})

it("attaches a late documentary reference to an already selected scoring profile", async () => {
  vi.clearAllMocks()
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  const pending = Promise.withResolvers<Awaited<ReturnType<typeof getDishReferences>>>()
  vi.mocked(getDishReferences).mockReturnValue(pending.promise)
  vi.mocked(getPairingDishProfiles).mockResolvedValue([dish])
  vi.mocked(getDinnerPairings).mockResolvedValue({ dish, status: "not-assessed", totalCount: 0,
    assessedCandidates: 0, bestRejected: null, preferredColors: [], preferredStyle: null,
    stockWines: 0, suggestions: [], unavailableProfiles: 0, originGeneration: "g1" } as unknown as Result)
  vi.mocked(getUnscoredDishSuggestions).mockResolvedValue({ generation: "g1", totalCount: 0, originReason: null, warnings: [], suggestions: [] })
  vi.mocked(useCellarStock).mockReturnValue({ catalog: [], wines: [], holdings: [], locations: [], locationsById: new Map() } as never)
  const target = document.createElement("div")
  const root = createRoot(target)
  try {
    await act(async () => root.render(<MaturityScope><DinnerProvider householdId="h" userId="u">
      <PairingView householdId="h" userId="u" active isOnline canManageInventory={false} onOpenWine={vi.fn()} />
    </DinnerProvider></MaturityScope>))
    await act(async () => target.querySelector<HTMLInputElement>('[role="combobox"]')!.focus())
    await act(async () => target.querySelector<HTMLButtonElement>('[role="option"]')!.click())
    expect(getDinnerPairings).not.toHaveBeenCalled()
    await act(async () => pending.resolve([{ hasEditorial: true, id: "late-reference", names: { en: "Synthetic meal" },
      aliases: [], sourceNames: [], profile: dish }]))
    expect(getDinnerPairings).toHaveBeenCalled()
    expect(getUnscoredDishSuggestions).toHaveBeenCalledWith("h", "late-reference", [], [], null, 3)
  } finally {
    await act(async () => root.unmount())
    vi.resetAllMocks()
    vi.unstubAllGlobals()
  }
})

it("uses the newly linked dish rather than the previous typed query for suggestions", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  vi.mocked(useCellarStock).mockReturnValue({ catalog: [], wines: [], holdings: [], locations: [], locationsById: new Map() } as never)
  vi.mocked(getPairingDishProfiles).mockResolvedValue([dish])
  vi.mocked(getDishReferences).mockResolvedValue([
    { hasEditorial: true, id: "first", names: { en: "First preparation" }, aliases: [], sourceNames: [], profile: null },
    { hasEditorial: true, id: "opaque-dish", names: { en: "Second preparation" }, aliases: [], sourceNames: [], profile: null },
  ])
  const target = document.createElement("div")
  const root = createRoot(target)
  try {
    await act(async () => root.render(<MaturityScope><DinnerProvider householdId="h" userId="u">
      <PairingView householdId="h" userId="u" active isOnline canManageInventory={false} onOpenWine={vi.fn()} /><SyntheticWineLink />
    </DinnerProvider></MaturityScope>))
    const input = target.querySelector<HTMLInputElement>('[role="combobox"]')!
    await act(async () => { input.focus(); Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")!.set!.call(input, "First"); input.dispatchEvent(new Event("input", { bubbles: true })) })
    await act(async () => [...target.querySelectorAll("button")].find(button => button.textContent === "Synthetic wine link")!.click())
    expect(input.value).toBe("Second preparation")
    await act(async () => input.focus())
    expect([...target.querySelectorAll('[role="option"]')].map(node => node.textContent)).toContain("Second preparation")
    expect([...target.querySelectorAll('[role="option"]')].map(node => node.textContent)).not.toContain("First preparation")
    await act(async () => {
      Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")!.set!.call(input, "First")
      input.dispatchEvent(new Event("input", { bubbles: true }))
    })
    await act(async () => [...target.querySelectorAll<HTMLButtonElement>('[role="option"]')].find(option => option.textContent === "First preparation")!.click())
    expect(vi.mocked(getUnscoredDishSuggestions).mock.calls.at(-1)?.slice(0, 5)).toEqual(["h", "first", [], [], null])
  } finally { await act(async () => root.unmount()); vi.resetAllMocks(); vi.unstubAllGlobals() }
})

it.each([
  { scored: 2, warnedIndex: 0 },
  { scored: 4, warnedIndex: 3 },
])("shares three cards and keeps warnings visible with $scored scored wines", async ({ scored, warnedIndex }) => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  const place = { id: "rack", cellar_id: "home", cellar_name: "Home", code: "C2", household_id: "h" }
  const wines = [0, 1, 2, 3, 4, 5, 6].map(n => ({ id: `mixed-${n}`, household_id: "h", producer: "Synthetic Hill", cuvee: `Wine ${n}`,
    vintage: 2020, format_ml: 750, color: "white", appellation: null, area: null }))
  const rows = wines.map(w => ({ ...w, wine_id: w.id, location_id: "rack", id: `hold-${w.id}`, revision: 1, quantity: 1, authoritative_quantity: 1 }))
  const locations = [{ cellar: "Home", location: "C2", cellarId: "home", locationId: "rack", quantity: 1, revision: 1 }]
  const maturity = (w: typeof wines[number]) => ({ wineId: w.id, state: "ready", asOfDate: new Date().toISOString().slice(0, 10),
    wineIdentity: [w.producer,w.cuvee,w.vintage,w.format_ml,w.color,null,null,null,null,null,null,null,null,null,null,null], wineEditToken: "v1" })
  const card = (w: typeof wines[number]) => ({ wineId: w.id, producer: w.producer, cuvee: w.cuvee, vintage: w.vintage, color: w.color,
    formatMl: 750, appellation: null, area: null, locations, maturity: maturity(w), quantity: 1, reasons: [], cautions: [], scoreLabel: "Good match", projectionId: `p-${w.id}` })
  vi.mocked(useCellarStock).mockReturnValue({ catalog: wines, wines, holdings: rows, locations: [place], locationsById: new Map([[place.id, place]]) } as never)
  vi.mocked(getPairingDishProfiles).mockResolvedValue([dish])
  vi.mocked(getDishReferences).mockResolvedValue([{ hasEditorial: true, id: "mixed-dish", names: { en: "Mixed preparation" }, aliases: [], sourceNames: [], profile: dish }])
  vi.mocked(getDinnerPairings).mockResolvedValue({ dish, status: "suggestions", totalCount: scored, assessedCandidates: scored + 1,
    bestRejected: { wineId: wines[6].id, producer: wines[6].producer, cuvee: wines[6].cuvee, color: wines[6].color,
      vintage: wines[6].vintage, maturity: maturity(wines[6]), reasons: [], cautions: [], scoreLabel: "Pairing discouraged",
      structuredPairing: { polarity: "avoid", evidence: [{ strength: "avoid", reason: "Synthetic caution", sources: ["Synthetic source"] }] } },
    preferredColors: [], preferredStyle: null, stockWines: 7, suggestions: wines.slice(0, scored).map((wine, index) => ({ ...card(wine),
      ...(scored > 3 && index === warnedIndex ? { structuredPairing: { polarity: "conflict", evidence: [{ strength: "avoid", reason: "Additional caution", sources: ["Independent source"] }] } } : {}) })),
    unavailableProfiles: 2, originGeneration: "g1" } as unknown as Result)
  vi.mocked(getUnscoredDishSuggestions).mockResolvedValue({ generation: "g1", totalCount: 2, originReason: null,
    warnings: [{ wineId: wines[6].id, producer: wines[6].producer, cuvee: wines[6].cuvee, maturity: maturity(wines[6]),
      pairing: { polarity: "avoid", evidence: [{ strength: "avoid", reason: "Synthetic caution", sources: ["Synthetic source"] }] } },
      { wineId: wines[warnedIndex].id, producer: wines[warnedIndex].producer, cuvee: wines[warnedIndex].cuvee, maturity: maturity(wines[warnedIndex]),
        pairing: { polarity: "conflict", evidence: [{ strength: "avoid", reason: "Additional caution", sources: ["Independent source"] }] } }],
    suggestions: wines.slice(scored, scored + 2).map(w => ({ ...card(w), quantityElsewhere: 0, evidence: [{ strength: "possible", reason: "Synthetic evidence", sources: ["Synthetic source"] }] })) })
  const library = { ...emptyLibrary, identity_tokens: Object.fromEntries(wines.map(w => [w.id, "v1"])), receipts: [], pending: 0, limited: false,
    retrying: false, failed: false, deposit: async () => {}, refresh: () => {} }
  const target = document.createElement("div")
  const root = createRoot(target)
  try {
    await act(async () => root.render(<LibraryContext.Provider value={library}><MaturityScope><DinnerProvider householdId="h" userId="u">
      <PairingView householdId="h" userId="u" active isOnline canManageInventory={false} onOpenWine={vi.fn()} />
    </DinnerProvider></MaturityScope></LibraryContext.Provider>))
    await act(async () => target.querySelector<HTMLInputElement>('[role="combobox"]')!.focus())
    await act(async () => target.querySelector<HTMLButtonElement>('[role="option"]')!.click())
    expect(target.querySelectorAll(".dinner-match")).toHaveLength(3)
    expect(target.textContent).toContain("Pairing discouraged")
    expect(target.textContent).toContain("Synthetic caution")
    expect(target.textContent).toContain("Additional caution")
    expect(target.querySelector(".pairing-results__rejected summary")?.textContent).toBe("Pairing discouraged")
    const more = [...target.querySelectorAll<HTMLButtonElement>("button")].find(button => /Show more/.test(button.textContent ?? ""))!
    expect(more).toBeTruthy()
    await act(async () => more.click())
    expect(target.querySelectorAll(".dinner-match")).toHaveLength(scored + 2)
  } finally { await act(async () => root.unmount()); vi.resetAllMocks(); vi.unstubAllGlobals() }
})

it.each([
  ["en", "No documented wine pairing is available for this preparation yet."],
  ["fr", "Aucun accord documenté n’est encore disponible pour cette préparation."],
] as const)("allows an imported preparation without evidence or a scoring profile to be discovered in %s", async (language, expected) => {
  vi.clearAllMocks()
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  vi.mocked(useCellarStock).mockReturnValue({ catalog: [], wines: [], holdings: [], locations: [], locationsById: new Map() } as never)
  vi.mocked(getPairingDishProfiles).mockResolvedValue([dish])
  vi.mocked(getDishReferences).mockResolvedValue([{ hasEditorial: false, hasReference: true, id: "reference-only", names: { en: "Synthetic preparation" },
    aliases: [], sourceNames: [], profile: null }])
  const target = document.createElement("div")
  const root = createRoot(target)
  try {
    await act(async () => root.render(<LanguageContext.Provider value={{ language, preference: language, setSavedPreference: vi.fn(),
      t: (key, values) => translate(language, key, values) }}><MaturityScope><DinnerProvider householdId="h" userId="u">
      <PairingView householdId="h" userId="u" active isOnline canManageInventory={false} onOpenWine={vi.fn()} />
    </DinnerProvider></MaturityScope></LanguageContext.Provider>))
    await act(async () => target.querySelector<HTMLInputElement>('[role="combobox"]')!.focus())
    const option = [...target.querySelectorAll<HTMLButtonElement>('[role="option"]')].find(item => item.textContent === "Synthetic preparation")!
    await act(async () => option.click())
    expect(target.textContent).toContain(expected)
    expect(target.textContent).not.toContain("Documented suggestion · no score")
    expect(getDinnerPairings).not.toHaveBeenCalled()
    expect(getUnscoredDishSuggestions).not.toHaveBeenCalled()
  } finally { await act(async () => root.unmount()); vi.resetAllMocks(); vi.unstubAllGlobals() }
})

it("uses a current reviewed redirect for wine navigation and stops using it after withdrawal", async () => {
  vi.clearAllMocks()
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  vi.mocked(useCellarStock).mockReturnValue({ catalog: [], wines: [], holdings: [], locations: [], locationsById: new Map() } as never)
  vi.mocked(getPairingDishProfiles).mockResolvedValue([dish])
  const reference = { hasEditorial: true, id: "current-dish", redirectIds: ["opaque-dish"], names: { en: "Reviewed preparation" },
    aliases: [], sourceNames: [], profile: null }
  vi.mocked(getDishReferences).mockResolvedValue([reference])
  const target = document.createElement("div")
  const root = createRoot(target)
  const render = (version: string) => <LibraryContext.Provider value={{ ...emptyLibrary, version }}><MaturityScope><DinnerProvider householdId="h" userId="u">
    <PairingView householdId="h" userId="u" active isOnline canManageInventory={false} onOpenWine={vi.fn()} /><SyntheticWineLink />
  </DinnerProvider></MaturityScope></LibraryContext.Provider>
  try {
    await act(async () => root.render(render("v1")))
    await act(async () => [...target.querySelectorAll("button")].find(button => button.textContent === "Synthetic wine link")!.click())
    expect(vi.mocked(getUnscoredDishSuggestions).mock.calls.at(-1)?.slice(0, 5)).toEqual(["h", "current-dish", [], [], "unknown-wine"])
    expect(target.querySelector<HTMLInputElement>('[role="combobox"]')?.value).toBe("Reviewed preparation")
    vi.mocked(getDishReferences).mockResolvedValue([{ ...reference, redirectIds: [] },
      { hasEditorial: false, id: "opaque-dish", names: {}, aliases: [], sourceNames: [], profile: dish }])
    await act(async () => root.render(render("v2")))
    vi.mocked(getUnscoredDishSuggestions).mockClear()
    await act(async () => [...target.querySelectorAll("button")].find(button => button.textContent === "Synthetic wine link")!.click())
    expect(target.textContent).toContain("This preparation is no longer available.")
    expect(getUnscoredDishSuggestions).not.toHaveBeenCalled()
  } finally { await act(async () => root.unmount()); vi.resetAllMocks(); vi.unstubAllGlobals() }
})

it("retains only an explicitly licensed source label offline for the same wine, and clears it on a fresh search", async () => {
  vi.clearAllMocks()
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  const wine = { id: "unknown-wine", household_id: "h", producer: "Synthetic Hill", cuvee: "Cliff", vintage: 2020,
    format_ml: 750, color: "white", appellation: null, area: null }
  const identity = [wine.producer, wine.cuvee, wine.vintage, wine.format_ml, wine.color, null, null, null,
    null, null, null, null, null, null, null, null]
  const loc = { id: "rack", cellar_id: "home", cellar_name: "Home", code: "C2", household_id: "h" }
  const holding = { ...wine, wine_id: wine.id, id: "holding", location_id: "rack", revision: 1, quantity: 1, authoritative_quantity: 1 }
  vi.mocked(useCellarStock).mockReturnValue({ catalog: [wine], wines: [wine], holdings: [holding],
    locations: [loc], locationsById: new Map([[loc.id, loc]]) } as never)
  vi.mocked(getPairingDishProfiles).mockResolvedValue([dish])
  vi.mocked(getDishReferences).mockResolvedValue([{ hasEditorial: true, id: "opaque-dish", names: { en: "Online reviewed name" },
    aliases: [], sourceNames: [], profile: null }])
  const start = { wall: Date.now(), monotonic: performance.now() }
  const lease = { dishId: "opaque-dish", text: "Licensed original source label", language: "en", userId: "u", householdId: "h",
    wineId: wine.id, wineIdentity: identity, wineEditToken: "v1", serverTime: new Date().toISOString(),
    expiresAt: new Date(Date.now() + 60000).toISOString(), startedWall: start.wall, startedMonotonic: start.monotonic,
    durationMs: 60000, connectionEpoch: 0, authorizationGeneration: JSON.stringify(["library-v1", "pairing-v1"]) }
  function LicensedWineLink() {
    const { setPairingRequest } = useDinner()
    return <button type="button" onClick={() => setPairingRequest({ dishId: "opaque-dish", wineId: wine.id, offlineLeases: [lease] })}>Licensed link</button>
  }
  const lib = { ...emptyLibrary, version: "library-v1", pairing_version: "pairing-v1", identity_tokens: { [wine.id]: "v1" }, receipts: [], pending: 0, limited: false,
    retrying: false, failed: false, deposit: async () => {}, refresh: () => {} }
  const target = document.createElement("div")
  const root = createRoot(target)
  const show = (online: boolean) => act(async () => root.render(<LibraryContext.Provider value={lib}><MaturityScope>
    <DinnerProvider householdId="h" userId="u"><PairingView householdId="h" userId="u" active isOnline={online}
      canManageInventory={false} onOpenWine={vi.fn()} /><LicensedWineLink /></DinnerProvider>
  </MaturityScope></LibraryContext.Provider>))
  try {
    await show(true)
    await act(async () => Array.from(target.querySelectorAll("button")).find((button) => button.textContent === "Licensed link")!.click())
    expect(target.querySelector<HTMLInputElement>('[role="combobox"]')?.value).toBe("Online reviewed name")
    await show(false)
    const input = target.querySelector<HTMLInputElement>('[role="combobox"]')!
    expect(input.value).toBe("Licensed original source label")
    expect(target.textContent).not.toContain("Synthetic documented reason")
    vi.mocked(useCellarStock).mockReturnValue({ catalog: [{ ...wine, vintage: 2021 }], wines: [wine], holdings: [holding],
      locations: [loc], locationsById: new Map([[loc.id, loc]]) } as never)
    await show(false)
    expect(input.value).not.toBe("Licensed original source label")
    vi.mocked(useCellarStock).mockReturnValue({ catalog: [wine], wines: [wine], holdings: [holding],
      locations: [loc], locationsById: new Map([[loc.id, loc]]) } as never)
    await show(false)
    expect(input.value).not.toBe("Licensed original source label")
    await show(true)
    await act(async () => Array.from(target.querySelectorAll("button")).find((button) => button.textContent === "Licensed link")!.click())
    await show(false)
    expect(input.value).toBe("Licensed original source label")
    await act(async () => { Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")!.set!.call(input, "fresh search"); input.dispatchEvent(new Event("input", { bubbles: true })) })
    expect(input.value).toBe("fresh search")
    await show(true)
    await show(false)
    expect(input.value).not.toBe("Licensed original source label")
  } finally {
    await act(async () => root.unmount())
    vi.resetAllMocks(); vi.unstubAllGlobals()
  }
})

it("does not infer offline rights for a wine-origin link from an offline-allowed generic dish profile", async () => {
  vi.clearAllMocks()
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  const wine = { id: "unknown-wine", household_id: "h", producer: "Synthetic Hill", cuvee: "Cliff", vintage: 2020,
    format_ml: 750, color: "white", appellation: null, area: null }
  const proof = [wine.producer, wine.cuvee, wine.vintage, wine.format_ml, wine.color, null, null, null,
    null, null, null, null, null, null, null, null]
  const loc = { id: "rack", cellar_id: "home", cellar_name: "Home", code: "C2", household_id: "h" }
  const holding = { ...wine, wine_id: wine.id, id: "holding", location_id: "rack", revision: 1, quantity: 1, authoritative_quantity: 1 }
  vi.mocked(useCellarStock).mockReturnValue({ catalog: [wine], wines: [wine], holdings: [holding],
    locations: [loc], locationsById: new Map([[loc.id, loc]]) } as never)
  vi.mocked(getPairingDishProfiles).mockResolvedValue([dish])
  vi.mocked(getDishReferences).mockResolvedValue([{ hasEditorial: true, id: "opaque-dish", names: { en: "Restricted origin name" },
    aliases: [], sourceNames: [], profile: dish }])
  vi.mocked(getDinnerPairings).mockResolvedValue({ dish, status: "not-assessed", totalCount: 0,
    assessedCandidates: 0, bestRejected: null, preferredColors: [], preferredStyle: null,
    stockWines: 1, suggestions: [], unavailableProfiles: 1, originGeneration: "g1" } as unknown as Result)
  vi.mocked(getDishOriginExplanation).mockResolvedValue({ reason: "profile-incomplete", generation: "g1", wineIdentity: proof, wineEditToken: "v1" })
  const lib = { ...emptyLibrary, identity_tokens: { [wine.id]: "v1" }, receipts: [], pending: 0, limited: false,
    retrying: false, failed: false, deposit: async () => {}, refresh: () => {} }
  const target = document.createElement("div")
  const root = createRoot(target)
  const show = (online: boolean, authorized = true) => act(async () => root.render(<LibraryContext.Provider value={{ ...lib, authorizationCurrent: authorized }}><MaturityScope>
    <DinnerProvider householdId="h" userId="u"><PairingView householdId="h" userId="u" active isOnline={online}
      canManageInventory={false} onOpenWine={vi.fn()} /><SyntheticWineLink /></DinnerProvider>
  </MaturityScope></LibraryContext.Provider>))
  try {
    await show(true)
    await act(async () => Array.from(target.querySelectorAll("button")).find((button) => button.textContent === "Synthetic wine link")!.click())
    const input = target.querySelector<HTMLInputElement>('[role="combobox"]')!
    expect(input.value).toBe("Restricted origin name")
    await show(true, false)
    expect(input.value).toBe("")
    await show(true)
    await act(async () => Array.from(target.querySelectorAll("button")).find((button) => button.textContent === "Synthetic wine link")!.click())
    expect(input.value).toBe("Restricted origin name")
    await show(false)
    expect(input.value).toBe("")
    expect(target.textContent).not.toContain("Restricted origin name")
    expect(target.querySelector(".dinner-match")).toBeNull()
    await act(async () => { input.focus(); Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")!.set!.call(input, "tomato"); input.dispatchEvent(new Event("input", { bubbles: true })) })
    await show(true)
    expect(input.value).toBe("tomato")
    await show(false)
    expect(input.value).toBe("tomato")
    await act(async () => target.querySelector<HTMLButtonElement>('[role="option"]')!.click())
    expect(input.value).toBe("tomato")
  } finally {
    await act(async () => root.unmount())
    vi.resetAllMocks(); vi.unstubAllGlobals()
  }
})

it("permanently discards a wine-origin lease when source authorization changes", async () => {
  vi.clearAllMocks(); vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  const wine = { id: "unknown-wine", household_id: "h", producer: "Synthetic Hill", cuvee: "Cliff", vintage: 2020,
    format_ml: 750, color: "white", appellation: null, area: null }
  const identity = [wine.producer, wine.cuvee, wine.vintage, wine.format_ml, wine.color, null, null, null,
    null, null, null, null, null, null, null, null]
  const loc = { id: "rack", cellar_id: "home", cellar_name: "Home", code: "C2", household_id: "h" }
  const holding = { ...wine, wine_id: wine.id, id: "holding", location_id: "rack", revision: 1, quantity: 1, authoritative_quantity: 1 }
  vi.mocked(useCellarStock).mockReturnValue({ catalog: [wine], wines: [wine], holdings: [holding],
    locations: [loc], locationsById: new Map([[loc.id, loc]]) } as never)
  vi.mocked(getPairingDishProfiles).mockResolvedValue([dish])
  vi.mocked(getDishReferences).mockResolvedValue([{ hasEditorial: true, id: "opaque-dish", names: { en: "Shared preparation" },
    aliases: [], sourceNames: [], profile: null }])
  const lease = { dishId: "opaque-dish", text: "Withdrawn source label", language: "en", userId: "u", householdId: "h",
    wineId: wine.id, wineIdentity: identity, wineEditToken: "v1", serverTime: new Date().toISOString(),
    expiresAt: new Date(Date.now() + 60000).toISOString(), startedWall: Date.now(), startedMonotonic: performance.now(),
    durationMs: 60000, connectionEpoch: 0, authorizationGeneration: JSON.stringify(["library-v1", "pairing-v1"]) }
  function LicensedWineLink() {
    const { setPairingRequest } = useDinner()
    return <button type="button" onClick={() => setPairingRequest({ dishId: "opaque-dish", wineId: wine.id, offlineLeases: [lease] })}>Licensed link</button>
  }
  const lib = { ...emptyLibrary, version: "library-v1", identity_tokens: { [wine.id]: "v1" }, receipts: [], pending: 0, limited: false,
    retrying: false, failed: false, deposit: async () => {}, refresh: () => {} }
  const target = document.createElement("div"); const root = createRoot(target)
  const show = (online: boolean, version: string) => act(async () => root.render(<LibraryContext.Provider value={{ ...lib, pairing_version: version }}><MaturityScope>
    <DinnerProvider householdId="h" userId="u"><PairingView householdId="h" userId="u" active isOnline={online}
      canManageInventory={false} onOpenWine={vi.fn()} /><LicensedWineLink /></DinnerProvider>
  </MaturityScope></LibraryContext.Provider>))
  try {
    await show(true, "pairing-v1")
    await act(async () => Array.from(target.querySelectorAll("button")).find((button) => button.textContent === "Licensed link")!.click())
    await show(false, "pairing-v1")
    const input = target.querySelector<HTMLInputElement>('[role="combobox"]')!
    expect(input.value).toBe("Withdrawn source label")
    await show(true, "pairing-v2")
    await show(false, "pairing-v2")
    expect(input.value).not.toBe("Withdrawn source label")
    await show(false, "pairing-v1")
    expect(input.value).not.toBe("Withdrawn source label")
  } finally { await act(async () => root.unmount()); vi.resetAllMocks(); vi.unstubAllGlobals() }
})

it("purges documentary details offline without discarding independently authorized calculated cards", async () => {
  vi.clearAllMocks(); vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  vi.mocked(getPairingDishProfiles).mockResolvedValue([dish])
  const response = ranked("Patio", 3)
  response.suggestions[0] = { ...response.suggestions[0], scoreLabel: "Conflicting pairing evidence",
    structuredPairing: { polarity: "conflict", evidence: [{ strength: "avoid", reason: "Restricted source rationale", sources: ["Restricted source"] }] },
    editorialPairing: [{ text: "Restricted source passage", language: "en", scope: "product", published: false, sources: ["Restricted source"] }],
    libraryStructure: { scope: "product", published: false, sourceProfiles: ["Restricted source"], conflictingFields: [] } }
  response.suggestions[2] = { ...response.suggestions[2], offlineAllowed: false }
  vi.mocked(getDinnerPairings).mockResolvedValue(response)
  vi.mocked(useCellarStock).mockReturnValue({ holdings, wines: holdings.map((row) => ({ ...row, id: row.wine_id })),
    locations, locationsById: new Map(locations.map((location) => [location.id, location])) } as never)
  const target = document.createElement("div"); const root = createRoot(target)
  const show = (online: boolean) => act(async () => root.render(<MaturityScope><DinnerProvider householdId="h" userId="u">
    <PairingView householdId="h" userId="u" active isOnline={online} canManageInventory={false} onOpenWine={vi.fn()} />
  </DinnerProvider></MaturityScope>))
  try {
    await show(true)
    await act(async () => target.querySelector<HTMLInputElement>('[role="combobox"]')!.focus())
    await act(async () => target.querySelector<HTMLButtonElement>('[role="option"]')!.click())
    expect(target.textContent).toContain("Restricted source rationale")
    await show(false)
    expect(target.querySelector(".dinner-match")).toBeTruthy()
    expect(target.querySelector("#meal-wine-Patio0")).toBeNull()
    expect(target.querySelector("#meal-wine-Patio2")).toBeNull()
    expect(target.querySelector("#meal-wine-Patio1")).toBeTruthy()
    expect(target.textContent).not.toContain("Restricted source")
    expect(target.textContent).not.toContain("Conflicting pairing evidence")
    expect(target.textContent).toContain("Reason")
  } finally { await act(async () => root.unmount()); vi.resetAllMocks(); vi.unstubAllGlobals() }
})

it.each(["pending", "mismatched"])('withholds offline scores when their editorial warning comparison is %s', async (condition) => {
  vi.clearAllMocks(); vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  vi.mocked(getPairingDishProfiles).mockResolvedValue([dish])
  vi.mocked(getDishReferences).mockResolvedValue([{ hasEditorial: true, id: "reviewed-dish", names: { en: "Reviewed dish" },
    aliases: [], sourceNames: [], profile: dish }])
  vi.mocked(getDinnerPairings).mockResolvedValue(ranked("Patio", 3))
  const pending = Promise.withResolvers<Awaited<ReturnType<typeof getUnscoredDishSuggestions>>>()
  const editorial = { generation: condition === "mismatched" ? "other-generation" : "g1", totalCount: 0,
    originReason: null, warnings: [], suggestions: [] }
  vi.mocked(getUnscoredDishSuggestions).mockReturnValue(condition === "pending" ? pending.promise : Promise.resolve(editorial))
  vi.mocked(useCellarStock).mockReturnValue({ holdings, wines: holdings.map((row) => ({ ...row, id: row.wine_id })),
    locations, locationsById: new Map(locations.map((location) => [location.id, location])) } as never)
  const target = document.createElement("div"); const root = createRoot(target)
  const show = (online: boolean) => act(async () => root.render(<MaturityScope><DinnerProvider householdId="h" userId="u">
    <PairingView householdId="h" userId="u" active isOnline={online} canManageInventory={false} onOpenWine={vi.fn()} />
  </DinnerProvider></MaturityScope>))
  try {
    await show(true)
    await act(async () => target.querySelector<HTMLInputElement>('[role="combobox"]')!.focus())
    await act(async () => target.querySelector<HTMLButtonElement>('[role="option"]')!.click())
    expect(getDinnerPairings).toHaveBeenCalled()
    expect(target.querySelector(".dinner-match")).toBeNull()
    await show(false)
    expect(target.querySelector(".dinner-match")).toBeNull()
    if (condition === "pending") await act(async () => pending.resolve(editorial))
    expect(target.querySelector(".dinner-match")).toBeNull()
  } finally { await act(async () => root.unmount()); vi.resetAllMocks(); vi.unstubAllGlobals() }
})

it("retains only independently authorized offline cards after a matching editorial warning check", async () => {
  vi.clearAllMocks(); vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  vi.mocked(getPairingDishProfiles).mockResolvedValue([dish])
  vi.mocked(getDishReferences).mockResolvedValue([{ hasEditorial: true, id: "reviewed-dish", names: { en: "Reviewed dish" },
    aliases: [], sourceNames: [], profile: dish }])
  const response = ranked("Patio", 3)
  response.suggestions[0] = { ...response.suggestions[0], offlineAllowed: false,
    structuredPairing: { polarity: "avoid", evidence: [{ strength: "avoid", reason: "Restricted warning", sources: ["Restricted source"] }] } }
  vi.mocked(getDinnerPairings).mockResolvedValue(response)
  vi.mocked(getUnscoredDishSuggestions).mockResolvedValue({ generation: "g1", totalCount: 0, originReason: null,
    warnings: [{ wineId: "Patio2" } as never], suggestions: [] })
  vi.mocked(useCellarStock).mockReturnValue({ holdings, wines: holdings.map((row) => ({ ...row, id: row.wine_id })),
    locations, locationsById: new Map(locations.map((location) => [location.id, location])) } as never)
  const target = document.createElement("div"); const root = createRoot(target)
  const show = (online: boolean) => act(async () => root.render(<MaturityScope><DinnerProvider householdId="h" userId="u">
    <PairingView householdId="h" userId="u" active isOnline={online} canManageInventory={false} onOpenWine={vi.fn()} />
  </DinnerProvider></MaturityScope>))
  try {
    await show(true)
    await act(async () => target.querySelector<HTMLInputElement>('[role="combobox"]')!.focus())
    await act(async () => target.querySelector<HTMLButtonElement>('[role="option"]')!.click())
    expect(target.querySelectorAll(".dinner-match")).toHaveLength(3)
    await show(false)
    expect(target.querySelector("#meal-wine-Patio0")).toBeNull()
    expect(target.querySelector("#meal-wine-Patio2")).toBeNull()
    expect(target.querySelector("#meal-wine-Patio1")).toBeTruthy()
    expect(target.querySelector(".dinner-more")).toBeNull()
    expect(target.textContent).not.toContain("Restricted warning")
  } finally { await act(async () => root.unmount()); vi.resetAllMocks(); vi.unstubAllGlobals() }
})

it("purges unlicensed profile descriptions on authorization loss and refreshes them on recovery", async () => {
  vi.clearAllMocks(); vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  const restricted = { ...dish, key: "restricted-model", name: "Restricted model", description: "Restricted model description", offlineAllowed: false }
  vi.mocked(getPairingDishProfiles).mockResolvedValue([dish, restricted])
  vi.mocked(useCellarStock).mockReturnValue({ holdings, wines: holdings.map((row) => ({ ...row, id: row.wine_id })),
    locations, locationsById: new Map(locations.map((location) => [location.id, location])) } as never)
  const lib = { ...emptyLibrary, version: "library-v1", receipts: [], pending: 0, limited: false,
    retrying: false, failed: false, deposit: async () => {}, refresh: () => {} }
  const target = document.createElement("div"); const root = createRoot(target)
  const show = (authorized: boolean, limited = false) => act(async () => root.render(<LibraryContext.Provider value={{ ...lib, authorizationCurrent: authorized, limited }}>
    <MaturityScope><DinnerProvider householdId="h" userId="u"><PairingView householdId="h" userId="u" active isOnline
      canManageInventory={false} onOpenWine={vi.fn()} /></DinnerProvider></MaturityScope></LibraryContext.Provider>))
  try {
    await show(true)
    const input = target.querySelector<HTMLInputElement>('[role="combobox"]')!
    await act(async () => input.focus())
    expect(target.textContent).toContain("Restricted model")
    await show(false)
    expect(target.textContent).not.toContain("Restricted model")
    expect(target.textContent).toContain("Checking access…")
    expect(target.textContent).not.toContain("Loading reviewed dish profiles")
    await show(false, true)
    expect(target.textContent).toContain("Pairing temporarily unavailable")
    expect(target.textContent).not.toContain("Loading reviewed dish profiles")
    expect(target.textContent).toContain("Tomato pasta")
    await show(true)
    expect(getPairingDishProfiles).toHaveBeenCalledTimes(2)
    expect(target.textContent).toContain("Restricted model")
  } finally { await act(async () => root.unmount()); vi.resetAllMocks(); vi.unstubAllGlobals() }
})

it("discards a late unlicensed profile response after online authorization loss", async () => {
  vi.clearAllMocks(); vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  const old = Promise.withResolvers<Awaited<ReturnType<typeof getPairingDishProfiles>>>()
  const fresh = Promise.withResolvers<Awaited<ReturnType<typeof getPairingDishProfiles>>>()
  vi.mocked(getPairingDishProfiles).mockReturnValueOnce(old.promise).mockReturnValueOnce(fresh.promise)
  vi.mocked(useCellarStock).mockReturnValue({ holdings, wines: holdings.map((row) => ({ ...row, id: row.wine_id })),
    locations, locationsById: new Map(locations.map((location) => [location.id, location])) } as never)
  const accessed = vi.fn(() => false)
  const restricted = { ...dish, key: "restricted-late", name: "Late restricted model", get offlineAllowed() { return accessed() } }
  const lib = { ...emptyLibrary, version: "library-v1", receipts: [], pending: 0, limited: false,
    retrying: false, failed: false, deposit: async () => {}, refresh: () => {} }
  const target = document.createElement("div"); const root = createRoot(target)
  const show = (authorized: boolean) => act(async () => root.render(<LibraryContext.Provider value={{ ...lib, authorizationCurrent: authorized }}>
    <MaturityScope><DinnerProvider householdId="h" userId="u"><PairingView householdId="h" userId="u" active isOnline
      canManageInventory={false} onOpenWine={vi.fn()} /></DinnerProvider></MaturityScope></LibraryContext.Provider>))
  try {
    await show(true)
    expect(getPairingDishProfiles).toHaveBeenCalledTimes(1)
    await show(false)
    await act(async () => old.resolve([restricted]))
    expect(accessed).not.toHaveBeenCalled()
    await show(true)
    expect(getPairingDishProfiles).toHaveBeenCalledTimes(2)
    await act(async () => fresh.resolve([dish]))
    await act(async () => target.querySelector<HTMLInputElement>('[role="combobox"]')!.focus())
    expect(target.textContent).toContain("Tomato pasta")
    expect(target.textContent).not.toContain("Late restricted model")
  } finally { await act(async () => root.unmount()); vi.resetAllMocks(); vi.unstubAllGlobals() }
})
