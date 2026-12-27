import type { ProjectedHolding } from "./inventoryProjection"
import type { InventoryBrowseLocation } from "./inventoryBrowsing"
import type { PairingSuggestion } from "./winePairing"

// SQL determines eligibility and rank across the complete selected stock.
// The live local view can only REMOVE positions from that decision. Never
// substitute another cellar or position for an out-of-date suggestion.
export function livePairings<T extends Pick<PairingSuggestion, "wineId" | "producer" | "cuvee" | "vintage" | "color" | "formatMl" | "appellation" | "area" | "locations">>(
  suggestions: T[],
  stock: ProjectedHolding[],
  locations: ReadonlyMap<string, InventoryBrowseLocation>,
  cellarIds: string[],
) {
  const available = new Map<string, Map<string, ProjectedHolding>>()
  for (const holding of stock) {
    if (holding.quantity < 1 || holding.authoritative_quantity < holding.quantity || holding.recheck_required) continue
    const positions = available.get(holding.wine_id) ?? new Map<string, ProjectedHolding>()
    positions.set(holding.location_id, holding)
    available.set(holding.wine_id, positions)
  }
  return suggestions.flatMap((suggestion) => {
    const current = available.get(suggestion.wineId)
    if (!current) return []
    const positions = suggestion.locations.flatMap((entry) => {
      if (!entry.locationId || !entry.cellarId || (cellarIds.length && !cellarIds.includes(entry.cellarId))) return []
      const location = locations.get(entry.locationId)
      const holding = current.get(entry.locationId)
      if (!location || location.cellar_id !== entry.cellarId || !holding ||
          (entry.revision !== undefined && entry.revision !== holding.revision) ||
          holding.color !== suggestion.color || holding.format_ml !== suggestion.formatMl || holding.vintage !== suggestion.vintage ||
          (holding.appellation ?? null) !== (suggestion.appellation ?? null) || (holding.area ?? null) !== (suggestion.area ?? null) ||
          holding.quantity > entry.quantity || holding.producer !== suggestion.producer ||
          holding.cuvee !== suggestion.cuvee) return []
      return [{ holding, place: `${location.cellar_name} / ${location.code}` }]
    })
    let elsewhere = 0
    if (cellarIds.length) for (const row of current.values()) {
      const location = locations.get(row.location_id)
      if (location && !cellarIds.includes(location.cellar_id)) elsewhere += row.quantity
    }
    return positions.length ? [{ suggestion, positions, elsewhere }] : []
  })
}
