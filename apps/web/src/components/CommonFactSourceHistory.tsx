import { useState } from "react"

import { getFactSourceAssessments, type FactSourceAssessment } from "../data/commonLibraryFacts"
import { useLanguage } from "../i18n/useLanguage"
import { Notice } from "./Notice"

export function CommonFactSourceHistory({ revisionId }: { revisionId: string }) {
  const { t } = useLanguage()
  const [items, setItems] = useState<FactSourceAssessment[] | null>(null)
  const [error, setError] = useState("")
  async function load() {
    setError("")
    try { setItems(await getFactSourceAssessments(revisionId)) }
    catch (caught) { setError(caught instanceof Error ? caught.message : t("Unable to read source assessments")) }
  }
  return <div>
    {!items ? <button type="button" onClick={() => void load()}>{t("Show source assessments")}</button> : <>
      {items.length ? <ul>{items.map((item, index) => <li key={`${item.sourceUrl}:${index}`}>
        <strong>{item.sourceName}</strong>
        <p>{t("Information checked")}: {item.claimNote}</p>
        <p>{t("Reuse rights checked")}: {item.rightsNote}</p>
        {item.rightsUrl.startsWith("https://") ? <a href={item.rightsUrl} target="_blank" rel="noreferrer">{t("View reuse terms")}</a> : null}
      </li>)}</ul> : <p>{t("No additional assessment is recorded for these sources.")}</p>}
      <button type="button" onClick={() => setItems(null)}>{t("Close")}</button>
    </>}
    {error ? <Notice role="alert" tone="warning">{t(error)}</Notice> : null}
  </div>
}
