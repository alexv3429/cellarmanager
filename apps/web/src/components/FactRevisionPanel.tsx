import { useEffect, useState } from "react"
import { checkFactRevision, getFactRevisionPreview, publishFactRevision, type FactRevisionPreview } from "../data/commonLibraryFactRevisions"
import { useLanguage } from "../i18n/useLanguage"
import { FactComparisonView } from "./FactComparisonView"
import { Notice } from "./Notice"

function issueMessage(code: string): string {
  if (code.includes("stale") || code.includes("changed")) return "Something changed since this comparison. Prepare it again."
  if (code.includes("source")) return "Check the supporting sources and their reuse rights."
  if (code.includes("review")) return "Review the information and its sources again."
  return "This change needs further review before publication."
}
export function FactRevisionPanel({ versionId, name, isOnline, onBack, onPublished }: {
  versionId: string; name: string; isOnline: boolean; onBack: () => void; onPublished: () => Promise<void>
}) {
  const { t } = useLanguage()
  const [preview, setPreview] = useState<FactRevisionPreview | null>(null)
  const [checkId, setCheckId] = useState("")
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState("")
  const [message, setMessage] = useState("")
  useEffect(() => {
    let cancelled = false
    if (isOnline) void getFactRevisionPreview(versionId).then((value) => { if (!cancelled) setPreview(value) })
      .catch((caught: unknown) => { if (!cancelled) setError(caught instanceof Error ? caught.message : "Unable to load this comparison") })
    return () => { cancelled = true }
  }, [versionId, isOnline])
  async function check() {
    if (!preview) return
    setBusy(true); setError(""); setMessage(""); setCheckId("")
    try {
      const result = await checkFactRevision(versionId, preview.sha256), latest = await getFactRevisionPreview(versionId)
      setPreview(latest)
      if (latest.sha256 !== preview.sha256) setMessage(t("Something changed since this comparison. Prepare it again."))
      else if (result.issues === 0 && latest.issues.length === 0) { setCheckId(result.id); setMessage(t("Checks passed. Review the differences before publishing.")) }
      else setMessage(t("Some checks still need attention. Nothing has been published."))
    } catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Unable to check this revision") }
    finally { setBusy(false) }
  }
  async function publish() {
    if (!preview || !checkId || !window.confirm(t("Publish only this checked information to the common library? Other published information and private cellar data remain unchanged."))) return
    setBusy(true); setError("")
    try { await publishFactRevision(versionId, preview.sha256, checkId); await onPublished() }
    catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Unable to publish this revision") }
    finally { setBusy(false) }
  }
  return <section>
    <button type="button" disabled={busy} onClick={onBack}>{t("Back to prepared profiles")}</button>
    <h4>{name}</h4>
    <p>{t("Only the information below will be changed. Other published information and private cellar data are preserved.")}</p>
    {error ? <Notice tone="warning" role="alert">{t(error)}</Notice> : null}
    {message ? <Notice role="status">{message}</Notice> : null}
    {preview ? <><p>{t("Impact on the common reference")}: {preview.summary.additions} {t(preview.summary.additions === 1 ? "addition" : "additions")},
      {` ${preview.summary.corrections} `}{t(preview.summary.corrections === 1 ? "correction" : "corrections")},
      {` ${preview.summary.removals} `}{t(preview.summary.removals === 1 ? "removal" : "removals")},
      {` ${preview.summary.unchanged} `}{t(preview.summary.unchanged === 1 ? "information item unchanged" : "information items unchanged")},
      {` ${preview.unchangedWindows} `}{t(preview.unchangedWindows === 1 ? "existing window unchanged" : "existing windows unchanged")}.</p>
      <FactComparisonView changes={preview.changes} />
      {preview.issues.length ? <Notice tone="warning"><ul>{[...new Set(preview.issues.map(issueMessage))].map((issue) => <li key={issue}>{t(issue)}</li>)}</ul></Notice> : null}
      <button type="button" disabled={!isOnline || busy} onClick={() => void check()}>{t("Check these changes")}</button>
      {checkId ? <button type="button" disabled={!isOnline || busy} onClick={() => void publish()}>{t("Publish these changes")}</button> : null}
    </> : !error ? <p role="status">{t("Loading comparison…")}</p> : null}
  </section>
}
