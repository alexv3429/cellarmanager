import { type FormEvent, useEffect, useState } from "react"

import {
  getDrinkingWindowReviewWorkspace,
  saveDrinkingWindowCandidateReview,
  stageDrinkingWindowCandidateAsDraft,
  type CandidateReviewDraft,
  type DrinkingWindowCandidate,
  type DrinkingWindowReviewWorkspace as Workspace,
  type ReviewDisposition,
  type ReviewScope,
  type RightsStatus,
} from "../data/drinkingWindowReview"
import { getReferenceDrafts, type ReferenceDraft } from "../data/drinkingWindowReferenceDrafts"
import { getReleaseWorkspace, type ReleaseWorkspace } from "../data/drinkingWindowReleaseWorkflow"
import {
  getProducerProfileCandidates,
  searchProducerCandidateReleases,
  stageProducerCandidateIntoDraft,
  type CanonicalReleaseOption,
} from "../data/drinkingWindowProducerImport"
import { useLanguage } from "../i18n/useLanguage"
import { Notice } from "./Notice"
import { DrinkingWindowReleasePanel } from "./DrinkingWindowReleasePanel"
import { FullProfileExchangePanel } from "./FullProfileExchangePanel"
import { CanonicalReleaseCreation } from "./CanonicalReleaseCreation"
import { CurationPlaceCreation } from "./CurationPlaceCreation"
import { ProducerProfileImportPanel } from "./ProducerProfileImportPanel"
import { ReferenceDraftReview } from "./ReferenceDraftReview"
import { ProfileGovernanceInbox } from "./ProfileGovernanceInbox"
import { ImportedProfileContributions, SharedProfileLibrary } from "./SharedProfileLibrary"
import { SelectiveRevisionPanel } from "./SelectiveRevisionPanel"
import { SelectiveRestorePanel } from "./SelectiveRestorePanel"
import { getCommonLibraryWork, type CommonWorkItem, type CommonWorkPage } from "../data/commonLibraryWork"
import { listSelectiveVersions, type SelectiveVersion } from "../data/selectiveReference"
import { ImportedIdentityTasks } from "./ImportedIdentityTasks"

interface Props { householdId: string; isOnline: boolean }

interface FormState {
  scope: ReviewScope | ""
  first: string
  bestStart: string
  bestEnd: string
  group: string
  rationale: string
  urls: string
  rights: RightsStatus
  disposition: ReviewDisposition
}

function formFor(candidate: DrinkingWindowCandidate): FormState {
  const review = candidate.review
  const suppliedProposal = candidate.sourceIdentity.origin === "cellar-owner-proposal"
    || candidate.sourceIdentity.origin === "producer-exchange"
  const suppliedRationale = suppliedProposal && typeof candidate.sourceIdentity.rationale === "string"
    ? candidate.sourceIdentity.rationale : ""
  const suppliedUrls = suppliedProposal && Array.isArray(candidate.sourceIdentity.evidence_urls)
    ? candidate.sourceIdentity.evidence_urls.filter((url): url is string => typeof url === "string") : []
  return {
    scope: review?.proposedScope ?? (candidate.candidateScope === "quarantine" ? "" : candidate.candidateScope as ReviewScope),
    first: String(review?.firstTrialYear ?? candidate.firstTrialYear ?? ""),
    bestStart: String(review?.bestStartYear ?? candidate.bestStartYear ?? ""),
    bestEnd: String(review?.bestEndYear ?? candidate.bestEndYear ?? ""),
    group: review?.ageingGroupNote ?? String(candidate.sourceIdentity.historical_bin ?? ""),
    rationale: review?.rationale ?? suppliedRationale,
    urls: review?.evidenceUrls.join("\n") ?? suppliedUrls.join("\n"),
    rights: review?.rightsStatus ?? "unverified",
    disposition: review?.disposition ?? "investigate",
  }
}

function optionalYear(value: string): number | null {
  if (!value.trim()) return null
  const number = Number(value)
  if (!Number.isInteger(number) || number < 1800 || number > 2300) throw new Error("Enter a valid year or leave it blank")
  return number
}

