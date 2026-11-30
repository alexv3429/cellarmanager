begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions, pg_catalog;
select no_plan();

insert into auth.users(id,email) values
 ('fa740000-0000-4000-8000-000000000001','curator@example.test'),
 ('fa740000-0000-4000-8000-000000000002','member@example.test');
insert into public.enrichment_curator_eligibilities(user_id,display_name,profile_scopes,rationale,granted_by)
 values ('fa740000-0000-4000-8000-000000000001','Synthetic curator',array['drinking-window'],
 'Prepare synthetic common facts in isolated tests.','database-test');
insert into public.wine_reference_entities(id,entity_type) values ('fa740000-0000-4000-8000-000000000003','producer');
insert into public.wine_reference_producers(id,canonical_name) values ('fa740000-0000-4000-8000-000000000003','Synthetic draft producer');
insert into public.enrichment_places(id,place_type,canonical_name) values ('fa740000-0000-4000-8000-000000000004','region','Synthetic draft region');
insert into public.enrichment_sources(id,source_key,source_name,source_kind)
 values ('fa740000-0000-4000-8000-000000000010','synthetic-curation-source','Synthetic source','producer');
insert into public.enrichment_source_policies(id,source_id,policy_version,effective_from,status,terms_checked_on,evidence_url,
 display_right,normalized_storage_right,raw_payload_storage_right,offline_sync_right,retention_right,cross_household_reuse_right)
 values ('fa740000-0000-4000-8000-000000000011','fa740000-0000-4000-8000-000000000010',1,current_date,'reviewed',current_date,
 'https://example.invalid/terms','allowed','allowed','prohibited','prohibited','allowed','allowed');
insert into public.enrichment_evidence(id,source_id,source_policy_id,source_record_url,content_mode,claim_type,scope_level,producer_id,
 review_status,reviewed_by,reviewed_at)
 values ('fa740000-0000-4000-8000-000000000012','fa740000-0000-4000-8000-000000000010','fa740000-0000-4000-8000-000000000011',
 'https://example.invalid/producer','pointer-only','producer-style','producer','fa740000-0000-4000-8000-000000000003',
 'reviewed','fa740000-0000-4000-8000-000000000001',now());
select ok(not has_function_privilege('anon','public.create_common_library_narrative_draft(uuid,text,uuid,text,text,text,text,integer,integer,text,numeric,uuid)','execute'),
 'Anonymous users cannot create common drafts');
set local role authenticated;
set local request.jwt.claim.sub='fa740000-0000-4000-8000-000000000002';
select throws_ok($test$select public.create_common_library_narrative_draft(
 'fa740000-0000-4000-8000-000000000005','producer','fa740000-0000-4000-8000-000000000003',
 'producer_statement','history','Synthetic story','fr')$test$,
 '42501','An active curator grant for this profile type is required','A non-curator cannot prepare a shared fact');
set local request.jwt.claim.sub='fa740000-0000-4000-8000-000000000001';
select set_config('app.narrative',(public.create_common_library_narrative_draft(
 'fa740000-0000-4000-8000-000000000005','producer','fa740000-0000-4000-8000-000000000003',
 'producer_statement','history','Synthetic story','fr')->>'revision_id'),true);
select is((public.create_common_library_narrative_draft(
 'fa740000-0000-4000-8000-000000000005','producer','fa740000-0000-4000-8000-000000000003',
 'producer_statement','history','Synthetic story','fr')->>'reused')::boolean,true,
 'An identical request is idempotent');
select throws_ok($test$select public.create_common_library_narrative_draft(
 'fa740000-0000-4000-8000-000000000005','producer','fa740000-0000-4000-8000-000000000003',
 'producer_statement','history','Different synthetic story','fr')$test$,
 '23514','This request already describes another fact','The same request ID cannot silently change its content');
select is((public.get_common_library_subject_facts('producer','fa740000-0000-4000-8000-000000000003',50,0)
 ->'items'->0->'narrative'->>'history'),'Synthetic story','A curator can inspect the typed draft');
select is((public.get_common_library_subject_facts('producer','fa740000-0000-4000-8000-000000000003',50,0)
 ->'items'->0->>'published')::boolean,false,'Preparing a fact does not publish it');
select set_config('app.grape',(public.create_common_library_grape_draft(
 'fa740000-0000-4000-8000-000000000006','producer','fa740000-0000-4000-8000-000000000003',
 'documented_fact','Synthetic grape',40)->>'revision_id'),true);
select is((public.get_common_library_subject_facts('producer','fa740000-0000-4000-8000-000000000003',50,0)
 ->'items'->0->>'published')::boolean,false,'A typed grape fact can be prepared without publication');
select throws_ok($test$select public.create_common_library_grape_draft(
 'fa740000-0000-4000-8000-000000000007','producer','fa740000-0000-4000-8000-000000000003',
 'documented_fact','Synthetic grape',101)$test$,'23514',null,'Invalid grape proportions are rejected atomically');
select is((public.create_common_library_structure_draft(
 'fa740000-0000-4000-8000-000000000008','region','fa740000-0000-4000-8000-000000000004',
 'editorial_estimate',3,4)->>'published')::boolean,false,'A typed regional structure fact can be prepared without publication');
select throws_ok($test$select public.create_common_library_structure_draft(
 'fa740000-0000-4000-8000-000000000009','region','fa740000-0000-4000-8000-000000000004',
 'editorial_estimate',6)$test$,'23514',null,'Out-of-range structure is rejected atomically');
select is((public.create_common_library_grape_draft(
 'fa740000-0000-4000-8000-000000000007','producer','fa740000-0000-4000-8000-000000000003',
 'documented_fact','Synthetic grape',50)->>'reused')::boolean,false,
 'A failed request leaves no partial reservation or fact');
