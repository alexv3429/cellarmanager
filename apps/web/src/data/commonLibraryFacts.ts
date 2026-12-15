import type { CommonPage, CommonSubjectKind } from "./commonLibrary"

export interface CommonFact {
  id: string; family: "narrative" | "grape" | "structure"; origin: string; status: string; published: boolean
  predecessorId: string | null; firstVintage: number | null; lastVintage: number | null; color: string | null
  language?: string | null; confidence?: number | null
  modelledStructure?: { concentration: number | null; aromas: string[]; confidence: string | null } | null
  reviewFingerprint?: string | null
  reviewReason?: string | null
  values: { label: string; value: string }[]
  sources: { name: string; url: string | null; role: string; status: string; rights: string }[]
}
interface Options { rpc?: (name: string, args: Record<string, unknown>) => PromiseLike<{ data?: unknown; error: { message: string } | null }> }
function object(value: unknown): Record<string, unknown> {
  if (!value || typeof value !== "object" || Array.isArray(value)) throw new Error("Invalid common fact response")
  return value as Record<string, unknown>
}
function text(value: unknown): string {
  if (typeof value !== "string" || !value.trim()) throw new Error("Invalid common fact response")
  return value
}
function nullableText(value: unknown): string | null { return value === null ? null : text(value) }
function nullableYear(value: unknown): number | null {
  if (value === null) return null
  if (typeof value !== "number" || !Number.isInteger(value)) throw new Error("Invalid common fact response")
  return value
}
const narrativeFields: Record<string, string> = { history: "History", terroir: "Terroir", vinification: "Winemaking",
  ageing: "Ageing", service: "Serving", pairing: "Pairing advice", style: "Wine style" }
const structureFields: Record<string, string> = { body: "Body", acidity: "Acidity", tannin: "Tannin",
  sweetness: "Sweetness", alcohol: "Alcohol", freshness: "Freshness", savory: "Savory", concentration: "Concentration" }
function fact(value: unknown): CommonFact {
  const row = object(value)
  if (row.family !== "narrative" && row.family !== "grape" && row.family !== "structure") throw new Error("Invalid common fact response")
  if (typeof row.published !== "boolean" || !Array.isArray(row.sources)) throw new Error("Invalid common fact response")
  const values: CommonFact["values"] = []
  let language: string | null = null
  let modelledStructure: CommonFact["modelledStructure"] = null
  if (row.family === "narrative") {
    const narrative = object(row.narrative)
    language = text(narrative.language)
    for (const [key, label] of Object.entries(narrativeFields)) if (narrative[key] !== null) values.push({ label, value: text(narrative[key]) })
    if (values.length !== 1) throw new Error("Invalid common fact response")
  } else if (row.family === "grape") {
    const grape = object(row.grape)
    values.push({ label: "Grape", value: text(grape.name) })
    if (grape.percentage !== null) {
      if (typeof grape.percentage !== "number" || !Number.isFinite(grape.percentage)) throw new Error("Invalid common fact response")
      values.push({ label: "Proportion", value: `${grape.percentage} %` })
    }
  } else {
    const structure = object(row.structure)
    for (const [key, label] of Object.entries(structureFields)) if (structure[key] !== null && structure[key] !== undefined) {
      if (typeof structure[key] !== "number" || !Number.isFinite(structure[key])) throw new Error("Invalid common fact response")
      values.push({ label, value: `${structure[key]} / 5` })
    }
    if (structure.interpretation === "modelled_hypothesis") {
      if (!Array.isArray(structure.aromas) || !structure.aromas.every((item) => typeof item === "string")) throw new Error("Invalid common fact response")
      const aromas = structure.aromas as string[]
      if (aromas.length) values.push({ label: "Aromas", value: aromas.join(", ") })
      if (typeof structure.model_confidence === "string") values.push({ label: "Confidence", value: structure.model_confidence })
      values.push({ label: "Nature", value: "Modelled hypothesis, not a measurement" })
      modelledStructure = { concentration: typeof structure.concentration === "number" ? structure.concentration : null,
        aromas, confidence: typeof structure.model_confidence === "string" ? structure.model_confidence : null }
    }
    if (!values.length) throw new Error("Invalid common fact response")
  }
  return { id: text(row.id), family: row.family, origin: text(row.origin), status: text(row.status), published: row.published,
    predecessorId: nullableText(row.predecessor_id), firstVintage: nullableYear(row.first_vintage_year),
    lastVintage: nullableYear(row.last_vintage_year), color: nullableText(row.wine_color), language, modelledStructure,
    confidence: row.confidence === null ? null : typeof row.confidence === "number" ? row.confidence : null,
    reviewFingerprint: typeof row.review_sha256 === "string" && /^[0-9a-f]{64}$/.test(row.review_sha256) ? row.review_sha256 : null,
    reviewReason: typeof row.review_reason === "string" ? row.review_reason : null, values,
    sources: row.sources.map((value) => { const source = object(value); return { name: text(source.name), url: nullableText(source.url),
      role: text(source.role), status: text(source.review_status), rights: text(source.reuse_right) } }) }
}
export async function getCommonSubjectFacts(kind: CommonSubjectKind, id: string, offset = 0, options: Options = {}): Promise<CommonPage<CommonFact>> {
  let rpc = options.rpc
  if (!rpc) { const { supabase } = await import("./supabase"); rpc = supabase.rpc.bind(supabase) }
  const result = await rpc("get_common_library_subject_facts", { p_kind: kind, p_subject_id: id, p_limit: 50, p_offset: offset })
  if (result.error) throw new Error(result.error.message)
  const page = object(result.data)
  if (!Array.isArray(page.items) || typeof page.has_more !== "boolean") throw new Error("Invalid common fact response")
  return { items: page.items.map(fact), hasMore: page.has_more }
}

