import { useState } from "react"
import type { FormEvent } from "react"
import type { CommonSubject } from "../data/commonLibrary"
import { createNarrativeDraft, type CommonFact, type FactOrigin, type NarrativeCategory } from "../data/commonLibraryFacts"
import { useLanguage } from "../i18n/useLanguage"
import { Notice } from "./Notice"

const categories: [NarrativeCategory, string][] = [["history", "History"], ["terroir", "Terroir"],
  ["vinification", "Winemaking"], ["ageing", "Ageing"], ["service", "Serving"],
  ["pairing", "Pairing advice"], ["style", "Wine style"]]
const origins: [FactOrigin, string][] = [["documented_fact", "Documented fact"], ["producer_statement", "Producer statement"],
  ["editorial_estimate", "Editorial estimate"], ["recommendation", "Recommendation"]]

export function CommonFactDraftEditor({ subject, predecessor, onSaved, onCancel }: {
  subject: CommonSubject; predecessor?: CommonFact; onSaved: () => void; onCancel: () => void
}) {
  const { t } = useLanguage()
  const initialCategory = categories.find(([, label]) => label === predecessor?.values[0]?.label)?.[0] ?? "history"
  const [category, setCategory] = useState<NarrativeCategory>(initialCategory)
  const [origin, setOrigin] = useState<FactOrigin>((origins.find(([value]) => value === predecessor?.origin)?.[0]) ?? "documented_fact")
  const [content, setContent] = useState(predecessor?.values[0]?.value ?? "")
  const [language, setLanguage] = useState(predecessor?.language ?? "fr")
  const [requestId, setRequestId] = useState(() => crypto.randomUUID())
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState("")
  function changed() { setRequestId(crypto.randomUUID()); setError("") }
  async function submit(event: FormEvent) {
    event.preventDefault(); setBusy(true); setError("")
    try {
      await createNarrativeDraft({ requestId, kind: subject.kind, subjectId: subject.id, category, origin,
        content, language, predecessorId: predecessor?.id, firstVintage: predecessor?.firstVintage,
        lastVintage: predecessor?.lastVintage, color: predecessor?.color, confidence: predecessor?.confidence })
      onSaved()
    } catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Unable to save this draft") }
    finally { setBusy(false) }
  }
  return <form className="common-fact-editor" onSubmit={(event) => void submit(event)}>
    <h6>{t(predecessor ? "Prepare a correction" : "Add an information")}</h6>
    <p>{t("This prepares a change for review; it does not publish it.")}</p>
    <label>{t("Type of information")}
      <select value={category} disabled={busy || !!predecessor} onChange={(event) => { setCategory(event.target.value as NarrativeCategory); changed() }}>
        {categories.map(([value, label]) => <option key={value} value={value}>{t(label)}</option>)}
      </select>
    </label>
    <label>{t("Nature of the information")}
      <select value={origin} disabled={busy} onChange={(event) => { setOrigin(event.target.value as FactOrigin); changed() }}>
        {origins.map(([value, label]) => <option key={value} value={value}>{t(label)}</option>)}
      </select>
    </label>
    <label>{t("Language of the information")}
      <select value={language} disabled={busy} onChange={(event) => { setLanguage(event.target.value); changed() }}>
        {!["fr", "en", "it", "de"].includes(language) ? <option value={language}>{language}</option> : null}
        <option value="fr">{t("French")}</option><option value="en">{t("English")}</option>
        <option value="it">{t("Italian")}</option><option value="de">{t("German")}</option>
      </select>
    </label>
    <label>{t("Information")}
      <textarea required minLength={2} maxLength={2000} value={content} disabled={busy}
        onChange={(event) => { setContent(event.target.value); changed() }} />
    </label>
    {error ? <Notice tone="warning" role="alert">{t(error)}</Notice> : null}
    <div className="common-fact-editor__actions">
      <button type="submit" disabled={busy}>{t("Save for review")}</button>
      <button type="button" disabled={busy} onClick={onCancel}>{t("Cancel")}</button>
    </div>
  </form>
}
