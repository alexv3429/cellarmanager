import { appearanceLabel, wineAppearance } from "../data/wineAppearance"
import { ownedPositions } from "../data/ownedPositions"
import { StockBreakdown } from "./StockBreakdown"
import { WineIdentity } from "./WineIdentity"
import { useQuery } from "@powersync/react"
import { useMemo, useState } from "react"

import { matchesSearch } from "../data/searchFilters"
import { formatWineVolume } from "../data/wineCatalog"
import { MaturityAccessNotice, MaturityBadge } from "./MaturityBadge"
import { useMaturityOverview } from "./useMaturity"
import { CellarPicker } from "./CellarPicker"
import { useDinner } from "./DinnerContext"
import { Notice } from "./Notice"
import { useLanguage } from "../i18n/useLanguage"
import { formatLocalizedNumber } from "../i18n/formatting"

export interface MemberCellarRow {
  id: string
  producer: string
  cuvee: string
  vintage: number | null
  color: string
  sweetness_category?: string | null
  appellation: string | null
  area: string | null
  format_ml: number
  quantity: number
  available_quantity?: number
  away_quantity?: number
  transit_quantity?: number
  held_quantity?: number
  cellar_id: string | null
  cellar_name: string | null
  location_code: string | null
}

// Authoritative synchronized stock only. A former Owner's pending writes do
// not become apparent stock in the Member's read-only view.
const CELLAR_QUERY = `
  with holdings_by_origin as (${ownedPositions})
  select w.id, w.producer, w.cuvee, w.vintage, w.color, w.sweetness_category,
    w.country, w.classification, w.vineyard, w.grape_composition,
    w.alcohol_percent, w.wine_reference_type, w.wine_reference_id,
    w.appellation, w.area, w.format_ml, coalesce(h.quantity, 0) as quantity,
    h.available_quantity, h.away_quantity, h.transit_quantity, h.held_quantity,
    c.id as cellar_id, c.name as cellar_name, l.code as location_code
  from wines w
  left join holdings_by_origin h on h.wine_id = w.id and h.household_id = w.household_id
  left join locations l on l.id = h.location_id
  left join cellars c on c.id = l.cellar_id
  where w.household_id = ? and w.merged_into_wine_id is null
  order by w.producer, w.cuvee, w.vintage, c.name, l.code
`

