import { useState } from "react"
import type { FormEvent } from "react"
import type { CommonSubject } from "../data/commonLibrary"
import { correctModelledStructure, createGrapeDraft, createModelledStructure, createNarrativeDraft, createStructureDraft, getFactReviewFingerprint, type CommonFact, type FactOrigin,
  type NarrativeCategory, type StructureDimension } from "../data/commonLibraryFacts"
import { useLanguage } from "../i18n/useLanguage"
import { Notice } from "./Notice"
import { CommonFactSourcePicker } from "./CommonFactSourcePicker"

type Category = NarrativeCategory | "grape" | "structure"
const categories: [Category, string][] = [["history", "History"], ["terroir", "Terroir"],
  ["vinification", "Winemaking"], ["ageing", "Ageing"], ["service", "Serving"],
  ["pairing", "Pairing advice"], ["style", "Wine style"], ["grape", "Grape"], ["structure", "Sensory profile"]]
const dimensions: [StructureDimension, string][] = [["body", "Body"], ["acidity", "Acidity"], ["tannin", "Tannin"],
  ["sweetness", "Sweetness"], ["alcohol", "Alcohol"], ["freshness", "Freshness"], ["savory", "Savory"]]
const origins: [FactOrigin, string][] = [["documented_fact", "Documented fact"], ["producer_statement", "Producer statement"],
  ["editorial_estimate", "Editorial estimate"], ["recommendation", "Recommendation"]]

