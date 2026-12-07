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
select set_config('app.fact_revision',(public.prepare_common_library_fact_revision(
 'fa740000-0000-4000-8000-000000000014',current_setting('app.narrative')::uuid,current_setting('app.narrative_hash'),
 'Synthetic selective fact proposal.')->>'version_id'),true);
select is((public.preview_common_library_fact_revision(current_setting('app.fact_revision')::uuid)->'changes'->0->>'action'),
 'add','The selective comparison identifies the addition');
select is((public.preview_common_library_fact_revision(current_setting('app.fact_revision')::uuid)->'changes'->0->'candidate'->'narrative'->>'history_text'),
 'Synthetic story','The comparison shows the exact typed content');
select is(jsonb_array_length(public.preview_common_library_fact_revision(current_setting('app.fact_revision')::uuid)->'issues'),0,
 'A currently reviewed synthetic fact with a reusable source has no preparation issues');
select is((public.preview_common_library_fact_revision(current_setting('app.fact_revision')::uuid)->>'publication_ready')::boolean,false,
 'A clean preview does not authorize or enable publication');
select set_config('app.fact_preview_hash',public.preview_common_library_fact_revision(current_setting('app.fact_revision')::uuid)->>'content_sha256',true);
reset role;
update public.enrichment_curator_eligibilities set granted_at=now()+interval '1 second'
 where user_id='fa740000-0000-4000-8000-000000000001';
set local role authenticated;
select ok((public.preview_common_library_fact_revision(current_setting('app.fact_revision')::uuid)->'issues') @>
 jsonb_build_array(jsonb_build_object('code','missing_current_review','revision_id',current_setting('app.narrative')::uuid)),
 'A review made before the current curator grant cannot validate a release');
reset role;
update public.enrichment_curator_eligibilities set granted_at=now()
 where user_id='fa740000-0000-4000-8000-000000000001';
update public.enrichment_source_policies set display_right='prohibited' where id='fa740000-0000-4000-8000-000000000011';
set local role authenticated;
select ok((public.preview_common_library_fact_revision(current_setting('app.fact_revision')::uuid)->'issues') @>
 jsonb_build_array(jsonb_build_object('code','candidate_source_unavailable','revision_id',current_setting('app.narrative')::uuid)),
 'The preview flags a source that is no longer displayable');
select isnt(public.preview_common_library_fact_revision(current_setting('app.fact_revision')::uuid)->>'content_sha256',
 current_setting('app.fact_preview_hash'),'A changed source policy invalidates the displayed comparison');
reset role;
update public.enrichment_source_policies set display_right='allowed' where id='fa740000-0000-4000-8000-000000000011';
set local role authenticated;
select is((public.prepare_common_library_fact_revision(
 'fa740000-0000-4000-8000-000000000014',current_setting('app.narrative')::uuid,current_setting('app.narrative_hash'),
 'Synthetic selective fact proposal.')->>'reused')::boolean,true,'A repeated selective proposal is idempotent');
select throws_ok($test$select public.prepare_common_library_fact_revision(
 'fa740000-0000-4000-8000-000000000014',current_setting('app.narrative')::uuid,current_setting('app.narrative_hash'),
 'A different synthetic explanation.')$test$,'23514','This request already describes another revision',
 'A request cannot silently change its proposed content');
select throws_ok($test$select public.prepare_common_library_fact_revision(
 'fa740000-0000-4000-8000-000000000015',current_setting('app.grape')::uuid,repeat('a',64),
 'Synthetic unreviewed fact proposal.')$test$,'23514','Choose a reviewed common fact',
 'An unreviewed fact cannot be staged for publication');
select throws_ok($test$select public.attach_common_library_fact_evidence(current_setting('app.narrative')::uuid,
 'fa740000-0000-4000-8000-000000000012','context')$test$,'23514','Choose an editable fact draft',
 'Reviewed fact sources cannot be modified in place');
select set_config('app.successor',(public.create_common_library_narrative_draft(
 'fa740000-0000-4000-8000-000000000013','producer','fa740000-0000-4000-8000-000000000003',
 'producer_statement','history','Revised synthetic story','fr',null,null,null,null,current_setting('app.narrative')::uuid)->>'revision_id'),true);
select is((public.get_common_library_fact_review(current_setting('app.successor')::uuid)->>'status'),'draft',
 'A reviewed fact can have a separate unpublished revision');
