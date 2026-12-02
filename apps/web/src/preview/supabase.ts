// This adapter is used ONLY by vite.gate5-preview.config.mjs. It has no
// network transport and rejects every write, including publication.
import producerTemplate from "../../../../docs/examples/producer-research-template.json"
import appellationTemplate from "../../../../docs/examples/appellation-profile-template.json"
import regionTemplate from "../../../../docs/examples/region-profile-template.json"

const producer = structuredClone(producerTemplate)
producer.producer.name = "Domaine Exemple (fictif)"
producer.sources[0].title = "Source fictive"
producer.cuvees[0].name = "Cuvée Exemple (fictive)"
producer.cuvees[0].appellation = "Appellation Exemple"
producer.cuvees[0].region = "Région Exemple"
;(producer.cuvees[0] as unknown as Record<string, unknown>).grape = "Cépage fictif"
;(producer.structure_profiles as unknown[]).push({ cuvee_id: producer.cuvees[0].id,
  scope: "grape_and_appellation_based_editorial_template_not_vintage_tasting", color: "red",
  traits_0_to_5: { body: 3, acidity: 4, tannin: 2, sweetness: 0, alcohol: 3, freshness: 4, savoury: 2, concentration: 3 },
  aroma_families: ["Fruits fictifs"], source_ids: ["replace_source_id"],
  values_are: "editorial_hypotheses_not_observed_measurements", confidence: "low" })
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
appellation.sources[0].title = "Source fictive"
const region = structuredClone(regionTemplate)
region.place.name = "Région Exemple (fictive)"
region.sources[0].title = "Source fictive"
;(appellation.facts as unknown[]).push({ kind: "history", text: "Histoire fictive de cette appellation.", source_ids: ["replace_source_id"] })
;(region.facts as unknown[]).push({ kind: "history", text: "Histoire fictive de cette région.", source_ids: ["replace_source_id"] })
const documents: Record<string, unknown> = { producer, appellation, region }
const profiles = ["producer", "appellation", "region"].map((kind) => ({
  id: kind, document_sha256: "a".repeat(64), profile_kind: kind,
  profile_name: kind === "producer" ? producer.producer.name : kind === "appellation" ? appellation.place.name : region.place.name,
  schema_version: kind === "producer" ? "1.1.0" : "1.0.0", dataset_version: "1.0.0",
  release_count: kind === "producer" ? 1 : 0, submitted_at: "2026-01-01T00:00:00Z",
}))
const identities = [
  { id: "canonical-producer", kind: "producer", name: "Domaine Exemple (fictif)", detail: null, parent_id: null },
  { id: "canonical-product", kind: "product", name: "Cuvée Exemple (fictive)", detail: "Domaine Exemple (fictif)", parent_id: "canonical-producer" },
  { id: "canonical-release", kind: "release", name: "2022", detail: "Domaine Exemple · Cuvée Exemple", parent_id: "canonical-product" },
  { id: "canonical-package", kind: "package", name: "750 ml · 1", detail: "Domaine Exemple · Cuvée Exemple · 2022", parent_id: "canonical-release" },
  { id: "canonical-region", kind: "region", name: "Région Exemple (fictive)", detail: null, parent_id: null },
  { id: "canonical-appellation", kind: "appellation", name: "Appellation Exemple (fictive)", detail: "Région Exemple", parent_id: "canonical-region" },
]
const demoWindow = { id: "demo-window", version_id: "active", version_number: 1, version_status: "active", scope: "release",
  subject_hash: null,
  vintage_year: 2022, wine_color: "red", format_ml: 750, producer_name: "Domaine Exemple (fictif)",
  product_name: "Cuvée Exemple (fictive)", appellation_name: "Appellation Exemple", region_name: "Région Exemple",
  first_trial_year: 2025, best_start_year: 2028, best_end_year: 2035, rationale: "Dates purement fictives pour l’aperçu.",
  sources: [{ name: "Source fictive", url: "https://example.invalid/", part: "first_trial", role: "context",
    review_status: "pending", reuse_right: "unknown" }] }
const demoFact = { id: "demo-fact-draft", subject_name: "Domaine Exemple (fictif)", subject_kind: "producer",
  family: "narrative", origin: "editorial_estimate", first_vintage: null, last_vintage: null, color: null,
  narrative: { language: "fr", history_text: "Un complément fictif en préparation.", terroir_text: null,
    vinification_text: null, ageing_text: null, service_text: null, pairing_text: null, style_text: null },
  grape: null, structure: null, sources: [{ name: "Source fictive", url: "https://example.invalid/",
    role: "supports", status: "reviewed", reuse_right: "allowed" }] }

