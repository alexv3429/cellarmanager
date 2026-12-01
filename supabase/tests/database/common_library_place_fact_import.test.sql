begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
insert into auth.users(id,email) values ('fa770000-0000-4000-8000-000000000001','curator-place@example.test'),
 ('fa770000-0000-4000-8000-000000000002','member-place@example.test');
insert into public.enrichment_curator_eligibilities(user_id,display_name,profile_scopes,rationale,granted_by)
 values('fa770000-0000-4000-8000-000000000001','Synthetic curator',array['drinking-window'],
 'Exercise place contributions without publication.','database-test');
insert into public.enrichment_places(id,place_type,canonical_name,country_code) values
 ('fa770000-0000-4000-8000-000000000010','region','Synthetic region','FR'),
 ('fa770000-0000-4000-8000-000000000011','region','Different region','FR');
insert into public.enrichment_places(id,parent_id,place_type,canonical_name,country_code) values
 ('fa770000-0000-4000-8000-000000000020','fa770000-0000-4000-8000-000000000010','appellation','Synthetic appellation','FR'),
 ('fa770000-0000-4000-8000-000000000021','fa770000-0000-4000-8000-000000000011','appellation','Other appellation','FR');
insert into public.enrichment_place_aliases(place_id,alias_value) values
 ('fa770000-0000-4000-8000-000000000010','Synthetic region alias'),
 ('fa770000-0000-4000-8000-000000000020','Synthetic appellation alias');
set local request.jwt.claim.sub='fa770000-0000-4000-8000-000000000001';
select set_config('app.place_document',$profile${"format":"cellarmanager.place_profile","schema_version":"1.0.0",
 "dataset_version":"1.0.0","language":"fr","status":"draft_for_curator_review","profile_kind":"region",
 "place":{"name":"Synthetic region alias","country_code":"FR"},"ageing_groups":[],
 "facts":[{"kind":"history","text":"Synthetic place history.","source_ids":["source"]},
 {"kind":"pairing","text":"Synthetic pairing recommendation.","source_ids":["source"]},
 {"kind":"grapes","text":"A list of grapes.","source_ids":["source"]}],
 "sources":[{"id":"source","title":"Synthetic reference","url":"https://example.test/region"}]}$profile$,true);
select set_config('app.place_exchange',(public.import_drinking_window_profile_exchange(current_setting('app.place_document')::jsonb)->>'id'),true);
select set_config('app.place_preview',public.preview_common_library_place_fact(current_setting('app.place_exchange')::uuid,0)::text,true);
select is(current_setting('app.place_preview')::jsonb->>'status','ready','A unique canonical region alias is ready');
select is((current_setting('app.place_preview')::jsonb->>'place_id')::uuid,'fa770000-0000-4000-8000-000000000010'::uuid,
 'The country and alias resolve the correct shared region');
select is(current_setting('app.place_preview')::jsonb->>'origin','editorial_estimate','History is not falsely presented as producer-declared');
select throws_ok($test$ select public.stage_common_library_place_fact(current_setting('app.place_exchange')::uuid,0,repeat('0',64)) $test$,
 '40001','The profile or its identity changed; review the preview again','A stale preview cannot prepare a fact');
set local role authenticated;
select set_config('app.place_revision',(public.stage_common_library_place_fact(current_setting('app.place_exchange')::uuid,0,
 current_setting('app.place_preview')::jsonb->>'preview_sha256')->>'revision_id'),true);
select is(public.preview_common_library_place_fact(current_setting('app.place_exchange')::uuid,0)->>'status','already_staged',
 'Repeated imports are recognised without another fact');
select is(public.preview_common_library_place_fact(current_setting('app.place_exchange')::uuid,1)->>'origin','recommendation',
 'Pairing advice is labelled as a recommendation');
select is(public.preview_common_library_place_fact(current_setting('app.place_exchange')::uuid,2)->>'status','unsupported',
 'An unstructured grape list is retained but not misrepresented as typed grapes');
