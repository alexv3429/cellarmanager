import { useQuery } from "@powersync/react"
import { useMemo } from "react"
import { locationsQuery, readLocation, readStock, stockSnapshotQuery, type RawLocation, type SnapshotRow } from "../data/inventorySnapshot"
import type { CsvExportWine } from "../data/csvExport"

export type { InventoryLocationRow } from "../data/inventorySnapshot"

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
    certifications,
    wine_reference_type,
    wine_reference_id,
    format_ml
  from wines
  where household_id = ?
    and merged_into_wine_id is null
    and (? is null or id = ?)
  order by producer, cuvee, vintage
`

export function useCellarStock(householdId: string, canManage: boolean, wineId: string | null = null) {
  const snapshot = useQuery<SnapshotRow>(stockSnapshotQuery, [householdId, wineId, Number(canManage)])
  const { data: rows, error: locationsError, isLoading: locationsLoading } =
    useQuery<RawLocation>(locationsQuery, [householdId])
  const { data: wines, error: winesError, isLoading: winesLoading } =
    useQuery<CsvExportWine>(WINE_CATALOG_QUERY, [householdId, wineId, wineId])
  const storage = useMemo(() => {
    const allLocations = rows.filter((l) => l.household_id === householdId).map(readLocation)
    const locations = allLocations.filter((l) => l.active)
    return { allLocations, locations, allLocationsById: new Map(allLocations.map((l) => [l.id, l])),
      locationsById: new Map(locations.map((l) => [l.id, l])) }
  }, [rows, householdId])
  const catalog = useMemo(() => wines.filter((w) => w.household_id === householdId && (!wineId || w.id === wineId)),
    [wines, householdId, wineId])
  const stock = useMemo(() => readStock(
    snapshot.data.filter((row) => row.household_id === householdId && (!wineId || row.wine_id === wineId)
      && (canManage || row.kind !== "operation" || JSON.parse(row.value).status === "ACCEPTED")),
    storage.allLocations,
    catalog,
  ), [snapshot.data, storage, catalog, canManage, householdId, wineId])
  return {
    ...stock, ...storage, catalog, winesLoading, winesError,
    error: snapshot.error ?? locationsError ?? winesError,
    isLoading: snapshot.isLoading || locationsLoading || winesLoading,
  }
}
