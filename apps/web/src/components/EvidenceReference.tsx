import { editorialContextId, editorialEvidenceId } from "../data/drinkingWindowEditorialEstimate"
import { EditorialContextNote } from "./EditorialContextNote"
import { EditorialEstimateNote } from "./EditorialEstimateNote"

// Historic editorial records store the official app URL as an identifier.
// Resolve them through this app's configured backend, not that remote URL.
export function EvidenceReference({ name, url }: { name: string; url: string | null }) {
  const estimate = editorialEvidenceId(url)
  const context = editorialContextId(url)
  if (estimate) return <details><summary>{name}</summary><EditorialEstimateNote evidenceId={estimate} /></details>
  if (context) return <details><summary>{name}</summary><EditorialContextNote evidenceId={context} /></details>
  return url?.startsWith("https://") ? <a href={url}>{name}</a> : <>{name}</>
}