set local request.jwt.claim.sub='fa740000-0000-4000-8000-000000000002';
select throws_ok($test$select public.get_common_library_fact_review(current_setting('app.narrative')::uuid)$test$,
 '42501','An active curator grant for this profile type is required','A non-curator cannot inspect a review fingerprint');
select throws_ok($test$select public.list_common_library_fact_sources(current_setting('app.narrative')::uuid)$test$,
 '42501','An active curator grant for this profile type is required','A non-curator cannot browse curator sources');
select throws_ok($test$select public.remove_common_library_fact_evidence(current_setting('app.narrative')::uuid,
 'fa740000-0000-4000-8000-000000000012','supports')$test$,
 '42501','An active curator grant for this profile type is required','A non-curator cannot remove a shared source');
select throws_ok($test$select public.prepare_common_library_fact_revision(
 'fa740000-0000-4000-8000-000000000016',current_setting('app.narrative')::uuid,current_setting('app.narrative_hash'),
 'Synthetic unauthorized proposal.')$test$,'42501','An active curator grant for this profile type is required',
 'A non-curator cannot prepare a shared fact publication');
select throws_ok($test$select public.preview_common_library_fact_revision(current_setting('app.fact_revision')::uuid)$test$,
 '42501','An active curator grant for this profile type is required','A non-curator cannot inspect a curator publication comparison');
set local request.jwt.claim.sub='fa740000-0000-4000-8000-000000000001';
reset role;
set constraints all immediate;
select is((select count(*) from public.common_library_fact_revisions where created_by='fa740000-0000-4000-8000-000000000001'),5::bigint,
 'Only the successful typed facts and explicit revision exist');
select is((select count(*) from private.common_library_fact_review_decisions d where d.revision_id=current_setting('app.narrative')::uuid),1::bigint,
 'The approval decision is retained once for audit');
select is((select count(*) from private.common_library_fact_version_members m join public.common_library_fact_revisions r on r.id=m.revision_id
 where r.created_by='fa740000-0000-4000-8000-000000000001'),0::bigint,'No prepared fact is attached to a published snapshot');
select is((select count(*) from private.common_library_fact_revision_changes where version_id=current_setting('app.fact_revision')::uuid),1::bigint,
 'Exactly one reviewed fact is staged without copying it');
select is((select status from public.drinking_window_reference_versions where id=current_setting('app.fact_revision')::uuid),'draft',
 'Preparing the fact does not activate the common reference');
select throws_ok($test$select private.materialize_common_library_fact_revision(current_setting('app.fact_revision')::uuid,
 current_setting('app.fact_preview_hash'))$test$,'42501','Fact materialization requires the atomic publication transaction',
 'The manifest builder cannot run outside a guarded transaction');
select set_config('app.common_library_fact_materialization','on',true);
select is((private.materialize_common_library_fact_revision(current_setting('app.fact_revision')::uuid,
 current_setting('app.fact_preview_hash'))->>'member_count')::integer,1,
 'A fact manifest references the selected reviewed fact without copying it');
select is((private.materialize_common_library_fact_revision(current_setting('app.fact_revision')::uuid,
 current_setting('app.fact_preview_hash'))->>'reused')::boolean,true,'A matching materialization retry is idempotent');
select throws_ok($test$select private.materialize_common_library_fact_revision(current_setting('app.fact_revision')::uuid,
 repeat('f',64))$test$,'40001','The fact comparison changed; review it again','A stale comparison cannot be materialized');
select set_config('app.drinking_window_publication','on',true);
select set_config('app.drinking_window_selective_commit','on',true);
select throws_ok($test$update public.drinking_window_reference_versions set status='active',published_at=now()
 where id=current_setting('app.fact_revision')::uuid$test$,'23514','Common fact publication requires the integrated reference workflow',
 'The existing publisher cannot silently omit the staged fact');
insert into public.drinking_window_reference_versions(id,version_number)
 values('fa740000-0000-4000-8000-000000000018',(select max(version_number)+1 from public.drinking_window_reference_versions));
update public.drinking_window_reference_versions set status='active',published_at=now(),content_sha256=repeat('b',64)
 where id='fa740000-0000-4000-8000-000000000018';
set local role authenticated;
select throws_ok($test$select public.prepare_common_library_fact_revision(
 'fa740000-0000-4000-8000-000000000014',current_setting('app.narrative')::uuid,current_setting('app.narrative_hash'),
 'Synthetic selective fact proposal.')$test$,'40001','The published baseline changed; prepare a fresh revision',
 'A prepared fact cannot silently rebase onto a different published reference');