set local request.jwt.claim.sub='fa770000-0000-4000-8000-000000000002';
select throws_ok($test$ select public.preview_common_library_place_fact(current_setting('app.place_exchange')::uuid,0) $test$,
 '42501','An active curator grant for this profile type is required','A non-curator cannot inspect a private import');
reset role;
select is((select history_text from public.common_library_narrative_facts where revision_id=current_setting('app.place_revision')::uuid),
 'Synthetic place history.','The region knowledge is stored in a typed SQL column');
select is((select review_status from public.common_library_fact_revisions where id=current_setting('app.place_revision')::uuid),
 'draft','The new fact remains unreviewed');
select is((select count(*) from public.common_library_fact_evidence where revision_id=current_setting('app.place_revision')::uuid),
 0::bigint,'Source pointers have not become reviewed evidence');
set local request.jwt.claim.sub='fa770000-0000-4000-8000-000000000001';
select set_config('app.app_document',jsonb_set(jsonb_set(jsonb_set(current_setting('app.place_document')::jsonb,
 '{profile_kind}','"appellation"'::jsonb),'{place,name}','"Synthetic appellation alias"'::jsonb),
 '{place,region}','"Synthetic region alias"'::jsonb)::text,true);
select set_config('app.app_exchange',(public.import_drinking_window_profile_exchange(current_setting('app.app_document')::jsonb)->>'id'),true);
select is((public.preview_common_library_place_fact(current_setting('app.app_exchange')::uuid,0)->>'place_id')::uuid,
 'fa770000-0000-4000-8000-000000000020'::uuid,'An appellation alias resolves under the confirmed parent region');
select set_config('app.wrong_parent',(public.import_drinking_window_profile_exchange(jsonb_set(
 current_setting('app.app_document')::jsonb,'{place,region}','"Different region"'::jsonb))->>'id'),true);
select is(public.preview_common_library_place_fact(current_setting('app.wrong_parent')::uuid,0)->>'status','missing_identity',
 'An appellation is never attached under an incorrect parent region');
select set_config('app.wrong_country',(public.import_drinking_window_profile_exchange(jsonb_set(
 current_setting('app.app_document')::jsonb,'{place,country_code}','"IT"'::jsonb))->>'id'),true);
select is(public.preview_common_library_place_fact(current_setting('app.wrong_country')::uuid,0)->>'status','missing_identity',
 'A different country cannot resolve to a similarly named French appellation');
select set_config('app.place_next',(public.import_drinking_window_profile_exchange(jsonb_set(
 current_setting('app.place_document')::jsonb,'{dataset_version}','"1.0.1"'::jsonb))->>'id'),true);
select is(public.preview_common_library_place_fact(current_setting('app.place_next')::uuid,0)->>'status','already_present',
 'An unchanged new version reuses the existing canonical fact');
select set_config('app.place_changed',(public.import_drinking_window_profile_exchange(jsonb_set(jsonb_set(
 current_setting('app.place_document')::jsonb,'{dataset_version}','"1.0.2"'::jsonb),
 '{facts,0,text}','"A different description."'::jsonb))->>'id'),true);
select is(public.preview_common_library_place_fact(current_setting('app.place_changed')::uuid,0)->>'status','conflict',
 'A changed description cannot silently overwrite the previous fact');
insert into public.enrichment_places(id,place_type,canonical_name,country_code)
 values('fa770000-0000-4000-8000-000000000022','region','Synthetic region alias','FR');
select is(public.preview_common_library_place_fact(current_setting('app.place_next')::uuid,0)->>'status','missing_identity',
 'A collision between a canonical name and another place alias is not silently selected');
select throws_ok($test$ select public.stage_common_library_place_fact(current_setting('app.place_exchange')::uuid,0,
 current_setting('app.place_preview')::jsonb->>'preview_sha256') $test$,'40001',
 'The profile or its identity changed; review the preview again',
 'An identity collision introduced after preview invalidates the action');
select * from finish();
rollback;
