import {
  createContext, useCallback, useContext, useEffect, useMemo, useState,
  type Dispatch, type SetStateAction,
} from "react"

import {
  getHouseholdMaturityOverview,
  type DrinkingWindowSource, type MaturityOverviewItem,
} from "../data/wineMaturity"

export type Snapshot = {
  identity: string
  rows: Map<string, MaturityOverviewItem>
}

export const SnapshotContext = createContext<{
  snapshot: Snapshot | null
  revision: number
  invalidate: () => void
  save: Dispatch<SetStateAction<Snapshot | null>>
} | null>(null)

export function useMaturityRevision() {
  return useContext(SnapshotContext)?.revision ?? 0
}

const empty = new Map<string, MaturityOverviewItem>()

export function useMaturitySnapshot(householdId: string, userId?: string) {
  const scope = useContext(SnapshotContext)
  const identity = JSON.stringify([userId, householdId])
  const save = scope?.save
  const remember = useCallback((rows: Map<string, MaturityOverviewItem>) => {
    save?.({ identity, rows })
  }, [identity, save])
  const rememberWine = useCallback((item: MaturityOverviewItem) => {
    if (!item.asOfDate) return
    save?.((previous) => {
      const rows = new Map(previous?.identity === identity ? previous.rows : [])
      rows.set(item.wineId, item)
      return { identity, rows }
    })
  }, [identity, save])
  const clear = useCallback(() => save?.(null), [save])
  return {
    cached: scope?.snapshot?.identity === identity ? scope.snapshot.rows : empty,
    remember,
    rememberWine,
    clear,
    invalidate: scope?.invalidate ?? clear,
  }
}

function today() {
  return new Date().toISOString().slice(0, 10)
}

// Re-read at the UTC date boundary, including after a suspended phone resumes.
export function useMaturityDate() {
  const [date, setDate] = useState(today)
  useEffect(() => {
    const update = () => setDate(today())
    const timer = window.setInterval(update, 60_000)
    window.addEventListener("focus", update)
    document.addEventListener("visibilitychange", update)
    return () => {
      window.clearInterval(timer)
      window.removeEventListener("focus", update)
      document.removeEventListener("visibilitychange", update)
    }
  }, [])
  return date
}

export function useMaturityOverview(householdId: string, isOnline: boolean, userId?: string) {
  const { cached, remember, clear } = useMaturitySnapshot(householdId, userId)
  const [revision, setRevision] = useState(0)
  const refresh = useCallback(() => setRevision((value) => value + 1), [])
  const date = useMaturityDate()
  const settings = useMaturityRevision()
  const request = useMemo(() => ({ householdId, userId, isOnline, revision, date, settings }),
    [householdId, userId, isOnline, revision, date, settings])
  const [resolved, setResolved] = useState<{
    request: typeof request
    rows: Map<string, MaturityOverviewItem> | null
  } | null>(null)

  useEffect(() => {
    if (!request.isOnline) return
    let cancelled = false
    void getHouseholdMaturityOverview(request.householdId).then((items) => {
      if (cancelled) return
      const rows = new Map(items.map((item) => [item.wineId, item]))
      setResolved({ request, rows })
      remember(new Map([...rows].filter(([, item]) => item.asOfDate)))
    }).catch(() => {
      if (cancelled) return
      // An access denial must not be bypassed by going offline afterwards.
      clear()
      setResolved({ request, rows: null })
    })
    return () => { cancelled = true }
  }, [request, remember, clear])

  const current = resolved?.request === request ? resolved : null
  return {
    maturityByWineId: isOnline ? current?.rows ?? empty : cached,
    loading: isOnline && current === null,
    error: isOnline && current?.rows === null,
    refresh,
  }
}

export type Decision = Pick<MaturityOverviewItem, "asOfDate" | "asOfYear" | "effectiveSource" |
  "state" | "firstTrialYear" | "bestStartYear" | "bestEndYear">

export function maturityLabel(item: Decision | undefined | null) {
  if (!item) return "Guidance pending"
  switch (item.state) {
    case "hold": return "Wait to open"
    case "assess": return "Worth trying"
    case "ready":
      if (item.asOfYear === item.bestEndYear) {
        return item.firstTrialYear === item.bestEndYear ? "At its best this year" : "End of window"
      }
      return "At its best"
    case "priority":
    case "assess-now": return "Past estimated optimum"
    case null: return "Window unknown"
  }
}

export function maturitySourceLabel(source: DrinkingWindowSource | undefined) {
  switch (source) {
    case "manual": return "Manual window"
    case "cellar_producer": return "Cellar producer rule"
    case "reviewed_reference": return "Reviewed reference"
    case "editorial_estimate": return "Shared editorial estimate"
    case "model_estimate": return "Model estimate"
    default: return ""
  }
}
