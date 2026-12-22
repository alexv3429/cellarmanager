import type { WineCatalogEntry } from "./wineCatalog"

export interface InventoryLocation {
  id: string
  household_id: string
  code: string
}

export interface AuthoritativeHolding {
  id: string
  household_id: string
  wine_id: string
  location_id: string
  producer: string
  cuvee: string
  vintage: number | null
  color: string
  sweetness_category?: string | null
  appellation: string | null
  area: string | null
  format_ml: number
  location_code: string
  quantity: number
  held_quantity?: number
  writer_id?: string | null
  revision: number
}

export const bottleActions = [
  "MOVE", "REMOVE", "HOLD", "TAKE_OUT", "DEPART", "PICK_UP", "RELEASE", "RETURN", "ARRIVE", "COUNT", "UNDO",
] as const
export type BottleAction = typeof bottleActions[number]

export interface BottleAllocation {
  id: string
  household_id: string
  wine_id: string
  source_location_id: string
  destination_location_id: string | null
  kind: "HOLD" | "TAKE_OUT" | "DEPART"
  quantity: number
  revision: number
  updated_at: string
  pending?: boolean
  writer_id?: string | null
  recheck_required?: boolean
}

export interface Movement {
  source_revision?: number
  destination_revision?: number
  allocation_id?: string
  allocation_revision?: number
  dependencies?: string[]
  add_id?: string
  reviewed_identity?: readonly [string, string, number | null, string, number, string | null, string | null]
  expected?: number
  observed?: number
  reason?: string
  label?: string
  undo_of?: string
  source_revision_after?: number
  destination_revision_after?: number
  allocation_revision_after?: number
  source_change?: number
  held_change?: number
  destination_change?: number
  restored_allocation_id?: string
  closed_allocation_id?: string
  closed_allocation_revision_after?: number
  delta?: number
}

export function parseMovement(raw: string | Movement | null | undefined): Movement | null {
  if (!raw) return null
  try {
    const value = typeof raw === "string" ? JSON.parse(raw) : raw
    return value && typeof value === "object" && !Array.isArray(value) ? value : null
  } catch { return null }
}

export interface InventoryOperation {
  id: string
  household_id?: string
  operation_type: "ADD" | BottleAction
  wine_id: string
  wine_producer?: string | null
  wine_cuvee?: string | null
  wine_vintage?: number | null
  wine_color?: string | null
  wine_appellation?: string | null
  wine_area?: string | null
  wine_format_ml?: number | null
  source_location_id: string | null
  destination_location_id: string | null
  quantity: number
  status: string
  blocked?: boolean
  refusal?: string | null
  created_at_client?: string
  movement?: Movement | null
  projection?: (Pick<Movement, "source_revision_after" | "destination_revision_after"> & {
    allocation_ids_before?: string[]
    source_free_before?: number
    destination_free_before?: number
    owned_before?: number
  }) | null
}

export interface ProjectedHolding extends Omit<AuthoritativeHolding, "quantity"> {
  // Existing general-purpose stock actions and recommendations spend free bottles only.
  authoritative_quantity: number
  pending_delta: number
  pending_operation_count: number
  quantity: number
  physical_quantity?: number
  owned_quantity?: number
  away_quantity?: number
  transit_quantity?: number
  projected_revision?: number
  recheck_required?: boolean
}

export const ownedQuantity = (row: ProjectedHolding) => row.owned_quantity ?? row.quantity
export const physicalQuantity = (row: ProjectedHolding) => row.physical_quantity ?? row.quantity

interface ProjectionInput {
  holdings: AuthoritativeHolding[]
  locations: InventoryLocation[]
  operations: InventoryOperation[]
  allocations?: BottleAllocation[]
  wines?: WineCatalogEntry[]
}

function byPosition(left: ProjectedHolding, right: ProjectedHolding) {
  return left.producer.localeCompare(right.producer) || left.cuvee.localeCompare(right.cuvee) ||
    (left.vintage ?? -Infinity) - (right.vintage ?? -Infinity) ||
    left.location_code.localeCompare(right.location_code)
}

