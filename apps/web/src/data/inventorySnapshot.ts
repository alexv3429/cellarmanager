import { parseMovement, projectCellar, type AuthoritativeHolding, type BottleAllocation,
  type InventoryOperation } from "./inventoryProjection"
import { stockCheckpoints } from "./stockCheckpoints"
import { reviewedRequestMatch } from "./inventoryRecovery"
import type { WineCatalogEntry } from "./wineCatalog"

export interface InventoryLocationRow {
  id: string
  household_id: string
  code: string
  cellar_id: string
  cellar_name: string
  capacity?: number | null
  hard_capacity?: number | null
  allowed_formats_ml?: number[] | null
  active?: boolean
}

export const locationsQuery = `
  select l.id, l.household_id, l.cellar_id, l.code, c.name as cellar_name,
    l.capacity, l.hard_capacity, l.allowed_formats_ml,
    coalesce(l.is_active, 1) = 1 and coalesce(c.is_active, 1) = 1 as active
  from locations l join cellars c on c.id = l.cellar_id and c.household_id = l.household_id
  where l.household_id = ?
  order by c.name, coalesce(l.display_order, 2147483647), l.code
`

export type RawLocation = Omit<InventoryLocationRow, "active" | "allowed_formats_ml"> & {
  active: number
  allowed_formats_ml: string | null
}

export function readLocation(row: RawLocation): InventoryLocationRow {
  const raw = row.allowed_formats_ml
  let formats: number[] | null = null
  if (raw != null) {
    // Both SQLite JSON and PostgreSQL integer-array literals are used by
    // sync adapters. An unreadable restriction is never an unrestricted slot.
    try {
      const values = JSON.parse(raw.replace(/^\{(.*)\}$/, "[$1]"))
      formats = Array.isArray(values) && values.every(Number.isSafeInteger) ? values : []
    } catch { formats = [] }
  }
  return { ...row, active: row.active !== 0,
    allowed_formats_ml: formats }
}

