import {
  createContext, useCallback, useContext, useEffect, useLayoutEffect, useMemo, useRef, useState,
  type Dispatch, type SetStateAction,
} from "react"
import type { WineCatalogEntry } from "../data/wineCatalog"
import { matchesDisplayedWine } from "../data/wineIdentityGuard"
import { ownedQuantity, type ProjectedHolding } from "../data/inventoryProjection"
import { useLibrary } from "./useLibrary"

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
  observe: (identity: string, wines: ReadonlyMap<string, string | null>) => void
  forgetWines: (identity: string, ids: string[], ticket?: number) => void
  save: Dispatch<SetStateAction<Snapshot | null>>
} | null>(null)

export function useMaturityRevision() {
  return useContext(SnapshotContext)?.revision ?? 0
}

const empty = new Map<string, MaturityOverviewItem>()
const standalone = () => 0

type Wine = Omit<WineCatalogEntry, "household_id">
type InventoryInputs = {
  wines?: readonly Wine[]
  holdings?: readonly ProjectedHolding[]
  isLoading?: boolean
}
const noWines: Wine[] = []

// These fields are present on both the balance and the catalogue row.
function bottleInputs(wine: Omit<Wine, "id">) {
  return [wine.producer, wine.cuvee, wine.vintage, wine.format_ml,
    wine.color, wine.sweetness_category, wine.appellation, wine.area]
}

// The catalogue can change without a new wine ID or a stock movement.
// Compare the local rows already used by the screen, before the next paint.
export function useMaturityWines(
  householdId: string, userId: string | undefined, { wines = noWines, holdings, isLoading }: InventoryInputs,
  isOnline?: boolean,
) {
  const { observe, forgetWines } = useContext(SnapshotContext) ?? {}
  const { wines: evidence, maturity_versions: adviceVersions, identity_tokens: identityTokens } = useLibrary()
  const identity = JSON.stringify([userId, householdId])
  const inputs = useMemo(() => {
    const keys = new Map<string, string | null>()
    if (isLoading) return keys
    const bottles = new Map<string, Wine>()
    for (const wine of wines) {
      bottles.set(wine.id, wine)
      keys.set(wine.id, JSON.stringify([...bottleInputs(wine), wine.classification, wine.wine_reference_type,
        wine.wine_reference_id, wine.country, wine.vineyard, wine.grape_composition,
        wine.alcohol_percent, wine.merged_into_wine_id, evidence[wine.id]?.version, adviceVersions?.[wine.id], identityTokens?.[wine.id]]))
    }
    // PowerSync may publish the two queries in either order. Do not attach
    // advice to a mixed version of a bottle while they are converging.
    for (const row of holdings ?? []) {
      if (row.authoritative_quantity <= 0 && ownedQuantity(row) <= 0) continue
      const catalog = bottles.get(row.wine_id)
      if (!catalog) keys.set(row.wine_id, JSON.stringify([...bottleInputs(row), evidence[row.wine_id]?.version, adviceVersions?.[row.wine_id]]))
      else {
        const values = bottleInputs(catalog)
        if (bottleInputs(row).some((value, i) => (value ?? null) !== (values[i] ?? null))) keys.set(row.wine_id, null)
      }
    }
    return keys
  }, [wines, holdings, isLoading, evidence, adviceVersions, identityTokens])
  useLayoutEffect(() => { observe?.(identity, inputs) }, [observe, identity, inputs])
  // Keep the dated offline advice until reconnecting. While the library and
  // the fresh reads are in flight, it must not appear as a current decision.
  const previousOnline = useRef(isOnline)
  useLayoutEffect(() => {
    if (isOnline && previousOnline.current === false) {
      const linked = [...inputs.keys()].filter((id) => evidence[id] || adviceVersions?.[id])
      if (linked.length) forgetWines?.(identity, linked)
    }
    previousOnline.current = isOnline
  }, [isOnline, identity, inputs, evidence, adviceVersions, forgetWines])
  return { inputs, forgetWine: (id: string) => forgetWines?.(identity, [id]) }
}

export function emptySnapshot(identity: string, barrier: number): Snapshot {
  return { identity, rows: new Map(), reads: new Map(), barrier, lastRead: barrier }
}

export function accessDenied(error: unknown) {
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
  const forgetWines = scope?.forgetWines
  const forget = useCallback((ids: string[], ticket?: number) => forgetWines?.(identity, ids, ticket), [forgetWines, identity])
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
    forget,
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
    let timer: number
    const update = () => {
      setDate(today())
      window.clearTimeout(timer)
      const now = new Date()
      const next = Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate() + 1)
      timer = window.setTimeout(update, Math.max(1, next - now.getTime() + 1))
    }
    update()
    window.addEventListener("focus", update)
    document.addEventListener("visibilitychange", update)
    return () => {
      window.clearTimeout(timer)
      window.removeEventListener("focus", update)
      document.removeEventListener("visibilitychange", update)
    }
  }, [])
  return date
}

