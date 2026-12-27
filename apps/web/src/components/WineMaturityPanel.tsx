import type { WineCatalogEntry } from "../data/wineCatalog"
import { matchesDisplayedWine } from "../data/wineIdentityGuard"
import { useLibrary } from "./useLibrary"
import { type FormEvent, useCallback, useEffect, useLayoutEffect, useRef, useState } from "react"

import {
  LOCATION_STORAGE_PURPOSES,
  getLocationStoragePurposeLabel,
} from "../data/cellarSetupView"
import type { LocationStoragePurpose } from "../data/cellarSetup"
import {
  clearMemberMaturityCalibration,
  clearHouseholdProducerWindowRule,
  clearWineMaturityOverride,
  getWineMaturity,
  maturityCalibrationLabel,
  maturityAssessmentReasonMessage,
  reviewWineMaturity,
  setMemberMaturityCalibration,
  setHouseholdProducerWindowRule,
  setWineMaturityOverride,
  type HouseholdProducerWindowScope,
  supportsThreeMilestoneManualOverrides,
  type MaturityRecommendation,
  type MaturityVerdict,
  type WineMaturity,
} from "../data/wineMaturity"
import {
  getProfileReviewInbox,
  getWineProfileReviewTargets,
  requestProfileReview,
  type ProfileReviewCategory,
  type ProfileReviewInbox as ReviewInbox,
  type ProfileReviewTarget,
} from "../data/profileReviews"
import { Notice } from "./Notice"
import { MaturityBadge } from "./MaturityBadge"
import { maturitySourceLabel, useMaturityDate, useMaturitySnapshot } from "./useMaturity"
import { MaturityTimeline } from "./MaturityTimeline"
import type { WineKnowledgeItem } from "../data/wineLibraryKnowledge"
import { useLanguage } from "../i18n/useLanguage"
import { mayContainWorkflowStatus, resolveEditorialText } from "../data/drinkingWindowEditorialText"
import { formatLocalizedDate } from "../i18n/formatting"

interface WineMaturityPanelProps {
  displayedWine?: WineCatalogEntry
  userId?: string
  canManageCellar?: boolean
  bottleCount?: number
  stockVersion?: string
  stockPending?: boolean
  referenceKnowledge?: WineKnowledgeItem[]
  householdId: string
  isOnline: boolean
  wineId: string
}

interface IssueReviewTarget {
  label: string
  profileId: string
}

const MATURITY_CALIBRATION_OPTIONS = [-3, -2, -1, 0, 1, 2, 3] as const

function MaturityComparisonColumn({
  label,
  recommendation,
}: {
  label: string
  recommendation: MaturityRecommendation
}) {
  const { t } = useLanguage()
  return (
    <section>
      <strong>{label}</strong>
      <dl>
        <div>
          <dt>{t("First assessment")}</dt>
          <dd>{recommendation.firstTrialYear}</dd>
        </div>
        <div>
          <dt>{t("Best period")}</dt>
          <dd>
            {recommendation.bestStartYear}–{recommendation.bestEndYear}
          </dd>
        </div>
        <div>
          <dt>{t("Drink by")}</dt>
          <dd>{recommendation.drinkByYear}</dd>
        </div>
      </dl>
    </section>
  )
}

function storagePurposeLabel(value: string): string {
  switch (value) {
    case "split-service-and-aging":
      return "Service + aging"
    case "service-priority":
      return "Service (priority)"
    case "aging":
    case "service":
    case "overflow":
    case "mixed":
      return getLocationStoragePurposeLabel(value)
    default:
      return value.replaceAll("-", " ")
  }
}

function feedbackLabel(verdict: MaturityVerdict): string {
  switch (verdict) {
    case "useful":
      return "Useful"
    case "questionable":
      return "Questionable"
    default:
      return "Wrong"
  }
}

function maturityLayerLabel(layer: string): string {
  switch (layer) {
    case "region":
      return "Regional baseline"
    case "appellation":
      return "Appellation"
    case "climat":
      return "Climat"
    case "vintage":
      return "Vintage"
    case "producer-era":
      return "Producer style"
    case "interaction":
      return "Producer × vintage"
    case "cuvee":
      return "Cuvée"
    case "release":
      return "Exact vintage"
    case "producer_appellation":
      return "Producer and appellation"
    case "producer_region":
      return "Producer and region"
    default:
      return layer.replaceAll("-", " ")
  }
}

function producerRuleScopeLabel(scope: HouseholdProducerWindowScope): string {
  switch (scope) {
    case "product": return "This producer’s cuvée in this appellation"
    case "producer_appellation": return "All this producer’s wines in this appellation"
    case "producer_region": return "All this producer’s wines in this region"
  }
}

function profileTypeLabel(profileType: string): string {
  switch (profileType) {
    case "place":
      return "Place baseline"
    case "place-adjustment":
      return "Place refinement"
    case "vintage":
      return "Vintage"
    case "producer-era":
      return "Producer style"
    case "producer-vintage-interaction":
      return "Producer × vintage"
    case "cuvee":
      return "Cuvée"
    case "release":
      return "Exact vintage"
    default:
      return profileType.replaceAll("-", " ")
  }
}

function yearInput(form: HTMLFormElement, name: string): number {
  const value = Number(new FormData(form).get(name))

  if (!Number.isInteger(value) || value < 1800 || value > 2300) {
    throw new Error("Enter a valid year between 1800 and 2300")
  }

  return value
}

function optionalYearInput(form: HTMLFormElement, name: string): number | null {
  const raw = new FormData(form).get(name)
  return raw === null || String(raw).trim() === "" ? null : yearInput(form, name)
}

export function WineMaturityPanel(props: WineMaturityPanelProps) {
  const date = useMaturityDate()
  const key = [props.userId, props.householdId, props.wineId, props.canManageCellar, props.isOnline, date].join(":")
  return <MaturityDetails key={key} {...props} date={date} />
}

