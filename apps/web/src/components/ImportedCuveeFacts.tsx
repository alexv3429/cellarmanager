import { useState } from "react"

import { previewImportedCuveeFact, stageImportedCuveeFact, type ImportedCuveeField,
  type ImportedProducerStyle as Preview } from "../data/drinkingWindowProfileExchange"
import { useLanguage } from "../i18n/useLanguage"
import { Notice } from "./Notice"

export function ImportedCuveeFacts({ profileId, document, isOnline }: {
  profileId: string; document: Record<string, unknown>; isOnline: boolean
}) {
  const { t } = useLanguage()
  const cuvees = Array.isArray(document.cuvees) ? (document.cuvees as Record<string, unknown>[])
    .filter((cuvee) => typeof cuvee.id === "string" && typeof cuvee.name === "string"
      && ["grape", "site_description", "style_summary"].some((field) => typeof cuvee[field] === "string" && !!cuvee[field])) : []
  const sources = Array.isArray(document.sources) ? document.sources as Record<string, unknown>[] : []
  const [cuveeId, setCuveeId] = useState("")
  const [field, setField] = useState<ImportedCuveeField>("grape")
  const [preview, setPreview] = useState<Preview | null>(null)
  const [busy, setBusy] = useState(false)
  const [message, setMessage] = useState("")
  const selected = cuvees.find((cuvee) => cuvee.id === cuveeId)
  const choices: { id: ImportedCuveeField; label: string }[] = [
    { id: "grape", label: t("Grape") }, { id: "site_description", label: t("Terroir") }, { id: "style_summary", label: t("Wine style") },
  ]
  const available = choices.filter((choice) => typeof selected?.[choice.id] === "string" && !!selected[choice.id])
  async function inspect() {
    setBusy(true); setMessage(""); setPreview(null)
    try { setPreview(await previewImportedCuveeFact(profileId, cuveeId, field)) }
    catch (error) { setMessage(error instanceof Error ? error.message : t("Unable to inspect this information")) }
    finally { setBusy(false) }
  }
  async function stage() {
    if (!preview) return
    setBusy(true); setMessage("")
    try {
      await stageImportedCuveeFact(profileId, cuveeId, field, preview.previewSha256)
      setPreview(await previewImportedCuveeFact(profileId, cuveeId, field))
      setMessage(t("Information saved for review; nothing has been published."))
    } catch (error) { setPreview(null); setMessage(error instanceof Error ? error.message : t("Unable to prepare this information")) }
    finally { setBusy(false) }
  }
  if (!cuvees.length) return null
  return <details>
    <summary>{t("Information about the cuvées")}</summary>
    <p>{t("Prepare one cuvée detail at a time. Only confirmed shared identities are used; no vintage is created.")}</p>
    <label>{t("Choose a cuvée")}
      <select value={cuveeId} disabled={busy} onChange={(event) => {
        const id = event.target.value, cuvee = cuvees.find((item) => item.id === id)
        setCuveeId(id); setField(choices.find((choice) => typeof cuvee?.[choice.id] === "string" && !!cuvee[choice.id])?.id ?? "grape")
        setPreview(null); setMessage("")
      }}>
        <option value="">{t("Choose a cuvée")}</option>
        {cuvees.map((cuvee) => <option key={String(cuvee.id)} value={String(cuvee.id)}>{String(cuvee.name)}</option>)}
      </select>
    </label>
    {selected ? <><label>{t("Choose information")}<select value={field} disabled={busy}
      onChange={(event) => { setField(event.target.value as ImportedCuveeField); setPreview(null); setMessage("") }}>
      {available.map((choice) => <option key={choice.id} value={choice.id}>{choice.label}</option>)}
    </select></label>
    <button type="button" disabled={!isOnline || busy} onClick={() => void inspect()}>{t("Examine this information")}</button></> : null}
    {preview ? <div>
      {preview.text ? <p>{preview.text}</p> : null}
      {preview.sourceIds.length ? <><p>{t("Sources proposed in the file, not yet checked:")}</p><ul>{preview.sourceIds.map((id) => {
        const source = sources.find((item) => item.id === id)
        return <li key={id}>{typeof source?.title === "string" ? source.title : id}</li>
      })}</ul></> : null}
      <p>{preview.status === "ready" ? t("Ready to prepare for review")
        : preview.status === "already_staged" || preview.status === "already_present" ? t("This information is already in the library")
        : preview.status === "missing_identity" ? t("Confirm the shared producer and cuvée identities first")
        : preview.status === "conflict" ? t("Existing information differs; prepare a correction from the library")
        : preview.status === "unsupported" ? t("This grape description needs review before import")
        : preview.status === "invalid_language" ? t("Check the language in the profile")
        : preview.status === "invalid_color" ? t("Check the cuvée color in the profile")
        : preview.status === "missing_text" ? t("This information has no usable text")
        : t("Sources are missing or unclear; review the file")}</p>
      {preview.status === "ready" || preview.status === "already_present" ?
        <button type="button" disabled={!isOnline || busy} onClick={() => void stage()}>{t("Save this information for review")}</button> : null}
    </div> : null}
    {message ? <Notice role="status">{message}</Notice> : null}
  </details>
}
