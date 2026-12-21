// PowerSync normally applies a complete checkpoint in one transaction.
// For partial deliveries, any leg or the journal supplies the latest state
// for this wine. Expand one snapshot per wine, never every historical delta.
// SQLite's single max() selects the other columns from the winning row.
// Ties are identical copies of the same accepted operation.
export function stockCheckpoints(scoped: boolean) {
  const scope = scoped ? "and household_id = (select home from scope) and ((select wine from scope) is null or wine_id = (select wine from scope))" : ""
  return `
    markers as (
      select household_id, wine_id, stock_change from inventory_operations
        where status='ACCEPTED' and stock_change is not null ${scope}
      union all
      select household_id, wine_id, stock_change from holdings where stock_change is not null ${scope}
      union all
      select household_id, wine_id, stock_change from bottle_allocations where stock_change is not null ${scope}
    ),
    latest as (
      select m.household_id, m.wine_id, m.stock_change, max(json_extract(m.stock_change,'$.version')) version
      from markers m join wines w on w.household_id=m.household_id and w.id=m.wine_id
        and w.merged_into_wine_id is null
      group by m.household_id,m.wine_id
    ),
    newer_positions as (
      select c.household_id, c.wine_id, json_extract(p.value, '$.location_id') location_id,
        json_extract(p.value, '$.id') id, json_extract(p.value, '$.quantity') quantity,
        json_extract(p.value, '$.held_quantity') held_quantity,
        coalesce(json_extract(p.value, '$.writer_id'), json_extract(c.stock_change, '$.id')) writer_id,
        json_extract(p.value, '$.revision') revision
      from latest c join json_each(c.stock_change, '$.positions') p
      left join holdings h on h.household_id=c.household_id and h.wine_id=c.wine_id
        and h.location_id=json_extract(p.value, '$.location_id')
      where h.id is null or (h.id=json_extract(p.value, '$.id') and h.revision<=json_extract(p.value, '$.revision'))
    ),
    stock_positions as (
      select household_id,wine_id,location_id,id,quantity,held_quantity,json_extract(stock_change,'$.id') writer_id,revision
      from holdings h where not exists (select 1 from newer_positions p where p.household_id=h.household_id
        and p.wine_id=h.wine_id and p.location_id=h.location_id) ${scope}
      union all select * from newer_positions
    ),
    stock_allocations as (
      select household_id,wine_id,id,source_location_id,destination_location_id,kind,quantity,
        json_extract(stock_change,'$.id') writer_id,updated_at,revision
      from bottle_allocations a where not exists (select 1 from latest c where c.household_id=a.household_id
        and c.wine_id=a.wine_id) ${scope}
      union all
      select c.household_id,c.wine_id,json_extract(p.value, '$.id'),
        json_extract(p.value, '$.source_location_id'), json_extract(p.value, '$.destination_location_id'),
        json_extract(p.value, '$.kind'), json_extract(p.value, '$.quantity'),
        coalesce(json_extract(p.value, '$.writer_id'),json_extract(c.stock_change, '$.id')),
        a.updated_at, json_extract(p.value, '$.revision')
      from latest c join json_each(c.stock_change, '$.allocations') p
      left join bottle_allocations a on a.household_id=c.household_id and a.wine_id=c.wine_id
        and a.id=json_extract(p.value, '$.id')
    )`
}
