import { useState } from "react"
import { previewImportedProducerStyle, stageImportedProducerStyle, previewImportedPlaceFact, stageImportedPlaceFact,
  previewImportedCuveeFact, stageImportedCuveeFact, previewImportedCuveeStructure, stageImportedCuveeStructure,
  type ImportedCuveeField } from "../data/drinkingWindowProfileExchange"
import { useLanguage } from "../i18n/useLanguage"
import { Notice } from "./Notice"

type Candidate = { key: string; label: string; preview: () => Promise<{ status: string; previewSha256: string }>;
  stage: (hash: string) => Promise<void> }
type Examined = Candidate & { status: string; hash: string }
export type KnowledgeBatchSummary = { examined: number; ready: number; reused: number; conflicts: number; unsupported: number; attention: number; prepared: number }
const issueLabels: Record<string, string> = { conflict: "Existing information differs; prepare a correction from the library",
  missing_identity: "Confirm the shared producer and cuvée identities first", unsupported: "This type is kept in the file; importing it is not yet supported",
  invalid_language: "Check the language in the profile", invalid_color: "Check the cuvée color in the profile",
  invalid_structure: "Check the sensory values in the profile", missing_text: "This information has no usable text",
  missing_style: "No general style was supplied in this file", error: "Unable to inspect this information" }
function records(value: unknown): Record<string, unknown>[] {
  return Array.isArray(value) ? value.filter((item): item is Record<string, unknown> => !!item && typeof item === "object" && !Array.isArray(item)) : []
}
function candidates(profileId: string, document: Record<string, unknown>, kind: string): Candidate[] {
  const result: Candidate[] = []
  if (kind === "producer") {
    const language = typeof document.language === "string" ? document.language : ""
    const producer = document.producer && typeof document.producer === "object" && !Array.isArray(document.producer)
      ? document.producer as Record<string, unknown> : {}
    if (typeof producer.general_style === "string" && producer.general_style.trim()) result.push({ key: "style", label: "General style of this producer",
      preview: () => /^[a-z]{2}(-[A-Z]{2})?$/.test(language) ? previewImportedProducerStyle(profileId, language)
        : Promise.resolve({ status: "invalid_language", previewSha256: "" }),
      stage: (hash) => stageImportedProducerStyle(profileId, language, hash) })
    for (const cuvee of records(document.cuvees)) {
      if (typeof cuvee.id !== "string") continue
      const id = cuvee.id, name = typeof cuvee.name === "string" ? cuvee.name : "Cuvée"
      for (const [field, label] of [["grape", "Grape"], ["site_description", "Terroir"], ["style_summary", "Wine style"]] as [ImportedCuveeField, string][]) {
        if (typeof cuvee[field] !== "string" || !cuvee[field].trim()) continue
        result.push({ key: `${id}:${field}`, label: `${name} · ${label}`,
          preview: () => previewImportedCuveeFact(profileId, id, field), stage: (hash) => stageImportedCuveeFact(profileId, id, field, hash) })
      }
    }
    records(document.structure_profiles).forEach((value, index) => {
      const cuvee = records(document.cuvees).find((item) => item.id === value.cuvee_id)
      const name = typeof cuvee?.name === "string" ? cuvee.name : "Cuvée"
      result.push({ key: `structure:${index}`, label: `${name} · Sensory profile`,
        preview: () => previewImportedCuveeStructure(profileId, index), stage: (hash) => stageImportedCuveeStructure(profileId, index, hash) })
    })
  } else records(document.facts).forEach((_value, index) => result.push({ key: `place:${index}`, label: `Information ${index + 1}`,
    preview: () => previewImportedPlaceFact(profileId, index), stage: (hash) => stageImportedPlaceFact(profileId, index, hash) }))
  return result
}

/** Batch operations reuse the individually guarded server previews and writes. */
export function ImportKnowledgeBatch({ profileId, document, kind, isOnline, onSummary }: {
  profileId: string; document: Record<string, unknown>; kind: string; isOnline: boolean; onSummary?: (summary: KnowledgeBatchSummary) => void
}) {
  const { t } = useLanguage()
  const [examined, setExamined] = useState<Examined[] | null>(null)
  const [busy, setBusy] = useState(false)
  const [message, setMessage] = useState("")
  const entries = candidates(profileId, document, kind)
  async function inspect() {
    setBusy(true); setMessage(""); setExamined(null)
    const results: Examined[] = []
    for (const entry of entries) {
      try { const preview = await entry.preview(); results.push({ ...entry, status: preview.status, hash: preview.previewSha256 }) }
      catch { results.push({ ...entry, status: "error", hash: "" }) }
    }
    setExamined(results); onSummary?.({ examined: results.length, ready: results.filter((item) => item.status === "ready").length,
      reused: results.filter((item) => item.status === "already_staged" || item.status === "already_present").length,
      conflicts: results.filter((item) => item.status === "conflict").length,
      unsupported: results.filter((item) => item.status === "unsupported").length,
      attention: results.filter((item) => !["ready", "already_staged", "already_present"].includes(item.status)).length, prepared: 0 }); setBusy(false)
  }
  async function prepare() {
    if (!examined) return
    setBusy(true); setMessage("")
    let prepared = 0, failed = 0
    for (const entry of examined.filter((item) => item.status === "ready" || item.status === "already_present")) {
      try { await entry.stage(entry.hash); prepared++ } catch { failed++ }
    }
    setMessage(t("{prepared} information entries prepared or reused; {failed} require another check. Nothing was approved or published.",
      { prepared: String(prepared), failed: String(failed) }))
    onSummary?.({ examined: examined.length, ready: 0,
      reused: examined.filter((item) => item.status === "already_staged" || item.status === "already_present").length,
      conflicts: examined.filter((item) => item.status === "conflict").length,
      unsupported: examined.filter((item) => item.status === "unsupported").length,
      attention: examined.filter((item) => !["ready", "already_staged", "already_present"].includes(item.status)).length + failed, prepared })
    setExamined(null); setBusy(false)
  }
  if (!entries.length) return null
  const ready = examined?.filter((item) => item.status === "ready" || item.status === "already_present") ?? []
  const already = examined?.filter((item) => item.status === "already_staged") ?? []
  const issues = examined?.filter((item) => item.status !== "ready" && item.status !== "already_present" && item.status !== "already_staged") ?? []
  return <section>
    <h5>{t("Prepare profile information together")}</h5>
    <p>{t("Each item is checked separately. Only compatible information can be prepared; sources and content still require review.")}</p>
    <button type="button" disabled={!isOnline || busy} onClick={() => void inspect()}>{t(busy ? "Checking…" : "Examine profile information")}</button>
    {examined ? <>
      <p>{ready.length} {t("ready or reusable")} · {already.length} {t("already prepared")} · {issues.length} {t("need attention")}</p>
      {issues.length ? <details><summary>{t("Information requiring attention")}</summary><ul>{issues.map((item) =>
        <li key={item.key}>{item.label.split(" · ").map((part) => t(part)).join(" · ")} · {t(issueLabels[item.status] ?? "Sources are missing or unclear; review the file")}</li>)}</ul></details> : null}
      {ready.length ? <button type="button" disabled={!isOnline || busy} onClick={() => void prepare()}>{t("Prepare compatible information for review")}</button> : null}
    </> : null}
    {message ? <Notice role="status">{message}</Notice> : null}
  </section>
}
