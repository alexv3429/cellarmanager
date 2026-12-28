import { useMemo, useState } from "react"
import { formatWineVolume } from "../data/wineCatalog"
import type { MaturityOverviewItem } from "../data/wineMaturity"
import { stockBreakdown } from "./StockBreakdown"
import { ownedQuantity, type ProjectedHolding } from "../data/inventoryProjection"
import { formatLocalizedNumber } from "../i18n/formatting"
import { useLanguage } from "../i18n/useLanguage"
import { CellarPicker } from "./CellarPicker"
import { useDinner } from "./DinnerContext"
import { MaturityAccessNotice, MaturityBadge } from "./MaturityBadge"
import { maturitySourceLabel, useMaturityOverview } from "./useMaturity"
import { Notice } from "./Notice"
import { useCellarStock } from "./useCellarStock"

const groups = ["ready", "assess-now", "assess", "hold", "unknown", "pending"] as const
const labels = {
  ready: "At its best",
  "assess-now": "Past estimated optimum",
  assess: "Worth trying",
  hold: "Wait to open",
  unknown: "Window unknown",
  pending: "Guidance pending",
}
type Group = typeof groups[number]

type TrackedWine = {
  wine: ProjectedHolding
  quantity: number
  positions: string[]
  maturity?: MaturityOverviewItem
  group: Group
}

export function MaturityTracker({ householdId, userId, canManageInventory, isOnline, onOpenWine }: {
  householdId: string
  userId: string
  canManageInventory: boolean
  isOnline: boolean
  onOpenWine: (wineId: string) => void
}) {
  const { t, language } = useLanguage()
  const { cellarIds } = useDinner()
  const { holdings, wines: catalog, locationsById, allLocationsById, isLoading, error: stockError } = useCellarStock(householdId, canManageInventory)
  const { maturityByWineId, loading, error, refresh } =
    useMaturityOverview(householdId, isOnline, userId, { wines: catalog, holdings, isLoading })
  const [selected, setSelected] = useState<Group | "all">("all")
  const [limit, setLimit] = useState(20)
  const { wines, counts } = useMemo(() => {
    const byId = new Map<string, TrackedWine>()
    const counts = new Map<Group | "all", number>()
    for (const holding of holdings) {
      const location = (allLocationsById ?? locationsById).get(holding.location_id)
      if (!location || holding.household_id !== householdId || location.household_id !== householdId ||
        ownedQuantity(holding) <= 0 || (cellarIds.length && !cellarIds.includes(location.cellar_id))) continue

      const maturity = maturityByWineId.get(holding.wine_id)
      const group = !maturity ? "pending" : maturity.state === "priority" ? "assess-now" : maturity.state ?? "unknown"
      const entry: TrackedWine = byId.get(holding.wine_id) ?? {
        wine: holding, quantity: 0, positions: [], maturity, group,
      }
      const quantity = ownedQuantity(holding)
      entry.quantity += quantity
      entry.positions.push([`${location.cellar_name} · ${location.code} × ${quantity}`,
        stockBreakdown(holding, language, t)].filter(Boolean).join(" · "))
      counts.set(group, (counts.get(group) ?? 0) + quantity)
      counts.set("all", (counts.get("all") ?? 0) + quantity)
      byId.set(holding.wine_id, entry)
    }
    const wines = [...byId.values()].sort((a, b) =>
      groups.indexOf(a.group) - groups.indexOf(b.group) ||
      (a.maturity?.bestEndYear ?? Infinity) - (b.maturity?.bestEndYear ?? Infinity) ||
      a.wine.producer.localeCompare(b.wine.producer, language) ||
      a.wine.cuvee.localeCompare(b.wine.cuvee, language) ||
      a.wine.wine_id.localeCompare(b.wine.wine_id))
    return { wines, counts }
  }, [holdings, locationsById, allLocationsById, householdId, cellarIds, maturityByWineId, language, t])
  // A selected group can disappear after opening the last bottle.
  const active = counts.has(selected) ? selected : "all"
  const visible = active === "all" ? wines : wines.filter((entry) => entry.group === active)
  const number = (quantity: number) => formatLocalizedNumber(quantity, language)

  return <section className="maturity-tracker" aria-label={t("Maturity tracking")}>
    <CellarPicker locations={[...locationsById.values()]} onChange={() => { setSelected("all"); setLimit(20) }} />
    <MaturityAccessNotice />
    {error ? <Notice role="alert" tone="warning">
      {t("Maturity guidance is temporarily unavailable.")} <button type="button" onClick={refresh}>{t("Retry")}</button>
    </Notice> : null}
    {stockError ? <Notice role="alert" tone="error">{t("Unable to read stock.")}</Notice>
      : isLoading ? <p role="status">{t("Loading…")}</p>
      : !wines.length ? <p>{t("No bottles here.")}</p>
      : <>
        <label>{t("When to drink")}
          <select value={active} onChange={(event) => {
            setSelected(event.target.value as Group | "all")
            setLimit(20)
          }}>
            <option value="all">{t("All maturity states")} · {number(counts.get("all") ?? 0)}</option>
            {groups.filter((group) => counts.has(group)).map((group) =>
              <option key={group} value={group}>{t(group === "pending" && isOnline ? (loading ? "Loading guidance…" : "Window unknown") : labels[group])} · {number(counts.get(group) ?? 0)}</option>)}
          </select>
        </label>
        <ul className="maturity-tracker__wines">
          {visible.slice(0, limit).map(({ wine, quantity, maturity, positions }) => {
            const source = maturitySourceLabel(maturity?.effectiveSource)
            return <li key={wine.wine_id}>
              <div>
                <button className="wine-detail-link" onClick={() => onOpenWine(wine.wine_id)} type="button">
                  {wine.producer} · {wine.cuvee}{wine.vintage === null ? "" : ` ${wine.vintage}`}
                </button>
                <strong>{number(quantity)} × {formatWineVolume(wine.format_ml)}</strong>
              </div>
              <small>{positions.join(" · ")}</small>
              <div>
                <MaturityBadge item={maturity} isOnline={isOnline} loading={loading} error={error} />
                {maturity?.state || maturity?.optimumOnly ? <small>
                  {source ? t(source) + " · " : ""}{maturity.firstTrialYear ?? t("First tasting unknown")} / {maturity.bestStartYear}–{maturity.bestEndYear}
                </small> : null}
              </div>
            </li>
          })}
        </ul>
        {visible.length > limit ? <button type="button" onClick={() => setLimit((value) => value + 20)}>
          {t("Show more wines")}
        </button> : null}
      </>}
  </section>
}
