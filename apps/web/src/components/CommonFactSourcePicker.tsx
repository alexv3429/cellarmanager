import { useState } from "react"
import { attachFactSource, getFactSources, type FactSource } from "../data/commonLibraryFacts"
import { useLanguage } from "../i18n/useLanguage"
import { Notice } from "./Notice"

export function CommonFactSourcePicker({ revisionId, onSaved }: { revisionId: string; onSaved: () => void }) {
  const { t } = useLanguage()
  const [sources, setSources] = useState<FactSource[] | null>(null)
  const [selected, setSelected] = useState("")
  const [busy, setBusy] = useState(false)
  const [hasMore, setHasMore] = useState(false)
  const [error, setError] = useState("")
  async function load() {
    setBusy(true); setError("")
    try { const page = await getFactSources(revisionId); setSources(page.items); setHasMore(page.hasMore) }
    catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Unable to read sources") }
    finally { setBusy(false) }
  }
  async function attach() {
    setBusy(true); setError("")
    try { await attachFactSource(revisionId, selected); onSaved() }
    catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Unable to attach this source") }
    finally { setBusy(false) }
  }
  return <div className="common-fact-source-picker">
    {!sources ? <button type="button" disabled={busy} onClick={() => void load()}>{t("Choose an existing source")}</button> : <>
      <p>{t("Only sources already checked for this reference are shown. Adding a source does not publish this information.")}</p>
      {sources.length ? <><label>{t("Source")}
        <select value={selected} disabled={busy} onChange={(event) => setSelected(event.target.value)}>
          <option value="">{t("Choose a source")}</option>
          {sources.map((source) => <option key={source.id} value={source.id}>{source.name}{source.url ? ` · ${source.url}` : ""}</option>)}
        </select></label>
        <button type="button" disabled={!selected || busy} onClick={() => void attach()}>{t("Attach this source")}</button>
        {hasMore ? <p>{t("Only the first sources are shown.")}</p> : null}</> : <p>{t("No checked source is available for this reference yet.")}</p>}
      <button type="button" disabled={busy} onClick={() => setSources(null)}>{t("Close")}</button>
    </>}
    {error ? <Notice tone="warning" role="alert">{t(error)}</Notice> : null}
  </div>
}