export function useMaturityOverview(
  householdId: string, isOnline: boolean, userId?: string, stock: InventoryInputs = {},
) {
  const { inputs } = useMaturityWines(householdId, userId, stock, isOnline)
  const library = useLibrary()
  const { identity_tokens: identityTokens } = library
  const sourcesCurrent = isOnline && library.authorizationCurrent !== false && !library.limited
  const currentInputs = useRef({ wines: stock.wines, identityTokens })
  currentInputs.current = { wines: stock.wines, identityTokens }
  const version = useMemo(() => stock.isLoading || [...inputs.values()].includes(null)
    ? null : JSON.stringify([...inputs]), [inputs, stock.isLoading])
  const { cached, shared, remember, forget, beginRead, rejectRead } = useMaturitySnapshot(householdId, userId)
  const [revision, setRevision] = useState(0)
  const refresh = useCallback(() => setRevision((value) => value + 1), [])
  const date = useMaturityDate()
  const settings = useMaturityRevision()
  const request = useMemo(() => ({ householdId, userId, isOnline: sourcesCurrent, revision, date, settings, version }),
    [householdId, userId, sourcesCurrent, revision, date, settings, version])
  const [resolved, setResolved] = useState<{
    request: typeof request
    rows: Map<string, MaturityOverviewItem> | null
    partialTicket?: number
  } | null>(null)

  useEffect(() => {
    if (!request.isOnline || request.version === null) return
    let cancelled = false
    const ticket = beginRead()
    let retry: number | undefined
    function receive(items: MaturityOverviewItem[], partial = false) {
      if (cancelled) return
      const { wines, identityTokens: tokens } = currentInputs.current
      const local = new Map((wines ?? []).map(wine => [wine.id, wine]))
      const verified = wines ? items.filter(item => {
        const wine = local.get(item.wineId)
        return wine && matchesDisplayedWine(wine as WineCatalogEntry, item.wineIdentity, item.wineEditToken, tokens?.[item.wineId])
      }) : items
      const safeIds = new Set(verified.map(item => item.wineId))
      const mismatched = items.filter(item => !safeIds.has(item.wineId)).map(item => item.wineId)
      // A checked page can invalidate cached advice even if later pages fail.
      // Fence older reads now; only commit replacements from a complete snapshot.
      if (mismatched.length) forget(mismatched, ticket)
      const rows = new Map(verified.map((item) => [item.wineId, item]))
      setResolved({ request, rows, partialTicket: partial ? ticket : undefined })
      if (!partial) remember(verified, ticket)
    }
    void getHouseholdMaturityOverview(request.householdId, undefined, {
      cancelled: () => cancelled, show: items => receive(items, true),
    }).then(items => receive(items)).catch((error: unknown) => {
      if (cancelled) return
      rejectRead(error, ticket)
      setResolved({ request, rows: null })
      if (!accessDenied(error)) retry = window.setTimeout(refresh, 10000)
    })
    return () => { cancelled = true; window.clearTimeout(retry) }
  }, [request, remember, forget, beginRead, rejectRead, refresh])

  const current = resolved?.request === request ? resolved : null
  const rows = current?.rows
  const fence = useContext(SnapshotContext)?.snapshot
  const visible = useMemo(() => {
    if (!sourcesCurrent) return new Map([...cached].filter(([, item]) => item.offlineAllowed === true))
    if (!current) return cached
    if (!rows) return empty
    if (!shared) return rows
    // Undated legacy SQL responses are usable online only.
    const result = new Map(cached)
    for (const [id, row] of rows) {
      if (!row.asOfDate && !result.has(id)) result.set(id, row)
      if (current.partialTicket && current.partialTicket > (fence?.barrier ?? 0) &&
          current.partialTicket > (fence?.reads.get(id) ?? 0) &&
          (cached.get(id)?.asOfDate ?? "") <= (row.asOfDate ?? "")) result.set(id, row)
    }
    return result
  }, [cached, sourcesCurrent, current, rows, shared, fence])
  return {
    maturityByWineId: visible,
    loading: sourcesCurrent && (current === null || current.partialTicket !== undefined),
    error: sourcesCurrent && current?.rows === null,
    refresh,
  }
}

export type Decision = Pick<MaturityOverviewItem, "offlineAllowed" | "asOfDate" | "asOfYear" | "effectiveSource" |
  "state" | "firstTrialYear" | "bestStartYear" | "bestEndYear" | "windowConflict" | "optimumOnly">

export function maturityLabel(item: Decision | undefined | null, dinner = false) {
  if (!item) return "Guidance pending"
  if (item.windowConflict) return "Diverging opinions"
  if (item.optimumOnly && !item.state) return "First tasting unknown"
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
