import { useState } from "react"
import { attachFactSource, getFactSources, type FactSource } from "../data/commonLibraryFacts"
import { useLanguage } from "../i18n/useLanguage"
import { Notice } from "./Notice"
import { CommonFactSourceAssessment } from "./CommonFactSourceAssessment"

export function CommonFactSourcePicker({ revisionId, fingerprint, onSaved }: { revisionId: string; fingerprint?: string | null; onSaved: () => void }) {
  const { t } = useLanguage()
  const [sources, setSources] = useState<FactSource[] | null>(null)
  const [selected, setSelected] = useState("")
  const [busy, setBusy] = useState(false)
  const [hasMore, setHasMore] = useState(false)
  const [query, setQuery] = useState("")
  const [activeQuery, setActiveQuery] = useState("")
  const [error, setError] = useState("")
  const [message, setMessage] = useState("")
  async function load(search = "", append = false) {
    setBusy(true); setError(""); setMessage("")
    try { const page = await getFactSources(revisionId, { query: search, offset: append ? sources?.length ?? 0 : 0 })
      setSources((current) => append ? [...(current ?? []), ...page.items] : page.items)
      setActiveQuery(search); setHasMore(page.hasMore); if (!append) setSelected("") }
    catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Unable to read sources") }
    finally { setBusy(false) }
  }
  async function attach() {
    setBusy(true); setError(""); setMessage("")
    try { await attachFactSource(revisionId, selected); setSources(null); setMessage(t("Source attached. The information still needs review and is not published.")); onSaved() }
    catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Unable to attach this source") }
    finally { setBusy(false) }
  }
  return <div className="common-fact-source-picker">
    {!sources ? <button type="button" disabled={busy} onClick={() => void load()}>{t("Choose an existing source")}</button> : <>
      <p>{t("Only sources already checked for this reference are shown. Adding a source does not publish this information.")}</p>
      <label>{t("Search sources")}<input type="search" value={query} maxLength={100} disabled={busy}
        onChange={(event) => setQuery(event.target.value)} /></label>
      <button type="button" disabled={busy} onClick={() => void load(query)}>{t("Search")}</button>
      {sources.length ? <><label>{t("Source")}
        <select value={selected} disabled={busy} onChange={(event) => setSelected(event.target.value)}>
          <option value="">{t("Choose a source")}</option>
          {sources.map((source) => <option key={source.id} value={source.id}>{source.name}{source.url ? ` · ${source.url}` : ""}</option>)}
        </select></label>
        <button type="button" disabled={!selected || busy} onClick={() => void attach()}>{t("Attach this source")}</button>
        {hasMore ? <button type="button" disabled={busy} onClick={() => void load(activeQuery, true)}>{t("Show more sources")}</button> : null}</> : <p>{t("No checked source matches this search for this reference.")}</p>}
      <button type="button" disabled={busy} onClick={() => setSources(null)}>{t("Close")}</button>
    </>}
    {fingerprint ? <CommonFactSourceAssessment revisionId={revisionId} fingerprint={fingerprint} onSaved={onSaved} /> : null}
    {message ? <Notice role="status" tone="success">{message}</Notice> : null}
    {error ? <Notice tone="warning" role="alert">{t(error)}</Notice> : null}
  </div>
}
