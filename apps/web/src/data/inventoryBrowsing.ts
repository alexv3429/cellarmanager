import { ownedQuantity, type ProjectedHolding } from "./inventoryProjection"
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

export interface InventoryBrowseState extends Omit<InventoryBrowseFilters, "cellarIds"> {
  limit: number
}

export const initialBrowse: InventoryBrowseState = {
  color: "", search: "", locationId: null,
  order: "wine", ready: false, limit: inventoryPageSize,
}

export function groupStock(
  holdings: ProjectedHolding[],
  locations: ReadonlyMap<string, InventoryBrowseLocation>,
  filters: InventoryBrowseFilters,
  typeLabel: (row: ProjectedHolding) => string,
  isReady: (wineId: string) => boolean,
  language: string,
) {
  const groups = new Map<string, { wine: ProjectedHolding; positions: ProjectedHolding[]; quantity: number; available: number }>()
  const totals = new Map<string, number>()
  const collator = new Intl.Collator(language, { numeric: true, sensitivity: "base" })
  for (const row of holdings) {
    const owned = ownedQuantity(row)
    if (owned <= 0) continue
    totals.set(row.wine_id, (totals.get(row.wine_id) ?? 0) + owned)
    if (!matchesInventoryBrowseFilters(row, locations.get(row.location_id), filters, filters.search ? typeLabel(row) : undefined)) continue
    if (filters.ready && !isReady(row.wine_id)) continue
    const group = groups.get(row.wine_id) ?? { wine: row, positions: [], quantity: 0, available: 0 }
    group.positions.push(row)
    group.quantity += owned
    if (!row.recheck_required) group.available += row.quantity
    groups.set(row.wine_id, group)
  }

  const comparePlace = (a: ProjectedHolding, b: ProjectedHolding) =>
    collator.compare(locations.get(a.location_id)?.cellar_name ?? "", locations.get(b.location_id)?.cellar_name ?? "") ||
    collator.compare(a.location_code, b.location_code)
  const result = Array.from(groups.values(), (group) => ({
    ...group, positions: group.positions.sort(comparePlace),
    elsewhere: (totals.get(group.wine.wine_id) ?? 0) - group.quantity,
  })).filter(group => !filters.ready || group.available > 0)
  if (filters.order === "vintage") result.sort((a, b) => (a.wine.vintage ?? Infinity) - (b.wine.vintage ?? Infinity))
  if (filters.order === "quantity") result.sort((a, b) => b.quantity - a.quantity)
  if (filters.order === "location") result.sort((a, b) => comparePlace(a.positions[0], b.positions[0]))
  return result
}