export function MemberCellarView({ userId, householdId, isOnline, onOpenWine }: {
  userId?: string
  householdId: string
  isOnline: boolean
  onOpenWine: (wineId: string) => void
}) {
  const { language, t } = useLanguage()
  const { data: rows, isLoading, error } = useQuery<MemberCellarRow>(CELLAR_QUERY, [householdId])
  const [search, setSearch] = useState("")
  const [color, setColor] = useState("")
  const { cellarIds } = useDinner()
  const [includeEmpty, setIncludeEmpty] = useState(false)
  const [visibleLimit, setVisibleLimit] = useState(30)
  const { maturityByWineId, loading, error: adviceError } =
    useMaturityOverview(householdId, isOnline, userId, { wines: rows, isLoading })

  const wines = useMemo(() => {
    const grouped = new Map<string, { wine: MemberCellarRow; quantity: number; positions: MemberCellarRow[] }>()
    for (const row of rows) {
      if (cellarIds.length && (!row.cellar_id || !cellarIds.includes(row.cellar_id))) continue
      const entry = grouped.get(row.id) ?? { wine: row, quantity: 0, positions: [] }
      entry.quantity += Number(row.quantity)
      if (row.quantity > 0) entry.positions.push(row)
      grouped.set(row.id, entry)
    }
    return [...grouped.values()]
  }, [rows, cellarIds])
  const cellars = rows.flatMap((row) => row.cellar_id && row.cellar_name
    ? [{ cellar_id: row.cellar_id, cellar_name: row.cellar_name }] : [])
  const visible = wines.filter(({ wine, quantity, positions }) =>
    (includeEmpty || quantity > 0) && (!color || wine.color === color) &&
    matchesSearch([wine.producer, wine.cuvee, wine.appellation, wine.area, wine.vintage ?? "NV", wine.color, appearanceLabel(wineAppearance(wine), t), formatWineVolume(wine.format_ml), wine.format_ml, ...positions.map((position) => `${position.cellar_name} ${position.location_code}`)], search),
  )

  return (
    <main className="member-cellar">
      <header className="dinner-heading"><h1>{t("My cellar")}</h1><small>{t("Read only")}</small></header>
      <section aria-label={t("Filter cellar")} className="member-cellar__filters">
        <label>{t("Search wines")}<input type="search" value={search} placeholder={t("Producer, cuvée, appellation…")}
            onChange={(event) => { setSearch(event.target.value); setVisibleLimit(30) }} />
        </label>
        <label>{t("Wine color")}<select value={color} onChange={(event) => { setColor(event.target.value); setVisibleLimit(30) }}>
            <option value="">{t("All colors")}</option>
            {[...new Set(rows.map((row) => row.color))].sort().map((value) => <option key={value} value={value}>{appearanceLabel(wineAppearance({ color: value }), t)}</option>)}
          </select>
        </label>
        <CellarPicker locations={cellars} onChange={() => setVisibleLimit(30)} />
        <label className="member-cellar__checkbox">
          <input type="checkbox" checked={includeEmpty}
            onChange={(event) => { setIncludeEmpty(event.target.checked); setVisibleLimit(30) }} />
          <span>{t("Include wines with no bottles")}</span>
        </label>
      </section>
      {error ? <Notice role="alert" tone="error">{t("Unable to load cellar data:")}{t(" ")}{String(error)}</Notice> : null}
      <MaturityAccessNotice />
      {!isOnline || adviceError ? <Notice tone="warning">{!isOnline ? t("Offline: showing synchronized cellar data. Reconnect for drinking advice.") : t("Drinking advice is temporarily unavailable. Wine details and stock remain available.")}</Notice> : null}
      <p role="status">{error ? t("Unable to read stock.") : isLoading ? t("Loading cellar…") : t("{value1} wine{value2} · {value3} bottles", { value1: formatLocalizedNumber(visible.length, language), value2: String(visible.length === 1 ? "" : "s"), value3: formatLocalizedNumber(visible.reduce((total, item) => total + item.quantity, 0), language) })}</p>
      {!error && !isLoading && !visible.length ? <p>{t("No wines match these filters.")}</p> : null}
      <div className="member-cellar__wines">
        {visible.slice(0, visibleLimit).map(({ wine, quantity, positions }) => {
          const advice = maturityByWineId.get(wine.id)
          return <article className="member-cellar__wine" key={wine.id}>
            <WineIdentity wine={wine} heading="h2" />
            <strong>{formatLocalizedNumber(quantity, language)}{t(" ")}{t("bottle")}{quantity === 1 ? "" : "s"}</strong>
            {positions.length ? <ul aria-label={t("Bottle locations")}>{positions.map((position, index) => <li key={index}>{position.cellar_name} / {position.location_code} · {formatLocalizedNumber(position.quantity, language)}{t(" ")}{t("bottle")}{position.quantity === 1 ? "" : "s"}
              <StockBreakdown row={{ ...position, quantity: position.available_quantity ?? position.quantity }} />
            </li>)}</ul> : <p>{t("No bottles currently in stock.")}</p>}
            <MaturityBadge item={advice} isOnline={isOnline} loading={loading} error={adviceError} />
            <button type="button" onClick={() => onOpenWine(wine.id)}>{t("View wine")}</button>
          </article>
        })}
      </div>
      {visible.length > visibleLimit ? (
        <button type="button" onClick={() => setVisibleLimit((limit) => limit + 30)}>{t("Show more wines (")}{formatLocalizedNumber(visibleLimit, language)}{t(" ")}{t("of")}{t(" ")}{formatLocalizedNumber(visible.length, language)}{t("shown)")}</button>
      ) : null}
    </main>
  )
}
