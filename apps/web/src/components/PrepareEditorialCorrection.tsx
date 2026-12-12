import { useState } from "react"
import { getWindowRemoval, prepareEditorialCorrection, type WindowRemoval } from "../data/selectiveReference"
import { useLanguage } from "../i18n/useLanguage"
import { Notice } from "./Notice"

export function PrepareEditorialCorrection({ rowId, versionId, isOnline, onPrepared }: {
  rowId: string; versionId: string; isOnline: boolean; onPrepared: (rowId: string) => Promise<void>
}) {
  const { t } = useLanguage()
  const [candidate, setCandidate] = useState<WindowRemoval | null>(null)
  const [requestId, setRequestId] = useState("")
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState("")
  const [done, setDone] = useState(false)
  async function inspect() {
    setBusy(true); setError("")
    try { setCandidate(await getWindowRemoval(rowId)); setRequestId(crypto.randomUUID()) }
    catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Unable to prepare this correction") }
    finally { setBusy(false) }
  }
  async function prepare() {
    if (!candidate || !requestId) return
    setBusy(true); setError("")
    try {
      const result = await prepareEditorialCorrection(candidate, versionId, requestId)
      setDone(true)
      await onPrepared(result.rowId)
    } catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Unable to prepare this correction") }
    finally { setBusy(false) }
  }
  return <div className="selective-window-preparation">
    {!candidate && !done ? <button type="button" disabled={!isOnline || busy} onClick={() => void inspect()}>{t("Prepare an explanation correction")}</button> : null}
    {error ? <Notice tone="warning" role="alert">{t(error)}</Notice> : null}
    {candidate && !done ? <div>
      <p>{t("Currently published")}: {candidate.first} / {candidate.bestStart}–{candidate.bestEnd}</p>
      <p>{t("Create a separate draft with the same wine, dates and sources. Nothing is approved or published.")}</p>
      <button type="button" disabled={!isOnline || busy} onClick={() => void prepare()}>{t("Create correction draft")}</button>
      <button type="button" disabled={busy} onClick={() => setCandidate(null)}>{t("Cancel")}</button>
    </div> : null}
    {done ? <Notice tone="success">{t("Correction draft created. Nothing has been approved or published.")}</Notice> : null}
  </div>
}
