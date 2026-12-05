import { useRef, useState, type FormEvent } from "react"
import { getFactReviewFingerprint } from "../data/commonLibraryFacts"
import { prepareFactRevision } from "../data/commonLibraryFactRevisions"
import { useLanguage } from "../i18n/useLanguage"
import { Notice } from "./Notice"

export function PrepareFactRevision({ factId, isOnline, onPrepared, reviewReason }: { factId: string; isOnline: boolean; onPrepared: (versionId: string) => void; reviewReason?: string | null }) {
  const { t } = useLanguage()
  const [open, setOpen] = useState(false)
  const [reason, setReason] = useState(reviewReason ?? "")
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState("")
  const request = useRef(crypto.randomUUID())
  async function submit(event: FormEvent) {
    event.preventDefault(); setBusy(true); setError("")
    try { const fingerprint = await getFactReviewFingerprint(factId)
      const versionId = await prepareFactRevision(request.current, factId, fingerprint, reason)
      onPrepared(versionId)
    } catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Unable to prepare this information for publication") }
    finally { setBusy(false) }
  }
  return open ? <form className="common-fact-editor" onSubmit={(event) => void submit(event)}>
    <p>{t("Prepare only this verified information. You will review the exact change before publishing.")}</p>
    {reviewReason ? <p>{t("The reason from the information review is suggested below; adjust it if needed.")}</p> : null}
    <label>{t("Why publish this change?")}
      <textarea required minLength={10} maxLength={2000} value={reason} disabled={busy}
        onChange={(event) => { setReason(event.target.value); request.current = crypto.randomUUID(); setError("") }} />
    </label>
    {error ? <Notice role="alert" tone="warning">{t(error)}</Notice> : null}
    <div className="common-fact-editor__actions">
      <button type="submit" disabled={!isOnline || busy || reason.trim().length < 10}>{t("Prepare publication")}</button>
      <button type="button" disabled={busy} onClick={() => setOpen(false)}>{t("Cancel")}</button>
    </div>
  </form> : <button type="button" disabled={!isOnline} onClick={() => setOpen(true)}>{t("Prepare this information for publication")}</button>
}
