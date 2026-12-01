import { useEffect, useRef, useState } from "react"
import { checkRestore, getPublicationHistory, getRestorePreview, prepareRestore, publishRestore,
  type PendingRestore, type PublicationHistoryItem, type RestorePreview, type SelectiveDates } from "../data/selectiveReference"
import { useLanguage } from "../i18n/useLanguage"
import { Notice } from "./Notice"
import { FactComparisonView } from "./FactComparisonView"

function dates(value: SelectiveDates | null): string {
  return value ? `${value.first} / ${value.bestStart}–${value.bestEnd}${value.formatMl ? ` · ${value.formatMl} ml` : ""}` : "—"
}

export function SelectiveRestorePanel({ isOnline, onChanged }: { isOnline: boolean; onChanged: () => Promise<void> }) {
  const { t } = useLanguage()
  const [history, setHistory] = useState<PublicationHistoryItem[]>([])
  const [pending, setPending] = useState<PendingRestore[]>([])
  const [target, setTarget] = useState("")
  const [reason, setReason] = useState("")
  const [preview, setPreview] = useState<RestorePreview | null>(null)
  const [checkId, setCheckId] = useState("")
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState("")
  const [message, setMessage] = useState("")
  const request = useRef(crypto.randomUUID())

  async function refresh() {
    const result = await getPublicationHistory()
    setHistory(result.items); setPending(result.restores)
  }
  useEffect(() => {
    if (isOnline) void refresh().catch((caught: unknown) => setError(caught instanceof Error ? caught.message : "Unable to load publication history"))
  }, [isOnline])
  async function open(id: string) {
    setBusy(true); setError(""); setMessage(""); setCheckId("")
    try { setPreview(await getRestorePreview(id)) }
    catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Unable to compare this version") }
    finally { setBusy(false) }
  }
  async function prepare() {
    if (!target || reason.trim().length < 10) return
    setBusy(true); setError(""); setMessage(""); setCheckId("")
    try {
      const id = await prepareRestore(target, reason, request.current)
      setPreview(await getRestorePreview(id)); await refresh()
    } catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Unable to prepare restoration") }
    finally { setBusy(false) }
  }
  async function check() {
    if (!preview) return
    setBusy(true); setError(""); setMessage(""); setCheckId("")
    try {
      const result = await checkRestore(preview.versionId, preview.sha256)
      if (result.issues === 0) { setCheckId(result.id); setMessage(t("Checks passed. Review the differences before restoring.")) }
      else { setPreview(await getRestorePreview(preview.versionId)); setMessage(t("Some checks still need attention. Nothing has been published.")) }
    } catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Unable to check this restoration") }
    finally { setBusy(false) }
  }
  async function publish() {
    if (!preview || !checkId || !window.confirm(t("Restore this entire previous reference? Later changes shown below will be removed or replaced for all cellars."))) return
    setBusy(true); setError(""); setMessage("")
    try {
      await publishRestore(preview.versionId, preview.sha256, checkId)
      setPreview(null); setCheckId(""); setReason(""); setTarget(""); request.current = crypto.randomUUID()
      await refresh(); await onChanged(); setMessage(t("The previous reference was restored as a new published version."))
    } catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Unable to restore this reference") }
    finally { setBusy(false) }
  }

  return <section>
    <h3>{t("History and restore")}</h3>
    <p>{t("History records the complete common reference. Restoring a previous version can replace or remove later changes; private cellar dates are not changed.")}</p>
    {error ? <Notice tone="warning" role="alert">{t(error)}</Notice> : null}
    {message ? <Notice role="status">{message}</Notice> : null}
    {!preview ? <>
      {history.length ? <ul className="drinking-window-review-list">{history.map((item) => <li key={item.id}>
        <strong>{t("Version")} {item.number} · {t(item.status === "active" ? "Published reference" : "Previous reference")}</strong>
        <span>{item.windowCount} {t("windows")}{item.factCount ? ` · ${item.factCount} ${t(item.factCount === 1 ? "other information item" : "other information items")}` : ""}
          {item.publishedAt ? ` · ${new Date(item.publishedAt).toLocaleDateString()}` : ""}</span>
        {item.status === "superseded" ? <button type="button" disabled={!isOnline || busy} onClick={() => {
          setTarget(item.id); setReason(""); request.current = crypto.randomUUID()
        }}>{t("Compare for restoration")}</button> : null}
      </li>)}</ul> : <p>{t("No published or previous version is available yet.")}</p>}
      {target ? <div><label>{t("Why restore this version?")}
        <textarea value={reason} maxLength={1000} onChange={(event) => { setReason(event.target.value); request.current = crypto.randomUUID() }} />
      </label><p>{t("Explain the reason in at least 10 characters. Preparing a comparison does not publish anything.")}</p>
        <button type="button" disabled={!isOnline || busy || reason.trim().length < 10} onClick={() => void prepare()}>{t("Prepare restoration comparison")}</button>
      </div> : null}
      {pending.length ? <><h4>{t("Restorations in preparation")}</h4><ul className="drinking-window-review-list">{pending.map((item) => <li key={item.id}>
        <span>{t("Version")} {item.targetNumber} · {item.reason}</span>
        <button type="button" disabled={!isOnline || busy} onClick={() => void open(item.id)}>{t("Review comparison")}</button>
      </li>)}</ul></> : null}
    </> : <>
      <button type="button" disabled={busy} onClick={() => { setPreview(null); setCheckId("") }}>{t("Back to history")}</button>
      <Notice tone="warning">{t("Restoring applies the entire previous reference, not just one profile. Review every difference below.")}</Notice>
      <p>{preview.summary.additions} {t(preview.summary.additions === 1 ? "addition" : "additions")}, {preview.summary.corrections} {t(preview.summary.corrections === 1 ? "correction" : "corrections")}, {preview.summary.removals} {t(preview.summary.removals === 1 ? "removal" : "removals")}, {preview.summary.unchanged} {t(preview.summary.unchanged === 1 ? "existing window unchanged" : "existing windows unchanged")}.</p>
      <ul className="drinking-window-review-list">{preview.changes.map((change, index) => <li key={`${change.identity}:${index}`}>
        <strong>{t(change.action === "add" ? "Addition" : change.action === "modify" ? "Correction" : "Removal")}</strong>
        <span>{change.identity || t("Reference window")}</span>
        {change.previous ? <span>{t("Currently published")}: {dates(change.previous)}</span> : null}
        {change.target ? <span>{t("After restoration")}: {dates(change.target)}</span> : null}
      </li>)}</ul>
      {preview.factAware && preview.factSummary && preview.factChanges ? <>
        <h4>{t("Other common knowledge")}</h4>
        <p>{preview.factSummary.additions} {t(preview.factSummary.additions === 1 ? "addition" : "additions")}, {preview.factSummary.corrections} {t(preview.factSummary.corrections === 1 ? "correction" : "corrections")}, {preview.factSummary.removals} {t(preview.factSummary.removals === 1 ? "removal" : "removals")}, {preview.factSummary.unchanged} {t(preview.factSummary.unchanged === 1 ? "information item unchanged" : "information items unchanged")}.</p>
        {preview.factChanges.length ? <FactComparisonView changes={preview.factChanges} targetLabel="After restoration" />
          : <p>{t("No other common information will change.")}</p>}
      </> : null}
      {preview.issues.length ? <Notice tone="warning">{t("The previous version or its sources need further review before restoration.")}</Notice> : null}
      <button type="button" disabled={!isOnline || busy} onClick={() => void check()}>{t("Check this restoration")}</button>
      {checkId ? <button type="button" disabled={!isOnline || busy} onClick={() => void publish()}>{t("Restore this reference")}</button> : null}
    </>}
  </section>
}