/** Public reader exposes only facts in the active, rights-checked reference. */
export async function getPublishedCommonSubjectFacts(kind: CommonSubjectKind, id: string, offset = 0, options: Options = {}): Promise<CommonPage<CommonFact>> {
  let rpc = options.rpc
  if (!rpc) { const { supabase } = await import("./supabase"); rpc = supabase.rpc.bind(supabase) }
  const result = await rpc("get_published_common_library_facts", { p_kind: kind, p_subject_id: id, p_limit: 50, p_offset: offset })
  if (result.error) throw new Error(result.error.message)
  const page = object(result.data)
  if (!Array.isArray(page.items) || typeof page.has_more !== "boolean") throw new Error("Invalid common fact response")
  return { items: page.items.map((entry) => {
    const row = object(entry)
    if (!Array.isArray(row.sources)) throw new Error("Invalid common fact response")
    return fact({ ...row, status: "reviewed", published: true, predecessor_id: null,
      sources: row.sources.map((entry) => ({ ...object(entry), review_status: "reviewed", reuse_right: "allowed" })) })
  }), hasMore: page.has_more }
}

/** Owned editorial material is shared without implying independent review. */
export async function getSharedEditorialSubjectFacts(kind: CommonSubjectKind, id: string, offset = 0, options: Options = {}): Promise<CommonPage<CommonFact>> {
  let rpc = options.rpc
  if (!rpc) { const { supabase } = await import("./supabase"); rpc = supabase.rpc.bind(supabase) }
  const result = await rpc("get_shared_editorial_facts", { p_kind: kind, p_subject_id: id, p_limit: 50, p_offset: offset })
  if (result.error) throw new Error(result.error.message)
  const page = object(result.data)
  if (!Array.isArray(page.items) || typeof page.has_more !== "boolean") throw new Error("Invalid common fact response")
  return { items: page.items.map(fact), hasMore: page.has_more }
}

