import { useState } from "react"
import { initialBrowse, type InventoryBrowseFilters, type InventoryBrowseLocation } from "../data/inventoryBrowsing"
import { useLanguage } from "../i18n/useLanguage"

interface Props {
  filters: InventoryBrowseFilters
  update: (patch: Partial<InventoryBrowseFilters>) => void
  locations: readonly InventoryBrowseLocation[]
  colors: string[]
  isOnline: boolean
  onScan: () => void
  loading: boolean
}

export function InventoryFilters({ filters, update, locations, colors, isOnline, onScan, loading }: Props) {
  const { t } = useLanguage()
  const [expanded, setExpanded] = useState(false)
  const { cellarIds, color, locationId, search, ready, order } = filters
  const cellars = new Map(locations.map((location) => [location.cellar_id, location.cellar_name]))
  const selected = locations.find((location) => location.id === locationId)
  const active = cellarIds.length + Number(!!locationId) + Number(!!color) + Number(order !== "wine")
  const sortNames = {
    wine: ready ? t("Priority") : t("Producer"),
    location: t("Location"),
    vintage: t("Oldest first"),
    quantity: t("Most bottles first"),
  }

  function toggleCellar(id: string) {
    const next = cellarIds.includes(id) ? cellarIds.filter((value) => value !== id) : [...cellarIds, id]
    update({
      cellarIds: next,
      locationId: selected && (!next.length || next.includes(selected.cellar_id)) ? selected.id : null,
    })
  }

  return <div className="inventory-filters" role="search" aria-label={t("Find bottles")}>
    <input type="search" value={search} aria-label={t("Search")}
      onChange={(event) => update({ search: event.target.value })}
      placeholder={t("Producer, cuvée, vintage, cellar…")} />
    <button type="button" aria-expanded={expanded} aria-controls="inventory-options"
      onClick={() => setExpanded(!expanded)}>
      {t("Filters")}{active > 0 ? " · " + active : ""}
    </button>
    <button type="button" disabled={!isOnline} aria-pressed={ready && isOnline}
      title={isOnline ? t("Ready to drink or worth checking now") : t("Connect for maturity guidance")}
      onClick={() => update({ ready: !ready })}>{t("Drink now")}</button>
    <div hidden={!expanded} className="inventory-options" id="inventory-options">
      <fieldset>
        <legend>{t("Cellars")}</legend>
        <div className="inventory-cellar-options">
          <button type="button" aria-pressed={cellarIds.length === 0}
            onClick={() => update({ cellarIds: [], locationId: null })}>{t("All cellars")}</button>
          {Array.from(cellars, ([id, name]) =>
            <button type="button" key={id} aria-pressed={cellarIds.includes(id)}
              onClick={() => toggleCellar(id)}>{name}</button>)}
        </div>
      </fieldset>
      <label>{t("Color")}
        <select value={color} onChange={(event) => update({ color: event.target.value })}>
          <option value="">{t("All colors")}</option>
          {colors.map((value) => <option value={value} key={value}>{t(value)}</option>)}
        </select>
      </label>
      <label>{t("Sort by")}
        <select value={order} onChange={(event) => update({ order: event.target.value as InventoryBrowseFilters["order"] })}>
          {Object.entries(sortNames).map(([key, name]) => <option value={key} key={key}>{name}</option>)}
        </select>
      </label>
      <label>{t("Location")}
        <select value={locationId ?? ""} onChange={(event) => update({ locationId: event.target.value || null })}>
          <option value="">{t("All locations")}</option>
          {locations.filter((item) => !cellarIds.length || cellarIds.includes(item.cellar_id)).map((item) =>
            <option key={item.id} value={item.id}>{item.cellar_name} / {item.code}</option>)}
        </select>
      </label>
      <button type="button" disabled={loading || locations.length === 0} onClick={onScan}>{t("Scan a location QR code")}</button>
    </div>
    {active || search || ready ? <div className="inventory-selected">
      {!expanded ? <>
        {cellarIds.map((id) => <button key={id} type="button" onClick={() => toggleCellar(id)}>
          {cellars.get(id) ?? t("Cellar")} ×
        </button>)}
        {locationId ? <button type="button" onClick={() => update({ locationId: null })}>{selected?.code ?? t("Location")} ×</button> : null}
        {color ? <button type="button" onClick={() => update({ color: "" })}>{t(color)} ×</button> : null}
        {order !== "wine" ? <button type="button" onClick={() => update({ order: "wine" })}>{sortNames[order]} ×</button> : null}
      </> : null}
      <button type="button" onClick={() => update(initialBrowse)}>{t("Clear filters")}</button>
    </div> : null}
  </div>
}
