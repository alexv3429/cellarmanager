import type { Transaction } from "@powersync/web"
import { matchesCountIdentity, type CountIdentity } from "../countIdentity"
import { stockCheckpoints } from "../stockCheckpoints"
import { physicalQuantity, type BottleAction, type Movement } from "../inventoryProjection"
import { locationsQuery, readLocation, readStock, stockSnapshotQuery, type InventoryLocationRow, type RawLocation, type SnapshotRow } from "../inventorySnapshot"
import type { WineCatalogEntry } from "../wineCatalog"
import { powerSyncDatabase } from "./database"
import type { ExpectedStock, QueueAddInput, RemoveReason } from "./inventoryOperations"

export interface QueueMovementInput {
  householdId: string
  deviceId: string
  userId: string
  wineId: string
  quantity: number
  operationType: BottleAction
  sourceLocationId: string
  destinationLocationId?: string | null
  removeReason?: RemoveReason | null
  sourceRevision?: number
  destinationRevision?: number
  allocationId?: string
  allocationRevision?: number
  observed?: number
  expectedQuantity?: number
  reviewedIdentity?: CountIdentity
  reason?: string
  label?: string
  undoOf?: string
  expected?: ExpectedStock
}

// Read the same stock model as the screen, under the SQLite writer. A
// provisional ADD may supply the identity before the wine row exists.
export const stockCheckQuery = `
  with arg(wine, origin, home, author, device) as (values (?, ?, ?, ?, ?))
  select arg.wine, arg.origin,
    (select count(*) from inventory_operations o where o.household_id=arg.home and o.wine_id=arg.wine
      and o.status='ACCEPTED' and o.movement is null and o.source_location_id=arg.origin) as legacy_debits,
    (select json_group_array(json_object(
       'household_id', household_id, 'wine_id', wine_id, 'kind', kind, 'value', value
     )) from (${stockSnapshotQuery})) as rows,
    (select json_group_array(json_object(
      'id', id, 'household_id', household_id, 'code', code, 'cellar_id', cellar_id, 'cellar_name', cellar_name,
      'active', active, 'hard_capacity', hard_capacity, 'allowed_formats_ml', allowed_formats_ml
    )) from (${locationsQuery}) where id = arg.origin or id = ?) as locations,
    (select json_object(
      'id', w.id, 'household_id', w.household_id, 'producer', w.producer, 'cuvee', w.cuvee,
      'color', w.color, 'vintage', w.vintage, 'format_ml', w.format_ml, 'appellation', w.appellation,
      'area', w.area, 'sweetness_category', w.sweetness_category
    ) from wines w where w.household_id = arg.home and w.id = arg.wine) as label
  from arg
  where exists (select 1 from household_members where household_id = arg.home and user_id = arg.author and role = 'owner')
    and exists (select 1 from devices where household_id = arg.home and user_id = arg.author and id = arg.device and revoked_at is null)
    and not exists (select 1 from wines where id = arg.wine and (household_id <> arg.home or merged_into_wine_id is not null))
`

interface StockCheckRow {
  wine: string
  origin: string
  legacy_debits: number
  rows: string
  locations: string
  label: string | null
}

type Scope = Pick<QueueMovementInput, "wineId" | "sourceLocationId" | "householdId" | "userId" | "deviceId" | "destinationLocationId">
export function stockCheckArgs(input: Scope) {
  return [input.wineId, input.sourceLocationId, input.householdId, input.userId, input.deviceId,
    input.householdId, input.wineId, 1, input.householdId, input.destinationLocationId ?? null]
}

