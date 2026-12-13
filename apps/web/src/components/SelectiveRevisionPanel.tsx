import { useEffect, useState } from "react"
import { checkSelectiveRevision, getSelectiveImpact, getSelectivePreview, listSelectiveVersions, publishSelectiveRevision,
  type SelectiveDates, type SelectiveImpact, type SelectivePreview, type SelectiveVersion } from "../data/selectiveReference"
import { useLanguage } from "../i18n/useLanguage"
import { Notice } from "./Notice"
import { FactRevisionPanel } from "./FactRevisionPanel"
import { EvidenceReference } from "./EvidenceReference"

interface Props { isOnline: boolean; preferredVersionId?: string; onPublished: () => Promise<void> }

function issueMessage(code: string): string {
  if (code === "editorial_source_changed" || code === "editorial_translation_stale") return "Review the explanation and its translation after the original changed."
  if (code === "editorial_workflow_wording" || code === "editorial_translation_workflow_wording") return "Remove temporary review-status wording from the explanation and review it again."
  if (code.includes("stale") || code.includes("changed")) return "Something changed since this comparison. Prepare it again."
  if (code.includes("overlap")) return "Two applicable windows overlap. Resolve the conflict before publishing."
  if (code.includes("approval") || code.includes("review")) return "Review and approve the selected dates and their sources."
  if (code.includes("reason")) return "Explain why each change is being made."
  if (code.includes("support") || code.includes("evidence") || code.includes("source") || code.includes("rights")) return "Check the supporting sources and their reuse rights."
  if (code === "no_changes") return "Choose at least one change to publish."
  return "Check the selected dates, identities and applicability before publishing."
}
function displayDates(value: SelectiveDates | null): string {
  return value ? `${value.first} / ${value.bestStart}–${value.bestEnd}` : "—"
}

