import { useState } from "react"
import { previewImportedCuveeStructure, stageImportedCuveeStructure, type ImportedCuveeStructure as Preview } from "../data/drinkingWindowProfileExchange"
import { useLanguage } from "../i18n/useLanguage"
import { Notice } from "./Notice"

const dimensions: [string, string][] = [["body", "Body"], ["acidity", "Acidity"], ["tannin", "Tannin"],
  ["sweetness", "Sweetness"], ["alcohol", "Alcohol"], ["freshness", "Freshness"], ["savoury", "Savory"], ["concentration", "Concentration"]]
export function ImportedCuveeStructure({ profileId, document, isOnline }: {
  profileId: string; document: Record<string, unknown>; isOnline: boolean
}) {
  const { t } = useLanguage()
  const profiles = Array.isArray(document.structure_profiles) ? document.structure_profiles as Record<string, unknown>[] : []
  const cuvees = Array.isArray(document.cuvees) ? document.cuvees as Record<string, unknown>[] : []
  const sources = Array.isArray(document.sources) ? document.sources as Record<string, unknown>[] : []
  const [index, setIndex] = useState("")
  const [preview, setPreview] = useState<Preview | null>(null)
  const [message, setMessage] = useState("")
  const [busy, setBusy] = useState(false)
  async function inspect() {
    setBusy(true); setMessage(""); setPreview(null)
    try { setPreview(await previewImportedCuveeStructure(profileId, Number(index))) }
    catch (error) { setMessage(error instanceof Error ? error.message : t("Unable to inspect this information")) }
    finally { setBusy(false) }
  }
  async function stage() {
    if (!preview) return
    setBusy(true); setMessage("")
    try {
      await stageImportedCuveeStructure(profileId, Number(index), preview.previewSha256)
      setPreview(await previewImportedCuveeStructure(profileId, Number(index)))
      setMessage(t("Information saved for review; nothing has been published."))
    } catch (error) { setPreview(null); setMessage(error instanceof Error ? error.message : t("Unable to prepare this information")) }
    finally { setBusy(false) }
  }
  if (!profiles.length) return null
  return <details>
    <summary>{t("Sensory profiles in this contribution")}</summary>
    <p>{t("These profiles are editorial hypotheses, not measurements or vintage tastings. Sources must be reviewed before publication.")}</p>
    <label>{t("Choose a cuvée")}<select value={index} disabled={busy} onChange={(event) => {
      setIndex(event.target.value); setPreview(null); setMessage("")
    }}><option value="">{t("Choose a cuvée")}</option>
      {profiles.map((profile, i) => <option key={i} value={i}>{String(cuvees.find((cuvee) => cuvee.id === profile.cuvee_id)?.name ?? profile.cuvee_id ?? `#${i + 1}`)}</option>)}
    </select></label>
    <button type="button" disabled={!isOnline || busy || index === ""} onClick={() => void inspect()}>{t("Examine this information")}</button>
    {preview ? <div>
      <ul>{dimensions.filter(([key]) => preview.traits[key] !== undefined).map(([key, label]) =>
        <li key={key}>{t(label)}: {preview.traits[key]} / 5</li>)}</ul>
      {preview.aromas.length ? <p>{t("Aromas")}: {preview.aromas.join(", ")}</p> : null}
      {preview.confidence ? <p>{t("Confidence")}: {t(preview.confidence)}</p> : null}
      {preview.sourceIds.length ? <><p>{t("Sources proposed in the file, not yet checked:")}</p><ul>{preview.sourceIds.map((id) => {
        const source = sources.find((item) => item.id === id)
        return <li key={id}>{typeof source?.title === "string" ? source.title : id}</li>
      })}</ul></> : null}
      <p>{preview.status === "ready" ? t("Ready to prepare for review")
        : preview.status === "already_staged" || preview.status === "already_present" ? t("This information is already in the library")
        : preview.status === "missing_identity" ? t("Confirm the shared producer and cuvée identities first")
        : preview.status === "conflict" ? t("Existing information differs; prepare a correction from the library")
        : preview.status === "unsupported" ? t("This sensory profile has a scope that requires separate review")
        : preview.status === "invalid_structure" ? t("Check the sensory values in the profile")
        : preview.status === "invalid_color" ? t("Check the cuvée color in the profile")
        : preview.status === "invalid_language" ? t("Check the language in the profile") : t("Sources are missing or unclear; review the file")}</p>
      {preview.status === "ready" || preview.status === "already_present" ? <button type="button" disabled={!isOnline || busy}
        onClick={() => void stage()}>{t("Save this information for review")}</button> : null}
    </div> : null}
    {message ? <Notice role="status">{message}</Notice> : null}
  </details>
}
