// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { expect, it, vi } from "vitest"
import { PairingView } from "./PairingView"
import { DinnerProvider } from "./DinnerProvider"
import { useCellarStock } from "./useCellarStock"
import { getDinnerPairings, getPairingDishProfiles, setPairingPreference } from "../data/winePairing"

vi.mock("./useCellarStock", () => ({ useCellarStock: vi.fn() }))
vi.mock("../data/powersync/inventoryOperations", () => ({ queueRemove: vi.fn() }))
vi.mock("../data/winePairing", async (importOriginal) => ({
  ...await importOriginal<typeof import("../data/winePairing")>(),
  getDinnerPairings: vi.fn(), getPairingDishProfiles: vi.fn(), setPairingPreference: vi.fn(),
}))

const dish = {
  key: "tomato-pasta", name: "Tomato pasta", confidence: 0.8, description: "Test", preference: null,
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
      wineId: row.wine_id, cuvee: row.cuvee, vintage: row.vintage, producer: row.producer, formatMl: row.format_ml,
      projectionId: row.wine_id, color: row.color, reasons: ["Reason"], cautions: [], scoreLabel: "Strong match",
      locations: [{ cellarId: place, locationId: place, quantity: 1, revision: 3 }],
      maturity: { state: "ready", asOfDate: new Date().toISOString().slice(0, 10), bestEndYear: 2042 },
    })),
  } as Result
}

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
