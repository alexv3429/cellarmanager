begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
\ir ../fixtures/synthetic_model_support.inc
insert into auth.users(id,email) values ('fb994500-0000-4000-8000-000000000001','candidate-curator@example.test'),
 ('fb994500-0000-4000-8000-000000000002','candidate-member@example.test');
insert into public.enrichment_curator_eligibilities(user_id,display_name,profile_scopes,rationale,granted_by)
 values('fb994500-0000-4000-8000-000000000001','Synthetic curator',array['drinking-window'],'Synthetic candidate test.','database-test');
set local request.jwt.claim.sub='fb994500-0000-4000-8000-000000000001';
set local role authenticated;
select set_config('test.candidate_profile',(public.import_drinking_window_profile_exchange($json$
 {"format":"cellarmanager.producer_research","schema_version":"1.1.0","dataset_version":"1.0.0",
 "scope":"producer_independent_of_any_household","status":"draft_for_curator_review","language":"fr",
 "import_policy":{"no_direct_production_publication":true,"review_required":true},
 "producer":{"name":"Domaine Synthetic Meridian","country":"France","region":"Synthetic Meridian Valley"},
 "cuvees":[
  {"id":"supported","name":"Synthetic Comet","region":"Synthetic Meridian Valley","appellation":"Synthetic Meridian Cru",
   "color":"red","identity_status":"research_candidate_not_reviewed","source_ids":["source"]},
  {"id":"no-vintage","name":"Synthetic Aurora","region":"Synthetic Meridian Valley","appellation":"Synthetic Meridian Cru",
   "color":"red","identity_status":"research_candidate_not_reviewed","source_ids":["source"]},
  {"id":"unsupported","name":"Synthetic Nova","region":"Synthetic Meridian Valley","appellation":"Synthetic Meridian Cru",
   "color":"red","identity_status":"research_candidate_not_reviewed","source_ids":["missing"]},
  {"id":"bad-source","name":"Synthetic Nebula","region":"Synthetic Meridian Valley","appellation":"Synthetic Meridian Cru",
   "color":"red","identity_status":"research_candidate_not_reviewed","source_ids":["bad"]},
  {"id":"decorated","name":"Synthetic Eclipse","region":"Synthetic Meridian Valley","appellation":"Synthetic Meridian Cru",
   "color":"red","identity_status":"source_supported_candidate_documented","source_ids":["bad"]},
  {"id":"conflict","name":"Synthetic Star","region":"Synthetic Meridian Valley","appellation":"Synthetic Meridian Cru",
   "color":"red","identity_status":"research_candidate_conflict","source_ids":["source"]}],
 "exact_release_calibrations":[{"cuvee_id":"supported","vintage":2022,"format_ml":750,
   "release_existence":{"status":"confirmed_by_named_vintage_source","source_ids":["source"]},
   "proposal":{"first_trial_year":2025,"best_start_year":2028,"best_end_year":2035,
     "date_origin":"curator_model_estimate_not_source_fact","rationale":"Synthetic window based on documented contextual evidence.",
     "supporting_source_ids":["source"],"supporting_source_urls":["https://example.test/meridian"]}}],
 "structure_profiles":[{"cuvee_id":"supported","scope":"style_de_cuvee_non_millesime_specifique",
   "values_are":"Estimations éditoriales non mesurées", "confidence":"medium", "color":"red",
   "traits_0_to_5":{"body":4,"acidity":3,"tannin":3,"sweetness":0,"alcohol":3,"freshness":3,"savoury":2,"concentration":3},
   "aroma_families":[],"source_ids":["source"]}],
 "pairing_profiles":[{"cuvee_id":"supported","scope":"style_de_cuvee","confidence":"low",
   "hypothesis_basis":"structural_inference_not_directly_tasted","source_ids":["source"],
   "service":{"temperature_c":[12,14],"young_aeration_minutes":[10,20]},
   "pairings":[{"dish_key":"poisson_grille","strength":"possible","rationale":"A synthetic combination.","source_ids":["source"]}]}],
 "sources":[{"id":"source","title":"Synthetic documentary source","url":"https://example.test/meridian"},
   {"id":"bad","title":"Unsupported source","url":"http://example.test/insecure"}]}
 $json$::jsonb)->>'id'),true);
