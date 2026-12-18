import { useEffect, useMemo, useState } from "react"
import type { CommonSubject } from "../data/commonLibrary"
import { getCommonSubjectFacts, getSharedEditorialSubjectFacts, type CommonFact } from "../data/commonLibraryFacts"
import { useLanguage } from "../i18n/useLanguage"
import { Notice } from "./Notice"
import { CommonFactDraftEditor } from "./CommonFactDraftEditor"
import { CommonFactSourcePicker } from "./CommonFactSourcePicker"
import { CommonFactReview } from "./CommonFactReview"
import { CommonFactSourceHistory } from "./CommonFactSourceHistory"
import { PrepareFactRevision } from "./PrepareFactRevision"
import { PrepareFactRemoval } from "./PrepareFactRemoval"
import { EvidenceReference } from "./EvidenceReference"

const originLabels: Record<string, string> = { documented_fact: "Documented fact", producer_statement: "Producer statement",
  editorial_estimate: "Editorial estimate", recommendation: "Recommendation" }
function category(item: CommonFact): string {
  return item.family === "grape" ? "Grape" : item.family === "structure" ? "Sensory profile" : item.values[0]?.label ?? "Other common knowledge"
}

export function CommonFactsPanel({ subject, isOnline, onRevisionPrepared, focusFactId }: {
  subject: CommonSubject; isOnline: boolean; onRevisionPrepared?: (versionId: string) => void; focusFactId?: string
}) {
  const { t } = useLanguage()
  const [items, setItems] = useState<CommonFact[]>([])
  const [shared, setShared] = useState<Map<string, CommonFact>>(new Map())
  const [hasMore, setHasMore] = useState(false)
  const [loading, setLoading] = useState(isOnline)
  const [error, setError] = useState("")
  const [editor, setEditor] = useState<CommonFact | "new" | null>(null)
  const [revision, setRevision] = useState(0)
  useEffect(() => {
    if (!isOnline) return
    let cancelled = false
    setLoading(true); setError(""); setItems([]); setShared(new Map())
    void (async () => {
      let page = await getCommonSubjectFacts(subject.kind, subject.id), all = page.items
      while (focusFactId && !all.some((item) => item.id === focusFactId) && page.hasMore && all.length < 10000) {
        page = await getCommonSubjectFacts(subject.kind, subject.id, all.length)
        all = [...all, ...page.items]
      }
      let sharedPage = await getSharedEditorialSubjectFacts(subject.kind, subject.id), sharedItems = sharedPage.items
      while (sharedPage.hasMore && sharedItems.length < 10000) {
        sharedPage = await getSharedEditorialSubjectFacts(subject.kind, subject.id, sharedItems.length)
        sharedItems = [...sharedItems, ...sharedPage.items]
      }
      return { items: all, hasMore: page.hasMore, shared: new Map(sharedItems.map((item) => [item.id, item])) }
    })().then((page) => {
      if (!cancelled) { setItems(page.items); setHasMore(page.hasMore); setShared(page.shared) }
    }).catch((caught: unknown) => { if (!cancelled) setError(caught instanceof Error ? caught.message : "Unable to read common knowledge") })
      .finally(() => { if (!cancelled) setLoading(false) })
    return () => { cancelled = true }
  }, [subject.id, subject.kind, isOnline, revision, focusFactId])
  const visibleItems = useMemo(() => [...new Map([...shared, ...items.map((item) => [item.id, item] as const)]).values()], [items, shared])
  useEffect(() => {
    if (focusFactId && visibleItems.some((item) => item.id === focusFactId))
      document.getElementById(`common-fact-${focusFactId}`)?.scrollIntoView?.({ block: "center" })
  }, [focusFactId, visibleItems])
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
    {editor ? <CommonFactDraftEditor key={editor === "new" ? `new:${subject.id}` : editor.id}
      subject={subject} predecessor={editor === "new" ? undefined : editor} onCancel={() => setEditor(null)}
      onSaved={() => { setEditor(null); setRevision((value) => value + 1) }} /> :
      <button type="button" disabled={!isOnline} onClick={() => setEditor("new")}>{t("Add an information")}</button>}
    {error ? <Notice tone="warning" role="alert">{t(error)}</Notice> : null}
    {loading ? <p role="status">{t("Loading common knowledge…")}</p> : null}
    {!loading && !error && !visibleItems.length ? <p>{t("No common knowledge is recorded for this subject yet.")}</p> : null}
    {[...new Set(visibleItems.map(category))].map((group) => <div key={group}>
      <h6>{t(group)}</h6>
      {(["published", "shared", "draft"] as const).map((state) => {
      const selected = visibleItems.filter((item) => (item.published ? "published" : shared.has(item.id) ? "shared" : "draft") === state && category(item) === group)
      return selected.length ? <div key={state}><p><strong>{t(state === "published" ? "Published reference" : state === "shared" ? "Shared editorial estimates" : "Changes in preparation")}</strong></p>
        <ul className="drinking-window-review-list">{selected.map((item) => <li key={item.id} id={`common-fact-${item.id}`}>
          {item.id === focusFactId ? <strong>{t("Information selected from the work list")}</strong> : null}
          <strong>{t(originLabels[item.origin] ?? item.origin)} · {t(item.status)}</strong>
          {state !== "published" && item.predecessorId && visibleItems.some((other) => other.id === item.predecessorId && other.published)
            ? <span>{t("Revision of published information")}</span> : null}
          {item.firstVintage ? <span>{item.lastVintage === null ? `${t("From this vintage onwards")} ${item.firstVintage}`
            : `${t("Vintage")}: ${item.firstVintage}${item.lastVintage === item.firstVintage ? "" : `–${item.lastVintage}`}`}</span> : null}
          {item.color ? <span>{t(item.color)}</span> : null}
          {item.values.map((value) => <span key={value.label}>{t(value.label)}: {value.label === "Nature" || value.label === "Confidence" ? t(value.value) : value.value}</span>)}
          {(item.sources.length ? item.sources : shared.get(item.id)?.sources ?? []).length ? <details><summary>{t("Sources and rights")}</summary><ul>{(item.sources.length ? item.sources : shared.get(item.id)?.sources ?? []).map((source, index) => <li key={`${source.name}:${source.role}:${index}`}>
            <EvidenceReference name={source.name} url={source.url} />
            {` · ${t(source.role)} · ${t(source.status)} · ${t(source.rights)}`}
          </li>)}</ul>{isOnline ? <CommonFactSourceHistory revisionId={item.id} /> : null}</details> : <span>{t("No source is recorded for this fact.")}</span>}
          {item.status === "reviewed" && !editor ?
            <button type="button" disabled={!isOnline} onClick={() => setEditor(item)}>{t("Prepare a correction")}</button> : null}
          {item.status === "draft" && isOnline ? <CommonFactSourcePicker revisionId={item.id} fingerprint={item.reviewFingerprint}
            onSaved={() => setRevision((value) => value + 1)} /> : null}
          {item.status === "draft" && item.reviewFingerprint && item.sources.some((source) => source.role === "supports") && isOnline ?
            <CommonFactReview revisionId={item.id} fingerprint={item.reviewFingerprint}
              onSaved={() => setRevision((value) => value + 1)} /> : null}
          {item.status === "reviewed" && !item.published && onRevisionPrepared ?
            <PrepareFactRevision factId={item.id} isOnline={isOnline} onPrepared={onRevisionPrepared} reviewReason={item.reviewReason} /> : null}
          {item.published && onRevisionPrepared ? <PrepareFactRemoval factId={item.id} isOnline={isOnline} onPrepared={onRevisionPrepared} /> : null}
        </li>)}</ul></div> : null
    })}</div>)}
    {hasMore ? <button type="button" disabled={!isOnline || loading} onClick={() => void more()}>{t("Show more common knowledge")}</button> : null}
  </section>
}
