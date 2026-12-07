begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
insert into auth.users(id,email) values ('fa780000-0000-4000-8000-000000000001','curator-source@example.test'),
 ('fa780000-0000-4000-8000-000000000002','member-source@example.test');
insert into public.enrichment_curator_eligibilities(user_id,display_name,profile_scopes,rationale,granted_by)
 values('fa780000-0000-4000-8000-000000000001','Synthetic curator',array['drinking-window'],
 'Exercise source assessment without publication.','database-test');
insert into public.wine_reference_entities(id,entity_type) values('fa780000-0000-4000-8000-000000000003','producer');
insert into public.wine_reference_producers(id,canonical_name) values('fa780000-0000-4000-8000-000000000003','Synthetic producer');
insert into public.enrichment_places(id,place_type,canonical_name,country_code)
 values('fa780000-0000-4000-8000-000000000004','region','Synthetic source region','FR');
set local role authenticated;
set local request.jwt.claim.sub='fa780000-0000-4000-8000-000000000001';
select set_config('app.source_fact',(public.create_common_library_narrative_draft('fa780000-0000-4000-8000-000000000010',
 'producer','fa780000-0000-4000-8000-000000000003','editorial_estimate','style','Synthetic style to be sourced.','fr')->>'revision_id'),true);
select set_config('app.source_hash',public.get_common_library_fact_review(current_setting('app.source_fact')::uuid)->>'content_sha256',true);
select throws_ok($test$ select public.assess_common_library_fact_source('fa780000-0000-4000-8000-000000000020',
 current_setting('app.source_fact')::uuid,current_setting('app.source_hash'),null,'Synthetic reference','critic',
 'https://example.test/article','This source supports the synthetic information.',
 'https://example.test/terms','The terms allow the requested pointer and summary.',true,false) $test$,
 '22023','Verify the information and document the source and its reuse rights','Rights require explicit confirmation');
select throws_ok($test$ select public.assess_common_library_fact_source('fa780000-0000-4000-8000-000000000020',
 current_setting('app.source_fact')::uuid,repeat('0',64),null,'Synthetic reference','critic',
 'https://example.test/article','This source supports the synthetic information.',
 'https://example.test/terms','The terms allow the requested pointer and summary.',true,true) $test$,
 '40001','The fact or its sources changed; review again','A stale displayed fact cannot receive a source');
select set_config('app.source_evidence',(public.assess_common_library_fact_source('fa780000-0000-4000-8000-000000000020',
 current_setting('app.source_fact')::uuid,current_setting('app.source_hash'),null,'Synthetic reference','critic',
 'https://example.test/article','This source supports the synthetic information.',
 'https://example.test/terms','The terms allow the requested pointer and summary.',true,true)->>'evidence_id'),true);
select is((public.assess_common_library_fact_source('fa780000-0000-4000-8000-000000000020',
 current_setting('app.source_fact')::uuid,current_setting('app.source_hash'),null,'Synthetic reference','critic',
 'https://example.test/article','This source supports the synthetic information.',
 'https://example.test/terms','The terms allow the requested pointer and summary.',true,true)->>'reused_request')::boolean,
 true,'An identical retry is idempotent even though attachment changes the fact fingerprint');
select throws_ok($test$ select public.assess_common_library_fact_source('fa780000-0000-4000-8000-000000000020',
 current_setting('app.source_fact')::uuid,current_setting('app.source_hash'),null,'Synthetic reference','critic',
 'https://example.test/article','A different claim for the same retry request.',
 'https://example.test/terms','The terms allow the requested pointer and summary.',true,true) $test$,
 '23514','This request already describes another source assessment','An idempotency key cannot silently change its assessment');
select set_config('app.second_fact',(public.create_common_library_narrative_draft('fa780000-0000-4000-8000-000000000011',
 'producer','fa780000-0000-4000-8000-000000000003','editorial_estimate','history','Synthetic history to be sourced.','fr')->>'revision_id'),true);
select set_config('app.second_hash',public.get_common_library_fact_review(current_setting('app.second_fact')::uuid)->>'content_sha256',true);
select is((public.assess_common_library_fact_source('fa780000-0000-4000-8000-000000000021',
 current_setting('app.second_fact')::uuid,current_setting('app.second_hash'),null,'Synthetic reference','critic',
 'https://example.test/article','This source also supports synthetic history.',
 'https://example.test/terms','The terms allow the requested pointer and summary.',true,true)->>'evidence_id')::uuid,
 current_setting('app.source_evidence')::uuid,'The same source and scope reuse an existing evidence record');
