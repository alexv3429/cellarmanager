import { useState, type FormEvent } from "react"
import { getSelectiveCandidate, listSelectiveVersions, prepareSelectiveCandidate,
  type SelectiveCandidate, type SelectiveVersion } from "../data/selectiveReference"
import { useLanguage } from "../i18n/useLanguage"
import { Notice } from "./Notice"

interface Props { rowId: string; isOnline: boolean; onPrepared: (versionId: string) => void }

export function PrepareSelectiveWindow({ rowId, isOnline, onPrepared }: Props) {
  const { t } = useLanguage()
  const [candidate, setCandidate] = useState<SelectiveCandidate | null>(null)
  const [versions, setVersions] = useState<SelectiveVersion[]>([])
  const [chosen, setChosen] = useState("")
  const [reason, setReason] = useState("")
  const [requestId, setRequestId] = useState("")
  const [prepared, setPrepared] = useState("")
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState("")

  async function open() {
    setBusy(true); setError("")
    try {
      const [next, drafts] = await Promise.all([getSelectiveCandidate(rowId), listSelectiveVersions()])
      setCandidate(next)
      setVersions(drafts.filter((item) => item.kind === next.profileKind && item.profileId === next.profileId))
      setRequestId(crypto.randomUUID())
    } catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Unable to prepare this window") }
    finally { setBusy(false) }
  }
  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (!candidate || !requestId) return
    setBusy(true); setError("")
    try { setPrepared(await prepareSelectiveCandidate(candidate, reason.trim(), chosen || null, requestId)) }
    catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Unable to prepare this window") }
    finally { setBusy(false) }
  }
  return <div className="selective-window-preparation">
    {!candidate ? <button type="button" disabled={!isOnline || busy} onClick={() => void open()}>{t("Prepare these dates for publication")}</button> : null}
    {error ? <Notice tone="warning" role="alert">{t(error)}</Notice> : null}
    {candidate?.unchanged ? <p>{t("These dates and sources already match the published reference.")}</p> : null}
    {candidate && !candidate.unchanged && !prepared ? <form onSubmit={submit}>
      <p>{t("Only the selected profile changes. Other published profiles and drafts stay in place.")}</p>
      {candidate.previousId ? <p>{t("Currently published")}: {candidate.previousFirst} / {candidate.previousBestStart}–{candidate.previousBestEnd}</p>
        : <p>{t("No matching window is currently published.")}</p>}
      <p>{t("Proposed dates")}: {candidate.first} / {candidate.bestStart}–{candidate.bestEnd}</p>
      {versions.length ? <label>{t("Prepare with")}
        <select value={chosen} onChange={(event) => setChosen(event.target.value)}>
          <option value="">{t("A new revision")}</option>
          {versions.map((version) => <option key={version.id} value={version.id}>{version.name} · {t("Revision")} {version.number}</option>)}
        </select>
      </label> : null}
      <label>{t("Why are these dates being added or changed?")}
        <textarea value={reason} onChange={(event) => setReason(event.target.value)} minLength={10} maxLength={1000} required />
      </label>
      <button type="submit" disabled={!isOnline || busy || reason.trim().length < 10}>{t("Add to publication review")}</button>
    </form> : null}
    {prepared ? <div><Notice tone="success">{t("Dates added to a revision. Nothing has been published.")}</Notice>
      <button type="button" onClick={() => onPrepared(prepared)}>{t("Review the publication")}</button></div> : null}
  </div>
}
