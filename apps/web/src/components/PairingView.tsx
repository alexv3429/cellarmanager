import { withoutDocumentaryEvidence } from '../data/offlinePairing'
import { offlineDishLeaseCurrent, type OfflineDishLease } from '../data/offlineDishLease'
import { matchesDisplayedWine } from "../data/wineIdentityGuard"
import type { WineCatalogEntry } from "../data/wineCatalog"
import {
  type FormEvent,
  useEffect,
  useEffectEvent,
  useMemo,
  useRef,
  useState,
} from "react"

import { WineIdentity } from "./WineIdentity"
import {
  PAIRING_ATTRIBUTE_KEYS,
  getPairingDishProfiles,
  getDinnerPairings,
  getDishReferences,
  getDishOriginExplanation,
  getUnscoredDishSuggestions,
  reviewPairingSuggestion,
  setPairingPreference,
  type PairingAttributes,
  type DishReference,
  type UnscoredDishResult,
  type PairingAttributeKey,
  type PairingDishProfile,
  type PairingResult,
  type PairingStyle,
  type PairingVerdict,
} from "../data/winePairing"
import { MaturityBadge } from "./MaturityBadge"
import { useMaturityDate, useMaturityRevision, useMaturitySnapshot, useMaturityWines } from "./useMaturity"
import { useLibrary } from "./useLibrary"
import { useDinner } from "./DinnerContext"
import { DishSearch, type DishSearchOption } from "./DishSearch"
import { DocumentedPairingReasons } from "./DocumentedPairingReasons"
import { CellarPicker } from "./CellarPicker"
import { MovementLinks, MovementSheet, PositionActions, type MovementIntent } from "./MovementSheet"
import { useCellarStock } from "./useCellarStock"
import { livePairings } from "../data/livePairings"
import { Notice } from "./Notice"
import { useLanguage } from "../i18n/useLanguage"
import { formatLocalizedNumber } from "../i18n/formatting"

interface PairingViewProps {
  householdId: string
  active: boolean
  canManageInventory: boolean
  userId: string
  deviceId?: string
  isOnline: boolean
  onOpenWine: (wineId: string) => void
}

const originMessages: Record<string, string> = {
  available: "Available in the selected cellars", held: "The last bottle is reserved here",
  out: "The bottle is out of the rack", "in-transit": "The bottle is in transit",
  "outside-selection": "Available in another cellar", "color-filter": "Excluded by the color filter",
  discouraged: "Pairing discouraged", "conflicting-evidence": "Conflicting pairing evidence",
  unavailable: "No free bottle is available", "profile-incomplete": "Wine profile needs more information",
}

const COLOR_OPTIONS = [
  { label: "Red", value: "red" },
  { label: "White", value: "white" },
  { label: "Rosé", value: "rose" },
  { label: "Sparkling", value: "sparkling" },
  { label: "Sweet", value: "sweet" },
  { label: "Fortified", value: "fortified" },
] as const

const STYLE_OPTIONS: Array<{
  description: string
  label: string
  value: PairingStyle
}> = [
  {
    description: "Acidity and energy",
    label: "Fresh",
    value: "fresh",
  },
  {
    description: "Less body and alcohol",
    label: "Light",
    value: "light",
  },
  {
    description: "Body and concentration",
    label: "Rich",
    value: "rich",
  },
  {
    description: "Earthy and developed flavours",
    label: "Savoury",
    value: "savory",
  },
  {
    description: "Ready or priority bottles",
    label: "Mature",
    value: "mature",
  },
]

const DISH_GROUPS = [
  {
    label: "Vegetables and light dishes",
    keys: [
      "salad-vinaigrette",
      "vegetable-crudites",
      "grilled-vegetables",
    ],
  },
  {
    label: "Fish and seafood",
    keys: [
      "oysters-shellfish",
      "salmon-lemon",
      "seafood-risotto",
      "sushi-sashimi",
      "white-fish-butter",
    ],
  },
  {
    label: "Poultry and pork",
    keys: [
      "charcuterie",
      "chicken-cream",
      "duck-cherry",
      "roast-chicken-mushrooms",
      "roast-pork",
    ],
  },
  {
    label: "Meat and game",
    keys: [
      "beef-stew",
      "game-stew",
      "grilled-beef",
      "roast-lamb-herbs",
    ],
  },
  {
    label: "Pasta, rice, and pizza",
    keys: [
      "creamy-pasta",
      "mushroom-risotto",
      "pizza",
      "tomato-pasta",
    ],
  },
  {
    label: "Spiced dishes",
    keys: [
      "hot-chilli-curry",
      "mild-coconut-curry",
      "spicy-lamb-tagine",
    ],
  },
  {
    label: "Cheese",
    keys: ["aged-cheese", "blue-cheese", "soft-cheese"],
  },
  {
    label: "Dessert and fruit",
    keys: [
      "chocolate-dessert",
      "creme-brulee",
      "fresh-fruit",
      "fruit-tart",
    ],
  },
  {
    label: "Advanced",
    keys: ["custom-dish"],
  },
] as const

const ATTRIBUTE_LABELS: Record<
  PairingAttributeKey,
  { description: string; label: string }
> = {
  acidity: {
    description: "Vinegar, citrus, or tomato",
    label: "Acidity",
  },
  fat: {
    description: "Oil, butter, cream, or fatty meat",
    label: "Richness",
  },
  fish: {
    description: "Fish or seafood sensitivity to tannin",
    label: "Fish / seafood",
  },
  intensity: {
    description: "Overall flavour strength",
    label: "Intensity",
  },
  protein: {
    description: "Meat or other firm protein",
    label: "Protein",
  },
  salt: {
    description: "Salt, cured ingredients, or hard cheese",
    label: "Salt",
  },
  spice: {
    description: "Chilli heat, not aromatic spice alone",
    label: "Heat",
  },
  sweetness: {
    description: "The wine should not be drier than a sweet dish",
    label: "Sweetness",
  },
  umami: {
    description: "Mushrooms, tomato, aged cheese, or slow cooking",
    label: "Umami",
  },
}

// The scorer includes its then-current maturity in the explanation. If a
// newer detail wins offline, retain the food reasons without stale timing.
const timingReasons = new Set([
  "The maturity model recommends holding this bottle.",
  "This bottle should be prioritised according to its maturity window.",
  "The bottle is inside its likely drinking period.",
  "No maturity window is available, so readiness is uncertain.",
  "The optimum interval is known, but readiness is uncertain.",
  "It fits your mature style preference.",
  "It is a weak fit for your mature style preference.",
])

function feedbackLabel(verdict: PairingVerdict): string {
  switch (verdict) {
    case "useful":
      return "Good suggestion"
    case "questionable":
      return "Not for me"
    case "wrong":
      return "Poor match"
  }
}


function initialDishState(dish: PairingDishProfile): {
  attributes: PairingAttributes
  colors: string[]
  style: PairingStyle | null
} {
  return {
    attributes: { ...dish.attributes },
    colors: [...(dish.preference?.preferredColors ?? [])],
    style: dish.preference?.preferredStyle ?? null,
  }
}

