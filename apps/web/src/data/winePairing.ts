import type { OfflineDishLabel } from './offlineDishLease'
import { parseMaturityOverview, type MaturityOverviewItem } from "./wineMaturity"

export const PAIRING_ATTRIBUTE_KEYS = [
  "intensity",
  "fat",
  "acidity",
  "sweetness",
  "salt",
  "umami",
  "spice",
  "protein",
  "fish",
] as const

export type PairingAttributeKey =
  (typeof PAIRING_ATTRIBUTE_KEYS)[number]

export interface PairingAttributes {
  acidity: number
  fat: number
  fish: number
  intensity: number
  protein: number
  salt: number
  spice: number
  sweetness: number
  umami: number
}

export type PairingStyle =
  | "fresh"
  | "light"
  | "rich"
  | "savory"
  | "mature"

export type PairingVerdict =
  | "useful"
  | "questionable"
  | "wrong"

export type PairingStatus =
  | "suggestions"
  | "preparing"
  | "not-assessed"
  | "no-suitable-wine"

export interface PairingPreference {
  preferredColors: string[]
  preferredStyle: PairingStyle | null
  updatedAt: string
}

export interface PairingDishProfile {
  offlineAllowed?: boolean
  attributes: PairingAttributes
  confidence: number
  description: string
  key: string
  name: string
  preference: PairingPreference | null
}

export interface DishReference {
  hasEditorial: boolean
  hasReference?: boolean
  redirectIds?: string[]
  id: string
  names: Record<string, string>
  aliases: Array<{ language: string; text: string }>
  sourceNames: Array<{ language: string; text: string }>
  profile: PairingDishProfile | null
}

export interface WineDishReference {
  offlineLabels: OfflineDishLabel[]
  wineIdentity?: unknown
  wineEditToken?: string
  id: string | null
  names: Record<string, string>
  sourceNames: Array<{ language: string; text: string }>
  profileKey: string | null
  pairing: StructuredPairingEvidence
}

export interface PairingLocation {
  revision?: number
  locationId?: string
  cellarId?: string
  cellar: string
  location: string
  quantity: number
}

export interface StructuredPairingEvidence {
  polarity: "positive" | "avoid" | "conflict" | "unresolved"
  evidence: Array<{ strength: string; reason: string; sources: string[]; language?: string; scope?: {
    kind: string; subject: string; wineColor: string | null; formatMl: number | null; firstVintage: number | null; lastVintage: number | null
  } }>
}

export interface PairingSuggestion {
  offlineAllowed?: boolean
  appellation: string | null
  area: string | null
  cautions: string[]
  color: string
  confidenceLabel: string
  cuvee: string
  feedbackVerdict: PairingVerdict | null
  formatMl: number
  locations: PairingLocation[]
  maturityState: string | null
  maturity?: MaturityOverviewItem
  quantityElsewhere?: number
  producer: string
  projectionId: string
  quantity: number
  reasons: string[]
  scoreLabel: string
  vintage: number | null
  wineId: string
  structuredPairing?: StructuredPairingEvidence
  editorialPairing?: Array<{ text: string; language: string | null; scope: string; published: boolean; sources: string[] }>
  libraryStructure?: { scope: string; published: boolean; sourceProfiles: string[]; conflictingFields: string[] } | null
}

export interface PairingRejectedCandidate {
  structuredPairing?: StructuredPairingEvidence
  maturity?: MaturityOverviewItem
  cautions: string[]
  color: string
  cuvee: string
  producer: string
  reasons: string[]
  scoreLabel: string
  vintage: number | null
  wineId: string
}

export interface PairingOriginDecision {
  wineId: string
  suitable: boolean
  rank: number | null
  maturity: MaturityOverviewItem
}

