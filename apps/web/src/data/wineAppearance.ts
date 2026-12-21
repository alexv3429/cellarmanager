import { normalizeSearchText } from "./searchFilters"

type Tint = "red" | "white" | "rose" | "orange"
type Sweetness = "bone-dry" | "dry" | "off-dry" | "medium-sweet" | "sweet" | "liquoreux"
type Method = "fortified" | "mutage"

export interface WineTraits {
  non_vintage?: boolean
  vintage?: number | null
  color?: Tint | null
  sparkling?: boolean | null
  sweetness?: Sweetness | null
  fortification?: "none" | "fortified" | "muted" | null
  sources?: Record<string, { scope?: "household"; claim_id?: string; sources?: { title: string; url: string }[] }>
}

export interface WineAppearance {
  tint?: Tint
  sparkling?: boolean
  sweetness?: Sweetness
  method?: Method
  other?: string
}

// Historical imports can contain an explicit type instead of a colour.
// Match the entire field. Do not look for keywords in names or tasting notes.
const types = new Map<string, WineAppearance>([
  ["red", { tint: "red" }], ["rouge", { tint: "red" }],
  ["white", { tint: "white" }], ["blanc", { tint: "white" }],
  ["rose", { tint: "rose" }], ["orange", { tint: "orange" }],
  ["sparkling", { sparkling: true }], ["effervescent", { sparkling: true }],
  ["mousseux", { sparkling: true }],
  ["fortified", { method: "fortified" }], ["fortifie", { method: "fortified" }],
  ["vin fortifie", { method: "fortified" }],
  ["mute", { method: "mutage" }], ["vin mute", { method: "mutage" }],
  ["demi-sec", { sweetness: "off-dry" }], ["off-dry", { sweetness: "off-dry" }],
  ["moelleux", { sweetness: "medium-sweet" }], ["medium-sweet", { sweetness: "medium-sweet" }],
  ["doux", { sweetness: "sweet" }], ["sweet", { sweetness: "sweet" }],
  ["liquoreux", { sweetness: "liquoreux" }],
])
// Some imports give two explicit descriptors in the type field. Only a
// complete pair from this vocabulary is accepted, in either order.
const descriptors = [...types]
for (const [label, { tint }] of descriptors) {
  if (!tint) continue
  for (const [style, feature] of descriptors) {
    if (feature.tint) continue
    types.set(label + " " + style, { tint, ...feature })
    types.set(style + " " + label, { tint, ...feature })
  }
}

const levels: Record<Sweetness, string> = {
  "bone-dry": "Bone-dry", dry: "Dry", "off-dry": "Off-dry",
  "medium-sweet": "Medium-sweet", sweet: "Sweet", liquoreux: "Lusciously sweet",
}

function localAppearance(wine: { color?: string | null; sweetness_category?: string | null }): WineAppearance {
  const raw = wine.color?.trim() ?? ""
  const key = normalizeSearchText(raw)
  const type = types.get(key) ?? { other: key === "other" ? "Other" : raw || "Unspecified type" }
  const category = wine.sweetness_category
  if (!category || !Object.hasOwn(levels, category)) return type
  if (type.sweetness === "liquoreux" && category === "sweet") return type
  // Conflicting precise statements cannot justify a droplet. Preserve
  // the imported wording and avoid presenting the conflict as settled.
  if (type.sweetness && type.sweetness !== category) return { other: raw }
  return { ...type, sweetness: category as Sweetness }
}

export function wineAppearance(wine: { color?: string | null; sweetness_category?: string | null }, traits?: WineTraits): WineAppearance {
  const local = localAppearance(wine)
  if (!traits) return local
  const method = traits.fortification === "muted" ? "mutage" :
    traits.fortification === "fortified" ? "fortified" : undefined
  const tint = local.tint ?? traits.color ?? undefined
  const sparkling = local.sparkling ?? traits.sparkling ?? undefined
  const sweetness = local.sweetness === "sweet" && traits.sweetness === "liquoreux"
    ? traits.sweetness : local.sweetness ?? traits.sweetness ?? undefined
  return {
    tint, sparkling, sweetness, method: method ?? local.method,
    other: tint || sparkling || sweetness || method ? undefined : local.other,
  }
}

export function appearanceLabel(type: WineAppearance, t: (key: string) => string) {
  const labels = [
    type.tint && t(type.tint),
    type.sparkling && t("sparkling"),
    type.other === "Unspecified type" || type.other === "Other" ? t(type.other) : type.other,
    type.sweetness && t(levels[type.sweetness]),
    type.method && t(type.method === "mutage" ? "Mutage" : "Fortified wine"),
  ]
  return labels.filter(Boolean).join(" · ")
}