// A timestamp is not an ordering guarantee. The selected origin, previous
// allocation action and accepted new-label intent carry their own identities.
function inDependencyOrder(operations: InventoryOperation[]) {
  const byId = new Map(operations.map((op) => [op.id, op]))
  const revisions = new Map<string, InventoryOperation>()
  for (const op of operations) {
    const m = op.movement
    const parent = m?.allocation_id ?? m?.restored_allocation_id
    if (parent && m?.allocation_revision_after) revisions.set(parent + ":" + m.allocation_revision_after, op)
  }
  const seen = new Set<string>()
  const ordered: InventoryOperation[] = []
  function visit(op: InventoryOperation) {
    if (seen.has(op.id)) return
    seen.add(op.id)
    const m = op.movement
    // Online operations may refer to a previously confirmed allocation
    // without listing it as an offline dependency. SQLite gives no row order.
    for (const id of [...(m?.dependencies ?? []), m?.allocation_id, m?.undo_of, m?.restored_allocation_id]) {
      if (!id) continue
      const prior = byId.get(id)
      if (prior) visit(prior)
    }
    if (m?.allocation_id && m.allocation_revision) {
      const prior = revisions.get(m.allocation_id + ":" + m.allocation_revision)
      if (prior) visit(prior)
    }
    ordered.push(op)
  }
  operations.forEach(visit)
  return ordered
}