export function readStockCheck(checked: StockCheckRow) {
  const locations = (JSON.parse(checked.locations) as RawLocation[]).map(readLocation)
  const stock = readStock(JSON.parse(checked.rows) as SnapshotRow[], locations,
    checked.label ? [JSON.parse(checked.label) as WineCatalogEntry] : [])
  const origin = locations.find((l) => l.id === checked.origin)
  const row = stock.allRows.find((r) => r.location_id === checked.origin)
  const opening: ExpectedStock | null = origin?.active && row ? {
    id: row.id, producer: row.producer, cuvee: row.cuvee, vintage: row.vintage,
    color: row.color, format_ml: row.format_ml, appellation: row.appellation, area: row.area,
    sweetness_category: row.sweetness_category ?? null, location_code: row.location_code,
    cellar_id: origin.cellar_id, cellar_name: origin.cellar_name, revision: row.revision,
    quantity: row.quantity, authoritative_quantity: row.authoritative_quantity, pending: row.pending_operation_count,
  } : null
  return { stock, locations, origin, row, opening }
}

function requireCurrent(ok: unknown): asserts ok {
  if (!ok) throw new Error("Local stock or access changed")
}

// Capacity is shared between wine lines. Only positions with a configured hard
// limit need a second, household-wide read under the same write transaction.
const occupancyQuery = `
  select
    (select json_group_array(json_object(
       'household_id', household_id, 'wine_id', wine_id, 'kind', kind, 'value', value
     )) from (${stockSnapshotQuery})) as rows,
    (select json_group_array(json_object('id', id, 'household_id', household_id, 'code', code))
       from locations where household_id = ?) as locations,
    (select json_group_array(json_object('id', id, 'household_id', household_id, 'producer', producer, 'cuvee', cuvee))
       from wines where household_id = ? and merged_into_wine_id is null) as wines
`

async function checkSpace(tx: Transaction, fills: InventoryLocationRow | undefined, quantity: number) {
  if (fills?.hard_capacity == null) return
  const home = fills.household_id
  const all = await tx.getOptional<{ rows: string; locations: string; wines: string }>(
    occupancyQuery, [home, null, 1, home, home],
  )
  requireCurrent(all)
  const stock = readStock(JSON.parse(all.rows), JSON.parse(all.locations), JSON.parse(all.wines))
  const present = stock.holdings.reduce((n, r) => n + (r.location_id === fills.id ? physicalQuantity(r) : 0), 0)
  requireCurrent(present + quantity <= fills.hard_capacity)
}

// ADD retains its original upload protocol. The local revision marker prevents
// a replicated arrival from being counted twice during a queued preparation.
export async function checkAddition(tx: Transaction, input: QueueAddInput) {
  const checked = await tx.getOptional<StockCheckRow>(stockCheckQuery,
    stockCheckArgs({ ...input, sourceLocationId: input.destinationLocationId }))
  requireCurrent(checked)
  const { row, origin, stock } = readStockCheck(checked)
  requireCurrent(origin?.active && !row?.recheck_required)
  const format = stock.wines.find((wine) => wine.id === input.wineId)?.format_ml ?? input.wineFormatMl
  requireCurrent(format && (!origin.allowed_formats_ml || origin.allowed_formats_ml.includes(format)))
  await checkSpace(tx, origin, input.quantity)
  // A new label may resolve to an existing wine. Keep only the relevant
  // local rack revisions so a later writer cannot hide the original echo.
  const possible = !checked.label && input.wineProducer && !(input.selection && "deferred" in input.selection)
    ? await tx.getOptional<{ revisions: string }>(`
        with scope(home,wine) as (values (?,null)), ${stockCheckpoints(true)}
        select json_group_object(p.wine_id,p.revision) revisions
        from stock_positions p join wines w on w.household_id=p.household_id and w.id=p.wine_id
        where p.location_id=? and w.vintage is ? and w.format_ml=? and lower(w.color)=lower(?)`,
      [input.householdId, input.destinationLocationId, input.wineVintage ?? null, format, input.wineColor ?? null])
    : undefined
  return JSON.stringify({ possible_revisions: possible && JSON.parse(possible.revisions),
    destination_revision_after: (row?.projected_revision ?? 0) + 1,
    destination_free_before: row?.quantity ?? 0 })
}