function label(value: unknown): string {
  return typeof value === "string" && value.trim() ? value : "—"
}

function sourceLabel(candidate: DrinkingWindowCandidate): string {
  if (candidate.sourceIdentity.origin === "cellar-owner-proposal") return "Cellar owner suggestion"
  if (candidate.sourceIdentity.origin === "producer-exchange") return "Producer research profile"
  return candidate.sourceLocator
}

export function DrinkingWindowReviewWorkspace({ householdId, isOnline }: Props) {
  const { t } = useLanguage()
  const [workspace, setWorkspace] = useState<Workspace | null>(null)
  const [selectedId, setSelectedId] = useState<string | null>(null)
  const [selectedPackageHash, setSelectedPackageHash] = useState<string | null>(null)
  const [releaseQuery, setReleaseQuery] = useState("")
  const [releaseOptions, setReleaseOptions] = useState<CanonicalReleaseOption[]>([])
  const [chosenReleaseId, setChosenReleaseId] = useState("")
  const [identityReason, setIdentityReason] = useState("")
  const [searchingReleases, setSearchingReleases] = useState(false)
  const [form, setForm] = useState<FormState | null>(null)
  const [loading, setLoading] = useState(false)
  const [saving, setSaving] = useState(false)
  const [staging, setStaging] = useState(false)
  const [baseDrafts, setBaseDrafts] = useState<ReferenceDraft[]>([])
  const [releaseOverview, setReleaseOverview] = useState<ReleaseWorkspace | null>(null)
  const [baseVersionId, setBaseVersionId] = useState("")
  const [draftRefreshKey, setDraftRefreshKey] = useState(0)
  const [stagedVersionId, setStagedVersionId] = useState<string | null>(null)
  const [selectiveVersionId, setSelectiveVersionId] = useState<string | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [message, setMessage] = useState<string | null>(null)
  const [activeTab, setActiveTab] = useState<"dashboard" | "profiles" | "import" | "contributions" | "proposals" | "publication" | "history" | "legacy-publication">("dashboard")
  const [profileToReview, setProfileToReview] = useState<string | null>(null)
  const [candidateQuery, setCandidateQuery] = useState("")
  const [candidateLimit, setCandidateLimit] = useState(10)
  const [work, setWork] = useState<CommonWorkPage | null>(null)
  const [workError, setWorkError] = useState("")
  const [workBusy, setWorkBusy] = useState(false)
  const [workTarget, setWorkTarget] = useState<CommonWorkItem | null>(null)
  const [libraryQuery, setLibraryQuery] = useState("")
  const [selectiveVersions, setSelectiveVersions] = useState<SelectiveVersion[] | null>(null)

  async function refresh() {
    if (!isOnline) return
    setLoading(true)
    setError(null)
    try {
      const [next, references, release] = await Promise.all([
        selectedPackageHash ? getProducerProfileCandidates(selectedPackageHash) : getDrinkingWindowReviewWorkspace(),
        getReferenceDrafts(),
        getReleaseWorkspace(),
      ])
      setWorkspace(next)
      setBaseDrafts(references.drafts)
      setReleaseOverview(release)
      setBaseVersionId((previous) => references.drafts.some((draft) => draft.versionId === previous) ? previous : "")
      if (selectedId) {
        const candidate = next.candidates.find((item) => item.id === selectedId)
        if (candidate) setForm(formFor(candidate))
      }
    } catch (caught: unknown) {
      setError(caught instanceof Error ? caught.message : "Unable to load drinking-window reviews")
    } finally {
      setLoading(false)
    }
  }

  useEffect(() => {
    setWorkspace(null)
    if (!isOnline) return
    let cancelled = false
    void Promise.all([
      selectedPackageHash ? getProducerProfileCandidates(selectedPackageHash) : getDrinkingWindowReviewWorkspace(),
      getReferenceDrafts(),
      getReleaseWorkspace(),
    ])
      .then(([next, references, release]) => {
        if (!cancelled) {
          setWorkspace(next)
          setBaseDrafts(references.drafts)
          setReleaseOverview(release)
        }
      })
      .catch((caught: unknown) => {
        if (!cancelled) setError(caught instanceof Error ? caught.message : "Unable to load drinking-window reviews")
      })
    return () => { cancelled = true }
  }, [isOnline, selectedPackageHash])

  useEffect(() => {
    if (!isOnline || (activeTab !== "dashboard" && activeTab !== "proposals")) return
    let cancelled = false
    setWorkBusy(true); setWorkError("")
    void getCommonLibraryWork().then((page) => { if (!cancelled) setWork(page) })
      .catch((caught: unknown) => { if (!cancelled) { setWork(null); setWorkError(caught instanceof Error ? caught.message : "Unable to load the work list") } })
      .finally(() => { if (!cancelled) setWorkBusy(false) })
    void listSelectiveVersions().then((versions) => { if (!cancelled) setSelectiveVersions(versions) })
      .catch(() => { if (!cancelled) setSelectiveVersions(null) })
    return () => { cancelled = true }
  }, [isOnline, activeTab, draftRefreshKey])

  async function moreWork() {
    if (!work || workBusy) return
    setWorkBusy(true); setWorkError("")
    try { const page = await getCommonLibraryWork(work.items.length)
      setWork((previous) => previous ? { ...page, items: [...previous.items, ...page.items] } : page) }
    catch (caught: unknown) { setWorkError(caught instanceof Error ? caught.message : "Unable to load the work list") }
    finally { setWorkBusy(false) }
  }

  const selected = workspace?.candidates.find((item) => item.id === selectedId) ?? null
  if (!workspace?.eligible) return null
  const normalizedQuery = candidateQuery.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLocaleLowerCase().trim()
  const filteredCandidates = workspace.candidates.filter((candidate) =>
    [candidate.sourceIdentity.producer, candidate.sourceIdentity.cuvee, candidate.sourceIdentity.appellation,
      candidate.sourceIdentity.region, candidate.vintageYear].map((value) => String(value ?? ""))
      .join(" ").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLocaleLowerCase().includes(normalizedQuery))

  function select(candidate: DrinkingWindowCandidate) {
    setSelectedId(candidate.id)
    setForm(formFor(candidate))
    setReleaseQuery(String(candidate.sourceIdentity.cuvee ?? "").trim())
    setReleaseOptions([])
    setChosenReleaseId("")
    setIdentityReason("")
    setError(null)
    setMessage(null)
  }

  async function save(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (!selected || !form || !isOnline) return
    setSaving(true)
    setError(null)
    setMessage(null)
    try {
      if (!form.scope) throw new Error(t("Choose a proposal scope before saving"))
      const draft: CandidateReviewDraft = {
        candidateId: selected.id,
        expectedReviewId: selected.review?.id ?? null,
        proposedScope: form.scope,
        firstTrialYear: optionalYear(form.first),
        bestStartYear: optionalYear(form.bestStart),
        bestEndYear: optionalYear(form.bestEnd),
        ageingGroupNote: form.group.trim(),
        rationale: form.rationale.trim(),
        evidenceUrls: form.urls.split(/\r?\n/).map((url) => url.trim()).filter(Boolean),
        rightsStatus: form.rights,
        disposition: form.disposition,
      }
      await saveDrinkingWindowCandidateReview(draft)
      setMessage(t("Review draft saved. No drinking-window advice changed."))
      await refresh()
    } catch (caught: unknown) {
      setError(caught instanceof Error ? caught.message : "Unable to save review draft")
    } finally {
      setSaving(false)
    }
  }

  async function stage() {
    if (!selected?.review || !baseVersionId || !isOnline) return
    setStaging(true)
    setError(null)
    setMessage(null)
    try {
      const result = await stageDrinkingWindowCandidateAsDraft({
        candidateId: selected.id,
        expectedReviewId: selected.review.id,
        baseVersionId,
      })
      setMessage(t("Shared draft version {version} created. Dates are not published; evidence and all subjects still need review.", {
        version: String(result.versionNumber),
      }))
      setBaseVersionId("")
      await refresh()
      setDraftRefreshKey((value) => value + 1)
    } catch (caught: unknown) {
      setError(caught instanceof Error ? caught.message : "Unable to create a shared draft")
    } finally {
      setStaging(false)
    }
  }

  async function searchReleases() {
    if (!selected || !isOnline) return
    setSearchingReleases(true)
    setError(null)
    try {
      setReleaseOptions(await searchProducerCandidateReleases(selected.id, releaseQuery))
      setChosenReleaseId("")
    } catch (caught: unknown) {
      setError(caught instanceof Error ? caught.message : "Unable to search shared wines")
    } finally {
      setSearchingReleases(false)
    }
  }

  async function stageProducer() {
    if (!selected?.review || !baseVersionId || !chosenReleaseId || !isOnline) return
    setStaging(true)
    setError(null)
    setMessage(null)
    try {
      await stageProducerCandidateIntoDraft({
        candidateId: selected.id,
        expectedReviewId: selected.review.id,
        versionId: baseVersionId,
        releaseId: chosenReleaseId,
        identityReason,
      })
      setMessage(t("Release added to the unpublished draft. Evidence links and a fresh reference review are still required."))
      await refresh()
      setDraftRefreshKey((value) => value + 1)
    } catch (caught: unknown) {
      setError(caught instanceof Error ? caught.message : "Unable to stage producer proposal")
    } finally {
      setStaging(false)
    }
  }

  return <section className="research-inbox drinking-window-review-workspace">
    {!isOnline ? <Notice tone="warning">{t("Reconnect to review shared drinking windows.")}</Notice> : null}
    {error ? <Notice role="alert" tone="warning">{error}</Notice> : null}
    {message ? <Notice role="status" tone="success">{message}</Notice> : null}

    <nav aria-label={t("Shared database tasks")} className="shared-reference-admin__tabs">
      {(["dashboard", "profiles", "import", "contributions", "proposals", "publication", "history"] as const).map((tab) =>
        <button key={tab} type="button" aria-current={activeTab === tab ? "page" : undefined}
          onClick={() => { setProfileToReview(null); setWorkTarget(null); setLibraryQuery(""); setActiveTab(tab) }}>{t({ dashboard: "Dashboard", profiles: "Profile library",
            import: "Import a profile", contributions: "Imported contributions", proposals: "To review", publication: "Publication", history: "History and restore" }[tab])}</button>
      )}
    </nav>

    {activeTab === "dashboard" ? <div className="shared-reference-admin__dashboard">
      <h3>{t("At a glance")}</h3>
      {releaseOverview ? <p>{releaseOverview.versions.some((version) => version.status === "active")
        ? t("A shared reference is published.") : t("No shared reference is published.")}</p>
        : <p>{t("Checking publication status…")}</p>}
      <button type="button" onClick={() => { setWorkTarget(null); setLibraryQuery(""); setActiveTab("profiles") }}>{t("Browse profiles")}</button>
      <button type="button" onClick={() => setActiveTab("proposals")}>{t("To review")}: {workspace.identityRequests.length} {t("missing identities")} · {workspace.candidates.length} {t("loaded candidates")}</button>
      {work ? <p>{work.total} {t("information entries to review")} · {work.withoutSupport} {t("without an attached supporting source")}</p> : null}
      {workError ? <Notice role="alert" tone="warning">{t(workError)}</Notice> : null}
      <button type="button" onClick={() => setActiveTab("publication")}>{t("Review publications")}{selectiveVersions ? ` · ${selectiveVersions.length} ${t("selective revisions in preparation")}` : ""}</button>
    </div> : null}

    {activeTab === "profiles" ? profileToReview ? <>
      <button type="button" onClick={() => setProfileToReview(null)}>{t("Back to profiles")}</button>
      <FullProfileExchangePanel isOnline={isOnline} mode="review" initialProfileId={profileToReview}
        onStaged={(versionId) => {
          setStagedVersionId(versionId)
          setProfileToReview(null)
          setActiveTab("profiles")
          setMessage(t("The imported dates are in preparation. Find the profile below and choose which dates to publish."))
          void refresh()
          setDraftRefreshKey((value) => value + 1)
        }} />
    </> : <SharedProfileLibrary isOnline={isOnline} initialTask={workTarget} initialQuery={libraryQuery} onImport={() => setActiveTab("import")}
      onReview={(id) => setProfileToReview(id)} onRevisionPrepared={(id) => {
        setSelectiveVersionId(id); setActiveTab("publication")
      }} /> : null}

    {activeTab === "import" ? <>
      <h3>{t("Import a profile")}</h3>
      <p>{t("1. Import → 2. Match identities → 3. Review changes → 4. Approve preparation")}</p>
      <p>{t("Importing does not publish dates. Existing reviewed mappings are reused when available.")}</p>
      {profileToReview ? <>
        <button type="button" onClick={() => setProfileToReview(null)}>{t("Back to the imported file")}</button>
        <FullProfileExchangePanel isOnline={isOnline} mode="review" initialProfileId={profileToReview}
          onStaged={(versionId) => { setStagedVersionId(versionId); setProfileToReview(null)
            setMessage(t("The profile remains in imported contributions. Detected pending tasks appear under To review."))
            setDraftRefreshKey((value) => value + 1) }} />
      </> : <FullProfileExchangePanel isOnline={isOnline} mode="import" onImported={setProfileToReview} />}
      <details><summary>{t("Other import tools")}</summary>
        <ProducerProfileImportPanel isOnline={isOnline} selectedHash={selectedPackageHash}
          onSelect={(hash) => { setSelectedId(null); setForm(null); setSelectedPackageHash(hash); setActiveTab("proposals") }} />
      </details>
    </> : null}

    {activeTab === "contributions" ? <ImportedProfileContributions isOnline={isOnline} onImport={() => setActiveTab("import")}
      onReview={(id) => { setProfileToReview(id); setActiveTab("profiles") }} /> : null}

    {activeTab === "publication" ? <>
      <SelectiveRevisionPanel isOnline={isOnline} preferredVersionId={selectiveVersionId ?? undefined}
        onPublished={async () => { setSelectiveVersionId(null); await refresh(); setDraftRefreshKey((value) => value + 1) }} />
      <details><summary>{t("Review dates and sources")}</summary>
        <ReferenceDraftReview key={`review-${draftRefreshKey}`} isOnline={isOnline} />
      </details>
    </> : null}

    {activeTab === "history" ? <>
      <SelectiveRestorePanel isOnline={isOnline}
        onChanged={async () => { await refresh(); setDraftRefreshKey((value) => value + 1) }} />
      <details><summary>{t("Advanced historical tools")}</summary>
        <p>{t("The older publication workflow can publish a whole draft. It is separate from selective publication.")}</p>
        <button type="button" onClick={() => setActiveTab("legacy-publication")}>{t("Open the older whole-version workflow")}</button>
      </details>
    </> : null}

    {activeTab === "legacy-publication" ? <section>
      <button type="button" onClick={() => setActiveTab("history")}>{t("Back to history")}</button>
      <h3>{t("Whole-version publication (older workflow)")}</h3>
      <Notice tone="warning">{t("This historical workflow publishes a whole draft, not a selected profile. Use selective publication for ordinary changes.")}</Notice>
      <DrinkingWindowReleasePanel key={`release-${draftRefreshKey}`} householdId={householdId} isOnline={isOnline} view="publication"
        preferredVersionId={stagedVersionId ?? undefined}
        onChanged={async () => { await refresh(); setDraftRefreshKey((value) => value + 1) }} />
    </section> : null}

    {activeTab === "proposals" ? <>

    <h3>{t("To review")}</h3>
    <button type="button" disabled={!isOnline || loading} onClick={() => { setDraftRefreshKey((value) => value + 1); void refresh() }}>{loading ? t("Refreshing…") : t("Refresh")}</button>
    <section><h4>{t("Information and sources to review")}</h4>
      <p>{t("A supporting source must still be checked for scope and rights; an attached source is not an approval.")}</p>
      {workError ? <Notice role="alert" tone="warning">{t(workError)}</Notice> : null}
      {work ? <><p>{work.total} {t("information entries to review")} · {work.withoutSupport} {t("without an attached supporting source")}</p>
        <ul className="drinking-window-review-list">{work.items.map((item) => <li key={item.id}>
          <button type="button" onClick={() => { setWorkTarget(item); setProfileToReview(null); setActiveTab("profiles") }}>{item.subjectName}</button>
          <span>{t(item.family === "grape" ? "Grape" : item.family === "structure" ? "Sensory profile" : "Information")}
            {` · ${t(item.hasSupport ? "Information to review" : "Supporting source to add or verify")}`}</span>
        </li>)}</ul>
        {work.hasMore ? <button type="button" disabled={workBusy} onClick={() => void moreWork()}>{t("Show more tasks")}</button> : null}
      </> : workBusy ? <p>{t("Loading…")}</p> : null}
    </section>
    <ImportedIdentityTasks isOnline={isOnline} onOpen={(id) => { setWorkTarget(null); setProfileToReview(id); setActiveTab("profiles") }} />
    <ProfileGovernanceInbox isOnline={isOnline} />

    <details><summary>{t("Missing shared wine identities")} ({workspace.identityRequests.length})</summary>
    <p>{t("These owner requests need identity research. This queue cannot rename or link their wines.")}</p>
    {workspace.identityRequests.length === 0 ? <p>{t("No pending identity requests.")}</p> :
      <ul className="drinking-window-review-list">{workspace.identityRequests.map((request) =>
        <li key={request.id}>
          <strong>{request.producer ?? "—"} · {request.cuvee ?? "—"} · {request.vintage ?? t("No vintage")}</strong>
          <span>{request.appellation ?? "—"} · {request.region ?? "—"} · {request.color ?? "—"}</span>
          {request.sourceChanged ? <small>{t("Owner data changed since this request; verify before acting.")}</small> : null}
          {request.producer ? <button type="button" onClick={() => { setWorkTarget(null); setLibraryQuery(request.producer ?? ""); setActiveTab("profiles") }}>
            {t("Search this producer in the shared library")}</button> : null}
        </li>
      )}</ul>}
    </details>

    <h3>{t("Reference candidates")} ({workspace.candidates.length})</h3>
    <p>{t("Workbook and cellar-owner suggestions are unverified candidates, not approved advice. Check the exact wine, three dates, evidence and reuse rights.")}</p>
    <label>{t("Search suggestions")}
      <input value={candidateQuery} onChange={(event) => { setCandidateQuery(event.target.value); setCandidateLimit(10) }} />
    </label>
    {workspace.candidates.length === 0 ? <p>{t("No staged reference candidates yet.")}</p> :
      <div className="drinking-window-review-layout">
        <div hidden={Boolean(selected)}><ul className="drinking-window-review-list">{filteredCandidates.slice(0, candidateLimit).map((candidate) =>
          <li key={candidate.id}>
            <button type="button" aria-pressed={selectedId === candidate.id} onClick={() => select(candidate)}>
              {label(candidate.sourceIdentity.producer || candidate.sourceIdentity.region)} · {label(candidate.sourceIdentity.cuvee)} · {candidate.vintageYear ?? "—"}
            </button>
            <small>{t(sourceLabel(candidate))} · {candidate.review?.disposition ?? t("Not reviewed")}</small>
          </li>
        )}</ul>
        {filteredCandidates.length > candidateLimit ? <button type="button" onClick={() => setCandidateLimit((limit) => limit + 10)}>{t("Show more suggestions")}</button> : null}
        {!filteredCandidates.length ? <p>{t("No suggestions match this search.")}</p> : null}
        </div>
        {selected && form ? <form className="drinking-window-review-form" onSubmit={(event) => void save(event)}>
          <button type="button" onClick={() => { setSelectedId(null); setForm(null) }}>{t("Back to suggestions")}</button>
          <h4>{t("Review candidate")}: {t(sourceLabel(selected))}</h4>
          <p>{t("Original source")}: {label(selected.sourceIdentity.producer)} · {label(selected.sourceIdentity.cuvee)} · {label(selected.sourceIdentity.appellation)} · {label(selected.sourceIdentity.region)} · {selected.vintageYear ?? "—"} · {selected.wineColor ?? "—"}</p>
          {selected.sourceIdentity.origin === "cellar-owner-proposal" || selected.sourceIdentity.origin === "producer-exchange"
            ? <p>{t("Original dates")}: {selected.firstTrialYear ?? "—"} / {selected.bestStartYear ?? "—"}–{selected.bestEndYear ?? "—"} · {t("Bottle size: {size} ml", { size: String(selected.sourceIdentity.format_ml ?? "—") })}</p>
            : <p>{t("Original ageing category")}: {label(selected.sourceIdentity.historical_bin)} · {t("Original dates")}: {selected.bestStartYear ?? "—"}–{selected.bestEndYear ?? "—"}</p>}
          {selected.sourceIdentity.origin === "cellar-owner-proposal" || selected.sourceIdentity.origin === "producer-exchange"
            ? <p>{t("Submitted reasoning to verify")}: {label(selected.sourceIdentity.rationale)}</p> : null}
          {selected.reviewReason ? <p>{t("Review issue")}: {selected.reviewReason}</p> : null}
          <label>{t("Proposed scope")}
            <select value={form.scope} onChange={(event) => setForm({ ...form, scope: event.target.value as ReviewScope })}>
              <option value="">{t("Choose a scope")}</option>
              <option value="release">{t("Exact wine and vintage")}</option>
              <option value="producer_appellation">{t("Producer and appellation")}</option>
              <option value="producer_region">{t("Producer and region")}</option>
              <option value="appellation">{t("Appellation")}</option>
              <option value="region">{t("Region")}</option>
            </select>
          </label>
          <div className="drinking-window-review-years">
            <label>{t("Start tasting")}<input inputMode="numeric" type="number" min="1800" max="2300" value={form.first} onChange={(event) => setForm({ ...form, first: event.target.value })} /></label>
            <label>{t("Optimum starts")}<input inputMode="numeric" type="number" min="1800" max="2300" value={form.bestStart} onChange={(event) => setForm({ ...form, bestStart: event.target.value })} /></label>
            <label>{t("Optimum ends")}<input inputMode="numeric" type="number" min="1800" max="2300" value={form.bestEnd} onChange={(event) => setForm({ ...form, bestEnd: event.target.value })} /></label>
          </div>
          <label>{t("Ageing category / applicability to verify")}
            <input maxLength={500} value={form.group} onChange={(event) => setForm({ ...form, group: event.target.value })} />
          </label>
          <label>{t("Evidence links (one HTTPS URL per line)")}
            <textarea value={form.urls} onChange={(event) => setForm({ ...form, urls: event.target.value })} />
          </label>
          <label>{t("Evidence and date rationale")}
            <textarea required minLength={10} maxLength={2000} value={form.rationale} onChange={(event) => setForm({ ...form, rationale: event.target.value })} />
          </label>
          <label>{t("Source reuse rights")}
            <select value={form.rights} onChange={(event) => setForm({ ...form, rights: event.target.value as RightsStatus })}>
              <option value="unverified">{t("Not verified")}</option>
              <option value="reuse-allowed">{t("Reuse checked")}</option>
              <option value="restricted">{t("Restricted")}</option>
            </select>
          </label>
          <label>{t("Draft disposition")}
            <select value={form.disposition} onChange={(event) => setForm({ ...form, disposition: event.target.value as ReviewDisposition })}>
              <option value="investigate">{t("Needs research")}</option>
              <option value="propose">{t("Complete proposal")}</option>
              <option value="reject">{t("Reject candidate")}</option>
            </select>
          </label>
          <button type="submit" disabled={!isOnline || saving}>{saving ? t("Saving…") : t("Save review draft")}</button>
          <small>{t("Saving a draft does not publish or change drinking-window advice.")}</small>
          {selected.review?.disposition === "propose" && selected.review.proposedScope === "release"
            && selected.sourceIdentity.origin === "cellar-owner-proposal" ? <div className="drinking-window-review-staging">
              <h4>{t("Prepare a new shared draft")}</h4>
              <p>{t("The saved proposal will be added to a copy of the selected draft. The current draft and cellar advice stay unchanged. Sources must still be linked and every subject reviewed before publication.")}</p>
              <label>{t("Copy this draft version")}
                <select value={baseVersionId} onChange={(event) => setBaseVersionId(event.target.value)}>
                  <option value="">{t("Choose a draft version")}</option>
                  {baseDrafts.map((draft) => <option key={draft.versionId} value={draft.versionId}>
                    {t("Reference version {number}", { number: String(draft.versionNumber) })} · {draft.subjects.length} {t("subjects")}
                  </option>)}
                </select>
              </label>
              <button type="button" disabled={!isOnline || staging || saving || !baseVersionId
                || JSON.stringify(form) !== JSON.stringify(formFor(selected))}
                onClick={() => void stage()}>
                {staging ? t("Preparing…") : t("Create a new unpublished draft")}
              </button>
              {JSON.stringify(form) !== JSON.stringify(formFor(selected))
                ? <small>{t("Save your changes before preparing the draft.")}</small> : null}
            </div> : null}
          {selected.review?.disposition === "propose" && selected.review.proposedScope === "release"
            && selected.sourceIdentity.origin === "producer-exchange" ? <div className="drinking-window-review-staging">
              <h4>{t("Add this reviewed release to an unpublished profile draft")}</h4>
              <p>{t("Confirm the canonical wine identity. This adds only this release to the draft; it does not publish dates. Check and link the sources on the draft before approving it.")}</p>
              <CurationPlaceCreation key={selected.id} isOnline={isOnline}
                initialRegionName={String(selected.sourceIdentity.region ?? "")}
                initialAppellationName={String(selected.sourceIdentity.appellation ?? "")} />
              <label>{t("Search shared wines")}
                <input value={releaseQuery} onChange={(event) => setReleaseQuery(event.target.value)} />
              </label>
              <button type="button" disabled={!isOnline || searchingReleases || releaseQuery.trim().length < 2}
                onClick={() => void searchReleases()}>{searchingReleases ? t("Searching…") : t("Search exact releases")}</button>
              <label>{t("Confirmed wine and vintage")}
                <select value={chosenReleaseId} onChange={(event) => setChosenReleaseId(event.target.value)}>
                  <option value="">{t("Choose the exact shared wine")}</option>
                  {releaseOptions.map((option) => <option key={option.releaseId} value={option.releaseId}>
                    {option.producer} · {option.cuvee} · {option.vintage}
                  </option>)}
                </select>
              </label>
              {typeof selected.vintageYear === "number" ? <CanonicalReleaseCreation key={selected.id}
                candidateId={selected.id} expectedReviewId={selected.review.id}
                proposedProducer={String(selected.sourceIdentity.producer ?? "")}
                proposedCuvee={String(selected.sourceIdentity.cuvee ?? "")}
                vintage={selected.vintageYear} isOnline={isOnline}
                onCreated={(releaseId, producer, cuvee, reason) => {
                  setReleaseOptions((current) => current.some((item) => item.releaseId === releaseId)
                    ? current : [...current, { releaseId, producer, cuvee, vintage: selected.vintageYear! }])
                  setChosenReleaseId(releaseId)
                  setIdentityReason(reason)
                }} /> : null}
              <label>{t("Why is this the same wine?")}
                <textarea minLength={10} maxLength={1000} value={identityReason}
                  onChange={(event) => setIdentityReason(event.target.value)} />
              </label>
              <label>{t("Unpublished profile draft")}
                <select value={baseVersionId} onChange={(event) => setBaseVersionId(event.target.value)}>
                  <option value="">{t("Choose a draft version")}</option>
                  {baseDrafts.map((draft) => <option key={draft.versionId} value={draft.versionId}>
                    {t("Reference version {number}", { number: String(draft.versionNumber) })}
                  </option>)}
                </select>
              </label>
              <button type="button" disabled={!isOnline || staging || saving || !baseVersionId
                || !chosenReleaseId || identityReason.trim().length < 10
                || JSON.stringify(form) !== JSON.stringify(formFor(selected))}
                onClick={() => void stageProducer()}>
                {staging ? t("Preparing…") : t("Add to unpublished draft")}
              </button>
              {JSON.stringify(form) !== JSON.stringify(formFor(selected))
                ? <small>{t("Save your changes before preparing the draft.")}</small> : null}
            </div> : null}
        </form> : null}
      </div>}
    </> : null}
  </section>
}
