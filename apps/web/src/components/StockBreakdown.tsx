import type { ProjectedHolding } from "../data/inventoryProjection"
import { useLanguage } from "../i18n/useLanguage"
import { formatLocalizedNumber } from "../i18n/formatting"

type Breakdown = Pick<ProjectedHolding, "quantity" | "held_quantity" | "away_quantity" | "transit_quantity" | "recheck_required">

export function stockBreakdown(row: Breakdown, language: "en" | "fr",
  t: (key: string, values?: Record<string, string>) => string) {
  const { held_quantity: held = 0, away_quantity: away = 0, transit_quantity: transit = 0 } = row
  if (!(held || away || transit)) return ""
  const amount = (label: string, count: number) => t(label, { count: formatLocalizedNumber(count, language) })
  return [
    !row.recheck_required && amount("Available · {count}", row.quantity),
    held && amount("Reserved here · {count}", held),
    away && amount("Taken out · {count}", away),
    transit && amount("In transit · {count}", transit),
  ].filter(Boolean).join(" / ")
}

export function StockBreakdown({ row }: { row: Breakdown }) {
  const { language, t } = useLanguage()
  const summary = stockBreakdown(row, language, t)
  return summary ? <span className="stock-breakdown">{summary}</span> : null
}
