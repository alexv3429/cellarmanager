import { matchesDisplayedWine } from "../data/wineIdentityGuard"
import type { WineCatalogEntry } from "../data/wineCatalog"
import {
  type FormEvent,
  useEffect,
  useEffectEvent,
  useMemo,
  useState,
} from "react"

import { WineIdentity } from "./WineIdentity"
import {
  PAIRING_ATTRIBUTE_KEYS,
  getPairingDishProfiles,
  getDinnerPairings,
  reviewPairingSuggestion,
  setPairingPreference,
  type PairingAttributes,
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
import { DishSearch } from "./DishSearch"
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
  const [dishQuery, setDishQuery] = useState("")
  const [dishAttributes, setDishAttributes] =
    useState<PairingAttributes | null>(null)
  const [preferredColors, setPreferredColors] =
    useState<string[]>([])
  const [preferredStyle, setPreferredStyle] =
    useState<PairingStyle | null>(null)
  const [rememberPreference, setRememberPreference] =
    useState(false)
  const { cellarIds } = useDinner()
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
  const [submitted, setSubmitted] = useState<{
    dish: string; attributes: PairingAttributes; colors: string[]; style: PairingStyle | null
  } | null>(null)
  const [response, setResponse] = useState<{
    key: string
    value: PairingResult & { totalCount: number }
  } | null>(null)
  const [attempt, setAttempt] = useState(0)
  const [connection, setConnection] = useState({ online: isOnline, epoch: 0 })
  if (connection.online !== isOnline) {
    setConnection({ online: isOnline, epoch: connection.epoch + (isOnline ? 1 : 0) })
  }
  const profileRequest = JSON.stringify([userId, householdId, connection.epoch, attempt, pairingVersion, date])
  const [loaded, setLoaded] = useState<string | null>(null)
  const [failedLoad, setFailedLoad] = useState<string | null>(null)
  const isLoading = isOnline && loaded !== profileRequest && failedLoad !== profileRequest
  const visibleDishes = loaded === profileRequest ? (evidenceAvailable ? dishes : dishes.filter(dish => dish.offlineAllowed === true)) : []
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
  const key = JSON.stringify([userId, householdId, cellarIds, submitted, date, revision, stockVersion, limit, attempt, connection.epoch, pairingVersion, evidenceSession.epoch])
  const result = active && scopeAvailable && response?.key === key && (evidenceAvailable ||
    (response.value.suggestions.length > 0 && response.value.suggestions.every(suggestion => suggestion.offlineAllowed === true)))
    ? response.value : null
  const candidate = result?.bestRejected
  const rejected = evidenceAvailable && candidate && candidate.maturity?.wineId === candidate.wineId && candidate.maturity.asOfDate === date && stock.catalog && matchesDisplayedWine(
    stock.catalog.find(row => row.id === candidate.wineId) as WineCatalogEntry | undefined,
    candidate.maturity?.wineIdentity, candidate.maturity?.wineEditToken, library.identity_tokens?.[candidate.wineId],
  ) && stock.holdings.some(row => row.wine_id === candidate.wineId && row.authoritative_quantity > 0 && row.quantity > 0 &&
    !row.recheck_required && stock.locationsById.has(row.location_id) && (!cellarIds.length || cellarIds.includes(stock.locationsById.get(row.location_id)?.cellar_id ?? "")))
    ? candidate : null
  const failed = failedSearch === key
  const isSearching = saving || Boolean(active && evidenceAvailable && submitted && scopeAvailable && !result && !failed)
  const matches = useMemo(() => result ? livePairings(result.suggestions.filter(suggestion => evidenceAvailable || suggestion.offlineAllowed === true),
    stock.holdings, stock.locationsById, cellarIds) : [],
    [result, stock.holdings, stock.locationsById, cellarIds, evidenceAvailable])
  const rememberMatches = useEffectEvent((value: PairingResult, ticket: number) => {
    // Apply the same identity checks before publishing to the shared cache
    // as when rendering a suggestion. The server and local stock can differ.
    const live = livePairings(value.suggestions, stock.holdings, stock.locationsById, cellarIds)
    remember(live.flatMap(({ suggestion }) => suggestion.maturity ? [suggestion.maturity] : []), ticket)
  })
  // A changed scope starts a new server ranking. Late responses may never
  // restore an older selection, even if they arrive after a second search.
  useEffect(() => {
    if (!active || !evidenceAvailable || !submitted || !scopeAvailable) return
    let cancelled = false
    const ticket = beginRead()
    void getDinnerPairings(householdId, submitted.dish, submitted.attributes, submitted.colors,
      submitted.style, cellarIds, limit).then((value) => {
        if (cancelled) return
        const mismatched = value.suggestions.filter((wine) => wine.maturity?.asOfDate !== date || (stock.catalog && !matchesDisplayedWine(
          stock.catalog.find(row => row.id === wine.wineId) as WineCatalogEntry | undefined,
          wine.maturity?.wineIdentity, wine.maturity?.wineEditToken, library.identity_tokens?.[wine.wineId],
        )))
        if (mismatched.length) {
          forget(mismatched.map(wine => wine.wineId), ticket)
          throw new Error("Incomplete or mismatched pairing results")
        }
        rememberMatches(value, ticket)
        setResponse({ key, value })
        setFailedSearch(null)
      }).catch((failure) => {
        if (cancelled) return
        rejectRead(failure, ticket)
        setResponse(null)
        setFailedSearch(key)
      })
    return () => { cancelled = true }
  }, [active, evidenceAvailable, submitted, householdId, cellarIds, key, date, scopeAvailable, limit, beginRead, rejectRead, forget])

  const selectedDish = useMemo(
    () => visibleDishes.find((dish) => dish.key === selectedDishKey) ?? null,
    [visibleDishes, selectedDishKey],
  )
  const groupedDishes = useMemo(() => {
    const byKey = new Map(visibleDishes.map((dish) => [dish.key, dish]))
    const groupedKeys = new Set<string>(
      DISH_GROUPS.flatMap((group) => group.keys),
    )
    const groups = DISH_GROUPS.map((group) => ({
      dishes: group.keys
        .map((key) => byKey.get(key))
        .filter((dish): dish is PairingDishProfile => Boolean(dish)),
      label: group.label,
    })).filter((group) => group.dishes.length > 0)
    const otherDishes = visibleDishes.filter(
      (dish) => !groupedKeys.has(dish.key),
    )
    const advancedGroup = groups.find(
      (group) => group.label === "Advanced",
    )
    const standardGroups = groups.filter(
      (group) => group.label !== "Advanced",
    )

    return [
      ...standardGroups,
      ...(otherDishes.length > 0
        ? [{ dishes: otherDishes, label: "Other" }]
        : []),
      ...(advancedGroup ? [advancedGroup] : []),
    ]
  }, [visibleDishes])

  useEffect(() => {
    if (!isOnline) return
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
  }, [householdId, isOnline, profileRequest, beginRead, rejectRead])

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
    const initial = initialDishState(dish)
    setDishAttributes(initial.attributes)
    setPreferredColors(initial.colors)
    setPreferredStyle(initial.style)
    setSubmitted(dish.key === "custom-dish" ? null : { dish: dish.key, ...initial })
  }

  function changeAttribute(
    key: PairingAttributeKey,
    value: number,
  ) {
    setDishAttributes((current) =>
      current ? { ...current, [key]: value } : current,
    )
    setSubmitted(null)
  }

  function toggleColor(color: string) {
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

      {isOnline && !evidenceAvailable && <Notice role="status" tone="warning">
        {t("Documentary authorization needs to be refreshed.")}
        <button type="button" onClick={library.refresh}>{t("Retry")}</button>
      </Notice>}
      {isOnline && (failed || failedLoad === profileRequest) &&
        <Notice role="alert" tone="error">
          {failed ? t("Unable to compare these bottles. Please try again.") : t("Unable to load pairing dishes")}
          <button type="button" onClick={() => setAttempt((n) => n + 1)}>{t("Retry")}</button>
        </Notice>}

      {!isLoading && isOnline && failedLoad !== profileRequest && !error && visibleDishes.length === 0 ? (
        <Notice tone="warning">{t("Dish profiles are temporarily unavailable.")}</Notice>
      ) : null}

      {
        <form className="pairing-builder dinner-builder" onSubmit={(event) => void findPairings(event)}>
          <DishSearch groups={groupedDishes} selected={selectedDish} onSelect={chooseDish} disabled={saving}
            query={dishQuery} onQueryChange={setDishQuery} />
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
          {selectedDish && (!submitted || rememberPreference) &&
            <button type="submit" className="dinner-primary" disabled={!isOnline || isSearching || !scopeAvailable}>
              {t("Find bottles")}
            </button>}
        </form>
      }

      {isSearching && <Notice role="status">{t("Comparing bottles…")}</Notice>}

      {result ? (
        <section
          aria-labelledby="pairing-results-heading"
          className="pairing-results"
        >
          <h2 id="pairing-results-heading">{t(result.dish.name)}</h2>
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

          {rejected && result.suggestions.length === 0 ? (
            <details className="pairing-results__rejected">
              <summary>{t("Why the closest bottle was rejected")}</summary>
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
              {matches.map(({ suggestion, positions, elsewhere }) => {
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
          {isOnline && result.totalCount > limit && <button className="dinner-more" type="button"
            onClick={() => setExpanded({ scope: cellarIds, limit: limit + 3 })}>{t("Show more wines")}</button>}
        </section>
      ) : null}
    </main>
  )
}
