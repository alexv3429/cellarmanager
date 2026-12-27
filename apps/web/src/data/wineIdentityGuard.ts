import type { WineCatalogEntry } from "./wineCatalog"

// A server token alone cannot establish that the user has seen the current
// locally replicated bottle. Require both the actual displayed fields and a
// separately refreshed session token before accepting an override action.
function normalized(value: unknown): unknown {
  if (value == null) return null
  if (Array.isArray(value)) return value.map(normalized)
  if (typeof value === "object") return Object.fromEntries(
    Object.entries(value).sort(([a], [b]) => a.localeCompare(b)).map(([k, v]) => [k, normalized(v)]),
  )
  return value
}

function grapes(value: unknown): unknown {
  if (typeof value !== "string") return normalized(value)
  try { return normalized(JSON.parse(value)) } catch { return value }
}

export function matchesDisplayedWine(wine: WineCatalogEntry | undefined, identity: unknown, editToken: string | undefined, sessionToken: string | undefined): boolean {
  if (!wine || !editToken || editToken !== sessionToken || !Array.isArray(identity) || identity.length !== 16) return false
  if ((wine.alcohol_percent != null && !Number.isFinite(Number(wine.alcohol_percent))) ||
      (identity[14] != null && !Number.isFinite(Number(identity[14])))) return false
  const local = [wine.producer, wine.cuvee, wine.vintage, wine.format_ml, wine.color, wine.sweetness_category,
    wine.appellation, wine.area, wine.classification, wine.wine_reference_type, wine.wine_reference_id, wine.country,
    wine.vineyard, grapes(wine.grape_composition), wine.alcohol_percent == null ? null : Number(wine.alcohol_percent), wine.merged_into_wine_id]
  const remote = [...identity]
  remote[13] = grapes(remote[13])
  remote[14] = remote[14] == null ? null : Number(remote[14])
  return JSON.stringify(normalized(local)) === JSON.stringify(normalized(remote))
}