export interface PairingResult {
  originDecision?: PairingOriginDecision | null
  originGeneration?: string
  assessedCandidates: number
  bestRejected: PairingRejectedCandidate | null
  dish: {
    attributes: PairingAttributes
    key: string
    name: string
  }
  preferredColors: string[]
  preferredStyle: PairingStyle | null
  status: PairingStatus
  stockWines: number
  suggestions: PairingSuggestion[]
  unavailableProfiles: number
}

interface RpcClient {
  rpc: (
    functionName: string,
    parameters: Record<string, unknown>,
  ) => PromiseLike<{
    data: unknown
    error: { message: string } | null
  }>
}

const FUTURE_JWT_RETRY_DELAYS_MS = [750, 1500]

function isFutureJwtTimingError(message: string): boolean {
  return /jwt issued at future/i.test(message)
}

function wait(milliseconds: number): Promise<void> {
  return new Promise((resolve) => {
    globalThis.setTimeout(resolve, milliseconds)
  })
}

async function defaultClient(): Promise<RpcClient> {
  const { supabase } = await import("./supabase")
  return supabase
}

function record(
  value: unknown,
  field: string,
): Record<string, unknown> {
  if (
    typeof value !== "object" ||
    value === null ||
    Array.isArray(value)
  ) {
    throw new Error(`Invalid pairing response: ${field}`)
  }

  return value as Record<string, unknown>
}

function text(value: unknown, field: string): string {
  if (typeof value !== "string" || value.length === 0) {
    throw new Error(`Invalid pairing response: ${field}`)
  }

  return value
}

function optionalText(
  value: unknown,
  field: string,
): string | null {
  return value === null ? null : text(value, field)
}

function number(value: unknown, field: string): number {
  if (typeof value !== "number" || !Number.isFinite(value)) {
    throw new Error(`Invalid pairing response: ${field}`)
  }

  return value
}

function integer(value: unknown, field: string): number {
  const parsed = number(value, field)

  if (!Number.isInteger(parsed)) {
    throw new Error(`Invalid pairing response: ${field}`)
  }

  return parsed
}

function optionalInteger(
  value: unknown,
  field: string,
): number | null {
  return value === null ? null : integer(value, field)
}

function stringArray(value: unknown, field: string): string[] {
  if (!Array.isArray(value)) {
    throw new Error(`Invalid pairing response: ${field}`)
  }

  return value.map((item) => text(item, field))
}

function style(value: unknown): PairingStyle {
  if (
    value !== "fresh" &&
    value !== "light" &&
    value !== "rich" &&
    value !== "savory" &&
    value !== "mature"
  ) {
    throw new Error("Invalid pairing response: preferred style")
  }

  return value
}

function optionalStyle(value: unknown): PairingStyle | null {
  return value === null ? null : style(value)
}

function verdict(value: unknown): PairingVerdict {
  if (
    value !== "useful" &&
    value !== "questionable" &&
    value !== "wrong"
  ) {
    throw new Error("Invalid pairing response: verdict")
  }

  return value
}

function optionalVerdict(
  value: unknown,
): PairingVerdict | null {
  return value === null ? null : verdict(value)
}

function status(value: unknown): PairingStatus {
  if (
    value !== "suggestions" &&
    value !== "preparing" &&
    value !== "not-assessed" &&
    value !== "no-suitable-wine"
  ) {
    throw new Error("Invalid pairing response: status")
  }

  return value
}

function attributes(value: unknown): PairingAttributes {
  const item = record(value, "dish attributes")
  const parsed = Object.fromEntries(
    PAIRING_ATTRIBUTE_KEYS.map((key) => {
      const parsedValue = number(item[key], `dish ${key}`)
      if (parsedValue < 0 || parsedValue > 5) {
        throw new Error(
          `Invalid pairing response: dish ${key}`,
        )
      }
      return [key, parsedValue]
    }),
  )

  return parsed as unknown as PairingAttributes
}

function parsePreference(
  value: unknown,
): PairingPreference | null {
  if (value === null) {
    return null
  }

  const item = record(value, "preference")
  return {
    preferredColors: stringArray(
      item.preferred_colors,
      "preferred colors",
    ),
    preferredStyle: optionalStyle(item.preferred_style),
    updatedAt: text(item.updated_at, "preference time"),
  }
}