select lives_ok(format('select public.share_owned_editorial_profiles(array[%L::uuid],true)',current_setting('test.candidate_profile')),
 'An authorized sourced profile is processed without an inventory or LWIN');
select is((select value->>'status' from jsonb_array_elements(public.get_common_library_producer_contribution_status(
 current_setting('test.candidate_profile')::uuid)->'cuvees') where value->>'id'='supported'),'integrated',
 'The contribution reader reports an integrated identity');
select ok((select value->>'reason' is not null from jsonb_array_elements(public.get_common_library_producer_contribution_status(
 current_setting('test.candidate_profile')::uuid)->'cuvees') where value->>'id'='unsupported'),
 'The contribution reader explains why an unintegrated identity needs review');
select is((select value->>'status' from jsonb_array_elements(public.get_common_library_producer_contribution_status(
 current_setting('test.candidate_profile')::uuid)->'windows') limit 1),'shared_estimate',
 'A documented window is identified as a shared estimate, not a published reference');
reset role;
select is((select count(*)::integer from private.common_library_profile_canonical_intake
 where exchange_id=current_setting('test.candidate_profile')::uuid and identity_kind='product'),2,
 'Only documented, non-conflicting candidates are integrated');
select is((select count(*)::integer from public.wine_reference_products where canonical_name='Synthetic Comet'),1,
 'The cuvée gets one canonical identity');
select is((select count(*)::integer from public.wine_reference_products where canonical_name in ('Synthetic Nova','Synthetic Nebula','Synthetic Star','Synthetic Eclipse')),0,
 'Unknown sources and conflicts do not create identities');
select is((select count(*)::integer from public.wine_reference_releases r join public.wine_reference_products p on p.id=r.product_id
 where p.canonical_name='Synthetic Aurora'),0,'A documented cuvée does not invent vintages');
select is((select count(*)::integer from public.wine_reference_releases r join public.wine_reference_products p on p.id=r.product_id
 where p.canonical_name='Synthetic Comet' and r.vintage_year=2022),1,'A sourced vintage is integrated once');
select is((select count(*)::integer from private.common_library_cuvee_guidance_imports
 where exchange_id=current_setting('test.candidate_profile')::uuid),2,
 'Serving and pairing guidance use the existing typed fact model');
select is((select count(*)::integer from private.common_library_cuvee_guidance_imports i
 join private.common_library_editorial_shares s on s.exchange_id=i.exchange_id and s.revision_id=i.revision_id
 where i.exchange_id=current_setting('test.candidate_profile')::uuid),2,
 'Both guidance facts retain their authorized editorial provenance');
insert into public.households(id,name) values('fb994500-0000-4000-8000-000000000011','Synthetic cellar');
insert into public.household_members(household_id,user_id,role)
 values('fb994500-0000-4000-8000-000000000011','fb994500-0000-4000-8000-000000000001','owner'),
 ('fb994500-0000-4000-8000-000000000011','fb994500-0000-4000-8000-000000000002','member');
insert into public.wines(id,household_id,producer,cuvee,vintage,color,area,appellation,format_ml,wine_reference_type,wine_reference_id)
 select 'fb994500-0000-4000-8000-000000000012','fb994500-0000-4000-8000-000000000011',
  'Domaine Synthetic Meridian','Synthetic Comet',2021,'red','Synthetic Meridian Valley','Synthetic Meridian Cru',750,
  'product',canonical_id from private.common_library_profile_canonical_intake
 where exchange_id=current_setting('test.candidate_profile')::uuid and identity_kind='product' and profile_key='supported';
