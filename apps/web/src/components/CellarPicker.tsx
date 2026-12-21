import { useLanguage } from "../i18n/useLanguage"
import { useDinner } from "./DinnerContext"

export function CellarPicker({ locations, onChange }: {
  locations: ReadonlyArray<{ cellar_id: string; cellar_name: string }>
  onChange?: () => void
}) {
  const { t, language } = useLanguage()
  const { cellarIds, setCellarIds } = useDinner()
  const cellars = [...new Map(locations.map((location) => [location.cellar_id, location.cellar_name]))]
    .sort((a, b) => a[1].localeCompare(b[1], language, { numeric: true }))
  function choose(ids: string[]) {
    setCellarIds(ids)
    onChange?.()
  }
  return <div className="cellar-picker" role="group" aria-label={t("Storage cellar")}>
    <button type="button" aria-pressed={!cellarIds.length} onClick={() => choose([])}>{t("All cellars")}</button>
    {cellars.map(([id, name]) => {
      const active = cellarIds.includes(id)
      return <button type="button" key={id} aria-pressed={active}
        onClick={() => choose(active ? cellarIds.filter((key) => key !== id) : [...cellarIds, id])}>
        {active && <span aria-hidden="true">✓ </span>}{name}
      </button>
    })}
    {cellarIds.some((id) => !cellars.some(([key]) => key === id)) &&
      <button type="button" onClick={() => choose([])}>{t("Unavailable cellar · reset")}</button>}
  </div>
}