export function parsePairingDishProfiles(
  value: unknown,
): PairingDishProfile[] {
  if (!Array.isArray(value)) {
    throw new Error("Invalid pairing dish response")
  }

  return value.map((rawDish) => {
    const dish = record(rawDish, "dish")

    return {
      attributes: attributes(dish.attributes),
      offlineAllowed: dish.offline_allowed === true,
      confidence: number(dish.confidence, "dish confidence"),
      description: text(dish.description, "dish description"),
      key: text(dish.key, "dish key"),
      name: text(dish.name, "dish name"),
      preference: parsePreference(dish.preference),
    }
  })
}

function parseLocation(value: unknown): PairingLocation {
  const item = record(value, "location")
  return {
    revision: item.revision === undefined ? undefined : integer(item.revision, "revision"),
    locationId: item.location_id === undefined ? undefined : text(item.location_id, "location id"),
    cellarId: item.cellar_id === undefined ? undefined : text(item.cellar_id, "cellar id"),
    cellar: text(item.cellar, "cellar"),
    location: text(item.location, "location"),
    quantity: integer(item.quantity, "location quantity"),
  }
}

function parseStructuredPairing(value: unknown): StructuredPairingEvidence | undefined {
  if (value == null) return undefined
  const item = record(value, "structured pairing")
  if (item.polarity !== "positive" && item.polarity !== "avoid" && item.polarity !== "conflict" && item.polarity !== "unresolved") {
    throw new Error("Invalid pairing response: editorial polarity")
  }
  if (!Array.isArray(item.evidence)) throw new Error("Invalid pairing response: editorial evidence")
  return { polarity: item.polarity, evidence: item.evidence.map((entry) => {
    const source = record(entry, "editorial evidence")
    if (!Array.isArray(source.sources)) throw new Error("Invalid pairing response: editorial sources")
    const scope = source.scope == null ? undefined : record(source.scope, "editorial scope")
    return { strength: text(source.strength, "editorial strength"), reason: text(source.reason, "editorial reason"),
      ...(typeof source.language === "string" && source.language ? { language: source.language } : {}),
      ...(scope ? { scope: { kind: text(scope.kind, "scope kind"), subject: text(scope.subject, "scope subject"), wineColor: optionalText(scope.wine_color, "scope color"),
        formatMl: optionalInteger(scope.format_ml, "scope format"), firstVintage: optionalInteger(scope.first_vintage, "scope first vintage"),
        lastVintage: optionalInteger(scope.last_vintage, "scope last vintage") } } : {}),
      sources: source.sources.flatMap((entry) => {
        const pointer = record(entry, "editorial source")
        const name = pointer.name ?? pointer.title
        return typeof name === "string" && name ? [name] : []
      }) }
  }) }
}

