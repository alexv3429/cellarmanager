import { useEffect, useState } from "react"

import {
  createProfileIdentityBatch,
  exportFullProfileExchange,
  getReviewedProfileMappings,
  getReviewedPlaceIdentity,
  previewPlaceIdentity,
  confirmPlaceIdentity,
  importFullProfileExchange,
  listFullProfileExchanges,
  previewProfileIdentityBatch,
  previewProfileStaging,
  previewFullProfileExchange,
  suggestProfileIdentities,
  suggestProfilePlaces,
  stageSelectedProfileWindows,
  type FullProfileImport,
  type FullProfilePreview,
  type ProfileIdentityMap,
  type ProfileIdentitySuggestions,
  type ProfilePlaceSuggestions,
  type ProfileIdentityBatchPreview,
  type ProfileStagePreview,
  type ReviewedPlaceIdentity,
} from "../data/drinkingWindowProfileExchange"
import { searchCurationTargets, type CurationTarget } from "../data/drinkingWindowFallbackAuthoring"
import { createWorkingDraft, getReleaseWorkspace, type ReferenceVersionSummary } from "../data/drinkingWindowReleaseWorkflow"
import { useLanguage } from "../i18n/useLanguage"
import { CurationClimatCreation } from "./CurationClimatCreation"
import { Notice } from "./Notice"
import { ProfileLwinSearch } from "./ProfileLwinSearch"
import { ImportedProducerStyle } from "./ImportedProducerStyle"
import { ImportedPlaceFacts } from "./ImportedPlaceFacts"
import { ImportedCuveeFacts } from "./ImportedCuveeFacts"
import { ImportedCuveeStructure } from "./ImportedCuveeStructure"
import { ImportKnowledgeBatch, type KnowledgeBatchSummary } from "./ImportKnowledgeBatch"
import { ConfirmProfileIdentities } from "./ConfirmProfileIdentities"

interface Props {
  isOnline: boolean
  onStaged?: (versionId: string) => void
  onImported?: (id: string) => void
  initialProfileId?: string
  mode?: "import" | "review" | "both"
}

function mergeReviewedMappings(suggested: ProfileIdentityMap, reviewed: ProfileIdentityMap): ProfileIdentityMap {
  const suggestedCuvees = reviewed.producer_id && reviewed.producer_id !== suggested.producer_id
    ? undefined : suggested.cuvees
  const result = { ...suggested, ...reviewed }
  delete result.cuvees
  if (suggestedCuvees || reviewed.cuvees) result.cuvees = { ...suggestedCuvees, ...reviewed.cuvees }
  for (const kind of ["regions", "appellations", "release_appellations"] as const) {
    if (suggested[kind] || reviewed[kind]) result[kind] = { ...suggested[kind], ...reviewed[kind] }
  }
  return result
}

function withExactPlaces(suggested: ProfileIdentityMap, places: ProfilePlaceSuggestions): ProfileIdentityMap {
  const regions = Object.fromEntries(places.regions.filter((item) => item.reason === "exact_canonical")
    .map((item) => [item.sourceName, item.targetId]))
  const appellations = Object.fromEntries(places.appellations.filter((item) => item.reason === "exact_canonical")
    .map((item) => [item.sourceName, item.targetId]))
  return { ...suggested,
    ...(Object.keys(regions).length ? { regions: { ...regions, ...suggested.regions } } : {}),
    ...(Object.keys(appellations).length ? { appellations: { ...appellations, ...suggested.appellations } } : {}),
  }
}

function profileReleaseChoices(document: FullProfilePreview | null) {
  if (document?.kind !== "producer") return []
  const cuvees = new Map(((document.document.cuvees || []) as Record<string, unknown>[])
    .map((cuvee) => [String(cuvee.id), String(cuvee.name)]))
  const releases = (document.document.exact_release_calibrations || []) as Record<string, unknown>[]
  const choices = new Map<string, { key: string; label: string; formats: Set<number> }>()
  for (const release of releases) {
    const key = `${release.cuvee_id}|${release.vintage}`
    const existing = choices.get(key) || {
      key, label: `${cuvees.get(String(release.cuvee_id)) || String(release.cuvee_id)} · ${release.vintage}`,
      formats: new Set<number>(),
    }
    existing.formats.add(Number(release.format_ml))
    choices.set(key, existing)
  }
  return [...choices.values()].sort((a, b) => a.label.localeCompare(b.label))
}

function CanonicalMappingSearch({ kind, suggestedName, selectedId, selectedExternalLabel, onSelect, disabled }: {
  kind: "producer" | "product" | "region" | "appellation"; suggestedName: string; selectedId: string
  selectedExternalLabel?: string
  onSelect: (id: string, label: string) => void; disabled: boolean
}) {
  const { t } = useLanguage()
  const [query, setQuery] = useState(suggestedName)
  const [results, setResults] = useState<CurationTarget[]>([])
  const [selectedLabel, setSelectedLabel] = useState("")
  const [error, setError] = useState("")
  async function search() {
    setError("")
    try { setResults(await searchCurationTargets(kind, query)) }
    catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Search failed") }
  }
  return <div className="drinking-window-profile-mapping-search">
    <label>{kind === "producer" ? t("Shared producer") : kind === "product" ? t("Shared cuvée")
      : kind === "region" ? t("Shared region") : t("Shared appellation")}
      <input value={query} disabled={disabled} onChange={(event) => setQuery(event.target.value)} />
    </label>
    <button type="button" disabled={disabled || query.trim().length < 2}
      onClick={() => void search()}>{t("Search canonical identities")}</button>
    {selectedId ? <p>{t("Selected")}: {selectedExternalLabel || selectedLabel || t("Existing shared reference")}</p> : null}
    {error ? <Notice role="alert" tone="warning">{error}</Notice> : null}
    {results.length ? <ul>{results.map((item) => <li key={item.id}>
      <button type="button" disabled={disabled} onClick={() => {
        setSelectedLabel(`${item.label} · ${item.detail}`)
        onSelect(item.id, item.label)
        setResults([])
      }}>{item.label} · {item.detail}</button>
    </li>)}</ul> : null}
  </div>
}

