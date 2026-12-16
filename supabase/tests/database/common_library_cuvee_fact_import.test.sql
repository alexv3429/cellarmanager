begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
insert into auth.users(id,email) values ('fa790000-0000-4000-8000-000000000001','curator-cuvee@example.test'),
 ('fa790000-0000-4000-8000-000000000002','member-cuvee@example.test');
insert into public.enrichment_curator_eligibilities(user_id,display_name,profile_scopes,rationale,granted_by)
 values('fa790000-0000-4000-8000-000000000001','Synthetic curator',array['drinking-window'],
 'Exercise cuvée contributions without publication.','database-test');
insert into public.wine_reference_entities(id,entity_type) values
 ('fa790000-0000-4000-8000-000000000003','producer'),('fa790000-0000-4000-8000-000000000004','product');
insert into public.wine_reference_producers(id,canonical_name) values('fa790000-0000-4000-8000-000000000003','Synthetic producer');
insert into public.wine_reference_products(id,producer_id,canonical_name)
 values('fa790000-0000-4000-8000-000000000004','fa790000-0000-4000-8000-000000000003','Synthetic cuvée');
set local request.jwt.claim.sub='fa790000-0000-4000-8000-000000000001';
select set_config('app.cuvee_document',$profile${"format":"cellarmanager.producer_research","schema_version":"1.1.0",
 "dataset_version":"1.0.0","language":"fr","scope":"producer_independent_of_any_household","status":"draft_for_curator_review",
 "producer":{"id":"synthetic-cuvee","name":"Synthetic producer","country":"France","region":"Test region"},
 "cuvees":[{"id":"cuvee","name":"Synthetic cuvée","region":"Test region","appellation":"Test appellation","color":"red",
 "grape":"Gamay","site_description":"Synthetic terroir description.","style_summary":"Synthetic cuvée style.","source_ids":["source"]},
 {"id":"blend","name":"Synthetic blend","region":"Test region","appellation":"Test appellation","color":"red",
 "grape":"Grenache, Syrah","source_ids":["source"]}],"exact_release_calibrations":[],
 "sources":[{"id":"source","title":"Synthetic reference","url":"https://example.test/cuvee"}],
 "import_policy":{"review_required":true,"no_direct_production_publication":true}}$profile$,true);
select set_config('app.cuvee_exchange',(public.import_drinking_window_profile_exchange(current_setting('app.cuvee_document')::jsonb)->>'id'),true);
select is(public.preview_common_library_cuvee_fact(current_setting('app.cuvee_exchange')::uuid,'cuvee','grape')->>'status',
 'ready','An unambiguous canonical cuvée can be prepared without an individual decision');
select is(public.preview_common_library_cuvee_fact(current_setting('app.cuvee_exchange')::uuid,'cuvee','grape')->>'identity_basis',
 'automatic','A proposed automatic cuvée identity is not presented as reviewed');
select is(public.get_reviewed_profile_identity_mappings(current_setting('app.cuvee_exchange')::uuid)->>'producer_id',
 null,'Preparing an automatic suggestion does not create a reviewed identity');
-- Identity confirmation is exercised by the existing batch integration suite;
-- this fixture directly inserts only the reviewed mapping required here.
alter table private.drinking_window_profile_identity_batches disable trigger record_drinking_window_reviewed_release_anchors;
insert into private.drinking_window_profile_identity_batches(exchange_id,document_sha256,plan_sha256,selected_release_keys,
 identity_map,created_by,review_reason,result)
 select id,document_sha256,repeat('a',64),array['cuvee|2022','blend|2022'],
 jsonb_build_object('producer_id','fa790000-0000-4000-8000-000000000003','cuvees',
 jsonb_build_object('cuvee','fa790000-0000-4000-8000-000000000004','blend','fa790000-0000-4000-8000-000000000004')),
 'fa790000-0000-4000-8000-000000000001','Synthetic cuvée identities were confirmed for this test.','{}'::jsonb
 from private.drinking_window_profile_exchanges where id=current_setting('app.cuvee_exchange')::uuid;
alter table private.drinking_window_profile_identity_batches enable trigger record_drinking_window_reviewed_release_anchors;
select is(public.preview_common_library_cuvee_fact(current_setting('app.cuvee_exchange')::uuid,'cuvee','grape')->>'status',
 'ready','A confirmed cuvée and one grape may be prepared');
select is(public.preview_common_library_cuvee_fact(current_setting('app.cuvee_exchange')::uuid,'blend','grape')->>'status',
 'unsupported','A free-text blend is retained without treating it as one grape');
select set_config('app.cuvee_preview',public.preview_common_library_cuvee_fact(current_setting('app.cuvee_exchange')::uuid,'cuvee','grape')::text,true);
select throws_ok($test$ select public.stage_common_library_cuvee_fact(current_setting('app.cuvee_exchange')::uuid,'cuvee','grape',repeat('0',64)) $test$,
 '40001','The profile or its identity changed; review the preview again','A stale preview cannot stage a grape');
