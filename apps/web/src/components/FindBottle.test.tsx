// @vitest-environment jsdom
import { act } from "react"
import { createRoot, type Root } from "react-dom/client"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { searchLibrary, type DirectoryPage, type LibraryWine } from "../data/libraryDirectory"
import { defaultAddLocation, lastAddLocation } from "../data/bottleFinder"
import type { WineCatalogEntry } from "../data/wineCatalog"
import { FindBottle } from "./FindBottle"
import { LibraryContext } from "./useLibrary"

vi.mock("../data/libraryDirectory", () => ({ searchLibrary: vi.fn() }))
const lookup = vi.mocked(searchLibrary)
const add = vi.fn(async () => true)
const sample: LibraryWine = {
  producer_id: "p1", product_id: "source", version: "v1", cuvee: "Nuée", producer: "Ferme des Avettes",
  vintage: 2018, classification: "Premier cru", area: "Rives", appellation: "Basses Roches", format_ml: 750,
  color: "orange", status: "produced", traits: { sparkling: true, sweetness: "sweet" },
}
const page = (...items: LibraryWine[]): DirectoryPage => ({ items, places: [], complete: true, version: "v1" })
const personal: WineCatalogEntry = {
  ...sample, id: "original", household_id: "h", color: "orange", format_ml: 750,
  cuvee: "Ancien nom", wine_reference_type: "product", wine_reference_id: sample.product_id,
}
const locations = ["loc1", "loc2"].map(id => ({
  id, household_id: "h", cellar_id: "c", code: id, cellar_name: "Maison",
}))
let root: Root
let host: HTMLDivElement
beforeEach(() => {
  vi.useFakeTimers()
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  lookup.mockReset()
  add.mockClear()
  host = document.createElement("div")
  document.body.appendChild(host)
  root = createRoot(host)
})
afterEach(async () => {
  await act(async () => root.unmount())
  host.remove()
  vi.unstubAllGlobals()
  vi.useRealTimers()
  localStorage.clear()
})
async function show(wines: WineCatalogEntry[] = [], online = true, version = "first") {
  await act(async () => root.render(<LibraryContext.Provider value={{
    version, wines: {}, receipts: [], pending: 0, limited: false, retrying: false, failed: false,
    deposit: async () => {}, refresh: () => {},
  }}>
    <FindBottle householdId="h" online={online} wines={wines} locations={locations}
      locationId="loc1" disabled={false} onLocation={() => {}} onStore={add} />
  </LibraryContext.Provider>))
}
async function set(selector: string, value: string) {
  const field = host.querySelector<HTMLInputElement | HTMLSelectElement>(selector)!
  const setter = Object.getOwnPropertyDescriptor(Object.getPrototypeOf(field), "value")!.set!
  await act(async () => {
    setter.call(field, value)
    field.dispatchEvent(new Event(field instanceof HTMLSelectElement ? "change" : "input", { bubbles: true }))
  })
  await act(async () => vi.advanceTimersByTimeAsync(150))
}
async function click(selector: string) {
  const button = host.querySelector<HTMLButtonElement>(selector)!
  await act(async () => button.click())
}
const field = "input[type=search]"
const result = ".bottle-results button"
const submit = ".bottle-entry button[type=submit]"

