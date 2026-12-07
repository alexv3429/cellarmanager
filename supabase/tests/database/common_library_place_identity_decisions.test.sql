begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
insert into auth.users(id,email) values ('fa780000-0000-4000-8000-000000000001','curator@example.test'),
 ('fa780000-0000-4000-8000-000000000002','member@example.test');
insert into public.enrichment_curator_eligibilities(user_id,display_name,profile_scopes,rationale,granted_by)
 values('fa780000-0000-4000-8000-000000000001','Synthetic curator',array['drinking-window'],'Synthetic identity tests','test');
insert into public.enrichment_places(id,place_type,canonical_name,country_code) values
 ('fa780000-0000-4000-8000-000000000010','region','Canonical region','FR'),
 ('fa780000-0000-4000-8000-000000000011','region','Other region','FR'),
 ('fa780000-0000-4000-8000-000000000012','region','Foreign region','IT');
insert into public.enrichment_places(id,parent_id,place_type,canonical_name,country_code) values
 ('fa780000-0000-4000-8000-000000000020','fa780000-0000-4000-8000-000000000010','appellation','Canonical appellation','FR');
set local request.jwt.claim.sub='fa780000-0000-4000-8000-000000000001';
select set_config('app.doc',$profile${"format":"cellarmanager.place_profile","schema_version":"1.0.0",
 "dataset_version":"1.0.0","language":"fr","status":"draft_for_curator_review","profile_kind":"region",
 "place":{"name":"Contribution region name","country_code":"FR"},"ageing_groups":[{"id":"synthetic-group",
 "name":"Synthetic regional group","color":"red","definition":"Synthetic group restricted to reviewed memberships.",
 "source_ids":["source"],"members":[],"windows":[]}],
 "facts":[{"kind":"history","text":"Synthetic region history.","source_ids":["source"]}],
 "sources":[{"id":"source","title":"Synthetic reference","url":"https://example.test/region"}]}$profile$,true);
select set_config('app.exchange',(public.import_drinking_window_profile_exchange(current_setting('app.doc')::jsonb)->>'id'),true);
select is(public.preview_common_library_place_fact(current_setting('app.exchange')::uuid,0)->>'status','missing_identity',
 'An unmatched contribution is not silently assigned');
select is(public.preview_common_library_place_identity(current_setting('app.exchange')::uuid,
 'fa780000-0000-4000-8000-000000000012','fa780000-0000-4000-8000-000000000012')->>'status','conflict',
 'A region in another country cannot be selected');
select set_config('app.mapping_preview',public.preview_common_library_place_identity(current_setting('app.exchange')::uuid,
 'fa780000-0000-4000-8000-000000000010','fa780000-0000-4000-8000-000000000010')::text,true);
select is(current_setting('app.mapping_preview')::jsonb->>'shared_place','Canonical region','The curator sees the exact canonical region');
select throws_ok($test$ select public.confirm_common_library_place_identity(current_setting('app.exchange')::uuid,
 'fa780000-0000-4000-8000-000000000010','fa780000-0000-4000-8000-000000000010',repeat('0',64),
 'These synthetic identities match exactly.',true) $test$,'40001','The identity changed; review the preview again',
 'An outdated mapping preview cannot be confirmed');
set local role authenticated;
select is((public.confirm_common_library_place_identity(current_setting('app.exchange')::uuid,
 'fa780000-0000-4000-8000-000000000010','fa780000-0000-4000-8000-000000000010',current_setting('app.mapping_preview')::jsonb->>'preview_sha256',
 'These synthetic identities match exactly.',true)->>'published')::boolean,false,'Confirming a mapping does not publish information');
select is(public.preview_common_library_place_fact(current_setting('app.exchange')::uuid,0)->>'status','ready',
 'The reviewed mapping is used when preparing regional information');
reset role;
insert into public.drinking_window_reference_versions(id,version_number) values ('fa780000-0000-4000-8000-000000000030',999901);
set local role authenticated;
select is((public.preview_drinking_window_place_profile_exchange(current_setting('app.exchange')::uuid,
 'fa780000-0000-4000-8000-000000000030')->'groups'->0->>'region_id')::uuid,
 'fa780000-0000-4000-8000-000000000010'::uuid,'The same mapping is used for regional drinking windows');
select set_config('app.next',(public.import_drinking_window_profile_exchange(jsonb_set(
 current_setting('app.doc')::jsonb,'{dataset_version}','"1.0.1"'::jsonb))->>'id'),true);
select is(public.preview_common_library_place_fact(current_setting('app.next')::uuid,0)->>'status','ready',
 'A later identical profile inherits the reviewed mapping');
select is(public.get_reviewed_common_library_place_mapping(current_setting('app.next')::uuid)->>'status','inherited',
 'The application can explain that the previous decision was reused');
select set_config('app.before_replacement',public.preview_common_library_place_fact(current_setting('app.next')::uuid,0)->>'preview_sha256',true);
select is(public.preview_common_library_place_identity(current_setting('app.next')::uuid,
 'fa780000-0000-4000-8000-000000000011','fa780000-0000-4000-8000-000000000011')->>'status','replacement',
 'A different choice is explicitly identified as replacing the inherited correspondence');
select set_config('app.replacement',public.preview_common_library_place_identity(current_setting('app.next')::uuid,
 'fa780000-0000-4000-8000-000000000011','fa780000-0000-4000-8000-000000000011')::text,true);
select is(current_setting('app.replacement')::jsonb->>'previous_place','Canonical region',
 'The prior correspondence is shown before a replacement');
select public.confirm_common_library_place_identity(current_setting('app.next')::uuid,
 'fa780000-0000-4000-8000-000000000011','fa780000-0000-4000-8000-000000000011',current_setting('app.replacement')::jsonb->>'preview_sha256',
 'Explicitly correct the synthetic place correspondence.',true);
