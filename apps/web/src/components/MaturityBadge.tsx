import { useCallback, useMemo, useState, type ReactNode } from "react"
import { formatLocalizedDate } from "../i18n/formatting"
import { useLanguage } from "../i18n/useLanguage"
import { SnapshotContext, maturityLabel, maturitySourceLabel, type Decision, type Snapshot } from "./useMaturity"
import "./MaturityBadge.css"

// Mounted inside the authenticated household and keyed by user, household and
// role. A signed-out user leaves no personal recommendations in browser storage.
export function MaturityScope({ children }: { children: ReactNode }) {
  const [snapshot, save] = useState<Snapshot | null>(null)
  const [revision, setRevision] = useState(0)
  const invalidate = useCallback(() => {
    save(null)
    setRevision((value) => value + 1)
  }, [])
  const value = useMemo(() => ({ snapshot, save, revision, invalidate }), [snapshot, revision, invalidate])
  return <SnapshotContext.Provider value={value}>{children}</SnapshotContext.Provider>
}

export function MaturityBadge({ item, isOnline = true, loading, error }: {
  item?: Decision | null
  isOnline?: boolean
  loading?: boolean
  error?: boolean
}) {
  const { language, t } = useLanguage()
  const row = loading || error || (!isOnline && !item?.asOfDate) ? undefined : item
  const state = row?.state ?? (row ? "unknown" : "pending")
  const label = t(maturityLabel(row))
  const source = maturitySourceLabel(row?.effectiveSource)
  const description = row?.state
    ? [source ? t(source) : "", row.firstTrialYear, `${row.bestStartYear}–${row.bestEndYear}`].filter(Boolean).join(" · ")
    : undefined
  return <span className={`maturity-dot maturity-dot--${state}`} title={description}
    data-source={row?.effectiveSource} data-as-of={row?.asOfDate}>
    {label}
    {!isOnline && row?.asOfDate ? <time dateTime={row.asOfDate}>
      {formatLocalizedDate(`${row.asOfDate}T12:00:00`, language)}
    </time> : null}
  </span>
}
