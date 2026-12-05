import { useState } from "react"

import { previewImportedProducerStyle, stageImportedProducerStyle, type ImportedProducerStyle as Preview } from "../data/drinkingWindowProfileExchange"
import { useLanguage } from "../i18n/useLanguage"
import { Notice } from "./Notice"

/** Prepare only the general style; the original file and its sources remain intact. */
export function ImportedProducerStyle({ profileId, document, isOnline }: {
  profileId: string; document: Record<string, unknown>; isOnline: boolean
}) {
  const { t } = useLanguage()
  const documentLanguage = typeof document.language === "string" && /^[a-z]{2}(-[A-Z]{2})?$/.test(document.language)
    ? document.language : ""
  const [language, setLanguage] = useState(documentLanguage)
  const [preview, setPreview] = useState<Preview | null>(null)
  const [busy, setBusy] = useState(false)
  const [message, setMessage] = useState("")
  const sources = Array.isArray(document.sources) ? document.sources as Record<string, unknown>[] : []
  async function inspect() {
    setBusy(true); setMessage(""); setPreview(null)
    try { setPreview(await previewImportedProducerStyle(profileId, language)) }
    catch (error) { setMessage(error instanceof Error ? error.message : t("Unable to inspect this information")) }
    finally { setBusy(false) }
  }
  async function stage() {
    if (!preview) return
    setBusy(true); setMessage("")
    try {
      await stageImportedProducerStyle(profileId, language, preview.previewSha256)
      setPreview(await previewImportedProducerStyle(profileId, language))
      setMessage(t("Information saved for review; nothing has been published."))
    } catch (error) { setPreview(null); setMessage(error instanceof Error ? error.message : t("Unable to prepare this information")) }
    finally { setBusy(false) }
  }
  return <section>
    <h4>{t("General style of this producer")}</h4>
    <p>{t("Prepare the general style for review. Other information in the file is kept separately and is not imported here.")}</p>
    <label>{t("Language of the information")}
      <select value={language} disabled={busy} onChange={(event) => { setLanguage(event.target.value); setPreview(null); setMessage("") }}>
        <option value="">{t("Choose a language")}</option>
        <option value="fr">{t("French")}</option><option value="en">{t("English")}</option>
        <option value="it">{t("Italian")}</option><option value="de">{t("German")}</option>
        <option value="es">{t("Spanish")}</option>
        {documentLanguage && !["fr", "en", "it", "de", "es"].includes(documentLanguage) ?
          <option value={documentLanguage}>{documentLanguage}</option> : null}
      </select>
    </label>
    <button type="button" disabled={!isOnline || busy || !language} onClick={() => void inspect()}>{t("Examine producer style")}</button>
    {preview ? <div>
      {preview.text ? <p>{preview.text}</p> : null}
      {preview.sourceIds.length ? <><p>{t("Sources proposed in the file, not yet checked:")}</p><ul>{preview.sourceIds.map((id) => {
        const source = sources.find((item) => item.id === id)
        return <li key={id}>{typeof source?.title === "string" ? source.title : id}</li>
      })}</ul></> : null}
      <p>{preview.status === "ready" ? t("Ready to prepare for review")
        : preview.status === "already_staged" || preview.status === "already_present" ? t("This information is already in the library")
        : preview.status === "missing_identity" ? t("Confirm the shared producer identity first")
        : preview.status === "conflict" ? t("Existing information differs; prepare a correction from the library")
        : preview.status === "missing_style" ? t("No general style was supplied in this file")
        : t("Sources are missing or unclear; review the file")}</p>
      {preview.status === "ready" || preview.status === "already_present" ?
        <button type="button" disabled={!isOnline || busy} onClick={() => void stage()}>{t("Save this information for review")}</button> : null}
    </div> : null}
    {message ? <Notice role="status">{message}</Notice> : null}
  </section>
}
