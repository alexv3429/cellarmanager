begin;

-- A deposit is a member's private receipt, not a curator import. Existing
-- ownership attestations and published references keep their original path.
-- A separate authorization can project exact, checked claims from the same
-- immutable JSONB revision to explicitly named recipients. Nothing here is an
-- approval, an inventory operation or a PowerSync publication.
create extension if not exists pg_jsonschema with schema extensions;

create function private.library_document_hash(d jsonb)
returns text language sql immutable strict set search_path='' as $$
  select encode(extensions.digest(convert_to(d::text,'UTF8'),'sha256'),'hex')
$$;

-- Freeze the three input contracts with the migration, including on schema-only
-- restores. JSON Schema 2020-12 as in docs/schemas, minified with
-- json.dumps(json.load(file),ensure_ascii=False,separators=(',',':')).
create function private.library_exchange_schema(d jsonb)
returns json language sql immutable strict set search_path='' as $$
  select case d->>'format' || ':' || (d->>'schema_version')
    when 'cellarmanager.producer_research:1.1.0' then $schema$
{"$schema":"https://json-schema.org/draft/2020-12/schema","$id":"https://github.com/alexv3429/cellarmanager/blob/main/docs/schemas/producer_exchange_v1.schema.json","title":"CellarManager producer research exchange — 1.1.0","description":"One producer per file, research-only. No automatic production/publication rights. format_ml mandatory on releases and observations, pairing hypotheses carry source IDs.","type":"object","additionalProperties":false,"required":["format","schema_version","dataset_version","generated_on","language","status","scope","producer","cuvees","vintage_effects","exact_release_calibrations","sources","import_policy"],"properties":{"format":{"const":"cellarmanager.producer_research"},"schema_version":{"const":"1.1.0"},"dataset_version":{"type":"string","pattern":"^[0-9]+\\.[0-9]+\\.[0-9]+$"},"generated_on":{"type":"string","format":"date"},"language":{"type":"string","minLength":1},"status":{"const":"draft_for_curator_review"},"scope":{"const":"producer_independent_of_any_household"},"producer":{"type":"object","required":["id","name","aliases","country","region","source_ids"],"properties":{"id":{"type":"string","minLength":1},"name":{"type":"string","minLength":1},"aliases":{"type":"array","items":{"type":"string","minLength":1},"minItems":0},"country":{"type":"string","minLength":1},"region":{"type":"string","minLength":1},"commune":{"type":"string","minLength":1},"general_style":{"type":"string","minLength":1},"source_ids":{"$ref":"#/$defs/source_ids"}},"additionalProperties":false},"cuvees":{"type":"array","items":{"$ref":"#/$defs/cuvee"},"minItems":0},"vintage_effects":{"type":"array","items":{"$ref":"#/$defs/vintage_effect"},"minItems":0},"known_nonproduced_releases":{"type":"array","items":{"$ref":"#/$defs/nonproduced"},"minItems":0},"exact_release_calibrations":{"type":"array","items":{"$ref":"#/$defs/release"},"minItems":0},"external_drinking_observations":{"type":"array","items":{"$ref":"#/$defs/observation"},"minItems":0},"structure_profiles":{"type":"array","items":{"$ref":"#/$defs/structure"},"minItems":0},"pairing_profiles":{"type":"array","items":{"$ref":"#/$defs/pairing"},"minItems":0},"source_discrepancies":{"type":"array","items":{"$ref":"#/$defs/discrepancy"},"minItems":0},"sources":{"type":"array","items":{"$ref":"#/$defs/source"},"minItems":1},"import_policy":{"type":"object","required":["canonical_source_of_truth","review_required","no_direct_household_inventory_write","no_direct_production_publication","release_existence","unknown_dates"],"properties":{"canonical_source_of_truth":{"description":"Legacy v1 exchange marker only. It identifies this file as the source for this contribution, not as the operational reference library; validated common knowledge is maintained in PostgreSQL.","enum":["this_JSON_only","cellarmanager_postgresql"]},"review_required":{"const":true},"no_direct_household_inventory_write":{"const":true},"no_direct_production_publication":{"const":true},"identity_links":{"type":"string","minLength":1},"release_existence":{"const":"never_generate_releases_by_cartesian_product_of_cuvees_and_vintages"},"unknown_dates":{"const":"omit_dates_entirely_rather_than_synthesize_when_uncorroborated"},"name_history_does_not_prove_production":{"const":true},"maturity_date_semantics":{"const":["start_tasting","probable_optimum_start","probable_optimum_end"]},"date_proposals":{"type":"string","minLength":1},"separate_inference_layers":{"type":"array","items":{"type":"string","minLength":1},"minItems":0},"source_rights":{"type":"string","minLength":1},"standard_volume_ml":{"type":"integer","minimum":50,"maximum":30000},"storage_assumption":{"type":"string","minLength":1},"policy_source":{"$ref":"#/$defs/url"}},"additionalProperties":false},"research_gaps":{"type":"array","items":{"$ref":"#/$defs/gap"},"minItems":0}},"$defs":{"text":{"type":"string","minLength":1},"source_ids":{"type":"array","items":{"type":"string","minLength":1},"minItems":1},"url":{"type":"string","format":"uri","pattern":"^https://"},"vintage":{"type":"integer","minimum":1800,"maximum":2200},"year":{"type":"integer","minimum":1900,"maximum":2200},"confidence":{"enum":["low","medium","high"]},"name_history":{"type":"object","required":["name","source_ids"],"properties":{"name":{"type":"string","minLength":1},"from_vintage":{"type":"integer","minimum":1800,"maximum":2200},"through_vintage":{"type":"integer","minimum":1800,"maximum":2200},"source_ids":{"$ref":"#/$defs/source_ids"}},"additionalProperties":false},"cuvee":{"type":"object","required":["id","name","aliases","appellation","region","color","identity_status","name_history","source_ids","vintage_existence_policy"],"properties":{"id":{"type":"string","minLength":1},"name":{"type":"string","minLength":1},"aliases":{"type":"array","items":{"type":"string","minLength":1},"minItems":0},"appellation":{"type":"string","minLength":1},"region":{"type":"string","minLength":1},"color":{"enum":["red","white","rose","sparkling","sweet","fortified","other"]},"grape":{"type":"string","minLength":1},"identity_status":{"type":"string","minLength":1},"name_history":{"type":"array","items":{"$ref":"#/$defs/name_history"},"minItems":0},"site_description":{"type":"string","minLength":1},"style_summary":{"type":"string","minLength":1},"source_ids":{"$ref":"#/$defs/source_ids"},"vintage_existence_policy":{"const":"never_infer_from_vintage_effect_or_name_history"},"format_constraint_ml":{"type":"integer","minimum":50,"maximum":30000},"identity_note":{"type":"string","minLength":1}},"additionalProperties":false},"vintage_effect":{"type":"object","required":["vintage","color","applies_to_cuvee_ids","tag","producer_specific_observation","maturity_direction","confidence","source_ids"],"properties":{"vintage":{"type":"integer","minimum":1800,"maximum":2200},"color":{"$ref":"#/$defs/cuvee/properties/color"},"applies_to_cuvee_ids":{"type":"array","items":{"type":"string","minLength":1},"minItems":0},"tag":{"type":"string","minLength":1},"producer_specific_observation":{"type":"string","minLength":1},"maturity_direction":{"type":"string","minLength":1},"confidence":{"$ref":"#/$defs/confidence"},"source_ids":{"$ref":"#/$defs/source_ids"},"numeric_age_adjustment":{"type":["integer","null"],"minimum":-5,"maximum":10},"note":{"type":"string"}},"additionalProperties":false},"release_existence":{"type":"object","required":["status","source_ids","source_urls"],"properties":{"status":{"const":"confirmed_by_named_vintage_source"},"source_ids":{"$ref":"#/$defs/source_ids"},"source_urls":{"type":"array","items":{"$ref":"#/$defs/url"},"minItems":1}},"additionalProperties":false},"proposal":{"type":"object","required":["first_trial_year","best_start_year","best_end_year","date_origin","confidence","rationale","supporting_source_ids","review_status","supporting_source_urls","milestone_support"],"properties":{"first_trial_year":{"type":"integer","minimum":1900,"maximum":2200},"best_start_year":{"type":"integer","minimum":1900,"maximum":2200},"best_end_year":{"type":"integer","minimum":1900,"maximum":2200},"date_origin":{"enum":["curator_model_estimate_not_source_fact","explicit_source_three_milestones_research_not_approved"]},"confidence":{"$ref":"#/$defs/confidence"},"rationale":{"type":"string","minLength":1},"supporting_source_ids":{"$ref":"#/$defs/source_ids"},"review_status":{"const":"candidate_not_approved"},"supporting_source_urls":{"type":"array","items":{"$ref":"#/$defs/url"},"minItems":1},"milestone_support":{"type":"object","required":["first_trial_year","best_start_year","best_end_year"],"properties":{"first_trial_year":{"type":"string","minLength":1},"best_start_year":{"type":"string","minLength":1},"best_end_year":{"type":"string","minLength":1}},"additionalProperties":false}},"additionalProperties":false},"release":{"type":"object","required":["cuvee_id","vintage","format_ml","release_existence","proposal"],"properties":{"cuvee_id":{"type":"string","minLength":1},"vintage":{"type":"integer","minimum":1800,"maximum":2200},"format_ml":{"type":"integer","minimum":50,"maximum":30000},"release_existence":{"$ref":"#/$defs/release_existence"},"proposal":{"$ref":"#/$defs/proposal"}},"additionalProperties":false},"nonproduced":{"type":"object","required":["cuvee_id","vintage","status","source_ids"],"properties":{"cuvee_id":{"type":"string","minLength":1},"vintage":{"type":"integer","minimum":1800,"maximum":2200},"status":{"const":"confirmed_not_produced"},"source_ids":{"$ref":"#/$defs/source_ids"}},"additionalProperties":false},"observation":{"type":"object","required":["cuvee_id","vintage","format_ml","source_id","original_claim_type","source_url"],"properties":{"cuvee_id":{"type":"string","minLength":1},"vintage":{"type":"integer","minimum":1800,"maximum":2200},"format_ml":{"type":"integer","minimum":50,"maximum":30000},"source_id":{"type":"string","minLength":1},"original_claim_type":{"type":"string","minLength":1},"source_url":{"$ref":"#/$defs/url"},"start_year":{"type":"integer","minimum":1900,"maximum":2200},"end_year":{"type":"integer","minimum":1900,"maximum":2200},"best_start_year":{"type":"integer","minimum":1900,"maximum":2200},"best_end_year":{"type":"integer","minimum":1900,"maximum":2200},"first_drink_advice_year":{"type":"integer","minimum":1900,"maximum":2200},"note":{"type":"string"}},"additionalProperties":false},"structure":{"type":"object","required":["cuvee_id","scope","color","traits_0_to_5","aroma_families","source_ids","values_are","confidence"],"properties":{"cuvee_id":{"type":"string","minLength":1},"scope":{"type":"string","minLength":1},"color":{"$ref":"#/$defs/cuvee/properties/color"},"traits_0_to_5":{"type":"object","required":["body","acidity","tannin","sweetness","alcohol","freshness","savoury","concentration"],"properties":{"body":{"type":"number","minimum":0,"maximum":5},"acidity":{"type":"number","minimum":0,"maximum":5},"tannin":{"type":"number","minimum":0,"maximum":5},"sweetness":{"type":"number","minimum":0,"maximum":5},"alcohol":{"type":"number","minimum":0,"maximum":5},"freshness":{"type":"number","minimum":0,"maximum":5},"savoury":{"type":"number","minimum":0,"maximum":5},"concentration":{"type":"number","minimum":0,"maximum":5}},"additionalProperties":false},"aroma_families":{"type":"array","items":{"type":"string","minLength":1},"minItems":0},"source_ids":{"$ref":"#/$defs/source_ids"},"values_are":{"type":"string","minLength":1},"confidence":{"$ref":"#/$defs/confidence"}},"additionalProperties":false},"dish_pairing":{"type":"object","required":["dish_key","strength","rationale","source_ids","evidence_basis"],"properties":{"dish_key":{"type":"string","minLength":1},"strength":{"enum":["medium","strong","possible","avoid"]},"rationale":{"type":"string","minLength":1},"source_ids":{"$ref":"#/$defs/source_ids"},"evidence_basis":{"enum":["structural_inference_not_directly_tasted","documented_pairing_source_pending_review"]}},"additionalProperties":false},"pairing":{"type":"object","required":["cuvee_id","scope","pairings","cautions","service","confidence","status","source_ids","hypothesis_basis"],"properties":{"cuvee_id":{"type":"string","minLength":1},"scope":{"type":"string","minLength":1},"pairings":{"type":"array","items":{"$ref":"#/$defs/dish_pairing"},"minItems":0},"cautions":{"type":"array","items":{"type":"string","minLength":1},"minItems":0},"service":{"type":"object","required":[],"properties":{"temperature_c":{"type":"array","prefixItems":[{"type":"number"},{"type":"number"}],"minItems":2,"maxItems":2},"young_aeration_minutes":{"type":"array","prefixItems":[{"type":"integer"},{"type":"integer"}],"minItems":2,"maxItems":2}},"additionalProperties":false},"confidence":{"$ref":"#/$defs/confidence"},"status":{"type":"string","minLength":1},"source_ids":{"$ref":"#/$defs/source_ids"},"hypothesis_basis":{"enum":["structural_inference_not_directly_tasted","documented_pairing_source_pending_review"]}},"additionalProperties":false},"source":{"type":"object","required":["id","title","url","type","checked_on","reuse"],"properties":{"id":{"type":"string","minLength":1},"title":{"type":"string","minLength":1},"url":{"$ref":"#/$defs/url"},"type":{"type":"string","minLength":1},"checked_on":{"type":"string","format":"date"},"reuse":{"type":"object","required":["status","store_raw_content","normalized_claim_publication","pointer_candidate_only"],"properties":{"status":{"type":"string","minLength":1},"store_raw_content":{"const":false},"normalized_claim_publication":{"type":"string","minLength":1},"pointer_candidate_only":{"const":true}},"additionalProperties":false}},"additionalProperties":false},"discrepancy":{"type":"object","required":["topic","description","source_ids"],"properties":{"topic":{"type":"string","minLength":1},"description":{"type":"string","minLength":1},"source_ids":{"$ref":"#/$defs/source_ids"}},"additionalProperties":false},"gap":{"type":"object","required":["name","reason"],"properties":{"name":{"type":"string","minLength":1},"reason":{"type":"string","minLength":1}},"additionalProperties":false}}}
    $schema$::json
    when 'cellarmanager.producer_research:1.2.0' then $schema$
{"$schema":"https://json-schema.org/draft/2020-12/schema","$id":"https://github.com/alexv3429/cellarmanager/blob/main/docs/schemas/producer_exchange_v1_2.schema.json","title":"CellarManager producer research exchange — 1.2.0","description":"Research draft only. A sourced edition may have no bottle size and no window. Traits are independent, with explicit unknown values. No publishing rights.","type":"object","additionalProperties":false,"required":["format","schema_version","dataset_version","generated_on","language","status","scope","producer","cuvees","vintage_effects","exact_release_calibrations","sources","import_policy"],"properties":{"format":{"const":"cellarmanager.producer_research"},"schema_version":{"const":"1.2.0"},"dataset_version":{"type":"string","pattern":"^[0-9]+\\.[0-9]+\\.[0-9]+$"},"generated_on":{"type":"string","format":"date"},"language":{"type":"string","minLength":1},"status":{"const":"draft_for_curator_review"},"scope":{"const":"producer_independent_of_any_household"},"producer":{"type":"object","required":["id","name","aliases","country","region","source_ids"],"properties":{"id":{"type":"string","minLength":1},"name":{"type":"string","minLength":1},"aliases":{"type":"array","items":{"type":"string","minLength":1},"minItems":0},"country":{"type":"string","minLength":1},"region":{"type":"string","minLength":1},"commune":{"type":"string","minLength":1},"general_style":{"type":"string","minLength":1},"source_ids":{"$ref":"#/$defs/source_ids"},"name_history":{"type":"array","items":{"$ref":"#/$defs/name_history"}}},"additionalProperties":false},"cuvees":{"type":"array","items":{"$ref":"#/$defs/cuvee"},"minItems":0},"vintage_effects":{"type":"array","items":{"$ref":"#/$defs/vintage_effect"},"minItems":0},"known_nonproduced_releases":{"type":"array","items":{"$ref":"#/$defs/nonproduced"},"minItems":0},"exact_release_calibrations":{"type":"array","items":{"$ref":"#/$defs/release"},"minItems":0},"external_drinking_observations":{"type":"array","items":{"$ref":"#/$defs/observation"},"minItems":0},"structure_profiles":{"type":"array","items":{"$ref":"#/$defs/structure"},"minItems":0},"pairing_profiles":{"type":"array","items":{"$ref":"#/$defs/pairing"},"minItems":0},"source_discrepancies":{"type":"array","items":{"$ref":"#/$defs/discrepancy"},"minItems":0},"sources":{"type":"array","items":{"$ref":"#/$defs/source"},"minItems":1},"import_policy":{"type":"object","required":["canonical_source_of_truth","review_required","no_direct_household_inventory_write","no_direct_production_publication","release_existence","unknown_dates"],"properties":{"canonical_source_of_truth":{"description":"Legacy v1 exchange marker only. It identifies this file as the source for this contribution, not as the operational reference library; validated common knowledge is maintained in PostgreSQL.","enum":["this_JSON_only","cellarmanager_postgresql"]},"review_required":{"const":true},"no_direct_household_inventory_write":{"const":true},"no_direct_production_publication":{"const":true},"identity_links":{"type":"string","minLength":1},"release_existence":{"const":"never_generate_releases_by_cartesian_product_of_cuvees_and_vintages"},"unknown_dates":{"const":"omit_dates_entirely_rather_than_synthesize_when_uncorroborated"},"name_history_does_not_prove_production":{"const":true},"maturity_date_semantics":{"const":["start_tasting","probable_optimum_start","probable_optimum_end"]},"date_proposals":{"type":"string","minLength":1},"separate_inference_layers":{"type":"array","items":{"type":"string","minLength":1},"minItems":0},"source_rights":{"type":"string","minLength":1},"standard_volume_ml":{"type":"integer","minimum":50,"maximum":30000},"storage_assumption":{"type":"string","minLength":1},"policy_source":{"$ref":"#/$defs/url"}},"additionalProperties":false},"research_gaps":{"type":"array","items":{"$ref":"#/$defs/gap"},"minItems":0},"editions":{"type":"array","items":{"$ref":"#/$defs/edition"}}},"$defs":{"text":{"type":"string","minLength":1},"source_ids":{"type":"array","items":{"type":"string","minLength":1},"minItems":1},"url":{"type":"string","format":"uri","pattern":"^https://"},"vintage":{"type":"integer","minimum":1800,"maximum":2200},"year":{"type":"integer","minimum":1900,"maximum":2200},"confidence":{"enum":["low","medium","high"]},"name_history":{"type":"object","required":["name","source_ids"],"properties":{"name":{"type":"string","minLength":1},"from_vintage":{"type":"integer","minimum":1800,"maximum":2200},"through_vintage":{"type":"integer","minimum":1800,"maximum":2200},"source_ids":{"$ref":"#/$defs/source_ids"}},"additionalProperties":false},"cuvee":{"type":"object","required":["id","name","aliases","appellation","region","color","identity_status","name_history","source_ids","vintage_existence_policy"],"properties":{"id":{"type":"string","minLength":1},"name":{"type":"string","minLength":1},"aliases":{"type":"array","items":{"type":"string","minLength":1},"minItems":0},"appellation":{"type":"string","minLength":1},"region":{"type":"string","minLength":1},"color":{"enum":["red","white","rose","sparkling","sweet","fortified","other","orange"]},"grape":{"type":"string","minLength":1},"identity_status":{"type":"string","minLength":1},"name_history":{"type":"array","items":{"$ref":"#/$defs/name_history"},"minItems":0},"site_description":{"type":"string","minLength":1},"style_summary":{"type":"string","minLength":1},"source_ids":{"$ref":"#/$defs/source_ids"},"vintage_existence_policy":{"const":"never_infer_from_vintage_effect_or_name_history"},"format_constraint_ml":{"type":"integer","minimum":50,"maximum":30000},"identity_note":{"type":"string","minLength":1},"traits":{"$ref":"#/$defs/traits"},"classification":{"$ref":"#/$defs/text"},"classification_history":{"type":"array","items":{"$ref":"#/$defs/classification_period"}}},"additionalProperties":false},"vintage_effect":{"type":"object","required":["vintage","color","applies_to_cuvee_ids","tag","producer_specific_observation","maturity_direction","confidence","source_ids"],"properties":{"vintage":{"type":"integer","minimum":1800,"maximum":2200},"color":{"$ref":"#/$defs/cuvee/properties/color"},"applies_to_cuvee_ids":{"type":"array","items":{"type":"string","minLength":1},"minItems":0},"tag":{"type":"string","minLength":1},"producer_specific_observation":{"type":"string","minLength":1},"maturity_direction":{"type":"string","minLength":1},"confidence":{"$ref":"#/$defs/confidence"},"source_ids":{"$ref":"#/$defs/source_ids"},"numeric_age_adjustment":{"type":["integer","null"],"minimum":-5,"maximum":10},"note":{"type":"string"}},"additionalProperties":false},"release_existence":{"type":"object","required":["status","source_ids","source_urls"],"properties":{"status":{"const":"confirmed_by_named_vintage_source"},"source_ids":{"$ref":"#/$defs/source_ids"},"source_urls":{"type":"array","items":{"$ref":"#/$defs/url"},"minItems":1}},"additionalProperties":false},"proposal":{"type":"object","required":["first_trial_year","best_start_year","best_end_year","date_origin","confidence","rationale","supporting_source_ids","review_status","supporting_source_urls","milestone_support"],"properties":{"first_trial_year":{"type":"integer","minimum":1900,"maximum":2200},"best_start_year":{"type":"integer","minimum":1900,"maximum":2200},"best_end_year":{"type":"integer","minimum":1900,"maximum":2200},"date_origin":{"enum":["curator_model_estimate_not_source_fact","explicit_source_three_milestones_research_not_approved"]},"confidence":{"$ref":"#/$defs/confidence"},"rationale":{"type":"string","minLength":1},"supporting_source_ids":{"$ref":"#/$defs/source_ids"},"review_status":{"const":"candidate_not_approved"},"supporting_source_urls":{"type":"array","items":{"$ref":"#/$defs/url"},"minItems":1},"milestone_support":{"type":"object","required":["first_trial_year","best_start_year","best_end_year"],"properties":{"first_trial_year":{"type":"string","minLength":1},"best_start_year":{"type":"string","minLength":1},"best_end_year":{"type":"string","minLength":1}},"additionalProperties":false}},"additionalProperties":false},"release":{"type":"object","required":["cuvee_id","vintage","format_ml","release_existence","proposal"],"properties":{"cuvee_id":{"type":"string","minLength":1},"vintage":{"type":"integer","minimum":1800,"maximum":2200},"format_ml":{"type":"integer","minimum":50,"maximum":30000},"release_existence":{"$ref":"#/$defs/release_existence"},"proposal":{"$ref":"#/$defs/proposal"}},"additionalProperties":false},"nonproduced":{"type":"object","required":["cuvee_id","vintage","status","source_ids"],"properties":{"cuvee_id":{"type":"string","minLength":1},"vintage":{"type":"integer","minimum":1800,"maximum":2200},"status":{"const":"confirmed_not_produced"},"source_ids":{"$ref":"#/$defs/source_ids"}},"additionalProperties":false},"observation":{"type":"object","required":["cuvee_id","vintage","format_ml","source_id","original_claim_type","source_url"],"properties":{"cuvee_id":{"type":"string","minLength":1},"vintage":{"type":"integer","minimum":1800,"maximum":2200},"format_ml":{"type":"integer","minimum":50,"maximum":30000},"source_id":{"type":"string","minLength":1},"original_claim_type":{"type":"string","minLength":1},"source_url":{"$ref":"#/$defs/url"},"start_year":{"type":"integer","minimum":1900,"maximum":2200},"end_year":{"type":"integer","minimum":1900,"maximum":2200},"best_start_year":{"type":"integer","minimum":1900,"maximum":2200},"best_end_year":{"type":"integer","minimum":1900,"maximum":2200},"first_drink_advice_year":{"type":"integer","minimum":1900,"maximum":2200},"note":{"type":"string"}},"additionalProperties":false},"structure":{"type":"object","required":["cuvee_id","scope","color","traits_0_to_5","aroma_families","source_ids","values_are","confidence"],"properties":{"cuvee_id":{"type":"string","minLength":1},"scope":{"type":"string","minLength":1},"color":{"$ref":"#/$defs/cuvee/properties/color"},"traits_0_to_5":{"type":"object","required":["body","acidity","tannin","sweetness","alcohol","freshness","savoury","concentration"],"properties":{"body":{"type":"number","minimum":0,"maximum":5},"acidity":{"type":"number","minimum":0,"maximum":5},"tannin":{"type":"number","minimum":0,"maximum":5},"sweetness":{"type":"number","minimum":0,"maximum":5},"alcohol":{"type":"number","minimum":0,"maximum":5},"freshness":{"type":"number","minimum":0,"maximum":5},"savoury":{"type":"number","minimum":0,"maximum":5},"concentration":{"type":"number","minimum":0,"maximum":5}},"additionalProperties":false},"aroma_families":{"type":"array","items":{"type":"string","minLength":1},"minItems":0},"source_ids":{"$ref":"#/$defs/source_ids"},"values_are":{"type":"string","minLength":1},"confidence":{"$ref":"#/$defs/confidence"}},"additionalProperties":false},"dish_pairing":{"type":"object","required":["dish_key","strength","rationale","source_ids","evidence_basis"],"properties":{"dish_key":{"type":"string","minLength":1},"strength":{"enum":["medium","strong","possible","avoid"]},"rationale":{"type":"string","minLength":1},"source_ids":{"$ref":"#/$defs/source_ids"},"evidence_basis":{"enum":["structural_inference_not_directly_tasted","documented_pairing_source_pending_review"]}},"additionalProperties":false},"pairing":{"type":"object","required":["cuvee_id","scope","pairings","cautions","service","confidence","status","source_ids","hypothesis_basis"],"properties":{"cuvee_id":{"type":"string","minLength":1},"scope":{"type":"string","minLength":1},"pairings":{"type":"array","items":{"$ref":"#/$defs/dish_pairing"},"minItems":0},"cautions":{"type":"array","items":{"type":"string","minLength":1},"minItems":0},"service":{"type":"object","required":[],"properties":{"temperature_c":{"type":"array","prefixItems":[{"type":"number"},{"type":"number"}],"minItems":2,"maxItems":2},"young_aeration_minutes":{"type":"array","prefixItems":[{"type":"integer"},{"type":"integer"}],"minItems":2,"maxItems":2}},"additionalProperties":false},"confidence":{"$ref":"#/$defs/confidence"},"status":{"type":"string","minLength":1},"source_ids":{"$ref":"#/$defs/source_ids"},"hypothesis_basis":{"enum":["structural_inference_not_directly_tasted","documented_pairing_source_pending_review"]}},"additionalProperties":false},"source":{"type":"object","required":["id","title","url","type","checked_on","reuse"],"properties":{"id":{"type":"string","minLength":1},"title":{"type":"string","minLength":1},"url":{"$ref":"#/$defs/url"},"type":{"type":"string","minLength":1},"checked_on":{"type":"string","format":"date"},"reuse":{"type":"object","required":["status","store_raw_content","normalized_claim_publication","pointer_candidate_only"],"properties":{"status":{"type":"string","minLength":1},"store_raw_content":{"const":false},"normalized_claim_publication":{"type":"string","minLength":1},"pointer_candidate_only":{"const":true}},"additionalProperties":false}},"additionalProperties":false},"discrepancy":{"type":"object","required":["topic","description","source_ids"],"properties":{"topic":{"type":"string","minLength":1},"description":{"type":"string","minLength":1},"source_ids":{"$ref":"#/$defs/source_ids"}},"additionalProperties":false},"gap":{"type":"object","required":["name","reason"],"properties":{"name":{"type":"string","minLength":1},"reason":{"type":"string","minLength":1}},"additionalProperties":false},"traits":{"type":"object","additionalProperties":false,"minProperties":1,"properties":{"color":{"enum":["red","white","rose","orange",null]},"sparkling":{"type":["boolean","null"]},"sweetness":{"enum":["bone-dry","dry","off-dry","medium-sweet","sweet","liquoreux",null]},"fortification":{"enum":["none","fortified","muted",null]}}},"classification_period":{"type":"object","additionalProperties":false,"properties":{"from_year":{"$ref":"#/$defs/vintage"},"to_year":{"$ref":"#/$defs/vintage"},"classification":{"$ref":"#/$defs/text"},"source_ids":{"$ref":"#/$defs/source_ids"}},"required":["from_year","classification","source_ids"]},"edition":{"type":"object","additionalProperties":false,"properties":{"cuvee_id":{"$ref":"#/$defs/text"},"status":{"enum":["produced","not_produced","unknown","non_vintage"]},"vintage":{"$ref":"#/$defs/vintage"},"format_ml":{"type":"integer","minimum":50,"maximum":30000},"source_ids":{"$ref":"#/$defs/source_ids"},"traits":{"$ref":"#/$defs/traits"},"classification":{"$ref":"#/$defs/text"},"name":{"$ref":"#/$defs/text"}},"required":["cuvee_id","status","source_ids"],"if":{"properties":{"status":{"enum":["produced","not_produced"]}}},"then":{"required":["vintage"]},"else":{"not":{"required":["vintage"]}},"allOf":[{"if":{"properties":{"status":{"const":"not_produced"}}},"then":{"not":{"anyOf":[{"required":["format_ml"]},{"required":["traits"]}]}}}]}}}
    $schema$::json
    when 'cellarmanager.place_profile:1.0.0' then $schema$
{"$schema":"https://json-schema.org/draft/2020-12/schema","$id":"https://github.com/alexv3429/cellarmanager/blob/main/docs/schemas/place_exchange_v1.schema.json","title":"CellarManager appellation and region profile exchange — 1.0.0","type":"object","additionalProperties":false,"required":["format","schema_version","dataset_version","generated_on","language","status","profile_kind","place","ageing_groups","facts","sources"],"properties":{"format":{"const":"cellarmanager.place_profile"},"schema_version":{"const":"1.0.0"},"dataset_version":{"type":"string","pattern":"^[0-9]+\\.[0-9]+\\.[0-9]+$"},"generated_on":{"type":"string","format":"date"},"language":{"type":"string","minLength":2,"maxLength":12},"status":{"const":"draft_for_curator_review"},"profile_kind":{"enum":["appellation","region"]},"place":{"type":"object","additionalProperties":false,"required":["name","country_code","source_ids"],"properties":{"name":{"type":"string","minLength":2,"maxLength":200},"region":{"type":"string","minLength":2,"maxLength":200},"country_code":{"type":"string","pattern":"^[A-Z]{2}$"},"aliases":{"type":"array","items":{"type":"string","minLength":1,"maxLength":200},"uniqueItems":true},"source_ids":{"$ref":"#/$defs/source_ids"}}},"ageing_groups":{"type":"array","maxItems":100,"items":{"type":"object","additionalProperties":false,"required":["id","name","color","definition","source_ids","members","windows"],"properties":{"id":{"$ref":"#/$defs/local_id"},"name":{"type":"string","minLength":2,"maxLength":80},"color":{"enum":["red","white","rose","sparkling","sweet","fortified","other"]},"definition":{"type":"string","minLength":30,"maxLength":2000},"source_ids":{"$ref":"#/$defs/source_ids"},"members":{"type":"array","minItems":1,"maxItems":200,"items":{"type":"object","additionalProperties":false,"required":["kind","name","rationale","source_ids"],"properties":{"kind":{"enum":["place","product","release"]},"name":{"type":"string","minLength":2,"maxLength":200},"producer":{"type":"string","minLength":2,"maxLength":200},"appellation":{"type":"string","minLength":2,"maxLength":200},"vintage":{"type":"integer","minimum":1800,"maximum":2200},"first_vintage":{"type":"integer","minimum":1800,"maximum":2200},"last_vintage":{"type":"integer","minimum":1800,"maximum":2200},"rationale":{"type":"string","minLength":30,"maxLength":1000},"source_ids":{"$ref":"#/$defs/source_ids"}}}},"windows":{"type":"array","minItems":1,"maxItems":100,"items":{"$ref":"#/$defs/window"}}}}},"facts":{"type":"array","maxItems":200,"items":{"type":"object","additionalProperties":false,"required":["kind","text","source_ids"],"properties":{"kind":{"enum":["history","grapes","style","acidity","sweetness","body","structure","serving","pairing"]},"text":{"type":"string","minLength":2,"maxLength":2000},"source_ids":{"$ref":"#/$defs/source_ids"}}}},"sources":{"type":"array","minItems":1,"maxItems":300,"items":{"type":"object","additionalProperties":false,"required":["id","title","url","checked_on","reuse"],"properties":{"id":{"$ref":"#/$defs/local_id"},"title":{"type":"string","minLength":2,"maxLength":200},"url":{"type":"string","format":"uri","pattern":"^https://"},"checked_on":{"type":"string","format":"date"},"reuse":{"type":"object","additionalProperties":false,"required":["status","store_raw_content","pointer_candidate_only"],"properties":{"status":{"enum":["rights_not_reviewed","reuse_allowed","restricted"]},"store_raw_content":{"const":false},"pointer_candidate_only":{"const":true}}}}}}},"allOf":[{"if":{"properties":{"profile_kind":{"const":"appellation"}}},"then":{"properties":{"place":{"required":["name","region","country_code","source_ids"]}}}},{"if":{"properties":{"profile_kind":{"const":"region"}}},"then":{"properties":{"place":{"not":{"required":["region"]}}}}}],"$defs":{"local_id":{"type":"string","pattern":"^[a-z0-9][a-z0-9_-]{0,119}$"},"source_ids":{"type":"array","minItems":1,"maxItems":20,"uniqueItems":true,"items":{"$ref":"#/$defs/local_id"}},"window":{"type":"object","additionalProperties":false,"required":["vintage","first_trial_year","best_start_year","best_end_year","rationale","date_origin","confidence","source_ids","review_status"],"properties":{"vintage":{"type":"integer","minimum":1800,"maximum":2200},"first_trial_year":{"type":"integer","minimum":1800,"maximum":2300},"best_start_year":{"type":"integer","minimum":1800,"maximum":2300},"best_end_year":{"type":"integer","minimum":1800,"maximum":2300},"rationale":{"type":"string","minLength":30,"maxLength":2000},"date_origin":{"enum":["curator_model_estimate_not_source_fact","source_stated_three_dates_pending_review"]},"confidence":{"enum":["low","medium","high"]},"source_ids":{"$ref":"#/$defs/source_ids"},"review_status":{"const":"candidate_not_approved"}}}}}
    $schema$::json
  end