export function ConfirmPlaceProfileIdentity({ profileId, kind, place, disabled }: {
  profileId: string; kind: "region" | "appellation"; place: Record<string, unknown>; disabled: boolean
}) {
  const { t } = useLanguage()
  const [existing, setExisting] = useState<ReviewedPlaceIdentity | null>(null)
  const [regionId, setRegionId] = useState("")
  const [placeId, setPlaceId] = useState("")
  const [preview, setPreview] = useState<Awaited<ReturnType<typeof previewPlaceIdentity>> | null>(null)
  const [reason, setReason] = useState("")
  const [confirmed, setConfirmed] = useState(false)
  const [changing, setChanging] = useState(false)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState("")
  useEffect(() => {
    let cancelled = false
    void getReviewedPlaceIdentity(profileId).then((value) => { if (!cancelled) setExisting(value) })
      .catch((caught: unknown) => { if (!cancelled) setError(caught instanceof Error ? caught.message : "Unable to read this identity") })
    return () => { cancelled = true }
  }, [profileId])
  async function inspect() {
    setBusy(true); setError(""); setPreview(null); setConfirmed(false)
    try { setPreview(await previewPlaceIdentity(profileId, regionId, kind === "region" ? regionId : placeId)) }
    catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Unable to preview identities") }
    finally { setBusy(false) }
  }
  async function save() {
    if (!preview || !confirmed) return
    setBusy(true); setError("")
    try {
      await confirmPlaceIdentity(profileId, regionId, kind === "region" ? regionId : placeId, preview.fingerprint, reason.trim())
      setExisting(await getReviewedPlaceIdentity(profileId)); setPreview(null); setChanging(false)
    } catch (caught: unknown) { setPreview(null); setError(caught instanceof Error ? caught.message : "Unable to confirm identities") }
    finally { setBusy(false) }
  }
  const name = typeof place.name === "string" ? place.name : ""
  const region = kind === "region" ? name : typeof place.region === "string" ? place.region : ""
  return <section>
    <h5>{t("Shared place identity")}</h5>
    <p>{t("A verified correspondence is reused for later versions with the same place and country. It does not change any cellar.")}</p>
    {error ? <Notice role="alert" tone="warning">{t(error)}</Notice> : null}
    {(existing?.status === "confirmed" || existing?.status === "inherited") && !changing ? <div><p role="status">
      {t(existing.status === "inherited" ? "Correspondence reused from an earlier profile" : "Correspondence confirmed")}: {name} → {existing.placeName}
      {kind === "appellation" && existing.regionName ? ` · ${existing.regionName}` : ""}
    </p><button type="button" disabled={disabled || busy} onClick={() => setChanging(true)}>{t("Change this correspondence")}</button></div>
      : existing ? <>
        {existing.status === "conflict" ? <Notice role="alert" tone="warning">{t("Earlier place correspondences conflict; review the shared identities first.")}</Notice> : null}
        <p>{t("If the place is not found automatically, choose its existing shared identity here.")}</p>
        <CanonicalMappingSearch kind="region" suggestedName={region} selectedId={regionId} disabled={disabled || busy}
          onSelect={(id) => { setRegionId(id); setPlaceId(""); setPreview(null); setConfirmed(false) }} />
        {kind === "appellation" ? <CanonicalMappingSearch kind="appellation" suggestedName={name} selectedId={placeId} disabled={disabled || busy}
          onSelect={(id) => { setPlaceId(id); setPreview(null); setConfirmed(false) }} /> : null}
        <button type="button" disabled={disabled || busy || !regionId || (kind === "appellation" && !placeId)} onClick={() => void inspect()}>{t("Check shared identities")}</button>
        {preview?.status === "ready" || preview?.status === "replacement" ? <div>
          {preview.status === "replacement" ? <Notice tone="warning">{t("This replaces an earlier correspondence for this contribution; previous decisions remain in its history.")}
            {preview.previousPlace ? ` ${t("Previous correspondence")}: ${preview.previousPlace}${preview.previousRegion && kind === "appellation" ? ` · ${preview.previousRegion}` : ""}` : ""}</Notice> : null}
          <p>{preview.profileName} → {preview.placeName}{kind === "appellation" ? ` · ${preview.regionName}` : ""}</p>
          <label>{t("Why are these identities the same?")}<textarea value={reason} maxLength={1000} disabled={busy}
            onChange={(event) => setReason(event.target.value)} /></label>
          <label className="drinking-window-profile-identity-confirm"><input type="checkbox" checked={confirmed} disabled={busy}
            onChange={(event) => setConfirmed(event.target.checked)} />{t("I checked these shared identities.")}</label>
          <button type="button" disabled={disabled || busy || !confirmed || reason.trim().length < 20} onClick={() => void save()}>{t("Confirm these shared identities")}</button>
        </div> : preview ? <Notice role="alert" tone="warning">{t("These places conflict with an existing identity, country or parent region.")}</Notice> : null}
        {changing ? <button type="button" disabled={busy} onClick={() => { setChanging(false); setPreview(null) }}>{t("Cancel")}</button> : null}
      </> : <p role="status">{t("Loading common library…")}</p>}
  </section>
}