export const supabase = {
  async rpc(name: string, args: Record<string, unknown>) {
    const canonical = identities.find((item) => item.id === args.p_id && item.kind === args.p_kind)
    const query = String(args.p_query || "").toLocaleLowerCase()
    const matching = identities.filter((item) => (args.p_kind === "all" || args.p_kind === item.kind
      || (args.p_kind === "place" && (item.kind === "region" || item.kind === "appellation")))
      && (!args.p_parent_id || args.p_parent_id === item.parent_id)
      && `${item.name} ${item.detail ?? ""}`.toLocaleLowerCase().includes(query))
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
      search_drinking_window_curation_targets: matching.map((item) => ({ id: item.id, label: item.name,
        detail: item.detail || (item.kind === "producer" ? "Producteur fictif" : "Référence fictive") })),
      get_reviewed_profile_identity_mappings: {},
      get_reviewed_common_library_place_mapping: { status: "none", region_name: null, place_name: null },
      preview_common_library_place_identity: { status: "ready", profile_name: "Région Exemple (fictive)",
        shared_region: "Région Exemple (fictive)", shared_place: "Région Exemple (fictive)", preview_sha256: "b".repeat(64) },
      preview_common_library_producer_style: { text: "Description fictive pour tester la présentation.",
        source_ids: ["replace_source_id"], status: "ready", preview_sha256: "e".repeat(64) },
      preview_common_library_place_fact: { text: "Histoire fictive pour tester la présentation.",
        source_ids: ["replace_source_id"], status: "ready", preview_sha256: "f".repeat(64) },
      preview_common_library_cuvee_fact: { text: "Cépage fictif", source_ids: ["replace_source_id"],
        status: "ready", preview_sha256: "d".repeat(64) },
      preview_common_library_cuvee_structure: { status: "ready", preview_sha256: "a".repeat(64), confidence: "low",
        traits: { body: 3, acidity: 4, tannin: 2, sweetness: 0, alcohol: 3, freshness: 4, savoury: 2, concentration: 3 },
        aromas: ["Fruits fictifs"], source_ids: ["replace_source_id"] },
      get_common_library_window_removal: { row_id: "demo-window", subject_sha256: "a".repeat(64), published: true,
        profile_kind: "producer", profile_id: "canonical-producer", first_trial_year: 2025, best_start_year: 2028, best_end_year: 2035 },
      get_common_library_fact_removal: { revision_id: "demo-fact", content_sha256: "a".repeat(64), published: true,
        profile_kind: "producer", profile_id: "canonical-producer" },
      preview_common_library_profile_identities: { status: "ready", producer_name: "Domaine Exemple (fictif)",
        cuvee_items: Object.keys((args.p_cuvees || {}) as Record<string, unknown>).map(() =>
          ({ profile_name: "Cuvée Exemple (fictive)", shared_name: "Cuvée Exemple (fictive)" })),
        preview_sha256: "c".repeat(64) },
      get_common_library_fact_source_leads: { items: [{ name: "Source fictive", url: "https://example.invalid/" }], reviewed: false },
      search_common_library_source_catalog: { items: [{ id: "source-demo", name: "Source fictive", kind: "producer",
        url: "https://example.invalid/", usable: true }] },
      get_common_library_fact_source_assessments: { items: [{ source_name: "Source fictive", source_url: "https://example.invalid/",
        claim_note: "Justification fictive pour la présentation.", rights_evidence_url: "https://example.invalid/terms",
        rights_note: "Vérification fictive des droits.", assessed_at: "2026-01-01T00:00:00Z" }] },
      get_common_library_revision_candidate: { candidate_id: "demo-draft", candidate_sha256: "b".repeat(64),
        profile_kind: "producer", profile_id: "canonical-producer", previous_id: "demo-window", previous_sha256: "c".repeat(64),
        unchanged: false, first_trial_year: 2025, best_start_year: 2028, best_end_year: 2035,
        previous_first_trial_year: 2024, previous_best_start_year: 2026, previous_best_end_year: 2030 },
      get_common_library_selective_revisions: { items: [{ version_id: "demo-revision", version_number: 2,
        profile_kind: "producer", profile_id: "canonical-producer", profile_name: "Domaine Exemple (fictif)", revision_type: "window", change_count: 1 },
        { version_id: "demo-fact-revision", version_number: 3, profile_kind: "producer", profile_id: "canonical-producer",
          profile_name: "Domaine Exemple (fictif)", revision_type: "fact", change_count: 1 }] },
      get_common_library_publication_history: { items: [
        { version_id: "demo-active", version_number: 2, status: "active", published_at: null, window_count: 3, fact_count: 2 },
        { version_id: "demo-previous", version_number: 1, status: "superseded", published_at: null, window_count: 2, fact_count: 1 },
      ], restores: [{ version_id: "demo-restore", target_number: 1, rationale: "Exemple fictif à vérifier." }] },
      get_common_library_subject_facts: { items: args.p_subject_id === "canonical-producer" ? [{
        id: "demo-fact", family: "narrative", origin: "producer_statement", status: "reviewed", published: true,
        predecessor_id: null, first_vintage_year: null, last_vintage_year: null, wine_color: null,
        narrative: { language: "fr", history: "Un exemple fictif pour présenter la fiche.", terroir: null,
          vinification: null, ageing: null, service: null, pairing: null, style: null }, grape: null, structure: null,
        sources: [{ name: "Source fictive", url: "https://example.invalid/", role: "supports", review_status: "reviewed", reuse_right: "allowed" }],
      }, {
        id: "demo-fact-draft", family: "narrative", origin: "editorial_estimate", status: "draft", published: false,
        review_sha256: "f".repeat(64),
        predecessor_id: "demo-fact", first_vintage_year: null, last_vintage_year: null, wine_color: null,
        narrative: { language: "fr", history: "Un complément fictif en préparation.", terroir: null,
          vinification: null, ageing: null, service: null, pairing: null, style: null }, grape: null, structure: null,
        sources: [{ name: "Source fictive", url: "https://example.invalid/", role: "supports", review_status: "reviewed", reuse_right: "allowed" }],
      }] : [], has_more: false },
      preview_common_library_fact_revision: { version_id: "demo-fact-revision", content_sha256: "f".repeat(64), issues: [],
        fact_summary: { additions: 1, corrections: 0, removals: 0, unchanged: 1 }, unchanged_windows: 3,
        changes: [{ action: "add", previous: null, candidate: demoFact, reason: "Exemple fictif uniquement." }] },
      preview_common_library_restore: { version_id: "demo-restore", content_sha256: "e".repeat(64), issues: [], fact_aware: true,
        fact_summary: { additions: 0, corrections: 1, removals: 0, unchanged: 1 },
        fact_changes: [{ action: "modify", previous: demoFact, target: { ...demoFact, id: "demo-old-fact",
          narrative: { ...demoFact.narrative, history_text: "Une ancienne information fictive." } } }],
        summary: { additions: 0, corrections: 1, removals: 0, unchanged: 2 }, changes: [{ action: "modify",
          producer_name: "Domaine Exemple (fictif)", product_name: "Cuvée Exemple (fictive)",
          previous: { vintage_year: 2022, format_ml: 750, first_trial_year: 2025, best_start_year: 2028, best_end_year: 2035 },
          target: { vintage_year: 2022, format_ml: 750, first_trial_year: 2024, best_start_year: 2026, best_end_year: 2030 } }] },
      preview_common_library_revision: { version_id: "demo-revision", preflight_sha256: "d".repeat(64), readiness_issues: [],
        changes: [{ change_id: "demo-change", action: "modify", producer_name: "Domaine Exemple (fictif)",
          product_name: "Cuvée Exemple (fictive)", appellation_name: "Appellation Exemple", region_name: "Région Exemple",
          change_reason: "Exemple fictif pour examiner la présentation.",
          previous: { vintage_year: 2022, format_ml: 750, first_trial_year: 2024, best_start_year: 2026, best_end_year: 2030 },
          candidate: { vintage_year: 2022, format_ml: 750, first_trial_year: 2025, best_start_year: 2028, best_end_year: 2035 },
          sources: demoWindow.sources }] },
      search_common_library_subjects: { items: matching.slice(Number(args.p_offset || 0), Number(args.p_offset || 0) + 30), has_more: matching.length > Number(args.p_offset || 0) + 30 },
      get_common_library_subject: canonical ? { subject: canonical, aliases: [],
        children: { items: identities.filter((item) => item.parent_id === canonical.id), has_more: false },
        windows: { items: canonical.kind === "region" || canonical.kind === "appellation" ? [] : [demoWindow,
          { ...demoWindow, id: "demo-draft", version_id: "draft", version_number: 2, version_status: "draft", subject_hash: "a".repeat(64) }], has_more: false,
          published_count: canonical.kind === "region" || canonical.kind === "appellation" ? 0 : 1,
          draft_count: canonical.kind === "region" || canonical.kind === "appellation" ? 0 : 1 } } : undefined,
      get_drinking_window_draft_row_correction: { hash: "a".repeat(64), first_trial_year: 2025,
        best_start_year: 2028, best_end_year: 2035, rationale: "Dates fictives pour l’aperçu uniquement.",
        linked: [], available: [], history: [] },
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