function parseSuggestion(value: unknown): PairingSuggestion {
  const item = record(value, "suggestion")
  if (!Array.isArray(item.locations)) {
    throw new Error("Invalid pairing response: locations")
  }
  const maturity = item.maturity == null ? undefined : parseMaturityOverview([item.maturity])[0]
  // An explicit variant may supply the missing year. Keep the original label
  // unchanged for the live comparison against the household's stock.
  const vintage = item.vintage ?? (item.characteristics == null ? null : record(item.characteristics, "characteristics").vintage)
  if (item.maturity_version !== maturity?.decisionVersion ||
    maturity?.windowOpinions?.some((opinion) => opinion.vintage !== vintage || opinion.formatMl !== item.format_ml)) {
    throw new Error("Invalid pairing response: mismatched maturity decision")
  }

  return {
    offlineAllowed: item.offline_allowed === true,
    appellation: optionalText(item.appellation, "appellation"),
    area: optionalText(item.area, "area"),
    cautions: stringArray(item.cautions, "cautions"),
    color: text(item.color, "color"),
    confidenceLabel: text(
      item.confidence_label,
      "confidence label",
    ),
    cuvee: text(item.cuvee, "cuvee"),
    feedbackVerdict: optionalVerdict(item.feedback_verdict),
    formatMl: integer(item.format_ml, "format"),
    locations: item.locations.map(parseLocation),
    maturity,
    quantityElsewhere: item.quantity_elsewhere === undefined ? undefined : integer(item.quantity_elsewhere, "quantity elsewhere"),
    maturityState: optionalText(item.maturity_state, "maturity state"),
    producer: text(item.producer, "producer"),
    projectionId: text(item.projection_id, "projection id"),
    quantity: integer(item.quantity, "quantity"),
    reasons: stringArray(item.reasons, "reasons"),
    scoreLabel: text(item.score_label, "score label"),
    vintage: optionalInteger(item.vintage, "vintage"),
    wineId: text(item.wine_id, "wine id"),
    structuredPairing: parseStructuredPairing(item.structured_pairing),
    editorialPairing: Array.isArray(item.editorial_pairing) ? item.editorial_pairing.map((value) => {
      const advice = record(value, "editorial pairing advice")
      return { text: text(advice.text, "editorial pairing text"),
        language: optionalText(advice.language, "editorial pairing language"),
        scope: text(advice.scope, "editorial pairing scope"), published: advice.status === "published",
        sources: Array.isArray(advice.sources) ? advice.sources.map((value) => text(record(value, "editorial source").name, "editorial source name")) : [] }
    }) : [],
    libraryStructure: item.library_structure == null ? null : (() => {
      const structure = record(item.library_structure, "library pairing structure")
      return { scope: text(structure.scope, "library pairing scope"), published: structure.status === "published",
        sourceProfiles: Array.isArray(structure.source_profiles) ? stringArray(structure.source_profiles, "library profile sources") : [],
        conflictingFields: Array.isArray(structure.conflicting_fields) ? stringArray(structure.conflicting_fields, "conflicting traits") : [] }
    })(),
  }
}

function parseRejected(
  value: unknown,
): PairingRejectedCandidate | null {
  if (value === null) {
    return null
  }

  const item = record(value, "best rejected")
  return {
    maturity: item.maturity == null ? undefined : parseMaturityOverview([item.maturity])[0],
    structuredPairing: parseStructuredPairing(item.structured_pairing),
    cautions: stringArray(item.cautions, "rejected cautions"),
    color: text(item.color, "rejected color"),
    cuvee: text(item.cuvee, "rejected cuvee"),
    producer: text(item.producer, "rejected producer"),
    reasons: stringArray(item.reasons, "rejected reasons"),
    scoreLabel: text(item.score_label, "rejected score label"),
    vintage: optionalInteger(item.vintage, "rejected vintage"),
    wineId: text(item.wine_id, "rejected wine id"),
  }
}

export function parsePairingResult(value: unknown): PairingResult {
  const item = record(value, "result")
  const dish = record(item.dish, "result dish")
  if (!Array.isArray(item.suggestions)) {
    throw new Error("Invalid pairing response: suggestions")
  }

  return {
    assessedCandidates: integer(
      item.assessed_candidates,
      "assessed candidates",
    ),
    bestRejected: parseRejected(item.best_rejected),
    dish: {
      attributes: attributes(dish.attributes),
      key: text(dish.key, "result dish key"),
      name: text(dish.name, "result dish name"),
    },
    preferredColors: stringArray(
      item.preferred_colors,
      "result preferred colors",
    ),
    preferredStyle: optionalStyle(item.preferred_style),
    status: status(item.status),
    stockWines: integer(item.stock_wines, "stock wines"),
    suggestions: item.suggestions.map(parseSuggestion),
    unavailableProfiles: integer(
      item.unavailable_profiles,
      "unavailable profiles",
    ),
  }
}

