import type { Movement } from "./inventoryProjection"
import type { WineCatalogEntry } from "./wineCatalog"

export type CountIdentity = NonNullable<Movement["reviewed_identity"]>

// Keep this tuple in the same order as private.apply_bottle_transition.
// The rack revision alone cannot identify a wine at a never-used position.
export function countIdentity(wine: WineCatalogEntry): CountIdentity {
  return [wine.producer, wine.cuvee, wine.vintage, wine.color, wine.format_ml, wine.appellation, wine.area]
}

export function matchesCountIdentity(wine: WineCatalogEntry, identity?: CountIdentity) {
  const current = countIdentity(wine)
  return Array.isArray(identity) && identity.length === current.length &&
    current.every((value, index) => value === identity[index])
}
