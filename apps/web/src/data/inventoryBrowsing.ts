import { matchesSearch } from "./searchFilters"
import { formatWineVolume } from "./wineCatalog"

export interface InventoryBrowseHolding {
  appellation: string | null
  area: string | null
  color: string
  cuvee: string
  format_ml: number
  location_code: string
  location_id: string
  producer: string
  vintage: number | null
}

export interface InventoryBrowseLocation {
  cellar_id: string
  cellar_name: string
  code: string
  id: string
}

export interface InventoryBrowseFilters {
  cellarIds: string[]
  color: string
  order: "wine" | "location" | "vintage" | "quantity"
  ready: boolean
  locationId: string | null
  search: string
}

export function matchesInventoryBrowseFilters(
  holding: InventoryBrowseHolding,
  location: InventoryBrowseLocation | undefined,
  filters: Pick<InventoryBrowseFilters, "cellarIds" | "search" | "locationId"> & { color?: string },
  colorLabel?: string,
): boolean {
  if (
    filters.cellarIds.length > 0 &&
    (!location || !filters.cellarIds.includes(location.cellar_id))
  ) {
    return false
  }

  if (
    filters.locationId !== null &&
    holding.location_id !== filters.locationId
  ) {
    return false
  }

  if (filters.color && holding.color !== filters.color) return false

  return matchesSearch(
    [
      holding.producer,
      holding.cuvee,
      holding.vintage ?? "NV",
      holding.color,
      colorLabel,
      holding.appellation,
      holding.area,
      formatWineVolume(holding.format_ml),
      holding.format_ml,
      holding.location_code,
      location?.cellar_name,
    ],
    filters.search,
  )
}

export const inventoryPageSize = 40

export interface InventoryBrowseState extends InventoryBrowseFilters {
  limit: number
}

export const initialBrowse: InventoryBrowseState = {
  cellarIds: [], color: "", search: "", locationId: null,
  order: "wine", ready: false, limit: inventoryPageSize,
}

export interface InventoryReturn {
  browse: InventoryBrowseState
  holdingId: string
}