reset role;
update public.drinking_window_reference_versions set status='superseded'
 where id='fa740000-0000-4000-8000-000000000018';
-- Simulate a published baseline only inside this rolled-back synthetic test.
set constraints all deferred;
set local role authenticated;
select set_config('app.unrelated',(public.create_common_library_narrative_draft(
 'fa740000-0000-4000-8000-000000000019','producer','fa740000-0000-4000-8000-000000000003',
 'producer_statement','terroir','Unrelated synthetic terroir','fr')->>'revision_id'),true);
select public.attach_common_library_fact_evidence(current_setting('app.unrelated')::uuid,
 'fa740000-0000-4000-8000-000000000012','supports');
select public.review_common_library_fact(current_setting('app.unrelated')::uuid,
 public.get_common_library_fact_review(current_setting('app.unrelated')::uuid)->>'content_sha256',
 'Synthetic checked unrelated knowledge.');
reset role;
insert into private.common_library_fact_version_members(version_id,revision_id)
 values(current_setting('app.fact_revision')::uuid,current_setting('app.unrelated')::uuid);
alter table public.drinking_window_reference_versions disable trigger common_library_facts_publication_guard;
update public.drinking_window_reference_versions set status='active',published_at=now(),content_sha256=repeat('a',64)
 where id=current_setting('app.fact_revision')::uuid;
alter table public.drinking_window_reference_versions enable trigger common_library_facts_publication_guard;
set local role authenticated;
select is((public.attach_common_library_fact_evidence(current_setting('app.successor')::uuid,
 'fa740000-0000-4000-8000-000000000012','supports')->>'published')::boolean,false,
 'A correction links an existing source without changing the published fact');
select set_config('app.successor_hash',public.get_common_library_fact_review(current_setting('app.successor')::uuid)->>'content_sha256',true);
select is((public.review_common_library_fact(current_setting('app.successor')::uuid,current_setting('app.successor_hash'),
 'Synthetic checked corrected information.')->>'reviewed')::boolean,true,'A corrected fact can be reviewed');
select set_config('app.correction_revision',(public.prepare_common_library_fact_revision(
 'fa740000-0000-4000-8000-000000000017',current_setting('app.successor')::uuid,current_setting('app.successor_hash'),
 'Synthetic correction to a published fact.')->>'version_id'),true);
select set_config('app.correction_hash',public.preview_common_library_fact_revision(current_setting('app.correction_revision')::uuid)->>'content_sha256',true);
reset role;
select is((select action from private.common_library_fact_revision_changes where version_id=current_setting('app.correction_revision')::uuid),
 'modify','A correction explicitly refers to the published predecessor');
select is((select previous_revision_id from private.common_library_fact_revision_changes where version_id=current_setting('app.correction_revision')::uuid),
 current_setting('app.narrative')::uuid,'The original published fact is retained by reference');
select is((select status from public.drinking_window_reference_versions where id=current_setting('app.fact_revision')::uuid),
 'active','Preparing a correction does not change the active synthetic baseline');
select is((private.materialize_common_library_fact_revision(current_setting('app.correction_revision')::uuid,
 current_setting('app.correction_hash'))->>'member_count')::integer,2,'A correction retains unrelated facts in the prepared manifest');
select ok(exists(select 1 from private.common_library_fact_version_members where version_id=current_setting('app.correction_revision')::uuid
 and revision_id=current_setting('app.unrelated')::uuid)
 and exists(select 1 from private.common_library_fact_version_members where version_id=current_setting('app.correction_revision')::uuid
 and revision_id=current_setting('app.successor')::uuid)
 and not exists(select 1 from private.common_library_fact_version_members where version_id=current_setting('app.correction_revision')::uuid
 and revision_id=current_setting('app.narrative')::uuid),
 'The manifest replaces only the selected predecessor and preserves the unrelated fact');
select is((select status from public.drinking_window_reference_versions where id=current_setting('app.correction_revision')::uuid),
 'draft','Materialization alone never publishes the correction');
select is((select subject_sha256 from private.common_library_fact_member_hashes
 where version_id=current_setting('app.fact_revision')::uuid and revision_id=current_setting('app.unrelated')::uuid),
 private.common_library_fact_review_fingerprint(current_setting('app.unrelated')::uuid),
 'The baseline retains the original source and fact fingerprint');