export function SelectiveRevisionPanel({ isOnline, preferredVersionId, onPublished }: Props) {
  const { t } = useLanguage()
  const [versions, setVersions] = useState<SelectiveVersion[]>([])
  const [selected, setSelected] = useState<SelectiveVersion | null>(null)
  const [preview, setPreview] = useState<SelectivePreview | null>(null)
  const [checked, setChecked] = useState(false)
  const [impact, setImpact] = useState<SelectiveImpact | null>(null)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState("")
  const [message, setMessage] = useState("")

  useEffect(() => {
    if (!isOnline) return
    let cancelled = false
    void listSelectiveVersions().then(async (items) => {
      if (cancelled) return
      setVersions(items)
      const preferred = items.find((item) => item.id === preferredVersionId)
      if (preferred) {
        if (preferred.revisionType === "fact" || preferred.revisionType === "mixed") setSelected(preferred)
        else { const detail = await getSelectivePreview(preferred.id)
          if (!cancelled) { setSelected(preferred); setPreview(detail) } }
      }
    }).catch((caught: unknown) => { if (!cancelled) setError(caught instanceof Error ? caught.message : "Unable to load publication reviews") })
    return () => { cancelled = true }
  }, [isOnline, preferredVersionId])

  async function open(item: SelectiveVersion) {
    setBusy(true); setError(""); setMessage(""); setChecked(false); setImpact(null)
    try { if (item.revisionType === "fact" || item.revisionType === "mixed") { setPreview(null); setSelected(item) }
      else { setPreview(await getSelectivePreview(item.id)); setSelected(item) } }
    catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Unable to load publication reviews") }
    finally { setBusy(false) }
  }
  async function check() {
    if (!preview) return
    setBusy(true); setError(""); setMessage(""); setChecked(false); setImpact(null)
    try {
      const count = await checkSelectiveRevision(preview.versionId, preview.sha256)
      const latest = await getSelectivePreview(preview.versionId)
      setPreview(latest)
      if (latest.sha256 !== preview.sha256) setMessage(t("Something changed since this comparison. Prepare it again."))
      else if (count === 0) { setChecked(true); setMessage(t("Checks passed. Review the impact before publishing.")) }
      else setMessage(t("Some checks still need attention. Nothing has been published."))
    } catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Unable to check this revision") }
    finally { setBusy(false) }
  }
  async function reviewImpact() {
    if (!preview || !checked) return
    setBusy(true); setError(""); setMessage("")
    try { setImpact(await getSelectiveImpact(preview.versionId, preview.sha256)) }
    catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Unable to review the impact") }
    finally { setBusy(false) }
  }
  async function publish() {
    if (!preview || !impact || !window.confirm(t("Publish only these reviewed changes to the common library? Other published profiles and private cellar dates remain unchanged."))) return
    setBusy(true); setError(""); setMessage("")
    try {
      await publishSelectiveRevision(preview.versionId, preview.sha256)
      setVersions(await listSelectiveVersions()); setSelected(null); setPreview(null); setImpact(null); setChecked(false)
      setMessage(t("The selected changes are published. Other drafts remain in preparation."))
      await onPublished()
    } catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Unable to publish this revision") }
    finally { setBusy(false) }
  }

  const issueMessages = [...new Set(preview?.issues.map((issue) => issueMessage(issue.code)) ?? [])]
  return <section className="selective-revision-panel">
    <h3>{t("Publish selected changes")}</h3>
    <p>{t("Choose a prepared profile, review its changes and sources, then check and publish only that selection.")}</p>
    {error ? <Notice tone="warning" role="alert">{t(error)}</Notice> : null}
    {message ? <Notice role="status">{message}</Notice> : null}
    {!selected ? <>
      {versions.length ? <ul className="drinking-window-review-list">{versions.map((item) => <li key={item.id}>
        <button type="button" disabled={!isOnline || busy} onClick={() => void open(item)}>{item.name}</button>
        <small>{t(item.kind)} · {t(item.revisionType === "fact" ? "Common information" : item.revisionType === "mixed" ? "Mixed changes" : "Drinking windows")}
          {` · ${item.changeCount} `}{t(item.changeCount === 1 ? "change prepared" : "changes prepared")}</small>
      </li>)}</ul> : <p>{t("No selected changes are ready to review.")}</p>}
    </> : selected.revisionType === "fact" ? <FactRevisionPanel versionId={selected.id} name={selected.name} isOnline={isOnline}
      onBack={() => setSelected(null)} onPublished={async () => { setVersions(await listSelectiveVersions()); setSelected(null)
        setMessage(t("The selected changes are published. Other drafts remain in preparation.")); await onPublished() }} />
      : selected.revisionType === "mixed" ? <><button type="button" onClick={() => setSelected(null)}>{t("Back to prepared profiles")}</button>
        <Notice tone="warning">{t("Combined window and information changes must be reviewed separately for now.")}</Notice></>
      : preview ? <>
      <button type="button" disabled={busy} onClick={() => { setSelected(null); setPreview(null); setChecked(false); setImpact(null) }}>{t("Back to prepared profiles")}</button>
      <h4>{selected.name}</h4>
      <p>{t("Only the changes below will be published. Other published profiles and unrelated drafts are preserved.")}</p>
      <ul className="drinking-window-review-list">{preview.changes.map((change) => <li key={change.id}>
        <strong>{t(change.action === "add" ? "Addition" : change.action === "modify" ? "Correction" : "Removal")}</strong>
        <span>{[change.producer, change.product, change.appellation, change.region,
          change.candidate?.vintage ?? change.previous?.vintage].filter(Boolean).join(" · ")}</span>
        {change.previous ? <span>{t("Currently published")}: {displayDates(change.previous)}</span> : null}
        {change.candidate ? <span>{t("Proposed dates")}: {displayDates(change.candidate)}</span> : null}
        {change.previousRationale || change.candidateRationale ? <details><summary>{t("Compare the explanations")}</summary>
          {change.previousRationale ? <div><strong>{t("Currently published")}</strong><p>{change.previousRationale}</p>
            {change.previousEditorial?.translations.map((item) => <p key={item.language}>{item.language.toUpperCase()}: {item.text}</p>)}</div> : null}
          {change.candidateRationale ? <div><strong>{t("Proposed explanation")}</strong><p>{change.candidateRationale}</p>
            {change.candidateEditorial?.translations.map((item) => <p key={item.language}>{item.language.toUpperCase()}: {item.text}{!item.current ? ` · ${t("Needs review")}` : ""}</p>)}</div> : null}
        </details> : null}
        {change.reason ? <span>{t("Reason")}: {change.reason}</span> : null}
        {change.sources.length ? <details><summary>{t("Sources and rights")}</summary><ul>{change.sources.map((source, index) => <li key={`${source.name}:${source.part}:${index}`}>
          <EvidenceReference name={source.name} url={source.url} />
          {` · ${t(source.part)} · ${t(source.reviewStatus)} · ${t(source.reuseRight)}`}
        </li>)}</ul></details> : null}
      </li>)}</ul>
      {issueMessages.length ? <Notice tone="warning"><p>{t("Some checks need attention before publication:")}</p>
        <ul>{issueMessages.map((issue) => <li key={issue}>{t(issue)}</li>)}</ul>
        <p>{t("Open Review dates and sources below to complete these checks.")}</p></Notice> : null}
      <button type="button" disabled={!isOnline || busy} onClick={() => void check()}>{t("Check these changes")}</button>
      {checked ? <button type="button" disabled={!isOnline || busy} onClick={() => void reviewImpact()}>{t("Review publication impact")}</button> : null}
      {impact ? <div><p>{t("Impact on the common reference")}: {impact.additions} {t(impact.additions === 1 ? "addition" : "additions")}, {impact.corrections} {t(impact.corrections === 1 ? "correction" : "corrections")}, {impact.removals} {t(impact.removals === 1 ? "removal" : "removals")}, {impact.unchanged} {t(impact.unchanged === 1 ? "existing window unchanged" : "existing windows unchanged")}.</p>
        <p>{t("This summary counts reference windows, not bottles. Private cellar dates remain unchanged.")}</p>
        <button type="button" disabled={!isOnline || busy} onClick={() => void publish()}>{t("Publish these changes")}</button>
      </div> : null}
    </> : null}
  </section>
}
