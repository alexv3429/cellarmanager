import { describe, expect, it } from "vitest"

import {
  groupStock, initialBrowse, matchesInventoryBrowseFilters,
  type InventoryBrowseHolding,
  type InventoryBrowseLocation,
} from "./inventoryBrowsing"

const holding: InventoryBrowseHolding = {
  appellation: "Saint-Émilion Grand Cru",
  area: "Bordeaux",
  color: "red",
  cuvee: "Cuvée Héritage",
  format_ml: 750,
  location_code: "A12",
  location_id: "location-1",
  producer: "Domaine Test",
  vintage: 2020,
}

const location: InventoryBrowseLocation = {
  cellar_id: "cellar-1",
  cellar_name: "Main Cellar",
  code: "A12",
  id: "location-1",
}

describe("inventory browsing", () => {
  it("keeps last confirmed quantities visible but excludes unverified bottles from availability", () => {
    const row = { ...holding, household_id: "family", wine_id: "one", id: "waiting", quantity: 2,
      revision: 3, authoritative_quantity: 2, pending_delta: 0, pending_operation_count: 0, recheck_required: true }
    const groups = (ready: boolean) => groupStock([row], new Map([[location.id, location]]),
      { ...initialBrowse, cellarIds: [], ready }, () => "", () => true, "en")
    expect(groups(false)).toMatchObject([{ quantity: 2, available: 0 }])
    expect(groups(true)).toEqual([])
  })

  it("counts unavailable stock at its origin and keeps peak suggestions within scope", () => {
    const row = { ...holding, household_id: "family", wine_id: "one", id: "in-use",
      cuvee: "Stone River", producer: "Greengate", vintage: null, format_ml: 375, quantity: 0,
      revision: 3, authoritative_quantity: 0, pending_delta: 0, pending_operation_count: 0,
      physical_quantity: 1, held_quantity: 1, away_quantity: 1, transit_quantity: 1, owned_quantity: 3 }
    const other = { ...location, id: "other-rack", cellar_id: "other-cellar", cellar_name: "Other cellar" }
    const second = { ...row, location_id: other.id, id: "free", quantity: 2, physical_quantity: 2,
      held_quantity: 0, away_quantity: 0, transit_quantity: 0, owned_quantity: 2 }
    const places = new Map([location, other].map(place => [place.id, place]))
    const groups = (cellarIds: string[], ready = false) => groupStock([row, second], places,
      { ...initialBrowse, cellarIds, ready }, () => "", () => true, "en")
    expect(groups([location.cellar_id])).toMatchObject([{ quantity: 3, available: 0, elsewhere: 2 }])
    expect(groups([location.cellar_id], true)).toEqual([])
    expect(groups([])).toMatchObject([{ quantity: 5, available: 2, elsewhere: 0 }])
  })

  it("matches a cellar without requiring one exact location", () => {
    expect(
      matchesInventoryBrowseFilters(holding, location, {
        cellarIds: ["cellar-1"],
        locationId: null,
        search: "",
      }),
    ).toBe(true)

    expect(
      matchesInventoryBrowseFilters(holding, location, {
        cellarIds: ["cellar-2"],
        locationId: null,
        search: "",
      }),
    ).toBe(false)
  })

  it("matches one exact location inside a cellar", () => {
    expect(
      matchesInventoryBrowseFilters(holding, location, {
        cellarIds: ["cellar-1"],
        locationId: "location-1",
        search: "heritage a12",
      }),
    ).toBe(true)

    expect(
      matchesInventoryBrowseFilters(holding, location, {
        cellarIds: ["cellar-1"],
        locationId: "location-2",
        search: "",
      }),
    ).toBe(false)
  })

  it("searches wine, format, and cellar fields accent-insensitively", () => {
    expect(
      matchesInventoryBrowseFilters(holding, location, {
        cellarIds: [],
        locationId: null,
        search: "saint emilion 75 cl main",
      }),
    ).toBe(true)
  })

  it("matches the localized color and any selected cellar while respecting explicit color filters", () => {
    const filters = { cellarIds: ["cellar-2", "cellar-1"], locationId: null, search: "rouge heritage" }
    expect(matchesInventoryBrowseFilters(holding, location, filters, "rouge")).toBe(true)
    expect(matchesInventoryBrowseFilters(holding, location, { ...filters, color: "white" }, "rouge")).toBe(false)
  })

  it("does not match a cellar filter when location data is missing", () => {
    expect(
      matchesInventoryBrowseFilters(holding, undefined, {
        cellarIds: ["cellar-1"],
        locationId: null,
        search: "",
      }),
    ).toBe(false)
  })
})
