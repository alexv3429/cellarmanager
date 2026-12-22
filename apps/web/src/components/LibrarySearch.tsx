import { useEffect, useRef, useState } from "react"
import { changeLibraryLink, readLibraryLink, searchLibrary, type DirectoryPage, type LibraryFact,
  type LibraryLink, type LibraryWine } from "../data/libraryDirectory"
import { appearanceLabel, wineAppearance } from "../data/wineAppearance"
import { formatWineVolume } from "../data/wineCatalog"
import { useLanguage } from "../i18n/useLanguage"
import { useLibrary } from "./useLibrary"
import "./Library.css"

function FactList({ facts }: { facts: LibraryFact[] }) {
  return facts.map((fact, i) => <p key={i}>{fact.text} <small>{fact.sources.map(s => s.title).join(" · ")}</small></p>)
}

function WineLine({ wine }: { wine: LibraryWine }) {
  const { t } = useLanguage()
  const vintage = wine.status === "non_vintage" ? t("Non-vintage") :
    wine.status === "unknown" ? t("Vintage not documented") : wine.vintage
  const type = appearanceLabel(wineAppearance({ color: wine.color }, wine.traits), t)
  return <>
    <strong>{wine.cuvee} · {vintage}</strong>
    <span>{wine.producer}</span>
    <small>{[wine.appellation, wine.classification, wine.area, type,
      wine.format_ml && formatWineVolume(wine.format_ml).replace(" ", "\u00a0"),
      wine.status === "not_produced" ? t("Not produced") : null].filter(Boolean).join(" · ")}</small>
  </>
}

type Bottle = { vintage?: number | null; color?: string | null; formatMl?: number }

function mismatch(row: LibraryWine, bottle: Bottle, t: (key: string) => string) {
  const known = wineAppearance({ color: bottle.color }).tint
  const proposed = wineAppearance({ color: row.color }, row.traits).tint
  if (known && proposed && known !== proposed) return t("Different color")
  if (bottle.formatMl && [row.format_ml, row.format_constraint_ml].some(ml => ml && ml !== bottle.formatMl)) {
    return t("Different format")
  }
  if (bottle.vintage && (row.status === "non_vintage" || (row.vintage && bottle.vintage !== row.vintage))) {
    return t("Different vintage")
  }
}

export function LibrarySearch({ householdId, vintage, color, formatMl, select, busy }: Bottle & {
  householdId: string; select?: (wine: LibraryWine) => void; busy?: boolean
}) {
  const { t } = useLanguage()
  const { version, online, authorizationCurrent, limited, refresh } = useLibrary()
  const available = online !== false && authorizationCurrent !== false && !limited
  const [rightsSession, setRightsSession] = useState({ available, epoch: 0 })
  if (rightsSession.available !== available) {
    setRightsSession({ available, epoch: rightsSession.epoch + (available ? 1 : 0) })
  }
  const [query, setQuery] = useState("")
  const [found, setFound] = useState<{ key: string; page: DirectoryPage } | null>(null)
  const [failed, setFailed] = useState(false)
  const [attempt, retry] = useState(0)
  const [offset, setOffset] = useState(0)
  const text = query.trim()
  const key = JSON.stringify([householdId, vintage, text, version, available, rightsSession.epoch])
  const page = available && found?.key === key ? found.page : null
  const start = page && offset === page.items.length && !page.complete ? offset : 0
  const prior = start ? page?.version : undefined
  useEffect(() => {
    if (!available || text.length < 2 || (page && !start)) return
    let cancelled = false
    const timer = window.setTimeout(() => {
      void searchLibrary(householdId, text, vintage, start, prior).then(next => {
        if (cancelled) return
        setFound({ key, page: start && page ? { ...next, items: [...page.items, ...next.items] } : next })
        setFailed(false)
      }).catch(() => { if (!cancelled) setFailed(true) })
    }, 140)
    return () => { cancelled = true; window.clearTimeout(timer) }
  }, [available, text, householdId, vintage, key, page, prior, start, attempt])

  return <section className="library-search">
    <input type="search" aria-label={t("Search the library")} maxLength={120}
      placeholder={t("Domain, cuvée or appellation")} value={query} onChange={event => {
        setQuery(event.target.value); setOffset(0); setFound(null); setFailed(false)
      }} />
    {text.length >= 2 && <div role="status">
      {!available ? <button type="button" onClick={refresh}>{t("Documentary authorization needs to be refreshed.")}</button>
        : failed ? <button type="button" onClick={() => { setOffset(0); setFound(null); setFailed(false); retry(n => n + 1) }}>
        {t("Incomplete search. Search again.")}</button>
        : !page ? t("Searching…") : !page.items.length && !page.places.length && page.complete ? t("No matching reference") : null}
    </div>}
    {page && <>
      {page.items.map((row, i) => {
        const reason = select && mismatch(row, { vintage, color, formatMl }, t)
        return <div className="library-line" key={i}>
          <div><WineLine wine={row} /></div>
          {select && row.status !== "not_produced" && (reason
            ? <small className="library-mismatch">{reason}</small>
            : <button type="button" disabled={busy} onClick={() => select(row)}>{t("Link")}</button>)}
        </div>
      })}
      <FactList facts={page.places} />
      {!page.complete && <button type="button" disabled={!!start} onClick={() => setOffset(page.items.length)}>
        {t("Show more results")}</button>}
    </>}
  </section>
}