select is(private.common_library_editorial_guidance_uncached('fb994500-0000-4000-8000-000000000012','service')#>>'{0,scope}',
 'product','The wine receives cuvée-specific service without needing a vintage window');
select is(private.common_library_editorial_guidance_uncached('fb994500-0000-4000-8000-000000000012','pairing')#>>'{0,status}',
 'editorial_estimate','Cuvée pairing advice remains labelled as an editorial estimate');
set local request.jwt.claim.sub='fb994500-0000-4000-8000-000000000002'; set local role authenticated;
select is((select count(*) from jsonb_array_elements(public.get_wine_dish_references('fb994500-0000-4000-8000-000000000012')) x
 where x->>'polarity'='positive' and x->'source_names' @> '[{"language":"fr","text":"poisson grille"}]'::jsonb),1::bigint,
 'An ordinary member can recover the exact structured shared item without reupload');
select ok((select bool_and(evidence#>>'{0,sources,0,url}' is null)
 from jsonb_to_recordset(public.get_wine_dish_references('fb994500-0000-4000-8000-000000000012')) x(evidence jsonb)),
 'Owned editorial attribution does not disclose unverified source URLs');
reset role;

create function pg_temp.dish_doc() returns jsonb language sql immutable as $$select $doc$
{"format":"cellarmanager.producer_research","schema_version":"1.2.0","dataset_version":"1.0.1","generated_on":"2025-01-02","language":"en","status":"draft_for_curator_review","scope":"producer_independent_of_any_household",
 "producer":{"id":"maker","name":"Synthetic Hill Estate","aliases":[],"country":"France","region":"Synthetic Valley","source_ids":["root"]},
 "cuvees":[{"id":"label","name":"Synthetic Terrace","appellation":"Synthetic Valley","region":"Synthetic Valley","color":"white","identity_status":"research_candidate_not_reviewed","source_ids":["root"],"aliases":[],"name_history":[],"vintage_existence_policy":"never_infer_from_vintage_effect_or_name_history"}],
 "vintage_effects":[],"exact_release_calibrations":[],
 "pairing_profiles":[{"cuvee_id":"label","scope":"general_cuvee_not_release","status":"proposed","source_ids":["root"],"hypothesis_basis":"structural_inference_not_directly_tasted","confidence":"medium","service":{},"cautions":[],"pairings":[
  {"dish_key":"roasted_celeriac","strength":"strong","rationale":"The roasted surface complements the finish.","source_ids":["one"],"evidence_basis":"structural_inference_not_directly_tasted"},
  {"dish_key":"glazed_turnip","strength":"avoid","rationale":"The glaze obscures the wine.","source_ids":["one"],"evidence_basis":"structural_inference_not_directly_tasted"},
  {"dish_key":"steamed_squash","strength":"possible","rationale":"The texture is delicate.","source_ids":["two"],"evidence_basis":"structural_inference_not_directly_tasted"}]}],
 "sources":[
  {"id":"root","title":"Registry","url":"https://example.invalid/synthetic-dish/root","type":"producer","checked_on":"2025-01-01","reuse":{"status":"rights_not_reviewed","store_raw_content":false,"pointer_candidate_only":true,"normalized_claim_publication":"requires_curator_and_rights_review"}},
  {"id":"one","title":"First opinion","url":"https://example.invalid/synthetic-dish/one","type":"editorial","checked_on":"2025-01-01","reuse":{"status":"rights_not_reviewed","store_raw_content":false,"pointer_candidate_only":true,"normalized_claim_publication":"requires_curator_and_rights_review"}},
  {"id":"two","title":"Second opinion","url":"https://example.invalid/synthetic-dish/two","type":"editorial","checked_on":"2025-01-01","reuse":{"status":"rights_not_reviewed","store_raw_content":false,"pointer_candidate_only":true,"normalized_claim_publication":"requires_curator_and_rights_review"}}],
 "import_policy":{"canonical_source_of_truth":"cellarmanager_postgresql","review_required":true,"no_direct_household_inventory_write":true,"no_direct_production_publication":true,"release_existence":"never_generate_releases_by_cartesian_product_of_cuvees_and_vintages","unknown_dates":"omit_dates_entirely_rather_than_synthesize_when_uncorroborated"}}
$doc$::jsonb$$;
grant execute on function pg_temp.dish_doc() to authenticated;
create function pg_temp.new_document(seq integer) returns jsonb language sql immutable as $$
 select jsonb_set(jsonb_set(jsonb_set(pg_temp.dish_doc(),'{language}','"fr"'),
  '{pairing_profiles,0,pairings,0,dish_key}','"poisson_grille"'),'{generated_on}',to_jsonb('2025-01-0'||seq::text))
$$;
set local request.jwt.claim.sub='fb994500-0000-4000-8000-000000000001';
set local role authenticated;
select is(public.deposit_library_document('fb994500-0000-4000-8000-000000000011','first.json',pg_temp.new_document(1))->>'status','private','First independent document is deposited');
select is(public.deposit_library_document('fb994500-0000-4000-8000-000000000011','second.json',pg_temp.new_document(2))->>'status','private','Second independent document is deposited');
reset role;
select private.allow_library_document(pg_temp.new_document(1),'fb994500-0000-4000-8000-000000000011',array['identity','fact'],
 '{"root":"https://example.invalid/synthetic-dish/root","one":"https://example.invalid/synthetic-dish/one"}'::jsonb,'Synthetic independent permission');
select private.allow_library_document(pg_temp.new_document(2),'fb994500-0000-4000-8000-000000000011',array['identity','fact'],
 '{"root":"https://example.invalid/synthetic-dish/root","one":"https://example.invalid/synthetic-dish/one"}'::jsonb,'Synthetic independent permission');
select is((select count(distinct dish_id) from private.current_dish_items('fb994500-0000-4000-8000-000000000011')
 where raw_key='poisson_grille'),3::bigint,'Three independent existing contributions have separate identities before review');
set local role service_role;
select is(public.import_reviewed_dish_reference($json$
 {"format":"cellarmanager.dish_reference","schema_version":1,"reference":"synthetic-flow","version":1,"entries":[
  {"key":"prepared-fish","names":{"fr":"Préparation de poisson","en":"Prepared fish"},
   "reviewed_by":"a1111111-1111-4111-8111-111111111111","review_basis":"Reviewed specific preparation","rights_basis":"Shared display and reuse authorized",
   "aliases":[{"language":"fr","text":"poisson grille","reviewed_by":"a1111111-1111-4111-8111-111111111111",
    "review_basis":"Verified preparation equivalence","rights_basis":"Shared display and reuse authorized"}]}]}
 $json$::jsonb)->>'status','imported','A reviewed structured reference is imported by the authorized operator');
reset role;
select is((select count(distinct dish_id) from private.current_dish_items('fb994500-0000-4000-8000-000000000011')
 where raw_key='poisson_grille'),1::bigint,'Both current documents and the authorized historical contribution converge without resubmission');
select is((select count(distinct source_ref) from private.current_dish_items('fb994500-0000-4000-8000-000000000011')
 where raw_key='poisson_grille'),3::bigint,'All three independent evidence origins remain individually attributed');
select is((select count(distinct source_kind) from private.current_dish_items('fb994500-0000-4000-8000-000000000011')
 where raw_key='poisson_grille'),2::bigint,'Current documentary and historical editorial evidence remain distinct');
set local request.jwt.claim.sub='fb994500-0000-4000-8000-000000000002';
set local role authenticated;
select is((select count(*) from jsonb_array_elements(public.get_pairing_dish_references('fb994500-0000-4000-8000-000000000011')) x
 where x->'source_names' @> '[{"language":"fr","text":"poisson grille"}]'::jsonb),1::bigint,
 'The actual discovery response displays one reviewed preparation');
reset role;
-- Exercise stale profile IDs through the public recommendation RPC, not just
-- the internal resolver. The synthetic preparation remains independently
-- authorized after its temporary scoring association is withdrawn.
insert into public.cellars(id,household_id,name) values('fb994500-0000-4000-8000-000000000030','fb994500-0000-4000-8000-000000000011','Synthetic reference cellar');
insert into public.locations(id,household_id,cellar_id,code,storage_purpose) values
 ('fb994500-0000-4000-8000-000000000031','fb994500-0000-4000-8000-000000000011','fb994500-0000-4000-8000-000000000030','A1','mixed');
insert into public.holdings(household_id,wine_id,location_id,quantity) values
 ('fb994500-0000-4000-8000-000000000011','fb994500-0000-4000-8000-000000000012','fb994500-0000-4000-8000-000000000031',1);
select set_config('test.flow_manifest',(select manifest::text from private.dish_reference_import_versions where reference='synthetic-flow' and version=1),true);
select set_config('test.flow_identity',(select dish_id::text from private.dish_reference_import_keys where reference='synthetic-flow' and key='prepared-fish'),true);
select set_config('test.flow_profile_id',private.enrichment_seed_uuid('dish-profile:synthetic-future-profile')::text,true);
set local role service_role;
select is(public.import_reviewed_dish_reference(jsonb_set(jsonb_set(current_setting('test.flow_manifest')::jsonb,'{version}','2'),
 '{entries,0,profile_key}','"synthetic-future-profile"'))->>'status','imported','A reviewed profile assertion is activated');
select is(public.import_reviewed_dish_reference(jsonb_set(jsonb_set(jsonb_set(current_setting('test.flow_manifest')::jsonb,
 '{reference}','"synthetic-flow-base"'),'{entries,0,identity_ref}','"synthetic-flow/prepared-fish"'),'{version}','1'))->>'status','imported',
 'An independent reference keeps the preparation and alias without asserting the profile');
reset role;
set local request.jwt.claim.sub='fb994500-0000-4000-8000-000000000002'; set local role authenticated;
select is((select count(*) from jsonb_array_elements(public.get_pairing_dish_references('fb994500-0000-4000-8000-000000000011')) x
 where x->>'id'=current_setting('test.flow_identity') and x->'redirect_ids' @> jsonb_build_array(current_setting('test.flow_profile_id'))),1::bigint,
 'Discovery exposes the previous profile ID only while its reviewed link is current');
select is(public.get_dish_editorial_suggestions('fb994500-0000-4000-8000-000000000011',
 current_setting('test.flow_profile_id')::uuid,null,null,null,3)#>>'{suggestions,0,wine_id}',
 'fb994500-0000-4000-8000-000000000012','A previously exposed profile ID resolves through the public recommendation RPC while linked');
reset role;
set local role service_role;
select is(public.import_reviewed_dish_reference(jsonb_set(jsonb_set(current_setting('test.flow_manifest')::jsonb,
 '{version}','3'),'{entries}','[]'))->>'status','imported','The profile-link source is withdrawn');
reset role;
set local role authenticated;
select ok(not exists(select 1 from jsonb_array_elements(public.get_pairing_dish_references('fb994500-0000-4000-8000-000000000011')) x
 where x->'redirect_ids' @> jsonb_build_array(current_setting('test.flow_profile_id'))),
 'Withdrawing the last link removes the stale profile redirect from discovery');
select throws_ok($$select public.get_dish_editorial_suggestions('fb994500-0000-4000-8000-000000000011',
 current_setting('test.flow_profile_id')::uuid,null,null,null,3)$$,
 '22023','Unknown pairing preparation','After withdrawal the old profile ID no longer borrows documentary evidence');
select is(public.get_dish_editorial_suggestions('fb994500-0000-4000-8000-000000000011',current_setting('test.flow_identity')::uuid,
 null,null,null,3)#>>'{suggestions,0,wine_id}','fb994500-0000-4000-8000-000000000012',
 'The independently authorized preparation remains usable through its original identity');
reset role;
select * from finish();
rollback;