async function rpcResult(
  functionName: string,
  parameters: Record<string, unknown>,
  rpcClient?: RpcClient,
): Promise<unknown> {
  const client = rpcClient ?? (await defaultClient())

  for (
    let attempt = 0;
    attempt <= FUTURE_JWT_RETRY_DELAYS_MS.length;
    attempt += 1
  ) {
    const { data, error } = await client.rpc(
      functionName,
      parameters,
    )

    if (!error) {
      return data
    }

    const retryDelay = FUTURE_JWT_RETRY_DELAYS_MS[attempt]
    if (
      retryDelay === undefined ||
      !isFutureJwtTimingError(error.message)
    ) {
      throw new Error(error.message, { cause: error })
    }

    await wait(retryDelay)
  }

  throw new Error("Unable to complete pairing request")
}

export async function getPairingDishProfiles(
  householdId: string,
  rpcClient?: RpcClient,
): Promise<PairingDishProfile[]> {
  return parsePairingDishProfiles(
    await rpcResult(
      "get_pairing_dish_profiles",
      { p_household_id: householdId },
      rpcClient,
    ),
  )
}

function dishNames(value: unknown): Record<string, string> {
  const names = record(value, "dish names")
  return Object.fromEntries(Object.entries(names).filter((entry): entry is [string, string] => typeof entry[1] === "string" && Boolean(entry[1])))
}

function localizedLabels(value: unknown): Array<{ language: string; text: string }> {
  if (!Array.isArray(value)) throw new Error("Invalid pairing response: dish labels")
  return value.map((entry) => {
    const label = record(entry, "dish label")
    return { language: text(label.language, "label language"), text: text(label.text, "label text") }
  })
}

export async function getDishReferences(householdId: string, rpcClient?: RpcClient): Promise<DishReference[]> {
  const value = await rpcResult("get_pairing_dish_references", { p_household_id: householdId }, rpcClient)
  if (!Array.isArray(value)) throw new Error("Invalid pairing response: dish references")
  return value.map((entry) => {
    const item = record(entry, "dish reference")
    if (typeof item.has_editorial !== "boolean") throw new Error("Invalid pairing response: dish editorial availability")
    if (item.has_reference != null && typeof item.has_reference !== "boolean") throw new Error("Invalid pairing response: shared reference availability")
    if (item.redirect_ids != null && !Array.isArray(item.redirect_ids)) throw new Error("Invalid pairing response: dish redirects")
    return { hasEditorial: item.has_editorial, hasReference: item.has_reference === true,
      redirectIds: (item.redirect_ids ?? []).map((value: unknown) => text(value, "dish redirect")), id: text(item.id, "dish id"), names: dishNames(item.names), aliases: localizedLabels(item.aliases),
      sourceNames: localizedLabels(item.source_names), profile: item.profile == null ? null : parsePairingDishProfiles([item.profile])[0] }
  })
}

export async function getWineDishReferences(wineId: string, rpcClient?: RpcClient): Promise<WineDishReference[]> {
  const value = await rpcResult("get_wine_dish_references", { p_wine: wineId }, rpcClient)
  if (!Array.isArray(value)) throw new Error("Invalid pairing response: wine dish references")
  return value.map((entry) => {
    const item = record(entry, "wine dish reference")
    const pairing = parseStructuredPairing(item)
    if (!pairing) throw new Error("Invalid pairing response: wine dish evidence")
    const offlineLabels: OfflineDishLabel[] = []
    if (Array.isArray(item.offline_labels)) for (const raw of item.offline_labels) {
      try {
        const licensed = record(raw, "offline label")
        offlineLabels.push({ text: text(licensed.text, "offline label text"), language: text(licensed.language, "offline label language"),
          userId: text(licensed.user_id, "offline label user"), householdId: text(licensed.household_id, "offline label household"),
          wineId: text(licensed.wine_id, "offline label wine"), wineIdentity: licensed.wine_identity,
          wineEditToken: text(licensed.wine_edit_token, "offline label token"), serverTime: text(licensed.server_time, "offline label server time"),
          expiresAt: text(licensed.expires_at, "offline label expiry") })
      } catch { /* An invalid entitlement never authorizes offline display. */ }
    }
    return { id: item.id == null ? null : text(item.id, "dish id"), names: dishNames(item.names), offlineLabels,
      wineIdentity: item.wine_identity, wineEditToken: item.wine_edit_token == null ? undefined : text(item.wine_edit_token, "wine edit token"),
      sourceNames: localizedLabels(item.source_names), profileKey: item.profile_key == null ? null : text(item.profile_key, "dish profile"), pairing }
  })
}

