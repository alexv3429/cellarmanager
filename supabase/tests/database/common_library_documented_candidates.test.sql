begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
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
create temp table saved_dish_share as select s.* from private.common_library_editorial_shares s
 join private.common_library_cuvee_guidance_imports i on i.revision_id=s.revision_id and i.exchange_id=s.exchange_id
 where i.exchange_id=current_setting('test.candidate_profile')::uuid and i.category='pairing';
update private.common_library_editorial_shares s set content_sha256=repeat('0',64) from saved_dish_share a
 where s.revision_id=a.revision_id and s.exchange_id=a.exchange_id;
set local role authenticated;
select is(jsonb_array_length(public.get_wine_dish_references('fb994500-0000-4000-8000-000000000012')),0,
 'A stale shared revision cannot lend a structured item');
reset role;
update private.common_library_editorial_shares s set content_sha256=a.content_sha256 from saved_dish_share a
 where s.revision_id=a.revision_id and s.exchange_id=a.exchange_id;
set local request.jwt.claim.sub='fb994500-0000-4000-8000-000000000001';
select is((private.common_library_effective_pairing_traits('fb994500-0000-4000-8000-000000000012','{}'::jsonb)->>'body')::numeric,
 4::numeric,'The pairing scorer receives the cuvée structure without a vintage window');
set local role authenticated;
select lives_ok(format('select public.share_owned_editorial_profiles(array[%L::uuid],true)',current_setting('test.candidate_profile')),
 'Reprocessing the same contribution succeeds');
reset role;
select is((select count(*)::integer from public.wine_reference_products where canonical_name='Synthetic Comet'),1,
 'Reprocessing does not duplicate the identity');
select is((select count(*)::integer from private.common_library_cuvee_guidance_imports
 where exchange_id=current_setting('test.candidate_profile')::uuid),2,
 'Reprocessing does not duplicate guidance');
select is((select count(*)::integer from private.common_library_profile_identity_decisions
 where exchange_id=current_setting('test.candidate_profile')::uuid),0,'No curator review is fabricated');
set local request.jwt.claim.sub='fb994500-0000-4000-8000-000000000002';
set local role authenticated;
select throws_ok(format('select public.get_common_library_producer_contribution_status(%L::uuid)',current_setting('test.candidate_profile')),
 '42501',null,'A non-curator cannot inspect private contribution statuses');
reset role;
select is(private.common_library_composite_region('Synthetic Meridian Valley — Subregion','FR'),
  (select id from public.enrichment_places where place_type='region' and country_code='FR'
    and normalized_name=private.normalize_wine_reference_text('Synthetic Meridian Valley')),
  'Composite geography resolves an exact existing region in the stated country');
select is(private.common_library_composite_region('Synthetic Meridian Valley — Subregion','IT'),null::uuid,
  'Composite geography cannot borrow a region from another country');
select is(private.common_library_composite_region('Synthetic Meridian Valle — Subregion','FR'),null::uuid,
  'Composite geography does not use fuzzy matching');
select * from finish();
rollback;
