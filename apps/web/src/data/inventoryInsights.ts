import { compensatedOperationIds } from "./inventoryHistory"
import { parseMovement, type InventoryOperation, type Movement as MovementOptions } from "./inventoryProjection"

export type InsightsPeriod = "30d" | "12m"

export interface InsightsOperationRow {
  household_id: string
  id?: string
  operation_type: InventoryOperation["operation_type"]
  movement?: string | MovementOptions | null
  quantity: number
  remove_reason: string | null
  status: string
  created_at_client: string
  received_at_server: string | null
  color?: string | null
  area?: string | null
}

export interface InsightsLegacyRow {
  household_id: string
  archive_source_sha256: string
  event_type: "OPENING_BALANCE" | "REMOVE"
  quantity: number
  remove_reason: string | null
  occurred_at: string
  color?: string | null
  area?: string | null
}

export interface InsightsStockRow {
  household_id: string
  quantity: number
  color: string | null
  area: string | null
}

export interface InsightsBreakdownRow {
  key: string
  label: string | null
  current: number
  added: number
  removed: number
}

export interface InsightsBucket {
  start: string
  end: string
  added: number
  removed: number
  consumed: number
  closingStock: number | null
}

export interface InventoryInsights {
  currentStock: number
  added: number
  removed: number
  consumed: number
  adjustments: number
  compensations: number
  net: number
  buckets: InsightsBucket[]
  stockHistoryAvailable: boolean
  byColor: InsightsBreakdownRow[]
  byRegion: InsightsBreakdownRow[]
}

interface Movement {
  at: number
  adjustment: number
  compensation: number
  added: number
  removed: number
  consumed: number
  color: string | null
  area: string | null
}

function breakdownKey(value: string | null | undefined): { key: string; label: string | null } {
  const label = value?.trim().replace(/\s+/gu, " ") ?? ""
  return { key: label.toLowerCase() || "__unknown__", label: label || null }
}

function addBreakdown(
  rows: Map<string, InsightsBreakdownRow>, value: string | null | undefined,
  field: "current" | "added" | "removed", quantity: number,
): void {
  const { key, label } = breakdownKey(value)
  const row = rows.get(key) ?? { key, label, current: 0, added: 0, removed: 0 }
  row[field] += quantity
  rows.set(key, row)
}

function sortedBreakdown(rows: Map<string, InsightsBreakdownRow>): InsightsBreakdownRow[] {
  return [...rows.values()].sort((left, right) =>
    right.current - left.current || (right.added + right.removed) - (left.added + left.removed) ||
    left.key.localeCompare(right.key))
}

function validQuantity(value: number): boolean {
  return Number.isSafeInteger(value) && value > 0
}

function validDate(value: string): number | null {
  const time = Date.parse(value)
  return Number.isFinite(time) ? time : null
}

function makeBuckets(period: InsightsPeriod, now: Date): InsightsBucket[] {
  const year = now.getUTCFullYear()
  const month = now.getUTCMonth()
  if (period === "12m") {
    return Array.from({ length: 12 }, (_, index) => ({
      start: new Date(Date.UTC(year, month - 11 + index, 1)).toISOString(),
      end: new Date(Date.UTC(year, month - 10 + index, 1)).toISOString(),
      added: 0, removed: 0, consumed: 0, closingStock: null,
    }))
  }
  const today = Date.UTC(year, month, now.getUTCDate())
  return Array.from({ length: 6 }, (_, index) => ({
    start: new Date(today - (29 - index * 5) * 86_400_000).toISOString(),
    end: new Date(today - (24 - index * 5) * 86_400_000).toISOString(),
    added: 0, removed: 0, consumed: 0, closingStock: null,
  }))
}

export function getInsightsPeriodRange(period: InsightsPeriod, now: Date): { start: number; end: number } {
  const buckets = makeBuckets(period, now)
  return {
    start: Date.parse(buckets[0].start),
    end: Math.min(now.getTime() + 1, Date.parse(buckets[buckets.length - 1].end)),
  }
}

