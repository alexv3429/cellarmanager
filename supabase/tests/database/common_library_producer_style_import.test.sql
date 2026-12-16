begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
insert into auth.users(id,email) values ('fa760000-0000-4000-8000-000000000001','curator-style@example.test'),
 ('fa760000-0000-4000-8000-000000000002','member-style@example.test');
insert into public.enrichment_curator_eligibilities(user_id,display_name,profile_scopes,rationale,granted_by)
 values('fa760000-0000-4000-8000-000000000001','Synthetic curator',array['drinking-window'],
 'Exercise producer import without publication.','database-test');
insert into public.wine_reference_entities(id,entity_type) values('fa760000-0000-4000-8000-000000000003','producer');
insert into public.wine_reference_producers(id,canonical_name) values('fa760000-0000-4000-8000-000000000003','Synthetic producer');
set local request.jwt.claim.sub='fa760000-0000-4000-8000-000000000001';
select set_config('app.style_document',$profile${"format":"cellarmanager.producer_research","schema_version":"1.1.0",
 "dataset_version":"1.0.0","scope":"producer_independent_of_any_household","status":"draft_for_curator_review",
 "producer":{"id":"synthetic-style","name":"Synthetic producer","country":"France","region":"Test region",
 "general_style":"A synthetic researched style.","source_ids":["style-source"]},"cuvees":[],
 "sources":[{"id":"style-source","title":"Synthetic reference","url":"https://example.test/style"}],
 "exact_release_calibrations":[],"import_policy":{"review_required":true,"no_direct_production_publication":true}}$profile$,true);
select set_config('app.style_exchange',(public.import_drinking_window_profile_exchange(current_setting('app.style_document')::jsonb)->>'id'),true);
select is(public.preview_common_library_producer_style(current_setting('app.style_exchange')::uuid,'fr')->>'status',
 'ready','A unique existing producer can be used without creating a reviewed identity decision');
select is((select count(*) from private.common_library_profile_identity_decisions where exchange_id=current_setting('app.style_exchange')::uuid),
 0::bigint,'Automatic reuse does not manufacture an identity review');
-- Insert a synthetic confirmed mapping directly. Identity confirmation itself is
-- exercised separately by the profile identity batch integration tests.
alter table private.drinking_window_profile_identity_batches disable trigger record_drinking_window_reviewed_release_anchors;
insert into private.drinking_window_profile_identity_batches(exchange_id,document_sha256,plan_sha256,selected_release_keys,
 identity_map,created_by,review_reason,result)
 select id,document_sha256,repeat('a',64),array['synthetic|2022'],
 jsonb_build_object('producer_id','fa760000-0000-4000-8000-000000000003'),
 'fa760000-0000-4000-8000-000000000001','Synthetic identity has been confirmed for this test.','{}'::jsonb
 from private.drinking_window_profile_exchanges where id=current_setting('app.style_exchange')::uuid;
alter table private.drinking_window_profile_identity_batches enable trigger record_drinking_window_reviewed_release_anchors;
select is(public.preview_common_library_producer_style(current_setting('app.style_exchange')::uuid,'fr')->>'status',
 'ready','A confirmed producer and identifiable sources permit preparation');
select set_config('app.style_preview',public.preview_common_library_producer_style(current_setting('app.style_exchange')::uuid,'fr')->>'preview_sha256',true);
select throws_ok($test$ select public.stage_common_library_producer_style(current_setting('app.style_exchange')::uuid,'fr',repeat('0',64)) $test$,
 '40001','The profile or its identity changed; review the preview again','An outdated preview cannot stage a fact');
set local role authenticated;
select set_config('app.style_revision',(public.stage_common_library_producer_style(current_setting('app.style_exchange')::uuid,'fr',
 current_setting('app.style_preview'))->>'revision_id'),true);
select is(public.preview_common_library_producer_style(current_setting('app.style_exchange')::uuid,'fr')->>'status',
 'already_staged','A repeated import reports the existing prepared contribution');
select throws_ok($test$ select public.stage_common_library_producer_style(current_setting('app.style_exchange')::uuid,'fr',
 current_setting('app.style_preview')) $test$,'40001','The profile or its identity changed; review the preview again',
 'A repeated stale request cannot duplicate the fact');