export function PairingView({
  userId, deviceId, canManageInventory, active,
  householdId,
  isOnline,
  onOpenWine,
}: PairingViewProps) {
  const { language, t } = useLanguage()
  const [dishes, setDishes] = useState<PairingDishProfile[]>([])
  const [selectedDishKey, setSelectedDishKey] = useState("")
  const [references, setReferences] = useState<DishReference[]>([])
  const [referencesLoaded, setReferencesLoaded] = useState<string | null>(null)
  const [referencesFailed, setReferencesFailed] = useState<string | null>(null)
  const [filtersTouched, setFiltersTouched] = useState(false)
  const [attributesTouched, setAttributesTouched] = useState(false)
  const [selectedReferenceId, setSelectedReferenceId] = useState<string | null>(null)
  const [unscoredResponse, setUnscoredResponse] = useState<{ key: string; value: UnscoredDishResult } | null>(null)
  const [unscoredFailed, setUnscoredFailed] = useState<string | null>(null)
  const [originResponse, setOriginResponse] = useState<{ key: string; value: Awaited<ReturnType<typeof getDishOriginExplanation>> } | null>(null)
  const [originFailed, setOriginFailed] = useState<string | null>(null)
  const [dishQuery, setDishQuery] = useState("")
  const [dishAttributes, setDishAttributes] =
    useState<PairingAttributes | null>(null)
  const [preferredColors, setPreferredColors] =
    useState<string[]>([])
  const [preferredStyle, setPreferredStyle] =
    useState<PairingStyle | null>(null)
  const [rememberPreference, setRememberPreference] =
    useState(false)
  const { cellarIds, pairingRequest, setPairingRequest } = useDinner()
  const [originWineId, setOriginWineId] = useState<string | null>(null)
  const stock = useCellarStock(householdId, canManageInventory)
  const [movement, launch] = useState<MovementIntent>()
  const { inputs } = useMaturityWines(householdId, userId, active ? { ...stock, wines: stock.catalog } : {}, isOnline)
  const date = useMaturityDate()
  const revision = useMaturityRevision()
  const library = useLibrary()
  const pairingVersion = JSON.stringify([library.version, library.pairing_version])
  const evidenceAvailable = isOnline && library.authorizationCurrent !== false && !library.limited
  const [evidenceSession, setEvidenceSession] = useState({ available: evidenceAvailable, epoch: 0 })
  if (evidenceSession.available !== evidenceAvailable) {
    setEvidenceSession({ available: evidenceAvailable, epoch: evidenceSession.epoch + (evidenceAvailable ? 1 : 0) })
  }
  const { cached, beginRead, remember, forget, rejectRead, shared } = useMaturitySnapshot(householdId, userId)
  const [expanded, setExpanded] = useState<{ scope: string[]; limit: number } | null>(null)
  const limit = expanded?.scope === cellarIds ? expanded.limit : 3
  const [offlineLeases, setOfflineLeases] = useState<OfflineDishLease[]>([])
  const [, recheckOfflineLease] = useState(0)
  const [submitted, setSubmitted] = useState<{
    dish: string; attributes: PairingAttributes; colors: string[]; style: PairingStyle | null
  } | null>(null)
  const [response, setResponse] = useState<{
    key: string
    scoreKey: string
    requiresEditorial: boolean
    value: PairingResult & { totalCount: number }
    ticket: number
  } | null>(null)
  const [attempt, setAttempt] = useState(0)
  const verifiedEditorial = useRef<{ scoreKey: string; generation: string; warnedWines: string[] } | null>(null)
  const [connection, setConnection] = useState({ online: isOnline, epoch: 0 })
  if (connection.online !== isOnline) {
    setConnection({ online: isOnline, epoch: connection.epoch + (isOnline ? 1 : 0) })
  }
  useEffect(() => {
    if (!offlineLeases.length) return
    const scope = { userId, householdId, wineId: originWineId,
      wine: stock.catalog?.find((row) => row.id === originWineId) as WineCatalogEntry | undefined,
      sessionToken: originWineId ? library.identity_tokens?.[originWineId] : undefined, connectionEpoch: connection.epoch,
      authorizationGeneration: library.version ? pairingVersion : "" }
    if (isOnline && (library.authorizationCurrent === false || library.limited)) {
      setOfflineLeases([])
      return
    }
    const valid = (lease: OfflineDishLease) => selectedReferenceId === lease.dishId && offlineDishLeaseCurrent(lease, scope)
    if ((!isOnline || stock.catalog) && offlineLeases.some((lease) => !valid(lease))) {
      setOfflineLeases((current) => current.filter(valid))
      return
    }
    if (isOnline) return
    const recheck = () => {
      setOfflineLeases((current) => {
        const retained = current.filter(valid)
        return retained.length === current.length ? current : retained
      })
      recheckOfflineLease((value) => value + 1)
    }
    const timer = window.setInterval(recheck, 1000)
    const remaining = Math.max(0, Math.min(...offlineLeases.map((lease) => lease.durationMs -
      Math.max(Date.now() - lease.startedWall, performance.now() - lease.startedMonotonic))))
    const deadline = window.setTimeout(recheck, remaining)
    window.addEventListener("focus", recheck)
    document.addEventListener("visibilitychange", recheck)
    return () => { window.clearInterval(timer); window.clearTimeout(deadline); window.removeEventListener("focus", recheck); document.removeEventListener("visibilitychange", recheck) }
  }, [offlineLeases, isOnline, connection.epoch, library.authorizationCurrent, library.limited, library.identity_tokens,
    userId, householdId, originWineId, selectedReferenceId, stock.catalog, pairingVersion, library.version])
  // An unprocessed wine navigation must not carry a pre-disconnection grant
  // through a later authorization refresh.
  useEffect(() => {
    if (!evidenceAvailable && pairingRequest?.offlineLeases?.length) {
      setPairingRequest({ dishId: pairingRequest.dishId, wineId: pairingRequest.wineId })
    }
  }, [evidenceAvailable, pairingRequest, setPairingRequest])
  const currentlyLicensed = !isOnline ? offlineLeases.filter((lease) => selectedReferenceId === lease.dishId && offlineDishLeaseCurrent(lease, {
    userId, householdId, wineId: originWineId, wine: stock.catalog?.find((row) => row.id === originWineId) as WineCatalogEntry | undefined,
    sessionToken: originWineId ? library.identity_tokens?.[originWineId] : undefined, connectionEpoch: connection.epoch,
    authorizationGeneration: library.version ? pairingVersion : "",
  })) : []
  const currentOfflineLease = currentlyLicensed.find((lease) => lease.language === language) ?? currentlyLicensed[0] ?? null
  // A generally offline-licensed dish profile does not itself license the
  // household-specific relationship that led from a wine to that dish.
  const originUnavailableOffline = !evidenceAvailable && !!originWineId && !currentOfflineLease
  const profileRequest = JSON.stringify([userId, householdId, connection.epoch, attempt, pairingVersion, date, evidenceSession.epoch])
  const [loaded, setLoaded] = useState<string | null>(null)
  const [failedLoad, setFailedLoad] = useState<string | null>(null)
  const isLoading = evidenceAvailable && loaded !== profileRequest && failedLoad !== profileRequest
  const visibleDishes = loaded === profileRequest ? (evidenceAvailable ? dishes : dishes.filter(dish => dish.offlineAllowed === true)) : []
  const referenceRequest = JSON.stringify([profileRequest, evidenceAvailable, evidenceSession.epoch])
  const visibleReferences = evidenceAvailable && referencesLoaded === referenceRequest ? references : []
  const resolveReference = (id: string | null) => id ? visibleReferences.find((item) => item.id === id || item.redirectIds?.includes(id)) : undefined
  const selectedUnscored = !selectedDishKey && resolveReference(selectedReferenceId)?.hasEditorial && !resolveReference(selectedReferenceId)?.profile
    ? resolveReference(selectedReferenceId) ?? null : null
  const selectedReferenceOnly = !selectedDishKey && resolveReference(selectedReferenceId)?.hasReference && !resolveReference(selectedReferenceId)?.hasEditorial && !resolveReference(selectedReferenceId)?.profile
    ? resolveReference(selectedReferenceId) ?? null : null
  const currentReference = selectedReferenceId ? resolveReference(selectedReferenceId) :
    visibleReferences.find((item) => item.profile?.key === selectedDishKey)
  const editorialReference = selectedUnscored ?? (submitted && currentReference?.profile && currentReference.hasEditorial ? currentReference : null)
  const currentProfile = visibleDishes.find((dish) => dish.key === selectedDishKey)
  const referenceMatchesSubmitted = (!selectedReferenceId || (!evidenceAvailable && currentProfile?.offlineAllowed === true) ||
    Boolean(currentReference?.profile && currentReference.profile.key === submitted?.dish)) &&
    (!submitted || attributesTouched || JSON.stringify(submitted.attributes) === JSON.stringify(currentProfile?.attributes))
  const [failedSearch, setFailedSearch] = useState<string | null>(null)
  const [saving, setSaving] = useState(false)
  const [busyFeedback, setBusyFeedback] = useState<string | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [message, setMessage] = useState<string | null>(null)

  // A wine edit can change the ranking without a stock revision. Pending removals
  // immediately hide unavailable positions without widening the search.
  const stockVersion = useMemo(() => {
    const selected = stock.holdings.filter((row) => row.authoritative_quantity > 0 &&
      (!cellarIds.length || cellarIds.includes(stock.locationsById.get(row.location_id)?.cellar_id ?? "")))
    if (selected.some((row) => inputs.get(row.wine_id) === null)) return null
    return JSON.stringify(selected.map((row) => [row.wine_id, row.location_id, row.revision,
      row.authoritative_quantity, inputs.get(row.wine_id)]))
  }, [stock.holdings, stock.locationsById, cellarIds, inputs])
  const scopeAvailable = loaded === profileRequest && stockVersion !== null && !stock.isLoading && !stock.error && cellarIds.every((id) =>
    stock.locations.some((location) => location.cellar_id === id))
  const referencesReady = !evidenceAvailable || referencesLoaded === referenceRequest
  const keyReference = currentReference ?? (!evidenceAvailable ? references.find((item) =>
    !item.hasEditorial && (selectedReferenceId ? item.id === selectedReferenceId : item.profile?.key === selectedDishKey)) : undefined)
  const scoreKey = JSON.stringify([userId, householdId, cellarIds, submitted, date, revision, stockVersion, limit, attempt, connection.epoch, pairingVersion, evidenceSession.epoch, originWineId, referencesReady])
  const key = JSON.stringify([scoreKey, keyReference?.id, keyReference?.hasEditorial])
  const editorialProof = verifiedEditorial.current
  const offlineComparisonVerified = !response?.requiresEditorial || (editorialProof?.scoreKey === scoreKey &&
    editorialProof.generation === response.value.originGeneration)
  const warnedWines = new Set(editorialProof?.scoreKey === scoreKey ? editorialProof.warnedWines : [])
  const responseValue = response && (evidenceAvailable || offlineComparisonVerified)
    ? (evidenceAvailable ? response.value : withoutDocumentaryEvidence(response.value, warnedWines)) : null
  const responseMatches = response?.key === key || (!evidenceAvailable && response?.scoreKey === scoreKey)
  const rankedResponse = active && !pairingRequest && !originUnavailableOffline && referencesReady && scopeAvailable && referenceMatchesSubmitted && responseMatches && responseValue &&
    (evidenceAvailable || responseValue.suggestions.length > 0) ? responseValue : null
  const failed = failedSearch === key
  const unscoredKey = JSON.stringify([userId, householdId, editorialReference?.id, cellarIds, preferredColors,
    date, revision, stockVersion, limit, attempt, connection.epoch, pairingVersion, evidenceSession.epoch, originWineId])
  const editorialResponse = active && !pairingRequest && evidenceAvailable && editorialReference && scopeAvailable && unscoredResponse?.key === unscoredKey
    ? unscoredResponse.value : null
  const paired = Boolean(editorialReference?.profile)
  const generationMismatch = Boolean(paired && rankedResponse && editorialResponse &&
    rankedResponse.originGeneration !== editorialResponse.generation)
  const pairReady = !paired || Boolean(rankedResponse && editorialResponse && !generationMismatch)
  useEffect(() => {
    if (evidenceAvailable && paired && rankedResponse && editorialResponse && !generationMismatch && rankedResponse.originGeneration) {
      verifiedEditorial.current = { scoreKey, generation: rankedResponse.originGeneration,
        warnedWines: editorialResponse.warnings.map((warning) => warning.wineId) }
    }
  }, [evidenceAvailable, paired, rankedResponse, editorialResponse, generationMismatch, scoreKey])
  useEffect(() => {
    if (evidenceAvailable) return
    setDishes((current) => current.filter((dish) => dish.offlineAllowed === true))
    setReferences((current) => current.filter((reference) => !reference.hasEditorial && reference.profile?.offlineAllowed === true)
      .map((reference) => ({ ...reference, names: {}, aliases: [], sourceNames: [] })))
    setReferencesLoaded(null)
    setUnscoredResponse(null)
    setOriginResponse(null)
    const proof = verifiedEditorial.current
    verifiedEditorial.current = null
    setResponse((current) => {
      if (!current) return null
      if (current.requiresEditorial && (proof?.scoreKey !== current.scoreKey || proof.generation !== current.value.originGeneration)) return null
      const value = withoutDocumentaryEvidence(current.value, new Set(proof?.scoreKey === current.scoreKey ? proof.warnedWines : []))
      return value.suggestions.length ? { ...current, requiresEditorial: false, value } : null
    })
  }, [evidenceAvailable, householdId, userId])
  const result = pairReady ? rankedResponse : null
  const unscored = pairReady ? editorialResponse : null
  const candidate = result?.bestRejected
  const rejected = evidenceAvailable && candidate && candidate.maturity?.wineId === candidate.wineId && candidate.maturity.asOfDate === date && stock.catalog && matchesDisplayedWine(
    stock.catalog.find(row => row.id === candidate.wineId) as WineCatalogEntry | undefined,
    candidate.maturity?.wineIdentity, candidate.maturity?.wineEditToken, library.identity_tokens?.[candidate.wineId],
  ) && stock.holdings.some(row => row.wine_id === candidate.wineId && row.authoritative_quantity > 0 && row.quantity > 0 &&
    !row.recheck_required && stock.locationsById.has(row.location_id) && (!cellarIds.length || cellarIds.includes(stock.locationsById.get(row.location_id)?.cellar_id ?? "")))
    ? candidate : null
  const scoredWineIds = new Set([...(result?.suggestions.map((wine) => wine.wineId) ?? []), ...(candidate ? [candidate.wineId] : [])])
  const originKey = JSON.stringify([userId, householdId, selectedReferenceId, originWineId, cellarIds, preferredColors,
    date, revision, stockVersion, attempt, connection.epoch, pairingVersion, evidenceSession.epoch])
  const scoredOrigin = active && !pairingRequest && evidenceAvailable && submitted && referenceMatchesSubmitted && originResponse?.key === originKey
    ? originResponse.value : null
  const originPositions = originWineId ? stock.holdings.filter((row) => row.wine_id === originWineId) : []
  const originChanging = originPositions.some((row) => row.pending_operation_count > 0 || row.recheck_required) ||
    ((unscored?.originReason ?? scoredOrigin?.reason) === "available" && !originPositions.some((row) => row.quantity > 0 && !row.recheck_required &&
      stock.locationsById.has(row.location_id) && (!cellarIds.length || cellarIds.includes(stock.locationsById.get(row.location_id)?.cellar_id ?? ""))))
  const isSearching = saving || Boolean(active && !pairingRequest && evidenceAvailable && scopeAvailable && (
    !generationMismatch && ((submitted && referenceMatchesSubmitted && !rankedResponse && !failed) ||
      (editorialReference && !editorialResponse && unscoredFailed !== unscoredKey))))
  const matches = useMemo(() => result ? livePairings(result.suggestions.filter(suggestion => isOnline || suggestion.offlineAllowed === true),
    stock.holdings, stock.locationsById, cellarIds) : [],
    [result, stock.holdings, stock.locationsById, cellarIds, isOnline])
  const unscoredMatches = useMemo(() => unscored ? livePairings(unscored.suggestions.filter((wine) =>
    !scoredWineIds.has(wine.wineId) && wine.maturity?.wineId === wine.wineId && wine.maturity.asOfDate === date && !!stock.catalog && matchesDisplayedWine(
      stock.catalog.find((row) => row.id === wine.wineId) as WineCatalogEntry | undefined,
      wine.maturity?.wineIdentity, wine.maturity?.wineEditToken, library.identity_tokens?.[wine.wineId])),
    stock.holdings, stock.locationsById, cellarIds) : [],
    [unscored, result, stock.holdings, stock.locationsById, stock.catalog, cellarIds, date, library.identity_tokens])
  // Ranked and documentary cards share one visible budget. The two kinds
  // remain separately labelled; editorial warnings are never truncated.
  const visibleMatches = matches.slice(0, limit)
  const visibleUnscored = unscoredMatches.slice(0, Math.max(0, limit - visibleMatches.length))
  const hasMoreCards = Boolean((result && result.totalCount > limit) || (unscored && unscored.totalCount > limit) ||
    matches.length + unscoredMatches.length > limit)
  // A scored card outside the current display budget cannot carry its warning
  // yet. Keep that warning visible separately until its annotated card appears.
  const displayedWarnings = new Set(visibleMatches.filter(({ suggestion }) =>
    ["avoid", "conflict"].includes(suggestion.structuredPairing?.polarity ?? "")).map(({ suggestion }) => suggestion.wineId))
  if (rejected && ["avoid", "conflict"].includes(rejected.structuredPairing?.polarity ?? "")) displayedWarnings.add(rejected.wineId)
  const visibleWarnings = unscored?.warnings.filter((warning) => !displayedWarnings.has(warning.wineId) &&
    warning.maturity?.wineId === warning.wineId && warning.maturity.asOfDate === date && stock.catalog && matchesDisplayedWine(
      stock.catalog.find((row) => row.id === warning.wineId) as WineCatalogEntry | undefined,
      warning.maturity?.wineIdentity, warning.maturity?.wineEditToken, library.identity_tokens?.[warning.wineId]) &&
    stock.holdings.some((row) => row.wine_id === warning.wineId && row.authoritative_quantity >= row.quantity && row.quantity > 0 && !row.recheck_required &&
      stock.locationsById.has(row.location_id) && (!cellarIds.length || cellarIds.includes(stock.locationsById.get(row.location_id)?.cellar_id ?? "")))) ?? []
  useEffect(() => {
    if (!active || pairingRequest || !evidenceAvailable || !editorialReference || !scopeAvailable) return
    let cancelled = false
    void getUnscoredDishSuggestions(householdId, editorialReference.id, cellarIds, preferredColors, originWineId, limit).then((value) => {
      if (!cancelled) { setUnscoredResponse({ key: unscoredKey, value }); setUnscoredFailed(null) }
    }).catch(() => {
      if (!cancelled) { setUnscoredResponse(null); setUnscoredFailed(unscoredKey) }
    })
    return () => { cancelled = true }
  }, [active, pairingRequest, evidenceAvailable, editorialReference, scopeAvailable, householdId, cellarIds, preferredColors, originWineId, limit, unscoredKey])
  useEffect(() => {
    if (!active || pairingRequest || !evidenceAvailable || !selectedReferenceId || !currentReference?.hasEditorial || !originWineId || !submitted ||
      !referenceMatchesSubmitted || !scopeAvailable) return
    let cancelled = false
    void getDishOriginExplanation(householdId, selectedReferenceId, cellarIds, preferredColors, originWineId).then((value) => {
      if (!cancelled) { setOriginResponse({ key: originKey, value }); setOriginFailed(null) }
    }).catch(() => { if (!cancelled) { setOriginResponse(null); setOriginFailed(originKey) } })
    return () => { cancelled = true }
  }, [active, pairingRequest, evidenceAvailable, selectedReferenceId, originWineId, submitted, referenceMatchesSubmitted,
    scopeAvailable, householdId, cellarIds, preferredColors, originKey, currentReference?.hasEditorial])
  const rememberMatches = useEffectEvent((value: PairingResult, ticket: number) => {
    // Apply the same identity checks before publishing to the shared cache
    // as when rendering a suggestion. The server and local stock can differ.
    const live = livePairings(value.suggestions, stock.holdings, stock.locationsById, cellarIds)
    remember(live.flatMap(({ suggestion }) => suggestion.maturity ? [suggestion.maturity] : []), ticket)
  })
  // A changed scope starts a new server ranking. Late responses may never
  // restore an older selection, even if they arrive after a second search.
  useEffect(() => {
    if (!active || pairingRequest || !evidenceAvailable || !referencesReady || !submitted || !scopeAvailable || !referenceMatchesSubmitted) return
    let cancelled = false
    const ticket = beginRead()
    const request = (originWineId || editorialReference?.profile)
      ? getDinnerPairings(householdId, submitted.dish, submitted.attributes, submitted.colors,
        submitted.style, cellarIds, limit, undefined, originWineId ?? null)
      : getDinnerPairings(householdId, submitted.dish, submitted.attributes, submitted.colors,
        submitted.style, cellarIds, limit)
    void request.then((value) => {
        if (cancelled) return
        const mismatched = value.suggestions.filter((wine) => wine.maturity?.asOfDate !== date || (stock.catalog && !matchesDisplayedWine(
          stock.catalog.find(row => row.id === wine.wineId) as WineCatalogEntry | undefined,
          wine.maturity?.wineIdentity, wine.maturity?.wineEditToken, library.identity_tokens?.[wine.wineId],
        )))
        if (mismatched.length) {
          forget(mismatched.map(wine => wine.wineId), ticket)
          throw new Error("Incomplete or mismatched pairing results")
        }
        setResponse({ key, scoreKey, requiresEditorial: Boolean(editorialReference?.profile), value, ticket })
        setFailedSearch(null)
      }).catch((failure) => {
        if (cancelled) return
        rejectRead(failure, ticket)
        setResponse(null)
        setFailedSearch(key)
      })
    return () => { cancelled = true }
  }, [active, pairingRequest, evidenceAvailable, submitted, householdId, cellarIds, key, date, scopeAvailable, referenceMatchesSubmitted, referencesReady, editorialReference?.profile, limit, beginRead, rejectRead, forget, originWineId])

  useEffect(() => {
    if (result && response?.key === key) rememberMatches(result, response.ticket)
  }, [result, response, key])

  const selectedDish = useMemo(
    () => originUnavailableOffline ? null : visibleDishes.find((dish) => dish.key === selectedDishKey) ?? null,
    [visibleDishes, selectedDishKey, originUnavailableOffline],
  )
  const groupedDishes = useMemo(() => {
    const referenceByProfile = new Map(visibleReferences.flatMap((reference) => reference.profile ? [[reference.profile.key, reference] as const] : []))
    const toOption = (dish: PairingDishProfile): DishSearchOption => {
      const reference = referenceByProfile.get(dish.key)
      return { id: reference?.id ?? dish.key, key: dish.key, name: reference?.names[language] ?? dish.name,
        searchTerms: reference ? [...Object.values(reference.names), ...reference.aliases.map((item) => item.text),
          ...reference.sourceNames.map((item) => item.text)] : [] }
    }
    const byKey = new Map(visibleDishes.map((dish) => [dish.key, toOption(dish)]))
    const groupedKeys = new Set<string>(DISH_GROUPS.flatMap((group) => group.keys))
    const groups = DISH_GROUPS.map((group) => ({
      dishes: group.keys.map((key) => byKey.get(key)).filter((dish): dish is DishSearchOption => Boolean(dish)),
      label: group.label,
    })).filter((group) => group.dishes.length > 0)
    const otherDishes = visibleDishes.filter((dish) => !groupedKeys.has(dish.key)).map(toOption)
    const editorial = visibleReferences.filter((reference) => !reference.profile).flatMap((reference) => {
      const names = Object.values(reference.names)
      const sourceNames = reference.sourceNames.map((item) => item.text)
      const name = reference.names[language] ?? reference.sourceNames.find((item) => item.language === language)?.text ?? names[0] ?? sourceNames[0]
      return name ? [{ id: reference.id, key: reference.id, name,
        searchTerms: [...names, ...sourceNames, ...reference.aliases.map((item) => item.text)] }] : []
    })
    const advancedGroup = groups.find((group) => group.label === "Advanced")
    return [...groups.filter((group) => group.label !== "Advanced"),
      ...(otherDishes.length ? [{ dishes: otherDishes, label: "Other" }] : []),
      ...(editorial.length ? [{ dishes: editorial, label: "Documented dishes" }] : []),
      ...(advancedGroup ? [advancedGroup] : [])]
  }, [visibleDishes, visibleReferences, language])
  const leasedSelection = currentOfflineLease
    ? { id: currentOfflineLease.dishId, key: currentOfflineLease.dishId, name: currentOfflineLease.text, searchTerms: [], literal: true } : null
  const matchedOption = originUnavailableOffline ? null : leasedSelection ?? groupedDishes.flatMap((group) => group.dishes).find((option) =>
    selectedReferenceId && evidenceAvailable ? option.id === currentReference?.id : option.key === selectedDishKey) ?? null
  // Words entered in a fresh search are the user's own input, not a retained
  // source label or a wine-origin relationship.
  const selectedOption = !evidenceAvailable && !originWineId && dishQuery.trim() && matchedOption
    ? { ...matchedOption, name: dishQuery, literal: true } : matchedOption


  useEffect(() => {
    if (!evidenceAvailable) return
    let cancelled = false
    const ticket = beginRead()
    void getPairingDishProfiles(householdId).then((profiles) => {
      if (cancelled) return
      setDishes(profiles)
      setLoaded(profileRequest)
      setFailedLoad(null)
    }).catch((failure) => {
      if (!cancelled) {
        rejectRead(failure, ticket)
        setDishes([])
        setFailedLoad(profileRequest)
      }
    })
    return () => { cancelled = true }
  }, [householdId, evidenceAvailable, profileRequest, beginRead, rejectRead])

  useEffect(() => {
    if (!evidenceAvailable) return
    let cancelled = false
    void getDishReferences(householdId).then((value) => {
      if (!cancelled) { setReferences(value); setReferencesLoaded(referenceRequest); setReferencesFailed(null) }
    }).catch(() => {
      if (!cancelled) { setReferences([]); setReferencesLoaded(null); setReferencesFailed(referenceRequest) }
    })
    return () => { cancelled = true }
  }, [householdId, evidenceAvailable, referenceRequest])

  // Refresh only untouched catalog defaults. An explicit preparation edit is a
  // personal request and must not be silently replaced by a later catalog.
  useEffect(() => {
    if (!active || !isOnline || attributesTouched || !currentProfile || !submitted ||
      submitted.dish !== currentProfile.key || JSON.stringify(submitted.attributes) === JSON.stringify(currentProfile.attributes)) return
    const attributes = { ...currentProfile.attributes }
    setDishAttributes(attributes)
    setSubmitted({ ...submitted, attributes })
    setResponse(null)
    setFailedSearch(null)
  }, [active, isOnline, attributesTouched, currentProfile, submitted])

  // A mapped preparation can gain or lose an authorized scoring profile while
  // the view is mounted. Reject the old mode before starting the new request.
  useEffect(() => {
    if (!active || !evidenceAvailable || !selectedReferenceId || referencesLoaded !== referenceRequest || loaded !== profileRequest) return
    const reference = resolveReference(selectedReferenceId)
    if (!reference) {
      setSelectedReferenceId(null); setSelectedDishKey(""); setSubmitted(null); setResponse(null); setUnscoredResponse(null)
      setError(t("This preparation is no longer available."))
      return
    }
    if (reference.id !== selectedReferenceId) {
      setSelectedReferenceId(reference.id); setResponse(null); setUnscoredResponse(null)
      return
    }
    const profile = reference.profile && visibleDishes.find((dish) => dish.key === reference.profile?.key)
    if (profile && selectedDishKey !== profile.key) {
      const attributes = { ...profile.attributes }
      setSelectedDishKey(profile.key); setDishAttributes(attributes); setAttributesTouched(false)
      setSubmitted({ dish: profile.key, attributes, colors: preferredColors, style: preferredStyle })
      setResponse(null); setUnscoredResponse(null); setFailedSearch(null); setUnscoredFailed(null)
    } else if (!profile && selectedDishKey) {
      setSelectedDishKey(""); setSubmitted(null); setResponse(null); setUnscoredResponse(null)
      setFailedSearch(null); setUnscoredFailed(null)
    }
  }, [active, evidenceAvailable, selectedReferenceId, selectedDishKey, referencesLoaded, referenceRequest, profileRequest, loaded, visibleReferences,
    visibleDishes, preferredColors, preferredStyle, t])

  useEffect(() => {
    if (!active || !pairingRequest || !evidenceAvailable || referencesLoaded !== referenceRequest || loaded !== profileRequest) return
    const reference = resolveReference(pairingRequest.dishId)
    if (!reference?.hasEditorial) {
      setSelectedReferenceId(null); setSelectedDishKey(""); setSubmitted(null); setResponse(null); setUnscoredResponse(null); setOriginWineId(null)
      setError(t("This preparation is no longer available."))
    } else {
      const profile = reference.profile && visibleDishes.find((dish) => dish.key === reference.profile?.key)
      setSelectedReferenceId(reference.id)
      setOfflineLeases((pairingRequest.offlineLeases ?? []).map((lease) => ({ ...lease, connectionEpoch: connection.epoch })))
      setDishQuery("")
      setSelectedDishKey(profile?.key ?? "")
      setOriginWineId(pairingRequest.wineId)
      setExpanded(null)
      setResponse(null)
      setUnscoredResponse(null)
      setFailedSearch(null)
      setUnscoredFailed(null)
      setError(null)
      if (profile) {
        setDishAttributes({ ...profile.attributes }); setAttributesTouched(false)
        const defaults = initialDishState(profile)
        const preserveFilters = Boolean(selectedDishKey || selectedReferenceId || filtersTouched)
        const colors = preserveFilters ? preferredColors : defaults.colors
        const style = preserveFilters ? preferredStyle : defaults.style
        setPreferredColors(colors); setPreferredStyle(style)
        setSubmitted({ dish: profile.key, attributes: { ...profile.attributes }, colors, style })
      } else setSubmitted(null)
    }
    setPairingRequest(null)
  }, [active, pairingRequest, evidenceAvailable, referencesLoaded, referenceRequest, profileRequest, loaded, visibleReferences, visibleDishes,
    preferredColors, preferredStyle, selectedDishKey, selectedReferenceId, filtersTouched, setPairingRequest, t])

  function chooseOption(option: DishSearchOption | null) {
    setOfflineLeases([])
    setOriginWineId(null)
    const reference = option ? visibleReferences.find((item) => item.id === option.id) : null
    setSelectedReferenceId(reference?.id ?? null)
    setUnscoredResponse(null)
    setUnscoredFailed(null)
    chooseDish(option ? visibleDishes.find((dish) => dish.key === option.key) ?? null : null)
  }

  function chooseDish(dish: PairingDishProfile | null) {
    setExpanded(null)
    setError(null)
    setMessage(null)
    setResponse(null)
    setFailedSearch(null)
    setSelectedDishKey(dish?.key ?? "")
    setRememberPreference(false)
    if (!dish) {
      setSubmitted(null)
      return
    }
    setAttributesTouched(false)
    const defaults = initialDishState(dish)
    const preserveFilters = Boolean(selectedDishKey || selectedReferenceId || filtersTouched)
    const initial = { ...defaults, colors: preserveFilters ? preferredColors : defaults.colors,
      style: preserveFilters ? preferredStyle : defaults.style }
    setDishAttributes(initial.attributes)
    setPreferredColors(initial.colors)
    setPreferredStyle(initial.style)
    setSubmitted(dish.key === "custom-dish" ? null : { dish: dish.key, ...initial })
  }

  function changeAttribute(
    key: PairingAttributeKey,
    value: number,
  ) {
    setAttributesTouched(true)
    setDishAttributes((current) =>
      current ? { ...current, [key]: value } : current,
    )
    setSubmitted(null)
  }

  function toggleColor(color: string) {
    setFiltersTouched(true)
    setPreferredColors((current) =>
      current.includes(color)
        ? current.filter((item) => item !== color)
        : [...current, color],
    )
    setSubmitted(null)
  }

  async function findPairings(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (saving || !isOnline || !selectedDish || !dishAttributes) {
      return
    }

    setSaving(true)
    setSubmitted(null)
    setResponse(null)
    setError(null)
    setMessage(null)

    try {
      if (rememberPreference) {
        await setPairingPreference(
          householdId,
          selectedDish.key,
          preferredColors,
          preferredStyle,
        )
        setDishes((current) =>
          current.map((dish) =>
            dish.key === selectedDish.key
              ? {
                  ...dish,
                  preference: {
                    preferredColors,
                    preferredStyle,
                    updatedAt: new Date().toISOString(),
                  },
                }
              : dish,
          ),
        )
        setRememberPreference(false)
        setMessage(t("Your color and style defaults were saved for this dish."))
      }

      setExpanded(null)
      setSubmitted({ dish: selectedDish.key, attributes: dishAttributes, colors: preferredColors, style: preferredStyle })
    } catch (caughtError: unknown) {
      setError(
        caughtError instanceof Error
          ? caughtError.message
          : "Unable to find pairing suggestions",
      )
    } finally {
      setSaving(false)
    }
  }

  async function forgetPreference() {
    if (saving || !selectedDish || !isOnline) {
      return
    }

    setSaving(true)
    setSubmitted(null)
    setResponse(null)
    setError(null)
    setMessage(null)

    try {
      await setPairingPreference(
        householdId,
        selectedDish.key,
        [],
        null,
      )
      setDishes((current) =>
        current.map((dish) =>
          dish.key === selectedDish.key
            ? { ...dish, preference: null }
            : dish,
        ),
      )
      setPreferredColors([])
      setPreferredStyle(null)
      setRememberPreference(false)
      setExpanded(null)
      if (dishAttributes) {
        setSubmitted({ dish: selectedDish.key, attributes: dishAttributes, colors: [], style: null })
      }
      setMessage(t("Your saved defaults were removed."))
    } catch (caughtError: unknown) {
      setError(
        caughtError instanceof Error
          ? caughtError.message
          : "Unable to remove pairing preferences",
      )
    } finally {
      setSaving(false)
    }
  }

  async function saveFeedback(
    projectionId: string,
    verdict: PairingVerdict,
  ) {
    if (!isOnline) {
      return
    }

    setBusyFeedback(`${projectionId}:${verdict}`)
    setError(null)
    setMessage(null)

    try {
      await reviewPairingSuggestion(projectionId, verdict)
      setResponse(null)
      library.refresh()
      setAttempt((value) => value + 1)
      setMessage(
        t("Your feedback was saved and will refine future results for this dish."),
      )
    } catch (caughtError: unknown) {
      setError(
        caughtError instanceof Error
          ? caughtError.message
          : "Unable to save pairing feedback",
      )
    } finally {
      setBusyFeedback(null)
    }
  }

  return (
    <main className="pairing-view">
      {movement && active && <MovementSheet key={JSON.stringify([householdId, userId])} intent={movement} close={() => launch(undefined)}
        householdId={householdId} userId={userId} deviceId={deviceId} canManage={canManageInventory} isOnline={isOnline} />}
      <header className="dinner-heading"><h1>{t("Food pairing")}</h1></header>
      <CellarPicker locations={stock.locations} />
      <MovementLinks allocations={stock.allocations} launch={launch} />
      {stock.error && <Notice role="alert" tone="error">{t("Stock unavailable")}</Notice>}

      {!isOnline ? (
        <Notice tone="warning">{t("Pairing advice requires a connection. Inventory remains available offline.")}</Notice>
      ) : null}

      {isLoading ? (
        <Notice role="status">{t("Loading reviewed dish profiles…")}</Notice>
      ) : null}

      {error ? (
        <Notice role="alert" tone="error">
          {t(error)}
        </Notice>
      ) : null}

      {message ? (
        <Notice role="status" tone="success">
          {message}
        </Notice>
      ) : null}

      {isOnline && !evidenceAvailable && (library.limited ? (
        <Notice role="status" tone="warning">
          {t("Pairing temporarily unavailable. Retrying automatically.")}
          <button type="button" onClick={library.refresh}>{t("Retry")}</button>
          <details><summary>{t("Details")}</summary>{t("Documentary authorization needs to be refreshed.")}</details>
        </Notice>
      ) : <Notice role="status">{t("Checking access…")}</Notice>)}
      {evidenceAvailable && (failed || failedLoad === profileRequest || referencesFailed === referenceRequest) &&
        <Notice role="alert" tone="error">
          {failed ? t("Unable to compare these bottles. Please try again.") : referencesFailed === referenceRequest ? t("Unable to load documented dishes.") : t("Unable to load pairing dishes")}
          <button type="button" onClick={() => setAttempt((n) => n + 1)}>{t("Retry")}</button>
        </Notice>}

      {!isLoading && evidenceAvailable && failedLoad !== profileRequest && !error && visibleDishes.length === 0 ? (
        <Notice tone="warning">{t("Dish profiles are temporarily unavailable.")}</Notice>
      ) : null}

      {
        <form className="pairing-builder dinner-builder" onSubmit={(event) => void findPairings(event)}>
          <DishSearch groups={groupedDishes} selected={selectedOption} onSelect={chooseOption} disabled={saving}
            query={dishQuery} onQueryChange={(value) => { setDishQuery(value); if (originWineId) chooseOption(null) }}
            incomplete={!evidenceAvailable || referencesLoaded !== referenceRequest || loaded !== profileRequest} />
          {selectedDish && dishAttributes &&
          <details className="dinner-preferences" key={selectedDish.key}
            open={selectedDish.key === "custom-dish" ? true : undefined}>
            <summary>{t("Preferences and preparation")}</summary>
            <p>{t(selectedDish.description)}</p>
            <fieldset className="pairing-builder__preferences" disabled={saving}>
              <legend>{t("Wine preferences")}<span>{t("(optional)")}</span>
              </legend>
              <p>{t("Leave these open to consider every compatible bottle in your cellar.")}</p>
              <div className="pairing-builder__colors">
                <span>{t("Wine colors")}</span>
                <div>
                  {COLOR_OPTIONS.map((option) => (
                    <label key={option.value}>
                      <input
                        disabled={saving}
                        checked={preferredColors.includes(option.value)}
                        onChange={() => toggleColor(option.value)}
                        type="checkbox"
                      />
                      {t(option.label)}
                    </label>
                  ))}
                </div>
              </div>
              <label className="pairing-builder__style">{t("Preferred style")}<select
                  disabled={saving}
                  onChange={(event) => {
                    setFiltersTouched(true)
                    setPreferredStyle(
                      (event.target.value || null) as PairingStyle | null,
                    )
                    setSubmitted(null)
                  }}
                  value={preferredStyle ?? ""}
                >
                  <option value="">{t("No style preference")}</option>
                  {STYLE_OPTIONS.map((option) => (
                    <option key={option.value} value={option.value}>
                      {t(option.label)} — {t(option.description)}
                    </option>
                  ))}
                </select>
              </label>
            </fieldset>

          <details
            className="pairing-builder__details"
            key={selectedDish.key}
            open={selectedDish.key === "custom-dish" ? true : undefined}
          >
            <summary>{t("Adjust ingredients and preparation")}</summary>
            <p>{t("The selected dish is only a starting point. Change what matters for your actual recipe.")}</p>
            <div className="pairing-builder__sliders">
              {PAIRING_ATTRIBUTE_KEYS.map((key) => (
                <label key={key}>
                  <span>
                    <strong>{t(ATTRIBUTE_LABELS[key].label)}</strong>
                    <small>{t(ATTRIBUTE_LABELS[key].description)}</small>
                  </span>
                  <input
                    disabled={saving}
                    aria-label={t(ATTRIBUTE_LABELS[key].label)}
                    max="5"
                    min="0"
                    onChange={(event) =>
                      changeAttribute(key, Number(event.target.value))
                    }
                    step="1"
                    type="range"
                    value={dishAttributes[key]}
                  />
                  <output>{dishAttributes[key]} / 5</output>
                </label>
              ))}
            </div>
          </details>

          <div className="pairing-builder__actions">
            <label>
              <input
                disabled={saving}
                checked={rememberPreference}
                onChange={(event) =>
                  setRememberPreference(event.target.checked)
                }
                type="checkbox"
              />{t("Remember color and style for this dish")}</label>
            <div>
              {selectedDish.preference ? (
                <button
                  disabled={!isOnline || isSearching}
                  onClick={() => void forgetPreference()}
                  type="button"
                >{t("Forget saved defaults")}</button>
              ) : null}
            </div>
          </div>
          </details>}
          {selectedUnscored && <details className="dinner-preferences">
            <summary>{t("Wine preferences")}</summary>
            <div className="pairing-builder__colors">{COLOR_OPTIONS.map((option) => <label key={option.value}>
              <input checked={preferredColors.includes(option.value)} onChange={() => toggleColor(option.value)} type="checkbox" />
              {t(option.label)}
            </label>)}</div>
          </details>}
          {selectedDish && (!submitted || rememberPreference) &&
            <button type="submit" className="dinner-primary" disabled={!isOnline || isSearching || !scopeAvailable}>
              {t("Find bottles")}
            </button>}
        </form>
      }

      {selectedReferenceOnly && <section className="pairing-results" aria-label={t("Shared preparation")}>
        <h2>{selectedOption?.name}</h2>
        <p>{t("No documented wine pairing is available for this preparation yet.")}</p>
      </section>}
      {generationMismatch && <Notice tone="warning">{t("Pairing evidence changed. Please compare again.")}
        <button type="button" onClick={() => setAttempt((n) => n + 1)}>{t("Retry")}</button>
      </Notice>}
      {editorialReference && unscoredFailed === unscoredKey && <Notice role="alert" tone="error">
        {t("Unable to load documented pairings. Please try again.")}
        <button type="button" onClick={() => setAttempt((n) => n + 1)}>{t("Retry")}</button>
      </Notice>}
      {unscored && (selectedUnscored || visibleUnscored.length > 0 || visibleWarnings.length > 0) && <section className="pairing-results" aria-label={t("Documented pairings")}>
        <h2>{selectedOption?.name}</h2>
        <p>{t("Documented suggestion · no score")}</p>
        {selectedUnscored && unscored.originReason && originWineId && !originChanging && stock.catalog && matchesDisplayedWine(
          stock.catalog.find((wine) => wine.id === originWineId) as WineCatalogEntry | undefined,
          unscored.originWineIdentity, unscored.originWineEditToken, library.identity_tokens?.[originWineId]) &&
          <p role="status">{t(originMessages[unscored.originReason] ?? "Availability could not be determined")}</p>}
        {originChanging && <Notice role="status">{t("Stock is changing; check again after synchronization.")}</Notice>}
        {selectedUnscored && unscoredMatches.length === 0 && <Notice tone="warning">{t(unscored.suggestions.length > 0
          ? "These bottles are no longer available here. Check stock before comparing again."
          : "No positive documented suggestion in the selected cellars.")}</Notice>}
        <ol className="dinner-matches">{visibleUnscored.map(({ suggestion, positions, elsewhere }) =>
          <li className="dinner-match" key={suggestion.wineId}>
            <MaturityBadge item={suggestion.maturity} dinner isOnline={isOnline} />
            <button className="dinner-title" id={"documented-wine-" + suggestion.wineId} type="button"
              onClick={() => onOpenWine(suggestion.wineId)}><WineIdentity wine={positions[0].holding} /></button>
            <div className="dinner-positions">{positions.map(({ holding, place }) => <div key={holding.id} className="dinner-position">
              <div className="dinner-place"><strong>{place}</strong><span>{formatLocalizedNumber(holding.quantity, language)} {t(holding.quantity === 1 ? "bottle" : "bottles")}</span></div>
              {canManageInventory && scopeAvailable && stock.locationsById.has(holding.location_id) &&
                <PositionActions describedBy={"documented-wine-" + suggestion.wineId} row={holding}
                  location={stock.locationsById.get(holding.location_id)!} deviceId={deviceId} userId={userId} launch={launch} />}
            </div>)}{elsewhere > 0 && <small>{t("{count} elsewhere", { count: String(elsewhere) })}</small>}</div>
            <details className="dinner-explanation"><summary>{t("Why this wine?")}</summary>
              <DocumentedPairingReasons pairing={{ polarity: "positive", evidence: suggestion.evidence }} />
            </details>
          </li>)}</ol>
        {visibleWarnings.map((warning) => <details className="dinner-explanation" key={warning.wineId}>
            <summary>{warning.producer} · {warning.cuvee} — {t(warning.pairing.polarity === "avoid" ? "Pairing discouraged" : "Conflicting pairing evidence")}</summary>
            <DocumentedPairingReasons pairing={warning.pairing} />
          </details>)}
      </section>}

      {isSearching && <Notice role="status">{t("Comparing bottles…")}</Notice>}

      {result ? (
        <section
          aria-labelledby="pairing-results-heading"
          className="pairing-results"
        >
          <h2 id="pairing-results-heading">{t(result.dish.name)}</h2>
          {originWineId && originFailed === originKey && <Notice tone="warning">{t("Unable to explain this wine right now.")}</Notice>}
          {originWineId && originChanging && <Notice role="status">{t("Stock is changing; check again after synchronization.")}</Notice>}
          {originWineId && scoredOrigin && result.originGeneration !== scoredOrigin.generation &&
            <Notice tone="warning">{t("Pairing evidence changed. Please compare again.")}
              <button type="button" onClick={() => setAttempt((n) => n + 1)}>{t("Retry")}</button>
            </Notice>}
          {originWineId && scoredOrigin?.reason && result.originGeneration === scoredOrigin.generation && !originChanging && stock.catalog && matchesDisplayedWine(
            stock.catalog.find((wine) => wine.id === originWineId) as WineCatalogEntry | undefined,
            scoredOrigin.wineIdentity, scoredOrigin.wineEditToken, library.identity_tokens?.[originWineId]) &&
            <p role="status">{t(originMessages[scoredOrigin.reason] ?? "Availability could not be determined")}
              {scoredOrigin.reason === "available" && result.originDecision?.wineId === originWineId &&
                result.originDecision.maturity.asOfDate === date && matchesDisplayedWine(
                  stock.catalog.find((wine) => wine.id === originWineId) as WineCatalogEntry | undefined,
                  result.originDecision.maturity.wineIdentity, result.originDecision.maturity.wineEditToken, library.identity_tokens?.[originWineId]) &&
                (result.originDecision.suitable
                  ? result.originDecision.rank != null && result.originDecision.rank > limit && <> · {t("Ranked below the displayed suggestions.")}</>
                  : <> · {t("The wine is not a suitable structural match for this preparation.")}</>)}</p>}

          {matches.length > 0 && matches.length === result.suggestions.length && result.totalCount > matches.length &&
            <small>{t("{count} of {total} matches", { count: String(matches.length), total: String(result.totalCount) })}</small>}
          {result.unavailableProfiles > 0 && <small>{t("{count} wines without a profile", { count: String(result.unavailableProfiles) })}</small>}
          {result.suggestions.length > 0 && !matches.length &&
            <Notice tone="warning">{t("These bottles are no longer available here. Check stock before comparing again.")}</Notice>}
          {result.status === "preparing" ? (
            <Notice role="status">{t("Wine profiles are still being prepared. Try again shortly.")}</Notice>
          ) : null}

          {result.status === "not-assessed" ? (
            <Notice tone="warning">{result.stockWines === 0 ? t("No bottles in the selected cellars.") : t("No matching wine profile is available yet.")}</Notice>
          ) : null}

          {result.status === "no-suitable-wine" ? (
            <Notice tone="warning">{t("No suitable match in these cellars.")}</Notice>
          ) : null}

          {rejected && (result.suggestions.length === 0 || ["avoid", "conflict"].includes(rejected.structuredPairing?.polarity ?? "")) ? (
            <details className="pairing-results__rejected">
              <summary>{t(rejected.structuredPairing?.polarity === "avoid" ? "Pairing discouraged" :
                rejected.structuredPairing?.polarity === "conflict" ? "Conflicting pairing evidence" : "Why the closest bottle was rejected")}</summary>
              <strong>
                {rejected.producer} — {rejected.cuvee}{" "}
                {rejected.vintage ?? "NV"}
              </strong>
              <p>{t(rejected.scoreLabel)}</p>
              <DocumentedPairingReasons pairing={rejected.structuredPairing} />
              <ul>
                {rejected.cautions.map((caution) => (
                  <li key={caution}>{t(caution)}</li>
                ))}
              </ul>
            </details>
          ) : null}

          {matches.length > 0 ? (
            <ol className="dinner-matches">
              {visibleMatches.map(({ suggestion, positions, elsewhere }) => {
                const stored = shared ? cached.get(suggestion.wineId) : suggestion.maturity
                const decision = evidenceAvailable || stored?.offlineAllowed === true ? stored : undefined
                const prior = suggestion.maturity
                const sameTiming = Boolean(decision && prior && decision.state === prior.state &&
                  decision.firstTrialYear === prior.firstTrialYear && decision.bestStartYear === prior.bestStartYear &&
                  decision.bestEndYear === prior.bestEndYear &&
                  (!decision.decisionVersion || !prior.decisionVersion || decision.decisionVersion === prior.decisionVersion))
                const current = (text: string) => sameTiming || !timingReasons.has(text)
                const reasons = suggestion.reasons.filter(current)
                const cautions = suggestion.cautions.filter(current)
                return <li className="dinner-match" key={suggestion.projectionId} data-maturity={decision?.state ?? "unknown"}>
                  <MaturityBadge item={decision} dinner isOnline={isOnline} />
                  <button className="dinner-title" id={"meal-wine-" + suggestion.wineId} type="button" onClick={() => onOpenWine(suggestion.wineId)}>
                    <WineIdentity wine={positions[0].holding} />
                  </button>
                  {suggestion.structuredPairing && ["avoid", "conflict"].includes(suggestion.structuredPairing.polarity) &&
                    <p role="status">{t(suggestion.scoreLabel)}</p>}
                  <div className="dinner-positions">
                    {positions.map(({ holding, place }) => <div key={holding.id} className="dinner-position">
                      <div className="dinner-place">
                        <strong>{place}</strong>
                        <span>{formatLocalizedNumber(holding.quantity, language)} {holding.quantity === 1 ? t("bottle") : t("bottles")}</span>
                      </div>
                      {canManageInventory && scopeAvailable && stock.locationsById.has(holding.location_id) &&
                        <PositionActions describedBy={"meal-wine-" + suggestion.wineId} row={holding}
                          location={stock.locationsById.get(holding.location_id)!} deviceId={deviceId}
                          userId={userId} launch={launch} />}
                    </div>)}
                    {elsewhere > 0 && <small>{t("{count} elsewhere", { count: String(elsewhere) })}</small>}
                  </div>
                  <details className="dinner-explanation">
                    <summary>{t("Why this wine?")}</summary>
                    <strong>{t(suggestion.scoreLabel)}</strong> · <small>{t(suggestion.confidenceLabel + " confidence")}</small>
                    {decision?.bestStartYear != null && decision.bestEndYear != null &&
                      <p>{t(decision.effectiveSource === "manual" ? "Manual optimum" : "Estimated optimum")}{" "}
                        {decision.bestStartYear === decision.bestEndYear ? decision.bestEndYear : `${decision.bestStartYear}–${decision.bestEndYear}`}
                      </p>}
                  <div className="pairing-result-card__body">
                    <div>
                      <DocumentedPairingReasons pairing={suggestion.structuredPairing} />
                      {reasons.length > 0 && <>
                        <h4>{t("Why it works")}</h4>
                        <ul>
                          {reasons.map((reason) => <li key={reason}>{t(reason)}</li>)}
                        </ul>
                      </>}
                      {suggestion.libraryStructure ? <p>
                        {t(suggestion.libraryStructure.published
                          ? "Pairing score uses a published shared structure."
                          : "Pairing score uses a shared editorial structure estimate.")}
                        {suggestion.libraryStructure.sourceProfiles.length
                          ? <small> · {t("Sources")}: {suggestion.libraryStructure.sourceProfiles.join(", ")}</small> : null}
                        {suggestion.libraryStructure.conflictingFields.length
                          ? <small> · {t("Some shared traits conflict; fallback values were used.")}</small> : null}
                      </p> : null}
                      {(suggestion.editorialPairing ?? []).map((advice, index) => <p key={`${advice.scope}-${index}`}>
                        <strong>{t(advice.published ? "Published reference" : "General shared editorial pairing advice")}: </strong>{advice.text}
                        {advice.language && !advice.language.toLowerCase().startsWith(language.toLowerCase())
                          ? ` ${t("No translation is available in your language. The original is shown.")}` : null}
                        {advice.sources.length ? <small> · {t("Sources")}: {advice.sources.join(", ")}</small> : null}
                      </p>)}
                    </div>
                    {cautions.length > 0 ? (
                      <div>
                        <h4>{t("Keep in mind")}</h4>
                        <ul>
                          {cautions.map((caution) => (
                            <li key={caution}>{t(caution)}</li>
                          ))}
                        </ul>
                      </div>
                    ) : null}
                  </div>

                  <div className="pairing-result-card__feedback">
                    <span>{t("Would this work for you?")}</span>
                    <div>
                      {(
                        ["useful", "questionable", "wrong"] as const
                      ).map((verdict) => (
                        <button
                          aria-pressed={
                            suggestion.feedbackVerdict === verdict
                          }
                          disabled={
                            !isOnline || busyFeedback !== null
                          }
                          key={verdict}
                          onClick={() =>
                            void saveFeedback(
                              suggestion.projectionId,
                              verdict,
                            )
                          }
                          type="button"
                        >
                          {busyFeedback ===
                          `${suggestion.projectionId}:${verdict}`
                            ? t("Saving…")
                            : t(feedbackLabel(verdict))}
                        </button>
                      ))}
                    </div>
                  </div>
                  </details>
                </li>
              })}
            </ol>
          ) : null}
        </section>
      ) : null}
      {evidenceAvailable && hasMoreCards && <button className="dinner-more" type="button"
        onClick={() => setExpanded({ scope: cellarIds, limit: limit + 3 })}>{t("Show more wines")}</button>}
    </main>
  )
}
