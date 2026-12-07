import type { FactComparisonChange, FactComparisonDetail } from "../data/commonLibraryFactRevisions"
import { useLanguage } from "../i18n/useLanguage"
import { EvidenceReference } from "./EvidenceReference"

const origins: Record<string, string> = { documented_fact: "Documented fact", producer_statement: "Producer statement",
  editorial_estimate: "Editorial estimate", recommendation: "Recommendation" }
function FactDetail({ fact, heading }: { fact: FactComparisonDetail; heading: string }) {
  const { t } = useLanguage()
  return <div><strong>{t(heading)}</strong><p>{fact.subjectName} · {t(origins[fact.origin] ?? fact.origin)}</p>
    {fact.firstVintage ? <p>{t("Vintage")}: {fact.firstVintage}{fact.lastVintage === null ? ` · ${t("and later vintages")}`
      : fact.lastVintage !== fact.firstVintage ? `–${fact.lastVintage}` : ""}</p> : null}
    {fact.color ? <p>{t("Color")}: {t(fact.color)}</p> : null}
    {fact.values.map((value) => <p key={value.label}>{t(value.label)}: {value.label === "Nature" || value.label === "Confidence" ? t(value.value) : value.value}</p>)}
    {fact.sources.length ? <details><summary>{t("Sources and rights")}</summary><ul>{fact.sources.map((source, index) => <li key={`${source.name}:${source.role}:${index}`}>
      <EvidenceReference name={source.name} url={source.url} />
      {` · ${t(source.role)} · ${t(source.status)} · ${t(source.rights)}`}
    </li>)}</ul></details> : <p>{t("No source is recorded for this fact.")}</p>}
  </div>
}
export function FactComparisonView({ changes, targetLabel = "Proposed information" }: { changes: FactComparisonChange[]; targetLabel?: string }) {
  const { t } = useLanguage()
  return <ul className="drinking-window-review-list">{changes.map((change, index) => <li key={`${change.previous?.id ?? "new"}:${change.candidate?.id ?? "removed"}:${index}`}>
    <strong>{t(change.action === "add" ? "Addition" : change.action === "modify" ? "Correction" : "Removal")}</strong>
    {change.previous ? <FactDetail fact={change.previous} heading="Currently published" /> : null}
    {change.candidate ? <FactDetail fact={change.candidate} heading={targetLabel} /> : null}
    {change.reason ? <p>{t("Reason")}: {change.reason}</p> : null}
  </li>)}</ul>
}