export function CommonFactDraftEditor({ subject, predecessor, onSaved, onCancel }: {
  subject: CommonSubject; predecessor?: CommonFact; onSaved: () => void; onCancel: () => void
}) {
  const { t } = useLanguage()
  const initialCategory = predecessor?.family === "grape" || predecessor?.family === "structure" ? predecessor.family
    : categories.find(([, label]) => label === predecessor?.values[0]?.label)?.[0] ?? "history"
  const [category, setCategory] = useState<Category>(initialCategory)
  const [origin, setOrigin] = useState<FactOrigin>((origins.find(([value]) => value === predecessor?.origin)?.[0]) ?? "documented_fact")
  const [content, setContent] = useState(predecessor?.values[0]?.value ?? "")
  const [percentage, setPercentage] = useState(predecessor?.family === "grape" ? predecessor.values.find((value) => value.label === "Proportion")?.value.replace(/\s*%$/, "") ?? "" : "")
  const [ratings, setRatings] = useState<Partial<Record<StructureDimension, string>>>(() => Object.fromEntries(
    dimensions.map(([key, label]) => [key, predecessor?.family === "structure" ? predecessor.values.find((value) => value.label === label)?.value.replace(/\s*\/\s*5$/, "") ?? "" : ""])))
  const [concentration, setConcentration] = useState(predecessor?.modelledStructure?.concentration?.toString() ?? "")
  const [aromas, setAromas] = useState(predecessor?.modelledStructure?.aromas.join("\n") ?? "")
  const [modelled, setModelled] = useState(Boolean(predecessor?.modelledStructure))
  const [modelConfidence, setModelConfidence] = useState(predecessor?.modelledStructure?.confidence ?? "")
  const [language, setLanguage] = useState(predecessor?.language ?? "fr")
  const [firstVintage, setFirstVintage] = useState(predecessor?.firstVintage?.toString() ?? "")
  const [lastVintage, setLastVintage] = useState(predecessor?.lastVintage?.toString() ?? "")
  const [color, setColor] = useState(predecessor?.color ?? "")
  const [requestId, setRequestId] = useState(() => crypto.randomUUID())
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState("")
  const [createdId, setCreatedId] = useState<string | null>(null)
  const [fingerprint, setFingerprint] = useState<string | null>(null)
  function changed() { setRequestId(crypto.randomUUID()); setError("") }
  async function submit(event: FormEvent) {
    event.preventDefault(); setBusy(true); setError("")
    try {
      const base = { requestId, kind: subject.kind, subjectId: subject.id, origin, predecessorId: predecessor?.id,
        firstVintage: firstVintage ? Number(firstVintage) : null, lastVintage: lastVintage ? Number(lastVintage) : null,
        color: color || null, confidence: predecessor?.confidence }
      let id: string
      if (category === "grape") id = await createGrapeDraft({ ...base, grape: content, percentage: percentage ? Number(percentage) : null })
      else if (category === "structure") {
        const dimensions = Object.fromEntries(Object.entries(ratings).filter(([, value]) => value !== "").map(([key, value]) => [key, Number(value)]))
        if (predecessor?.modelledStructure) id = await correctModelledStructure({ requestId, predecessorId: predecessor.id, dimensions,
          concentration: concentration === "" ? null : Number(concentration), aromas: aromas.split("\n").map((value) => value.trim()).filter(Boolean) })
        else if (modelled) id = await createModelledStructure({ ...base, dimensions, concentration: concentration === "" ? null : Number(concentration),
          aromas: aromas.split("\n").map((value) => value.trim()).filter(Boolean), modelConfidence: modelConfidence || null, language })
        else id = await createStructureDraft({ ...base, dimensions })
      }
      else id = await createNarrativeDraft({ ...base, category, content, language })
      setCreatedId(id)
      try { setFingerprint(await getFactReviewFingerprint(id)) }
      catch { setError(t("The information was saved, but its source review is unavailable. You can finish and try again from the profile.")) }
    } catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Unable to save this draft") }
    finally { setBusy(false) }
  }
  if (createdId) return <section className="common-fact-editor">
    <h6>{t("Add sources to this information")}</h6>
    <p>{t("The information is saved as a draft. Add a checked source now, or return to it later; it is not published.")}</p>
    {error ? <Notice role="alert" tone="warning">{error}</Notice> : null}
    <CommonFactSourcePicker revisionId={createdId} fingerprint={fingerprint} onSaved={() => {
      void getFactReviewFingerprint(createdId).then(setFingerprint).catch(() => setFingerprint(null))
    }} />
    <button type="button" onClick={onSaved}>{t("Finish and return to the profile")}</button>
  </section>
  return <form className="common-fact-editor" onSubmit={(event) => void submit(event)}>
    <h6>{t(predecessor ? "Prepare a correction" : "Add an information")}</h6>
    <p>{t("This prepares a change for review; it does not publish it.")}</p>
    <label>{t("Type of information")}
      <select value={category} disabled={busy || !!predecessor} onChange={(event) => { setCategory(event.target.value as Category); setModelled(false); changed() }}>
        {categories.map(([value, label]) => <option key={value} value={value}>{t(label)}</option>)}
      </select>
    </label>
    <label>{t("Nature of the information")}
      <select value={origin} disabled={busy || modelled} onChange={(event) => { setOrigin(event.target.value as FactOrigin); changed() }}>
        {origins.map(([value, label]) => <option key={value} value={value}>{t(label)}</option>)}
      </select>
    </label>
    {category !== "grape" && category !== "structure" ? <label>{t("Language of the information")}
      <select value={language} disabled={busy} onChange={(event) => { setLanguage(event.target.value); changed() }}>
        {!["fr", "en", "it", "de"].includes(language) ? <option value={language}>{language}</option> : null}
        <option value="fr">{t("French")}</option><option value="en">{t("English")}</option>
        <option value="it">{t("Italian")}</option><option value="de">{t("German")}</option>
      </select>
    </label> : null}
    {category === "grape" ? <>
      <label>{t("Grape")}<input required minLength={2} maxLength={150} value={content} disabled={busy || !!predecessor}
        onChange={(event) => { setContent(event.target.value); changed() }} /></label>
      <label>{t("Proportion (optional, %)")}<input type="number" min="0.01" max="100" step="0.01" value={percentage} disabled={busy}
        onChange={(event) => { setPercentage(event.target.value); changed() }} /></label>
    </> : category === "structure" ? <>
      <p>{t("Enter only the characteristics you know, from 0 to 5.")}</p>
      {!predecessor ? <label className="common-fact-editor__confirmation"><input type="checkbox" checked={modelled} disabled={busy} onChange={(event) => {
        setModelled(event.target.checked); if (event.target.checked) setOrigin("editorial_estimate"); changed()
      }} />{t("This profile is a modelled hypothesis")}</label> : null}
      <div className="common-fact-editor__ratings">
        {dimensions.map(([key, label]) => <label key={key}>{t(label)}<input type="number" min="0" max="5" step="0.01"
          value={ratings[key] ?? ""} disabled={busy} onChange={(event) => { setRatings({ ...ratings, [key]: event.target.value }); changed() }} /></label>)}
      </div>
      {modelled ? <>
        <p>{t(predecessor ? "This is a modelled hypothesis, not a measured tasting. Its original scope and confidence are retained."
          : "This is a modelled hypothesis, not a measured tasting.")}</p>
        <label>{t("Concentration")}<input type="number" min="0" max="5" step="0.01" value={concentration} disabled={busy}
          onChange={(event) => { setConcentration(event.target.value); changed() }} /></label>
        <label>{t("Aromas, one per line")}<textarea value={aromas} disabled={busy}
          onChange={(event) => { setAromas(event.target.value); changed() }} /></label>
        {!predecessor ? <label>{t("Confidence")}<select value={modelConfidence} disabled={busy} onChange={(event) => { setModelConfidence(event.target.value); changed() }}>
          <option value="">{t("Not specified")}</option><option value="low">{t("low")}</option>
          <option value="medium">{t("medium")}</option><option value="high">{t("high")}</option>
        </select></label> : null}
        {!predecessor ? <label>{t("Language of the information")}<select value={language} disabled={busy} onChange={(event) => { setLanguage(event.target.value); changed() }}>
          <option value="fr">{t("French")}</option><option value="en">{t("English")}</option>
          <option value="it">{t("Italian")}</option><option value="de">{t("German")}</option>
        </select></label> : null}
      </> : null}
    </> : <label>{t("Information")}
      <textarea required minLength={2} maxLength={2000} value={content} disabled={busy}
        onChange={(event) => { setContent(event.target.value); changed() }} />
    </label>}
    <details open={Boolean(predecessor?.firstVintage || predecessor?.color)}>
      <summary>{t("Limit to vintages or a color (optional)")}</summary>
      <div className="common-fact-editor__scope">
        <label>{t("First vintage")}<input type="number" min="1800" max="2200" step="1" value={firstVintage} disabled={busy || !!predecessor?.modelledStructure}
          onChange={(event) => { setFirstVintage(event.target.value); changed() }} /></label>
        <label>{t("Last vintage")}<input type="number" min="1800" max="2200" step="1" value={lastVintage} disabled={busy || !!predecessor?.modelledStructure}
          onChange={(event) => { setLastVintage(event.target.value); changed() }} /></label>
        <label>{t("Color")}<select value={color} disabled={busy || !!predecessor?.modelledStructure} onChange={(event) => { setColor(event.target.value); changed() }}>
          <option value="">{t("All colors")}</option>
          {(["red", "white", "rose", "sparkling", "sweet", "fortified", "other"] as const).map((value) => <option key={value} value={value}>{t(value)}</option>)}
        </select></label>
      </div>
      <p>{t("Leave the last vintage empty if the information remains applicable to later vintages.")}</p>
    </details>
    {error ? <Notice tone="warning" role="alert">{t(error)}</Notice> : null}
    <div className="common-fact-editor__actions">
      <button type="submit" disabled={busy || (!!lastVintage && (!firstVintage || Number(lastVintage) < Number(firstVintage))) ||
        (category === "structure" && !Object.values(ratings).some((value) => value !== ""))}>{t("Save for review")}</button>
      <button type="button" disabled={busy} onClick={onCancel}>{t("Cancel")}</button>
    </div>
  </form>
}
