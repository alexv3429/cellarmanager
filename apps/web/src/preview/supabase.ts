// This adapter is used ONLY by vite.gate5-preview.config.mjs. It has no
// network transport and rejects every write, including publication.
import producerTemplate from "../../../../docs/examples/producer-research-template.json"
import appellationTemplate from "../../../../docs/examples/appellation-profile-template.json"
import regionTemplate from "../../../../docs/examples/region-profile-template.json"

const producer = structuredClone(producerTemplate)
producer.producer.name = "Domaine Exemple (fictif)"
producer.cuvees[0].name = "Cuvée Exemple (fictive)"
producer.cuvees[0].appellation = "Appellation Exemple"
producer.cuvees[0].region = "Région Exemple"
;(producer.exact_release_calibrations as unknown[]).push({
  cuvee_id: "replace_cuvee_id", vintage: 2022, format_ml: 750,
  release_existence: { status: "confirmed_by_named_vintage_source", source_ids: ["replace_source_id"],
    source_urls: ["https://example.invalid/replace-with-real-source"] },
  proposal: { first_trial_year: 2025, best_start_year: 2028, best_end_year: 2035,
    date_origin: "curator_model_estimate_not_source_fact", confidence: "low", rationale: "Exemple purement fictif.",
    supporting_source_ids: ["replace_source_id"], review_status: "candidate_not_approved",
    supporting_source_urls: ["https://example.invalid/replace-with-real-source"],
    milestone_support: { first_trial_year: "exemple", best_start_year: "exemple", best_end_year: "exemple" } },
})
const appellation = structuredClone(appellationTemplate)
appellation.place.name = "Appellation Exemple (fictive)"
const region = structuredClone(regionTemplate)
region.place.name = "Région Exemple (fictive)"
const documents: Record<string, unknown> = { producer, appellation, region }
const profiles = ["producer", "appellation", "region"].map((kind) => ({
  id: kind, document_sha256: "a".repeat(64), profile_kind: kind,
  profile_name: kind === "producer" ? producer.producer.name : kind === "appellation" ? appellation.place.name : region.place.name,
  schema_version: kind === "producer" ? "1.1.0" : "1.0.0", dataset_version: "1.0.0",
  release_count: kind === "producer" ? 1 : 0, submitted_at: "2026-01-01T00:00:00Z",
}))

export const supabase = {
  async rpc(name: string, args: Record<string, unknown>) {
    const responses: Record<string, unknown> = {
      get_drinking_window_review_workspace: { eligible: true, identity_requests: [], candidates: [] },
      get_drinking_window_reference_drafts: { eligible: true, drafts: [{ version_id: "draft", version_number: 2, subjects: [] }] },
      get_drinking_window_release_workspace: { can_publish: true, versions: [
        { version_id: "draft", version_number: 2, status: "draft", row_count: 3, latest_preflight: null },
        { version_id: "active", version_number: 1, status: "active", row_count: 2, latest_preflight: null },
      ] },
      list_drinking_window_profile_exchanges: profiles,
      export_drinking_window_profile_exchange: documents[String(args.p_id)],
      get_enrichment_profile_governance_inbox: { status: "available", curator: { eligible: true,
        display_name: null, granted_at: null, granted_by: null, profile_scopes: [], rationale: null, status: "active" }, items: [] },
      suggest_drinking_window_profile_identities: { profile_id: args.p_id, published: false, wines_linked: 0,
        producer_matches: 0, producer_id: null, cuvees: {}, ambiguous_cuvees: [] },
      get_reviewed_profile_identity_mappings: {},
      preview_drinking_window_profile_exchange: { profile_id: args.p_id, version_id: args.p_version_id,
        preview_sha256: "b".repeat(64), rows: [{ key: "example:2022", status: "ready",
          cuvee: "Cuvée Exemple (fictive)", vintage: "2022", format_ml: "750",
          first_trial_year: 2025, best_start_year: 2028, best_end_year: 2035,
          rationale: "Dates fictives pour tester la présentation.", source_urls: [] }] },
    }
    if (!Object.hasOwn(responses, name) || responses[name] === undefined) {
      return { data: null, error: { message: "Aperçu isolé : cette action ne modifie aucune donnée." } }
    }
    return { data: responses[name], error: null }
  },
}
