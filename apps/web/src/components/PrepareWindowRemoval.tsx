import { useState, type FormEvent } from "react"
import { getWindowRemoval, prepareWindowRemoval, type WindowRemoval } from "../data/selectiveReference"
import { useLanguage } from "../i18n/useLanguage"
import { Notice } from "./Notice"

export function PrepareWindowRemoval({ rowId, isOnline, onPrepared }: {
  rowId: string; isOnline: boolean; onPrepared: (versionId: string) => void
}) {
  const { t } = useLanguage()
  const [candidate, setCandidate] = useState<WindowRemoval | null>(null)
  const [reason, setReason] = useState("")
  const [requestId, setRequestId] = useState("")
  const [prepared, setPrepared] = useState("")
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState("")
  async function open() {
    setBusy(true); setError("")
    try { setCandidate(await getWindowRemoval(rowId)); setRequestId(crypto.randomUUID()) }
    catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Unable to prepare this removal") }
    finally { setBusy(false) }
  }
  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (!candidate || !requestId) return
    setBusy(true); setError("")
    try { setPrepared(await prepareWindowRemoval(candidate, reason.trim(), requestId)) }
    catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Unable to prepare this removal") }
    finally { setBusy(false) }
  }
  return <div className="selective-window-preparation">
    {!candidate ? <button type="button" disabled={!isOnline || busy} onClick={() => void open()}>{t("Prepare to remove these dates")}</button> : null}
    {error ? <Notice tone="warning" role="alert">{t(error)}</Notice> : null}
    {candidate && !prepared ? <form onSubmit={submit}>
      <p>{t("Currently published")}: {candidate.first} / {candidate.bestStart}–{candidate.bestEnd}</p>
      <p>{t("This prepares a removal for review. Nothing is removed until publication; history and private cellar dates remain unchanged.")}</p>
      <label>{t("Why should these dates be removed?")}<textarea value={reason} onChange={(event) => setReason(event.target.value)}
        minLength={10} maxLength={2000} required /></label>
      <button type="submit" disabled={!isOnline || busy || reason.trim().length < 10}>{t("Add removal to publication review")}</button>
      <button type="button" disabled={busy} onClick={() => { setCandidate(null); setReason(""); setError("") }}>{t("Cancel")}</button>
    </form> : null}
    {prepared ? <div><Notice tone="success">{t("Removal prepared. Nothing has been published.")}</Notice>
      <button type="button" onClick={() => onPrepared(prepared)}>{t("Review the publication")}</button></div> : null}
  </div>
}
