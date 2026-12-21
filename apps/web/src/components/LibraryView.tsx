import { useRef, useState } from "react"
import { openDisputes, setAside, type Receipt } from "../data/libraryDeposit"
import { formatWineVolume } from "../data/wineCatalog"
import { useLanguage } from "../i18n/useLanguage"
import { LibrarySearch } from "./LibrarySearch"
import { useLibrary } from "./useLibrary"

const reasons: Record<string, string> = {
  missing_source: "A cited source is missing. This sheet cannot be shared.",
  inconsistent_source: "A source does not match the cited address.",
  invalid_dates: "The documented dates are inconsistent.",
  ambiguous_identity: "The documented identity is ambiguous.",
  invalid_document: "Unreadable or unsupported research file.",
}
const outcomes = {
  invalid: "Not integrated", private: "Private archive · sharing not authorized",
  pending: "Processing", shared: "Integrated", partial: "Partly integrated",
}

function Issue({ receipt, householdId }: { receipt: Receipt; householdId: string }) {
  const { t } = useLanguage()
  const { refresh, deposit } = useLibrary()
  const replacement = useRef<HTMLInputElement>(null)
  const [message, setMessage] = useState("")
  const [copy, setCopy] = useState("")
  const issue = receipt.issue!
  const reason = t(reasons[issue.code] ?? reasons.invalid_document)
  async function copyRequest() {
    // No filenames, inventory labels, household IDs, URLs or document body.
    const subject = issue.code === "invalid_document" ? "" : issue.subject
    const text = [t("Please correct the research sheet."), subject, reason,
      t("Check the original references. Never invent a source. Return the corrected JSON file.")].filter(Boolean).join(" ")
    try { await navigator.clipboard.writeText(text); setCopy(""); setMessage(t("Copied")) }
    catch { setMessage(""); setCopy(text) }
  }
  async function change() {
    try { await setAside(householdId, receipt, !issue.aside); refresh() }
    catch { setMessage(t("Check your connection and try again.")) }
  }
  return <article className="library-issue">
    <strong>{issue.subject}</strong>
    <small>{receipt.filename}</small>
    <p>{reason}</p>
    <div className="library-actions">
      <input type="file" accept=".json,application/json" hidden ref={replacement}
        aria-label={t("Deposit corrected sheet")} onChange={event => {
          const file = event.target.files?.[0]
          event.target.value = ""
          if (file) void deposit([file], receipt.id)
        }} />
      <button type="button" onClick={() => replacement.current?.click()}>{t("Deposit corrected sheet")}</button>
      <button type="button" onClick={copyRequest}>{t("Copy request for ChatGPT")}</button>
      <button type="button" onClick={change}>{issue.aside ? t("Resume") : t("Set aside")}</button>
    </div>
    {message && <small role="status">{message}</small>}
    {copy && <textarea readOnly aria-label={t("Correction request")} rows={5}
      onFocus={e => e.currentTarget.select()} value={copy} />}
  </article>
}

export function LibraryView({ householdId, isOnline, onCatalog }: {
  householdId: string; isOnline: boolean; onCatalog?: () => void
}) {
  const { t } = useLanguage()
  const { receipts, deposit, pending, limited, failed, retrying, refresh } = useLibrary()
  const input = useRef<HTMLInputElement>(null)
  const [reading, setReading] = useState(false)
  const choose = () => input.current?.click()
  const issues = receipts.filter(row => row.issue?.open)
  const conflicts = openDisputes(receipts)
  const count = receipts.filter(r => r.status === "shared").length
  return <main className="library-view">
    <header className="dinner-heading">
      <h1>{t("Library")}</h1>
      {onCatalog && <button type="button" onClick={onCatalog}>{t("My catalog")}</button>}
    </header>
    {isOnline ? <LibrarySearch householdId={householdId} /> : <p>{t("Reconnect to search the library.")}</p>}
    <section className="library-deposit">
      <input type="file" accept=".json,application/json" hidden multiple ref={input}
        aria-label={t("Research sheets")} onChange={async event => {
          const files = Array.from(event.target.files ?? [])
          event.target.value = ""
          if (!files.length) return
          setReading(true)
          try { await deposit(files) } finally { setReading(false) }
        }} />
      <button type="button" className="dinner-primary" disabled={reading} onClick={choose}>
        {t("Deposit research sheets")}</button>
      <small>{t("JSON · No stock entry")}</small>
      <div role="status">
        {failed && <p>{t("File storage unavailable. Select your files again.")}</p>}
        {limited && <button type="button" onClick={refresh}>{t("Updates pending. Retry now.")}</button>}
        {reading || pending ? <p>{!isOnline ? t("Waiting for connection") : retrying ?
          t("Retrying automatically") : t("Processing")} {pending || ""}</p> :
          count > 0 && <p>{t(count === 1 ? "One sheet integrated" : "{count} sheets integrated", { count: String(count) })}</p>}
        {issues.length > 0 && <strong>{t(issues.length === 1 ? "One point to clarify" : "{count} points to clarify",
          { count: String(issues.length) })}</strong>}
      </div>
    </section>
    {issues.map(r => <Issue key={r.id} receipt={r} householdId={householdId} />)}
    {conflicts.map(d => <details className="library-history" key={[d.product_id, d.vintage, d.format_ml, d.color].join("/")}>
      <summary>{t("Diverging opinions")} · {d.product} {d.vintage} · {formatWineVolume(d.format_ml)}</summary>
      <small>{t("No action required")}</small>
      {d.opinions.map((v, i) => <p key={i}>
        {v.payload.first_trial_year && <small>{t("First trial")} · {v.payload.first_trial_year}</small>}
        <strong>{v.payload.best_start_year}–{v.payload.best_end_year}</strong> · {v.sources.map(s => s.title).join(" · ")}
      </p>)}
    </details>)}
    {receipts.length > 0 && <details className="library-history">
      <summary>{t("My deposits")} · {receipts.length}</summary>
      {receipts.map(r => <div key={r.id} className="library-record">
        <strong>{r.title}</strong><small>{r.filename} · {r.created_at.slice(0, 10)}</small>
        <span>{r.issue?.replaced ? t("Replaced by a later attempt") :
          r.issue && !r.issue.open && !r.issue.aside ? t("Superseded issue") : t(outcomes[r.status])}</span>
        {r.shared_count > 0 && <small>{t("{count} shared contributions", { count: String(r.shared_count) })}</small>}
        {r.status === "private" && <small>{t("Sharing requires verified sources and authorization for this household.")}</small>}
        {r.issue?.aside && <Issue receipt={r} householdId={householdId} />}
      </div>)}
    </details>}
  </main>
}
