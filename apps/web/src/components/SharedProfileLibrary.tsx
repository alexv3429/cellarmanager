import { useEffect, useRef, useState } from "react"

import { exportFullProfileExchange, getProducerContributionStatus, inspectArchivedProfileExchange, listFullProfileExchanges,
  type FullProfileImport, type FullProfilePreview, type ProducerContributionStatus, type ProfileKind } from "../data/drinkingWindowProfileExchange"
import { useLanguage } from "../i18n/useLanguage"
import { Notice } from "./Notice"
import { CanonicalReferenceBrowser } from "./CanonicalReferenceBrowser"
import type { CommonWorkItem } from "../data/commonLibraryWork"

interface Props {
  isOnline: boolean
  onImport: () => void
  onReview: (id: string) => void
  onRevisionPrepared?: (versionId: string) => void
  initialTask?: CommonWorkItem | null
  initialQuery?: string
}

function normalized(value: string) {
  return value.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLocaleLowerCase().trim()
}

function records(value: unknown): Record<string, unknown>[] {
  return Array.isArray(value) ? value.filter((item): item is Record<string, unknown> =>
    Boolean(item) && typeof item === "object" && !Array.isArray(item)) : []
}

export function ImportedProfileContributions({ isOnline, onImport, onReview }: Props) {
  const { t } = useLanguage()
  const [profiles, setProfiles] = useState<FullProfileImport[]>([])
  const [query, setQuery] = useState("")
  const [kind, setKind] = useState<ProfileKind | "all">("all")
  const [selected, setSelected] = useState<FullProfileImport | null>(null)
  const [document, setDocument] = useState<FullProfilePreview | null>(null)
  const [loading, setLoading] = useState(false)
  const [error, setError] = useState("")
  const [validationWarning, setValidationWarning] = useState<string | null>(null)
  const [integration, setIntegration] = useState<ProducerContributionStatus | null>(null)
  const [integrationUnavailable, setIntegrationUnavailable] = useState(false)

  useEffect(() => {
    if (!isOnline) return
    let cancelled = false
    void listFullProfileExchanges().then((items) => { if (!cancelled) setProfiles(items) })
      .catch((caught: unknown) => { if (!cancelled) setError(caught instanceof Error ? caught.message : "Unable to load profiles") })
    return () => { cancelled = true }
  }, [isOnline])

  const request = useRef(0)
  useEffect(() => () => { request.current += 1 }, [isOnline])

  async function open(profile: FullProfileImport) {
    const token = ++request.current
    setSelected(profile)
    setDocument(null)
    setError("")
    setValidationWarning(null)
    setIntegration(null)
    setIntegrationUnavailable(false)
    setLoading(true)
    try {
      const archived = await exportFullProfileExchange(profile.id)
      if (token !== request.current) return
      const inspected = inspectArchivedProfileExchange(archived, profile)
      setDocument(inspected.preview)
      setValidationWarning(inspected.validationWarning)
      if (profile.kind === "producer") {
        try {
          const status = await getProducerContributionStatus(profile.id)
          if (token === request.current) setIntegration(status)
        } catch { if (token === request.current) setIntegrationUnavailable(true) }
      }
    } catch (caught: unknown) {
      if (token === request.current) setError(caught instanceof Error ? caught.message : "Unable to read profile")
    } finally { if (token === request.current) setLoading(false) }
  }

  const filtered = profiles.filter((profile) => (kind === "all" || profile.kind === kind)
    && normalized(profile.name).includes(normalized(query)))
  return <section className="shared-profile-library">
    <h4>{t("Imported profile contributions")}</h4>
    <p>{t("Find an imported profile to inspect its contents and prepare changes. An imported document is not necessarily published.")}</p>
    {error ? <Notice tone="warning" role="alert">{error}</Notice> : null}
    {selected ? <div>
      <button type="button" onClick={() => { request.current += 1; setSelected(null); setDocument(null); setError(""); setLoading(false) }}>{t("Back to profiles")}</button>
      <h4>{selected.name}</h4>
      <p>{t(selected.kind)} · {t("Imported version")} {selected.datasetVersion}</p>
      {loading ? <p role="status">{t("Loading profile…")}</p> : null}
      {document ? <>
        {validationWarning ? <Notice tone="warning">{t("This archived profile can be consulted, but some content does not meet the current integration rules.")} {validationWarning}</Notice> : null}
        {integrationUnavailable ? <Notice tone="warning">{t("Integration status is currently unavailable; the archived contents remain readable.")}</Notice> : null}
        <p>{document.releaseCount} {t("proposed windows")} · {document.factCount} {t("retained profile facts")} · {document.sourceCount} {t("source pointers")}</p>
        <p>{t("The imported file and the published reference are separate. Review the working version before assuming these dates are shared.")}</p>
        {!validationWarning ? <button type="button" onClick={() => onReview(selected.id)}>{t("Review and prepare changes")}</button> : null}
        <button type="button" onClick={onImport}>{t("Import an updated profile")}</button>
        {records(document.document.cuvees).length ? <details>
          <summary>{t("Wines in this imported profile")}</summary>
          <ul>{records(document.document.cuvees).map((item, index) => {
            const state = integration?.cuvees.find((entry) => entry.id === item.id)
            return <li key={String(item.id ?? index)}>
              {String(item.name ?? "—")} {item.appellation ? `· ${String(item.appellation)}` : ""}
              {state ? ` · ${t(state.status === "integrated" ? "Integrated identity" : "Identity to verify")}` : ""}
              {item.identity_status ? ` · ${t(String(item.identity_status))}` : ""}
              {state?.reason ? ` · ${t(state.reason)}` : ""}
            </li>
          })}</ul>
        </details> : null}
        {records(document.document.exact_release_calibrations).length ? <details>
          <summary>{t("Documentary window proposals")}</summary>
          <ul>{records(document.document.exact_release_calibrations).map((item, index) => {
            const proposal = item.proposal && typeof item.proposal === "object" && !Array.isArray(item.proposal)
              ? item.proposal as Record<string, unknown> : {}
            const cuvee = records(document.document.cuvees).find((entry) => entry.id === item.cuvee_id)
            const key = `${String(item.cuvee_id ?? "?")} · ${String(item.vintage ?? "?")} · ${String(item.format_ml ?? "?")} ml`
            const state = integration?.windows.find((entry) => entry.key === key)
            return <li key={`${String(item.cuvee_id ?? index)}-${String(item.vintage ?? index)}-${String(item.format_ml ?? "")}`}>
              {String(cuvee?.name ?? item.cuvee_id ?? "—")} · {String(item.vintage ?? "—")} · {String(proposal.first_trial_year ?? "—")} / {String(proposal.best_start_year ?? "—")}–{String(proposal.best_end_year ?? "—")}
              {state ? ` · ${t(state.status === "shared_estimate" ? "Shared editorial estimate" : "Not integrated")}` : ""}
              {state?.reason ? ` · ${t(state.reason)}` : ""}
            </li>
          })}</ul>
        </details> : null}
        {records(document.document.ageing_groups).length ? <details>
          <summary>{t("Ageing groups in this imported profile")}</summary>
          <ul>{records(document.document.ageing_groups).map((item, index) => <li key={String(item.id ?? item.key ?? index)}>
            {String(item.name ?? item.label ?? item.key ?? "—")} · {records(item.windows).length} {t("proposed windows")}
          </li>)}</ul>
        </details> : null}
        {records(document.document.sources).length ? <details>
          <summary>{t("Sources in this imported profile")}</summary>
          <ul>{records(document.document.sources).map((source, index) => <li key={String(source.id ?? index)}>
            {String(source.title ?? source.name ?? source.id ?? "—")}
          </li>)}</ul>
        </details> : null}
        <details><summary>{t("View imported profile details")}</summary>
          <pre className="shared-profile-library__document">{JSON.stringify(document.document, null, 2)}</pre>
        </details>
      </> : null}
    </div> : <>
      <button type="button" onClick={onImport}>{t("Import a profile")}</button>
      <div className="shared-profile-library__filters">
        <label>{t("Search profiles")}<input value={query} onChange={(event) => setQuery(event.target.value)} /></label>
        <label>{t("Profile type")}<select value={kind} onChange={(event) => setKind(event.target.value as ProfileKind | "all")}>
          <option value="all">{t("All profiles")}</option>
          <option value="producer">{t("Producers")}</option>
          <option value="appellation">{t("Appellations")}</option>
          <option value="region">{t("Regions")}</option>
        </select></label>
      </div>
      <p>{t("{count} imported profile versions", { count: String(filtered.length) })}</p>
      <ul className="drinking-window-review-list">{filtered.map((profile) => <li key={profile.id}>
        <button type="button" onClick={() => void open(profile)}>{profile.name}</button>
        <small>{t(profile.kind)} · {t("Imported version")} {profile.datasetVersion} · {profile.releaseCount} {t("proposed windows")}</small>
      </li>)}</ul>
      {!filtered.length ? <p>{t("No profiles match this search.")}</p> : null}
    </>}
  </section>
}

export function SharedProfileLibrary(props: Props) {
  const { t } = useLanguage()
  return <section className="shared-profile-library">
    <h3>{t("Profile library")}</h3>
    <CanonicalReferenceBrowser isOnline={props.isOnline} onRevisionPrepared={props.onRevisionPrepared} initialTask={props.initialTask} initialQuery={props.initialQuery} />
  </section>
}
