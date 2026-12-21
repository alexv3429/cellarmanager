import { useQuery } from "@powersync/react"
import { useMemo } from "react"
import {
  type AuthoritativeHolding, type InventoryLocation, type InventoryOperation, projectHoldings,
} from "../data/inventoryProjection"
import type { WineCatalogEntry } from "../data/wineCatalog"

export interface InventoryLocationRow extends InventoryLocation {
  cellar_id: string
  cellar_name: string
}

const HOLDINGS_QUERY = `
  select
    h.id,
    h.household_id,
    h.wine_id,
    h.location_id,
    w.producer,
    w.cuvee,
    w.vintage,
    w.color,
    w.sweetness_category,
    w.appellation,
    w.area,
    w.format_ml,
    l.code as location_code,
    h.quantity,
    h.revision,
    null as operation
  from holdings h
  join wines w on w.id = h.wine_id and w.household_id = h.household_id
  join locations l on l.id = h.location_id and l.household_id = h.household_id
  where h.household_id = ?
    and (? is null or h.wine_id = ?)
  union all
  select o.id, o.household_id, o.wine_id, null, null, null, null,
    null, null, null, null, null, null, null, null,
    json_object(
      'id', o.id, 'household_id', o.household_id, 'wine_id', o.wine_id,
      'operation_type', o.operation_type, 'quantity', o.quantity, 'status', o.status,
      'source_location_id', o.source_location_id, 'destination_location_id', o.destination_location_id,
      'wine_producer', o.wine_producer, 'wine_cuvee', o.wine_cuvee, 'wine_vintage', o.wine_vintage,
      'wine_color', o.wine_color, 'wine_appellation', o.wine_appellation,
      'wine_area', o.wine_area, 'wine_format_ml', o.wine_format_ml
    ) as operation
  from inventory_operations o
  where o.household_id = ? and o.status = 'PENDING' and ? = 1
    and (? is null or o.wine_id = ?)
`

const LOCATIONS_QUERY = `
  select
    l.id,
    l.household_id,
    l.cellar_id,
    l.code,
    c.name as cellar_name
  from locations l
  join cellars c on c.id = l.cellar_id and c.household_id = l.household_id
  where l.household_id = ?
    and coalesce(l.is_active, 1) = 1
    and coalesce(c.is_active, 1) = 1
  order by
    c.name,
    coalesce(l.display_order, 2147483647),
    l.code
`

const WINE_CATALOG_QUERY = `
  select
    id,
    household_id,
    producer,
    cuvee,
    vintage,
    color,
    sweetness_category,
    appellation,
    area,
    country,
    classification,
    vineyard,
    grape_composition,
    alcohol_percent,
    wine_reference_type,
    wine_reference_id,
    format_ml
  from wines
  where household_id = ?
    and merged_into_wine_id is null
    and (? is null or id = ?)
  order by producer, cuvee, vintage
`


// Read balances and outstanding writes in ONE SQLite snapshot. Two independent
// subscriptions can briefly count a just-synchronized removal twice.
export function useCellarStock(householdId: string, canManage: boolean, wineId: string | null = null) {
  const snapshot = useQuery<AuthoritativeHolding & { operation: string | null }>(
    HOLDINGS_QUERY, [householdId, wineId, wineId, householdId, Number(canManage), wineId, wineId],
  )
  const { data: locations, error: locationsError, isLoading: locationsLoading } =
    useQuery<InventoryLocationRow>(LOCATIONS_QUERY, [householdId])
  const { data: wines, error: winesError, isLoading: winesLoading } =
    useQuery<WineCatalogEntry>(WINE_CATALOG_QUERY, [householdId, wineId, wineId])
  const locationsById = useMemo(() => new Map(locations.map((location) => [location.id, location])), [locations])
  const stock = useMemo(() => {
    const balances: AuthoritativeHolding[] = []
    const pendingOperations: InventoryOperation[] = []
    for (const row of snapshot.data) {
      if (row.household_id !== householdId || (wineId && row.wine_id !== wineId)) continue
      if (row.operation == null) balances.push(row)
      else if (canManage) pendingOperations.push(JSON.parse(row.operation) as InventoryOperation)
    }
    const holdings = projectHoldings({ holdings: balances, locations, operations: pendingOperations, wines })
    const knownWineIds = new Set(wines.map((wine) => wine.id))
    const pendingNewWineIds = new Set(pendingOperations
      .filter((op) => op.operation_type === "ADD" && op.wine_producer && op.wine_cuvee && !knownWineIds.has(op.wine_id))
      .map((op) => op.wine_id))
    return { holdings, pendingOperations, pendingNewWineIds }
  }, [snapshot.data, locations, wines, canManage, householdId, wineId])
  return {
    ...stock, locations, locationsById, wines, winesLoading, winesError,
    error: snapshot.error ?? locationsError ?? winesError,
    isLoading: snapshot.isLoading || locationsLoading || winesLoading,
  }
}