select is(public.get_common_library_fact_source_assessments(current_setting('app.second_fact')::uuid)#>>'{items,0,claim_note}',
 'This source also supports synthetic history.','The curator can inspect the reason and rights assessment later');
select set_config('app.checked_hash',public.get_common_library_fact_review(current_setting('app.source_fact')::uuid)->>'content_sha256',true);
select ok((public.review_common_library_fact(current_setting('app.source_fact')::uuid,current_setting('app.checked_hash'),
 'The synthetic source and its rights were checked.')->>'reviewed')::boolean,
 'A fact with a checked supporting source can be reviewed');
select set_config('app.checked_version',(public.prepare_common_library_fact_revision('fa780000-0000-4000-8000-000000000040',
 current_setting('app.source_fact')::uuid,current_setting('app.checked_hash'),'Publish this synthetic checked source example.')->>'version_id'),true);
select set_config('app.checked_preview',public.preview_common_library_fact_revision(current_setting('app.checked_version')::uuid)->>'content_sha256',true);
select is(jsonb_array_length(public.preview_common_library_fact_revision(current_setting('app.checked_version')::uuid)->'issues'),0,
 'The reviewed source is eligible for a selective synthetic release');
select set_config('app.checked_preflight',(public.check_common_library_fact_revision(current_setting('app.checked_version')::uuid,
 current_setting('app.checked_preview'))->>'check_id'),true);
select is((public.publish_common_library_fact_revision(current_setting('app.checked_version')::uuid,current_setting('app.checked_preview'),
 current_setting('app.checked_preflight')::uuid)->>'reused')::boolean,false,
 'The complete sourced-fact path publishes atomically only in this rolled-back test');
set local request.jwt.claim.sub='fa780000-0000-4000-8000-000000000002';
select throws_ok($test$ select public.assess_common_library_fact_source('fa780000-0000-4000-8000-000000000022',
 current_setting('app.second_fact')::uuid,current_setting('app.second_hash'),null,'Synthetic reference','critic',
 'https://example.test/article','This source also supports synthetic history.',
 'https://example.test/terms','The terms allow the requested pointer and summary.',true,true) $test$,
 '42501','An active curator grant for this profile type is required','A non-curator cannot approve a source');
select throws_ok($test$ select public.get_common_library_fact_source_assessments(current_setting('app.second_fact')::uuid) $test$,
 '42501','An active curator grant for this profile type is required','A non-curator cannot inspect a private source assessment');
reset role;
select is((select count(*) from public.enrichment_sources where source_name='Synthetic reference'),1::bigint,'A repeated source is not duplicated');
select is((select count(*) from public.enrichment_evidence where source_record_url='https://example.test/article'),1::bigint,'Matching evidence is not duplicated');
select is((select count(*) from public.common_library_fact_evidence where evidence_id=current_setting('app.source_evidence')::uuid),2::bigint,
 'The existing evidence is linked to both facts');
select is((select review_status from public.common_library_fact_revisions where id=current_setting('app.second_fact')::uuid),'draft',
 'Assessing a source does not by itself approve or publish another fact');
select ok(not has_table_privilege('authenticated','private.common_library_fact_source_assessments','select')
 and not has_function_privilege('anon','public.assess_common_library_fact_source(uuid,uuid,text,uuid,text,text,text,text,text,text,boolean,boolean)','execute'),
 'Private source assessments are not directly readable by ordinary users');
select set_config('app.source_id',(select source_id::text from public.enrichment_evidence where id=current_setting('app.source_evidence')::uuid),true);
update public.enrichment_source_policies set cross_household_reuse_right='prohibited'
 where source_id=current_setting('app.source_id')::uuid;
set local role authenticated;
set local request.jwt.claim.sub='fa780000-0000-4000-8000-000000000001';
select set_config('app.source_exchange',(public.import_drinking_window_profile_exchange($profile${
 "format":"cellarmanager.place_profile","schema_version":"1.0.0","dataset_version":"1.0.0","language":"fr",
 "status":"draft_for_curator_review","profile_kind":"region","place":{"name":"Synthetic source region","country_code":"FR"},
 "ageing_groups":[],"facts":[{"kind":"history","text":"Synthetic regional history.","source_ids":["source"]}],
 "sources":[{"id":"source","title":"Synthetic reference","url":"https://example.test/article"}]}
 $profile$::jsonb)->>'id'),true);
select set_config('app.region_fact',(public.stage_common_library_place_fact(current_setting('app.source_exchange')::uuid,0,
 public.preview_common_library_place_fact(current_setting('app.source_exchange')::uuid,0)->>'preview_sha256')->>'revision_id'),true);