export function buildInventoryInsights(
  operations: readonly InsightsOperationRow[],
  legacy: readonly InsightsLegacyRow[],
  householdId: string,
  currentStock: number,
  period: InsightsPeriod,
  now: Date,
  stockRows: readonly InsightsStockRow[] = [],
): InventoryInsights {
  const buckets = makeBuckets(period, now)
  const nowTime = now.getTime()
  const movements: Movement[] = []
  let completeModernHistory = true

  const undone = compensatedOperationIds(operations, householdId)
  for (const row of operations) {
    if (row.household_id !== householdId || row.status !== "ACCEPTED") continue
    if (!["ADD", "REMOVE", "COUNT", "UNDO"].includes(row.operation_type)) continue
    const delta = parseMovement(row.movement)?.delta
    if ((row.operation_type === "COUNT" || row.operation_type === "UNDO") && !Number.isSafeInteger(delta)) {
      completeModernHistory = false
      continue
    }
    const at = validDate(row.created_at_client)
    if (!row.received_at_server || at === null || at > nowTime || !validQuantity(row.quantity)) {
      completeModernHistory = false
      continue
    }
    movements.push({
      at,
      adjustment: row.operation_type === "COUNT" ? delta ?? 0 : 0,
      compensation: row.operation_type === "UNDO" ? delta ?? 0 : 0,
      added: row.operation_type === "ADD" ? row.quantity : 0,
      removed: row.operation_type === "REMOVE" ? row.quantity : 0,
      consumed: row.operation_type === "REMOVE" && row.remove_reason === "DRANK" && !(row.id && undone.has(row.id)) ? row.quantity : 0,
      color: row.color ?? null,
      area: row.area ?? null,
    })
  }

  const ownLegacy = legacy.filter((row) => row.household_id === householdId)
  const legacyArchiveIds = new Set(ownLegacy.map((row) => row.archive_source_sha256))
  const openingRows = ownLegacy.filter((row) => row.event_type === "OPENING_BALANCE")
  const openingDays = new Set(openingRows.map((row) => row.occurred_at.slice(0, 10)))
  const openingTimes = openingRows.map((row) => validDate(row.occurred_at))
  const openingAt = openingTimes.length > 0 && openingTimes.every((time) => time !== null)
    ? Math.max(...openingTimes as number[])
    : null
  const openingStock = openingRows.reduce((sum, row) => sum + row.quantity, 0)
  let completeLegacyHistory = legacyArchiveIds.size === 1 &&
    ownLegacy.every((row) => validQuantity(row.quantity) && validDate(row.occurred_at) !== null &&
      Date.parse(row.occurred_at) <= nowTime)
  for (const row of ownLegacy) {
    if (row.event_type !== "REMOVE") continue
    const at = validDate(row.occurred_at)
    if (legacyArchiveIds.size !== 1 || at === null || at > nowTime || !validQuantity(row.quantity)) {
      completeLegacyHistory = false
      continue
    }
    movements.push({
      at, adjustment: 0, compensation: 0, added: 0, removed: row.quantity,
      consumed: row.remove_reason === "DRANK" ? row.quantity : 0,
      color: row.color ?? null, area: row.area ?? null,
    })
  }

  const { start: startsAt, end: endsAt } = getInsightsPeriodRange(period, now)
  const colorBreakdown = new Map<string, InsightsBreakdownRow>()
  const regionBreakdown = new Map<string, InsightsBreakdownRow>()
  for (const row of stockRows) {
    if (row.household_id !== householdId || !Number.isSafeInteger(row.quantity) || row.quantity <= 0) continue
    addBreakdown(colorBreakdown, row.color, "current", row.quantity)
    addBreakdown(regionBreakdown, row.area, "current", row.quantity)
  }
  let added = 0
  let removed = 0
  let adjustments = 0
  let compensations = 0
  let consumed = 0
  for (const movement of movements) {
    if (movement.at < startsAt || movement.at >= endsAt) continue
    const bucket = buckets.find((item) => movement.at >= Date.parse(item.start) && movement.at < Date.parse(item.end))
    if (!bucket) continue
    bucket.added += movement.added
    bucket.removed += movement.removed
    bucket.consumed += movement.consumed
    added += movement.added
    removed += movement.removed
    adjustments += movement.adjustment
    compensations += movement.compensation
    consumed += movement.consumed
    if (movement.added > 0) {
      addBreakdown(colorBreakdown, movement.color, "added", movement.added)
      addBreakdown(regionBreakdown, movement.area, "added", movement.added)
    }
    if (movement.removed > 0) {
      addBreakdown(colorBreakdown, movement.color, "removed", movement.removed)
      addBreakdown(regionBreakdown, movement.area, "removed", movement.removed)
    }
  }

  // Keep the original exit and its later compensation in their own periods.
  const balance = (sum: number, x: Movement) => sum + x.added - x.removed + x.adjustment + x.compensation
  const stockHistoryAvailable =
    Number.isSafeInteger(currentStock) &&
    currentStock >= 0 &&
    legacyArchiveIds.size === 1 &&
    openingDays.size === 1 &&
    openingAt !== null &&
    openingAt <= nowTime &&
    openingRows.every((row) => validQuantity(row.quantity)) &&
    completeModernHistory &&
    completeLegacyHistory &&
    movements.every((movement) => movement.at > openingAt) &&
    openingStock + movements.reduce(balance, 0) === currentStock

  if (stockHistoryAvailable) {
    for (const bucket of buckets) {
      const end = Math.min(nowTime + 1, Date.parse(bucket.end))
      if (end > openingAt) {
        bucket.closingStock = openingStock + movements
          .filter((movement) => movement.at < end)
          .reduce(balance, 0)
      }
    }
  }

  return {
    currentStock, added, removed, consumed, adjustments, compensations,
    net: added - removed + adjustments + compensations, buckets, stockHistoryAvailable,
    byColor: sortedBreakdown(colorBreakdown), byRegion: sortedBreakdown(regionBreakdown),
  }
}