select set_config('app.narrative_hash',public.get_common_library_fact_review(current_setting('app.narrative')::uuid)->>'content_sha256',true);
select is((select item->>'review_sha256' from jsonb_array_elements(
 public.get_common_library_subject_facts('producer','fa740000-0000-4000-8000-000000000003',50,0)->'items') item
 where item->>'id'=current_setting('app.narrative')),current_setting('app.narrative_hash'),
 'The curator sees the fingerprint of the exact displayed draft');
select is(jsonb_array_length(public.list_common_library_fact_sources(current_setting('app.narrative')::uuid)->'items'),1,
 'A curator can find a reviewed reusable source for the exact canonical subject');
select is(jsonb_array_length(public.list_common_library_fact_sources(current_setting('app.narrative')::uuid,'not found')->'items'),0,
 'Source search filters unrelated source names');
select throws_ok($test$select public.review_common_library_fact(current_setting('app.narrative')::uuid,current_setting('app.narrative_hash'),
 'Synthetic checked source and fact content.')$test$,'23514','Reviewed common facts require a reviewed reusable supporting source',
 'A fact without a supporting reviewed source cannot be approved');
select is((public.attach_common_library_fact_evidence(current_setting('app.narrative')::uuid,
 'fa740000-0000-4000-8000-000000000012','supports')->>'reused')::boolean,false,
 'A curator can link existing supporting evidence to a draft');
select is((public.attach_common_library_fact_evidence(current_setting('app.narrative')::uuid,
 'fa740000-0000-4000-8000-000000000012','supports')->>'reused')::boolean,true,
 'Retrying the same evidence link does not duplicate it');
select is((public.remove_common_library_fact_evidence(current_setting('app.narrative')::uuid,
 'fa740000-0000-4000-8000-000000000012','supports')->>'removed')::boolean,true,
 'A curator may remove an incorrect draft source');
select is((public.remove_common_library_fact_evidence(current_setting('app.narrative')::uuid,
 'fa740000-0000-4000-8000-000000000012','supports')->>'removed')::boolean,false,
 'Removing an already removed source is safe');
select is((public.attach_common_library_fact_evidence(current_setting('app.narrative')::uuid,
 'fa740000-0000-4000-8000-000000000012','supports')->>'reused')::boolean,false,
 'A removed source can be linked again');
select isnt((select item->>'review_sha256' from jsonb_array_elements(
 public.get_common_library_subject_facts('producer','fa740000-0000-4000-8000-000000000003',50,0)->'items') item
 where item->>'id'=current_setting('app.narrative')),current_setting('app.narrative_hash'),
 'Changing a displayed source changes the fingerprint used for review');
select throws_ok($test$select public.review_common_library_fact(current_setting('app.narrative')::uuid,current_setting('app.narrative_hash'),
 'Synthetic checked source and fact content.')$test$,'40001','The fact or its sources changed; review again',
 'A changed source link invalidates the earlier fingerprint');
select set_config('app.narrative_hash',public.get_common_library_fact_review(current_setting('app.narrative')::uuid)->>'content_sha256',true);
select is((public.review_common_library_fact(current_setting('app.narrative')::uuid,current_setting('app.narrative_hash'),
 'Synthetic checked source and fact content.')->>'published')::boolean,false,
 'A curator may review a supported fact without publishing it');
select is((public.review_common_library_fact(current_setting('app.narrative')::uuid,current_setting('app.narrative_hash'),
 'Synthetic checked source and fact content.')->>'reused')::boolean,true,'A repeated identical review is idempotent');
select throws_ok($test$select public.attach_common_library_fact_evidence(current_setting('app.narrative')::uuid,
 'fa740000-0000-4000-8000-000000000012','context')$test$,'23514','Choose an editable fact draft',
 'Reviewed fact sources cannot be modified in place');
select is((public.create_common_library_narrative_draft(
 'fa740000-0000-4000-8000-000000000013','producer','fa740000-0000-4000-8000-000000000003',
 'producer_statement','history','Revised synthetic story','fr',null,null,null,null,current_setting('app.narrative')::uuid)->>'published')::boolean,false,
 'A reviewed fact can have a separate unpublished revision');
set local request.jwt.claim.sub='fa740000-0000-4000-8000-000000000002';
select throws_ok($test$select public.get_common_library_fact_review(current_setting('app.narrative')::uuid)$test$,
 '42501','An active curator grant for this profile type is required','A non-curator cannot inspect a review fingerprint');
select throws_ok($test$select public.list_common_library_fact_sources(current_setting('app.narrative')::uuid)$test$,
 '42501','An active curator grant for this profile type is required','A non-curator cannot browse curator sources');
select throws_ok($test$select public.remove_common_library_fact_evidence(current_setting('app.narrative')::uuid,
 'fa740000-0000-4000-8000-000000000012','supports')$test$,
 '42501','An active curator grant for this profile type is required','A non-curator cannot remove a shared source');
set local request.jwt.claim.sub='fa740000-0000-4000-8000-000000000001';
reset role;
set constraints all immediate;
select is((select count(*) from public.common_library_fact_revisions where created_by='fa740000-0000-4000-8000-000000000001'),5::bigint,
 'Only the successful typed facts and explicit revision exist');
select is((select count(*) from private.common_library_fact_review_decisions d where d.revision_id=current_setting('app.narrative')::uuid),1::bigint,
 'The approval decision is retained once for audit');
select is((select count(*) from private.common_library_fact_version_members m join public.common_library_fact_revisions r on r.id=m.revision_id
 where r.created_by='fa740000-0000-4000-8000-000000000001'),0::bigint,'No prepared fact is attached to a published snapshot');
select * from finish();
rollback;
