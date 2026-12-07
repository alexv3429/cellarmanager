import { useState } from "react"
import type { FormEvent } from "react"
import { reviewFact } from "../data/commonLibraryFacts"
import { useLanguage } from "../i18n/useLanguage"
import { Notice } from "./Notice"

export function CommonFactReview({ revisionId, fingerprint, onSaved }: { revisionId: string; fingerprint: string; onSaved: () => void }) {
  const { t } = useLanguage()
  const [open, setOpen] = useState(false)
  const [reason, setReason] = useState("")
  const [confirmed, setConfirmed] = useState(false)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState("")
  async function submit(event: FormEvent) {
    event.preventDefault(); setBusy(true); setError("")
    try { await reviewFact(revisionId, fingerprint, reason); onSaved() }
    catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Unable to verify this information") }
    finally { setBusy(false) }
  }
  return open ? <form className="common-fact-editor" onSubmit={(event) => void submit(event)}>
    <p>{t("Verify the information and its sources above. This decision does not publish it.")}</p>
    <label>{t("Why is this information reliable?")}
      <textarea required minLength={10} maxLength={2000} value={reason} disabled={busy} onChange={(event) => setReason(event.target.value)} />
    </label>
    <label className="common-fact-editor__confirmation"><input type="checkbox" checked={confirmed} disabled={busy}
      onChange={(event) => setConfirmed(event.target.checked)} />{t("I checked the information, its scope and its sources.")}</label>
    {error ? <Notice tone="warning" role="alert">{t(error)}</Notice> : null}
    <div className="common-fact-editor__actions">
      <button type="submit" disabled={busy || !confirmed || reason.trim().length < 10}>{t("Confirm this review")}</button>
      <button type="button" disabled={busy} onClick={() => setOpen(false)}>{t("Cancel")}</button>
    </div>
  </form> : <button type="button" onClick={() => setOpen(true)}>{t("Review this information")}</button>
}