// Stock, allocations, outstanding writes and their receipts must be read in
// one snapshot. Separate subscriptions can debit a newly synchronized leg twice.
export const stockSnapshotQuery = `
  with scope(home, wine, manage) as (values (?, ?, ?)),
  ${stockCheckpoints(true)},
  -- A canonical ADD can resolve a provisional ID to a different wine.
  -- Look up echoed IDs across this household even for a single-wine read.
  household_markers as (
    select h.household_id,h.wine_id,h.stock_change
      from holdings h join scope s on s.home=h.household_id where h.stock_change is not null
    union all
    select a.household_id,a.wine_id,a.stock_change
      from bottle_allocations a join scope s on s.home=a.household_id where a.stock_change is not null
    union all
    select o.household_id,o.wine_id,o.stock_change from inventory_operations o join scope s on s.home=o.household_id
      where o.status='ACCEPTED' and o.stock_change is not null
  ),
  remapped as (
    select household_id,wine_id, json_extract(stock_change,'$.id') id from household_markers
    union all
    select c.household_id,c.wine_id,p.value from household_markers c
      join json_tree(c.stock_change) p where p.key='writer_id' and p.value is not null
  ),
  pending as (
    select o.*, coalesce(r.status, 'PENDING') as reviewed, r.error_code as refusal
      from inventory_operations o join scope s on o.household_id = s.home
      left join inventory_upload_receipts r on ${reviewedRequestMatch}
      where s.manage = 1 and o.status = 'PENDING' and (s.wine is null or o.wine_id = s.wine)
  ),
  effects as (
    select o.*, 'ACCEPTED' as reviewed, null as refusal from inventory_operations o
      join scope s on o.household_id = s.home
      left join holdings f on f.household_id = s.home and f.wine_id = o.wine_id and f.location_id = o.source_location_id
      left join holdings t on t.household_id = s.home and t.wine_id = o.wine_id and t.location_id = o.destination_location_id
      left join bottle_allocations a on a.household_id = s.home and
        a.id = coalesce(json_extract(o.movement, '$.allocation_id'),
          json_extract(o.movement, '$.restored_allocation_id'), json_extract(o.movement, '$.closed_allocation_id'), o.id)
      where o.status = 'ACCEPTED' and o.stock_change is null and o.movement is not null and (s.wine is null or o.wine_id = s.wine)
        and (json_extract(o.movement, '$.source_revision_after') > coalesce(f.revision, 0)
          or json_extract(o.movement, '$.destination_revision_after') > coalesce(t.revision, 0)
          or json_extract(o.movement, '$.allocation_revision_after') > coalesce(a.revision, 0)
          or (o.operation_type = 'PICK_UP' and not exists (
            select 1 from bottle_allocations child where child.id = o.id and child.household_id = s.home))
          or json_extract(o.movement, '$.closed_allocation_revision_after') > coalesce((
            select child.revision from bottle_allocations child
              where child.id = json_extract(o.movement, '$.closed_allocation_id') and child.household_id = s.home), 0))
    union all
    select o.*, 'REJECTED', o.error_code from inventory_operations o
      join scope s on o.household_id=s.home
      join stock_allocations a on a.household_id=o.household_id and a.wine_id=o.wine_id
        and a.id=json_extract(o.movement,'$.allocation_id') and a.revision=json_extract(o.movement,'$.allocation_revision')
        and a.source_location_id=o.source_location_id and a.quantity>=o.quantity
      where o.status='REJECTED' and o.error_code='ALLOCATION_CHANGED'
        and (s.wine is null or o.wine_id=s.wine)
    union all
    -- A rejection can replace the queued row before its winning balance
    -- arrives. A later source or destination revision retires this guard.
    select o.*, 'REJECTED', o.error_code from inventory_operations o
      join scope s on o.household_id=s.home
      where o.status='REJECTED' and o.error_code='STALE_REVISION'
        and (s.wine is null or o.wine_id=s.wine) and o.operation_type in ('MOVE','HOLD','REMOVE','TAKE_OUT','DEPART')
        and json_extract(o.movement, '$.source_revision') is not null
        and not exists (select 1 from stock_positions p where p.household_id=o.household_id and p.wine_id=o.wine_id
          and ((p.location_id=o.source_location_id and p.revision<>json_extract(o.movement,'$.source_revision'))
            or (p.location_id=o.destination_location_id and p.revision<>json_extract(o.movement,'$.destination_revision'))))
    union all
    select * from pending
  )
  select 'holding' as kind, h.wine_id, h.household_id, json_object(
    'id', h.id, 'household_id', h.household_id, 'wine_id', h.wine_id, 'location_id', h.location_id,
    'producer', w.producer, 'cuvee', w.cuvee, 'vintage', w.vintage, 'color', w.color,
    'sweetness_category', w.sweetness_category, 'appellation', w.appellation, 'area', w.area,
    'format_ml', w.format_ml, 'location_code', l.code, 'quantity', h.quantity,
    'held_quantity', h.held_quantity, 'revision', h.revision, 'writer_id', h.writer_id
  ) as value
  from stock_positions h join scope s on s.home = h.household_id
  join wines w on w.id = h.wine_id and w.household_id = h.household_id and w.merged_into_wine_id is null
  join locations l on l.id = h.location_id and l.household_id = h.household_id
  where s.wine is null or h.wine_id = s.wine
  union all
  select 'allocation', a.wine_id, a.household_id, json_object(
    'id', a.id, 'household_id', a.household_id, 'wine_id', a.wine_id, 'source_location_id', a.source_location_id,
    'destination_location_id', a.destination_location_id, 'kind', a.kind, 'quantity', a.quantity,
    'revision', a.revision, 'updated_at', a.updated_at, 'writer_id', a.writer_id)
  from stock_allocations a join scope s on a.household_id = s.home
  where (s.wine is null or a.wine_id = s.wine)
    and (a.quantity > 0 or a.id in (
      select id from effects
      union all select json_extract(movement, '$.allocation_id') from effects
      union all select json_extract(movement, '$.restored_allocation_id') from effects))
  union all
  select 'operation', o.wine_id, o.household_id, json_object(
    'id', o.id, 'household_id', o.household_id, 'wine_id', o.wine_id,
    'operation_type', o.operation_type, 'quantity', o.quantity,
    'refusal', o.refusal,
    'blocked', o.status = 'PENDING' and (
      (o.operation_type='ADD' and o.wine_producer is not null and exists (
        select 1 from remapped h where h.household_id=o.household_id and h.wine_id<>o.wine_id
          and (h.id=o.id or h.id in (select child.id from inventory_operations child
            where child.household_id=o.household_id and json_extract(child.movement,'$.add_id')=o.id))
      ))
      -- The ADD writer itself may already have been superseded. Defer
      -- the provisional balance if a possible canonical rack advanced.
      -- No identity association is made on the strength of these fields.
      or (json_type(o.projection, '$.possible_revisions')='object' and exists (
        select 1 from household_markers c join wines w on w.id=c.wine_id and w.household_id=c.household_id
          join json_each(c.stock_change,'$.positions') p
        where c.wine_id<>o.wine_id and w.vintage is o.wine_vintage and w.format_ml=o.wine_format_ml
          and lower(w.color)=lower(o.wine_color) and w.merged_into_wine_id is null
          and json_extract(p.value,'$.location_id')=o.destination_location_id
          and json_extract(p.value,'$.revision')>coalesce((select value from json_each(o.projection,'$.possible_revisions')
            where key=c.wine_id),0)
      ))
      or (o.operation_type in ('TAKE_OUT','DEPART') and
        json_extract(o.projection, '$.legacy_debits_before') < (select count(*) from inventory_operations old
          where old.household_id=o.household_id and old.wine_id=o.wine_id and old.status='ACCEPTED'
            and old.movement is null and old.source_location_id=o.source_location_id))
      or exists (
      select 1 from inventory_operations winner where winner.household_id = o.household_id
        and winner.wine_id = o.wine_id and winner.status = 'ACCEPTED' and winner.movement is not null
        and (
          (winner.source_location_id = o.source_location_id and
            json_extract(winner.movement, '$.source_revision_after') = 1 + json_extract(o.movement, '$.source_revision'))
          or (winner.destination_location_id = o.source_location_id and
            json_extract(winner.movement, '$.destination_revision_after') = 1 + json_extract(o.movement, '$.source_revision'))
          or (coalesce(json_extract(winner.movement, '$.allocation_id'),
                json_extract(winner.movement, '$.restored_allocation_id'), json_extract(winner.movement, '$.closed_allocation_id'))
              = json_extract(o.movement, '$.allocation_id') and
            json_extract(winner.movement, '$.allocation_revision_after') = 1 + json_extract(o.movement, '$.allocation_revision'))
        )
    )),
    'status', case when o.reviewed in ('STOPPED','REJECTED') or exists (
      select 1 from json_each(o.movement, '$.dependencies') d
      left join inventory_operations dep on dep.id = d.value and dep.household_id = o.household_id
      left join inventory_upload_receipts dr on dr.id = d.value and dr.household_id = o.household_id and dr.user_id = o.user_id
      where dep.status = 'REJECTED' or (dep.status = 'ACCEPTED' and dep.wine_id<>o.wine_id)
         or (dep.id is null and dr.status in ('REJECTED','STOPPED'))
    ) then 'REJECTED' else o.status end,
    'source_location_id', o.source_location_id, 'destination_location_id', o.destination_location_id,
    'wine_producer', o.wine_producer, 'wine_cuvee', o.wine_cuvee, 'wine_vintage', o.wine_vintage,
    'wine_color', o.wine_color, 'wine_appellation', o.wine_appellation,
    'wine_area', o.wine_area, 'wine_format_ml', o.wine_format_ml,
    'movement', o.movement, 'projection', o.projection, 'created_at_client', o.created_at_client
  ) from effects o
`

