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
  reads: Map<string, number>
  barrier: number
  lastRead: number
}

export const SnapshotContext = createContext<{
  snapshot: Snapshot | null
  revision: number
  beginRead: () => number
  invalidate: () => void
  save: Dispatch<SetStateAction<Snapshot | null>>
} | null>(null)

export function useMaturityRevision() {
  return useContext(SnapshotContext)?.revision ?? 0
}

const empty = new Map<string, MaturityOverviewItem>()
const standalone = () => 0

export function emptySnapshot(identity: string, barrier: number): Snapshot {
  return { identity, rows: new Map(), reads: new Map(), barrier, lastRead: barrier }
}

function accessDenied(error: unknown) {
  const reason = error instanceof Error && error.cause ? error.cause : error
  const code = typeof reason === "object" && reason && "code" in reason ? reason.code : undefined
  if (["42501", "28000", "PGRST301", "PGRST302", "PGRST303", "401", "403"].includes(String(code))) return true
  // Older RPC clients return only the message of the membership check.
  return error instanceof Error &&
    /access denied|permission denied|not a member|membership is required|authentication is required|jwt expired|forbidden|unauthorized/i.test(error.message)
}

export function useMaturitySnapshot(householdId: string, userId?: string) {
  const scope = useContext(SnapshotContext)
  const identity = JSON.stringify([userId, householdId])
  const save = scope?.save
  const beginRead = scope?.beginRead ?? standalone
  // The SQL decision date cannot order two requests made on the same day.
  // Stamp at dispatch, then merge by wine, so a large late page cannot undo
  // a newer detail or pairing, but can still fill other wines in the cellar.
  const remember = useCallback((items: MaturityOverviewItem[], ticket: number) => {
    save?.((previous) => {
      if (previous && ticket <= previous.barrier) return previous
      const current = previous?.identity === identity ? previous : emptySnapshot(identity, previous?.barrier ?? 0)
      const rows = new Map(current.rows)
      const reads = new Map(current.reads)
      let updated = false
      for (const item of items) {
        const { wineId, asOfDate } = item
        if (!asOfDate || (reads.get(wineId) ?? 0) >= ticket ||
            (rows.get(wineId)?.asOfDate ?? "") > asOfDate) continue
        rows.set(wineId, item)
        reads.set(wineId, ticket)
        updated = true
      }
      return updated ? { ...current, rows, reads, lastRead: Math.max(current.lastRead, ticket) } : previous
    })
  }, [identity, save])
  const rememberWine = useCallback((item: MaturityOverviewItem, ticket = beginRead()) => {
    remember([item], ticket)
  }, [beginRead, remember])
  const rejectRead = useCallback((error: unknown, ticket: number) => {
    // A disconnected or incomplete read does not revoke a valid decision.
    // A membership denial does, including requests already in flight.
    if (!accessDenied(error)) return
    const barrier = beginRead()
    save?.((previous) => previous && previous.lastRead > ticket
      ? previous : emptySnapshot(identity, barrier))
  }, [beginRead, identity, save])
  return {
    shared: Boolean(scope),
    cached: scope?.snapshot?.identity === identity ? scope.snapshot.rows : empty,
    beginRead,
    remember,
    rememberWine,
    rejectRead,
    invalidate: scope?.invalidate ?? standalone,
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
  const { cached, shared, remember, beginRead, rejectRead } = useMaturitySnapshot(householdId, userId)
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
    const ticket = beginRead()
    void getHouseholdMaturityOverview(request.householdId).then((items) => {
      if (cancelled) return
      const rows = new Map(items.map((item) => [item.wineId, item]))
      setResolved({ request, rows })
      remember(items, ticket)
    }).catch((error: unknown) => {
      if (cancelled) return
      rejectRead(error, ticket)
      setResolved({ request, rows: null })
    })
    return () => { cancelled = true }
  }, [request, remember, beginRead, rejectRead])

  const current = resolved?.request === request ? resolved : null
  const rows = current?.rows
  const visible = useMemo(() => {
    if (!isOnline) return cached
    if (!rows) return empty
    if (!shared) return rows
    // Undated legacy SQL responses are usable online only.
    const result = new Map(cached)
    for (const [id, row] of rows) if (!row.asOfDate && !result.has(id)) result.set(id, row)
    return result
  }, [cached, isOnline, rows, shared])
  return {
    maturityByWineId: visible,
    loading: isOnline && current === null,
    error: isOnline && current?.rows === null,
    refresh,
  }
}

export type Decision = Pick<MaturityOverviewItem, "asOfDate" | "asOfYear" | "effectiveSource" |
  "state" | "firstTrialYear" | "bestStartYear" | "bestEndYear">

export function maturityLabel(item: Decision | undefined | null, dinner = false) {
  if (!item) return "Guidance pending"
  switch (item.state) {
    case "hold": return "Wait to open"
    case "assess": return dinner ? "Worth trying now" : "Worth trying"
    case "ready":
      if (item.asOfYear === item.bestEndYear) {
        return item.firstTrialYear === item.bestEndYear ? "At its best this year" : "End of window"
      }
      return dinner ? "At its best tonight" : "At its best"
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