export function LibraryWineLink({ householdId, wineId, vintage, color, formatMl, canLink, onChanged }: Bottle & {
  householdId: string; wineId: string; vintage: number | null; canLink: boolean; onChanged: () => void
}) {
  const { t } = useLanguage()
  const { refresh, version } = useLibrary()
  const [result, setResult] = useState<{ key: string; link: LibraryLink | null; incompatible?: boolean } | null>(null)
  const [busy, setBusy] = useState(false)
  const [retry, setRetry] = useState(0)
  const key = JSON.stringify([householdId, wineId, vintage, color, formatMl, version, retry])
  const link = result?.key === key ? result.link : null
  const error = result?.key === key && !link
  const sequence = useRef(0)
  useEffect(() => {
    const read = ++sequence.current
    let cancelled = false
    void readLibraryLink(wineId).then(next => {
      if (!cancelled && sequence.current === read) setResult({ key, link: next })
    }).catch(() => {
      if (!cancelled && sequence.current === read) setResult({ key, link: null })
    })
    return () => { cancelled = true }
  }, [wineId, key])

  async function change(wine: LibraryWine | null) {
    if (!link || busy) return
    const write = ++sequence.current
    setBusy(true)
    try {
      const updated = await changeLibraryLink(wineId, link.token, wine)
      if (sequence.current === write) setResult({ key, link: updated })
      onChanged()
      refresh()
    } catch (caught) {
      const cause = caught instanceof Error ? caught.cause : null
      const incompatible = !!cause && typeof cause === "object" && "code" in cause && cause.code === "22023"
      if (sequence.current === write) setResult({ key, link: null, incompatible })
    } finally { setBusy(false) }
  }

  const label = link?.status === "linked" ? t("Linked to library") :
    link?.status === "deferred" ? t("Identify later") : link?.status === "absent" ?
      t("No library link") : t("Library link unavailable")
  return <details className="wine-detail-facts library-link">
    <summary>{link || error ? label : t("Library")}</summary>
    {error && result.incompatible && <small role="alert">{t("This edition does not match the bottle.")}</small>}
    {error && <button type="button" onClick={() => setRetry(n => n + 1)}>
      {t("Reference unavailable or changed. Check again.")}</button>}
    {link && !error && <>
      {link.product && <div className="library-line"><div><WineLine wine={link.product} /></div></div>}
      <FactList facts={link.facts} />
      {Object.values(link.traits?.sources ?? {}).some(s => s.sources?.length) &&
        <p><small>{t("Wine characteristics")} · {[...new Set(Object.values(link.traits.sources ?? {})
          .flatMap(v => v.sources?.map(s => s.title) ?? []))].join(" · ")}</small></p>}
      {canLink && (link.status === "linked" || link.status === "unavailable"
        ? <button type="button" disabled={busy} onClick={() => change(null)}>{t("Detach from library")}</button>
        : <LibrarySearch householdId={householdId} vintage={vintage} color={color} formatMl={formatMl}
          select={change} busy={busy} />)}
    </>}
  </details>
}
