import type { WineCatalogEntry } from "../data/wineCatalog"
import { matchesDisplayedWine } from "../data/wineIdentityGuard"
import { accessDenied, useMaturitySnapshot } from "./useMaturity"
import { type FormEvent, useEffect, useLayoutEffect, useRef, useState } from "react"

import {
  clearWineServingOverride,
  deleteWineObservation,
  getWinePersonalGuidance,
  saveWineObservation,
  saveWineServingOverride,
  type WineObservation,
  type WineObservationMaturity,
  type WineObservationPairingVerdict,
  type WineObservationType,
  type WineObservationVisibility,
  type WinePersonalGuidance,
  type WineServingMethod,
} from "../data/winePersonalGuidance"
import { Notice } from "./Notice"
import { useLanguage } from "../i18n/useLanguage"
import { formatLegacyGuidanceNote } from "../i18n/legacyGuidanceNote"
import { formatLocalizedDate } from "../i18n/formatting"
import type { WineKnowledgeItem } from "../data/wineLibraryKnowledge"
import { useLibrary } from "./useLibrary"
import { useMaturityRevision } from "./useMaturity"

interface WinePersonalGuidancePanelProps {
  householdId?: string
  userId?: string
  displayedWine?: WineCatalogEntry
  canManageCellar?: boolean
  referenceKnowledge?: WineKnowledgeItem[]
  isOnline: boolean
  wineId: string
  identityKey?: string | null
}

const OBSERVATION_TYPES: Array<{
  label: string
  value: WineObservationType
}> = [
  { label: "Tasting note", value: "tasting" },
  { label: "Producer guidance", value: "producer-guidance" },
  { label: "Maturity observation", value: "maturity" },
  { label: "Food pairing", value: "pairing" },
  { label: "Storage note", value: "storage" },
  { label: "Other", value: "other" },
]

const MATURITY_OPTIONS: Array<{
  label: string
  value: WineObservationMaturity
}> = [
  { label: "Too young / closed", value: "too-young" },
  { label: "Youthful but approachable", value: "youthful" },
  { label: "Ready", value: "ready" },
  { label: "Declining", value: "declining" },
  { label: "Past its best", value: "past" },
]

const PAIRING_OPTIONS: Array<{
  label: string
  value: WineObservationPairingVerdict
}> = [
  { label: "Excellent", value: "excellent" },
  { label: "Good", value: "good" },
  { label: "Neutral", value: "neutral" },
  { label: "Poor", value: "poor" },
]

const SERVING_METHODS: Array<{
  label: string
  value: WineServingMethod
}> = [
  { label: "Serve directly", value: "none" },
  { label: "Open ahead", value: "open-ahead" },
  { label: "Decant", value: "decant" },
  { label: "Gentle decant for sediment", value: "gentle-decant" },
]

function localToday(): string {
  const date = new Date()
  const year = date.getFullYear()
  const month = String(date.getMonth() + 1).padStart(2, "0")
  const day = String(date.getDate()).padStart(2, "0")
  return `${year}-${month}-${day}`
}

function observationTypeLabel(value: WineObservationType): string {
  return (
    OBSERVATION_TYPES.find((option) => option.value === value)?.label ?? value
  )
}

function maturityLabel(value: WineObservationMaturity): string {
  return MATURITY_OPTIONS.find((option) => option.value === value)?.label ?? value
}

function pairingLabel(value: WineObservationPairingVerdict): string {
  return PAIRING_OPTIONS.find((option) => option.value === value)?.label ?? value
}

function servingMethodLabel(value: WineServingMethod): string {
  return SERVING_METHODS.find((option) => option.value === value)?.label ?? value
}

function optionalRating(form: FormData, name: string): number | null {
  const raw = String(form.get(name) ?? "")
  if (raw.length === 0) {
    return null
  }
  const value = Number(raw)
  if (!Number.isInteger(value) || value < 1 || value > 5) {
    throw new Error("Structure ratings must be between 1 and 5")
  }
  return value
}

function requiredNumber(form: FormData, name: string): number {
  const value = Number(form.get(name))
  if (!Number.isFinite(value)) {
    throw new Error("Enter valid serving values")
  }
  return value
}

