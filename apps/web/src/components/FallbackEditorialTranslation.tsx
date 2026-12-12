import { useEffect, useState, type FormEvent } from "react"
import { getDraftEditorial, saveDraftEditorialTranslation } from "../data/drinkingWindowDraftCorrections"
import { useLanguage } from "../i18n/useLanguage"
import { Notice } from "./Notice"

export function FallbackEditorialTranslation({ versionId, rowId, subjectHash, isOnline, onChanged }: {
  versionId: string; rowId: string; subjectHash: string; isOnline: boolean; onChanged: () => Promise<void>
}) {
  const { t } = useLanguage()
  const [record, setRecord] = useState<Awaited<ReturnType<typeof getDraftEditorial>> | null>(null)
  const [sourceLanguage, setSourceLanguage] = useState<"en" | "fr" | "">("")
  const [translation, setTranslation] = useState("")
  const [confirmed, setConfirmed] = useState(false)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState("")
  const [message, setMessage] = useState("")

  useEffect(() => {
    if (!isOnline) return
    let cancelled = false
    void getDraftEditorial(versionId, rowId).then((value) => {
      if (cancelled) return
      setRecord(value); setSourceLanguage(value.editorial?.sourceLanguage ?? "")
      setTranslation(value.editorial?.translations[0]?.text ?? ""); setConfirmed(false)
    }).catch((caught: unknown) => { if (!cancelled) setError(caught instanceof Error ? caught.message : "Unable to read the explanation") })
    return () => { cancelled = true }
  }, [versionId, rowId, subjectHash, isOnline])

  async function save(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (!record || !sourceLanguage || !isOnline || (translation.trim() && !confirmed)) return
    setBusy(true); setError(""); setMessage("")
    try {
      await saveDraftEditorialTranslation({ versionId, rowId, expectedHash: record.hash, sourceLanguage,
        translationLanguage: sourceLanguage === "fr" ? "en" : "fr", translation: translation.trim() || null })
      await onChanged()
      setMessage(t("Language and translation saved in the draft. Review is required again."))
    } catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Unable to save the translation") }
    finally { setBusy(false) }
  }

  return <section>
    {error ? <Notice role="alert" tone="warning">{t(error)}</Notice> : null}
    {message ? <Notice role="status" tone="success">{message}</Notice> : null}
    {record ? <form onSubmit={(event) => void save(event)}>
      <h5>{t("Explanation language and translation")}</h5>
      <p>{t("Save the original explanation first. A translation must be reviewed with this exact text; leave it blank if unavailable.")}</p>
      <p>{record.rationale}</p>
      {record.editorial && (!record.editorial.sourceCurrent || record.editorial.translations.some((item) => !item.current)) ?
        <p role="alert">{t("The translation needs review after the original changed. The original is shown.")}</p> : null}
      <label>{t("Original language")}<select value={sourceLanguage} required onChange={(event) => {
        setSourceLanguage(event.target.value as "en" | "fr" | ""); setConfirmed(false)
      }}><option value="">{t("Choose a language")}</option><option value="fr">Français</option><option value="en">English</option></select></label>
      <label>{t("Translation in the other language")}<textarea maxLength={2000} value={translation} onChange={(event) => {
        setTranslation(event.target.value); setConfirmed(false)
      }} /></label>
      {translation.trim() ? <label><input type="checkbox" checked={confirmed} onChange={(event) => setConfirmed(event.target.checked)} />
        {t("I checked this translation against the current original explanation.")}</label> : null}
      <button type="submit" disabled={!isOnline || busy || !sourceLanguage || (!!translation.trim() && !confirmed)}>{t("Save language and translation")}</button>
    </form> : null}
  </section>
}
