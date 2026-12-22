import { describeInventoryRejection } from "../data/inventoryRecovery"
import { physicalQuantity, type ProjectedHolding } from "../data/inventoryProjection"
import type { ExpectedStock, QueueMovementInput } from "../data/powersync/inventoryOperations"
import type { InventoryLocationRow, useCellarStock } from "./useCellarStock"

export type MovementStock = ReturnType<typeof useCellarStock>
export type Actor = Pick<QueueMovementInput, "householdId" | "deviceId" | "userId">
export interface Receipt {
  id: string
  status: string
  error_code?: string | null
  destination_location_id?: string | null
  operation_type: string
  created_at_client: string
}

export const place = (location: InventoryLocationRow) => location.cellar_name + " / " + location.code
export function positionKey(row: Pick<ProjectedHolding, "wine_id" | "location_id">) {
  return JSON.stringify([row.wine_id, row.location_id])
}

export function expectedStock(row: ProjectedHolding, location?: InventoryLocationRow): ExpectedStock {
  return {
    id: row.id, producer: row.producer, cuvee: row.cuvee, vintage: row.vintage,
    color: row.color, format_ml: row.format_ml, appellation: row.appellation, area: row.area,
    sweetness_category: row.sweetness_category ?? null,
    location_code: row.location_code, cellar_id: location?.cellar_id ?? "", cellar_name: location?.cellar_name ?? "",
    revision: row.revision, quantity: row.quantity, authoritative_quantity: row.authoritative_quantity,
    pending: row.pending_operation_count,
  }
}

export function unchanged(row: ProjectedHolding, next: ProjectedHolding | undefined) {
  return !!next && row.household_id === next.household_id && row.id === next.id &&
    row.wine_id === next.wine_id && row.location_id === next.location_id &&
    row.revision === next.revision && row.quantity === next.quantity &&
    row.authoritative_quantity === next.authoritative_quantity && row.projected_revision === next.projected_revision &&
    row.pending_operation_count === next.pending_operation_count && row.producer === next.producer &&
    row.cuvee === next.cuvee && row.vintage === next.vintage && row.format_ml === next.format_ml &&
    row.color === next.color && row.location_code === next.location_code &&
    row.appellation === next.appellation && row.area === next.area &&
    row.sweetness_category === next.sweetness_category
}

export function occupancy(rows: ProjectedHolding[]) {
  const quantities = new Map<string, number>()
  for (const row of rows) {
    quantities.set(row.location_id, (quantities.get(row.location_id) ?? 0) + physicalQuantity(row))
  }
  return quantities
}

export function destinationLimit(location: InventoryLocationRow, occupied: number, formats: number[], quantity: number) {
  const total = occupied + quantity
  if (formats.some(ml => location.allowed_formats_ml != null && !location.allowed_formats_ml.includes(ml))) {
    return { blocked: true, reason: "Format not allowed" }
  }
  if (location.hard_capacity != null && total > location.hard_capacity) {
    return { blocked: true, reason: "Not enough space" }
  }
  if (location.capacity != null && total > location.capacity) {
    return { blocked: false, reason: "Above suggested capacity" }
  }
  return { blocked: false, reason: null }
}

export function recentDestination(receipts: Receipt[], eligible: string[]) {
  const allowed = new Set(eligible)
  let latest: Receipt | undefined
  for (const row of receipts) {
    if ((row.status !== "ACCEPTED" && row.status !== "PENDING") || !row.destination_location_id ||
      !allowed.has(row.destination_location_id) ||
      !["MOVE", "ARRIVE", "RETURN"].includes(row.operation_type)) continue
    if (!latest || latest.created_at_client < row.created_at_client) latest = row
  }
  return latest?.destination_location_id ?? ""
}

export function positive(quantity: string, maximum = 2147483647) {
  const n = Number(quantity)
  return Number.isInteger(n) && n > 0 && n <= maximum
}

export function receiptLabel(receipt: Receipt | undefined, t: (key: string) => string) {
  switch (receipt?.status) {
    case "ACCEPTED": return t("Confirmed")
    case "STOPPED": return t("Stopped")
    case "REJECTED": return receipt.error_code === "USER_CANCELLED" ? t("Stopped") :
      t("Refused") + " · " + t(describeInventoryRejection(receipt.error_code ?? null).title)
    default: return t("Pending sync")
  }
}