update public.enrichment_source_policies set display_right='prohibited' where id='fa740000-0000-4000-8000-000000000011';
set local role authenticated;
select ok((public.preview_common_library_fact_revision(current_setting('app.correction_revision')::uuid)->'issues') @>
 jsonb_build_array(jsonb_build_object('code','baseline_fact_changed','revision_id',current_setting('app.unrelated')::uuid)),
 'A changed source on an unrelated published fact blocks an incomplete restoration or release');
reset role;
update public.enrichment_source_policies set display_right='allowed' where id='fa740000-0000-4000-8000-000000000011';
-- A cuvée's producer relationship can change after a proposal was prepared.
-- Its comparison must become stale instead of publishing under the wrong domain.
insert into public.wine_reference_entities(id,entity_type) values
 ('fa740000-0000-4000-8000-000000000020','producer'),('fa740000-0000-4000-8000-000000000021','product');
insert into public.wine_reference_producers(id,canonical_name) values ('fa740000-0000-4000-8000-000000000020','Second synthetic producer');
insert into public.wine_reference_products(id,producer_id,canonical_name)
 values('fa740000-0000-4000-8000-000000000021','fa740000-0000-4000-8000-000000000003','Synthetic cuvee');
insert into public.enrichment_evidence(id,source_id,source_policy_id,source_record_url,content_mode,claim_type,scope_level,product_id,
 review_status,reviewed_by,reviewed_at) values ('fa740000-0000-4000-8000-000000000022',
 'fa740000-0000-4000-8000-000000000010','fa740000-0000-4000-8000-000000000011','https://example.invalid/cuvee',
 'pointer-only','cuvee-site','product','fa740000-0000-4000-8000-000000000021','reviewed',
 'fa740000-0000-4000-8000-000000000001',now());
set local role authenticated;
select set_config('app.product_fact',(public.create_common_library_narrative_draft(
 'fa740000-0000-4000-8000-000000000023','product','fa740000-0000-4000-8000-000000000021',
 'documented_fact','terroir','Synthetic cuvee terroir','fr')->>'revision_id'),true);
select public.attach_common_library_fact_evidence(current_setting('app.product_fact')::uuid,
 'fa740000-0000-4000-8000-000000000022','supports');
select set_config('app.product_hash',public.get_common_library_fact_review(current_setting('app.product_fact')::uuid)->>'content_sha256',true);
select public.review_common_library_fact(current_setting('app.product_fact')::uuid,current_setting('app.product_hash'),
 'Synthetic checked cuvee knowledge.');
select set_config('app.product_revision',(public.prepare_common_library_fact_revision(
 'fa740000-0000-4000-8000-000000000024',current_setting('app.product_fact')::uuid,current_setting('app.product_hash'),
 'Synthetic producer profile change.')->>'version_id'),true);
select set_config('app.product_preview_hash',public.preview_common_library_fact_revision(current_setting('app.product_revision')::uuid)->>'content_sha256',true);
select is((public.preview_common_library_fact_revision(current_setting('app.product_revision')::uuid)->>'profile_id')::uuid,
 'fa740000-0000-4000-8000-000000000003'::uuid,'A cuvee contribution is scoped to its canonical producer');
reset role;
update public.wine_reference_products set producer_id='fa740000-0000-4000-8000-000000000020'
 where id='fa740000-0000-4000-8000-000000000021';
set local role authenticated;
select ok((public.preview_common_library_fact_revision(current_setting('app.product_revision')::uuid)->'issues') @>
 jsonb_build_array(jsonb_build_object('code','candidate_scope_changed','revision_id',current_setting('app.product_fact')::uuid)),
 'Changing a cuvee producer blocks publication under the old identity');
select isnt(public.preview_common_library_fact_revision(current_setting('app.product_revision')::uuid)->>'content_sha256',
 current_setting('app.product_preview_hash'),'Changing the canonical producer invalidates the comparison');
reset role;
select throws_ok($test$select private.materialize_common_library_fact_revision(current_setting('app.product_revision')::uuid,
 current_setting('app.product_preview_hash'))$test$,'40001','The fact comparison changed; review it again',
 'A stale canonical scope cannot be materialized');
-- Simulate two previously published synthetic versions to exercise a
-- restoration comparison. Trigger changes and all fixture rows roll back.
insert into private.drinking_window_publications(version_id,content_sha256,reviewed_household_count)
 values(current_setting('app.fact_revision')::uuid,repeat('a',64),0);
alter table public.drinking_window_reference_versions disable trigger common_library_facts_publication_guard;
update public.drinking_window_reference_versions set status='superseded' where id=current_setting('app.fact_revision')::uuid;
update public.drinking_window_reference_versions set status='active',published_at=now(),content_sha256=repeat('c',64)
 where id=current_setting('app.correction_revision')::uuid;