function prepare(input: QueueMovementInput, checked: StockCheckRow) {
  const { operationType: action, sourceLocationId: src, destinationLocationId: dst, quantity: q,
    allocationId, allocationRevision, expected } = input
  const { stock, locations, origin, row, opening } = readStockCheck(checked)
  const dest = stock.allRows.find((r) => r.location_id === dst)
  const target = locations.find((l) => l.id === dst)
  const before = row?.projected_revision ?? 0
  const allocation = stock.allocations.find((a) => a.id === allocationId)
  const conditional = action === "COUNT" || action === "UNDO" || input.destinationRevision !== undefined
  const consume = ["PICK_UP", "RELEASE", "RETURN", "ARRIVE"].includes(action) || (action === "REMOVE" && !!allocationId)
  const provisional = stock.pendingOperations.find((op) =>
    op.operation_type === "ADD" && !checked.label && op.wine_producer && op.wine_cuvee)

  requireCurrent(Number.isInteger(q) && q > 0 && q <= 2147483647 && origin)
  requireCurrent((action === "REMOVE") === !!input.removeReason && (action === "UNDO") === !!input.undoOf)
  requireCurrent(action === "UNDO" || ["MOVE", "DEPART", "ARRIVE", "RETURN"].includes(action) === !!dst)
  requireCurrent((action !== "DEPART" && action !== "MOVE") || src !== dst)
  requireCurrent(input.label ? action === "COUNT" && !stock.wines.length && !!input.label.trim() && input.label.length <= 256
    : !!checked.label || !!provisional)
  const fromCount = action === "COUNT" || (action === "MOVE" && input.destinationRevision !== undefined)
  if (fromCount && !input.label) {
    const wine = stock.wines.find(item => item.id === input.wineId)
    requireCurrent(wine && matchesCountIdentity(wine, input.reviewedIdentity))
  }
  requireCurrent(!row?.recheck_required && !dest?.recheck_required && !allocation?.recheck_required)
  if (expected) requireCurrent(opening && (Object.keys(opening) as (keyof ExpectedStock)[])
    .every((key) => opening[key] === expected[key]))
  if (action !== "UNDO") {
    if (dst) requireCurrent(target?.active &&
      (!target.allowed_formats_ml || target.allowed_formats_ml.includes(row?.format_ml ?? 0)))
    if (consume) {
      requireCurrent(allocation && allocation.source_location_id === src && allocation.quantity >= q &&
        allocation.revision === allocationRevision)
      requireCurrent(allocation.kind !== "HOLD" || origin.active)
      requireCurrent(action === "REMOVE" || (action === "RETURN" ? allocation.kind === "TAKE_OUT"
        : action === "ARRIVE" ? allocation.kind === "DEPART" : allocation.kind === "HOLD"))
      if (allocation.kind === "DEPART" && action === "REMOVE") {
        requireCurrent(input.removeReason === "BROKEN" || input.removeReason === "LOST")
      }
    } else {
      requireCurrent(!allocationId && !allocationRevision && origin.active &&
        (input.sourceRevision === undefined || input.sourceRevision === before))
      if (action === "COUNT") {
        const observed = input.observed
        const current = row ? physicalQuantity(row) : 0
        requireCurrent(input.sourceRevision !== undefined && input.expectedQuantity === current &&
          observed !== undefined && Number.isInteger(observed) && observed >= (row?.held_quantity ?? 0) &&
          observed <= 2147483647 && Math.abs(current - observed) === q && (input.reason?.length ?? 0) <= 256)
      } else requireCurrent(row && row.quantity >= q)
    }
  }
  if (input.destinationRevision !== undefined) requireCurrent(input.destinationRevision === (dest?.revision ?? 0))
  const dependencies = stock.pendingOperations.filter((prior) => {
    const touches = (location: string) => prior.source_location_id === location || prior.destination_location_id === location
    if (conditional) return touches(src) || (dst && touches(dst))
    if (prior.operation_type === "COUNT" || prior.operation_type === "UNDO") return touches(src) || (dst && touches(dst))
    if (consume) return prior.id === allocationId || prior.movement?.allocation_id === allocationId
    return touches(src)
  })
  requireCurrent(!dependencies.some((op) => conditional || op.blocked || op.operation_type === "COUNT" || op.operation_type === "UNDO"))
  const ids = [...new Set([...dependencies.map((op) => op.id), ...(provisional ? [provisional.id] : [])])]
  const movement: Movement = {
    ...(!consume && action !== "UNDO" && !provisional && { source_revision: before }),
    ...(input.destinationRevision !== undefined && { destination_revision: input.destinationRevision }),
    ...(fromCount && !input.label && { reviewed_identity: input.reviewedIdentity }),
    ...(consume && { allocation_id: allocationId, allocation_revision: allocationRevision }),
    ...(action === "COUNT" && {
      expected: input.expectedQuantity, observed: input.observed, reason: input.reason?.trim() || "unknown",
      ...(input.label && { label: input.label.trim() }),
    }),
    ...(ids.length && { dependencies: ids }),
    ...(provisional && { add_id: provisional.id }),
    ...(input.undoOf && { undo_of: input.undoOf }),
  }
  const projection = {
    source_revision_after: before + 1,
    source_free_before: row?.quantity ?? 0,
    legacy_debits_before: checked.legacy_debits,
    owned_before: stock.holdings.reduce((n, h) => n + (h.owned_quantity ?? h.quantity), 0),
    destination_free_before: dest?.quantity ?? 0,
    destination_revision_after: (dest?.projected_revision ?? 0) + 1,
    allocation_ids_before: stock.allocations.filter((a) => a.source_location_id === src).map((a) => a.id),
  }
  const fills = action === "COUNT" && (input.observed ?? 0) > (input.expectedQuantity ?? 0) ? origin
    : ["ARRIVE", "MOVE", "RETURN"].includes(action) ? target : undefined
  if (fills?.allowed_formats_ml) {
    const format = input.label ? 750 : stock.wines.find((w) => w.id === input.wineId)?.format_ml
    requireCurrent(format && fills.allowed_formats_ml.includes(format))
  }
  return { movement, projection, fills }
}