function MaturityDetails({
  displayedWine,
  userId,
  date,
  bottleCount,
  stockVersion,
  stockPending = false,
  canManageCellar = false,
  referenceKnowledge = [],
  householdId,
  isOnline,
  wineId,
}: WineMaturityPanelProps & { date: string }) {
  const { language, t } = useLanguage()
  const library = useLibrary()
  const sourcesCurrent = isOnline && library.authorizationCurrent !== false && !library.limited
  const [sourceSession, setSourceSession] = useState({ current: sourcesCurrent, epoch: 0 })
  if (sourceSession.current !== sourcesCurrent) {
    setSourceSession({ current: sourcesCurrent, epoch: sourceSession.epoch + (sourcesCurrent ? 1 : 0) })
  }
  const sessionIdentityToken = library.identity_tokens?.[wineId]
  const draftScope = JSON.stringify([userId, householdId, wineId, displayedWine, sessionIdentityToken])
  const [windowDraft, setWindowDraft] = useState<{ scope: string; fields: Record<string, string> } | null>(null)
  const [producerDraft, setProducerDraft] = useState<{ scope: string; fields: Record<string, string> } | null>(null)
  const windowFields = windowDraft?.scope === draftScope ? windowDraft.fields : {}
  const producerFields = producerDraft?.scope === draftScope ? producerDraft.fields : {}
  const contextKey = JSON.stringify([draftScope, sourceSession.epoch])
  const currentContext = useRef({ key: contextKey, allowed: sourcesCurrent })
  useLayoutEffect(() => { currentContext.current = { key: contextKey, allowed: sourcesCurrent } }, [contextKey, sourcesCurrent])
  const { cached, shared, beginRead, rememberWine, forget, rejectRead, invalidate } = useMaturitySnapshot(householdId, userId)
  // An edit can finish after this panel has been replaced. Its response must
  // not obtain a new read ticket for a different version of the same wine.
  const activePanel = useRef(true)
  useLayoutEffect(() => {
    activePanel.current = true
    return () => { activePanel.current = false }
  }, [])
  const [detailsRecord, setDetailsRecord] = useState<{ value: WineMaturity; epoch: number } | null>(null)
  const details = sourcesCurrent && detailsRecord?.epoch === sourceSession.epoch ? detailsRecord.value : null
  const stored = cached.get(wineId)
  const latest = sourcesCurrent || stored?.offlineAllowed === true ? stored : undefined
  const row = details?.effectiveMaturity
  // Details include source explanations and placement. Do not mix those
  // with a different decision from a newer pairing or overview.
  const sameDecision = latest && row && row.state === latest.state &&
    row.decisionVersion === latest.decisionVersion &&
    row.effectiveSource === latest.effectiveSource && row.asOfDate === latest.asOfDate &&
    row.firstTrialYear === latest.firstTrialYear && row.bestStartYear === latest.bestStartYear &&
    row.bestEndYear === latest.bestEndYear
  const result = !shared || !row || sameDecision ? details : null
  const [isLoading, setIsLoading] = useState(isOnline)
  const [loadedStock, setLoadedStock] = useState<string>()
  const [busyAction, setBusyAction] = useState<string | null>(null)
  const [threeMilestoneEditing, setThreeMilestoneEditing] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [message, setMessage] = useState<string | null>(null)
  const [profileReviewInbox, setProfileReviewInbox] =
    useState<ReviewInbox | null>(null)
  const [profileReviewTargets, setProfileReviewTargets] = useState<
    ProfileReviewTarget[]
  >([])
  const [reviewTarget, setReviewTarget] = useState<IssueReviewTarget | null>(null)

  function continuationIsCurrent(stamp: string) {
    if (!activePanel.current) return false
    if (!currentContext.current.allowed || currentContext.current.key !== stamp) {
      library.refresh()
      return false
    }
    return true
  }

  const accept = useCallback((next: WineMaturity, ticket: number) => {
    if (next.wineId !== wineId || (displayedWine && !matchesDisplayedWine(displayedWine, next.wineIdentity, next.wineEditToken, sessionIdentityToken))) {
      forget([wineId], ticket)
      throw new Error("Invalid maturity response: mismatched wine")
    }
    if (next.effectiveMaturity) rememberWine(next.effectiveMaturity, ticket)
    setDetailsRecord({ value: next, epoch: sourceSession.epoch })
  }, [rememberWine, forget, wineId, displayedWine, sessionIdentityToken, sourceSession.epoch])

  async function reloadAfterChange(stamp: string) {
    if (!continuationIsCurrent(stamp)) return false
    invalidate()
    setDetailsRecord(null)
    const ticket = beginRead()
    const fresh = await getWineMaturity(wineId)
    if (!continuationIsCurrent(stamp)) return false
    accept(fresh, ticket)
    return true
  }

  useEffect(() => {
    if (!isOnline || !canManageCellar) return
    let active = true
    void supportsThreeMilestoneManualOverrides().then((supported) => {
      if (active) setThreeMilestoneEditing(supported)
    })
    return () => { active = false }
  }, [canManageCellar, isOnline])

  useEffect(() => {
    if (!sourcesCurrent) return

    let cancelled = false
    const ticket = beginRead()

    void getWineMaturity(wineId)
      .then((nextResult) => {
        if (!cancelled) {
          accept(nextResult, ticket)
          setLoadedStock(stockVersion)
        }
      })
      .catch((error: unknown) => {
        if (!cancelled) {
          rejectRead(error, ticket)
          setDetailsRecord(null)
          setError(t("Maturity guidance is temporarily unavailable."))
        }
      })
      .finally(() => {
        if (!cancelled) {
          setIsLoading(false)
        }
      })

    return () => {
      cancelled = true
    }
  }, [sourcesCurrent, wineId, accept, beginRead, rejectRead, t, stockVersion])

  useEffect(() => {
    if (!isOnline) return

    let cancelled = false
    void Promise.all([
      getProfileReviewInbox(householdId),
      getWineProfileReviewTargets(wineId),
    ])
      .then(([inbox, targets]) => {
        if (!cancelled) {
          setProfileReviewInbox(inbox)
          setProfileReviewTargets(targets)
        }
      })
      .catch((caughtError: unknown) => {
        if (!cancelled) {
          setError(
            caughtError instanceof Error
              ? caughtError.message
              : "Unable to load profile review requests",
          )
        }
      })

    return () => {
      cancelled = true
    }
  }, [householdId, isOnline, wineId])

  async function saveFeedback(verdict: MaturityVerdict) {
    const projectionId = result?.projection?.id
    if (!projectionId || !isOnline) {
      return
    }

    setBusyAction(`feedback:${verdict}`)
    setError(null)
    setMessage(null)

    const stamp = contextKey
    try {
      const ticket = beginRead()
      const next = await reviewWineMaturity(projectionId, verdict, "")
      if (!continuationIsCurrent(stamp)) return
      accept(next, ticket)
      setMessage(t("Your review was saved for this model result."))
    } catch (caughtError: unknown) {
      setError(
        caughtError instanceof Error
          ? caughtError.message
          : "Unable to save your review",
      )
    } finally {
      setBusyAction(null)
    }
  }

  async function saveOverride(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (!canManageCellar) return
    if (!isOnline) {
      return
    }

    const form = event.currentTarget
    const data = new FormData(form)
    const rawPurpose = String(data.get("storagePurpose") ?? "")
    const purpose = rawPurpose
      ? (rawPurpose as LocationStoragePurpose)
      : null

    setBusyAction("override")
    setError(null)
    setMessage(null)
    const stamp = contextKey

    try {
      if (!result?.wineIdentityToken || !matchesDisplayedWine(displayedWine, result.wineIdentity, result.wineEditToken, library.identity_tokens?.[wineId])) throw new Error("Current wine identity is unavailable. Refresh before saving.")
      const next = await setWineMaturityOverride(
        wineId,
        {
          bestEndYear: yearInput(form, "bestEndYear"),
          bestStartYear: yearInput(form, "bestStartYear"),
          drinkByYear: threeMilestoneEditing
            ? optionalYearInput(form, "drinkByYear")
            : yearInput(form, "drinkByYear"),
          firstTrialYear: yearInput(form, "firstTrialYear"),
        },
        purpose,
        String(data.get("note") ?? ""),
        undefined,
        result.wineIdentityToken,
      )
      if (!continuationIsCurrent(stamp)) return
      invalidate()
      accept(next, beginRead())
      setWindowDraft(null)
      setMessage(t("Your manual window now takes priority."))
    } catch (caughtError: unknown) {
      setError(
        caughtError instanceof Error
          ? caughtError.message
          : "Unable to save the maturity window",
      )
    } finally {
      setBusyAction(null)
    }
  }

  async function clearOverride() {
    if (!canManageCellar) return
    if (!isOnline) {
      return
    }

    setBusyAction("clear-override")
    setError(null)
    setMessage(null)
    const stamp = contextKey

    try {
      if (!result?.wineIdentityToken || !matchesDisplayedWine(displayedWine, result.wineIdentity, result.wineEditToken, library.identity_tokens?.[wineId])) throw new Error("Current wine identity is unavailable. Refresh before saving.")
      const next = await clearWineMaturityOverride(wineId, undefined, result.wineIdentityToken)
      if (!continuationIsCurrent(stamp)) return
      invalidate()
      accept(next, beginRead())
      setWindowDraft(null)
      setMessage(t("Shared guidance is active again."))
    } catch (caughtError: unknown) {
      setError(
        caughtError instanceof Error
          ? caughtError.message
          : "Unable to clear the maturity window",
      )
    } finally {
      setBusyAction(null)
    }
  }

  async function saveCalibration(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (!isOnline) {
      return
    }

    const yearShift = Number(
      new FormData(event.currentTarget).get("yearShift"),
    )
    setBusyAction("calibration")
    setError(null)
    setMessage(null)
    const stamp = contextKey

    try {
      await setMemberMaturityCalibration(yearShift)
      if (!await reloadAfterChange(stamp)) return
      setMessage(t(
        yearShift === 0
          ? "Your recommendations now use canonical timing."
          : `Your private ${maturityCalibrationLabel(
              yearShift,
            ).toLowerCase()} preference now applies to every assessed wine.`,
      ))
    } catch (caughtError: unknown) {
      setError(
        caughtError instanceof Error
          ? caughtError.message
          : "Unable to save your timing preference",
      )
    } finally {
      setBusyAction(null)
    }
  }

  async function clearCalibration() {
    if (!isOnline) {
      return
    }

    setBusyAction("clear-calibration")
    setError(null)
    setMessage(null)
    const stamp = contextKey

    try {
      await clearMemberMaturityCalibration()
      if (!await reloadAfterChange(stamp)) return
      setMessage(t("Your recommendations now use canonical timing."))
    } catch (caughtError: unknown) {
      setError(
        caughtError instanceof Error
          ? caughtError.message
          : "Unable to reset your timing preference",
      )
    } finally {
      setBusyAction(null)
    }
  }

  async function saveProducerRule(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (!isOnline || !canManageCellar) return
    const form = event.currentTarget
    const data = new FormData(form)
    setBusyAction("producer-rule")
    setError(null)
    setMessage(null)
    const stamp = contextKey
    try {
      await setHouseholdProducerWindowRule(
        wineId,
        String(data.get("scope")) as HouseholdProducerWindowScope,
        {
          firstTrialYear: yearInput(form, "firstTrialYear"),
          bestStartYear: yearInput(form, "bestStartYear"),
          bestEndYear: yearInput(form, "bestEndYear"),
        },
        String(data.get("note") ?? ""),
      )
      if (!await reloadAfterChange(stamp)) return
      setProducerDraft(null)
      setMessage(t("Your cellar producer rule was saved. It does not change the shared database."))
    } catch (caughtError: unknown) {
      setError(caughtError instanceof Error ? caughtError.message : "Unable to save the producer rule")
    } finally {
      setBusyAction(null)
    }
  }

  async function clearProducerRule(ruleId: string) {
    if (!isOnline || !canManageCellar) return
    setBusyAction(`clear-producer-rule:${ruleId}`)
    setError(null)
    setMessage(null)
    const stamp = contextKey
    try {
      await clearHouseholdProducerWindowRule(ruleId)
      if (!await reloadAfterChange(stamp)) return
      setMessage(t("The cellar producer rule was removed. The next applicable source is restored."))
    } catch (caughtError: unknown) {
      setError(caughtError instanceof Error ? caughtError.message : "Unable to remove the producer rule")
    } finally {
      setBusyAction(null)
    }
  }

  async function submitProfileReview(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (!isOnline || !reviewTarget?.profileId) return

    const data = new FormData(event.currentTarget)
    setBusyAction(`review:${reviewTarget.profileId}`)
    setError(null)
    setMessage(null)

    try {
      setProfileReviewInbox(
        await requestProfileReview(
          householdId,
          wineId,
          reviewTarget.profileId,
          String(data.get("category")) as ProfileReviewCategory,
          String(data.get("comment") ?? ""),
          String(data.get("evidenceUrl") ?? ""),
        ),
      )
      setReviewTarget(null)
      setMessage(
        t("Your report was submitted. The published guidance remains unchanged while it is reviewed."),
      )
    } catch (caughtError: unknown) {
      setError(
        caughtError instanceof Error
          ? caughtError.message
          : "Unable to submit this profile review",
      )
    } finally {
      setBusyAction(null)
    }
  }

  const projection = result?.projection ?? null
  const model = projection?.maturity ?? null
  const calibration = result?.calibration ?? null
  const personalizedModel = calibration?.maturity ?? null
  const activePersonalizedModel =
    calibration?.active && personalizedModel ? personalizedModel : null
  const override = result?.override ?? null
  const activeProducerRule = result?.effectiveSource === "cellar_producer"
    ? result.producerRules?.selected ?? null : null
  const activeReference =
    result?.effectiveSource === "reviewed_reference"
      ? result.reference ?? null
      : null
  const activeEditorial = result?.effectiveSource === "editorial_estimate" ? result.editorialReference ?? null : null
  // Legacy detail RPCs predate the authoritative overview row. In particular,
  // never substitute a model placement for a missing placement in a new row.
  const storage = result?.effectiveStorage ?? (result?.effectiveMaturity ? null : projection?.storage)
  const placementCurrent = !stockPending && !isLoading && stockVersion === loadedStock && bottleCount !== 0
  const selectedStorage = placementCurrent && (bottleCount === undefined || storage?.totalBottles === bottleCount)
    ? storage : null
  const placementPurpose = placementCurrent ? override?.storagePurpose ?? selectedStorage?.purpose : null
  const editorialText = activeReference
    ? resolveEditorialText(activeReference.rationale, activeReference.editorial ?? null, language) : null
  const effectiveReference = activeReference ? {
    firstTrialYear: activeReference.effectiveFirstTrialYear ?? activeReference.firstTrialYear,
    bestStartYear: activeReference.effectiveBestStartYear ?? activeReference.bestStartYear,
    bestEndYear: activeReference.effectiveBestEndYear ?? activeReference.bestEndYear,
  } : null
  const effectiveEditorial = activeEditorial ? {
    firstTrialYear: activeEditorial.effectiveFirstTrialYear,
    bestStartYear: activeEditorial.effectiveBestStartYear,
    bestEndYear: activeEditorial.effectiveBestEndYear,
  } : null
  const displayedRecommendation = activePersonalizedModel ?? model
  const effective = result?.effectiveMaturity
  const admitted = sourcesCurrent ? (effective ?? latest)?.windowOpinions : undefined
  const conflict = sourcesCurrent ? (effective ?? latest)?.windowConflict : undefined
  const editorialDecision = Boolean(activeEditorial || admitted)
  // Old installations only supply the SQL-selected source in the detail RPC.
  // Never pick a source from the separate (possibly delayed) curator response.
  const legacyYears = result?.effectiveSource === "unavailable" ? null :
    override ?? activeProducerRule ?? effectiveReference ?? effectiveEditorial ?? displayedRecommendation
  const displayedYears = effective
    ? effective.bestStartYear !== null && effective.bestEndYear !== null
      ? { firstTrialYear: effective.firstTrialYear, bestStartYear: effective.bestStartYear, bestEndYear: effective.bestEndYear }
      : null
    : legacyYears
  const currentYear = Number(date.slice(0, 4))
  const decision = effective ?? (legacyYears ? {
    ...legacyYears,
    asOfYear: currentYear,
    effectiveSource: result?.effectiveSource,
    state: currentYear < legacyYears.firstTrialYear ? "hold" as const :
      currentYear < legacyYears.bestStartYear ? "assess" as const :
        currentYear <= legacyYears.bestEndYear ? "ready" as const : "assess-now" as const,
  } : null)
  // A cellar-wide rule must never silently inherit this member's personal shift.
  const producerRuleSuggestedYears = result?.producerRules?.selected ?? override ?? activeReference ?? activeEditorial ?? model
  const inlineProfileIds = new Set(
    model?.contributions.flatMap((contribution) =>
      contribution.profileId ? [contribution.profileId] : [],
    ) ?? [],
  )
  const supplementalReviewTargets = profileReviewTargets.filter(
    (target) => !inlineProfileIds.has(target.profileId),
  )

  function profileReviewAction(profileId: string, label: string) {
    const existingReview = profileReviewInbox?.items.find(
      (item) =>
        item.profileId === profileId &&
        item.wineId === wineId &&
        (item.status === "open" || item.status === "reviewing"),
    )

    return existingReview ? (
      <span className="wine-maturity__review-status">
        {existingReview.status === "reviewing"
          ? t("Review in progress")
          : t("Review submitted")}
      </span>
    ) : (
      <button
        disabled={!isOnline || busyAction !== null}
        onClick={() => setReviewTarget({ label, profileId })}
        type="button"
      >{t("Report an issue")}</button>
    )
  }

  return (
    <section
      aria-labelledby="wine-maturity-heading"
      className="wine-maturity"
    >
      <div className="wine-detail-section-heading">
        <div>
          <h2 id="wine-maturity-heading">{t("When to drink")}</h2>
        </div>
      </div>

      {!result && latest ? <>
        <MaturityBadge item={latest} isOnline={isOnline} />
        {latest.bestStartYear != null ? <p>{t(maturitySourceLabel(latest.effectiveSource))} · {latest.firstTrialYear ?? t("First tasting unknown")} / {latest.bestStartYear}–{latest.bestEndYear}</p> : null}
      </> : null}
      {!isOnline && !latest ? <Notice tone="warning">{t("Maturity advice requires a connection. Your wine and inventory remain available offline.")}</Notice> : null}

      {isLoading ? <Notice role="status">{t("Loading maturity advice…")}</Notice> : null}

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

      {result && conflict ? <p><MaturityBadge item={effective} /> · {t("No action required")}</p> : null}
      {admitted ? <details className="wine-maturity__explanation">
        <summary>{t("Opinions for this bottle")}</summary>
        <ul>{admitted.map((opinion) => <li key={opinion.claimId}>
          <strong>{opinion.vintage} · {opinion.formatMl} ml</strong>
          <p>{opinion.firstTrialYear == null ? t("First tasting unknown") :
            <>{t("Start tasting")} {opinion.firstTrialYear}</>} · {t("Estimated optimum")} {opinion.bestStartYear}–{opinion.bestEndYear}</p>
          {opinion.sources.map(({ title, url }, index) => <p key={index}>
            {url ? <a href={url} target="_blank" rel="noopener noreferrer">{title}</a> : title}
          </p>)}
        </li>)}</ul>
      </details> : null}
      {sourcesCurrent && (effective ?? latest)?.otherFormats ? <p>{t("Other formats have separate guidance.")}</p> : null}

      {!isLoading && isOnline && result && !displayedYears && !conflict ? (
        <Notice tone={result.demandStatus === "needs-review" ? "warning" : undefined}>
          <MaturityBadge item={decision} />{" "}
          {result.demandStatus === "needs-review" || result.effectiveSource === "unavailable"
            ? result.assessmentReason
              ? t(maturityAssessmentReasonMessage(result.assessmentReason))
              : t("Not assessed: no reviewed profile safely matches this wine yet. No range has been guessed.")
            : t("Assessment is being prepared. Check again shortly.")}
        </Notice>
      ) : null}

      {result?.effectiveSource === "unavailable" && result.referenceStatus && !override && !conflict ? (
        <Notice tone="warning">{t("The wine identity needs review before a drinking window can be suggested.")}</Notice>
      ) : null}

      {displayedYears && decision ? (
        <>
          <div className={`wine-maturity__summary wine-maturity__summary--${decision.state}`}>
            <h3><MaturityBadge item={decision} /></h3>
            <span className="wine-maturity__badge">
              {t(maturitySourceLabel(decision.effectiveSource) || "Model estimate")}
            </span>
          </div>
          <MaturityTimeline years={displayedYears} today={new Date((effective?.asOfDate ?? date) + "T12:00:00")} />
          <details className="wine-maturity__explanation">
            <summary>{t("About this window")}</summary>
            {effective?.asOfDate ? <p>{t("As of {date}", { date: formatLocalizedDate(effective.asOfDate + "T12:00:00", language) })}</p> : null}
            {effective?.isPersonalized ? <p>{t(maturityCalibrationLabel(effective.personalYearShift))}</p> : null}
            {override?.note || activeProducerRule?.note ? <p>{override?.note ?? activeProducerRule?.note}</p> : null}
            {activeEditorial ? <p>{t("A shared editorial estimate, not an approved reference.")} · {t(maturityLayerLabel(activeEditorial.matchedScope))}</p> : null}
            {!override && !activeProducerRule && !activeReference && !editorialDecision && model ? (
              <p>{t(`${model.confidenceLabel[0]?.toUpperCase()}${model.confidenceLabel.slice(1)} canonical confidence`)}</p>
            ) : null}
            {activeEditorial?.largeModelDifference ? <Notice tone="warning">{t("The documentary estimate differs from the previous model by at least five years. Check the sources.")}</Notice> : null}
            {activeEditorial && activeEditorial.sourceProfiles.length ? <details className="wine-maturity__explanation">
              <summary>{t("Sources")}</summary>
              <p>{t("Original editorial profiles; source independence has not been established.")}</p>
              <ul>{activeEditorial.sourceProfiles.map((source) => <li key={`${source.name}-${source.documentSha256Prefix}`}>
                {source.name} · {source.documentSha256Prefix}
              </li>)}</ul>
            </details> : null}
            {!override && !activeProducerRule && !activeReference && !editorialDecision && displayedRecommendation ? (
              <p className="wine-maturity__confidence">
                {t("Existing model drink-by estimate")}: {displayedRecommendation.drinkByYear}. {t("This is not an expiry date.")}
              </p>
            ) : null}

            {override?.drinkByYear !== null && override?.drinkByYear !== undefined ? (
              <p className="wine-maturity__confidence">
                {t("Previously recorded personal drink-by year")}: {override.drinkByYear}. {t("This older date is kept unless you clear it; it is not an expiry date.")}
              </p>
            ) : null}

            {activeReference ? <p className="wine-maturity__confidence">
              {t("Selected from reviewed shared references")}: {t(maturityLayerLabel(activeReference.matchedScope))} · {activeReference.versionNumber}.
              {" "}{t("The end of the optimal period is not an expiry date.")}
            </p> : null}

            {activeReference?.rationale ? <details className="wine-maturity__explanation">
              <summary>{t("Why these dates?")}</summary>
              {mayContainWorkflowStatus(activeReference.rationale) ? <p role="note">{t("This recorded explanation may describe a past review step. The current reference status is shown separately.")}</p> : null}
              {editorialText?.state === "unknown" ? <p role="note">{t("The language of this recorded explanation is not specified; a translation may not be available.")}</p> : null}
              {editorialText?.state === "missing" ? <p role="note">{t("No translation is available in your language. The original is shown.")}</p> : null}
              {editorialText?.state === "stale" ? <p role="note">{t("The translation needs review after the original changed. The original is shown.")}</p> : null}
              <p>{editorialText?.state === "unknown" ? t(editorialText.text) : editorialText?.text}</p>
              {activeReference.evidenceLinkCount !== undefined && activeReference.sourceRecordCount !== undefined ?
                <p>{t("Direct evidence links: {links}; distinct source records: {sources}. Their independence has not been established.", {
                  links: String(activeReference.evidenceLinkCount), sources: String(activeReference.sourceRecordCount),
                })}</p> : null}
            </details> : null}

            {activeReference && (activeReference.personalYearShift ?? 0) !== 0 ? (
              <p className="wine-maturity__confidence">
                {t("Shared dates")}: {activeReference.firstTrialYear} / {activeReference.bestStartYear}–{activeReference.bestEndYear}.
                {" "}{t("Your private timing shifts all three dates; the shared reference is unchanged.")}
              </p>
            ) : null}

            {activeProducerRule ? <p className="wine-maturity__confidence">
              {t(producerRuleScopeLabel(activeProducerRule.scope))} · {result?.producerRules?.context.vintageYear}.
              {" "}{t("These dates belong to this cellar; personal timing is not added again.")}
            </p> : null}

          </details>
          {placementPurpose ? (
            <div className="wine-maturity__storage" data-source={decision.effectiveSource} data-state={decision.state}>
              <div>
                <span>{t("Suggested placement")}</span>
                <strong>
                  {t(storagePurposeLabel(placementPurpose))}
                </strong>
              </div>
              <p>
                {override?.storagePurpose
                  ? t("Your location preference overrides the model purpose.")
                  : selectedStorage ? t(selectedStorage.message) : null}
              </p>
              {selectedStorage?.move.needed && !override?.storagePurpose &&
                selectedStorage.move.message !== selectedStorage.message ? (
                <span
                  className={`wine-maturity__move wine-maturity__move--${selectedStorage.move.possible ? "possible" : "blocked"}`}
                >
                  {t(selectedStorage.move.message)}
                </span>
              ) : null}
            </div>
          ) : null}
          <details className="wine-maturity__calibration">
            <summary id="maturity-calibration-heading">{t("Your timing preference")}</summary>
            <header>
              <div>
                <p>{activeProducerRule
                  ? t("Your cellar’s explicit dates take priority; your personal timing is not applied a second time.")
                  : activeReference
                    ? t("Shift all three reviewed dates for your account only. The shared reference and other members remain unchanged.")
                  : t("Shift every canonical drinking window for your account only. Shared profiles and other members remain unchanged.")}</p>
              </div>
              <span className="wine-maturity__confidence">
                {t(maturityCalibrationLabel(calibration?.yearShift ?? 0))}
              </span>
            </header>

            {calibration && personalizedModel && model && !activeReference && !activeProducerRule && !override && !editorialDecision ? (
              <div className="wine-maturity__calibration-comparison">
                <MaturityComparisonColumn
                  label={t("Canonical guidance")}
                  recommendation={model}
                />
                <MaturityComparisonColumn
                  label={`${t("Your private view")} · ${t(maturityCalibrationLabel(
                    calibration.yearShift,
                  ))}`}
                  recommendation={personalizedModel}
                />
              </div>
            ) : null}

            {calibration && override ? (
              <Notice tone="warning">{t("This preference still applies to your other wines, but this wine's manual window takes priority.")}</Notice>
            ) : null}

            {calibration && activeProducerRule && !override ? (
              <Notice tone="warning">{t("This preference still applies to other wines, but this cellar’s producer rule takes priority here.")}</Notice>
            ) : null}

            <form
              key={calibration?.updatedAt ?? "canonical"}
              onSubmit={(event) => void saveCalibration(event)}
            >
              <label>{t("I generally prefer wines")}<select
                  defaultValue={calibration?.yearShift ?? 0}
                  disabled={!isOnline || busyAction !== null}
                  name="yearShift"
                >
                  {MATURITY_CALIBRATION_OPTIONS.map((yearShift) => (
                    <option key={yearShift} value={yearShift}>
                      {yearShift === 0
                        ? t("At canonical timing")
                        : t(maturityCalibrationLabel(yearShift))}
                    </option>
                  ))}
                </select>
              </label>
              <div>
                <button
                  disabled={!isOnline || busyAction !== null}
                  type="submit"
                >
                  {busyAction === "calibration"
                    ? t("Saving…")
                    : t("Save preference")}
                </button>
                {calibration ? (
                  <button
                    disabled={!isOnline || busyAction !== null}
                    onClick={() => void clearCalibration()}
                    type="button"
                  >
                    {busyAction === "clear-calibration"
                      ? t("Resetting…")
                      : t("Reset to canonical")}
                  </button>
                ) : null}
              </div>
            </form>
          </details>

          {!activeReference && !activeProducerRule && !editorialDecision && projection && model ? <details className="wine-maturity__explanation">
            <summary>{t("Why this estimate?")}</summary>
            <p>{t("Model specificity:")}{t(projection.specificity.replaceAll("-", " "))}{t(". Calculated")}{formatLocalizedDate(projection.calculatedAt, language)}.
            </p>
            {model.contributions.length > 0 ? (
              <ol className="wine-maturity__contributions">
                {model.contributions.map((contribution, index) => (
                  <li key={`${contribution.layer}:${contribution.label}:${index}`}>
                    <div>
                      <strong>
                        {t(maturityLayerLabel(contribution.layer))}: {contribution.label}
                      </strong>
                      <span>{t(contribution.rationale)}</span>
                    </div>
                    {contribution.profileId
                      ? profileReviewAction(
                          contribution.profileId,
                          contribution.label,
                        )
                      : null}
                  </li>
                ))}
              </ol>
            ) : model.reasons.length > 0 ? (
              <ul>
                {model.reasons.map((reason) => (
                  <li key={reason}>{t(reason)}</li>
                ))}
              </ul>
            ) : null}
            {supplementalReviewTargets.length > 0 ? (
              <div className="wine-maturity__linked-profiles">
                <strong>{t("Shared profiles used by this estimate")}</strong>
                <p>{t("These are the exact reviewed profiles recorded with this calculation, including older estimates whose explanation is shown as prose.")}</p>
                <ol className="wine-maturity__contributions">
                  {supplementalReviewTargets.map((target) => (
                    <li key={target.profileId}>
                      <div>
                        <strong>{target.subjectTitle}</strong>
                        <span>{t(profileTypeLabel(target.profileType))}</span>
                      </div>
                      {profileReviewAction(
                        target.profileId,
                        target.subjectTitle,
                      )}
                    </li>
                  ))}
                </ol>
              </div>
            ) : null}
            {model.warnings.length > 0 ? (
              <>
                <strong>{t("Limits")}</strong>
                <ul>
                  {model.warnings.map((warning) => (
                    <li key={warning}>{t(warning)}</li>
                  ))}
                </ul>
              </>
            ) : null}

            {reviewTarget?.profileId ? (
              <form
                className="wine-maturity__review-form"
                onSubmit={(event) => void submitProfileReview(event)}
              >
                <div>
                  <strong>{t("Report an issue with")}{t(" ")}{reviewTarget.label}</strong>
                  <p>{t("This opens or joins a review of this exact shared profile. It does not alter your wine or the published guidance.")}</p>
                </div>
                <label>{t("What needs review?")}<select defaultValue="drinking-window" name="category">
                    <option value="drinking-window">{t("Drinking window")}</option>
                    <option value="wine-style">{t("Wine style")}</option>
                    <option value="wrong-identity">{t("Wrong identity")}</option>
                    <option value="evidence-problem">{t("Evidence or source")}</option>
                    <option value="other">{t("Something else")}</option>
                  </select>
                </label>
                <label>{t("What seems wrong?")}<textarea
                    minLength={10}
                    name="comment"
                    placeholder={t("Describe what you observed and what should be checked.")}
                    required
                    rows={4}
                  />
                </label>
                <label>{t("Supporting HTTPS link (optional)")}<input
                    name="evidenceUrl"
                    pattern="https://.*"
                    placeholder={t("https://…")}
                    type="url"
                  />
                </label>
                <div>
                  <button disabled={!isOnline || busyAction !== null} type="submit">
                    {busyAction === `review:${reviewTarget.profileId}`
                      ? "Submitting…"
                      : "Submit for review"}
                  </button>
                  <button
                    disabled={busyAction !== null}
                    onClick={() => setReviewTarget(null)}
                    type="button"
                  >{t("Cancel")}</button>
                </div>
              </form>
            ) : null}
          </details> : null}

          {!activeReference && !activeProducerRule && !editorialDecision && projection ? <details className="wine-maturity__explanation">
            <summary>{t("Review this estimate")}</summary>
            <div className="wine-maturity__feedback">
              <span>{t("Is this model result credible?")}</span>
              <div>
                {(["useful", "questionable", "wrong"] as const).map(
                  (verdict) => (
                    <button
                      aria-pressed={result?.feedback?.verdict === verdict}
                      disabled={!isOnline || busyAction !== null}
                      key={verdict}
                      onClick={() => void saveFeedback(verdict)}
                      type="button"
                    >
                      {busyAction === `feedback:${verdict}`
                        ? t("Saving…")
                        : t(feedbackLabel(verdict))}
                    </button>
                  ),
                )}
              </div>
            </div>
          </details> : null}

          {canManageCellar ? <details className="wine-maturity__override">
            <summary>{t(override ? "Edit your window" : "Adjust this window")}</summary>
            <p>{activeReference
              ? t("Your values take priority; the reviewed reference remains unchanged.")
              : activeProducerRule
                ? t("Your wine-specific values take priority; the cellar producer rule remains unchanged.")
              : t("Your values take priority in the app; the original model and its evidence remain unchanged.")}</p>
            {!threeMilestoneEditing ? <p>{t("The three-date editor is not active in this cellar yet. You can keep using the current four-date form.")}</p> : null}
            <form
              key={JSON.stringify([draftScope, sourceSession.epoch, override?.updatedAt, activeProducerRule?.updatedAt,
                projection?.calculatedAt, activeReference?.referenceRowId, displayedYears])}
              onChange={(event) => {
                const target = event.nativeEvent.target
                if (!(target instanceof HTMLInputElement || target instanceof HTMLSelectElement)) return
                if (!target.name) return
                setWindowDraft((previous) => ({ scope: draftScope,
                  fields: { ...(previous?.scope === draftScope ? previous.fields : {}), [target.name]: target.value } }))
              }}
              onSubmit={(event) => void saveOverride(event)}
            >
              <label>{t("Start tasting")}<input
                  defaultValue={windowFields.firstTrialYear ?? displayedYears.firstTrialYear ?? ""}
                  min="1800"
                  name="firstTrialYear"
                  required
                  type="number"
                />
              </label>
              <label>{t("Probable optimal period starts")}<input
                  defaultValue={windowFields.bestStartYear ?? displayedYears.bestStartYear}
                  min="1800"
                  name="bestStartYear"
                  required
                  type="number"
                />
              </label>
              <label>{t("Probable optimal period ends")}<input
                  defaultValue={windowFields.bestEndYear ?? displayedYears.bestEndYear}
                  min="1800"
                  name="bestEndYear"
                  required
                  type="number"
                />
              </label>
              {threeMilestoneEditing && override?.drinkByYear !== null && override?.drinkByYear !== undefined ? <label>{t("Previously recorded personal drink-by year (optional)")}<input
                  defaultValue={windowFields.drinkByYear ?? override.drinkByYear}
                  min="1800"
                  name="drinkByYear"
                  type="number"
                />
              </label> : null}
              {!threeMilestoneEditing ? <label>{t("Drink by")}<input
                  defaultValue={windowFields.drinkByYear ?? override?.drinkByYear ?? displayedRecommendation?.drinkByYear ?? ""}
                  min="1800"
                  name="drinkByYear"
                  required
                  type="number"
                />
              </label> : null}
              <label>{t("Preferred storage (optional)")}<select
                  defaultValue={windowFields.storagePurpose ?? override?.storagePurpose ?? ""}
                  name="storagePurpose"
                >
                  <option value="">{t("Use model suggestion")}</option>
                  {LOCATION_STORAGE_PURPOSES.map((purpose) => (
                    <option key={purpose.value} value={purpose.value}>
                      {t(purpose.label)}
                    </option>
                  ))}
                </select>
              </label>
              <label className="wine-maturity__override-note">{t("Note (optional)")}<input
                  defaultValue={windowFields.note ?? override?.note ?? ""}
                  name="note"
                  placeholder={t("For example: producer advice")}
                />
              </label>
              <div>
                <button disabled={!isOnline || busyAction !== null} type="submit">
                  {t(busyAction === "override" ? "Saving…" : "Save my window")}
                </button>
                {override ? (
                  <button
                    disabled={!isOnline || busyAction !== null}
                    onClick={() => void clearOverride()}
                    type="button"
                  >
                    {busyAction === "clear-override"
                      ? t("Clearing…")
                      : result?.producerRules?.selected
                        ? t("Use the cellar producer rule again")
                      : result?.reference
                        ? t("Use shared guidance again")
                        : t("Use model again")}
                  </button>
                ) : null}
              </div>
            </form>
          </details> : null}
        </>
      ) : null}

      {referenceKnowledge.filter((item) => sourcesCurrent && item.window && (!displayedYears ||
        item.window.firstTrialYear !== displayedYears.firstTrialYear || item.window.bestStartYear !== displayedYears.bestStartYear ||
        item.window.bestEndYear !== displayedYears.bestEndYear)).map((item, index) => <details className="wine-maturity__explanation" key={`${item.text}-${index}`}>
        <summary>{t("Unapproved documentary drinking estimate")}</summary>
        <p>{item.window!.firstTrialYear} / {item.window!.bestStartYear}–{item.window!.bestEndYear}</p>
        <p>{t("Documentary estimate, not an approved reference. Private and published dates remain unchanged.")}</p>
        <p>{item.text}</p>
        {item.sources.length ? <details><summary>{t("Sources")}</summary><ul>{item.sources.map((source) => <li key={`${source.name}-${source.url}`}>
          {source.url ? <a href={source.url} target="_blank" rel="noreferrer">{source.name}</a> : source.name}
        </li>)}</ul></details> : null}
      </details>)}

      {canManageCellar && result?.producerRules ? (
        <details className="wine-maturity__override wine-maturity__producer-rule">
          <summary>{t("Cellar-only producer dates")}</summary>
          {result.producerRules.status !== "ok" ? (
            <p>{t("Confirm this wine’s canonical producer, cuvée, vintage and place before setting a producer rule.")}</p>
          ) : (
            <>
              <p>{t("Choose exactly which wines this rule covers. It belongs only to this cellar and never changes shared profiles or another cellar.")}</p>
              <p>{result.producerRules.context.producerName} · {result.producerRules.context.vintageYear} · {result.producerRules.context.regionName}</p>
              {result.producerRules.applicable.length > 0 ? (
                <ul className="wine-maturity__producer-rule-list">
                  {result.producerRules.applicable.map((rule) => (
                    <li key={rule.id}>
                      <span>{t(producerRuleScopeLabel(rule.scope))}: {rule.firstTrialYear} / {rule.bestStartYear}–{rule.bestEndYear}</span>
                      <button disabled={!isOnline || busyAction !== null}
                        onClick={() => void clearProducerRule(rule.id)} type="button">
                        {busyAction === `clear-producer-rule:${rule.id}` ? t("Clearing…") : t("Remove this rule")}
                      </button>
                    </li>
                  ))}
                </ul>
              ) : null}
              <form key={JSON.stringify([draftScope, sourceSession.epoch, result.producerRules.selected?.updatedAt, producerRuleSuggestedYears])}
                onChange={(event) => {
                  const target = event.nativeEvent.target
                if (!(target instanceof HTMLInputElement || target instanceof HTMLSelectElement)) return
                  if (!target.name) return
                  setProducerDraft((previous) => ({ scope: draftScope,
                    fields: { ...(previous?.scope === draftScope ? previous.fields : {}), [target.name]: target.value } }))
                }} onSubmit={(event) => void saveProducerRule(event)}>
                <label>{t("This rule applies to")}
                  <select defaultValue={producerFields.scope ?? result.producerRules.selected?.scope ??
                    (result.producerRules.context.appellationName
                      ? result.producerRules.context.productName ? "product" : "producer_appellation"
                      : "producer_region")} name="scope">
                    {result.producerRules.context.appellationName ? (
                      <>
                        {result.producerRules.context.productName ?
                          <option value="product">{t(producerRuleScopeLabel("product"))}</option> : null}
                        <option value="producer_appellation">{t(producerRuleScopeLabel("producer_appellation"))}</option>
                      </>
                    ) : null}
                    <option value="producer_region">{t(producerRuleScopeLabel("producer_region"))}</option>
                  </select>
                </label>
                <label>{t("Start tasting")}<input defaultValue={producerFields.firstTrialYear ?? producerRuleSuggestedYears?.firstTrialYear ?? ""}
                  min={result.producerRules.context.vintageYear ?? 1800} name="firstTrialYear" required type="number" /></label>
                <label>{t("Probable optimal period starts")}<input defaultValue={producerFields.bestStartYear ?? producerRuleSuggestedYears?.bestStartYear ?? ""}
                  min={result.producerRules.context.vintageYear ?? 1800} name="bestStartYear" required type="number" /></label>
                <label>{t("Probable optimal period ends")}<input defaultValue={producerFields.bestEndYear ?? producerRuleSuggestedYears?.bestEndYear ?? ""}
                  min={result.producerRules.context.vintageYear ?? 1800} name="bestEndYear" required type="number" /></label>
                <label>{t("Why these dates?")}<input defaultValue={producerFields.note ?? result.producerRules.selected?.note ?? ""}
                  maxLength={1000} name="note" required type="text" /></label>
                <div><button disabled={!isOnline || busyAction !== null} type="submit">
                  {busyAction === "producer-rule" ? t("Saving…") : t("Save cellar producer rule")}
                </button></div>
              </form>
            </>
          )}
        </details>
      ) : null}
    </section>
  )
}
