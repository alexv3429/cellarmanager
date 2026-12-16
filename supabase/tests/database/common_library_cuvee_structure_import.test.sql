begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
insert into auth.users(id,email) values ('fa760000-0000-4000-8000-000000000001','curator@example.test'),
 ('fa760000-0000-4000-8000-000000000002','member@example.test');
insert into public.enrichment_curator_eligibilities(user_id,display_name,profile_scopes,rationale,granted_by)
 values('fa760000-0000-4000-8000-000000000001','Synthetic curator',array['drinking-window'],'Synthetic structure test','test');
insert into public.wine_reference_entities(id,entity_type) values
 ('fa760000-0000-4000-8000-000000000003','producer'),('fa760000-0000-4000-8000-000000000004','product');
insert into public.wine_reference_producers(id,canonical_name) values ('fa760000-0000-4000-8000-000000000003','Synthetic producer');
insert into public.wine_reference_products(id,producer_id,canonical_name)
 values ('fa760000-0000-4000-8000-000000000004','fa760000-0000-4000-8000-000000000003','Synthetic cuvée');
set local request.jwt.claim.sub='fa760000-0000-4000-8000-000000000001';
select set_config('app.structure_document',$profile${"format":"cellarmanager.producer_research","schema_version":"1.1.0",
 "dataset_version":"1.0.0","language":"fr","scope":"producer_independent_of_any_household","status":"draft_for_curator_review",
 "producer":{"id":"synthetic-structure","name":"Synthetic producer","country":"France","region":"Test region"},
 "cuvees":[{"id":"cuvee","name":"Synthetic cuvée","region":"Test region","appellation":"Test appellation","color":"red","source_ids":["source"]}],
 "structure_profiles":[{"cuvee_id":"cuvee","scope":"grape_and_appellation_based_editorial_template_not_vintage_tasting",
 "color":"red","traits_0_to_5":{"body":3,"acidity":4,"tannin":2,"sweetness":0,"alcohol":3,"freshness":4,"savoury":2,"concentration":3.5},
 "aroma_families":["fruits rouges","épices"],"source_ids":["source"],"values_are":"editorial_hypotheses_not_observed_measurements","confidence":"low"}],
 "exact_release_calibrations":[],"sources":[{"id":"source","title":"Synthetic reference","url":"https://example.test/structure"}],
 "import_policy":{"review_required":true,"no_direct_production_publication":true}}$profile$,true);
select set_config('app.exchange',(public.import_drinking_window_profile_exchange(current_setting('app.structure_document')::jsonb)->>'id'),true);
select is(public.preview_common_library_cuvee_structure(current_setting('app.exchange')::uuid,0)->>'status','ready',
 'An unambiguous canonical cuvée structure can be prepared automatically');
select is(public.preview_common_library_cuvee_structure(current_setting('app.exchange')::uuid,0)->>'identity_basis','automatic',
 'An automatic mapping is explicitly distinguished from a reviewed decision');
select is(public.get_reviewed_profile_identity_mappings(current_setting('app.exchange')::uuid)->>'producer_id',null,
 'Automatic preparation does not create a reviewed profile identity');
alter table private.drinking_window_profile_identity_batches disable trigger record_drinking_window_reviewed_release_anchors;
insert into private.drinking_window_profile_identity_batches(exchange_id,document_sha256,plan_sha256,selected_release_keys,
 identity_map,created_by,review_reason,result)
 select id,document_sha256,repeat('a',64),array['cuvee|2022'],
 jsonb_build_object('producer_id','fa760000-0000-4000-8000-000000000003','cuvees',
 jsonb_build_object('cuvee','fa760000-0000-4000-8000-000000000004')),
 'fa760000-0000-4000-8000-000000000001','Synthetic producer and cuvée identities confirmed for this test.','{}'::jsonb
 from private.drinking_window_profile_exchanges where id=current_setting('app.exchange')::uuid;
