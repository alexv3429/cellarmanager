import { useEffect, useState, type FormEvent } from "react"
import { getCommonLibrarySubject, searchCommonLibrary, type CommonSearchKind,
  type CommonSubject, type CommonSubjectDetails, type CommonSubjectKind, type CommonWindow } from "../data/commonLibrary"
import { useLanguage } from "../i18n/useLanguage"
import { resolveEditorialText } from "../data/drinkingWindowEditorialText"
import { Notice } from "./Notice"
import { DraftRowCorrectionEditor } from "./DraftRowCorrectionEditor"
import { FallbackSubjectCorrectionEditor } from "./FallbackSubjectCorrectionEditor"
import { FallbackEditorialTranslation } from "./FallbackEditorialTranslation"
import { PrepareSelectiveWindow } from "./PrepareSelectiveWindow"
import { PrepareWindowRemoval } from "./PrepareWindowRemoval"
import { PrepareEditorialCorrection } from "./PrepareEditorialCorrection"
import { CommonFactsPanel } from "./CommonFactsPanel"
import { EvidenceReference } from "./EvidenceReference"
import type { CommonWorkItem } from "../data/commonLibraryWork"

interface Props { isOnline: boolean; onRevisionPrepared?: (versionId: string) => void; initialTask?: CommonWorkItem | null; initialQuery?: string }

const kindLabels: Record<CommonSubjectKind, string> = {
  producer: "Producer", product: "Cuvée", release: "Vintage / release", package: "Bottle format",
  appellation: "Appellation", region: "Region",
}
const scopeLabels: Record<string, string> = { release: "Exact wine and vintage", producer_appellation: "Producer and appellation",
  producer_region: "Producer and region", appellation: "Appellation", region: "Region" }
const childKinds: Partial<Record<CommonSubjectKind, CommonSearchKind>> = {
  producer: "product", product: "release", release: "package", region: "place",
}

function WindowList({ rows, isOnline, onChanged, onRevisionPrepared }: { rows: CommonWindow[]; isOnline: boolean;
  onChanged: () => Promise<void>; onRevisionPrepared?: (versionId: string) => void }) {
  const { language, t } = useLanguage()
  const [editing, setEditing] = useState<string | null>(null)
  return <ul className="drinking-window-review-list">{rows.map((row) => <li key={row.id}>
    <strong>{[row.productName, row.appellationName, String(row.vintage)].filter(Boolean).join(" · ")}</strong>
    <span>{t(scopeLabels[row.scope] ?? row.scope)} · {t(row.color)}{row.formatMl ? ` · ${row.formatMl} ml` : ""}</span>
    <span>{t("Start tasting")}: {row.firstTrialYear} · {t("Probable optimal period")}: {row.bestStartYear}–{row.bestEndYear}</span>
    <details><summary>{t("Why these dates and their sources")}</summary>
      {resolveEditorialText(row.rationale, row.editorial ?? null, language).state === "unknown" ?
        <p>{t("The language of this recorded explanation is not specified; a translation may not be available.")}</p> : null}
      {resolveEditorialText(row.rationale, row.editorial ?? null, language).state === "missing" ?
        <p>{t("No translation is available in your language. The original is shown.")}</p> : null}
      {resolveEditorialText(row.rationale, row.editorial ?? null, language).state === "stale" ?
        <p>{t("The translation needs review after the original changed. The original is shown.")}</p> : null}
      <p>{resolveEditorialText(row.rationale, row.editorial ?? null, language).text}</p>
      {row.sources.length ? <ul>{row.sources.map((source, index) => <li key={`${source.name}:${source.part}:${index}`}>
        <EvidenceReference name={source.name} url={source.url} />
        {` · ${t(source.part)} · ${t(source.role)} · ${t(source.reviewStatus)} · ${t(source.reuseRight)}`}
      </li>)}</ul> : <p>{t("No linked source is recorded for this window.")}</p>}
    </details>
    {row.versionStatus === "active" && onRevisionPrepared ?
      <PrepareEditorialCorrection rowId={row.id} versionId={row.versionId} isOnline={isOnline}
        onPrepared={async (candidateRowId) => { await onChanged(); setEditing(candidateRowId) }} /> : null}
    {row.versionStatus === "active" && onRevisionPrepared ? <PrepareWindowRemoval rowId={row.id} isOnline={isOnline}
      onPrepared={onRevisionPrepared} /> : null}
    {row.versionStatus === "draft" && row.subjectHash ? <>
      {onRevisionPrepared ? <PrepareSelectiveWindow rowId={row.id} isOnline={isOnline} onPrepared={onRevisionPrepared} /> : null}
      <button type="button" onClick={() => setEditing((current) => current === row.id ? null : row.id)}>
        {t(editing === row.id ? "Close window editor" : "Edit these draft dates")}
      </button>
      {editing === row.id ? row.scope === "release"
        ? <DraftRowCorrectionEditor versionId={row.versionId} rowId={row.id} subjectHash={row.subjectHash}
          isOnline={isOnline} onChanged={onChanged} />
        : <><FallbackSubjectCorrectionEditor versionId={row.versionId} kind="row" subjectId={row.id}
          isOnline={isOnline} onChanged={onChanged} /><FallbackEditorialTranslation versionId={row.versionId} rowId={row.id}
          subjectHash={row.subjectHash} isOnline={isOnline} onChanged={onChanged} /></> : null}
    </> : null}
  </li>)}</ul>
}

