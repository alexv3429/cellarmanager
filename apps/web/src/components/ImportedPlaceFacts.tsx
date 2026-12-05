import { useState } from "react"

import { previewImportedPlaceFact, stageImportedPlaceFact, type ImportedProducerStyle as Preview } from "../data/drinkingWindowProfileExchange"
import { useLanguage } from "../i18n/useLanguage"
import { Notice } from "./Notice"

export function ImportedPlaceFacts({ profileId, document, isOnline }: {
  profileId: string; document: Record<string, unknown>; isOnline: boolean
}) {
  const { t } = useLanguage()
  const [index, setIndex] = useState(0)
  const [preview, setPreview] = useState<Preview | null>(null)
  const [busy, setBusy] = useState(false)
  const [message, setMessage] = useState("")
  const facts = Array.isArray(document.facts) ? document.facts as Record<string, unknown>[] : []
  const sources = Array.isArray(document.sources) ? document.sources as Record<string, unknown>[] : []
  async function inspect() {
    setBusy(true); setMessage(""); setPreview(null)
    try { setPreview(await previewImportedPlaceFact(profileId, index)) }
    catch (error) { setMessage(error instanceof Error ? error.message : t("Unable to inspect this information")) }
    finally { setBusy(false) }
  }
  async function stage() {
    if (!preview) return
    setBusy(true); setMessage("")
    try {
      await stageImportedPlaceFact(profileId, index, preview.previewSha256)
      setPreview(await previewImportedPlaceFact(profileId, index))
      setMessage(t("Information saved for review; nothing has been published."))
    } catch (error) { setPreview(null); setMessage(error instanceof Error ? error.message : t("Unable to prepare this information")) }
    finally { setBusy(false) }
  }
  if (!facts.length) return null
  function factLabel(kind: unknown) {
    switch (kind) {
      case "history": return t("History")
      case "style": return t("Wine style")
      case "serving": return t("Serving advice")
      case "pairing": return t("Food pairing")
      case "grapes": return t("Grapes")
      case "acidity": return t("Acidity")
      case "sweetness": return t("Sweetness")
      case "body": return t("Body")
      case "structure": return t("Structure")
      default: return t("Information")
    }
  }
  return <section>
    <h4>{t("Information in this profile")}</h4>
    <p>{t("Choose information to prepare. Some formats remain in the original file until they can be imported without losing detail.")}</p>
    <label>{t("Choose information")}
      <select value={index} disabled={busy} onChange={(event) => { setIndex(Number(event.target.value)); setPreview(null); setMessage("") }}>
        {facts.map((item, itemIndex) => <option key={itemIndex} value={itemIndex}>{factLabel(item.kind)} · {itemIndex + 1}</option>)}
      </select>
    </label>
    <button type="button" disabled={!isOnline || busy} onClick={() => void inspect()}>{t("Examine this information")}</button>
    {preview ? <div>
      {preview.text ? <p>{preview.text}</p> : null}
      {preview.sourceIds.length ? <><p>{t("Sources proposed in the file, not yet checked:")}</p><ul>{preview.sourceIds.map((id) => {
        const source = sources.find((item) => item.id === id)
        return <li key={id}>{typeof source?.title === "string" ? source.title : id}</li>
      })}</ul></> : null}
      <p>{preview.status === "ready" ? t("Ready to prepare for review")
        : preview.status === "already_staged" || preview.status === "already_present" ? t("This information is already in the library")
        : preview.status === "missing_identity" ? t("Check the shared region or appellation identity")
        : preview.status === "conflict" ? t("Existing information differs; prepare a correction from the library")
        : preview.status === "unsupported" ? t("This type is kept in the file; importing it is not yet supported")
        : preview.status === "invalid_language" ? t("Check the language in the profile")
        : preview.status === "missing_text" ? t("This information has no usable text")
        : t("Sources are missing or unclear; review the file")}</p>
      {preview.status === "ready" || preview.status === "already_present" ?
        <button type="button" disabled={!isOnline || busy} onClick={() => void stage()}>{t("Save this information for review")}</button> : null}
    </div> : null}
    {message ? <Notice role="status">{message}</Notice> : null}
  </section>
}