select is(public.get_common_library_fact_source_leads(current_setting('app.region_fact')::uuid)#>>'{items,0,url}',
 'https://example.test/article','The source pointer is retained as an unreviewed lead on the SQL fact');
select is((public.get_common_library_fact_source_leads(current_setting('app.region_fact')::uuid)->>'reviewed')::boolean,false,
 'Importing a source pointer does not mark its rights as reviewed');
select is(public.search_common_library_source_catalog('Synthetic reference')#>>'{items,0,id}',
 current_setting('app.source_id'),'The curator can find an existing source instead of duplicating it');
select is((public.search_common_library_source_catalog('Synthetic reference')#>>'{items,0,usable}')::boolean,false,
 'The search exposes that a prohibited source policy is not currently usable');
select set_config('app.region_hash',public.get_common_library_fact_review(current_setting('app.region_fact')::uuid)->>'content_sha256',true);
select throws_ok($test$ select public.assess_common_library_fact_source('fa780000-0000-4000-8000-000000000023',
 current_setting('app.region_fact')::uuid,current_setting('app.region_hash'),null,'Synthetic reference','critic',
 'https://example.test/article','This source supports the regional history.',
 'https://example.test/terms','The terms allow the requested pointer and summary.',true,true) $test$,
 '23514','The existing source needs a current reusable rights policy','An existing prohibited policy cannot be replaced silently');
reset role;
update public.enrichment_source_policies set cross_household_reuse_right='allowed' where source_id=current_setting('app.source_id')::uuid;
insert into public.enrichment_source_policies(id,source_id,policy_version,status,effective_from,effective_to,terms_checked_on,evidence_url,
 display_right,normalized_storage_right,raw_payload_storage_right,offline_sync_right,retention_right,cross_household_reuse_right)
 values('fa780000-0000-4000-8000-000000000030',current_setting('app.source_id')::uuid,2,'reviewed',current_date-1,current_date,
 current_date,'https://example.test/terms','allowed','allowed','prohibited','prohibited','allowed','prohibited');
set local role authenticated;
select is((public.search_common_library_source_catalog('Synthetic reference')#>>'{items,0,usable}')::boolean,false,
 'Overlapping current policies are not treated as unambiguously reusable');
select throws_ok($test$ select public.assess_common_library_fact_source('fa780000-0000-4000-8000-000000000023',
 current_setting('app.region_fact')::uuid,current_setting('app.region_hash'),null,'Synthetic reference','critic',
 'https://example.test/article','This source supports the regional history.',
 'https://example.test/terms','The terms allow the requested pointer and summary.',true,true) $test$,
 '23514','The existing source needs a current reusable rights policy','Conflicting active rights cannot be silently ignored');
reset role;
update public.enrichment_source_policies set status='retired' where id='fa780000-0000-4000-8000-000000000030';
set local role authenticated;
select isnt((public.assess_common_library_fact_source('fa780000-0000-4000-8000-000000000023',
 current_setting('app.region_fact')::uuid,current_setting('app.region_hash'),null,'Synthetic reference','critic',
 'https://example.test/article','This source supports the regional history.',
 'https://example.test/terms','The terms allow the requested pointer and summary.',true,true)->>'evidence_id')::uuid,
 current_setting('app.source_evidence')::uuid,'A different canonical scope gets distinct evidence while reusing the source');
select set_config('app.claim_fact',(public.create_common_library_narrative_draft('fa780000-0000-4000-8000-000000000013',
 'producer','fa780000-0000-4000-8000-000000000003','producer_statement','style','A synthetic producer statement.','fr')->>'revision_id'),true);
select set_config('app.claim_hash',public.get_common_library_fact_review(current_setting('app.claim_fact')::uuid)->>'content_sha256',true);
select throws_ok($test$ select public.assess_common_library_fact_source('fa780000-0000-4000-8000-000000000024',
 current_setting('app.claim_fact')::uuid,current_setting('app.claim_hash'),null,'New synthetic source','critic',
 'https://other.example.test/article','This source supports the producer statement.',
 'https://other.example.test/terms','The terms allow the requested pointer and summary.',true,true) $test$,
 '23514','A producer statement requires a producer source','Critic text cannot be presented as a producer declaration');
reset role;
select is((select count(*) from public.enrichment_sources where source_name='New synthetic source'),0::bigint,
 'A failed source assessment rolls back its source and rights policy');
select * from finish();
rollback;
