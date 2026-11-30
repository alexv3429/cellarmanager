import { useEffect, useState } from "react"
import type { CommonSubject } from "../data/commonLibrary"
import { getCommonSubjectFacts, type CommonFact } from "../data/commonLibraryFacts"
import { useLanguage } from "../i18n/useLanguage"
import { Notice } from "./Notice"

const originLabels: Record<string, string> = { documented_fact: "Documented fact", producer_statement: "Producer statement",
  editorial_estimate: "Editorial estimate", recommendation: "Recommendation" }

export function CommonFactsPanel({ subject, isOnline }: { subject: CommonSubject; isOnline: boolean }) {
  const { t } = useLanguage()
  const [items, setItems] = useState<CommonFact[]>([])
  const [hasMore, setHasMore] = useState(false)
  const [loading, setLoading] = useState(isOnline)
  const [error, setError] = useState("")
  useEffect(() => {
    if (!isOnline) return
    let cancelled = false
    setLoading(true); setError(""); setItems([])
    void getCommonSubjectFacts(subject.kind, subject.id).then((page) => {
      if (!cancelled) { setItems(page.items); setHasMore(page.hasMore) }
    }).catch((caught: unknown) => { if (!cancelled) setError(caught instanceof Error ? caught.message : "Unable to read common knowledge") })
      .finally(() => { if (!cancelled) setLoading(false) })
    return () => { cancelled = true }
  }, [subject.id, subject.kind, isOnline])
  async function more() {
    setLoading(true); setError("")
    try { const page = await getCommonSubjectFacts(subject.kind, subject.id, items.length)
      setItems((current) => [...current, ...page.items]); setHasMore(page.hasMore) }
    catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Unable to read common knowledge") }
    finally { setLoading(false) }
  }
  return <section>
    <h5>{t("Other common knowledge")}</h5>
    <p>{t("Published knowledge and changes in preparation are shown separately. Sources and their rights remain attached.")}</p>
    {error ? <Notice tone="warning" role="alert">{t(error)}</Notice> : null}
    {loading ? <p role="status">{t("Loading common knowledge…")}</p> : null}
    {!loading && !error && !items.length ? <p>{t("No common knowledge is recorded for this subject yet.")}</p> : null}
    {([true, false] as const).map((published) => {
      const selected = items.filter((item) => item.published === published)
      return selected.length ? <div key={String(published)}><h6>{t(published ? "Published reference" : "Changes in preparation")}</h6>
        <ul className="drinking-window-review-list">{selected.map((item) => <li key={item.id}>
          <strong>{t(originLabels[item.origin] ?? item.origin)} · {t(item.status)}</strong>
          {item.firstVintage ? <span>{item.lastVintage === null ? `${t("From this vintage onwards")} ${item.firstVintage}`
            : `${t("Vintage")}: ${item.firstVintage}${item.lastVintage === item.firstVintage ? "" : `–${item.lastVintage}`}`}</span> : null}
          {item.color ? <span>{t(item.color)}</span> : null}
          {item.values.map((value) => <span key={value.label}>{t(value.label)}: {value.value}</span>)}
          {item.sources.length ? <details><summary>{t("Sources and rights")}</summary><ul>{item.sources.map((source, index) => <li key={`${source.name}:${source.role}:${index}`}>
            {source.url?.startsWith("https://") ? <a href={source.url}>{source.name}</a> : source.name}
            {` · ${t(source.role)} · ${t(source.status)} · ${t(source.rights)}`}
          </li>)}</ul></details> : <span>{t("No source is recorded for this fact.")}</span>}
        </li>)}</ul></div> : null
    })}
    {hasMore ? <button type="button" disabled={!isOnline || loading} onClick={() => void more()}>{t("Show more common knowledge")}</button> : null}
  </section>
}