export function FullProfileExchangePanel({ isOnline, onStaged, onImported, initialProfileId, mode = "both" }: Props) {
  const { t } = useLanguage()
  const [imports, setImports] = useState<FullProfileImport[]>([])
  const [pendingProfiles, setPendingProfiles] = useState<{ fileName: string; preview: FullProfilePreview }[]>([])
  const [savedProfiles, setSavedProfiles] = useState<FullProfileImport[]>([])
  const [versions, setVersions] = useState<ReferenceVersionSummary[]>([])
  const [selectedProfileId, setSelectedProfileId] = useState("")
  const [selectedDocument, setSelectedDocument] = useState<FullProfilePreview | null>(null)
  const [identityMap, setIdentityMap] = useState<ProfileIdentityMap>({})
  const [lwinLabels, setLwinLabels] = useState<Record<string, string>>({})
  const [identitySuggestions, setIdentitySuggestions] = useState<ProfileIdentitySuggestions | null>(null)
  const [placeSuggestions, setPlaceSuggestions] = useState<ProfilePlaceSuggestions | null>(null)
  const [selectedPlaceSuggestions, setSelectedPlaceSuggestions] = useState<string[]>([])
  const [selectedReleaseKeys, setSelectedReleaseKeys] = useState<string[]>([])
  const [identityPreview, setIdentityPreview] = useState<ProfileIdentityBatchPreview | null>(null)
  const [identityReason, setIdentityReason] = useState("")
  const [identityConfirmed, setIdentityConfirmed] = useState(false)
  const [versionId, setVersionId] = useState("")
  const [stagingPreview, setStagingPreview] = useState<ProfileStagePreview | null>(null)
  const [selectedWindowKeys, setSelectedWindowKeys] = useState<string[]>([])
  const [reviewReason, setReviewReason] = useState("")
  const [reviewStep, setReviewStep] = useState<"mapping" | "review" | "approve" | "complete">("mapping")
  const [finalSummary, setFinalSummary] = useState<{ prepared: number; unchanged: number; quarantined: number; unselected: number } | null>(null)
  const [knowledgeSummary, setKnowledgeSummary] = useState<KnowledgeBatchSummary | null>(null)
  const [adoptAndShare, setAdoptAndShare] = useState(false)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [message, setMessage] = useState<string | null>(null)

  useEffect(() => {
    if (!isOnline) return
    let cancelled = false
    void Promise.all([listFullProfileExchanges(), getReleaseWorkspace()]).then(([next, workspace]) => {
      if (!cancelled) {
        setImports(next)
        setVersions(workspace.versions)
        setVersionId((current) => current || workspace.versions.find((version) => version.status === "draft")?.versionId || "")
        if (initialProfileId && next.some((profile) => profile.id === initialProfileId)) {
          void selectProfile(initialProfileId, next)
        }
      }
    }).catch((caught: unknown) => {
      if (!cancelled) setError(caught instanceof Error ? caught.message : "Unable to load profiles")
    })
    return () => { cancelled = true }
  }, [isOnline, initialProfileId])

  async function choose(files: FileList | null) {
    setPendingProfiles([])
    setError(null)
    setMessage(null)
    if (!files?.length) return
    try {
      if (files.length > 30) throw new Error(t("Choose at most 30 profile files at a time."))
      const next: { fileName: string; preview: FullProfilePreview }[] = []
      for (const file of Array.from(files)) {
        if (file.size > 2_000_000) throw new Error(`${file.name}: ${t("Profile file exceeds 2 MB")}`)
        try {
          next.push({ fileName: file.name,
            preview: previewFullProfileExchange(JSON.parse(await file.text()) as unknown) })
        } catch (caught) {
          throw new Error(`${file.name}: ${caught instanceof Error ? caught.message : String(caught)}`)
        }
      }
      setPendingProfiles(next)
    } catch (caught: unknown) {
      setError(caught instanceof Error ? caught.message : "Invalid profile file")
    }
  }

  async function save() {
    if (!pendingProfiles.length || !isOnline) return
    setBusy(true)
    setError(null)
    setMessage(null)
    try {
      const saved: { profile: FullProfileImport; preview: FullProfilePreview }[] = []
      const failed: { fileName: string; preview: FullProfilePreview }[] = []
      const errors: string[] = []
      let suggestionError = ""
      for (const entry of pendingProfiles) {
        try {
          saved.push({ profile: await importFullProfileExchange(entry.preview.document),
            preview: entry.preview })
        } catch (caught) {
          failed.push(entry)
          errors.push(`${entry.fileName}: ${caught instanceof Error ? caught.message : String(caught)}`)
        }
      }
      setPendingProfiles(failed)
      setSavedProfiles(saved.map((entry) => entry.profile))
      let refreshError = ""
      try { setImports(await listFullProfileExchanges()) }
      catch (caught) { refreshError = caught instanceof Error ? caught.message : String(caught) }
      if (saved.length === 1) {
        setSelectedProfileId(saved[0].profile.id)
        setSelectedDocument(saved[0].preview)
        setIdentityMap({})
        setIdentitySuggestions(null)
        setPlaceSuggestions(null)
        setSelectedPlaceSuggestions([])
        setSelectedReleaseKeys([])
        setIdentityPreview(null)
        setStagingPreview(null)
        if (saved[0].profile.kind === "producer") {
          try {
            const [suggestions, reviewed, places] = await Promise.all([
              suggestProfileIdentities(saved[0].profile), getReviewedProfileMappings(saved[0].profile),
              suggestProfilePlaces(saved[0].profile),
            ])
            setIdentityMap(mergeReviewedMappings(withExactPlaces(suggestions.map, places), reviewed))
            setIdentitySuggestions(suggestions)
            setPlaceSuggestions(places)
          } catch (caught) {
            suggestionError = caught instanceof Error ? caught.message : String(caught)
          }
        }
      }
      if (saved.length) setMessage(saved.length === 1
        ? t("Complete profile saved for review. No dates were published.")
        : t("{count} complete profiles saved for review. No dates were published.",
          { count: String(saved.length) }))
      if (saved.length === 1 && !errors.length && !refreshError && !suggestionError) onImported?.(saved[0].profile.id)
      if (errors.length || refreshError || suggestionError) setError([
        ...(errors.length ? [(errors.length === 1
          ? t("One profile could not be saved. It remains selected for retry:")
          : t("{count} profiles could not be saved. They remain selected for retry:",
            { count: String(errors.length) })) + " " + errors.join(" · ")] : []),
        ...(refreshError ? [`${t("Unable to refresh saved profiles.")} ${refreshError}`] : []),
        ...(suggestionError ? [`${t("Profile saved, but identity suggestions could not be loaded.")} ${suggestionError}`] : []),
      ].join(" · "))
    } catch (caught: unknown) {
      setError(caught instanceof Error ? caught.message : "Unable to save profile")
    } finally { setBusy(false) }
  }

  async function selectProfile(id: string, availableProfiles = imports) {
    setSelectedProfileId(id)
    setReviewStep("mapping")
    setKnowledgeSummary(null)
    setFinalSummary(null)
    setSelectedDocument(null)
    setIdentityMap({})
    setLwinLabels({})
    setIdentitySuggestions(null)
    setPlaceSuggestions(null)
    setSelectedPlaceSuggestions([])
    setSelectedReleaseKeys([])
    setIdentityPreview(null)
    setIdentityConfirmed(false)
    setStagingPreview(null)
    if (!id) return
    setBusy(true); setError(null)
    try {
      setSelectedDocument(previewFullProfileExchange(await exportFullProfileExchange(id)))
      const profile = availableProfiles.find((item) => item.id === id)
      if (profile?.kind === "producer") {
        const [suggestions, reviewed, places] = await Promise.all([
          suggestProfileIdentities(profile), getReviewedProfileMappings(profile), suggestProfilePlaces(profile),
        ])
        setIdentityMap(mergeReviewedMappings(withExactPlaces(suggestions.map, places), reviewed))
        setIdentitySuggestions(suggestions)
        setPlaceSuggestions(places)
      }
    }
    catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Unable to read profile") }
    finally { setBusy(false) }
  }

  async function download(item: FullProfileImport) {
    setError(null)
    try {
      const document = await exportFullProfileExchange(item.id)
      const blob = new Blob([JSON.stringify(document, null, 2)], { type: "application/json" })
      const url = URL.createObjectURL(blob)
      const anchor = window.document.createElement("a")
      anchor.href = url
      anchor.download = `cellarmanager-${item.kind}-${item.documentSha256.slice(0, 12)}.json`
      anchor.click()
      window.setTimeout(() => URL.revokeObjectURL(url), 60_000)
    } catch (caught: unknown) {
      setError(caught instanceof Error ? caught.message : "Unable to export profile")
    }
  }

  async function createDraft() {
    const active = versions.find((version) => version.status === "active")
    if (!active) return
    setBusy(true); setError(null)
    try {
      const created = await createWorkingDraft(active.versionId)
      const workspace = await getReleaseWorkspace()
      setVersions(workspace.versions)
      setVersionId(created.versionId)
      setStagingPreview(null)
    } catch (caught: unknown) {
      setError(caught instanceof Error ? caught.message : "Unable to create a draft")
    } finally { setBusy(false) }
  }

  async function inspect() {
    const profile = imports.find((item) => item.id === selectedProfileId)
    if (!profile || !versionId) return
    setBusy(true); setError(null); setMessage(null); setAdoptAndShare(false); setSelectedWindowKeys([])
    try { setStagingPreview(await previewProfileStaging(profile, versionId, identityMap)) }
    catch (caught: unknown) {
      setStagingPreview(null)
      setError(caught instanceof Error ? caught.message : "Unable to preview the profile")
    } finally { setBusy(false) }
  }

  async function inspectIdentities() {
    const profile = imports.find((item) => item.id === selectedProfileId)
    if (!profile || !selectedReleaseKeys.length) return
    setBusy(true); setError(null); setMessage(null); setIdentityConfirmed(false)
    try { setIdentityPreview(await previewProfileIdentityBatch(profile, identityMap, selectedReleaseKeys)) }
    catch (caught: unknown) {
      setIdentityPreview(null)
      setError(caught instanceof Error ? caught.message : "Unable to preview identities")
    } finally { setBusy(false) }
  }

  async function inspectPlaceSuggestions() {
    const profile = imports.find((item) => item.id === selectedProfileId)
    if (!profile || profile.kind !== "producer") return
    setBusy(true); setError(null)
    try {
      setPlaceSuggestions(await suggestProfilePlaces(profile))
      setSelectedPlaceSuggestions([])
    }
    catch (caught: unknown) {
      setPlaceSuggestions(null)
      setSelectedPlaceSuggestions([])
      setError(caught instanceof Error ? caught.message : "Unable to suggest places")
    } finally { setBusy(false) }
  }

  function acceptPlaceSuggestions() {
    if (!placeSuggestions || !selectedPlaceSuggestions.length) return
    const chosenRegions = placeSuggestions.regions.filter((item) =>
      selectedPlaceSuggestions.includes(`${item.kind}:${item.sourceName}`))
    const chosenAppellations = placeSuggestions.appellations.filter((item) =>
      selectedPlaceSuggestions.includes(`${item.kind}:${item.sourceName}`))
    updateIdentityMap((current) => ({
      ...current,
      ...(chosenRegions.length ? { regions: {
        ...Object.fromEntries(chosenRegions.map((item) => [item.sourceName, item.targetId])),
        ...current.regions,
      } } : {}),
      ...(chosenAppellations.length ? { appellations: {
        ...Object.fromEntries(chosenAppellations.map((item) => [item.sourceName, item.targetId])),
        ...current.appellations,
      } } : {}),
    }))
    setPlaceSuggestions(null)
    setSelectedPlaceSuggestions([])
  }

  async function createIdentities() {
    const profile = imports.find((item) => item.id === selectedProfileId)
    if (!profile || !identityPreview) return
    setBusy(true); setError(null)
    try {
      const result = await createProfileIdentityBatch(profile, identityMap, selectedReleaseKeys,
        identityPreview, identityReason, identityConfirmed)
      setMessage(t("Shared identities created: {producers} producers, {cuvees} cuvées, {releases} vintages. No dates were approved and no cellar wine was linked.", {
        producers: String(result.createdProducers), cuvees: String(result.createdProducts),
        releases: String(result.createdReleases),
      }))
      setIdentityPreview(null)
      setSelectedReleaseKeys([])
      setIdentityConfirmed(false)
      setIdentityReason("")
      setStagingPreview(null)
    } catch (caught: unknown) {
      setError(caught instanceof Error ? caught.message : "Unable to create identities")
    } finally { setBusy(false) }
  }

  async function stage() {
    const profile = imports.find((item) => item.id === selectedProfileId)
    if (!profile || !stagingPreview) return
    setBusy(true); setError(null)
    try {
      const result = await stageSelectedProfileWindows(profile, stagingPreview, reviewReason, adoptAndShare, identityMap, selectedWindowKeys)
      setStagingPreview(await previewProfileStaging(profile, versionId, identityMap))
      setSelectedWindowKeys([])
      setAdoptAndShare(false)
      setMessage(t("{staged} valid entries prepared; {quarantined} excluded for correction. Nothing has been published.", {
        staged: String(result.staged), quarantined: String(result.quarantined),
      }))
      if (mode === "review") {
        setFinalSummary({ prepared: result.staged, unchanged: stagingPreview.unchanged, quarantined: result.quarantined,
          unselected: Math.max(0, selectableWindowKeys.length - selectedWindowKeys.length) })
        setReviewStep("complete")
      } else onStaged?.(stagingPreview.versionId)
    } catch (caught: unknown) {
      setError(caught instanceof Error ? caught.message : "Unable to stage the profile")
    } finally { setBusy(false) }
  }

  const quarantineReasons = stagingPreview?.items.reduce((counts, item) => {
    if (item.status === "quarantined" && item.reason) {
      counts.set(item.reason, (counts.get(item.reason) || 0) + 1)
    }
    return counts
  }, new Map<string, number>())
  const selectableWindowKeys = stagingPreview?.items.flatMap((item) =>
    selectedDocument?.kind === "producer"
      ? item.status === "ready" ? [item.key] : []
      : item.children.filter((child) => child.status === "ready" && child.firstTrialYear !== null)
        .map((child) => child.key)) || []
  const hasSelectableWindows = selectableWindowKeys.length > 0
  const profileCuvees = selectedDocument?.kind === "producer"
    ? selectedDocument.document.cuvees as Record<string, unknown>[] : []
  const profileRegions = [...new Set(profileCuvees.map((cuvee) => String(cuvee.region)))].sort()
  const profileAppellations = [...new Set(profileCuvees.map((cuvee) => String(cuvee.appellation)))].sort()
  const releaseChoices = profileReleaseChoices(selectedDocument)

  function updateIdentityMap(update: (current: ProfileIdentityMap) => ProfileIdentityMap) {
    setIdentityMap(update)
    setIdentityPreview(null)
    setIdentityConfirmed(false)
    setStagingPreview(null)
  }

  return <details className="research-inbox drinking-window-profile-import" open={mode !== "both" ? true : undefined}>
    <summary><strong>{t(mode === "import" ? "1. Choose a profile file" : mode === "review" ? "Prepare this profile" : "Complete profile exchange")}</strong></summary>
    {mode === "both" ? <>
      <p>{t("Import a complete producer, appellation or region JSON profile for curator review. History, grapes, style, service, pairings and source pointers are retained. This does not approve or publish any dates.")}</p>
      <p>{t("Saving a profile does not match it to wines already in a cellar. Shared wine identities and proposed dates require separate review.")}</p>
    </> : null}
    {error ? <Notice role="alert" tone="warning">{error}</Notice> : null}
    {message ? <Notice role="status" tone="success">{message}</Notice> : null}
    {mode !== "review" ? <><label>{t("Choose complete JSON profiles")}
      <input type="file" accept=".json,application/json" multiple disabled={!isOnline || busy}
        onChange={(event) => void choose(event.target.files)} />
    </label>
    {pendingProfiles.length ? <div>
      <ul>{pendingProfiles.map(({ fileName, preview }, index) => <li key={`${fileName}:${index}`}>
        {fileName} · {preview.name} · {t(preview.kind)} · {preview.datasetVersion} · {preview.releaseCount} {t("proposed windows")} · {preview.factCount} {t("retained profile facts")} · {preview.sourceCount} {t("source pointers")}
      </li>)}</ul>
      <p>{t("The dates and source rights are still unreviewed. Importing cannot affect any cellar.")}</p>
      <button type="button" disabled={!isOnline || busy} onClick={() => void save()}>
        {busy ? t("Importing…") : pendingProfiles.length === 1
          ? t("Save complete profile for review")
          : t("Save {count} complete profiles for review", { count: String(pendingProfiles.length) })}
      </button>
    </div> : null}
    {mode === "import" && savedProfiles.length ? <section>
      <p>{t("Choose a saved profile to continue its review.")}</p>
      <ul>{savedProfiles.map((profile) => <li key={profile.id}><button type="button" onClick={() => onImported?.(profile.id)}>
        {profile.name} · {profile.datasetVersion}</button></li>)}</ul>
    </section> : null}
    </> : null}
    {mode === "both" && imports.length ? <div>
      <h4>{t("Saved complete profiles")}</h4>
      <ul>{imports.map((item) => <li key={item.id}>
        {item.name} · {t(item.kind)} · {item.datasetVersion} · {item.releaseCount} {t("proposed windows")}
        <button type="button" disabled={!isOnline || busy} onClick={() => void download(item)}>{t("Export JSON")}</button>
      </li>)}</ul>
    </div> : null}
    {mode !== "import" && imports.length ? <div className="drinking-window-profile-staging">
      <h4>{t("Review identity mapping and proposed changes")}</h4>
      {mode === "review" && initialProfileId ? <p>{selectedDocument?.name ?? t("Loading profile…")}</p> : <label>{t("Complete profile")}
        <select value={selectedProfileId} disabled={!isOnline || busy}
          onChange={(event) => void selectProfile(event.target.value)}>
          <option value="">{t("Choose a profile")}</option>
          {imports.map((item) => <option value={item.id} key={item.id}>{item.name} · {item.datasetVersion}</option>)}
        </select>
      </label>}
      {reviewStep === "complete" && finalSummary ? <section>
        <h5>{t("Import preparation summary")}</h5>
        <p>{t("Windows prepared")}: {finalSummary.prepared} · {t("Already present")}: {finalSummary.unchanged} · {t("Set aside for review")}: {finalSummary.quarantined} · {t("Not selected")}: {finalSummary.unselected}</p>
        {knowledgeSummary ? <p>{t("Information examined")}: {knowledgeSummary.examined} · {t("Prepared or reused")}: {knowledgeSummary.prepared} · {t("Already in the library")}: {knowledgeSummary.reused} · {t("Conflicts")}: {knowledgeSummary.conflicts} · {t("Not supported")}: {knowledgeSummary.unsupported} · {t("Need attention")}: {knowledgeSummary.attention}</p>
          : <p>{t("The profile information has not been examined in a group.")}</p>}
        <p>{t("Sources and prepared information still require verification. Nothing has been published.")}</p>
        <button type="button" onClick={() => { setReviewStep("review"); setFinalSummary(null) }}>{t("Return to proposed changes")}</button>
        <button type="button" onClick={() => onStaged?.(versionId)}>{t("Finish")}</button>
      </section> : <>
      {mode === "review" ? <p role="status">{t(reviewStep === "mapping" ? "Step 2 of 4 · Check identities"
        : reviewStep === "review" ? "Step 3 of 4 · Review proposed changes" : "Step 4 of 4 · Approve preparation")}</p> : null}
      <div hidden={mode === "review" && reviewStep !== "mapping"}>
      {selectedDocument?.kind === "producer" && placeSuggestions ? <p role="status">
        {t("Exact place names are matched automatically; other suggestions need review. No dates are approved.")}
        {` ${placeSuggestions.regions.filter((item) => item.reason === "exact_canonical").length} ${t("regions")} · ${placeSuggestions.appellations.filter((item) => item.reason === "exact_canonical").length} ${t("appellations")}`}
      </p> : null}
      {selectedDocument && selectedDocument.kind !== "producer" && selectedProfileId ? <ConfirmPlaceProfileIdentity
        key={selectedProfileId} profileId={selectedProfileId} kind={selectedDocument.kind}
        place={(selectedDocument.document.place ?? {}) as Record<string, unknown>} disabled={!isOnline || busy} /> : null}
      {selectedDocument?.kind === "appellation" ? <CurationClimatCreation isOnline={isOnline} /> : null}
      {selectedDocument?.kind === "producer" ? <details>
        <summary>{t("Map profile names to shared wine identities")}</summary>
        <p>{t("Unique existing producer and cuvée identities are suggested from exact profile names and aliases. Missing and ambiguous identities remain for curator review; no wine or date is changed.")}</p>
        {identitySuggestions ? <p role="status">{Object.keys(identitySuggestions.map.cuvees || {}).length} {t("existing cuvées matched")}
          {identitySuggestions.ambiguousCuvees.length ? ` · ${identitySuggestions.ambiguousCuvees.length} ${t("ambiguous cuvées left for review")}` : ""}</p> : null}
        <p>{String((selectedDocument.document.producer as Record<string, unknown>).name)}</p>
        <CanonicalMappingSearch key={selectedProfileId + ":producer"} kind="producer"
          suggestedName={String((selectedDocument.document.producer as Record<string, unknown>).name)}
          selectedId={identityMap.producer_id || ""} disabled={busy || !isOnline}
          onSelect={(id) => updateIdentityMap((current) => ({ ...current, producer_id: id }))} />
        <h5>{t("Places named in this profile")}</h5>
        <p>{t("A place mapping is a curator decision for this import only. It does not rename a region or change another cellar.")}</p>
        <button type="button" disabled={busy || !isOnline} onClick={() => void inspectPlaceSuggestions()}>
          {t("Find unambiguous place suggestions")}
        </button>
        {placeSuggestions ? <div>
          <p>{t("Check these proposed correspondences before using them. Other place names still need individual review.")}</p>
          <ul>{[...placeSuggestions.regions, ...placeSuggestions.appellations].filter((item) => item.reason !== "exact_canonical").map((item) => <li key={`${item.kind}:${item.sourceName}`}>
            <label><input type="checkbox" checked={selectedPlaceSuggestions.includes(`${item.kind}:${item.sourceName}`)}
              onChange={(event) => setSelectedPlaceSuggestions((current) => event.target.checked
                ? [...current, `${item.kind}:${item.sourceName}`]
                : current.filter((key) => key !== `${item.kind}:${item.sourceName}`))} />
              {item.sourceName} → {item.targetName} · {t(item.kind)}</label>
            {item.reason === "classification_parent_appellation" ?
              ` · ${t("The profile names a classification; this suggestion uses its parent appellation. Check the classification and vintage before accepting.")}` : null}
          </li>)}</ul>
          {[...placeSuggestions.regions, ...placeSuggestions.appellations].some((item) => item.reason !== "exact_canonical") ?
            <button type="button" disabled={busy || !isOnline || !selectedPlaceSuggestions.length} onClick={acceptPlaceSuggestions}>
              {t("Use selected correspondences for this import")}
            </button> : <p>{t("No other place-name suggestions need review.")}</p>}
        </div> : null}
        {profileRegions.map((name) => <div key={`region:${name}`}>
          <strong>{name}</strong>
          <CanonicalMappingSearch key={`${selectedProfileId}:region:${name}`} kind="region" suggestedName={name}
            selectedId={identityMap.regions?.[name] || ""} disabled={busy || !isOnline}
            onSelect={(id) => {
              updateIdentityMap((current) => ({ ...current, regions: { ...current.regions, [name]: id } }))
            }} />
        </div>)}
        {profileAppellations.map((name) => <div key={`appellation:${name}`}>
          <strong>{name}</strong>
          <CanonicalMappingSearch key={`${selectedProfileId}:appellation:${name}`} kind="appellation" suggestedName={name}
            selectedId={identityMap.appellations?.[name] || ""} disabled={busy || !isOnline}
            onSelect={(id) => {
              updateIdentityMap((current) => ({ ...current, appellations: { ...current.appellations, [name]: id } }))
            }} />
        </div>)}
        <h5>{t("Cuvées named in this profile")}</h5>
        {profileCuvees.map((cuvee) => <div key={String(cuvee.id)}>
          <strong>{String(cuvee.name)}</strong> · {String(cuvee.appellation)}
          <CanonicalMappingSearch key={selectedProfileId + ":" + String(cuvee.id)} kind="product" suggestedName={String(cuvee.name)}
            selectedId={identityMap.cuvees?.[String(cuvee.id)] || ""}
            selectedExternalLabel={lwinLabels[String(cuvee.id)]} disabled={busy || !isOnline}
            onSelect={(id) => {
              setLwinLabels((current) => { const next = { ...current }; delete next[String(cuvee.id)]; return next })
              updateIdentityMap((current) => ({ ...current,
                cuvees: { ...current.cuvees, [String(cuvee.id)]: id } }))
            }} />
          <ProfileLwinSearch key={`lwin:${selectedProfileId}:${String(cuvee.id)}`}
            profileId={selectedProfileId} cuveeId={String(cuvee.id)} producerId={identityMap.producer_id || ""}
            disabled={busy || !isOnline} onSelect={(id, label) => {
              setLwinLabels((current) => ({ ...current, [String(cuvee.id)]: label }))
              updateIdentityMap((current) => ({ ...current, cuvees: { ...current.cuvees, [String(cuvee.id)]: id } }))
            }} />
        </div>)}
        <ConfirmProfileIdentities key={`${selectedProfileId}:${JSON.stringify({ producer: identityMap.producer_id, cuvees: identityMap.cuvees })}`}
          profileId={selectedProfileId} profileName={String((selectedDocument.document.producer as Record<string, unknown>).name)}
          mapping={identityMap} disabled={busy || !isOnline} />
      </details> : null}
      {selectedDocument?.kind === "producer" ? <details>
        <summary>{t("Prepare missing shared wine identities")}</summary>
        <p>{t("Choose only releases whose producer, cuvée, place and vintage you have checked. This creates shared identities, not drinking dates, and does not link any cellar wine.")}</p>
        <p>{t("Search for an existing shared producer or cuvée in the mapping section first. If the profile names a place differently, map it there before previewing.")}</p>
        <div className="drinking-window-profile-identity-choices">
          {releaseChoices.map((choice) => <label key={choice.key}>
            <input type="checkbox" disabled={busy || !isOnline}
              checked={selectedReleaseKeys.includes(choice.key)}
              onChange={(event) => {
                setSelectedReleaseKeys((current) => event.target.checked
                  ? [...current, choice.key] : current.filter((key) => key !== choice.key))
                setIdentityPreview(null); setIdentityConfirmed(false)
              }} />
            {choice.label} · {[...choice.formats].sort((a, b) => a - b).join(" / ")} ml
          </label>)}
        </div>
        <button type="button" disabled={busy || !isOnline || !releaseChoices.length}
          onClick={() => {
            setSelectedReleaseKeys(releaseChoices.map((choice) => choice.key))
            setIdentityPreview(null); setIdentityConfirmed(false)
          }}>{t("Select all for identity review (not approval)")}</button>
        <button type="button" disabled={busy || !isOnline || !selectedReleaseKeys.length}
          onClick={() => void inspectIdentities()}>{t("Preview selected identities")}</button>
        {identityPreview ? <div>
          <p>{identityPreview.entries.length} {t("selected releases")} · {t(identityPreview.status)}</p>
          <p>{identityPreview.producerName} · {t(identityPreview.producerStatus)}</p>
          {identityPreview.status === "blocked" && identityPreview.entries.some((entry) => !entry.reason)
            ? <button type="button" disabled={busy || !isOnline} onClick={() => {
              setSelectedReleaseKeys(identityPreview.entries.filter((entry) => !entry.reason).map((entry) => entry.key))
              setIdentityPreview(null)
              setIdentityConfirmed(false)
            }}>{t("Keep only unblocked identities, then preview again")}</button> : null}
          <ul className="drinking-window-profile-identity-results">{identityPreview.entries.map((entry) => <li key={entry.key}>
            <strong>{entry.cuveeName || entry.key} · {entry.vintage || "?"}</strong>
            {entry.reason ? <> · {t(entry.reason)}</> : <> · {t("Cuvée")}: {t(entry.productStatus)} · {t("Vintage")}: {t(entry.releaseStatus)}</>}
            <details>
              <summary>{t("Choose the appellation for this vintage")}</summary>
              <p>{t("Use this when the appellation changed between vintages. This choice applies only to this cuvée and vintage.")}</p>
              <CanonicalMappingSearch kind="appellation" suggestedName=""
                selectedId={identityMap.release_appellations?.[entry.key] || ""} disabled={busy || !isOnline}
                onSelect={(id) => updateIdentityMap((current) => ({ ...current,
                  release_appellations: { ...current.release_appellations, [entry.key]: id } }))} />
              {identityMap.release_appellations?.[entry.key] ? <button type="button" disabled={busy || !isOnline}
                onClick={() => updateIdentityMap((current) => {
                  const releaseAppellations = { ...current.release_appellations }
                  delete releaseAppellations[entry.key]
                  return { ...current, release_appellations: releaseAppellations }
                })}>{t("Remove this vintage-specific choice")}</button> : null}
            </details>
            {entry.sourceUrls.length ? <details><summary>{t("Release existence sources to check")}</summary>
              <ul>{entry.sourceUrls.map((url) => <li key={url}>
                <a href={url} target="_blank" rel="noopener noreferrer">{url}</a>
              </li>)}</ul>
            </details> : null}
          </li>)}</ul>
          {identityPreview.status === "ready" ? <div>
            <label>{t("Why these shared wine identities are correct")}
              <textarea minLength={30} maxLength={1000} value={identityReason}
                onChange={(event) => setIdentityReason(event.target.value)} />
            </label>
            <label className="drinking-window-profile-identity-confirm"><input type="checkbox" checked={identityConfirmed}
              onChange={(event) => setIdentityConfirmed(event.target.checked)} />
              {t("I checked these identities and their existence sources; I understand this does not approve drinking dates")}</label>
            <button type="button" disabled={busy || !isOnline || !identityConfirmed || identityReason.trim().length < 30}
              onClick={() => void createIdentities()}>{t("Create the reviewed shared identities")}</button>
          </div> : <p>{t("Resolve the blocked entries or select a smaller batch, then preview again.")}</p>}
        </div> : null}
      </details> : null}
      {mode === "review" && selectedDocument ? <button type="button" onClick={() => setReviewStep("review")}>{t("Continue to proposed changes")}</button> : null}
      </div>
      <div hidden={mode === "review" && reviewStep === "mapping"}>
      {mode === "review" && reviewStep === "review" ? <button type="button" onClick={() => setReviewStep("mapping")}>{t("Back to identities")}</button> : null}
      {mode === "review" && reviewStep === "approve" ? <button type="button" onClick={() => setReviewStep("review")}>{t("Back to proposed changes")}</button> : null}
      <div hidden={mode === "review" && reviewStep === "approve"}>
      {selectedDocument && selectedProfileId ? <ImportKnowledgeBatch key={selectedProfileId} profileId={selectedProfileId}
        document={selectedDocument.document} kind={selectedDocument.kind} isOnline={isOnline} onSummary={setKnowledgeSummary} /> : null}
      <details><summary>{t("Examine information individually")}</summary>
      {selectedDocument?.kind === "producer" && selectedProfileId ? <ImportedProducerStyle
        key={selectedProfileId} profileId={selectedProfileId} document={selectedDocument.document} isOnline={isOnline} /> : null}
      {selectedDocument?.kind === "producer" && selectedProfileId ? <ImportedCuveeFacts
        key={selectedProfileId} profileId={selectedProfileId} document={selectedDocument.document} isOnline={isOnline} /> : null}
      {selectedDocument?.kind === "producer" && selectedProfileId ? <ImportedCuveeStructure
        key={selectedProfileId} profileId={selectedProfileId} document={selectedDocument.document} isOnline={isOnline} /> : null}
      {selectedDocument && selectedDocument.kind !== "producer" && selectedProfileId ? <ImportedPlaceFacts
        key={selectedProfileId} profileId={selectedProfileId} document={selectedDocument.document} isOnline={isOnline} /> : null}
      </details>
      <label>{t("Unpublished reference draft")}
        <select value={versionId} disabled={!isOnline || busy}
          onChange={(event) => { setVersionId(event.target.value); setStagingPreview(null) }}>
          <option value="">{t("Choose a draft")}</option>
          {versions.filter((version) => version.status === "draft").map((version) =>
            <option key={version.versionId} value={version.versionId}>#{version.versionNumber} · {version.rowCount} {t("windows")}</option>)}
        </select>
      </label>
      {!versions.some((version) => version.status === "draft") && versions.some((version) => version.status === "active")
        ? <button type="button" disabled={!isOnline || busy} onClick={() => void createDraft()}>{t("Create a working draft")}</button> : null}
      <button type="button" disabled={!isOnline || busy || !selectedProfileId || !versionId}
        onClick={() => void inspect()}>{t("Preview mapping and changes")}</button>
      </div>
      {stagingPreview ? <div>
        <div hidden={mode === "review" && reviewStep === "approve"}>
        <p>{stagingPreview.ready} {t("ready")} · {stagingPreview.unchanged} {t("unchanged")} · {stagingPreview.quarantined} {t("quarantined")}</p>
        {quarantineReasons?.size ? <Notice tone="warning">
          <strong>{t("Why entries were set aside")}</strong>
          <ul>{[...quarantineReasons].map(([reason, count]) => <li key={reason}>
            {count} · {t(reason)}
          </li>)}</ul>
          {quarantineReasons.has("Producer has no unique canonical identity")
            ? <p>{t("Select the existing shared producer under name mapping, then preview again. Other identity checks follow after that first match.")}</p>
            : null}
          {quarantineReasons.has("Region has no unique canonical identity")
            ? <p>{t("Select the matching shared region under place mapping, then preview again. No date will be approved by this selection.")}</p>
            : null}
        </Notice> : null}
        <p>{t("Only unique exact canonical identities can be prepared. Unmatched or conflicting entries remain in the saved profile; they are not silently imported.")}</p>
        {hasSelectableWindows ? <div>
          <button type="button" disabled={busy || !isOnline} onClick={() => {
            setSelectedWindowKeys(selectableWindowKeys)
            setAdoptAndShare(false)
          }}>{t("Select all ready windows for review")}</button>
          <button type="button" disabled={busy || !isOnline || !selectedWindowKeys.length} onClick={() => {
            setSelectedWindowKeys([])
            setAdoptAndShare(false)
          }}>{t("Clear window selection")}</button>
          <p>{t("Selecting windows does not approve or publish them. Entries set aside are not selected.")}</p>
        </div> : null}
        <ul>{stagingPreview.items.map((item) => <li key={item.key}>
          {selectedDocument?.kind === "producer" && item.status === "ready" ? <label>
            <input type="checkbox" checked={selectedWindowKeys.includes(item.key)} disabled={busy}
              onChange={(event) => {
                const checked = event.target.checked
                setSelectedWindowKeys((current) => checked
                  ? [...current, item.key] : current.filter((key) => key !== item.key))
                setAdoptAndShare(false)
              }} /> {t("Select this window for review")}
          </label> : null}
          <strong>{item.name}</strong> · {t(item.status)}
          {item.reason ? <> · {t(item.reason)}</> : null}
          {item.firstTrialYear ? <> · {item.firstTrialYear} / {item.bestStartYear}–{item.bestEndYear}</> : null}
          {item.rationale ? <p>{item.rationale}</p> : null}
          {item.children.length ? <ul>{item.children.map((child) => <li key={child.key}>
            {selectedDocument?.kind !== "producer" && child.firstTrialYear !== null && child.status === "ready" ? <label>
              <input type="checkbox" checked={selectedWindowKeys.includes(child.key)} disabled={busy}
                onChange={(event) => {
                  const checked = event.target.checked
                  setSelectedWindowKeys((current) => checked
                    ? [...current, child.key] : current.filter((key) => key !== child.key))
                  setAdoptAndShare(false)
                }} /> {t("Select this window for review")}
            </label> : null}
            {child.name}{child.firstTrialYear ? `: ${child.firstTrialYear} / ${child.bestStartYear}–${child.bestEndYear}` : ""}
            {child.firstTrialYear !== null ? <> · {t(child.status)}</> : null}
            {child.reason ? <> · {t(child.reason)}</> : null}
            {child.rationale ? <p>{child.rationale}</p> : null}
            {child.sourceUrls.length ? <details><summary>{t("Context links to review")}</summary>
              <ul>{child.sourceUrls.map((url) => <li key={url}><a href={url} target="_blank" rel="noopener noreferrer">{url}</a></li>)}</ul>
            </details> : null}
          </li>)}</ul> : null}
          {item.sourceUrls.length ? <details><summary>{t("Context links to review")}</summary>
            <ul>{item.sourceUrls.map((url) => <li key={url}><a href={url} target="_blank" rel="noopener noreferrer">{url}</a></li>)}</ul>
          </details> : null}
        </li>)}</ul>
        {mode === "review" && hasSelectableWindows ? <button type="button" disabled={!selectedWindowKeys.length}
          onClick={() => setReviewStep("approve")}>{t("Continue to approval")}</button> : null}
        {mode === "review" ? <button type="button" onClick={() => {
          setFinalSummary({ prepared: 0, unchanged: stagingPreview.unchanged, quarantined: stagingPreview.quarantined, unselected: selectableWindowKeys.length })
          setReviewStep("complete")
        }}>{t("Finish without preparing additional windows")}</button> : null}
        </div>
        {hasSelectableWindows && (mode !== "review" || reviewStep === "approve") ? <div>
          <p>{t("The source pages are context, not proof that the producer published these exact dates. You adopt the three dates as your own shared editorial estimates.")}</p>
          <label>{t("Why I approve the selected windows")}
            <textarea minLength={30} maxLength={1000} value={reviewReason}
              onChange={(event) => setReviewReason(event.target.value)} />
          </label>
          <label><input type="checkbox" checked={adoptAndShare}
            onChange={(event) => setAdoptAndShare(event.target.checked)} />
            {t("I reviewed the selected windows and authorize their reuse across cellars")}</label>
          <button type="button" disabled={!isOnline || busy || !adoptAndShare || reviewReason.trim().length < 30 || !selectedWindowKeys.length}
            onClick={() => void stage()}>{t("Prepare valid entries in this draft")}</button>
          <p>{t("After this step, run the draft preflight and impact preview in the publication section before publishing.")}</p>
        </div> : null}
      </div> : null}
      </div>
      </>}
    </div> : null}
  </details>
}