select is(public.get_reviewed_common_library_place_mapping(current_setting('app.next')::uuid)->>'place_name','Other region',
 'An explicit correction is recorded without overwriting the earlier decision');
select throws_ok($test$ select public.stage_common_library_place_fact(current_setting('app.next')::uuid,0,
 current_setting('app.before_replacement')) $test$,'40001','The profile or its identity changed; review the preview again',
 'Changing a mapping invalidates an earlier fact preview');
select set_config('app.conflicted',(public.import_drinking_window_profile_exchange(jsonb_set(
 current_setting('app.doc')::jsonb,'{dataset_version}','"1.0.4"'::jsonb))->>'id'),true);
select is(public.get_reviewed_common_library_place_mapping(current_setting('app.conflicted')::uuid)->>'status','conflict',
 'Contradictory earlier versions do not silently select one mapping');
select set_config('app.changed',(public.import_drinking_window_profile_exchange(jsonb_set(jsonb_set(
 current_setting('app.doc')::jsonb,'{dataset_version}','"1.0.2"'::jsonb),'{place,name}','"Another contribution name"'::jsonb))->>'id'),true);
select is(public.preview_common_library_place_fact(current_setting('app.changed')::uuid,0)->>'status','missing_identity',
 'A changed place identity never inherits the earlier mapping');
select set_config('app.exact',(public.import_drinking_window_profile_exchange(jsonb_set(jsonb_set(
 current_setting('app.doc')::jsonb,'{dataset_version}','"1.0.3"'::jsonb),'{place,name}','"Canonical region"'::jsonb))->>'id'),true);
select is(public.preview_common_library_place_identity(current_setting('app.exact')::uuid,
 'fa780000-0000-4000-8000-000000000011','fa780000-0000-4000-8000-000000000011')->>'status','conflict',
 'An explicit choice cannot silently contradict a unique canonical name');
select set_config('app.app_doc',jsonb_set(jsonb_set(jsonb_set(current_setting('app.doc')::jsonb,
 '{profile_kind}','"appellation"'::jsonb),'{place,name}','"Contribution appellation name"'::jsonb),
 '{place,region}','"Contribution region name"'::jsonb)::text,true);
select set_config('app.app_exchange',(public.import_drinking_window_profile_exchange(current_setting('app.app_doc')::jsonb)->>'id'),true);
select is(public.preview_common_library_place_identity(current_setting('app.app_exchange')::uuid,
 'fa780000-0000-4000-8000-000000000011','fa780000-0000-4000-8000-000000000020')->>'status','conflict',
 'An appellation cannot be mapped under an unrelated region');
select set_config('app.app_preview',public.preview_common_library_place_identity(current_setting('app.app_exchange')::uuid,
 'fa780000-0000-4000-8000-000000000010','fa780000-0000-4000-8000-000000000020')::text,true);
select public.confirm_common_library_place_identity(current_setting('app.app_exchange')::uuid,
 'fa780000-0000-4000-8000-000000000010','fa780000-0000-4000-8000-000000000020',current_setting('app.app_preview')::jsonb->>'preview_sha256',
 'This synthetic appellation is in the selected region.',true);
select is((public.preview_common_library_place_fact(current_setting('app.app_exchange')::uuid,0)->>'place_id')::uuid,
 'fa780000-0000-4000-8000-000000000020'::uuid,'The confirmed appellation mapping is used for common facts');
select is((public.preview_drinking_window_place_profile_exchange(current_setting('app.app_exchange')::uuid,
 'fa780000-0000-4000-8000-000000000030')->'groups'->0->>'appellation_id')::uuid,
 'fa780000-0000-4000-8000-000000000020'::uuid,'The same mapping is used for appellation drinking windows');
reset role;
insert into public.enrichment_places(id,place_type,canonical_name,country_code)
 values('fa780000-0000-4000-8000-000000000031','region','Contribution region name','FR');
set local role authenticated;
select is(public.preview_common_library_place_fact(current_setting('app.next')::uuid,0)->>'status','missing_identity',
 'A new unique automatic match conflicting with a reviewed mapping stops preparation');
select is(public.get_reviewed_common_library_place_mapping(current_setting('app.next')::uuid)->>'status','conflict',
 'The application reports the new conflict instead of showing the mapping as usable');
select set_config('app.fix',public.preview_common_library_place_identity(current_setting('app.next')::uuid,
 'fa780000-0000-4000-8000-000000000031','fa780000-0000-4000-8000-000000000031')::text,true);
select is(current_setting('app.fix')::jsonb->>'status','replacement','An explicit reviewed choice can resolve the conflict');
select public.confirm_common_library_place_identity(current_setting('app.next')::uuid,
 'fa780000-0000-4000-8000-000000000031','fa780000-0000-4000-8000-000000000031',current_setting('app.fix')::jsonb->>'preview_sha256',
 'Resolve the conflicting synthetic place correspondence.',true);
select is(public.get_reviewed_common_library_place_mapping(current_setting('app.next')::uuid)->>'status','confirmed',
 'The conflict is resolved while earlier decisions remain in history');
set local request.jwt.claim.sub='fa780000-0000-4000-8000-000000000002';
select throws_ok($test$ select public.preview_common_library_place_identity(current_setting('app.exchange')::uuid,
 'fa780000-0000-4000-8000-000000000010','fa780000-0000-4000-8000-000000000010') $test$,
 '42501','An active curator grant for this profile type is required','An ordinary member cannot review shared place identities');
reset role;
select is((select count(*) from private.common_library_place_identity_decisions),4::bigint,'All explicit decisions remain recorded');
select * from finish();
rollback;