select ok(not has_table_privilege('authenticated','private.common_library_producer_style_imports','select')
 and not has_function_privilege('anon','public.stage_common_library_producer_style(uuid,text,text)','execute'),
 'Private provenance and contribution staging are unavailable to ordinary anonymous callers');
set local request.jwt.claim.sub='fa760000-0000-4000-8000-000000000002';
select throws_ok($test$ select public.preview_common_library_producer_style(current_setting('app.style_exchange')::uuid,'fr') $test$,
 '42501','An active curator grant for this profile type is required','A non-curator cannot inspect a private import');
reset role;
select is((select style_text from public.common_library_narrative_facts where revision_id=current_setting('app.style_revision')::uuid),
 'A synthetic researched style.','The imported knowledge is stored in the typed SQL field');
select is((select assertion_origin from public.common_library_fact_revisions where id=current_setting('app.style_revision')::uuid),
 'editorial_estimate','Research is labelled as an editorial estimate, not as a producer declaration');
select is((select review_status from public.common_library_fact_revisions where id=current_setting('app.style_revision')::uuid),
 'draft','The imported text remains unpublished and unreviewed');
select is((select count(*) from public.common_library_fact_evidence where revision_id=current_setting('app.style_revision')::uuid),
 0::bigint,'Source pointers do not become reviewed evidence automatically');
set local request.jwt.claim.sub='fa760000-0000-4000-8000-000000000001';
select set_config('app.style_next',(public.import_drinking_window_profile_exchange(jsonb_set(
 current_setting('app.style_document')::jsonb,'{dataset_version}','"1.0.1"'::jsonb))->>'id'),true);
select is(public.preview_common_library_producer_style(current_setting('app.style_next')::uuid,'fr')->>'status',
 'already_present','A later profile reuses the confirmed identity and finds the existing fact');
select set_config('app.style_next_preview',public.preview_common_library_producer_style(current_setting('app.style_next')::uuid,'fr')->>'preview_sha256',true);
select is((public.stage_common_library_producer_style(current_setting('app.style_next')::uuid,'fr',
 public.preview_common_library_producer_style(current_setting('app.style_next')::uuid,'fr')->>'preview_sha256')->>'revision_id')::uuid,
 current_setting('app.style_revision')::uuid,'A new exchange with unchanged content reuses the existing fact');
select is((select count(*) from public.common_library_fact_revisions where wine_entity_id='fa760000-0000-4000-8000-000000000003'),
 1::bigint,'Reimporting unchanged content does not duplicate facts');
select set_config('app.style_conflict',(public.import_drinking_window_profile_exchange(jsonb_set(jsonb_set(
 current_setting('app.style_document')::jsonb,'{dataset_version}','"1.0.2"'::jsonb),
 '{producer,general_style}','"A changed synthetic description."'::jsonb))->>'id'),true);
select is(public.preview_common_library_producer_style(current_setting('app.style_conflict')::uuid,'fr')->>'status',
 'conflict','Changed content is not silently treated as a new independent fact');
select set_config('app.style_bad_source',(public.import_drinking_window_profile_exchange(jsonb_set(jsonb_set(
 current_setting('app.style_document')::jsonb,'{dataset_version}','"1.0.3"'::jsonb),
 '{producer,source_ids}','["absent-source"]'::jsonb))->>'id'),true);
select is(public.preview_common_library_producer_style(current_setting('app.style_bad_source')::uuid,'fr')->>'status',
 'invalid_sources','A source identifier absent from the archive is quarantined');
select set_config('app.style_malformed',(public.import_drinking_window_profile_exchange(jsonb_set(jsonb_set(
 current_setting('app.style_document')::jsonb,'{dataset_version}','"1.0.4"'::jsonb),
 '{producer,source_ids}','"not-a-list"'::jsonb))->>'id'),true);
select is(public.preview_common_library_producer_style(current_setting('app.style_malformed')::uuid,'fr')->>'status',
 'missing_sources','A malformed source list is quarantined without creating a fact');
select * from finish();
rollback;