export type FactOrigin = "documented_fact" | "producer_statement" | "editorial_estimate" | "recommendation"
export type NarrativeCategory = "history" | "terroir" | "vinification" | "ageing" | "service" | "pairing" | "style"
export interface NarrativeDraft {
  requestId: string; kind: CommonSubjectKind; subjectId: string; origin: FactOrigin
  category: NarrativeCategory; content: string; language: string; predecessorId?: string | null
  firstVintage?: number | null; lastVintage?: number | null; color?: string | null
  confidence?: number | null
}
export interface StructuredDraft {
  requestId: string; kind: CommonSubjectKind; subjectId: string; origin: FactOrigin
  predecessorId?: string | null; firstVintage?: number | null; lastVintage?: number | null
  color?: string | null; confidence?: number | null
}
function structuredScope(draft: StructuredDraft): Record<string, unknown> {
  return { p_request_id: draft.requestId, p_subject_kind: draft.kind, p_subject_id: draft.subjectId,
    p_origin: draft.origin, p_predecessor_id: draft.predecessorId ?? null,
    p_first: draft.firstVintage ?? null, p_last: draft.lastVintage ?? null,
    p_color: draft.color ?? null, p_confidence: draft.confidence ?? null }
}
async function callFact(name: string, args: Record<string, unknown>, options: Options = {}): Promise<Record<string, unknown>> {
  let rpc = options.rpc
  if (!rpc) { const { supabase } = await import("./supabase"); rpc = supabase.rpc.bind(supabase) }
  const result = await rpc(name, args)
  if (result.error) throw new Error(result.error.message)
  return object(result.data)
}
export async function createNarrativeDraft(draft: NarrativeDraft, options: Options = {}): Promise<string> {
  const result = await callFact("create_common_library_narrative_draft", {
    p_request_id: draft.requestId, p_subject_kind: draft.kind, p_subject_id: draft.subjectId,
    p_origin: draft.origin, p_category: draft.category, p_text: draft.content, p_language: draft.language,
    p_predecessor_id: draft.predecessorId ?? null, p_first: draft.firstVintage ?? null,
    p_last: draft.lastVintage ?? null, p_color: draft.color ?? null, p_confidence: draft.confidence ?? null,
  }, options)
  return text(result.revision_id)
}
export async function createGrapeDraft(draft: StructuredDraft & { grape: string; percentage: number | null }, options: Options = {}): Promise<string> {
  const result = await callFact("create_common_library_grape_draft", { ...structuredScope(draft),
    p_grape_name: draft.grape, p_percentage: draft.percentage }, options)
  return text(result.revision_id)
}
export type StructureDimension = "body" | "acidity" | "tannin" | "sweetness" | "alcohol" | "freshness" | "savory"
export async function createStructureDraft(draft: StructuredDraft & { dimensions: Partial<Record<StructureDimension, number>> }, options: Options = {}): Promise<string> {
  const result = await callFact("create_common_library_structure_draft", { ...structuredScope(draft),
    p_body: draft.dimensions.body ?? null, p_acidity: draft.dimensions.acidity ?? null,
    p_tannin: draft.dimensions.tannin ?? null, p_sweetness: draft.dimensions.sweetness ?? null,
    p_alcohol: draft.dimensions.alcohol ?? null, p_freshness: draft.dimensions.freshness ?? null,
    p_savory: draft.dimensions.savory ?? null }, options)
  return text(result.revision_id)
}
export async function correctModelledStructure(draft: { requestId: string; predecessorId: string;
  dimensions: Partial<Record<StructureDimension, number>>; concentration: number | null; aromas: string[] }, options: Options = {}): Promise<string> {
  const result = await callFact("correct_common_library_modelled_structure", { p_request_id: draft.requestId,
    p_predecessor_id: draft.predecessorId, p_body: draft.dimensions.body ?? null, p_acidity: draft.dimensions.acidity ?? null,
    p_tannin: draft.dimensions.tannin ?? null, p_sweetness: draft.dimensions.sweetness ?? null,
    p_alcohol: draft.dimensions.alcohol ?? null, p_freshness: draft.dimensions.freshness ?? null,
    p_savory: draft.dimensions.savory ?? null, p_concentration: draft.concentration, p_aromas: draft.aromas }, options)
  return text(result.revision_id)
}
export async function createModelledStructure(draft: StructuredDraft & { dimensions: Partial<Record<StructureDimension, number>>;
  concentration: number | null; aromas: string[]; modelConfidence: string | null; language: string }, options: Options = {}): Promise<string> {
  const result = await callFact("create_common_library_modelled_structure", { p_request_id: draft.requestId,
    p_subject_kind: draft.kind, p_subject_id: draft.subjectId, p_first: draft.firstVintage ?? null, p_last: draft.lastVintage ?? null,
    p_color: draft.color ?? null, p_body: draft.dimensions.body ?? null, p_acidity: draft.dimensions.acidity ?? null,
    p_tannin: draft.dimensions.tannin ?? null, p_sweetness: draft.dimensions.sweetness ?? null,
    p_alcohol: draft.dimensions.alcohol ?? null, p_freshness: draft.dimensions.freshness ?? null, p_savory: draft.dimensions.savory ?? null,
    p_concentration: draft.concentration, p_aromas: draft.aromas, p_model_confidence: draft.modelConfidence, p_language: draft.language }, options)
  return text(result.revision_id)
}
export interface FactSource { id: string; name: string; url: string | null }
export async function getFactSources(revisionId: string, options: Options & { query?: string; offset?: number } = {}): Promise<CommonPage<FactSource>> {
  const result = await callFact("list_common_library_fact_sources", { p_revision_id: revisionId,
    p_query: options.query ?? "", p_limit: 30, p_offset: options.offset ?? 0 }, options)
  if (!Array.isArray(result.items) || typeof result.has_more !== "boolean") throw new Error("Invalid common fact response")
  return { items: result.items.map((entry) => { const source = object(entry); return { id: text(source.id),
    name: text(source.name), url: nullableText(source.url) } }), hasMore: result.has_more }
}
export async function attachFactSource(revisionId: string, sourceId: string, options: Options = {}): Promise<void> {
  await callFact("attach_common_library_fact_evidence", { p_revision_id: revisionId, p_evidence_id: sourceId, p_role: "supports" }, options)
}
export interface FactSourceLead { name: string; url: string }
export interface FactSourceCatalogEntry { id: string; name: string; kind: string; url: string | null; usable: boolean }
export interface FactSourceAssessment { sourceName: string; sourceUrl: string; claimNote: string; rightsUrl: string; rightsNote: string; assessedAt: string }
export interface FactSourceAssessmentInput {
  requestId: string; revisionId: string; fingerprint: string; existingSourceId: string | null
  sourceName: string; sourceKind: string; sourceUrl: string; claimNote: string
  rightsUrl: string; rightsNote: string; claimChecked: boolean; rightsChecked: boolean
}
export async function getFactSourceLeads(revisionId: string, options: Options = {}): Promise<FactSourceLead[]> {
  const result = await callFact("get_common_library_fact_source_leads", { p_revision_id: revisionId }, options)
  if (!Array.isArray(result.items)) throw new Error("Invalid common fact response")
  return result.items.map((entry) => { const row = object(entry); return { name: text(row.name), url: text(row.url) } })
}
export async function searchFactSourceCatalog(query: string, options: Options = {}): Promise<FactSourceCatalogEntry[]> {
  const result = await callFact("search_common_library_source_catalog", { p_query: query }, options)
  if (!Array.isArray(result.items)) throw new Error("Invalid common fact response")
  return result.items.map((entry) => { const row = object(entry)
    if (typeof row.usable !== "boolean") throw new Error("Invalid common fact response")
    return { id: text(row.id), name: text(row.name), kind: text(row.kind), url: nullableText(row.url), usable: row.usable } })
}
export async function assessFactSource(input: FactSourceAssessmentInput, options: Options = {}): Promise<void> {
  await callFact("assess_common_library_fact_source", { p_request_id: input.requestId, p_revision_id: input.revisionId,
    p_expected_sha256: input.fingerprint, p_existing_source_id: input.existingSourceId,
    p_source_name: input.sourceName, p_source_kind: input.sourceKind, p_source_url: input.sourceUrl,
    p_claim_note: input.claimNote, p_rights_evidence_url: input.rightsUrl, p_rights_note: input.rightsNote,
    p_claim_checked: input.claimChecked, p_rights_checked: input.rightsChecked }, options)
}
export async function getFactSourceAssessments(revisionId: string, options: Options = {}): Promise<FactSourceAssessment[]> {
  const result = await callFact("get_common_library_fact_source_assessments", { p_revision_id: revisionId }, options)
  if (!Array.isArray(result.items)) throw new Error("Invalid common fact response")
  return result.items.map((entry) => { const row = object(entry); return { sourceName: text(row.source_name), sourceUrl: text(row.source_url),
    claimNote: text(row.claim_note), rightsUrl: text(row.rights_evidence_url), rightsNote: text(row.rights_note), assessedAt: text(row.assessed_at) } })
}
export async function getFactReviewFingerprint(revisionId: string, options: Options = {}): Promise<string> {
  const review = await callFact("get_common_library_fact_review", { p_revision_id: revisionId }, options)
  return text(review.content_sha256)
}
export async function reviewFact(revisionId: string, expectedFingerprint: string, reason: string, options: Options = {}): Promise<void> {
  await callFact("review_common_library_fact", { p_revision_id: revisionId, p_expected_sha256: expectedFingerprint, p_reason: reason }, options)
}
