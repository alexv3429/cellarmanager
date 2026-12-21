import { useEffect, useMemo, useState } from "react"
import { getWineLibraryKnowledge, type KnowledgeScope, type WineKnowledgeItem } from "../data/wineLibraryKnowledge"
import type { WineCatalogEntry } from "../data/wineCatalog"
import { useLanguage } from "../i18n/useLanguage"
import { useLibrary } from "./useLibrary"

interface Props { wine: WineCatalogEntry; isOnline: boolean; canCurate: boolean; canManageCellar?: boolean; onItems?: (items: WineKnowledgeItem[]) => void }

export function WineLibraryKnowledge({ wine, isOnline, canCurate, canManageCellar = false, onItems }: Props) {
  const { language, t } = useLanguage()
  const { version } = useLibrary()
  const [retry, setRetry] = useState(0)
  const request = useMemo(() => ({ wine, canCurate, canManageCellar, isOnline, version, retry }),
    [wine, canCurate, canManageCellar, isOnline, version, retry])
  const [reply, setReply] = useState<{
    request: typeof request
    data: Awaited<ReturnType<typeof getWineLibraryKnowledge>> | null
  }>()
  const current = reply?.request === request ? reply.data : undefined
  const { items = [], partial = false } = current ?? {}
  const failed = current === null

  useEffect(() => {
    onItems?.([])
    if (!request.isOnline) return
    let cancelled = false
    void getWineLibraryKnowledge(request.wine, request.canCurate, request.canManageCellar).then((data) => {
      if (cancelled) return
      setReply({ request, data })
      // Partial facts are useful context, but an incomplete read cannot
      // establish that a service suggestion is the only one in the dossier.
      onItems?.(data.partial ? data.items.filter((item) => !item.service && !item.dishKey) : data.items)
    }).catch(() => { if (!cancelled) setReply({ request, data: null }) })
    return () => { cancelled = true }
  }, [request, onItems])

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
  if (current === undefined) return <p role="status">{t("Loading shared wine knowledge…")}</p>
  const incomplete = failed || partial ? <p role="status">
    {failed ? t("Shared wine knowledge is temporarily unavailable.") : t("Some shared wine knowledge could not be loaded.")}{" "}
    <button type="button" onClick={() => setRetry((n) => n + 1)}>{t("Retry")}</button>
  </p> : null
  if (failed || !items.length) return incomplete
  const ordered = items.filter((item) => item.category !== "drinking-window-candidate" && item.category !== "editorial-service" && item.category !== "editorial-pairing" && item.category !== "Grape" &&
    !(item.category === "grapes" && (item.scope === "product" || item.scope === "release"))).sort((a, b) => {
    const rank = { release: 0, product: 1, producer: 2, appellation: 3, region: 4 }
    return Number(b.published) - Number(a.published) || rank[a.scope] - rank[b.scope]
  })
  if (!ordered.length) return incomplete
  const render = (item: WineKnowledgeItem, index: number) => <li key={`${item.scope}-${item.category}-${index}`}>
    <strong>{scopeLabel(item.scope)} · {categoryLabel(item.category)}</strong>
    {item.provisionalIdentity ? <> · <span>{t("Unconfirmed exact documentary match")}</span></> : null}
    {item.editorialShared ? <> · <span>{t("Shared editorial estimate")}</span></> : !item.published && item.reviewed ? <> · <span>{t("Reviewed, not published")}</span></> : null}
    <p>{item.text}</p>
    {item.sources.length ? <details><summary>{t("Sources")}</summary><ul>
      {item.sources.map((source, sourceIndex) => <li key={`${source.name}-${sourceIndex}`}>
        {source.url ? <a href={source.url} target="_blank" rel="noreferrer">{source.name}</a> : source.name}
      </li>)}
    </ul></details> : null}
  </li>
  const isServiceOrPairing = (item: WineKnowledgeItem) => ["service", "serving", "pairing", "pairing advice"].includes(item.category.toLowerCase())
  const published = ordered.filter((item) => item.published && !isServiceOrPairing(item))
  const editorial = ordered.filter((item) => !item.published && item.editorialShared && !isServiceOrPairing(item))
  const documentation = ordered.filter((item) => !item.published && !item.editorialShared && !isServiceOrPairing(item))
  const publishedAdvice = ordered.filter((item) => item.published && isServiceOrPairing(item))
  const editorialAdvice = ordered.filter((item) => !item.published && item.editorialShared && isServiceOrPairing(item))
  const documentedAdvice = ordered.filter((item) => !item.published && !item.editorialShared && isServiceOrPairing(item))
  const group = (title: string, entries: WineKnowledgeItem[]) => entries.length ? <div>
    <h4>{t(title)}</h4>
    <ul className="wine-library-knowledge__items">{entries.slice(0, 4).map(render)}</ul>
    {entries.length > 4 ? <details><summary>{t("More information")}</summary>
      <ul className="wine-library-knowledge__items">{entries.slice(4).map(render)}</ul>
    </details> : null}
  </div> : null
  return <div className="wine-library-knowledge">
    <h3>{t("About this wine")}</h3>
    {incomplete}
    {ordered.some((item) => item.language && item.language.toLowerCase().split("-")[0] !== language) ?
      <p>{t("Some information is shown in its original language because no translation is available.")}</p> : null}
    {group("Published reference", published)}
    {editorial.length || editorialAdvice.length || documentation.length || documentedAdvice.length ? <p>{t("Documentation is for context only; it is not an approved recommendation.")}</p> : null}
    {group("Shared editorial estimate", editorial)}
    {group("Unpublished documentation", documentation)}
    {publishedAdvice.length || editorialAdvice.length || documentedAdvice.length ? <div>
      <h4>{t("Serving and food pairing")}</h4>
      {group("Published reference", publishedAdvice)}
      {group("Shared editorial estimate", editorialAdvice)}
      {group("Unpublished documentation", documentedAdvice)}
    </div> : null}
  </div>
}