alter table public.drinking_window_reference_versions enable trigger common_library_facts_publication_guard;
insert into private.drinking_window_publications(version_id,replaced_version_id,content_sha256,reviewed_household_count)
 values(current_setting('app.correction_revision')::uuid,current_setting('app.fact_revision')::uuid,repeat('c',64),0);
set local role authenticated;
select set_config('app.restore_revision',(public.prepare_common_library_restore(
 'fa740000-0000-4000-8000-000000000025',current_setting('app.fact_revision')::uuid,
 'Synthetic restore of the earlier reference.')->>'version_id'),true);
select is((public.preview_common_library_fact_restore(current_setting('app.restore_revision')::uuid)->'fact_summary'->>'corrections')::integer,
 1,'The restore comparison identifies the selected fact correction');
select is((public.preview_common_library_fact_restore(current_setting('app.restore_revision')::uuid)->'fact_summary'->>'unchanged')::integer,
 1,'The restore comparison preserves the unrelated fact');
select is((public.preview_common_library_fact_restore(current_setting('app.restore_revision')::uuid)->'fact_changes'->0->'target'->'narrative'->>'history_text'),
 'Synthetic story','The restore comparison shows the exact historical fact');
select is(jsonb_array_length(public.preview_common_library_fact_restore(current_setting('app.restore_revision')::uuid)->'issues'),0,
 'A valid synthetic historical reference has no restore comparison issues');
select is((public.preview_common_library_fact_restore(current_setting('app.restore_revision')::uuid)->>'publication_ready')::boolean,false,
 'A restore comparison does not enable publication');
select set_config('app.restore_hash',public.preview_common_library_fact_restore(current_setting('app.restore_revision')::uuid)->>'content_sha256',true);
reset role;
select set_config('app.common_library_fact_materialization','off',true);
select throws_ok($test$select private.materialize_common_library_fact_restore(current_setting('app.restore_revision')::uuid,
 current_setting('app.restore_hash'))$test$,'42501','Fact materialization requires the atomic publication transaction',
 'Restore materialization requires the guarded transaction');
select set_config('app.common_library_fact_materialization','on',true);
select is((private.materialize_common_library_fact_restore(current_setting('app.restore_revision')::uuid,
 current_setting('app.restore_hash'))->>'member_count')::integer,2,'A restore manifest references the complete historical fact set');
select is((private.materialize_common_library_fact_restore(current_setting('app.restore_revision')::uuid,
 current_setting('app.restore_hash'))->>'reused')::boolean,true,'A restore manifest retry is idempotent');
select ok(exists(select 1 from private.common_library_fact_version_members where version_id=current_setting('app.restore_revision')::uuid
 and revision_id=current_setting('app.narrative')::uuid)
 and exists(select 1 from private.common_library_fact_version_members where version_id=current_setting('app.restore_revision')::uuid
 and revision_id=current_setting('app.unrelated')::uuid)
 and not exists(select 1 from private.common_library_fact_version_members where version_id=current_setting('app.restore_revision')::uuid
 and revision_id=current_setting('app.successor')::uuid),'The restore manifest matches the earlier version without copying facts');
select is((select status from public.drinking_window_reference_versions where id=current_setting('app.restore_revision')::uuid),
 'draft','A prepared restoration never activates itself');
set local role authenticated;
set local request.jwt.claim.sub='fa740000-0000-4000-8000-000000000002';
select throws_ok($test$select public.preview_common_library_fact_restore(current_setting('app.restore_revision')::uuid)$test$,
 '42501','An active curator grant for this profile type is required','A non-curator cannot inspect the restore comparison');
set local request.jwt.claim.sub='fa740000-0000-4000-8000-000000000001';
reset role;
update public.enrichment_source_policies set display_right='prohibited' where id='fa740000-0000-4000-8000-000000000011';
set local role authenticated;
select ok((public.preview_common_library_fact_restore(current_setting('app.restore_revision')::uuid)->'issues') @>
 jsonb_build_array(jsonb_build_object('code','target_source_unavailable','revision_id',current_setting('app.narrative')::uuid)),
 'Restoration flags unavailable historical source rights');
select isnt(public.preview_common_library_fact_restore(current_setting('app.restore_revision')::uuid)->>'content_sha256',
 current_setting('app.restore_hash'),'Changed historical source rights invalidate a restore comparison');
reset role;
select * from finish();
rollback;
