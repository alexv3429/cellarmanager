import { useEffect, useState } from "react"
import { getWineLibraryKnowledge, type KnowledgeScope, type WineKnowledgeItem } from "../data/wineLibraryKnowledge"
import type { WineCatalogEntry } from "../data/wineCatalog"
import { useLanguage } from "../i18n/useLanguage"

interface Props { wine: WineCatalogEntry; isOnline: boolean; canCurate: boolean }

export function WineLibraryKnowledge({ wine, isOnline, canCurate }: Props) {
  const { language, t } = useLanguage()
  const [items, setItems] = useState<WineKnowledgeItem[]>([])
  const [loading, setLoading] = useState(false)
  const [failed, setFailed] = useState(false)
  const [partial, setPartial] = useState(false)

  useEffect(() => {
    setItems([]); setFailed(false); setPartial(false)
    if (!isOnline) { setLoading(false); return }
    let cancelled = false
    setLoading(true)
    void getWineLibraryKnowledge(wine, canCurate).then((result) => {
      if (!cancelled) { setItems(result.items); setPartial(result.partial) }
    }).catch(() => { if (!cancelled) setFailed(true) }).finally(() => { if (!cancelled) setLoading(false) })
    return () => { cancelled = true }
  }, [wine, isOnline, canCurate])

  function scopeLabel(scope: KnowledgeScope): string {
    switch (scope) {
      case "region": return t("Region")
      case "appellation": return t("Appellation")
      case "producer": return t("Producer")
      case "product": return t("Cuvée")
      case "release": return t("Vintage")
    }
  }
  function categoryLabel(category: string): string {
    const labels: Record<string, string> = { history: "History", terroir: "Terroir", vinification: "Winemaking",
      ageing: "Ageing", service: "Serving", pairing: "Pairing advice", style: "Wine style", grapes: "Grape",
      grape: "Grape", vintage: "Vintage", structure: "Wine style", acidity: "Acidity" }
    return t(labels[category.toLowerCase()] ?? category)
  }
  if (!isOnline) return <p className="wine-library-knowledge__note">{t("Connect to see shared wine knowledge.")}</p>
  if (loading) return <p role="status">{t("Loading shared wine knowledge…")}</p>
  if (failed) return <p role="status">{t("Shared wine knowledge is temporarily unavailable.")}</p>
  if (!items.length) return partial ? <p role="status">{t("Some shared wine knowledge could not be loaded.")}</p> : null
  const ordered = [...items].sort((a, b) => {
    const rank = { release: 0, product: 1, producer: 2, appellation: 3, region: 4 }
    return Number(b.published) - Number(a.published) || rank[a.scope] - rank[b.scope]
  })
  const render = (item: WineKnowledgeItem, index: number) => <li key={`${item.scope}-${item.category}-${index}`}>
    <strong>{scopeLabel(item.scope)} · {categoryLabel(item.category)}</strong>{" · "}
    <span>{item.published ? t("Published reference") : item.reviewed ? t("Reviewed, not published") : t("Unreviewed documentation")}</span>
    <p>{item.text}</p>
    {item.language && item.language.toLowerCase().split("-")[0] !== language ?
      <small>{t("No translation is available in your language. The original is shown.")}</small> : null}
    {item.sources.length ? <details><summary>{t("Sources")}</summary><ul>
      {item.sources.map((source, sourceIndex) => <li key={`${source.name}-${sourceIndex}`}>
        {source.url ? <a href={source.url} target="_blank" rel="noreferrer">{source.name}</a> : source.name}
      </li>)}
    </ul>{!item.published ? <small>{t("Source references and reuse rights may not yet be verified.")}</small> : null}</details> : null}
  </li>
  return <div className="wine-library-knowledge">
    <h3>{t("About this wine")}</h3>
    {partial ? <p role="status">{t("Some shared wine knowledge could not be loaded.")}</p> : null}
    {ordered.some((item) => !item.published) ? <p>{t("Documentation is for context only; it is not an approved recommendation.")}</p> : null}
    <ul className="wine-library-knowledge__items">{ordered.slice(0, 6).map(render)}</ul>
    {ordered.length > 6 ? <details><summary>{t("More information")}</summary>
      <ul className="wine-library-knowledge__items">{ordered.slice(6).map(render)}</ul>
    </details> : null}
  </div>
}