export async function queueMovement(input: QueueMovementInput): Promise<string> {
  const id = crypto.randomUUID()
  await powerSyncDatabase.writeTransaction(async (tx) => {
    const checked = await tx.getOptional<StockCheckRow>(stockCheckQuery, stockCheckArgs(input))
    requireCurrent(checked)
    const { movement, projection, fills } = prepare(input, checked)
    await checkSpace(tx, fills, input.quantity)
    // Only the immutable operation is synchronized. Holdings and allocations
    // are always read-only in the browser, including during offline use.
    await tx.execute(`insert into inventory_operations (
        id, household_id, device_id, user_id, operation_type, wine_id, source_location_id, destination_location_id,
        quantity, remove_reason, status, created_at_client, movement, projection
      ) values (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'PENDING', ?, ?, ?)`, [
      id, input.householdId, input.deviceId, input.userId, input.operationType, input.wineId,
      input.sourceLocationId, input.destinationLocationId ?? null, input.quantity, input.removeReason ?? null,
      new Date().toISOString(), JSON.stringify(movement), JSON.stringify(projection),
    ])
  })
  return id
}

// Recheck membership on every local write. A draft belongs to this owner
// and must not follow someone who left the household and then rejoined.
export async function saveRackCountDraft(
  { householdId, userId }: Pick<QueueMovementInput, "householdId" | "userId">,
  membershipId: string,
  content: string,
) {
  await powerSyncDatabase.execute(`
    insert or replace into rack_count_drafts(id,household_id,user_id,membership_id,content)
    select id,household_id,user_id,id,? from household_members
    where id=? and household_id=? and user_id=? and role='owner'
  `, [content, membershipId, householdId, userId])
}
