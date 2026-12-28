import { useCallback, useLayoutEffect, useMemo, useRef, useState, type ReactNode } from "react"
import { formatLocalizedDate } from "../i18n/formatting"
import { useLanguage } from "../i18n/useLanguage"
import { useLibrary } from "./useLibrary"
import {
  SnapshotContext, emptySnapshot, maturityLabel, maturitySourceLabel, useMaturityDate, useMaturitySnapshot,
  type Decision, type Snapshot,
} from "./useMaturity"
import "./MaturityBadge.css"

// Mounted inside the authenticated household and keyed by user, household and
// role. A signed-out user leaves no personal recommendations in browser storage.
export function MaturityScope({ children }: { children: ReactNode }) {
  const [snapshot, save] = useState<Snapshot | null>(null)
  const [revision, setRevision] = useState(0)
  const sequence = useRef(0)
  const beginRead = useCallback(() => ++sequence.current, [])
  const inputs = useRef(new Map<string, string | null>())
  const forgetWines = useCallback((identity: string, ids: string[], readTicket?: number) => {
    const ticket = readTicket ?? beginRead()
    save((previous) => {
      const current = previous?.identity === identity ? previous : emptySnapshot(identity, previous?.barrier ?? 0)
      const rows = new Map(current.rows)
      const reads = new Map(current.reads)
      for (const id of ids) {
        if ((reads.get(id) ?? 0) > ticket) continue
        rows.delete(id)
        // Keep a fence even if this wine's first response is still in flight.
        reads.set(id, ticket)
      }
      return { ...current, rows, reads }
    })
  }, [beginRead])
  const observe = useCallback((identity: string, wines: ReadonlyMap<string, string | null>) => {
    const changed: string[] = []
    for (const [id, key] of wines) {
      if (inputs.current.has(id) && inputs.current.get(id) !== key) changed.push(id)
      inputs.current.set(id, key)
    }
    if (changed.length) forgetWines(identity, changed)
  }, [forgetWines])
  const invalidate = useCallback(() => {
    const barrier = beginRead()
    save((previous) => emptySnapshot(previous?.identity ?? "", barrier))
    setRevision((value) => value + 1)
  }, [beginRead])
  const date = useMaturityDate()
  const previousDate = useRef(date)
  useLayoutEffect(() => {
    if (previousDate.current !== date) {
      previousDate.current = date
      invalidate()
    }
  }, [date, invalidate])
  const value = useMemo(() => ({ snapshot, save, revision, beginRead, invalidate, observe, forgetWines }),
    [snapshot, revision, beginRead, invalidate, observe, forgetWines])
  return <SnapshotContext.Provider value={value}>{children}</SnapshotContext.Provider>
}

// One explanation per list, not a technical warning on every bottle.
export function MaturityAccessNotice() {
  const { t } = useLanguage()
  const { online, limited, refresh } = useLibrary()
  if (!online || !limited) return null
  return <details>
    <summary>{t("Maturity guidance is temporarily unavailable.")} {t("Details")}</summary>
    {t("Documentary authorization needs to be refreshed.")} {t("Retrying automatically")}
    <button type="button" onClick={refresh}>{t("Retry")}</button>
  </details>
}

// The details panel owns the RPC. The header observes the same decision,
// including while the panel is collapsed or the phone is disconnected.
export function WineMaturitySummary({ householdId, userId, wineId, isOnline }: {
  householdId: string; userId: string; wineId: string; isOnline: boolean
}) {
  const { t } = useLanguage()
  const cached = useMaturitySnapshot(householdId, userId).cached.get(wineId)
  const library = useLibrary()
  const sourcesCurrent = isOnline && library.authorizationCurrent !== false && !library.limited
  const item = sourcesCurrent || cached?.offlineAllowed === true ? cached : undefined
  const start = item?.bestStartYear
  const end = item?.bestEndYear
  return <div className="wine-maturity-summary">
    <MaturityBadge item={item} isOnline={sourcesCurrent} />
    {start != null && end != null && <span>
      {t(item?.effectiveSource === "manual" ? "Manual optimum" : "Estimated optimum")}{" "}
      {start === end ? start : `${start}–${end}`}
    </span>}
  </div>
}

export function MaturityBadge({ item, isOnline = true, loading, error, dinner }: {
  item?: Decision | null
  isOnline?: boolean
  loading?: boolean
  error?: boolean
  dinner?: boolean
}) {
  const { language, t } = useLanguage()
  const library = useLibrary()
  const sourcesCurrent = isOnline && library.authorizationCurrent !== false && !library.limited
  const row = error || (!sourcesCurrent && (!item?.asOfDate || item.offlineAllowed !== true)) ? undefined : item
  const state = row?.state ?? (row ? "unknown" : "pending")
  const label = t(row ? maturityLabel(row, dinner)
    : error || library.limited ? "Guidance unavailable"
    : loading || (isOnline && library.authorizationCurrent === false) ? "Loading guidance…"
    : isOnline ? "Window unknown" : "Guidance pending")
  const source = maturitySourceLabel(row?.effectiveSource)
  const description = row?.state || row?.optimumOnly
    ? [source ? t(source) : "", row.firstTrialYear, `${row.bestStartYear}–${row.bestEndYear}`].filter(Boolean).join(" · ")
    : library.limited ? t("Documentary authorization needs to be refreshed.") : undefined
  return <span className={`maturity-dot maturity-dot--${state}`} title={description}
    data-source={row?.effectiveSource} data-as-of={row?.asOfDate}>
    {label}
    {!sourcesCurrent && row?.asOfDate ? <time dateTime={row.asOfDate}>
      {formatLocalizedDate(`${row.asOfDate}T12:00:00`, language)}
    </time> : null}
  </span>
}