export function projectCellar(input: ProjectionInput) {
  const locations = new Map(input.locations.map((location) => [location.id, location]))
  const wines = new Map((input.wines ?? []).map((wine) => [wine.id, wine]))
  const positions = new Map<string, ProjectedHolding>()
  const allocations = new Map((input.allocations ?? []).map((a) => [a.id, { ...a }]))
  const operations = inDependencyOrder(input.operations)
  const localIds = new Set(operations.filter((op) => op.status === "PENDING").map((op) => op.id))
  const pendingOperations: InventoryOperation[] = []
  const pendingNewWineIds = new Set<string>()
  const refused = new Set<string>()
  const deferred = new Set<string>()
  // A later local writer proves its prerequisites ran, even when their
  // receipts have not arrived. Follow the dependency graph backwards before
  // replaying the remaining suffix. A competing writer proves no such thing.
  const reflected = new Set<string>()
  for (const row of [...input.holdings, ...allocations.values()]) {
    if (row.writer_id) reflected.add(row.writer_id)
  }
  for (let i = operations.length - 1; i >= 0; i--) {
    const op = operations[i]
    if (reflected.has(op.id)) for (const prior of op.movement?.dependencies ?? []) reflected.add(prior)
  }
  const key = (wine: string, location: string) => wine + ":" + location

  for (const row of input.holdings) {
    const held = row.held_quantity ?? 0
    const available = Math.max(0, row.quantity - held)
    if (!wines.has(row.wine_id)) wines.set(row.wine_id, {
      id: row.wine_id, household_id: row.household_id, producer: row.producer, cuvee: row.cuvee,
      vintage: row.vintage, color: row.color, sweetness_category: row.sweetness_category,
      appellation: row.appellation, area: row.area, format_ml: row.format_ml,
    })
    positions.set(key(row.wine_id, row.location_id), {
      ...row, authoritative_quantity: available, pending_delta: 0, pending_operation_count: 0,
      quantity: available, held_quantity: held, projected_revision: row.revision,
    })
  }

  function position(wineId: string, locationId: string | null) {
    if (!locationId) return
    const id = key(wineId, locationId)
    const existing = positions.get(id)
    if (existing) return existing
    const wine = wines.get(wineId)
    const location = locations.get(locationId)
    if (!wine || !location || wine.household_id !== location.household_id) return
    const row: ProjectedHolding = {
      id: "optimistic:" + id, wine_id: wine.id, household_id: wine.household_id,
      producer: wine.producer, cuvee: wine.cuvee, vintage: wine.vintage, color: wine.color,
      sweetness_category: wine.sweetness_category, appellation: wine.appellation, area: wine.area,
      format_ml: wine.format_ml, location_id: location.id, location_code: location.code,
      authoritative_quantity: 0, pending_delta: 0, pending_operation_count: 0, held_quantity: 0,
      quantity: 0, revision: 0, projected_revision: 0,
    }
    positions.set(id, row)
    return row
  }

  for (const op of operations) {
    const { id, wine_id: wine, operation_type: action, quantity: q, movement: m } = op
    // A terminal refusal can be saved before the matching checkpoint.
    // Keep the last confirmed balance visible but do not offer stale stock.
    if (op.refusal && ["STALE_REVISION", "INSUFFICIENT_STOCK", "WINE_CHANGED", "ALLOCATION_CHANGED", "INACTIVE_LOCATION"].includes(op.refusal)) {
      const row = position(wine, op.source_location_id)
      const allocation = m?.allocation_id && allocations.get(m.allocation_id)
      if (allocation && allocation.revision === m?.allocation_revision) allocation.recheck_required = true
      if (row && !m?.allocation_id && (m?.source_revision === undefined || row.revision <= m.source_revision)) row.recheck_required = true
    }
    if (op.status === "REJECTED" || op.status === "STOPPED" || m?.dependencies?.some((d) => refused.has(d))) {
      refused.add(id)
      continue
    }
    const pending = op.status === "PENDING"
    if ((!pending && (op.status !== "ACCEPTED" || !m)) || !Number.isInteger(q) || q <= 0) continue
    const fences = pending ? op.projection : m
    if (pending && action === "ADD" && !wines.has(wine) && op.wine_producer && op.wine_cuvee) {
      const household = op.household_id ?? locations.get(op.destination_location_id ?? "")?.household_id
      if (household) {
        wines.set(wine, {
          id: wine, household_id: household, producer: op.wine_producer, cuvee: op.wine_cuvee,
          vintage: op.wine_vintage ?? null, color: op.wine_color ?? "other", format_ml: op.wine_format_ml ?? 750,
          appellation: op.wine_appellation ?? null, area: op.wine_area ?? null,
        })
        pendingNewWineIds.add(wine)
      }
    }
    const from = position(wine, op.source_location_id)
    const to = position(wine, op.destination_location_id)
    const allocation = m?.allocation_id ? allocations.get(m.allocation_id) : undefined
    if (op.household_id && [from, to, allocation].some((row) => row && row.household_id !== op.household_id)) continue

    // A server stamp covers the whole operation, including the other leg
    // filled by stockCheckpoints. A predicted revision is never a receipt.
    if (pending && reflected.has(id)) {
      pendingOperations.push(op)
      if (from) from.pending_operation_count++
      if (to && action !== "DEPART") to.pending_operation_count++
      continue
    }

    // A receipt can replace the local writer before its older prerequisites
    // arrive. Continue from that writer only at the exact reviewed balance
    // and revision. A terminal refusal above always vetoes its descendants.
    if (m?.dependencies?.some(d => deferred.has(d))) {
      const followsSource = from?.writer_id && m.dependencies.includes(from.writer_id) &&
        m.source_revision === from.projected_revision &&
        op.projection?.source_free_before === from.authoritative_quantity + from.pending_delta
      const followsAllocation = allocation?.writer_id && m.dependencies.includes(allocation.writer_id) &&
        m.allocation_revision === allocation.revision
      if (!(m.allocation_id ? followsAllocation : followsSource)) {
        deferred.add(id)
        continue
      }
    }

    const sourceChanged = !!from && fences?.source_revision_after !== undefined && from.revision >= fences.source_revision_after
    const targetChanged = !!to && fences?.destination_revision_after !== undefined && to.revision >= fences.destination_revision_after
    const allocationChanged = !!allocation && m?.allocation_revision !== undefined && allocation.revision > m.allocation_revision
    const competitor = (m?.allocation_id ? allocationChanged : sourceChanged) && !allocations.has(id) && input.allocations?.some((a) =>
      a.wine_id === wine && a.quantity > 0 && a.source_location_id === op.source_location_id &&
      a.id !== m?.allocation_id && !localIds.has(a.id) && !op.projection?.allocation_ids_before?.includes(a.id))

    // Older checkpoints have no writer IDs. If a changed source cannot be
    // this exact debit, or only an unrelated destination advanced, suppress
    // the entire transfer and its dependents instead of projecting half.
    const expectedDebit = op.projection?.source_free_before
    const matchingDebit = from && !from.writer_id && expectedDebit !== undefined && from.authoritative_quantity === expectedDebit - q
    const matchingTransfer = action === "MOVE" && sourceChanged && targetChanged && matchingDebit &&
      !to?.writer_id && op.projection?.destination_free_before !== undefined &&
      to?.authoritative_quantity === op.projection.destination_free_before + q
    if (pending && matchingTransfer && !op.blocked && !competitor) {
      // The old unstamped balance already contains both exact changes.
      // Keep dependencies in order, but wait for the journal before new use.
      pendingOperations.push(op)
      if (from) from.pending_operation_count++
      if (to) {
        to.pending_operation_count++
        to.recheck_required = true
      }
      continue
    }
    // Only an unstamped legacy snapshot can leave a debit with no
    // allocation. A competing transfer will have moved the same units to
    // another rack. Do not invent a second copy away from the cellar.
    const offRackDebit = (action === "TAKE_OUT" || action === "DEPART") && matchingDebit &&
      op.projection?.owned_before !== undefined && op.projection.owned_before - q ===
        input.holdings.reduce((n, h) => n + (h.wine_id === wine ? h.quantity : 0), 0) +
        (input.allocations ?? []).reduce((n, a) => n + (a.wine_id === wine && a.kind !== "HOLD" ? a.quantity : 0), 0)
    const otherSource = sourceChanged && (!m?.allocation_id || allocation?.kind === "HOLD") &&
      !allocations.has(id) && !offRackDebit
    const newLabelEcho = action === "ADD" && !to?.writer_id && !!op.wine_producer &&
      op.projection?.destination_free_before === 0 && to?.authoritative_quantity === q
    const otherTarget = targetChanged && ["MOVE", "ARRIVE", "RETURN", "ADD"].includes(action) && !newLabelEcho
    const insufficient = !m?.allocation_id && ["MOVE", "TAKE_OUT", "DEPART", "HOLD"].includes(action) &&
      !offRackDebit && (!from || from.authoritative_quantity + from.pending_delta < q)
    const missingAllocation = m?.allocation_id && !allocation
    // An older queue has no base revision. Once a stamped writer has
    // replaced that balance, wait for the journal before spending it.
    const uncertainLegacy = !m && !fences && (from?.writer_id || to?.writer_id)
    if (pending && (op.blocked || competitor || otherSource || otherTarget || insufficient ||
        allocationChanged || missingAllocation || uncertainLegacy)) {
      deferred.add(id)
      pendingOperations.push({ ...op, blocked: true })
      if (from) {
        from.pending_operation_count++
        if (!sourceChanged && !m?.allocation_id) from.recheck_required = true
      }
      if (to && action !== "DEPART") to.pending_operation_count++
      if (allocation && !allocationChanged) allocation.recheck_required = true
      continue
    }

    // Only accepted operations have authoritative per-leg revision numbers.
    const changed = new Set<ProjectedHolding>()
    function apply(row: ProjectedHolding | undefined, after: number | undefined, free: number, held = 0) {
      if (!row || (after === undefined ? !pending : row.revision >= after)) return
      row.pending_delta += free
      row.held_quantity = (row.held_quantity ?? 0) + held
      row.projected_revision = (row.projected_revision ?? row.revision) + 1
      changed.add(row)
    }
    const source = (free: number, held = 0) => apply(from, fences?.source_revision_after, free, held)
    const destination = () => apply(to, fences?.destination_revision_after, q)

    switch (action) {
      case "ADD": destination(); break
      case "MOVE": source(-q); destination(); break
      case "HOLD": source(-q, q); break
      case "TAKE_OUT": case "DEPART": source(-q); break
      case "PICK_UP": source(0, -q); break
      case "RELEASE": source(q, -q); break
      case "ARRIVE": case "RETURN": destination(); break
      case "REMOVE":
        if (!m?.allocation_id) source(-q)
        else if (allocation?.kind === "HOLD" || m.held_change === -q) source(0, -q)
        break
      // An observation or compensation is conditional. Never finance a new
      // movement from it until the authoritative transaction has settled.
      case "COUNT": case "UNDO": {
        if (pending || !m) break
        const held = m.held_change ?? 0
        source((m.source_change ?? 0) - held, held)
        apply(to, m.destination_revision_after, m.destination_change ?? 0)
        const closed = m.closed_allocation_id && allocations.get(m.closed_allocation_id)
        if (closed && closed.revision + 1 === m.closed_allocation_revision_after) {
          closed.quantity = 0
          closed.revision++
          if (from) changed.add(from)
        }
        const restored = m.restored_allocation_id && allocations.get(m.restored_allocation_id)
        if (restored && restored.revision + 1 === m.allocation_revision_after) {
          restored.quantity += q
          restored.revision++
          restored.pending = true
          if (from) changed.add(from)
        }
        break
      }
    }

    if (allocation && allocation.wine_id === wine && allocation.source_location_id === op.source_location_id &&
        allocation.revision === m?.allocation_revision && allocation.quantity >= q) {
      allocation.quantity -= q
      allocation.revision++
      allocation.pending = true
      if (from) changed.add(from)
    }
    if (from && ["HOLD", "TAKE_OUT", "DEPART", "PICK_UP"].includes(action) && !allocations.has(id)) {
      allocations.set(id, {
        id, household_id: from.household_id, wine_id: wine, source_location_id: from.location_id,
        kind: action === "DEPART" ? "DEPART" : action === "HOLD" ? "HOLD" : "TAKE_OUT",
        destination_location_id: action === "DEPART" ? op.destination_location_id : null,
        quantity: q, revision: 1, updated_at: op.created_at_client ?? "", pending: true,
        recheck_required: pending && sourceChanged && !allocations.has(id),
      })
      changed.add(from)
    }
    if (pending || changed.size) {
      pendingOperations.push(op)
      if (from) changed.add(from)
      if (to && action !== "DEPART") changed.add(to)
      for (const row of changed) row.pending_operation_count++
    }
  }

  const active = [...allocations.values()].filter((a) => a.quantity > 0)
  for (const allocation of active) {
    if (allocation.kind === "HOLD") continue // already present in holdings.held_quantity
    const row = position(allocation.wine_id, allocation.source_location_id)
    if (!row || row.household_id !== allocation.household_id) continue
    const field = allocation.kind === "DEPART" ? "transit_quantity" : "away_quantity"
    row[field] = (row[field] ?? 0) + allocation.quantity
  }
  const allRows = [...positions.values()]
  for (const row of allRows) {
    row.quantity = Math.max(0, row.authoritative_quantity + row.pending_delta)
    row.physical_quantity = row.quantity + Math.max(0, row.held_quantity ?? 0)
    row.owned_quantity = row.physical_quantity + (row.away_quantity ?? 0) + (row.transit_quantity ?? 0)
  }
  const holdings = allRows.filter((row) => ownedQuantity(row) > 0 || row.pending_operation_count > 0).sort(byPosition)
  return { allRows, holdings, allocations: active, pendingOperations, pendingNewWineIds, wines: [...wines.values()] }
}

export function projectHoldings(input: ProjectionInput): ProjectedHolding[] {
  return projectCellar(input).holdings
}