export interface UnscoredDishSuggestion {
  color: string
  appellation: string | null
  area: string | null
  wineId: string
  producer: string
  cuvee: string
  vintage: number | null
  formatMl: number
  quantity: number
  quantityElsewhere: number
  locations: PairingLocation[]
  maturity?: MaturityOverviewItem
  evidence: StructuredPairingEvidence["evidence"]
}

export interface UnscoredDishResult {
  generation: string
  suggestions: UnscoredDishSuggestion[]
  warnings: Array<{ wineId: string; producer: string; cuvee: string; pairing: StructuredPairingEvidence; maturity?: MaturityOverviewItem }>
  totalCount: number
  originReason: string | null
  originWineIdentity?: unknown
  originWineEditToken?: string
}

export async function getUnscoredDishSuggestions(householdId: string, dishId: string, cellarIds: string[],
  colors: string[], originWineId: string | null, limit = 3, rpcClient?: RpcClient): Promise<UnscoredDishResult> {
  const value = record(await rpcResult("get_dish_editorial_suggestions", {
    p_household_id: householdId, p_dish_id: dishId, p_cellar_ids: cellarIds.length ? cellarIds : null,
    p_colors: colors.length ? colors : null, p_origin_wine: originWineId, p_limit: limit,
  }, rpcClient), "unscored dish")
  if ((value.status !== "unscored" && value.status !== "scored") || value.score !== null || !Array.isArray(value.suggestions) || !Array.isArray(value.warnings)) {
    throw new Error("Invalid pairing response: unscored result")
  }
  const suggestions = value.suggestions.map((raw) => {
    const item = record(raw, "unscored suggestion")
    if (!Array.isArray(item.locations) || item.score !== null) throw new Error("Invalid pairing response: unscored locations")
    const evidence = parseStructuredPairing({ polarity: "positive", evidence: item.evidence })!
    return { wineId: text(item.wine_id, "wine id"), producer: text(item.producer, "producer"), cuvee: text(item.cuvee, "cuvee"),
      color: text(item.color, "color"), appellation: optionalText(item.appellation, "appellation"), area: optionalText(item.area, "area"),
      vintage: optionalInteger(item.vintage, "vintage"), formatMl: integer(item.format_ml, "format"),
      quantity: integer(item.quantity, "quantity"), quantityElsewhere: integer(item.quantity_elsewhere, "quantity elsewhere"),
      locations: item.locations.map(parseLocation), maturity: item.maturity == null ? undefined : parseMaturityOverview([item.maturity])[0],
      evidence: evidence.evidence }
  })
  const warnings = value.warnings.map((raw) => {
    const item = record(raw, "dish warning")
    const pairing = parseStructuredPairing({ polarity: item.polarity, evidence: item.evidence })!
    if (pairing.polarity !== "avoid" && pairing.polarity !== "conflict") throw new Error("Invalid pairing response: warning")
    return { wineId: text(item.wine_id, "wine id"), producer: text(item.producer, "producer"), cuvee: text(item.cuvee, "cuvee"), pairing,
      maturity: item.maturity == null ? undefined : parseMaturityOverview([item.maturity])[0] }
  })
  const totalCount = integer(value.total_count, "total count")
  const positiveIds = new Set(suggestions.map((item) => item.wineId))
  const warningIds = new Set(warnings.map((item) => item.wineId))
  if (totalCount < 0 || suggestions.length !== Math.min(totalCount, limit) ||
    positiveIds.size !== suggestions.length || warningIds.size !== warnings.length ||
    warnings.some((item) => positiveIds.has(item.wineId)) || suggestions.some((item) =>
      item.quantity <= 0 || item.quantityElsewhere < 0 ||
      new Set(item.locations.map((location) => location.locationId)).size !== item.locations.length ||
      item.locations.reduce((sum, location) => sum + location.quantity, 0) !== item.quantity ||
      item.locations.some((location) => !location.locationId || !location.cellarId || location.quantity <= 0 ||
        location.revision === undefined || location.revision < 0 || (cellarIds.length > 0 && !cellarIds.includes(location.cellarId))))) {
    throw new Error("Invalid pairing response: unscored stock")
  }
  if (suggestions.some(item => item.maturity && item.maturity.wineId !== item.wineId) ||
      warnings.some(item => item.maturity && item.maturity.wineId !== item.wineId)) {
    throw new Error("Invalid pairing response: mismatched maturity wine")
  }
  return { generation: text(value.advice_generation, "advice generation"), suggestions, warnings, totalCount, originReason: value.origin_reason == null ? null : text(value.origin_reason, "origin reason"),
    originWineIdentity: value.origin_wine_identity, originWineEditToken: value.origin_wine_edit_token == null ? undefined :
      text(value.origin_wine_edit_token, "origin wine edit token") }
}