export interface SnapshotRow {
  kind: "operation" | "holding" | "allocation"
  wine_id: string
  household_id: string
  value: string
}

export function readStock(snapshot: SnapshotRow[], locations: InventoryLocationRow[], wines: WineCatalogEntry[]) {
  const holdings: AuthoritativeHolding[] = []
  const operations: InventoryOperation[] = []
  const allocations: BottleAllocation[] = []
  for (const row of snapshot) {
    const value = JSON.parse(row.value)
    if (row.kind === "holding") holdings.push(value)
    else if (row.kind === "allocation") allocations.push(value)
    else operations.push({ ...value, blocked: Boolean(value.blocked),
      movement: parseMovement(value.movement), projection: parseMovement(value.projection) })
  }
  return projectCellar({ holdings, locations, operations, allocations, wines })
}

export const movementReceiptQuery = `
  with scope(home, author) as (values (?, ?))
  select o.id, case when o.status = 'PENDING' then coalesce(r.status, o.status) else o.status end as status,
    coalesce(o.error_code, r.error_code) as error_code, o.wine_id, o.source_location_id, o.destination_location_id,
    o.operation_type, o.quantity, o.movement, o.created_at_client, o.received_at_server
    from inventory_operations o join scope s on o.household_id = s.home and o.user_id = s.author
    left join inventory_upload_receipts r on ${reviewedRequestMatch}
  union all
  select r.id, r.status, r.error_code, json_extract(r.request, '$.wine_id'),
    json_extract(r.request, '$.source_location_id'), json_extract(r.request, '$.destination_location_id'),
    json_extract(r.request, '$.operation_type'), json_extract(r.request, '$.quantity'), json_extract(r.request, '$.movement'),
    json_extract(r.request, '$.created_at_client'), r.recorded_at
    from inventory_upload_receipts r join scope s on r.household_id = s.home and r.user_id = s.author
    where r.status in ('REJECTED', 'STOPPED') and json_valid(r.request)
      and not exists(select 1 from inventory_operations o where o.id = r.id)
  order by created_at_client desc
`