describe("Find and store", () => {
  it("finds two homonyms in an empty cellar, retaining only certified properties of one product", async () => {
    lookup.mockResolvedValue(page(sample, { ...sample, format_ml: 1500 }, { ...sample, producer: "Vent", product_id: "other" }))
    await show()
    await set(field, "nue")
    expect(host.querySelectorAll(result)).toHaveLength(2)
    await click(result)
    expect(host.textContent).toContain("Premier cru")
    expect(host.textContent).toContain("Sweet")
    expect(host.textContent).not.toContain("Lusciously sweet")
    expect(add).not.toHaveBeenCalled()
    await click(submit)
    expect(add).toHaveBeenCalledExactlyOnceWith(expect.objectContaining({
      wineProducer: sample.producer, wineCuvee: sample.cuvee, wineVintage: 2018,
      quantity: 1, wineColor: "orange", wineArea: sample.area, wineAppellation: sample.appellation,
      wineFormatMl: 750, destinationLocationId: "loc1", selection: { product_id: "source", version: "v1" },
    }))
  })

  it("asks for the changing discriminator and never carries over the newer classification", async () => {
    lookup.mockResolvedValue(page(sample, { ...sample, vintage: 2016, classification: null, producer: "Les Avettes" },
      { ...sample, color: "red" }))
    await show()
    await set(field, "avett")
    await click(result)
    expect(host.querySelector("select[name=color]")).toBeNull()
    await set("input[name=vintage]", "2018")
    expect(host.querySelectorAll("select[name=color] option")).toHaveLength(3)
    await set("select[name=color]", "red")
    expect(host.textContent).toContain("Premier cru")
    await set("input[name=vintage]", "2016")
    expect(host.querySelector("select[name=color]")).toBeNull()
    expect(host.textContent).not.toContain("Premier cru")
    expect(host.textContent).toContain("Les Avettes")
    await click(submit)
    expect(add).toHaveBeenCalledWith(expect.objectContaining({ wineColor: "orange", wineVintage: 2016 }))
  })

  it("uses only the year-level base on another volume, then restores the documented edition", async () => {
    const dated = { ...sample, cuvee: "Nuée Réserve", classification: "Grand cru", color: "red",
      traits: { sparkling: true, sweetness: "liquoreux" } as const, base: {
        producer: sample.producer, cuvee: "Nuée", color: null, classification: "Côte",
        traits: { fortification: "muted" as const }, status: "unknown" as const,
      } }
    lookup.mockResolvedValue(page(dated))
    await show()
    await set(field, "nue")
    await click(result)
    const original = host.querySelector(".bottle-heading")!.textContent
    expect(original).toContain("Lusciously sweet")
    await set("input[name=format]", "150")
    const magn = host.querySelector(".bottle-heading")!.textContent
    expect(magn).toContain("Mutage")
    expect(magn).toContain("Côte")
    for (const editionOnly of ["Réserve", "Grand cru", "sparkling", "red", "Lusciously sweet"]) {
      expect(magn).not.toContain(editionOnly)
    }
    await set("input[name=format]", "75")
    expect(host.querySelector(".bottle-heading")!.textContent).toBe(original)
    await set("input[name=format]", "150")
    await click(submit)
    expect(add).toHaveBeenCalledExactlyOnceWith(expect.objectContaining({
      wineFormatMl: 1500, wineColor: "other", wineVintage: 2018, wineCuvee: "Nuée",
      selection: { product_id: sample.product_id, version: sample.version },
    }))
  })

  it.each([false, true])("filters by format before colour regardless of result order (%s)", async reverse => {
    const rows = [sample, { ...sample, format_ml: 1500, color: "red", traits: { sweetness: "dry" as const } }]
    lookup.mockResolvedValue(page(...(reverse ? rows.reverse() : rows)))
    await show()
    await set(field, "avett")
    await click(result)
    expect(host.querySelector("select[name=color]")).toBeNull()
    expect(host.textContent).toContain("orange")
    await set("input[name=format]", "150")
    expect(host.querySelector("select[name=color]")).toBeNull()
    expect(host.textContent).toContain("Dry")
    expect(host.textContent).not.toContain("orange")
    await click(submit)
    expect(add).toHaveBeenCalledWith(expect.objectContaining({ wineColor: "red", wineFormatMl: 1500 }))
  })

  it("without a generic profile never guesses a tint from another volume", async () => {
    lookup.mockResolvedValue(page(sample))
    await show()
    await set(field, "avett")
    await click(result)
    await set("input[name=format]", "50")
    expect(host.textContent).not.toContain("Sweet")
    await click(submit)
    expect(add).toHaveBeenCalledWith(expect.objectContaining({
      wineFormatMl: 500, wineColor: "other", selection: { deferred: true },
    }))
  })

  it("offers a private label from a cold offline search with no local catalogue", async () => {
    await show([], false)
    await set(field, "Collines de pierre")
    expect(host.textContent).toContain("Offline")
    expect(host.querySelector(result)).toBeNull()
    await click(".bottle-finder > button")
    await click(submit)
    expect(add).toHaveBeenCalledWith(expect.objectContaining({
      wineCuvee: "Collines de pierre", wineColor: "other", selection: { deferred: true },
    }))
    expect(lookup).not.toHaveBeenCalled()
  })

  it("keeps a single linked alias in view, without disclosing unrelated labels", async () => {
    lookup.mockResolvedValue(page(sample))
    await show([personal, { ...personal, id: "private", household_id: "unrelated", producer: "Do not show" }])
    await set(field, "nue")
    expect(host.querySelectorAll(result)).toHaveLength(1)
    expect(host.textContent).toContain("Ancien nom")
    expect(host.textContent).not.toContain("Do not show")
    await click(result)
    await click(submit)
    expect(add).toHaveBeenCalledWith(expect.objectContaining({ wineId: "original", wineCuvee: "Ancien nom" }))
  })

  it("offers a private label offline, preserving the label without forcing a match", async () => {
    await show([personal], false)
    await set(field, "Ancien nom")
    expect(host.querySelectorAll(result)).toHaveLength(1)
    await click(".bottle-finder > button")
    await set("input[name=quantity]", "3")
    await set("input[name=format]", "37.5")
    await click(submit)
    expect(add).toHaveBeenCalledWith(expect.objectContaining({
      quantity: 3, wineFormatMl: 375, wineCuvee: "Ancien nom", selection: { deferred: true },
      wineId: expect.not.stringMatching(/^original$/u),
    }))
    expect(lookup).not.toHaveBeenCalled()
  })

  it.each(["unknown", "not_produced", "non_vintage"] as const)("distinguishes %s", async status => {
    lookup.mockResolvedValue(page({ ...sample, status, vintage: status === "not_produced" ? 2017 : null, format_ml: null }))
    await show()
    await set(field, "Avet")
    await click(result)
    await click(submit)
    expect(add).toHaveBeenCalledWith(expect.objectContaining({
      selection: status === "not_produced" ? { deferred: true } :
        { product_id: "source", version: "v1", ...(status === "non_vintage" ? { non_vintage: true } : {}) },
    }))
  })

  it("does not submit a partial result as a verified edition", async () => {
    lookup.mockResolvedValueOnce({ ...page(sample), complete: false }).mockRejectedValueOnce(new Error("network"))
    await show()
    await set(field, "Avet")
    expect(host.textContent).toContain("Library incomplete")
    expect(lookup).toHaveBeenLastCalledWith("h", "Avet", null, 1, "v1")
    await click(result)
    await click(submit)
    expect(add).toHaveBeenCalledWith(expect.objectContaining({ selection: { deferred: true } }))
  })

  it("ignores late responses after the search changes", async () => {
    let finish!: (value: DirectoryPage) => void
    lookup.mockReturnValueOnce(new Promise(resolve => { finish = resolve }))
      .mockResolvedValueOnce(page({ ...sample, cuvee: "Lichen" }))
    await show()
    await set(field, "Nuée")
    await set(field, "Lich")
    await act(async () => finish(page(sample)))
    expect(host.textContent).toContain("Lichen")
    expect(host.textContent).not.toContain("Nuée")
  })

  it("refreshes the same query after a remote deposit and never substitutes another version for a selection", async () => {
    lookup.mockResolvedValueOnce(page()).mockResolvedValueOnce(page(sample))
      .mockResolvedValueOnce(page({ ...sample, classification: "Grand cru", version: "v2" }))
    await show()
    await set(field, "nue")
    expect(host.querySelector(result)).toBeNull()
    await show([], true, "second")
    await act(async () => vi.advanceTimersByTimeAsync(150))
    await click(result)
    expect(host.textContent).toContain("Premier cru")
    await show([], true, "third")
    expect(host.textContent).not.toContain("Premier cru")
    await act(async () => vi.advanceTimersByTimeAsync(150))
    expect(host.textContent).not.toContain("Grand cru")
    expect(lookup).toHaveBeenCalledTimes(3)
    expect(host.querySelector<HTMLButtonElement>(submit)?.disabled).toBe(true)
    await set("input[name=privateLabel]", "My own label")
    await click(submit)
    expect(add).toHaveBeenCalledWith(expect.objectContaining({ wineCuvee: "My own label", selection: { deferred: true } }))
  })

  it("withholds a revoked selection without losing the quantity or treating the search prefix as a label", async () => {
    lookup.mockResolvedValueOnce(page(sample)).mockResolvedValueOnce(page())
    await show()
    await set(field, "Av")
    await click(result)
    await set("input[name=quantity]", "3")
    await show([], true, "revoked")
    await act(async () => vi.advanceTimersByTimeAsync(150))
    expect(host.textContent).not.toContain(sample.cuvee)
    expect(host.textContent).not.toContain(sample.producer)
    expect(host.querySelector<HTMLInputElement>("input[name=quantity]")?.value).toBe("3")
    expect(host.querySelector<HTMLInputElement>("input[name=privateLabel]")?.value).toBe("")
    expect(host.querySelector<HTMLButtonElement>(submit)?.disabled).toBe(true)
    await set("input[name=privateLabel]", "A wine from my label")
    await click(submit)
    expect(add).toHaveBeenCalledWith(expect.objectContaining({ quantity: 3, wineCuvee: "A wine from my label",
      wineColor: "other", wineAppellation: null, selection: { deferred: true } }))
  })

  it("keeps the previous location only while it belongs to the user, household and active selection", () => {
    lastAddLocation("u", "h", "loc2")
    expect(lastAddLocation("u", "another")).toBeNull()
    expect(lastAddLocation("other", "h")).toBeNull()
    const previous = lastAddLocation("u", "h")
    expect(defaultAddLocation(locations, "h", [], null, previous)).toBe("loc2")
    expect(defaultAddLocation(locations.slice(0, 1), "h", [], "loc2", previous)).toBe("loc1")
    expect(defaultAddLocation(locations, "another", [], null, previous)).toBe("")
  })
})