export async function getDishOriginExplanation(householdId: string, dishId: string, cellarIds: string[],
  colors: string[], originWineId: string, rpcClient?: RpcClient): Promise<{
    reason: string | null; generation: string; wineIdentity?: unknown; wineEditToken?: string
  }> {
  const value = record(await rpcResult("get_dish_editorial_suggestions", {
    p_household_id: householdId, p_dish_id: dishId, p_cellar_ids: cellarIds.length ? cellarIds : null,
    p_colors: colors.length ? colors : null, p_origin_wine: originWineId, p_limit: 1,
  }, rpcClient), "dish origin")
  if ((value.status !== "scored" && value.status !== "unscored") || value.score !== null) {
    throw new Error("Invalid pairing response: dish origin")
  }
  return { reason: value.origin_reason == null ? null : text(value.origin_reason, "origin reason"),
    generation: text(value.advice_generation, "advice generation"), wineIdentity: value.origin_wine_identity, wineEditToken: value.origin_wine_edit_token == null ? undefined :
      text(value.origin_wine_edit_token, "origin wine edit token") }
}

export async function getPairingSuggestions(
  householdId: string,
  dishKey: string,
  dishAttributes: PairingAttributes,
  preferredColors: string[],
  preferredStyle: PairingStyle | null,
  rpcClient?: RpcClient,
): Promise<PairingResult> {
  return parsePairingResult(
    await rpcResult(
      "get_pairing_suggestions",
      {
        p_dish_attributes: dishAttributes,
        p_dish_key: dishKey,
        p_household_id: householdId,
        p_limit: 5,
        p_preferred_colors: preferredColors,
        p_preferred_style: preferredStyle,
      },
      rpcClient,
    ),
  )
}