set local role authenticated;
select set_config('app.grape_fact',(public.stage_common_library_cuvee_fact(current_setting('app.cuvee_exchange')::uuid,'cuvee','grape',
 current_setting('app.cuvee_preview')::jsonb->>'preview_sha256')->>'revision_id'),true);
select is(public.preview_common_library_cuvee_fact(current_setting('app.cuvee_exchange')::uuid,'cuvee','grape')->>'status',
 'already_staged','The same contribution is not duplicated on retry');
select is(public.get_common_library_fact_source_leads(current_setting('app.grape_fact')::uuid)#>>'{items,0,url}',
 'https://example.test/cuvee','Original cuvée source pointers remain available as unreviewed leads');
select set_config('app.site_fact',(public.stage_common_library_cuvee_fact(current_setting('app.cuvee_exchange')::uuid,'cuvee','site_description',
 public.preview_common_library_cuvee_fact(current_setting('app.cuvee_exchange')::uuid,'cuvee','site_description')->>'preview_sha256')->>'revision_id'),true);
select set_config('app.style_fact',(public.stage_common_library_cuvee_fact(current_setting('app.cuvee_exchange')::uuid,'cuvee','style_summary',
 public.preview_common_library_cuvee_fact(current_setting('app.cuvee_exchange')::uuid,'cuvee','style_summary')->>'preview_sha256')->>'revision_id'),true);
set local request.jwt.claim.sub='fa790000-0000-4000-8000-000000000002';
select throws_ok($test$ select public.preview_common_library_cuvee_fact(current_setting('app.cuvee_exchange')::uuid,'cuvee','grape') $test$,
 '42501','An active curator grant for this profile type is required','Ordinary users cannot inspect private cuvée imports');
reset role;
select is((select grape_name from public.common_library_grape_facts where revision_id=current_setting('app.grape_fact')::uuid),
 'Gamay','A single grape is queryable in its typed SQL relation');
select is((select terroir_text from public.common_library_narrative_facts where revision_id=current_setting('app.site_fact')::uuid),
 'Synthetic terroir description.','Cuvée site information is stored as typed terroir');
select is((select style_text from public.common_library_narrative_facts where revision_id=current_setting('app.style_fact')::uuid),
 'Synthetic cuvée style.','The cuvée style is stored as typed narrative');
select is((select review_status from public.common_library_fact_revisions where id=current_setting('app.grape_fact')::uuid),
 'draft','The staged grape remains unpublished and unreviewed');
select is((select wine_color from public.common_library_fact_revisions where id=current_setting('app.grape_fact')::uuid),
 'red','The fact retains the cuvée color');
select is((select count(*) from public.common_library_fact_evidence where revision_id=current_setting('app.grape_fact')::uuid),
 0::bigint,'An imported pointer is not silently treated as checked evidence');
set local request.jwt.claim.sub='fa790000-0000-4000-8000-000000000001';
select set_config('app.cuvee_next',(public.import_drinking_window_profile_exchange(jsonb_set(
 current_setting('app.cuvee_document')::jsonb,'{dataset_version}','"1.0.1"'::jsonb))->>'id'),true);
select is(public.preview_common_library_cuvee_fact(current_setting('app.cuvee_next')::uuid,'cuvee','grape')->>'status',
 'already_present','A new exchange reuses the confirmed identity and existing fact');
select set_config('app.cuvee_changed',(public.import_drinking_window_profile_exchange(jsonb_set(jsonb_set(
 current_setting('app.cuvee_document')::jsonb,'{dataset_version}','"1.0.2"'::jsonb),
 '{cuvees,0,style_summary}','"Different synthetic style."'::jsonb))->>'id'),true);
select is(public.preview_common_library_cuvee_fact(current_setting('app.cuvee_changed')::uuid,'cuvee','style_summary')->>'status',
 'conflict','Changed cuvée style does not overwrite existing information');
select set_config('app.cuvee_bad_source',(public.import_drinking_window_profile_exchange(jsonb_set(jsonb_set(
 current_setting('app.cuvee_document')::jsonb,'{dataset_version}','"1.0.3"'::jsonb),
 '{cuvees,0,source_ids}','["absent"]'::jsonb))->>'id'),true);
select is(public.preview_common_library_cuvee_fact(current_setting('app.cuvee_bad_source')::uuid,'cuvee','grape')->>'status',
 'invalid_sources','A source absent from the contribution cannot support an import');
select is((select count(*) from public.wine_reference_releases where product_id='fa790000-0000-4000-8000-000000000004'),
 0::bigint,'Importing general cuvée facts never creates or guesses vintages');
select * from finish();
rollback;