function ratingSummary(observation: WineObservation): string[] {
  return [
    ["Body", observation.ratings.body],
    ["Acidity", observation.ratings.acidity],
    ["Tannin", observation.ratings.tannin],
    ["Freshness", observation.ratings.freshness],
  ]
    .filter((entry): entry is [string, number] => entry[1] !== null)
    .map(([label, value]) => `${label} ${value}/5`)
}

export function WinePersonalGuidancePanel(props: WinePersonalGuidancePanelProps) {
  return <PersonalGuidance key={props.wineId} {...props} />
}

function PersonalGuidance({
  householdId = "",
  userId,
  displayedWine,
  canManageCellar = false,
  referenceKnowledge = [],
  isOnline,
  wineId,
  identityKey = "",
}: WinePersonalGuidancePanelProps) {
  const { language, t } = useLanguage()
  const library = useLibrary()
  const sourceCurrent = library.authorizationCurrent !== false && !library.limited
  const [sourceSession, setSourceSession] = useState({ current: sourceCurrent, epoch: 0 })
  if (sourceSession.current !== sourceCurrent) {
    setSourceSession({ current: sourceCurrent, epoch: sourceSession.epoch + (sourceCurrent ? 1 : 0) })
  }
  const { invalidate } = useMaturitySnapshot(householdId, userId)
  const version = JSON.stringify([library.version, library.pairing_version, library.wines[wineId]?.version,
    library.maturity_versions?.[wineId], library.identity_tokens?.[wineId]])
  const revision = useMaturityRevision()
  const identity = identityKey === null ? null : JSON.stringify([identityKey, version, revision, sourceSession.epoch])
  const [loaded, setLoaded] = useState<{ data: WinePersonalGuidance; identity: string | null; identityKey: string | null } | null>(null)
  const [refresh, reload] = useState(0)
  const [servingDraft, setServingDraft] = useState<{ scope: string; fields: Record<string, string> } | null>(null)
  const [draft, setDraft] = useState<Record<string, string>>({})
  const [draftIdentity, setDraftIdentity] = useState<string | null>(null)
  const wineIdentity = displayedWine ? JSON.stringify([displayedWine.id, displayedWine.producer, displayedWine.cuvee,
    displayedWine.vintage, displayedWine.format_ml, displayedWine.color, displayedWine.sweetness_category,
    displayedWine.appellation, displayedWine.area, displayedWine.classification, displayedWine.wine_reference_type,
    displayedWine.wine_reference_id, displayedWine.country, displayedWine.vineyard, displayedWine.grape_composition,
    displayedWine.alcohol_percent, displayedWine.merged_into_wine_id]) : wineId
  const servingScope = JSON.stringify([userId, householdId, wineId, wineIdentity, library.identity_tokens?.[wineId]])
  const servingFields = servingDraft?.scope === servingScope ? servingDraft.fields : {}
  const permissionEpoch = useRef(0)
  const deniedSession = useRef(false)
  const currentVersion = identity !== null && loaded?.identity === identity
  const result = isOnline && identityKey !== null && loaded?.identityKey === identityKey && loaded.data.wineId === wineId &&
    (!displayedWine || matchesDisplayedWine(displayedWine, loaded.data.wineIdentity, loaded.data.wineEditToken, library.identity_tokens?.[wineId])) ? loaded.data : null
  const current = currentVersion && result !== null
  const activeVersion = useRef(identity)
  useLayoutEffect(() => { activeVersion.current = identity }, [identity])
  const [finished, setFinished] = useState<{ identity: string | null; refresh: number; failure?: string }>()
  const isLoading = isOnline && sourceCurrent && (finished?.refresh !== refresh || finished.identity !== identity)
  const [busyAction, setBusyAction] = useState<string | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [message, setMessage] = useState<string | null>(null)
  const [editingObservation, setEditingObservation] =
    useState<WineObservation | null>(null)
  const [isAddingObservation, setIsAddingObservation] = useState(false)
  const [observationType, setObservationType] =
    useState<WineObservationType>("tasting")

  useEffect(() => {
    if (!isOnline || !sourceCurrent || identity === null) return
    let cancelled = false
    const epoch = permissionEpoch.current
    void getWinePersonalGuidance(wineId)
      .then((nextResult) => {
        if (!cancelled && epoch === permissionEpoch.current) {
          deniedSession.current = false
          setLoaded({ data: nextResult, identity, identityKey })
          setFinished({ identity, refresh })
        }
      })
      .catch((caughtError: unknown) => {
        if (!cancelled && epoch === permissionEpoch.current) {
          deny(caughtError)
          setFinished({ identity, refresh, failure: caughtError instanceof Error
            ? caughtError.message : "Unable to load notes and serving guidance" })
        }
      })

    return () => {
      cancelled = true
    }
  }, [isOnline, sourceCurrent, wineId, identity, identityKey, refresh])

  function deny(error: unknown) {
    if (!accessDenied(error)) return
    permissionEpoch.current += 1
    if (!deniedSession.current) {
      deniedSession.current = true
      invalidate()
      library.refresh()
    }
    setLoaded(null)
    setServingDraft(null)
    setDraft({})
    setDraftIdentity(null)
    setEditingObservation(null)
    setIsAddingObservation(false)
  }

  function setResult(data: WinePersonalGuidance, epoch: number) {
    if (epoch !== permissionEpoch.current) return false
    // A personal note can finish while shared evidence is withdrawn. Refetch
    // it without reviving the serving advice from the earlier version.
    if (activeVersion.current !== identity) reload((value) => value + 1)
    else setLoaded({ data, identity, identityKey })
    return true
  }

  function beginObservation(observation: WineObservation | null) {
    setError(null)
    setMessage(null)
    setDraft({})
    setDraftIdentity(wineIdentity)
    setEditingObservation(observation)
    setObservationType(observation?.type ?? "tasting")
    setIsAddingObservation(observation === null)
  }

  function closeObservationForm() {
    setEditingObservation(null)
    setIsAddingObservation(false)
    setDraft({})
    setDraftIdentity(null)
  }

  async function submitObservation(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (!isOnline) {
      return
    }

    if (!current || draftIdentity !== wineIdentity) {
      setError(t("The wine identity changed. Review the bottle before recording this note."))
      return
    }
    const epoch = permissionEpoch.current
    const form = new FormData(event.currentTarget)
    const isPairing = observationType === "pairing"
    const maturityValue = String(form.get("maturityAssessment") ?? "")
    setBusyAction("observation")
    setError(null)
    setMessage(null)

    try {
      if (!setResult(
        await saveWineObservation({
          maturityAssessment: maturityValue
            ? (maturityValue as WineObservationMaturity)
            : null,
          note: String(form.get("note") ?? ""),
          observationId: editingObservation?.id,
          observedOn: String(form.get("observedOn") ?? ""),
          pairingDish: isPairing
            ? String(form.get("pairingDish") ?? "")
            : null,
          pairingVerdict: isPairing
            ? (String(
                form.get("pairingVerdict") ?? "",
              ) as WineObservationPairingVerdict)
            : null,
          ratings: {
            acidity: optionalRating(form, "acidityRating"),
            body: optionalRating(form, "bodyRating"),
            freshness: optionalRating(form, "freshnessRating"),
            tannin: optionalRating(form, "tanninRating"),
          },
          type: observationType,
          visibility: String(
            form.get("visibility") ?? "household",
          ) as WineObservationVisibility,
          wineId,
        }), epoch,
      )) return
      closeObservationForm()
      setMessage(
        editingObservation
          ? "Observation updated."
          : "Observation added to this wine.",
      )
    } catch (caughtError: unknown) {
      deny(caughtError)
      setError(
        caughtError instanceof Error
          ? caughtError.message
          : "Unable to save the observation",
      )
    } finally {
      setBusyAction(null)
    }
  }

  async function removeObservation(observation: WineObservation) {
    if (
      !isOnline ||
      !window.confirm("Delete this observation? This cannot be undone.")
    ) {
      return
    }

    setBusyAction(`delete:${observation.id}`)
    setError(null)
    setMessage(null)
    const epoch = permissionEpoch.current
    try {
      if (!setResult(await deleteWineObservation(observation.id), epoch)) return
      closeObservationForm()
      setMessage(t("Observation deleted."))
    } catch (caughtError: unknown) {
      deny(caughtError)
      setError(
        caughtError instanceof Error
          ? caughtError.message
          : "Unable to delete the observation",
      )
    } finally {
      setBusyAction(null)
    }
  }

  async function submitServingOverride(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (!canManageCellar || !sourceCurrent) return
    if (!isOnline) {
      return
    }

    const epoch = permissionEpoch.current
    const form = new FormData(event.currentTarget)
    setBusyAction("serving")
    setError(null)
    setMessage(null)
    try {
      if (!current || !result?.wineIdentityToken || !matchesDisplayedWine(displayedWine, result.wineIdentity, result.wineEditToken, library.identity_tokens?.[wineId])) throw new Error("Current wine identity is unavailable. Refresh before saving.")
      if (!setResult(
        await saveWineServingOverride({
          identityToken: result.wineIdentityToken,
          aerationMaxMinutes: requiredNumber(form, "aerationMaxMinutes"),
          aerationMinMinutes: requiredNumber(form, "aerationMinMinutes"),
          method: String(form.get("method")) as WineServingMethod,
          note: String(form.get("note") ?? ""),
          temperatureMaxC: requiredNumber(form, "temperatureMaxC"),
          temperatureMinC: requiredNumber(form, "temperatureMinC"),
          wineId,
        }), epoch,
      )) return
      setServingDraft(null)
      setMessage(t("Your serving guidance now takes priority over the estimate."))
    } catch (caughtError: unknown) {
      deny(caughtError)
      setError(
        caughtError instanceof Error
          ? caughtError.message
          : "Unable to save serving guidance",
      )
    } finally {
      setBusyAction(null)
    }
  }

  async function clearServingOverride() {
    if (!canManageCellar) return
    if (!isOnline) {
      return
    }
    const epoch = permissionEpoch.current
    setBusyAction("clear-serving")
    setError(null)
    setMessage(null)
    try {
      if (!current || !result?.wineIdentityToken || !matchesDisplayedWine(displayedWine, result.wineIdentity, result.wineEditToken, library.identity_tokens?.[wineId])) throw new Error("Current wine identity is unavailable. Refresh before saving.")
      if (!setResult(await clearWineServingOverride(wineId, undefined, result.wineIdentityToken), epoch)) return
      setServingDraft(null)
      setMessage(t("The reviewed serving estimate is active again."))
    } catch (caughtError: unknown) {
      deny(caughtError)
      setError(
        caughtError instanceof Error
          ? caughtError.message
          : "Unable to clear serving guidance",
      )
    } finally {
      setBusyAction(null)
    }
  }

  const model = current && sourceCurrent ? result?.serving.model ?? null : null
  const override = current ? result?.serving.override ?? null : null
  const serving = override ?? model
  const serviceCandidates = (sourceCurrent ? referenceKnowledge : []).filter((item) => item.service && !item.provisionalIdentity)
  const uniqueServices = new Map(serviceCandidates.map((item) => [JSON.stringify(item.service), item]))
  const editorialService = current && !override && uniqueServices.size === 1 ? [...uniqueServices.values()][0] : null
  const editorialPairings = current && sourceCurrent ? referenceKnowledge.filter((item) => item.dishKey && !item.provisionalIdentity) : []
  const sharedService = current && sourceCurrent && !override ? result?.editorialGuidance?.service ?? [] : []
  const sharedPairing = current && sourceCurrent ? result?.editorialGuidance?.pairing ?? [] : []
  const dishLabels: Record<string, string> = { aperitif: "Aperitif", beef_roast: "Roast beef", beef_stew: "Beef stew",
    charcuterie: "Charcuterie", duck_breast: "Duck breast", game_roast: "Roast game", grilled_vegetables: "Grilled vegetables",
    hard_cheese: "Hard cheese", lamb_herbs: "Lamb with herbs", mushroom_dish: "Mushrooms", pork_roast: "Roast pork",
    poultry_roast: "Roast poultry", veal_roast: "Roast veal", white_fish_butter: "White fish with butter" }
  const documentaryAdvice = current && sourceCurrent ? referenceKnowledge.filter((item) =>
    ["service", "serving", "pairing", "pairing advice"].includes(item.category.toLowerCase()) &&
    ![...sharedService, ...sharedPairing].some((advice) => advice.text === item.text)) : []
  const observationFormOpen = isAddingObservation || editingObservation !== null

  return (
    <section
      aria-labelledby="wine-personal-guidance-heading"
      className="wine-personal-guidance"
    >
      <div className="wine-detail-section-heading">
        <div>
          <h2 id="wine-personal-guidance-heading">{t("Notes and serving")}</h2>
          <p>{t("Your observations stay in this household. They never silently change the reviewed shared profile.")}</p>
        </div>
      </div>

      {!isOnline ? (
        <Notice tone="warning">{t("Notes and serving guidance require a connection. Wine and inventory remain available offline.")}</Notice>
      ) : null}
      {isLoading ? <Notice role="status">{t("Loading your notes…")}</Notice> : null}
      {!isLoading && finished?.failure ? <Notice role="alert" tone="error">{finished.failure}</Notice> : null}
      {error ? (
        <Notice role="alert" tone="error">
          {error}
        </Notice>
      ) : null}
      {message ? (
        <Notice role="status" tone="success">
          {message}
        </Notice>
      ) : null}

      {sharedPairing.length ? <details className="wine-serving__explanation">
        <summary>{t("Documentary food-pairing ideas")}</summary>
        <ul>{sharedPairing.map((advice, index) => <li key={`${advice.scope}-${index}`}>
          <strong>{t(advice.published ? "Published reference" : "Shared editorial estimate")}</strong> · {advice.text}
          {advice.language && !advice.language.toLowerCase().startsWith(language.toLowerCase())
            ? ` ${t("No translation is available in your language. The original is shown.")}` : null}
          {advice.sources.length ? <small> · {t("Sources")}: {advice.sources.join(", ")}</small> : null}
        </li>)}</ul>
      </details> : null}
      {editorialPairings.length ? <details className="wine-serving__explanation">
        <summary>{t("Documentary food-pairing ideas")}</summary>
        <p>{t("These are structural hypotheses, not confirmed tastings.")}</p>
        <ul>{editorialPairings.map((item, index) => <li key={`${item.dishKey}-${index}`}>
          <strong>{t(dishLabels[item.dishKey!] ?? item.dishKey!.replaceAll("_", " "))}</strong> · {item.text}
          {item.sources.length ? <details><summary>{t("Sources")}</summary><ul>{item.sources.map((source) => <li key={`${source.name}-${source.url}`}>
            {source.url ? <a href={source.url} target="_blank" rel="noreferrer">{source.name}</a> : source.name}
          </li>)}</ul></details> : null}
        </li>)}</ul>
      </details> : null}
      {documentaryAdvice.length ? <details className="wine-serving__explanation">
        <summary>{t("Documentary serving and pairing context")}</summary>
        <p>{t("Documentation is for context only; it is not an approved recommendation.")}</p>
        <ul>{documentaryAdvice.map((item, index) => <li key={`${item.scope}-${index}`}>
          <strong>{t(item.published ? "Published reference" : item.editorialShared ? "Shared editorial estimate" : "Unpublished documentation")}</strong> · {item.text}
          {item.sources.length ? <details><summary>{t("Sources")}</summary><ul>{item.sources.map((source) => <li key={`${source.name}-${source.url}`}>
            {source.url ? <a href={source.url} target="_blank" rel="noreferrer">{source.name}</a> : source.name}
          </li>)}</ul></details> : null}
        </li>)}</ul>
      </details> : null}

      {result ? (
        <>
          <div className="wine-serving">
            <div className="wine-serving__heading">
              <div>
                <span className="wine-personal-guidance__eyebrow">{t("Serving")}</span>
                <h3>
                  {override ? t("Your serving guidance") : t("Serving estimate")}
                </h3>
              </div>
              {serving || editorialService || sharedService.length ? (
                <span className="wine-serving__source">
                  {override
                    ? t("Owner-adjusted")
                    : sharedService.length
                      ? t(sharedService[0].published ? "Published reference" : "Shared editorial estimate")
                    : editorialService
                      ? t("Documentary service estimate")
                    : t(`${model?.confidenceLabel ?? "Unknown"} confidence`)}
                </span>
              ) : null}
            </div>

            {sharedService.length ? <div>{sharedService.map((advice, index) => <p key={`${advice.scope}-${index}`}>
              {advice.text}{advice.language && !advice.language.toLowerCase().startsWith(language.toLowerCase())
                ? ` ${t("No translation is available in your language. The original is shown.")}` : null}
              {advice.sources.length ? <small> · {t("Sources")}: {advice.sources.join(", ")}</small> : null}
            </p>)}</div> : editorialService?.service ? <div>
              <p>{t("Documentary service estimate")}</p>
              <dl className="wine-serving__summary"><div><dt>{t("Temperature")}</dt>
                <dd>{editorialService.service.temperatureMinC}–{editorialService.service.temperatureMaxC} °C</dd></div>
                {editorialService.service.aerationMinMinutes !== null && editorialService.service.aerationMaxMinutes !== null ? <div>
                  <dt>{t("Aeration for a young wine")}</dt><dd>{editorialService.service.aerationMinMinutes}–{editorialService.service.aerationMaxMinutes} min</dd></div> : null}
              </dl>
              {editorialService.sources.length ? <details><summary>{t("Sources")}</summary><ul>{editorialService.sources.map((source) => <li key={`${source.name}-${source.url}`}>
                {source.url ? <a href={source.url} target="_blank" rel="noreferrer">{source.name}</a> : source.name}
              </li>)}</ul></details> : null}
            </div> : serving ? (
              <>
                <dl className="wine-serving__summary">
                  <div>
                    <dt>{t("Temperature")}</dt>
                    <dd>
                      {serving.temperatureMinC}–{serving.temperatureMaxC}{t("°C")}</dd>
                  </div>
                  <div>
                    <dt>{t("Aeration")}</dt>
                    <dd>
                      {serving.aerationMinMinutes === 0 &&
                      serving.aerationMaxMinutes === 0
                        ? t("None")
                        : `${serving.aerationMinMinutes}–${serving.aerationMaxMinutes} min`}
                    </dd>
                  </div>
                  <div>
                    <dt>{t("Handling")}</dt>
                    <dd>{t(servingMethodLabel(serving.method))}</dd>
                  </div>
                </dl>

                {override?.note ? <p>{override.note}</p> : null}
                {!override && model ? (
                  <details className="wine-serving__explanation">
                    <summary>{t("Why this serving estimate?")}</summary>
                    {result.serving.structureSources?.length ?
                      <p>{t("Shared editorial estimate")} · {result.serving.structureSources.join(", ")}</p> : null}
                    <ul>
                  {model.reasons.map((reason) => (
                        <li key={reason}>{t(reason)}</li>
                      ))}
                    </ul>
                    {model.warnings.length > 0 ? (
                      <>
                        <strong>{t("Keep in mind")}</strong>
                        <ul>
                          {model.warnings.map((warning) => (
                            <li key={warning}>{t(warning)}</li>
                          ))}
                        </ul>
                      </>
                    ) : null}
                  </details>
                ) : null}
              </>
            ) : (
              <Notice
                tone={
                  result.serving.demandStatus === "needs-review"
                    ? "warning"
                    : undefined
                }
              >
                {result.serving.demandStatus === "needs-review"
                  ? t("No reviewed structural profile can support serving advice yet. You can still enter your own guidance.")
                  : t("Serving guidance is being prepared.")}
              </Notice>
            )}

            {canManageCellar ? <details className="wine-serving__override" key={JSON.stringify([servingScope, override?.updatedAt, sourceCurrent, sourceSession.epoch, override ? null : model])}>
              <summary>
                {override ? t("Edit your serving guidance") : t("Adjust serving guidance")}
              </summary>
              <p>{t("Your values take priority for this household; the reviewed estimate remains unchanged.")}</p>
              <form onSubmit={(event) => void submitServingOverride(event)} onChange={(event) => {
                const target = event.nativeEvent.target
                if (!(target instanceof HTMLInputElement || target instanceof HTMLSelectElement || target instanceof HTMLTextAreaElement)) return
                if (!target.name) return
                setServingDraft((previous) => ({ scope: servingScope,
                  fields: { ...(previous?.scope === servingScope ? previous.fields : {}), [target.name]: target.value } }))
              }}>
                <label>{t("Minimum temperature (°C)")}<input
                    defaultValue={servingFields.temperatureMinC ?? serving?.temperatureMinC ?? 12}
                    max="30"
                    min="0"
                    name="temperatureMinC"
                    required
                    step="0.5"
                    type="number"
                  />
                </label>
                <label>{t("Maximum temperature (°C)")}<input
                    defaultValue={servingFields.temperatureMaxC ?? serving?.temperatureMaxC ?? 16}
                    max="30"
                    min="0"
                    name="temperatureMaxC"
                    required
                    step="0.5"
                    type="number"
                  />
                </label>
                <label>{t("Minimum aeration (minutes)")}<input
                    defaultValue={servingFields.aerationMinMinutes ?? serving?.aerationMinMinutes ?? 0}
                    max="360"
                    min="0"
                    name="aerationMinMinutes"
                    required
                    step="5"
                    type="number"
                  />
                </label>
                <label>{t("Maximum aeration (minutes)")}<input
                    defaultValue={servingFields.aerationMaxMinutes ?? serving?.aerationMaxMinutes ?? 15}
                    max="360"
                    min="0"
                    name="aerationMaxMinutes"
                    required
                    step="5"
                    type="number"
                  />
                </label>
                <label>{t("Handling")}<select defaultValue={servingFields.method ?? serving?.method ?? "none"} name="method">
                    {SERVING_METHODS.map((method) => (
                      <option key={method.value} value={method.value}>
                        {t(method.label)}
                      </option>
                    ))}
                  </select>
                </label>
                <label className="wine-serving__override-note">{t("Note (optional)")}<textarea
                    defaultValue={servingFields.note ?? override?.note ?? ""}
                    maxLength={2000}
                    name="note"
                    placeholder={t("For example: producer recommended one hour in a carafe")}
                    rows={3}
                  />
                </label>
                <div>
                  <button disabled={!sourceCurrent || busyAction !== null} type="submit">
                    {busyAction === "serving" ? t("Saving…") : t("Save my guidance")}
                  </button>
                  {override ? (
                    <button
                      disabled={busyAction !== null}
                      onClick={() => void clearServingOverride()}
                      type="button"
                    >
                      {busyAction === "clear-serving"
                        ? t("Clearing…")
                        : t("Use estimate again")}
                    </button>
                  ) : null}
                </div>
              </form>
            </details> : null}
          </div>

          <details className="wine-observations"><summary>{t("Your observations")}</summary>
            <div className="wine-observations__heading">
              {!observationFormOpen ? (
                <button onClick={() => beginObservation(null)} type="button">{t("Add observation")}</button>
              ) : null}
            </div>

            {observationFormOpen ? (
              <form
                className="wine-observation-form"
                key={editingObservation?.id ?? "new-observation"}
                onChange={(event) => {
                  const field = event.target
                  if ((field instanceof HTMLInputElement || field instanceof HTMLSelectElement || field instanceof HTMLTextAreaElement) && field.name) {
                    const { name, value } = field
                    setDraft((old) => ({ ...old, [name]: value }))
                  }
                }}
                onSubmit={(event) => void submitObservation(event)}
              >
                <div className="wine-observation-form__heading">
                  <strong>
                    {editingObservation ? t("Edit observation") : t("New observation")}
                  </strong>
                  <span>{t("Keep source facts and your own impression explicit.")}</span>
                </div>
                <label>{t("Type")}<select
                    name="observationType"
                    onChange={(event) =>
                      setObservationType(event.target.value as WineObservationType)
                    }
                    value={observationType}
                  >
                    {OBSERVATION_TYPES.map((type) => (
                      <option key={type.value} value={type.value}>
                        {t(type.label)}
                      </option>
                    ))}
                  </select>
                </label>
                <label>{t("Date")}<input
                    defaultValue={draft.observedOn ?? editingObservation?.observedOn ?? localToday()}
                    name="observedOn"
                    required
                    type="date"
                  />
                </label>
                <label>{t("Visibility")}<select
                    defaultValue={draft.visibility ?? editingObservation?.visibility ?? "household"}
                    name="visibility"
                  >
                    <option value="household">{t("Shared with household")}</option>
                    <option value="personal">{t("Only me")}</option>
                  </select>
                </label>

                {observationType === "tasting" ||
                observationType === "maturity" ||
                observationType === "producer-guidance" ? (
                  <label>{t("Maturity impression (optional)")}<select
                      defaultValue={draft.maturityAssessment ?? editingObservation?.maturityAssessment ?? ""}
                      name="maturityAssessment"
                    >
                      <option value="">{t("Not assessed")}</option>
                      {MATURITY_OPTIONS.map((option) => (
                        <option key={option.value} value={option.value}>
                          {t(option.label)}
                        </option>
                      ))}
                    </select>
                  </label>
                ) : null}

                {observationType === "pairing" ? (
                  <>
                    <label>{t("Dish")}<input
                        defaultValue={draft.pairingDish ?? editingObservation?.pairingDish ?? ""}
                        maxLength={200}
                        name="pairingDish"
                        required
                      />
                    </label>
                    <label>{t("Result")}<select
                        defaultValue={draft.pairingVerdict ?? editingObservation?.pairingVerdict ?? "good"}
                        name="pairingVerdict"
                      >
                        {PAIRING_OPTIONS.map((option) => (
                          <option key={option.value} value={option.value}>
                            {t(option.label)}
                          </option>
                        ))}
                      </select>
                    </label>
                  </>
                ) : null}

                {observationType === "tasting" ? (
                  <fieldset className="wine-observation-form__ratings">
                    <legend>{t("Structure ratings (optional)")}</legend>
                    {(
                      [
                        ["Body", "bodyRating", editingObservation?.ratings.body],
                        [
                          "Acidity",
                          "acidityRating",
                          editingObservation?.ratings.acidity,
                        ],
                        [
                          "Tannin",
                          "tanninRating",
                          editingObservation?.ratings.tannin,
                        ],
                        [
                          "Freshness",
                          "freshnessRating",
                          editingObservation?.ratings.freshness,
                        ],
                      ] as const
                    ).map(([label, name, value]) => (
                      <label key={name}>
                        {label}
                        <select defaultValue={draft[name] ?? value ?? ""} name={name}>
                          <option value="">{t("Not rated")}</option>
                          {[1, 2, 3, 4, 5].map((rating) => (
                            <option key={rating} value={rating}>
                              {rating} / 5
                            </option>
                          ))}
                        </select>
                      </label>
                    ))}
                  </fieldset>
                ) : null}

                <label className="wine-observation-form__note">{t("Note")}<textarea
                    defaultValue={draft.note ?? editingObservation?.note ?? ""}
                    maxLength={5000}
                    name="note"
                    placeholder={
                      observationType === "producer-guidance"
                          ? t("What did the producer say, and for which vintage or period?")
                        : t("What did you observe?")
                    }
                    required
                    rows={4}
                  />
                </label>

                <div className="wine-observation-form__actions">
                  <button disabled={busyAction !== null} type="submit">
                    {busyAction === "observation"
                      ? t("Saving…")
                      : editingObservation
                        ? t("Save changes")
                        : t("Add observation")}
                  </button>
                  <button
                    disabled={busyAction !== null}
                    onClick={closeObservationForm}
                    type="button"
                  >{t("Cancel")}</button>
                  {editingObservation ? (
                    <button
                      className="wine-observation-form__delete"
                      disabled={busyAction !== null}
                      onClick={() => void removeObservation(editingObservation)}
                      type="button"
                    >
                      {busyAction === `delete:${editingObservation.id}`
                        ? "Deleting…"
                        : "Delete observation"}
                    </button>
                  ) : null}
                </div>
              </form>
            ) : null}

            {result.observations.length > 0 ? (
              <ol className="wine-observations__list">
                {result.observations.map((observation) => {
                  const ratings = ratingSummary(observation)
                  return (
                    <li key={observation.id}>
                      <header>
                        <div>
                          <strong>{t(observationTypeLabel(observation.type))}</strong>
                          <span>
                            {formatLocalizedDate(`${observation.observedOn}T12:00:00`, language)}
                            {` · ${
                              observation.visibility === "personal"
                                ? t("Only me")
                                : t("Household")
                            }`}
                          </span>
                        </div>
                        {observation.isAuthor && !observationFormOpen ? (
                          <button
                            onClick={() => beginObservation(observation)}
                            type="button"
                          >{t("Edit")}</button>
                        ) : null}
                      </header>
                      {observation.note ? <p>{formatLegacyGuidanceNote(observation.note, t)}</p> : null}
                      <div className="wine-observations__facts">
                        {observation.maturityAssessment ? (
                          <span>{t("Maturity:")}{t(maturityLabel(observation.maturityAssessment))}
                          </span>
                        ) : null}
                        {observation.pairingDish && observation.pairingVerdict ? (
                          <span>{t("Pairing:")}{observation.pairingDish} —{" "}
                            {pairingLabel(observation.pairingVerdict)}
                          </span>
                        ) : null}
                        {ratings.map((rating) => (
                          <span key={rating}>{rating}</span>
                        ))}
                      </div>
                    </li>
                  )
                })}
              </ol>
            ) : !observationFormOpen ? (
              <p className="wine-observations__empty">{t("No observations yet. Add a tasting note or record producer guidance when you learn something useful about this wine.")}</p>
            ) : null}
          </details>
        </>
      ) : null}
    </section>
  )
}