// The previous RPC remains available to installed clients. Never fall back
// to it for dinner: its household-wide ranking loses eligible bottles.
export async function getDinnerPairings(
  householdId: string,
  dishKey: string,
  dishAttributes: PairingAttributes,
  preferredColors: string[],
  preferredStyle: PairingStyle | null,
  cellarIds: string[],
  limit = 3,
  rpcClient?: RpcClient,
  originWineId?: string | null,
): Promise<PairingResult & { totalCount: number }> {
  if (!Number.isSafeInteger(limit) || limit < 1) throw new Error("Invalid pairing limit")
  const withGeneration = originWineId !== undefined
  const raw = await rpcResult(withGeneration ? "get_dinner_pairing_with_origin" : "get_dinner_pairing_suggestions", {
    p_household_id: householdId,
    p_dish_key: dishKey,
    p_dish_attributes: dishAttributes,
    p_preferred_colors: preferredColors,
    p_preferred_style: preferredStyle,
    p_cellar_ids: cellarIds.length ? cellarIds : null,
    p_limit: limit,
    ...(withGeneration ? { p_origin_wine: originWineId } : {}),
  }, rpcClient)
  const result = parsePairingResult(raw)
  const total = integer(record(raw, "dinner").total_count, "total count")
  const seen = new Set<string>()
  if (result.dish.key !== dishKey || total < 0 || Math.min(total, limit) !== result.suggestions.length ||
      total > result.assessedCandidates || (result.status === "suggestions") !== (total > 0) ||
      result.preferredStyle !== preferredStyle ||
      result.preferredColors.length !== preferredColors.length ||
      preferredColors.some((color) => !result.preferredColors.includes(color)) ||
      PAIRING_ATTRIBUTE_KEYS.some((key) => result.dish.attributes[key] !== dishAttributes[key])) {
    throw new Error("Incomplete pairing results")
  }
  for (const wine of result.suggestions) {
    const places = new Set<string>()
    if (seen.has(wine.wineId) || !wine.maturity?.asOfDate || wine.maturity.wineId !== wine.wineId ||
        wine.maturity.state !== wine.maturityState || wine.quantity < 1 ||
        wine.locations.reduce((n, location) => n + location.quantity, 0) !== wine.quantity) {
      throw new Error("Incomplete pairing results")
    }
    seen.add(wine.wineId)
    for (const location of wine.locations) {
      if (!location.locationId || !location.cellarId || places.has(location.locationId) ||
          location.quantity < 1 || (cellarIds.length && !cellarIds.includes(location.cellarId))) {
        throw new Error("Incomplete pairing results")
      }
      places.add(location.locationId)
    }
  }
  let originDecision: PairingOriginDecision | null | undefined
  const originValue = record(raw, "dinner").origin_decision
  if (originWineId) {
    if (originValue === undefined) throw new Error("Incomplete pairing results")
    if (originValue === null) originDecision = null
    else {
      const origin = record(originValue, "origin decision")
      if (typeof origin.suitable !== "boolean") throw new Error("Incomplete pairing results")
      const wineId = text(origin.wine_id, "origin wine id")
      const rank = optionalInteger(origin.rank, "origin rank")
      const maturity = parseMaturityOverview([origin.maturity])[0]
      if (wineId !== originWineId || maturity.wineId !== wineId || !maturity.asOfDate ||
          (origin.suitable ? rank === null || rank < 1 || rank > total : rank !== null)) {
        throw new Error("Incomplete pairing results")
      }
      originDecision = { wineId, suitable: origin.suitable, rank, maturity }
    }
  }
  return { ...result, totalCount: total, originDecision,
    originGeneration: withGeneration ? text(record(raw, "dinner").advice_generation, "advice generation") : undefined }
}

export async function setPairingPreference(
  householdId: string,
  dishKey: string,
  preferredColors: string[],
  preferredStyle: PairingStyle | null,
  rpcClient?: RpcClient,
): Promise<void> {
  await rpcResult(
    "set_pairing_preference",
    {
      p_dish_key: dishKey,
      p_household_id: householdId,
      p_preferred_colors: preferredColors,
      p_preferred_style: preferredStyle,
    },
    rpcClient,
  )
}

export async function reviewPairingSuggestion(
  projectionId: string,
  verdictValue: PairingVerdict,
  rpcClient?: RpcClient,
): Promise<void> {
  await rpcResult(
    "review_wine_pairing_projection",
    {
      p_note: null,
      p_projection_id: projectionId,
      p_verdict: verdictValue,
    },
    rpcClient,
  )
}
