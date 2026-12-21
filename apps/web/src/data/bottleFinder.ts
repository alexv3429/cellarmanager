import type { LibraryWine } from "./libraryDirectory"
import { bottleLabelKey, compatibleGeography, type WineCatalogEntry } from "./wineCatalog"

type Location = { id: string; household_id: string; cellar_id: string }

export function lastAddLocation(userId: string, householdId: string, locationId?: string) {
  // A hint only. The list of currently accessible locations remains authoritative.
  const key = ["cellarmanager", "last-add", userId, householdId].join(":")
  try {
    if (locationId) localStorage.setItem(key, locationId)
    return localStorage.getItem(key)
  } catch {
    return null
  }
}

export function defaultAddLocation(locations: Location[], householdId: string, cellars: string[],
  explicit: string | null, previous: string | null): string {
  const available = locations.filter(row => row.household_id === householdId)
  const filtered = available.filter(row => !cellars.length || cellars.includes(row.cellar_id))
  return available.find(row => row.id === explicit)?.id ??
    filtered.find(row => row.id === previous)?.id ?? filtered[0]?.id ?? available[0]?.id ?? ""
}

export type ProductChoice = { kind: "product"; wine: LibraryWine; variants: LibraryWine[]; aliases: WineCatalogEntry[] }
export type BottleChoice = ProductChoice | { kind: "private"; wine: WineCatalogEntry }

export function bottleIndex(wines: WineCatalogEntry[], householdId: string) {
  return wines.filter(wine => wine.household_id === householdId && !wine.merged_into_wine_id)
    .map(wine => ({ wine, key: bottleLabelKey([wine.producer, wine.cuvee, wine.appellation,
      wine.area, wine.classification, wine.vintage, wine.color].join(" ")) }))
}

export function bottleChoices(index: ReturnType<typeof bottleIndex>, query: string, items: LibraryWine[]) {
  const words = bottleLabelKey(query).split(" ")
  const products = new Map<string, ProductChoice>()
  for (const wine of items) {
    const found = products.get(wine.product_id)
    if (found) {
      found.variants.push(wine)
      if (found.wine.status === "not_produced") found.wine = wine
    } else products.set(wine.product_id, { kind: "product", wine, variants: [wine], aliases: [] })
  }
  const personal: BottleChoice[] = []
  for (const { wine, key } of index) {
    const linked = wine.wine_reference_type === "product" && products.get(wine.wine_reference_id ?? "")
    if (linked && linked.variants.some(variant => compatibleEdition(wine, variant))) {
      linked.aliases.push(wine)
    } else if (words.every(word => key.includes(word))) {
      personal.push({ kind: "private", wine })
    }
  }
  // Keep the shared results in reach even with thousands of personal labels.
  return [...personal.slice(0, 3), ...products.values(), ...personal.slice(3)]
}

export function compatibleEdition(wine: WineCatalogEntry, edition: LibraryWine) {
  return (edition.status === "unknown" || edition.vintage === wine.vintage) &&
    (edition.format_ml === null || edition.format_ml === wine.format_ml) &&
    edition.status !== "not_produced" && (!edition.color || edition.color === wine.color) &&
    compatibleGeography(wine, edition)
}

export function singleValue<T>(values: T[]): T | null {
  return values.length && values.every(value => value === values[0]) ? values[0] : null
}

// Scope first, then ask for a colour only if it still distinguishes candidates.
// Never infer a generic profile by stripping a few attributes from an edition.
export function bottleVariant(editions: LibraryWine[], formatMl: number, picked: string) {
  const scoped = editions.filter(row => row.format_ml === null || row.format_ml === formatMl)
  const undocumented = editions.length > 0 && !scoped.length
  const eligible = undocumented ? editions.flatMap(row => row.base && !row.format_constraint_ml ? [{
    ...row, ...row.base, format_ml: null, classification: row.base.classification ?? null,
    color: row.base.color ?? null, traits: row.base.traits ?? {},
  }] : []) : scoped
  const colors = [...new Set(eligible.map(row => row.color)
    .filter((value): value is string => !!value && value !== "other"))].sort()
  const color = colors.length === 1 ? colors[0] : colors.includes(picked) ? picked : null
  const candidates = eligible.filter(row => !row.color || row.color === "other" || row.color === color)
  const exact = candidates.filter(row => row.format_ml === formatMl)
  const applicable = exact.length ? exact : candidates
  const colored = applicable.filter(row => row.color && row.color === color)
  const best = colored.length ? colored : applicable
  // Equal priority conflicts must not be decided by the order of the response.
  const edition = singleValue(best.map(row => JSON.stringify([row.producer, row.cuvee, row.appellation,
    row.area, row.status, row.classification, row.color, row.traits]))) ? best[0] : undefined
  return { edition, colors, color, undocumented, nonProduced: eligible.some(row => row.status === "not_produced") }
}
