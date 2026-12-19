import { useEffect, useMemo, useRef, useState } from "react"
import {
  initialBrowse, inventoryPageSize, matchesInventoryBrowseFilters,
  type InventoryBrowseFilters, type InventoryBrowseLocation, type InventoryReturn,
} from "../data/inventoryBrowsing"
import type { ProjectedHolding } from "../data/inventoryProjection"
import { getHouseholdMaturityOverview, type MaturityOverviewItem } from "../data/wineMaturity"
import { useLanguage } from "../i18n/useLanguage"

export function useInventoryBrowse(
  householdId: string,
  holdings: ProjectedHolding[],
  locations: ReadonlyMap<string, InventoryBrowseLocation>,
  isOnline: boolean,
  isLoading: boolean,
  returning?: InventoryReturn | null,
) {
  const { language, t } = useLanguage()
  const [browse, setBrowse] = useState(returning?.browse ?? initialBrowse)
  const restoreId = useRef(returning?.holdingId)
  const [overview, setOverview] = useState<Map<string, MaturityOverviewItem> | null>(null)
  const [failed, setFailed] = useState(false)
  const ready = browse.ready && isOnline

  if (browse.ready && !isOnline) {
    setBrowse({ ...browse, ready: false })
    setOverview(null)
  }

  function update(patch: Partial<InventoryBrowseFilters>) {
    restoreId.current = undefined
    if (patch.ready !== undefined) setOverview(null)
    setBrowse((current) => ({ ...current, ...patch, limit: inventoryPageSize }))
    setFailed(false)
  }

  // Local browsing never waits for the household's online advice.
  useEffect(() => {
    if (!ready) return
    let cancelled = false
    void getHouseholdMaturityOverview(householdId).then((items) => {
      if (!cancelled) setOverview(new Map(items.map((item) => [item.wineId, item])))
    }).catch(() => {
      if (cancelled) return
      setFailed(true)
      setBrowse((current) => ({ ...current, ready: false }))
    })
    return () => { cancelled = true }
  }, [ready, householdId])

  const { search, color, cellarIds, locationId, order } = browse
  const matching = useMemo(() => {
    const collator = new Intl.Collator(language, { numeric: true, sensitivity: "base" })
    const filtered = holdings.filter((row) => matchesInventoryBrowseFilters(
      row, locations.get(row.location_id), { search, cellarIds, locationId, color }, t(row.color),
    ))
    if (order === "vintage") filtered.sort((a, b) => (a.vintage ?? Infinity) - (b.vintage ?? Infinity))
    if (order === "quantity") filtered.sort((a, b) => b.quantity - a.quantity)
    if (order === "location") filtered.sort((a, b) =>
      collator.compare(locations.get(a.location_id)?.cellar_name ?? "", locations.get(b.location_id)?.cellar_name ?? "") ||
      collator.compare(a.location_code, b.location_code))
    return filtered
  }, [holdings, locations, language, t, search, color, cellarIds, locationId, order])

  const visible = useMemo(() => {
    if (!ready || !overview) return matching
    const results = matching.filter((row) => {
      const state = overview.get(row.wine_id)?.state
      return row.quantity > 0 && (state === "ready" || state === "priority" || state === "assess-now")
    })
    if (order === "wine") results.sort((a, b) =>
      (overview.get(b.wine_id)?.urgencyScore ?? 0) - (overview.get(a.wine_id)?.urgencyScore ?? 0))
    return results
  }, [matching, ready, overview, order])

  const waiting = ready && overview === null
  useEffect(() => {
    if (isLoading || waiting || !restoreId.current) return
    const id = restoreId.current
    const frame = requestAnimationFrame(() => {
      restoreId.current = undefined
      const link = document.getElementById("inventory-wine-" + id)
      if (!link || (document.activeElement !== document.body && document.activeElement?.id !== "main-content")) return
      link.focus({ preventScroll: true })
      link.scrollIntoView?.({ block: "center" })
    })
    return () => cancelAnimationFrame(frame)
  }, [isLoading, waiting])

  return {
    browse, update, visible, ready, waiting, failed,
    overview: ready ? overview : null,
    more: () => setBrowse((current) => ({ ...current, limit: current.limit + inventoryPageSize })),
  }
}