alter table private.drinking_window_profile_identity_batches enable trigger record_drinking_window_reviewed_release_anchors;
select is(public.preview_common_library_cuvee_structure(current_setting('app.exchange')::uuid,0)->>'status','ready',
 'A confirmed, explicitly modelled cuvée structure can be prepared');
select throws_ok($test$ select public.stage_common_library_cuvee_structure(current_setting('app.exchange')::uuid,0,repeat('0',64)) $test$,
 '40001','The profile or its identity changed; review the preview again','A stale preview is rejected');
set local role authenticated;
select set_config('app.structure',(public.stage_common_library_cuvee_structure(current_setting('app.exchange')::uuid,0,
 public.preview_common_library_cuvee_structure(current_setting('app.exchange')::uuid,0)->>'preview_sha256')->>'revision_id'),true);
select is(public.preview_common_library_cuvee_structure(current_setting('app.exchange')::uuid,0)->>'status','already_staged',
 'The identical structure is not duplicated on retry');
select is(public.get_common_library_fact_source_leads(current_setting('app.structure')::uuid)#>>'{items,0,url}',
 'https://example.test/structure','Unreviewed source leads remain attached to the contribution');
set local request.jwt.claim.sub='fa760000-0000-4000-8000-000000000002';
select throws_ok($test$ select public.preview_common_library_cuvee_structure(current_setting('app.exchange')::uuid,0) $test$,
 '42501','An active curator grant for this profile type is required','An ordinary user cannot inspect the import');
reset role;
select is((select concentration from public.common_library_structure_details where revision_id=current_setting('app.structure')::uuid),
 3.5::numeric,'Concentration is stored as a queryable numeric dimension');
select is((select array_agg(aroma_name order by position) from public.common_library_structure_aromas where revision_id=current_setting('app.structure')::uuid),
 array['fruits rouges','épices'],'Aromas remain ordered, typed and queryable');
select is((select model_confidence from public.common_library_structure_details where revision_id=current_setting('app.structure')::uuid),
 'low','The original qualitative confidence is retained');
select is((select review_status from public.common_library_fact_revisions where id=current_setting('app.structure')::uuid),'draft',
 'An imported hypothesis is not approved or published');
select is((select count(*) from public.common_library_fact_evidence where revision_id=current_setting('app.structure')::uuid),0::bigint,
 'The source pointer is not silently treated as checked evidence');
set local request.jwt.claim.sub='fa760000-0000-4000-8000-000000000001';
select set_config('app.next',(public.import_drinking_window_profile_exchange(jsonb_set(
 current_setting('app.structure_document')::jsonb,'{dataset_version}','"1.0.1"'::jsonb))->>'id'),true);
select is(public.preview_common_library_cuvee_structure(current_setting('app.next')::uuid,0)->>'status','already_present',
 'A later identical contribution reuses the same fact');
select set_config('app.changed',(public.import_drinking_window_profile_exchange(jsonb_set(jsonb_set(
 current_setting('app.structure_document')::jsonb,'{dataset_version}','"1.0.2"'::jsonb),
 '{structure_profiles,0,traits_0_to_5,body}','4'::jsonb))->>'id'),true);
select is(public.preview_common_library_cuvee_structure(current_setting('app.changed')::uuid,0)->>'status','conflict',
 'Different structure values do not overwrite existing information');
select set_config('app.unsupported',(public.import_drinking_window_profile_exchange(jsonb_set(jsonb_set(
 current_setting('app.structure_document')::jsonb,'{dataset_version}','"1.0.3"'::jsonb),
 '{structure_profiles,0,scope}','"specific_vintage"'::jsonb))->>'id'),true);
select is(public.preview_common_library_cuvee_structure(current_setting('app.unsupported')::uuid,0)->>'status','unsupported',
 'Vintage-specific structures are not misrepresented as general cuvée hypotheses');
select is((select count(*) from public.wine_reference_releases where product_id='fa760000-0000-4000-8000-000000000004'),0::bigint,
 'No vintage is fabricated');
select * from finish();
rollback;
