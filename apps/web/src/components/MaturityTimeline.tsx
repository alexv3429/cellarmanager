import { useLanguage } from "../i18n/useLanguage"

interface Milestones {
  firstTrialYear: number | null
  bestStartYear: number | null
  bestEndYear: number | null
}

/** Years are inclusive: the optimal period ends at the end of bestEndYear. */
export function MaturityTimeline({ years, today = new Date() }: { years: Milestones; today?: Date }) {
  const { t } = useLanguage()
  const { firstTrialYear: first, bestStartYear: start, bestEndYear: end } = years
  const known = [first, start, end].filter((year): year is number => year !== null && Number.isInteger(year))
  const invalid = (first !== null && start !== null && first > start) ||
    (start !== null && end !== null && start > end) || (first !== null && end !== null && first > end)
  const incomplete = known.length < 3
  const currentYear = today.getFullYear()
  const currentStart = new Date(currentYear, 0, 1).getTime()
  const nextStart = new Date(currentYear + 1, 0, 1).getTime()
  const currentPosition = currentYear + (today.getTime() - currentStart) / (nextStart - currentStart)
  const from = Math.min(currentYear, ...known) - 1
  const to = Math.max(currentYear + 1, ...known.map((year) => year + 1)) + 1
  const percent = (year: number) => 100 * (year - from) / (to - from)
  const segment = (kind: string, left: number, right: number) => right > left ? <span
    aria-hidden="true" className={`maturity-timeline__segment maturity-timeline__segment--${kind}`}
    data-segment={kind} key={kind} style={{ left: `${percent(left)}%`, width: `${percent(right) - percent(left)}%` }} /> : null

  return <div className="maturity-timeline">
    {known.length > 0 && !invalid ? <>
      <div className="maturity-timeline__chart" role="img" aria-label={t("Drinking timeline. Today: {year}.", { year: String(currentYear) })}>
        <span className="maturity-timeline__today-label" aria-hidden="true"
          style={{ left: `clamp(3.2rem, ${percent(currentPosition)}%, calc(100% - 3.2rem))` }}>{t("Today")} · {currentYear}</span>
        <div className="maturity-timeline__track">
          {first !== null ? segment("waiting", from, first) : null}
          {first !== null && start !== null ? segment("tasting", first, start) : null}
          {start !== null && end !== null ? segment("optimal", start, end + 1) : null}
          {[first, start, end === null ? null : end + 1].map((year, index) => year === null ? null :
            <span aria-hidden="true" className="maturity-timeline__tick"
              key={`${year}-${index}`} style={{ left: `${percent(year)}%` }} />)}
          <span aria-hidden="true" className="maturity-timeline__today" style={{ left: `${percent(currentPosition)}%` }} />
        </div>
      </div>
      <ul className="maturity-timeline__legend">
        <li><span className="maturity-timeline__swatch maturity-timeline__swatch--waiting" />{t("Waiting")}</li>
        <li><span className="maturity-timeline__swatch maturity-timeline__swatch--tasting" />{t("First tasting")}</li>
        <li><span className="maturity-timeline__swatch maturity-timeline__swatch--optimal" />{t("Estimated optimum")}</li>
      </ul>
    </> : null}
    {incomplete ? <p>{t("Some dates are missing; only known periods are shown.")}</p> : null}
    {invalid ? <p>{t("These dates are inconsistent, so the timeline cannot be displayed.")}</p> : null}
    <dl className="wine-maturity__window">
      <div><dt>{t("Start tasting")}</dt><dd>{first ?? "—"}</dd></div>
      <div><dt>{t("Probable optimal period starts")}</dt><dd>{start ?? "—"}</dd></div>
      <div><dt>{t("Probable optimal period ends")}</dt><dd>{end ?? "—"}</dd></div>
    </dl>
  </div>
}