$$;

-- Object-by-object validation is also done server-side. A syntactically valid
-- pointer to a nonexistent source (or a real source with the wrong URL) is
-- never repaired by guessing from the remaining references.
create function private.library_reference_error(p_node jsonb,p_urls jsonb,p_cuvees jsonb)
returns text language plpgsql immutable set search_path='' as $$
declare k text; v jsonb; e text; ids jsonb; urls jsonb;
begin
  if jsonb_typeof(p_node)='array' then
    for v in select value from jsonb_array_elements(p_node) loop
      e:=private.library_reference_error(v,p_urls,p_cuvees);
      if e is not null then return e; end if;
    end loop;
  elsif jsonb_typeof(p_node)='object' then
    if (p_node ? 'cuvee_id' and not p_cuvees ? (p_node->>'cuvee_id')) or
      exists(select 1 from jsonb_array_elements_text(p_node->'applies_to_cuvee_ids') x where not p_cuvees ? x) then
      return 'invalid_document';
    end if;
    if (p_node->>'first_trial_year')::int > (p_node->>'best_start_year')::int then return 'invalid_dates'; end if;
    for k,v in select key,value from jsonb_each(p_node) loop
      if k in ('source_id','source_ids','supporting_source_ids') then
        ids:=case when k='source_id' then jsonb_build_array(v) else v end;
        if exists(select 1 from jsonb_array_elements_text(ids) x group by x having count(*)>1) then
          return 'invalid_document';
        end if;
        if exists(select 1 from jsonb_array_elements_text(ids) x where not p_urls ? x) then
          return 'missing_source';
        end if;
        urls:=p_node->replace(k,'source_id','source_url');
        if urls is not null then
          if k='source_id' then urls:=jsonb_build_array(urls); end if;
          if (select jsonb_agg(x order by x) from jsonb_array_elements_text(urls) x)
             is distinct from
             (select jsonb_agg(p_urls->>x order by p_urls->>x) from jsonb_array_elements_text(ids) x) then
            return 'inconsistent_source';
          end if;
        end if;
      elsif k<>'milestone_support' then
        e:=private.library_reference_error(v,p_urls,p_cuvees);
        if e is not null then return e; end if;
      end if;
    end loop;
    if (p_node->>'best_start_year')::int>(p_node->>'best_end_year')::int
        or (p_node->>'start_year')::int>(p_node->>'end_year')::int
        or (p_node->>'vintage')::int>least((p_node->>'first_trial_year')::int,
          (p_node#>>'{proposal,first_trial_year}')::int,(p_node->>'first_drink_advice_year')::int,
          (p_node->>'best_start_year')::int,(p_node->>'best_end_year')::int,
          (p_node->>'start_year')::int,(p_node->>'end_year')::int)
        or (p_node->>'from_vintage')::int>(p_node->>'through_vintage')::int
        or (p_node->>'from_year')::int>(p_node->>'to_year')::int
        or (p_node->>'first_vintage')::int>(p_node->>'last_vintage')::int then return 'invalid_dates'; end if;
  end if;
  return null;
end
$$;

create function private.library_document_error(d jsonb)
returns text language plpgsql stable set search_path='' as $$
declare u jsonb; c jsonb;
begin
  if d is null or octet_length(d::text)>2000000 or length(d->>'dataset_version')>120 or
     extensions.jsonb_matches_schema(private.library_exchange_schema(d),d) is not true then
    return 'invalid_document';
  end if;
  select jsonb_object_agg(s->>'id',s->>'url') into u from jsonb_array_elements(d->'sources') s;
  select coalesce(jsonb_object_agg(s->>'id',true),'{}') into c from jsonb_array_elements(d->'cuvees') s;
  if (select count(*) from jsonb_object_keys(u))<>jsonb_array_length(d->'sources')
    or (select count(*) from jsonb_object_keys(c))<>jsonb_array_length(d->'cuvees')
    or exists(select 1 from jsonb_array_elements(d->'sources') s
      where (s->>'checked_on')::date > (d->>'generated_on')::date or s->>'url' !~ '^https://[^/@[:space:]]+([/?#]|$)')
    or exists(select 1 from jsonb_array_elements(d->'exact_release_calibrations') r
      group by r->>'cuvee_id',r->>'vintage',r->>'format_ml' having count(*)>1)
    or exists(select 1 from jsonb_array_elements(d->'editions') r
      group by r->>'cuvee_id',r->>'vintage',r->>'format_ml',r#>>'{traits,color}',r->>'status' having count(*)>1)
    -- Different opinions belong to different sources. Within one file an
    -- explicit non-production cannot also support a release or a calibration.
    or exists(
      select r->>'cuvee_id',r->>'vintage' from (
        select value r,true absent from jsonb_array_elements(d->'known_nonproduced_releases')
        union all select value,value->>'status'='not_produced'
          from jsonb_array_elements(d->'editions') where value ? 'vintage'
        union all select value,false from jsonb_array_elements(d->'exact_release_calibrations')
        union all select value,false from jsonb_array_elements(d->'external_drinking_observations')
      ) assertions group by 1,2 having bool_or(absent) and bool_or(not absent))
    or exists(select 1 from jsonb_array_elements(d->'ageing_groups') q group by q->>'id' having count(*)>1)
    or exists(select 1 from jsonb_array_elements(d->'cuvees') q
      where nullif(btrim(q->>'name'),'') is null or (q->>'color' in ('red','white','rose','orange')
        and q->>'color'<>q#>>'{traits,color}')) then
    return 'invalid_document';
  end if;
  return private.library_reference_error(d,u,c);
exception when data_exception then return 'invalid_document';
end
$$;

create table private.library_documents (
  digest text primary key check(digest=private.library_document_hash(document)),
  document jsonb not null,
  created_at timestamptz not null default now()
);

-- An accredited editorial channel belongs to a specific membership, not
-- just a login. Leaving and rejoining cannot revive its authorization.
create table private.library_editor_rules (
  id uuid primary key default gen_random_uuid(),
  membership_id uuid not null,
  household_id uuid not null references public.households(id) on delete cascade,
  editor_id uuid not null,
  scope jsonb not null,
  kinds text[] not null,
  individual_review text[] not null,
  accreditation text not null check(length(btrim(accreditation))>=8),
  editorial_clearance text not null check(length(btrim(editorial_clearance))>=8),
  received_from timestamptz not null,
  valid_until timestamptz not null check(isfinite(valid_until) and valid_until>received_from),
  decided_at timestamptz not null default clock_timestamp(),
  decided_by text not null default session_user,
  revoked_at timestamptz, revoked_by text, reason text
);
create unique index library_one_editor_policy on private.library_editor_rules(membership_id)
  where revoked_at is null;

-- Only the database owner can register a decision backed by independently
-- verified evidence. Each revision, recipient, source URL and category is
-- checked separately. Neither membership nor a curator UI role implies this.
create table private.library_document_grants (
  id uuid primary key default gen_random_uuid(),
  rule_id uuid references private.library_editor_rules(id) on delete cascade,
  digest text not null check(digest ~ '^[0-9a-f]{64}$'),
  household_id uuid not null references public.households(id) on delete cascade,
  kinds text[] not null,
  verified_sources jsonb not null,
  evidence text not null check(length(btrim(evidence))>=8),
  decided_by text not null default session_user,
  decided_at timestamptz not null default now(),
  revoked_at timestamptz, revoked_by text, reason text,
  prepared_at timestamptz,
  incomplete boolean not null default false
);
create unique index library_active_document_right on private.library_document_grants(digest,household_id,kinds)
  where revoked_at is null and rule_id is null;
create unique index library_editor_decision on private.library_document_grants(digest,rule_id)
  where rule_id is not null;
create index library_active_recipient on private.library_document_grants(household_id) where revoked_at is null;

create table private.library_deposits (
  id uuid primary key default gen_random_uuid(),
  membership_id uuid not null,
  household_id uuid not null references public.households(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  digest text not null,
  filename text not null,
  title text not null,
  problem text,
  subject text,
  issue_key text,
  revision numeric[],
  generated_on date,
  origin_keys text[],
  covered_targets text[],
  aside boolean not null default false,
  correction_of uuid references private.library_deposits(id) on delete set null,
  corrected_by uuid references private.library_deposits(id) on delete set null,
  created_at timestamptz not null default clock_timestamp(),
  unique(household_id,user_id,digest)
);

-- Claims are independently retractable, sourced projections, never raw
-- records and never a second wine identity store. The same canonical entity
-- and same claim can be referenced by several independently granted files.
create table private.library_claims (
  claim_id uuid primary key default gen_random_uuid(),
  kind text not null check(kind in ('producer','product','place','edition','traits','fact','window')),
  producer_id uuid references public.wine_reference_producers(id),
  product_id uuid references public.wine_reference_products(id),
  release_id uuid references public.wine_reference_releases(id),
  place_id uuid references public.enrichment_places(id),
  vintage int,
  format_ml int,
  payload jsonb not null,
  sources jsonb not null check(jsonb_array_length(sources)>0),
  version text not null unique,
  opinion_key text,
  withdrawn_at timestamptz, withdrawn_by text, reason text
);
create index library_claim_opinion on private.library_claims(opinion_key) where opinion_key is not null;
create index library_claim_entity on private.library_claims(kind,producer_id,product_id,vintage,format_ml);
create index library_claim_name on private.library_claims(kind,private.common_library_identity_text(payload->>'name'));
create table private.library_claim_authorizations (
  grant_id uuid not null references private.library_document_grants(id) on delete cascade,
  claim_id uuid not null references private.library_claims(claim_id),
  primary key(grant_id,claim_id)
);
create index library_claim_sources on private.library_claim_authorizations(claim_id);

revoke all on private.library_editor_rules,private.library_documents,private.library_document_grants,private.library_deposits,
  private.library_claims,private.library_claim_authorizations from public,anon,authenticated,powersync_role,service_role;

-- Do not duplicate the less informative projection of an edition when a
-- second decision permits more information from the *same* revision and
-- sources. The narrower grant remains valid if the wider one is revoked.
create function private.library_effective_grants(h uuid)
returns setof private.library_document_grants language sql stable set search_path='' as $$
  with eligible as materialized (
    select g.* from private.library_document_grants g
    where g.household_id=h and g.revoked_at is null and (g.rule_id is null or (
      exists(select 1 from private.library_editor_rules r join public.household_members m
        on m.id=r.membership_id and m.household_id=r.household_id and m.user_id=r.editor_id
        where r.id=g.rule_id and r.household_id=h and r.revoked_at is null and statement_timestamp()<r.valid_until)
      -- A decision on the individual revision, even a withdrawal, prevails.
      and not exists(select 1 from private.library_document_grants exact
        where exact.household_id=h and exact.digest=g.digest
          and (exact.rule_id is null or exact.revoked_at is not null)))))
  select g.* from eligible g where not exists(
    select 1 from eligible other where other.digest=g.digest and other.id<>g.id
      and other.prepared_at is not null and other.kinds @> g.kinds
      and other.verified_sources @> g.verified_sources and
      (other.kinds<>g.kinds or other.verified_sources<>g.verified_sources or other.id<g.id))
$$;

-- A caller is responsible for a membership check on the requested household.
-- No RPC or replication client is granted this internal reader.
create function private.library_admitted_claims(p_household_id uuid)
returns table(claim_id uuid,kind text,producer_id uuid,product_id uuid,release_id uuid,place_id uuid,
              vintage int,format_ml int,payload jsonb,sources jsonb,version text)
language sql stable set search_path='' as $$
  select c.claim_id,c.kind,c.producer_id,c.product_id,c.release_id,c.place_id,
         c.vintage,c.format_ml,c.payload,c.sources,c.version
  from private.library_claims c
  where c.withdrawn_at is null and exists(
    select 1 from private.library_claim_authorizations ca join private.library_effective_grants(p_household_id) g
      on g.id=ca.grant_id where ca.claim_id=c.claim_id and g.prepared_at is not null)
$$;

create function private.library_verified_sources(d jsonb, ids jsonb, verified jsonb)
returns jsonb language sql immutable set search_path='' as $$
  with refs as (
    select distinct x as id from jsonb_array_elements_text(ids) x
  )
  select jsonb_agg(s-'reuse' order by s->>'url',s->>'id')
  from jsonb_array_elements(d->'sources') s join refs r on r.id=s->>'id'
  where s->>'url'=verified->>r.id and s#>>'{reuse,status}'<>'restricted'
  having count(*)=(select count(*) from refs)
$$;

create function private.library_add_claim(
  g uuid,k text, p jsonb,s jsonb,producer uuid default null,product uuid default null,
  place uuid default null,release uuid default null,yr int default null,ml int default null
) returns void language plpgsql set search_path='' as $$
declare fingerprint text; cid uuid; opinion text;
begin
  if s is null then
    update private.library_document_grants set incomplete=true where id=g;
    return;
  end if;
  -- Keep the exact provenance on each version. The narrower equivalence
  -- used for a withdrawal ignores a local key or a changed consultation date.
  if k='window' then
    select private.library_document_hash(jsonb_build_array(product,yr,ml,p,
      jsonb_agg(distinct value->>'url' order by value->>'url'))) into opinion from jsonb_array_elements(s);
    if exists(select from private.library_claims where opinion_key=opinion and withdrawn_at is not null) then
      update private.library_document_grants set incomplete=true where id=g;
      return;
    end if;
  end if;
  fingerprint:=private.library_document_hash(jsonb_build_array(k,producer,product,place,release,yr,ml,p,s));
  insert into private.library_claims(kind,producer_id,product_id,place_id,release_id,vintage,format_ml,payload,sources,version,opinion_key)
    values(k,producer,product,place,release,yr,ml,p,s,fingerprint,opinion)
    on conflict(version) do nothing returning claim_id into cid;
  if cid is null then select claim_id into strict cid from private.library_claims where version=fingerprint; end if;
  insert into private.library_claim_authorizations(grant_id,claim_id) values(g,cid) on conflict do nothing;
end
$$;

-- Reuse known identities under their actual parents. File-local keys never
-- participate. A restricted spelling must not leak via older, unscoped graph
-- readers. A new node gets an opaque stable identifier there, and its real
-- names/aliases remain in projections subject to the active grant.
create function private.library_identity(k text,p jsonb,parent uuid default null)
returns uuid language plpgsql set search_path='' as $$
declare id_found uuid; n int; label text:=btrim(p->>'name'); names text[];
begin
  -- Shared surnames are useful for search, but cannot merge two producers.
  -- One side must provide its actual name, not merely an alias in each file.
  label:=private.common_library_identity_text(label);
  select array_agg(distinct private.common_library_identity_text(value)) into names
    from jsonb_array_elements_text(jsonb_build_array(label)||coalesce(p->'aliases','[]')) x
    where length(private.common_library_identity_text(value))>=2
      and (k='product' or value=label or private.common_library_identity_text(value) like '% %');
  if length(label)<2 or names is null then return null; end if;

  with candidates as (
    select r.id from public.wine_reference_producers r
      where k='producer' and r.canonical_name not like 'restricted:%'
        and private.common_library_identity_text(r.canonical_name)=any(names)
    union
    select r.id from public.wine_reference_products r
      where k='product' and r.producer_id=parent and r.canonical_name not like 'restricted:%'
        and private.common_library_identity_text(r.canonical_name)=any(names)
    union
    select a.entity_id from public.wine_reference_aliases a
      where a.entity_type=k and a.normalized_value=label and (k='product' or label like '% %')
        and (k='producer' or exists(select 1 from public.wine_reference_products r
          where r.id=a.entity_id and r.producer_id=parent))
    union
    select case k when 'producer' then c.producer_id else c.product_id end
      from private.library_claims c where c.kind=k and (k='producer' or c.producer_id=parent)
        and c.withdrawn_at is null and (private.common_library_identity_text(c.payload->>'name')=any(names)
          or exists(select 1 from jsonb_array_elements_text(c.payload->'aliases') a
             where private.common_library_identity_text(a)=label and (k='product' or label like '% %')))
  )
  select count(*),min(id::text)::uuid into n,id_found from candidates q
    where not exists(select 1 from public.wine_reference_supersessions x where x.predecessor_entity_id=q.id)
      and not exists(select 1 from private.library_claims c where c.kind=k
        and (case k when 'producer' then c.producer_id else c.product_id end)=q.id
        and c.withdrawn_at is null
        and (private.common_library_identity_text(c.payload->>'region')<>private.common_library_identity_text(p->>'region')
          or private.common_library_identity_text(c.payload->>'country')<>private.common_library_identity_text(p->>'country')
          or private.common_library_identity_text(c.payload->>'appellation')<>private.common_library_identity_text(p->>'appellation')));
  if n>1 then return null; end if;
  if n=0 then
    insert into public.wine_reference_entities(entity_type) values(k) returning id into id_found;
    if k='producer' then
      insert into public.wine_reference_producers(id,canonical_name) values(id_found,'restricted:'||id_found);
    elsif k='product' then
      insert into public.wine_reference_products(id,producer_id,canonical_name)
        values(id_found,parent,'restricted:'||id_found);
    else raise exception 'Unexpected entity type';
    end if;
  end if;
  return id_found;
end
$$;

create function private.library_release(product uuid,yr int)
returns uuid language plpgsql set search_path='' as $$
declare n int; rid uuid;
begin
  if yr is null then return null; end if;
  with options as (
    select r.id from public.wine_reference_releases r where r.product_id=product and r.vintage_year=yr
    union
    select c.release_id from private.library_claims c where c.product_id=product and c.kind='edition'
       and c.vintage=yr and c.release_id is not null
  ) select count(*),min(o.id::text)::uuid into n,rid from options o
     where not exists(select 1 from public.wine_reference_supersessions x where x.predecessor_entity_id=o.id);
  if n>1 then return null; end if;
  if n=0 then
    insert into public.wine_reference_entities(entity_type) values('release') returning id into rid;
    insert into public.wine_reference_releases(id,product_id,release_designator)
      values(rid,product,'restricted:'||rid);
  end if;
  return rid;
end
$$;

create function private.library_place(p jsonb,k text,parent uuid)
returns uuid language plpgsql set search_path='' as $$
declare n int; rid uuid; nm text:=private.common_library_identity_text(p->>'name');
begin
  with options as (
    select r.id from public.enrichment_places r where r.place_type=k
      and r.country_code=p->>'country_code' and r.parent_id is not distinct from parent
      and (private.common_library_identity_text(r.canonical_name)=nm or exists(
        select 1 from public.enrichment_place_aliases a where a.place_id=r.id and a.normalized_value=nm))
    union
    select c.place_id from private.library_claims c join public.enrichment_places r on r.id=c.place_id
     where c.kind='place' and c.payload->>'profile_kind'=k and c.payload->>'country_code'=p->>'country_code'
       and private.common_library_identity_text(c.payload->>'name')=nm and r.parent_id is not distinct from parent
  ) select count(*),min(o.id::text)::uuid into n,rid from options o;
  if n>1 or nm='' or (k='appellation' and parent is null) then return null; end if;
  if n=0 then
    rid:=gen_random_uuid();
    insert into public.enrichment_places(id,parent_id,place_type,canonical_name)
      values(rid,parent,k,'restricted:'||rid);
  end if;
  return rid;
end
$$;

-- Expand explicit observations only. A non-production, unknown year, generic
-- interval or NV statement is not a dated release or a three-date optimum.
create function private.library_release_items(d jsonb,local_key text)
returns table(edition jsonb,source_ids jsonb,advice jsonb,advice_ids jsonb)
language sql immutable set search_path='' as $$
  select r-'cuvee_id'-'source_ids',r->'source_ids',null::jsonb,null::jsonb
    from jsonb_array_elements(d->'editions') r where r->>'cuvee_id'=local_key
  union all
  select jsonb_build_object('status','not_produced','vintage',r->'vintage'),r->'source_ids',null,null
    from jsonb_array_elements(d->'known_nonproduced_releases') r where r->>'cuvee_id'=local_key
  union all
  select jsonb_build_object('status','produced','vintage',r->'vintage','format_ml',r->'format_ml'),
    r#>'{release_existence,source_ids}',
    jsonb_build_object('original_claim_type','estimate',
      'first_trial_year',r#>'{proposal,first_trial_year}','best_start_year',r#>'{proposal,best_start_year}',
      'best_end_year',r#>'{proposal,best_end_year}','confidence',r#>'{proposal,confidence}',
      'rationale',r#>'{proposal,rationale}','date_origin',r#>'{proposal,date_origin}'),
    r#>'{proposal,supporting_source_ids}'
    from jsonb_array_elements(d->'exact_release_calibrations') r
    where r->>'cuvee_id'=local_key and r#>>'{release_existence,status}'='confirmed_by_named_vintage_source'
  union all
  select jsonb_build_object('status','produced','vintage',r->'vintage','format_ml',r->'format_ml'),
    jsonb_build_array(r->'source_id'),r-'cuvee_id'-'source_url'-'source_id'-'vintage'-'format_ml',
    jsonb_build_array(r->'source_id')
    from jsonb_array_elements(d->'external_drinking_observations') r where r->>'cuvee_id'=local_key
$$;

create function private.library_traits(c jsonb)
returns jsonb language sql immutable set search_path='' as $$
  select (case when c->>'color' in ('red','white','rose','orange')
      then jsonb_build_object('color',c->>'color')
    when c->>'color'='sparkling' then '{"sparkling":true}'::jsonb
    when c->>'color'='fortified' then '{"fortification":"fortified"}'::jsonb
    when c->>'color'='sweet' then '{"sweetness":"sweet"}'::jsonb
    else '{}'::jsonb end) || coalesce(c->'traits','{}')
$$;

-- Only the signed-off categories and their own verified source pointers pass
-- this boundary. Editorial guidance remains separate from the formal library.
create function private.library_project_document(grant_key uuid)
returns void language plpgsql set search_path='' as $$
declare
  g private.library_document_grants%rowtype;
  d jsonb; p jsonb; c jsonb; x jsonb; s jsonb; f text; key_name text;
  parent_id uuid; producer uuid; product uuid; place uuid; rid uuid;
  local_id text; yr int; ml int; t jsonb; item record; v_region jsonb;
  evidence_ids jsonb; v_advice jsonb; edition_traits jsonb; v_edition jsonb;
  dish jsonb; allowed_dishes jsonb;
begin
  select * into g from private.library_document_grants where id=grant_key
    and revoked_at is null and prepared_at is null for update;
  if not found then return; end if;
  select document into d from private.library_documents where digest=g.digest;
  if not found then return; end if;
  -- Serialize the brief graph allocation, including differently hashed
  -- revisions arriving simultaneously for the same producer.
  perform pg_advisory_xact_lock(927412,4);
  -- A rule certifies a named subject. Additional names in the draft cannot
  -- redirect it to a different producer/place or generate household matches.
  if g.rule_id is not null then
    f:=case when d ? 'producer' then 'producer' else 'place' end;
    if jsonb_array_length(d->f->'aliases')>0 or jsonb_array_length(d->f->'name_history')>0 then
      d:=jsonb_set(d,array[f],((d->f)-'name_history')||'{"aliases":[]}'::jsonb);
      update private.library_document_grants set incomplete=true where id=g.id;
    end if;
  end if;
  if d->>'format'='cellarmanager.place_profile' then
    p:=d->'place';
    s:=private.library_verified_sources(d,p->'source_ids',g.verified_sources);
    if s is not null then
      if d->>'profile_kind'='appellation' then
        v_region:=jsonb_build_object('name',p->>'region','country_code',p->>'country_code','profile_kind','region');
        parent_id:=private.library_place(v_region,'region',null);
        if parent_id is not null then
          perform private.library_add_claim(g.id,'place',v_region,s,place=>parent_id);
        end if;
      end if;
      place:=private.library_place(p,d->>'profile_kind',parent_id);
    end if;
    if place is not null then
      perform private.library_add_claim(g.id,'place',(p-'source_ids')||
        jsonb_build_object('profile_kind',d->>'profile_kind'),s,place=>place);
      if 'fact'=any(g.kinds) then
        for x in select value from jsonb_array_elements(d->'facts') loop
          perform private.library_add_claim(g.id,'fact',x-'source_ids',
            private.library_verified_sources(d,x->'source_ids',g.verified_sources),place=>place);
        end loop;
      end if;
    end if;
    update private.library_document_grants set prepared_at=clock_timestamp(),
      incomplete=incomplete or place is null or jsonb_array_length(d->'ageing_groups')>0
        or (jsonb_array_length(d->'facts')>0 and not 'fact'=any(g.kinds))
      where id=g.id;
    return;
  end if;

  p:=d->'producer';
  evidence_ids:=p->'source_ids';
  for x in select value from jsonb_array_elements(p->'name_history') loop
    evidence_ids:=evidence_ids || (x->'source_ids');
  end loop;
  s:=private.library_verified_sources(d,evidence_ids,g.verified_sources);
  if s is not null then producer:=private.library_identity('producer',p); end if;
  if producer is null then
    update private.library_document_grants set prepared_at=clock_timestamp(),incomplete=true where id=g.id;
    return;
  end if;
  perform private.library_add_claim(g.id,'producer',p-'source_ids'-'id'-'general_style',s,producer);
  if p ? 'general_style' and 'fact'=any(g.kinds) then
    perform private.library_add_claim(g.id,'fact',jsonb_build_object('kind','general_style','text',p->>'general_style'),s,producer);
  end if;
  if not 'fact'=any(g.kinds) and (p ? 'general_style'
      or jsonb_array_length(d->'structure_profiles')>0 or jsonb_array_length(d->'pairing_profiles')>0) then
    update private.library_document_grants set incomplete=true where id=g.id;
  end if;

  for c in select value from jsonb_array_elements(d->'cuvees') loop
    local_id:=c->>'id';
    evidence_ids:=c->'source_ids';
    for x in select value from jsonb_array_elements(c->'name_history')
             union all select value from jsonb_array_elements(c->'classification_history') loop
      evidence_ids:=evidence_ids || (x->'source_ids');
    end loop;
    s:=private.library_verified_sources(d,evidence_ids,g.verified_sources);
    product:=null;
    if s is not null then product:=private.library_identity('product',c,producer); end if;
    if product is null then
      update private.library_document_grants set incomplete=true where id=g.id;
      continue;
    end if;
    perform private.library_add_claim(g.id,'product',
      c-array['id','source_ids','identity_status','vintage_existence_policy','identity_note',
        'style_summary','site_description','grape','traits'],s,producer,product);

    t:=private.library_traits(c);
    if 'traits'=any(g.kinds) and t<>'{}'::jsonb then
      perform private.library_add_claim(g.id,'traits',t,
        private.library_verified_sources(d,c->'source_ids',g.verified_sources),producer,product,
        ml=>(c->>'format_constraint_ml')::int);
    elsif c ? 'traits' then
      update private.library_document_grants set incomplete=true where id=g.id;
    end if;
    if 'fact'=any(g.kinds) then
      foreach f in array array['grape','site_description','style_summary'] loop
        if c ? f then
          perform private.library_add_claim(g.id,'fact',jsonb_build_object('kind',f,'text',c->>f),
            private.library_verified_sources(d,c->'source_ids',g.verified_sources),producer,product);
        end if;
      end loop;
      foreach key_name in array array['structure_profiles','pairing_profiles'] loop
        for x in select value from jsonb_array_elements(d->key_name) where value->>'cuvee_id'=local_id loop
          evidence_ids:=x->'source_ids';
          if key_name='pairing_profiles' then
            -- An approved service/profile source does not establish a right
            -- to communicate the dish hypotheses attributed to other sources.
            allowed_dishes:='[]';
            for dish in select value from jsonb_array_elements(x->'pairings') loop
              if private.library_verified_sources(d,dish->'source_ids',g.verified_sources) is null then
                update private.library_document_grants set incomplete=true where id=g.id;
              else
                allowed_dishes:=allowed_dishes||jsonb_build_array(dish);
                evidence_ids:=evidence_ids||(dish->'source_ids');
              end if;
            end loop;
            x:=jsonb_set(x,'{pairings}',allowed_dishes);
          end if;
          perform private.library_add_claim(g.id,'fact',(x-'cuvee_id'-'source_ids')||
            jsonb_build_object('kind',split_part(key_name,'_',1)),
            private.library_verified_sources(d,evidence_ids,g.verified_sources),producer,product,
            ml=>(c->>'format_constraint_ml')::int);
        end loop;
      end loop;
    elsif c ?| array['grape','site_description','style_summary'] then
      update private.library_document_grants set incomplete=true where id=g.id;
    end if;
    for item in select * from private.library_release_items(d,local_id) loop
      s:=private.library_verified_sources(d,item.source_ids,g.verified_sources);
      yr:=(item.edition->>'vintage')::int;
      ml:=(item.edition->>'format_ml')::int;
      if s is null or ml<>(c->>'format_constraint_ml')::int then
        update private.library_document_grants set incomplete=true where id=g.id;
        continue;
      end if;
      rid:=case when item.edition->>'status'='produced' then private.library_release(product,yr) end;
      if rid is null and item.edition->>'status'='produced' then
        update private.library_document_grants set incomplete=true where id=g.id;
        continue;
      end if;
      v_edition:=item.edition-'traits';
      if 'traits'=any(g.kinds) and item.edition ? 'traits'
         and item.edition->>'status' in ('produced','non_vintage') then
        if item.edition#>>'{traits,color}' is not null then
          v_edition:=v_edition||jsonb_build_object('color',item.edition#>'{traits,color}');
        end if;
        if item.edition->>'status'='produced' then
          perform private.library_add_claim(g.id,'traits',item.edition->'traits',s,producer,product,null,rid,yr,ml);
        else
          -- A non-vintage bottling is not the whole product. Keep its explicit
          -- attributes bound to the NV declaration, never to all vintages.
          v_edition:=v_edition||jsonb_build_object('traits',item.edition->'traits');
        end if;
      elsif item.edition ? 'traits' then
        update private.library_document_grants set incomplete=true where id=g.id;
      end if;
      perform private.library_add_claim(g.id,'edition',v_edition,s,producer,product,null,rid,yr,ml);
      if item.advice is null then continue; end if;
      if not 'window'=any(g.kinds) then
        update private.library_document_grants set incomplete=true where id=g.id;
        continue;
      end if;
      -- A context-free assertion is unsafe if the same edition exists in
      -- more than one explicit colour without a way to disambiguate it.
      select jsonb_agg(distinct e#>>'{traits,color}') into edition_traits
        from jsonb_array_elements(d->'editions') e
        where e->>'cuvee_id'=local_id and (e->>'vintage')::int=yr and e->>'status'='produced'
          and (not e ? 'format_ml' or (e->>'format_ml')::int=ml) and e#>>'{traits,color}' is not null;
      if jsonb_array_length(edition_traits)>1 or (edition_traits is not null and
         (not 'traits'=any(g.kinds) or exists(select 1 from jsonb_array_elements(d->'editions') e
           where e->>'cuvee_id'=local_id and (e->>'vintage')::int=yr and e#>>'{traits,color}' is not null
           and (not e ? 'format_ml' or (e->>'format_ml')::int=ml)
           and private.library_verified_sources(d,e->'source_ids',g.verified_sources) is null))) then
        update private.library_document_grants set incomplete=true where id=g.id;
        continue;
      end if;
      v_advice:=item.advice||jsonb_build_object('color',coalesce(edition_traits->>0,
        case when 'traits'=any(g.kinds) then t->>'color'
          when c->>'color' in ('red','white','rose','orange') then c->>'color' end));
      if v_advice->>'original_claim_type'<>'estimate' or item.advice ? 'date_origin' then
        perform private.library_add_claim(g.id,'window',v_advice,
          private.library_verified_sources(d,item.advice_ids,g.verified_sources),producer,product,null,rid,yr,ml);
      end if;
    end loop;
  end loop;
  update private.library_document_grants set prepared_at=clock_timestamp() where id=g.id;
end
$$;

-- The same digest lock is used for admission before and after the archive is
-- present, so an authorization racing a deposit cannot miss it.
create function private.allow_library_document(
  p_document jsonb,p_household_id uuid,p_kinds text[],p_verified_sources jsonb,p_evidence text
) returns uuid language plpgsql set search_path='' as $$
declare h text:=private.library_document_hash(p_document); k text[]; grant_key uuid;
begin
  if private.library_document_error(p_document) is not null then
    raise exception using errcode='22023',message='A valid, reviewed input is required';
  end if;
  select array_agg(distinct x order by x) into k from unnest(p_kinds) x;
  if k is null or array_position(k,null) is not null or not 'identity'=any(k)
      or not k <@ array['identity','fact','window','traits']::text[]
      or jsonb_typeof(p_verified_sources) is distinct from 'object' or p_verified_sources='{}'
      or exists(select 1 from jsonb_each_text(p_verified_sources) v
        where not exists(select 1 from jsonb_array_elements(p_document->'sources') s
          where s->>'id'=v.key and s->>'url'=v.value and s#>>'{reuse,status}'<>'restricted')) then
    raise exception using errcode='22023',message='Check recipient, authorized categories and independently verified source pointers';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(substr(h,1,32)::uuid::text,0));
  insert into private.library_document_grants(digest,household_id,kinds,verified_sources,evidence)
    values(h,p_household_id,k,p_verified_sources,p_evidence)
    on conflict(digest,household_id,kinds) where revoked_at is null and rule_id is null do nothing returning id into grant_key;
  if grant_key is null then
    select id into grant_key from private.library_document_grants where digest=h and household_id=p_household_id
      and kinds=k and verified_sources=p_verified_sources and revoked_at is null and rule_id is null;
    if not found then
      raise exception using errcode='22023',message='Revoke the previous source decision before replacing it';
    end if;
  end if;
  perform private.library_project_document(grant_key);
  return grant_key;
end
$$;

create function private.revoke_library_authorization(p_grant_id uuid,p_reason text)
returns void language plpgsql set search_path='' as $$
begin
  if nullif(btrim(p_reason),'') is null then raise exception 'Record a reason'; end if;
  update private.library_document_grants set revoked_at=clock_timestamp(),revoked_by=session_user,reason=p_reason
    where id=p_grant_id and revoked_at is null;
end
$$;
create function private.withdraw_library_claim(p_claim_id uuid,p_reason text)
returns void language plpgsql set search_path='' as $$
begin
  if nullif(btrim(p_reason),'') is null then raise exception 'Record a reason'; end if;
  perform pg_advisory_xact_lock(927412,4);
  update private.library_claims set withdrawn_at=clock_timestamp(),withdrawn_by=session_user,reason=p_reason
    where withdrawn_at is null and (claim_id=p_claim_id or opinion_key=(
      select c.opinion_key from private.library_claims c where c.claim_id=p_claim_id));
end
$$;

-- An unresolved source belongs to its subject, not a local JSON key, a path
-- on the member's machine or a file name. A later valid document has to
-- contain that subject, not merely the same producer.
create function private.library_issue_targets(d jsonb,fault text)
returns table(target text,subject text) language sql immutable set search_path='' as $$
  with context as (
    select jsonb_object_agg(c->>'id',c) cuvees,
      (select jsonb_object_agg(s->>'id',s->>'url') from jsonb_array_elements(d->'sources') s) urls
    from jsonb_array_elements(d->'cuvees') c
  ), sections as (
    select key section,element node from jsonb_each(d)
    cross join lateral jsonb_array_elements(case when jsonb_typeof(value)='array'
      then value else jsonb_build_array(value) end) x(element)
    where key not in ('sources','import_policy') and jsonb_typeof(element)='object'
  ), parts as (
    select section,node- 'pairings'-'name_history'-'classification_history' element,node from sections
    union all
    select section||'.'||k,e,node from sections
    cross join unnest(array['pairings','name_history','classification_history']) k
    cross join lateral jsonb_array_elements(node->k) e
  ), targets as (
    select section,element,case when section like 'cuvees%' then node
      else cuvees->(node->>'cuvee_id') end c
    from parts cross join context
    where fault is null or private.library_reference_error(element,urls,cuvees)=fault
  )
  select private.library_document_hash(jsonb_build_array(d->>'format',d->>'profile_kind',section,
      private.common_library_identity_text(coalesce(d#>>'{producer,name}',d#>>'{place,name}')),
      private.common_library_identity_text(coalesce(d#>>'{producer,country}',d#>>'{place,country_code}')),
      private.common_library_identity_text(coalesce(d#>>'{producer,region}',d#>>'{place,region}')),
      private.common_library_identity_text(c->>'name'),private.common_library_identity_text(c->>'appellation'),
      c->>'color',c->>'format_constraint_ml',element#>>'{traits,color}',
      element->>'vintage',element->>'format_ml',element->>'from_year',
      element->>'from_vintage',element->>'kind',element->>'dish_key',
      case when section='editions' then element->>'status' end,
      case when section like '%.name_history' then private.common_library_identity_text(element->>'name') end,
      case when section='facts' then element->>'text' end)),c->>'name'
  from targets
$$;

-- No summary is drawn from draft JSON. Conflict information comes from
-- current grants, on the exact product, year, colour and bottle size.
create function private.library_receipts(p_household_id uuid,p_user uuid,p_receipt_id uuid default null)
returns jsonb language sql stable set search_path='' as $$
  with mine as materialized (
    select r.*,row_number() over(partition by r.issue_key order by r.corrected_by is null desc,
      r.revision desc,r.generated_on desc,r.created_at desc,r.id) as seq
    from private.library_deposits r where household_id=p_household_id and user_id=p_user
  ), active as materialized (
    select g.id,g.digest,g.incomplete,g.prepared_at from private.library_effective_grants(p_household_id) g
  ), visible as materialized (
    select distinct a.digest,c.claim_id,c.product_id,c.kind,c.vintage,c.format_ml,c.payload,c.sources
    from active a join private.library_claim_authorizations ca on ca.grant_id=a.id
      join private.library_claims c using(claim_id)
    where a.prepared_at is not null and c.withdrawn_at is null
  ), windows as (
    select distinct claim_id,product_id,vintage,format_ml,payload,sources from visible
    where kind='window' and payload->>'original_claim_type' in ('estimate','explicit_optimum')
      and payload->>'best_start_year' is not null and payload->>'best_end_year' is not null
  ), disputes as (
    select w.product_id,w.vintage,w.format_ml,w.payload->>'color' as color,
      jsonb_agg(jsonb_build_object('payload',w.payload,'sources',w.sources) order by w.claim_id) as opinions,
      array_agg(w.claim_id) as ids
    from windows w group by w.product_id,w.vintage,w.format_ml,w.payload->>'color'
    having count(distinct(w.payload->>'best_start_year',w.payload->>'best_end_year'))>1
      or count(distinct w.payload->>'first_trial_year')>1
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',r.id,'filename',r.filename,'title',r.title,'created_at',r.created_at,'correction_of',r.correction_of,
    'status',case when r.problem is not null then 'invalid'
      when exists(select 1 from active a where a.digest=r.digest and a.prepared_at is null) then 'pending'
      when counts.n=0 then 'private'
      when not exists(select 1 from active a where a.digest=r.digest and not a.incomplete) then 'partial'
      else 'shared' end,
    'issue',case when r.problem is not null then jsonb_build_object(
      'code',r.problem,'subject',r.subject,'aside',r.seq=1 and r.aside and r.corrected_by is null,
      'replaced',r.corrected_by is null and r.seq>1,
      'open',r.corrected_by is null and r.seq=1 and not r.aside) end,
    'shared_count',counts.n,
    'conflicts',coalesce((select jsonb_agg(jsonb_build_object(
      'product',(select min(v.payload->>'name') from visible v where v.product_id=x.product_id and v.kind='product'),
      'product_id',x.product_id,'vintage',x.vintage,'format_ml',x.format_ml,'color',x.color,'opinions',x.opinions))
      from disputes x where exists(select 1 from visible v where v.digest=r.digest and v.claim_id=any(x.ids))), '[]')
  ) order by r.created_at desc,r.id),'[]')
  from mine r cross join lateral (select count(*) as n from visible v where v.digest=r.digest) counts
  where p_receipt_id is null or r.id=p_receipt_id
$$;

create function public.library_deposit_receipts(p_household_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  if not private.is_household_member(p_household_id) then
    raise exception using errcode='42501',message='Household membership required';
  end if;
  return private.library_receipts(p_household_id,auth.uid());
end
$$;

create function public.set_library_deposit_aside(p_household_id uuid,p_receipt_id uuid,p_aside boolean)
returns jsonb language plpgsql security definer set search_path='' as $$
declare k text;
begin
  if not private.is_household_member(p_household_id) then
    raise exception using errcode='42501',message='Household membership required';
  end if;
  select issue_key into k from private.library_deposits where id=p_receipt_id and user_id=auth.uid()
    and household_id=p_household_id and corrected_by is null;
  if k is null or p_aside is null then raise exception using errcode='22023',message='No open deposit issue'; end if;
  update private.library_deposits set aside=p_aside where household_id=p_household_id
    and user_id=auth.uid() and issue_key=k and corrected_by is null;
  return private.library_receipts(p_household_id,auth.uid(),p_receipt_id)->0;
end
$$;

-- One RPC per file. A lost acknowledgement simply returns the same receipt.
-- An archive either has all of its admitted projections or none of them.
create function public.submit_library_attempt(
  p_household_id uuid,p_filename text,p_document jsonb,p_attempt_id uuid,p_correction_of uuid
)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  h text; d jsonb:=p_document; e text; nm text; subj text; k text;
  rev numeric[]; issued date; origins text[]; targets text[];
  prior private.library_deposits%rowtype;
  grant_key uuid; receipt uuid; u uuid:=auth.uid(); previous_aside boolean;
  fn text:=left(coalesce(nullif(btrim(p_filename),''),'document.json'),240);
begin
  if not private.is_household_member(p_household_id) then
    raise exception using errcode='42501',message='Household membership required';
  end if;
  if p_attempt_id is null then raise exception using errcode='22023',message='Missing deposit attempt'; end if;
  e:=private.library_document_error(d);
  -- The browser never sends unreadable bytes. Its durable intent ID is the
  -- only safe retry key. Two unrelated files can have the very same name.
  h:=private.library_document_hash(case when d is null or d='null'::jsonb
    then jsonb_build_array('unreadable',p_attempt_id) else d end);
  perform pg_advisory_xact_lock(hashtextextended(substr(h,1,32)::uuid::text,0));
  -- Order corrections and new issues even when their content hashes differ.
  perform pg_advisory_xact_lock(hashtextextended('receipts:'||p_household_id||':'||u,0));

  if p_correction_of is not null then
    select * into prior from private.library_deposits where id=p_correction_of
      and household_id=p_household_id and user_id=u and problem is not null for update;
    if not found then raise exception using errcode='42501',message='Correction receipt unavailable'; end if;
  end if;
  select id into receipt from private.library_deposits
    where household_id=p_household_id and user_id=u and digest=h;
  if found then
    -- Ordinary retries do not close newer issues. Explicitly selecting an
    -- existing valid draft can resolve an initially unreadable receipt.
    if e is null and prior.id is not null and prior.revision is null and prior.corrected_by is null then
      update private.library_deposits set corrected_by=receipt,aside=false
        where household_id=p_household_id and user_id=u and issue_key=prior.issue_key
          and revision is null and corrected_by is null;
    end if;
    return private.library_receipts(p_household_id,u,receipt)->0;
  end if;
  nm:=case when e is distinct from 'invalid_document'
    then left(coalesce(d#>>'{producer,name}',d#>>'{place,name}',fn),240) else fn end;
  if e is distinct from 'invalid_document' then
    rev:=string_to_array(d->>'dataset_version','.')::numeric[];
    issued:=(d->>'generated_on')::date;
    -- Match at least one source of the producer/place. If the identity
    -- reference itself is broken, retain only hashes of registry URLs.
    select coalesce(array_agg(private.library_document_hash(s->'url')) filter(
      where coalesce(d#>'{producer,source_ids}',d#>'{place,source_ids}') ? (s->>'id')),
      array_agg(private.library_document_hash(s->'url'))) into origins
    from jsonb_array_elements(d->'sources') s;
  end if;
  if e is not null then
    if e in ('missing_source','inconsistent_source','invalid_dates') then
      select target,subject into k,subj from private.library_issue_targets(d,e) limit 1;
      if k is not null and prior.id is not null and prior.revision is null and prior.corrected_by is null then
        -- A previously unreadable chain now has a verifiable subject.
        update private.library_deposits set issue_key=k,revision=rev,generated_on=issued,origin_keys=origins
          where household_id=p_household_id and user_id=u and issue_key=prior.issue_key
            and revision is null and corrected_by is null;
      end if;
    elsif prior.id is not null then
      -- Keep the original subject and evidence if a replacement is itself
      -- unreadable. A delayed attempt must not revive an already closed case.
      k:=prior.issue_key; subj:=prior.subject; nm:=prior.title;
      rev:=prior.revision; issued:=prior.generated_on; origins:=prior.origin_keys;
    end if;
    k:=coalesce(k,h);
    subj:=left(coalesce(subj,nm),240);
    select aside into previous_aside from private.library_deposits where household_id=p_household_id
      and user_id=u and issue_key=k and corrected_by is null order by created_at desc limit 1;
  else
    select array_agg(distinct target) into targets from private.library_issue_targets(d,null);
    insert into private.library_documents(digest,document) values(h,d) on conflict do nothing;
  end if;

  insert into private.library_deposits(membership_id,household_id,user_id,digest,filename,title,problem,subject,issue_key,aside,
      revision,generated_on,origin_keys,covered_targets,correction_of,corrected_by)
    values((select id from public.household_members where household_id=p_household_id and user_id=u),
      p_household_id,u,h,fn,nm,e,subj,k,coalesce(previous_aside,false),rev,issued,origins,targets,
      p_correction_of,case when e='invalid_document' then prior.corrected_by end)
    returning id into receipt;

  if e is null then
    for grant_key in select id from private.library_document_grants
      where digest=h and revoked_at is null and prepared_at is null order by id loop
      perform private.library_project_document(grant_key);
    end loop;
    update private.library_deposits set corrected_by=receipt,aside=false
      where household_id=p_household_id and user_id=u and corrected_by is null
        and (p_correction_of is null or (issue_key=prior.issue_key and prior.corrected_by is null))
        and ((issue_key=any(targets) and origin_keys && origins and revision<=rev and generated_on<=issued)
          or (p_correction_of is not null and revision is null and prior.revision is null));
  elsif rev is not null and e<>'invalid_document' then
    -- The valid revision may have been processed first in the same batch.
    -- Without a later date or version, preserve an incoming issue.
    update private.library_deposits set corrected_by=(
      select id from private.library_deposits
        where household_id=p_household_id and user_id=u and problem is null
          and k=any(covered_targets) and origin_keys && origins
          and revision>=rev and generated_on>=issued and (revision>rev or generated_on>issued)
        order by revision desc,generated_on desc,created_at desc limit 1)
      where id=receipt;
  end if;
  return private.library_receipts(p_household_id,u,receipt)->0;
end
$$;

-- Retain the three-argument PostgREST contract for existing clients.
create function public.deposit_library_document(p_household_id uuid,p_filename text,p_document jsonb)
returns jsonb language sql security invoker set search_path='' as $$
  select public.submit_library_attempt(p_household_id,p_filename,p_document,gen_random_uuid(),null)
$$;

revoke all on function private.library_document_hash(jsonb),private.library_exchange_schema(jsonb),
  private.library_reference_error(jsonb,jsonb,jsonb),private.library_document_error(jsonb),
  private.library_effective_grants(uuid),private.library_admitted_claims(uuid),private.library_verified_sources(jsonb,jsonb,jsonb),
  private.library_add_claim(uuid,text,jsonb,jsonb,uuid,uuid,uuid,uuid,int,int),
  private.library_identity(text,jsonb,uuid),private.library_release(uuid,int),private.library_place(jsonb,text,uuid),
  private.library_release_items(jsonb,text),private.library_traits(jsonb),private.library_project_document(uuid),
  private.allow_library_document(jsonb,uuid,text[],jsonb,text),private.revoke_library_authorization(uuid,text),
  private.withdraw_library_claim(uuid,text),private.library_issue_targets(jsonb,text),private.library_receipts(uuid,uuid,uuid)
  from public,anon,authenticated,powersync_role,service_role;

revoke all on function public.library_deposit_receipts(uuid),public.set_library_deposit_aside(uuid,uuid,boolean),
  public.submit_library_attempt(uuid,text,jsonb,uuid,uuid),
  public.deposit_library_document(uuid,text,jsonb) from public,anon,authenticated,powersync_role,service_role;
grant execute on function public.library_deposit_receipts(uuid),public.set_library_deposit_aside(uuid,uuid,boolean),
  public.submit_library_attempt(uuid,text,jsonb,uuid,uuid),
  public.deposit_library_document(uuid,text,jsonb) to authenticated;

commit;