export function CanonicalReferenceBrowser({ isOnline, onRevisionPrepared, initialTask, initialQuery = "" }: Props) {
  const { t } = useLanguage()
  const [kind, setKind] = useState<CommonSearchKind>("producer")
  const [input, setInput] = useState(initialQuery)
  const [query, setQuery] = useState(initialQuery)
  const [items, setItems] = useState<CommonSubject[]>([])
  const [hasMore, setHasMore] = useState(false)
  const [selected, setSelected] = useState<CommonSubjectDetails | null>(null)
  const [stack, setStack] = useState<CommonSubject[]>([])
  const [loading, setLoading] = useState(isOnline)
  const [error, setError] = useState("")

  useEffect(() => {
    if (!isOnline || !initialTask) return
    let cancelled = false
    setLoading(true)
    void getCommonLibrarySubject(initialTask.kind, initialTask.subjectId).then((next) => {
      if (!cancelled) { setSelected(next); setStack([]); setError("") }
    }).catch((caught: unknown) => { if (!cancelled) setError(caught instanceof Error ? caught.message : "Unable to read this subject") })
      .finally(() => { if (!cancelled) setLoading(false) })
    return () => { cancelled = true }
  }, [isOnline, initialTask])

  useEffect(() => {
    if (!isOnline) return
    let cancelled = false
    setLoading(true)
    void searchCommonLibrary(kind, query).then((page) => {
      if (!cancelled) { setItems(page.items); setHasMore(page.hasMore); setError("") }
    }).catch((caught: unknown) => { if (!cancelled) setError(caught instanceof Error ? caught.message : "Unable to load the common library") })
      .finally(() => { if (!cancelled) setLoading(false) })
    return () => { cancelled = true }
  }, [isOnline, kind, query])

  async function open(item: CommonSubject, previous?: CommonSubject) {
    setLoading(true); setError("")
    try {
      const next = await getCommonLibrarySubject(item.kind, item.id)
      if (previous) setStack((current) => [...current, previous])
      setSelected(next)
    } catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Unable to read this subject") }
    finally { setLoading(false) }
  }
  async function moreSubjects() {
    setLoading(true); setError("")
    try {
      const page = await searchCommonLibrary(kind, query, null, items.length)
      setItems((current) => [...current, ...page.items]); setHasMore(page.hasMore)
    } catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Unable to load more subjects") }
    finally { setLoading(false) }
  }
  async function moreChildren() {
    if (!selected) return
    const childKind = childKinds[selected.subject.kind]
    if (!childKind) return
    setLoading(true); setError("")
    try {
      const page = await searchCommonLibrary(childKind, "", selected.subject.id, selected.children.items.length)
      setSelected((current) => current?.subject.id === selected.subject.id
        ? { ...current, children: { items: [...current.children.items, ...page.items], hasMore: page.hasMore } } : current)
    } catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Unable to load more subjects") }
    finally { setLoading(false) }
  }
  async function moreWindows() {
    if (!selected) return
    setLoading(true); setError("")
    try {
      const next = await getCommonLibrarySubject(selected.subject.kind, selected.subject.id, selected.windows.items.length)
      setSelected((current) => current?.subject.id === selected.subject.id ? { ...current,
        windows: { ...next.windows, items: [...current.windows.items, ...next.windows.items] } } : current)
    } catch (caught: unknown) { setError(caught instanceof Error ? caught.message : "Unable to load more windows") }
    finally { setLoading(false) }
  }
  async function refreshSelected() {
    if (!selected) return
    const next = await getCommonLibrarySubject(selected.subject.kind, selected.subject.id)
    setSelected((current) => current?.subject.id === selected.subject.id ? next : current)
  }
  function search(event: FormEvent<HTMLFormElement>) { event.preventDefault(); setQuery(input.trim()) }
  const nameKey = (item: CommonSubject) => `${item.kind}:${item.name.normalize("NFD").toLocaleLowerCase()}`
  const nameCounts = new Map<string, number>()
  for (const item of items) nameCounts.set(nameKey(item), (nameCounts.get(nameKey(item)) ?? 0) + 1)

  return <section className="canonical-reference-browser">
    <h4>{t("Common reference identities")}</h4>
    <p>{t("Browse the common SQL reference independently of any cellar. Draft windows are not published advice.")}</p>
    {error ? <Notice role="alert" tone="warning">{error}</Notice> : null}
    {selected ? <>
      <button type="button" disabled={loading} onClick={() => {
        const previous = stack.at(-1)
        if (previous) { setStack((current) => current.slice(0, -1)); void open(previous) }
        else setSelected(null)
      }}>{t(stack.length ? "Back to previous subject" : "Back to search")}</button>
      <h5>{selected.subject.name}</h5>
      <p>{t(kindLabels[selected.subject.kind])}{selected.subject.detail ? ` · ${selected.subject.detail}` : ""}</p>
      {selected.aliases.length ? <p>{t("Also known as")}: {selected.aliases.join(" · ")}</p> : null}
      {selected.children.items.length ? <>
        <h5>{t("Related identities")}</h5>
        <ul className="drinking-window-review-list">{selected.children.items.map((child) => <li key={child.id}>
          <button type="button" disabled={loading} onClick={() => void open(child, selected.subject)}>{child.name}</button>
          <small>{t(kindLabels[child.kind])}{child.detail ? ` · ${child.detail}` : ""}</small>
        </li>)}</ul>
        {selected.children.hasMore ? <button type="button" disabled={loading} onClick={() => void moreChildren()}>{t("Show more related identities")}</button> : null}
      </> : null}
      <CommonFactsPanel key={`${selected.subject.kind}:${selected.subject.id}`} subject={selected.subject} isOnline={isOnline}
        onRevisionPrepared={onRevisionPrepared} focusFactId={initialTask?.subjectId === selected.subject.id ? initialTask.id : undefined} />
      <h5>{t("Drinking windows for this subject")}</h5>
      <p>{t("Published reference")}: {selected.windows.publishedCount} · {t("Changes in preparation")}: {selected.windows.draftCount}</p>
      {(["active", "draft"] as const).map((status) => {
        const rows = selected.windows.items.filter((row) => row.versionStatus === status)
        return rows.length ? <div key={status}><h6>{t(status === "active" ? "Published reference" : "Changes in preparation")}</h6>
          <WindowList rows={rows} isOnline={isOnline} onChanged={refreshSelected} onRevisionPrepared={onRevisionPrepared} /></div> : null
      })}
      {!selected.windows.items.length ? <p>{t("No window is recorded for this subject in the displayed versions.")}</p> : null}
      {selected.windows.hasMore ? <button type="button" disabled={loading} onClick={() => void moreWindows()}>{t("Show more windows")}</button> : null}
    </> : <>
      <form onSubmit={search} className="shared-profile-library__filters">
        <label>{t("Search common identities")}<input value={input} maxLength={100} onChange={(event) => setInput(event.target.value)} /></label>
        <label>{t("Reference type")}<select value={kind} onChange={(event) => setKind(event.target.value as CommonSearchKind)}>
          <option value="all">{t("All identities")}</option>
          {(Object.keys(kindLabels) as CommonSubjectKind[]).map((value) => <option key={value} value={value}>{t(kindLabels[value])}</option>)}
        </select></label>
        <button type="submit" disabled={!isOnline || loading}>{t("Search")}</button>
      </form>
      <ul className="drinking-window-review-list">{items.map((item) => <li key={`${item.kind}:${item.id}`}>
        <button type="button" disabled={loading} onClick={() => void open(item)}>{item.name}</button>
        <small>{t(kindLabels[item.kind])}{item.detail ? ` · ${item.detail}` : ""}</small>
        {(nameCounts.get(nameKey(item)) ?? 0) > 1
          ? <small>{t("Same name: check the associated wines before choosing")}</small> : null}
      </li>)}</ul>
      {loading ? <p role="status">{t("Loading common library…")}</p> : null}
      {!items.length && !error && !loading ? <p>{t("No common identity matches this search.")}</p> : null}
      {hasMore ? <button type="button" disabled={loading} onClick={() => void moreSubjects()}>{t("Show more identities")}</button> : null}
    </>}
  </section>
}
