begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
insert into auth.users(id,email) values ('fa750000-0000-4000-8000-000000000001','curator@example.test'),
 ('fa750000-0000-4000-8000-000000000002','member@example.test');
insert into public.enrichment_curator_eligibilities(user_id,display_name,profile_scopes,rationale,granted_by)
 values('fa750000-0000-4000-8000-000000000001','Synthetic curator',array['drinking-window'],
 'Exercise atomic releases in a rolled-back test.','database-test');
insert into public.wine_reference_entities(id,entity_type) values('fa750000-0000-4000-8000-000000000003','producer');
insert into public.wine_reference_producers(id,canonical_name) values('fa750000-0000-4000-8000-000000000003','Synthetic producer');
-- Historical reviewed research remains available to its existing reader;
-- it is not silently promoted into the new library or conflated with a
-- curator-approved fact merely because it has the same canonical subject.
insert into public.wine_reference_entities(id,entity_type) values('fa750000-0000-4000-8000-000000000020','product');
insert into public.wine_reference_products(id,producer_id,canonical_name)
 values('fa750000-0000-4000-8000-000000000020','fa750000-0000-4000-8000-000000000003','Synthetic cuvée');
insert into public.households(id,name) values('fa750000-0000-4000-8000-000000000021','Synthetic household');
insert into public.household_members(household_id,user_id,role)
 values('fa750000-0000-4000-8000-000000000021','fa750000-0000-4000-8000-000000000002','owner');
insert into public.wines(id,household_id,producer,cuvee,wine_reference_type,wine_reference_id)
 values('fa750000-0000-4000-8000-000000000022','fa750000-0000-4000-8000-000000000021',
 'Synthetic producer','Synthetic cuvée','product','fa750000-0000-4000-8000-000000000020');
insert into public.enrichment_research_cases(id,subject_key,subject_type,gap_type,claim_type,field_name,subject_snapshot,product_id)
 values('fa750000-0000-4000-8000-000000000023','synthetic-legacy-grapes','fact','fact-grapes','cuvee-site','grapes','{}',
 'fa750000-0000-4000-8000-000000000020');
insert into public.enrichment_research_drafts(id,case_id,revision,proposal_kind,proposal,rationale,confidence,synthesis_model)
 values('fa750000-0000-4000-8000-000000000024','fa750000-0000-4000-8000-000000000023',1,'fact','{}',
 'Synthetic reviewed research. ',0.8,'synthetic');
insert into public.enrichment_researched_fact_claims(id,draft_id,product_id,field_name,claim_value,rationale,confidence,reviewed_by,reviewed_at)
 values('fa750000-0000-4000-8000-000000000025','fa750000-0000-4000-8000-000000000024',
 'fa750000-0000-4000-8000-000000000020','grapes','["Synthetic grape"]','Synthetic reviewed research.',0.8,
 'fa750000-0000-4000-8000-000000000002',now());
insert into public.enrichment_sources(id,source_key,source_name,source_kind)
 values('fa750000-0000-4000-8000-000000000004','synthetic-atomic-source','Synthetic source','producer');
insert into public.enrichment_source_policies(id,source_id,policy_version,effective_from,status,terms_checked_on,evidence_url,
 display_right,normalized_storage_right,raw_payload_storage_right,offline_sync_right,retention_right,cross_household_reuse_right)
 values('fa750000-0000-4000-8000-000000000005','fa750000-0000-4000-8000-000000000004',1,current_date,'reviewed',current_date,
 'https://example.invalid/terms','allowed','allowed','prohibited','prohibited','allowed','allowed');
insert into public.enrichment_evidence(id,source_id,source_policy_id,source_record_url,content_mode,claim_type,scope_level,producer_id,
 review_status,reviewed_by,reviewed_at) values('fa750000-0000-4000-8000-000000000006','fa750000-0000-4000-8000-000000000004',
 'fa750000-0000-4000-8000-000000000005','https://example.invalid/producer','pointer-only','producer-style','producer',
 'fa750000-0000-4000-8000-000000000003','reviewed','fa750000-0000-4000-8000-000000000001',now());
insert into public.enrichment_evidence(id,source_id,source_policy_id,source_record_url,content_mode,claim_type,scope_level,product_id,
 review_status,reviewed_by,reviewed_at) values('fa750000-0000-4000-8000-000000000026','fa750000-0000-4000-8000-000000000004',
 'fa750000-0000-4000-8000-000000000005','https://example.invalid/cuvee','pointer-only','cuvee-site','product',
 'fa750000-0000-4000-8000-000000000020','reviewed','fa750000-0000-4000-8000-000000000002',now());
insert into public.enrichment_researched_fact_claim_evidence(claim_id,evidence_id)
 values('fa750000-0000-4000-8000-000000000025','fa750000-0000-4000-8000-000000000026');
update private.drinking_window_runtime_switch set enabled=false,version_id=null where singleton;
select set_config('app.initial_active',coalesce((select id::text from public.drinking_window_reference_versions where status='active'),''),true);
select set_config('app.initial_fact_count',(select count(*)::text from private.common_library_fact_version_members m
 join public.drinking_window_reference_versions v on v.id=m.version_id and v.status='active'),true);
set local role authenticated;
set local request.jwt.claim.sub='fa750000-0000-4000-8000-000000000001';
select throws_ok($test$select public.get_researched_wine_fact_suggestions('fa750000-0000-4000-8000-000000000022')$test$,
 '42501','Wine does not belong to this household','Even a curator cannot inspect another household wine through the legacy reader');
set local request.jwt.claim.sub='fa750000-0000-4000-8000-000000000002';
select is(public.get_researched_wine_fact_suggestions('fa750000-0000-4000-8000-000000000022')->'values'->'grape_composition',
 '["Synthetic grape"]'::jsonb,'The existing household reader still returns the historical reviewed claim');
select is(public.get_researched_wine_fact_suggestions('fa750000-0000-4000-8000-000000000022')->'sources'->0->>'url',
 'https://example.invalid/cuvee','The existing reader retains the historical source');
-- Both source selection and source display respect current, independent rights.
reset role;
insert into public.enrichment_sources(id,source_key,source_name,source_kind)
 values('fa750000-0000-4000-8000-000000000027','synthetic-independent-fact-source','Independent synthetic source','producer');
insert into public.enrichment_source_policies(id,source_id,policy_version,effective_from,status,terms_checked_on,evidence_url,
 display_right,normalized_storage_right,raw_payload_storage_right,offline_sync_right,retention_right,cross_household_reuse_right)
 values('fa750000-0000-4000-8000-000000000028','fa750000-0000-4000-8000-000000000027',1,current_date,'reviewed',current_date,
 'https://example.invalid/independent-terms','allowed','allowed','prohibited','prohibited','allowed','allowed');
insert into public.enrichment_evidence(id,source_id,source_policy_id,source_record_url,content_mode,claim_type,scope_level,product_id,
 review_status,reviewed_by,reviewed_at) values('fa750000-0000-4000-8000-000000000029','fa750000-0000-4000-8000-000000000027',
 'fa750000-0000-4000-8000-000000000028','https://example.invalid/independent','pointer-only','cuvee-site','product',
 'fa750000-0000-4000-8000-000000000020','reviewed','fa750000-0000-4000-8000-000000000002',now());
insert into public.enrichment_researched_fact_claim_evidence(claim_id,evidence_id)
 values('fa750000-0000-4000-8000-000000000025','fa750000-0000-4000-8000-000000000029');
update public.enrichment_source_policies set display_right='prohibited' where id='fa750000-0000-4000-8000-000000000005';
set local role authenticated;
select is(public.get_researched_wine_fact_suggestions('fa750000-0000-4000-8000-000000000022')->'values'->'grape_composition',
 '["Synthetic grape"]'::jsonb,'An independently authorized source preserves the researched fact');
select is(public.get_researched_wine_fact_suggestions('fa750000-0000-4000-8000-000000000022')->'sources'->0->>'url',
 'https://example.invalid/independent','A withdrawn source is not included in attribution');
select is(jsonb_array_length(public.get_researched_wine_fact_suggestions('fa750000-0000-4000-8000-000000000022')->'sources'),1,
 'Only currently permitted source links remain');
reset role;
update public.enrichment_source_policies set cross_household_reuse_right='prohibited' where id='fa750000-0000-4000-8000-000000000028';
set local role authenticated;
select is(public.get_researched_wine_fact_suggestions('fa750000-0000-4000-8000-000000000022')->>'status',
 'unavailable','The claim disappears when no independent support remains authorized');
reset role;
update public.enrichment_source_policies set display_right='allowed' where id='fa750000-0000-4000-8000-000000000005';
set local role authenticated;
select is(public.get_researched_wine_fact_suggestions('fa750000-0000-4000-8000-000000000022')->'sources'->0->>'url',
 'https://example.invalid/cuvee','Restoring one permission restores just that source');
select is(jsonb_array_length(public.get_published_common_library_facts('product','fa750000-0000-4000-8000-000000000020',50,0)->'items'),
 0,'A legacy claim is not automatically exposed as an approved common library fact');
set local request.jwt.claim.sub='fa750000-0000-4000-8000-000000000001';
select set_config('app.first_fact',(public.create_common_library_narrative_draft('fa750000-0000-4000-8000-000000000010',
 'producer','fa750000-0000-4000-8000-000000000003','producer_statement','history','Synthetic first history','fr')->>'revision_id'),true);
select ok((public.get_common_library_work_queue(0,50)->'items') @> jsonb_build_array(jsonb_build_object(
 'id',current_setting('app.first_fact')::uuid,'kind','producer','subject_id','fa750000-0000-4000-8000-000000000003'::uuid,'has_support',false)),
 'An unpublished fact without a source appears in the curator work list');
set local request.jwt.claim.sub='fa750000-0000-4000-8000-000000000002';
select throws_ok($test$select public.get_common_library_work_queue(0,50)$test$,'42501',
 'An active curator grant for this profile type is required','The common work list is not accessible to a regular user');
set local request.jwt.claim.sub='fa750000-0000-4000-8000-000000000001';
select public.attach_common_library_fact_evidence(current_setting('app.first_fact')::uuid,'fa750000-0000-4000-8000-000000000006','supports');
select ok((public.get_common_library_work_queue(0,50)->'items') @> jsonb_build_array(jsonb_build_object(
 'id',current_setting('app.first_fact')::uuid,'has_support',true)), 'An attached source is reported without approving the fact');
select set_config('app.first_fact_hash',public.get_common_library_fact_review(current_setting('app.first_fact')::uuid)->>'content_sha256',true);
select public.review_common_library_fact(current_setting('app.first_fact')::uuid,current_setting('app.first_fact_hash'),'Synthetic source checked carefully.');
select ok(not ((public.get_common_library_work_queue(0,50)->'items') @> jsonb_build_array(jsonb_build_object(
 'id',current_setting('app.first_fact')::uuid))), 'Reviewed information leaves the work list');
select set_config('app.first_version',(public.prepare_common_library_fact_revision('fa750000-0000-4000-8000-000000000011',
 current_setting('app.first_fact')::uuid,current_setting('app.first_fact_hash'),'Add synthetic history to common reference.')->>'version_id'),true);
select ok((public.get_common_library_selective_revisions()->'items') @> jsonb_build_array(
 jsonb_build_object('version_id',current_setting('app.first_version')::uuid,'revision_type','fact','change_count',1)),
 'The application identifies a prepared fact revision and its change count');
select set_config('app.first_preview',public.preview_common_library_fact_revision(current_setting('app.first_version')::uuid)->>'content_sha256',true);
select is(jsonb_array_length(public.preview_common_library_fact_revision(current_setting('app.first_version')::uuid)->'issues'),0,'First synthetic release has no blockers');
select is(public.preview_common_library_fact_revision(current_setting('app.first_version')::uuid)->'changes'->0->'candidate'->>'subject_name',
 'Synthetic producer','The comparison shows the canonical subject to the curator');
select set_config('app.first_check',(public.check_common_library_fact_revision(current_setting('app.first_version')::uuid,
 current_setting('app.first_preview'))->>'check_id'),true);
select set_config('app.competing_version',(public.prepare_common_library_fact_revision('fa750000-0000-4000-8000-000000000017',
 current_setting('app.first_fact')::uuid,current_setting('app.first_fact_hash'),'Competing synthetic reference proposal.')->>'version_id'),true);
select set_config('app.competing_preview',public.preview_common_library_fact_revision(current_setting('app.competing_version')::uuid)->>'content_sha256',true);
select set_config('app.competing_check',(public.check_common_library_fact_revision(current_setting('app.competing_version')::uuid,
 current_setting('app.competing_preview'))->>'check_id'),true);
set local request.jwt.claim.sub='fa750000-0000-4000-8000-000000000002';
select throws_ok($test$select public.publish_common_library_fact_revision(current_setting('app.first_version')::uuid,
 current_setting('app.first_preview'),current_setting('app.first_check')::uuid)$test$,'42501',
 'An active curator grant for this profile type is required','A non-curator cannot publish a common reference');
set local request.jwt.claim.sub='fa750000-0000-4000-8000-000000000001';
select throws_ok($test$select public.publish_common_library_fact_revision(current_setting('app.first_version')::uuid,
 repeat('f',64),current_setting('app.first_check')::uuid)$test$,'40001','The comparison changed; review it again',
 'A stale fingerprint cannot be published');
reset role;
select ok(not has_table_privilege('authenticated','private.common_library_fact_publications','insert')
 and not has_table_privilege('service_role','private.common_library_fact_publications','insert')
 and not has_function_privilege('anon','public.publish_common_library_fact_revision(uuid,text,uuid)','execute'),
 'Untrusted roles cannot insert publication records or invoke publication anonymously');
select ok(not has_function_privilege('anon','public.get_published_common_library_facts(text,uuid,integer,integer)','execute')
 and not has_table_privilege('authenticated','public.common_library_fact_revisions','select'),
 'Anonymous callers and direct fact-table reads remain denied');
select set_config('app.common_library_fact_publication','on',true);
select set_config('app.drinking_window_selective_commit','on',true);
select set_config('app.drinking_window_publication','on',true);
select throws_ok($test$update public.drinking_window_reference_versions set status='active',published_at=now(),content_sha256=repeat('a',64)
 where id=current_setting('app.first_version')::uuid$test$,'23514','Common fact publication requires the integrated reference workflow',
 'Transaction flags alone cannot bypass the combined-manifest guard');
select set_config('app.common_library_fact_publication','off',true);
select set_config('app.drinking_window_selective_commit','off',true);
select set_config('app.drinking_window_publication','off',true);
update public.enrichment_source_policies set display_right='prohibited' where id='fa750000-0000-4000-8000-000000000005';
set local role authenticated;
select throws_ok($test$select public.publish_common_library_fact_revision(current_setting('app.first_version')::uuid,
 current_setting('app.first_preview'),current_setting('app.first_check')::uuid)$test$,'40001','The comparison changed; review it again',
 'A source rights change after the check prevents publication');
reset role;
update public.enrichment_source_policies set display_right='allowed' where id='fa750000-0000-4000-8000-000000000005';
-- A deliberately injected failure after the status switch proves that the
-- manifest, publication audit and activation roll back together.
create function pg_temp.reject_synthetic_activation() returns trigger language plpgsql as $$
begin if new.id=current_setting('app.first_version')::uuid and new.status='active' then
  raise exception using errcode='P0001',message='Synthetic activation failure'; end if; return new; end $$;
create trigger synthetic_activation_failure after update on public.drinking_window_reference_versions
 for each row execute function pg_temp.reject_synthetic_activation();
set local role authenticated;
select throws_ok($test$select public.publish_common_library_fact_revision(current_setting('app.first_version')::uuid,
 current_setting('app.first_preview'),current_setting('app.first_check')::uuid)$test$,'P0001','Synthetic activation failure',
 'An activation failure aborts the whole publication');
reset role;
select is((select status from public.drinking_window_reference_versions where id=current_setting('app.first_version')::uuid),'draft',
 'A failed publication leaves its version in preparation');
select is((select count(*) from private.common_library_fact_version_members where version_id=current_setting('app.first_version')::uuid),0::bigint,
 'A failed publication leaves no partial fact manifest');
select is((select count(*) from private.common_library_fact_publications where version_id=current_setting('app.first_version')::uuid),0::bigint,
 'A failed publication leaves no publication record');
drop trigger synthetic_activation_failure on public.drinking_window_reference_versions;
set local role authenticated;
select is((public.publish_common_library_fact_revision(current_setting('app.first_version')::uuid,
 current_setting('app.first_preview'),current_setting('app.first_check')::uuid)->>'reused')::boolean,false,
 'A curator can atomically publish a checked synthetic fact');
set local request.jwt.claim.sub='fa750000-0000-4000-8000-000000000002';
select is(public.get_researched_wine_fact_suggestions('fa750000-0000-4000-8000-000000000022')->'values'->'grape_composition',
 '["Synthetic grape"]'::jsonb,'A common reference publication does not erase historical research suggestions');
select is(public.get_researched_wine_fact_suggestions('fa750000-0000-4000-8000-000000000022')->'sources'->0->>'url',
 'https://example.invalid/cuvee','A common reference publication preserves the legacy source link');
select is(jsonb_array_length(public.get_published_common_library_facts('product','fa750000-0000-4000-8000-000000000020',50,0)->'items'),
 0,'Publication of a different common fact does not promote the legacy claim');
set local request.jwt.claim.sub='fa750000-0000-4000-8000-000000000001';
select is((public.publish_common_library_fact_revision(current_setting('app.first_version')::uuid,
 current_setting('app.first_preview'),current_setting('app.first_check')::uuid)->>'reused')::boolean,true,
 'Retrying the same current publication is idempotent');
select throws_ok($test$select public.publish_common_library_fact_revision(current_setting('app.competing_version')::uuid,
 current_setting('app.competing_preview'),current_setting('app.competing_check')::uuid)$test$,'23514',
 'A current successful reference check is required','A competing revision cannot silently overwrite a changed baseline');
reset role;
select is((select enabled from private.drinking_window_runtime_switch where singleton),false,
 'Publishing knowledge does not activate a disabled drinking-window engine');
select is((select count(*) from private.common_library_fact_version_members where version_id=current_setting('app.first_version')::uuid),current_setting('app.initial_fact_count')::bigint+1,
 'The first common version contains exactly its selected fact');
set local role authenticated;
set local request.jwt.claim.sub='fa750000-0000-4000-8000-000000000002';
select ok((public.get_published_common_library_facts('producer','fa750000-0000-4000-8000-000000000003',50,0)->'items') @>
 jsonb_build_array(jsonb_build_object('id',current_setting('app.first_fact')::uuid,'origin','producer_statement',
 'narrative',jsonb_build_object('history','Synthetic first history'))),
 'An ordinary user can read reviewed published common knowledge independently of any cellar');
set local request.jwt.claim.sub='fa750000-0000-4000-8000-000000000001';
reset role;
update private.drinking_window_runtime_switch set enabled=true,version_id=current_setting('app.first_version')::uuid where singleton;
set local role authenticated;
select set_config('app.other_fact',(public.create_common_library_narrative_draft('fa750000-0000-4000-8000-000000000012',
 'producer','fa750000-0000-4000-8000-000000000003','producer_statement','terroir','Synthetic unrelated terroir','fr')->>'revision_id'),true);
select public.attach_common_library_fact_evidence(current_setting('app.other_fact')::uuid,'fa750000-0000-4000-8000-000000000006','supports');
select set_config('app.other_hash',public.get_common_library_fact_review(current_setting('app.other_fact')::uuid)->>'content_sha256',true);
select public.review_common_library_fact(current_setting('app.other_fact')::uuid,current_setting('app.other_hash'),'Synthetic source checked carefully.');
select set_config('app.second_version',(public.prepare_common_library_fact_revision('fa750000-0000-4000-8000-000000000013',
 current_setting('app.other_fact')::uuid,current_setting('app.other_hash'),'Add synthetic unrelated terroir.')->>'version_id'),true);
select set_config('app.second_preview',public.preview_common_library_fact_revision(current_setting('app.second_version')::uuid)->>'content_sha256',true);
select is((public.preview_common_library_fact_revision(current_setting('app.second_version')::uuid)->'fact_summary'->>'additions')::integer,
 1,'The fact release comparison reports the selected addition');
select is((public.preview_common_library_fact_revision(current_setting('app.second_version')::uuid)->'fact_summary'->>'unchanged')::integer,
 current_setting('app.initial_fact_count')::integer+1,'The fact release comparison counts the preserved information');
select set_config('app.second_check',(public.check_common_library_fact_revision(current_setting('app.second_version')::uuid,
 current_setting('app.second_preview'))->>'check_id'),true);
select public.publish_common_library_fact_revision(current_setting('app.second_version')::uuid,current_setting('app.second_preview'),current_setting('app.second_check')::uuid);
reset role;
select is((select count(*) from private.common_library_fact_version_members where version_id=current_setting('app.second_version')::uuid),current_setting('app.initial_fact_count')::bigint+2,
 'A second release preserves the existing fact and adds only the selected one');
select ok((select enabled and version_id=current_setting('app.second_version')::uuid from private.drinking_window_runtime_switch where singleton),
 'An already enabled engine follows the complete new reference');
select set_config('app.window_revision',(private.prepare_drinking_window_revision('fa750000-0000-4000-8000-000000000018',
 'producer','fa750000-0000-4000-8000-000000000003')->>'version_id'),true);
select set_config('app.window_preview',private.drinking_window_revision_fingerprint(current_setting('app.window_revision')::uuid),true);
update public.enrichment_source_policies set display_right='prohibited' where id='fa750000-0000-4000-8000-000000000005';
set local role authenticated;
set local request.jwt.claim.sub='fa750000-0000-4000-8000-000000000002';
select is((public.get_published_common_library_facts('producer','fa750000-0000-4000-8000-000000000003',50,0)->>'unavailable_count')::integer,
 2,'Published facts with changed source rights are withheld rather than exposed');
set local request.jwt.claim.sub='fa750000-0000-4000-8000-000000000001';
reset role;
select isnt(private.drinking_window_revision_fingerprint(current_setting('app.window_revision')::uuid),current_setting('app.window_preview'),
 'Changing a published fact source invalidates a later window comparison');
select ok(exists(select 1 from private.drinking_window_snapshot_issues(current_setting('app.window_revision')::uuid)
 where issue_code='fact_source_unavailable' and reference_row_id=current_setting('app.other_fact')::uuid),
 'A window-only release detects a published fact whose source is no longer reusable');
update public.enrichment_source_policies set display_right='allowed' where id='fa750000-0000-4000-8000-000000000005';
update private.drinking_window_runtime_switch set enabled=false,version_id=null where singleton;
set local role authenticated;
select set_config('app.corrected_fact',(public.create_common_library_narrative_draft('fa750000-0000-4000-8000-000000000014',
 'producer','fa750000-0000-4000-8000-000000000003','producer_statement','history','Synthetic corrected history','fr',
 null,null,null,null,current_setting('app.first_fact')::uuid)->>'revision_id'),true);
select public.attach_common_library_fact_evidence(current_setting('app.corrected_fact')::uuid,'fa750000-0000-4000-8000-000000000006','supports');
select set_config('app.corrected_hash',public.get_common_library_fact_review(current_setting('app.corrected_fact')::uuid)->>'content_sha256',true);
select public.review_common_library_fact(current_setting('app.corrected_fact')::uuid,current_setting('app.corrected_hash'),'Synthetic correction checked carefully.');
set local request.jwt.claim.sub='fa750000-0000-4000-8000-000000000002';
select ok(not ((public.get_published_common_library_facts('producer','fa750000-0000-4000-8000-000000000003',50,0)->'items') @>
 jsonb_build_array(jsonb_build_object('id',current_setting('app.corrected_fact')::uuid))),
 'A reviewed but unpublished correction is never returned as common knowledge');
set local request.jwt.claim.sub='fa750000-0000-4000-8000-000000000001';
select set_config('app.third_version',(public.prepare_common_library_fact_revision('fa750000-0000-4000-8000-000000000015',
 current_setting('app.corrected_fact')::uuid,current_setting('app.corrected_hash'),'Correct synthetic published history.')->>'version_id'),true);
select set_config('app.third_preview',public.preview_common_library_fact_revision(current_setting('app.third_version')::uuid)->>'content_sha256',true);
select is((public.preview_common_library_fact_revision(current_setting('app.third_version')::uuid)->'fact_summary'->>'corrections')::integer,
 1,'The fact release comparison distinguishes a correction');
select set_config('app.third_check',(public.check_common_library_fact_revision(current_setting('app.third_version')::uuid,
 current_setting('app.third_preview'))->>'check_id'),true);
select public.publish_common_library_fact_revision(current_setting('app.third_version')::uuid,current_setting('app.third_preview'),current_setting('app.third_check')::uuid);
reset role;
select ok(exists(select 1 from private.common_library_fact_version_members where version_id=current_setting('app.third_version')::uuid and revision_id=current_setting('app.corrected_fact')::uuid)
 and exists(select 1 from private.common_library_fact_version_members where version_id=current_setting('app.third_version')::uuid and revision_id=current_setting('app.other_fact')::uuid)
 and not exists(select 1 from private.common_library_fact_version_members where version_id=current_setting('app.third_version')::uuid and revision_id=current_setting('app.first_fact')::uuid),
 'A correction replaces only its predecessor and preserves the other fact');
select ok(exists(select 1 from private.common_library_fact_version_members where version_id=current_setting('app.second_version')::uuid and revision_id=current_setting('app.first_fact')::uuid),
 'The earlier published version still references its original fact');
select set_config('app.restore_plan_count',(select count(*)::text from private.drinking_window_restore_plans),true);
set local role authenticated;
select is((public.compare_common_library_versions(current_setting('app.second_version')::uuid)->'fact_summary'->>'corrections')::integer,1,
 'Published versions can be compared before preparing a restore');
select is((public.compare_common_library_versions(current_setting('app.second_version')::uuid)->'fact_summary'->>'unchanged')::integer,current_setting('app.initial_fact_count')::integer+1,
 'Read-only comparison preserves and reports unrelated facts');
set local request.jwt.claim.sub='fa750000-0000-4000-8000-000000000002';
select throws_ok($test$select public.compare_common_library_versions(current_setting('app.second_version')::uuid)$test$,
 '42501','An active curator grant for this profile type is required','A non-curator cannot compare publication history');
set local request.jwt.claim.sub='fa750000-0000-4000-8000-000000000001';
reset role;
select is((select count(*) from private.drinking_window_restore_plans),current_setting('app.restore_plan_count')::bigint,
 'Read-only comparison does not create a restore plan');
set local role authenticated;
select ok(not ((public.get_common_library_subject_facts('producer','fa750000-0000-4000-8000-000000000003',50,0)->'items') @>
 jsonb_build_array(jsonb_build_object('id',current_setting('app.first_fact')::uuid)))
 and ((public.get_common_library_subject_facts('producer','fa750000-0000-4000-8000-000000000003',50,0)->'items') @>
 jsonb_build_array(jsonb_build_object('id',current_setting('app.corrected_fact')::uuid,'published',true))),
 'The library does not present superseded facts as new changes');
select set_config('app.restore_version',(public.prepare_common_library_restore('fa750000-0000-4000-8000-000000000016',
 current_setting('app.second_version')::uuid,'Restore synthetic earlier combined reference.')->>'version_id'),true);
select ok((public.get_common_library_publication_history()->'items') @> jsonb_build_array(
 jsonb_build_object('version_id',current_setting('app.third_version')::uuid,'fact_count',current_setting('app.initial_fact_count')::integer+2)),
 'Publication history includes the number of common facts');
select is((public.preview_common_library_restore(current_setting('app.restore_version')::uuid)->>'fact_aware')::boolean,true,
 'The normal restore screen receives a combined comparison');
select is((public.preview_common_library_fact_restore(current_setting('app.restore_version')::uuid)->'fact_summary'->>'corrections')::integer,1,
 'The restore comparison shows the exact changed fact');
select is((public.preview_common_library_fact_restore(current_setting('app.restore_version')::uuid)->'fact_summary'->>'unchanged')::integer,current_setting('app.initial_fact_count')::integer+1,
 'The restore comparison shows the unrelated fact as unchanged');
select set_config('app.restore_preview',public.preview_common_library_restore(current_setting('app.restore_version')::uuid)->>'content_sha256',true);
select set_config('app.restore_check',(public.check_common_library_restore(current_setting('app.restore_version')::uuid,
 current_setting('app.restore_preview'))->>'check_id'),true);
reset role;
update public.enrichment_source_policies set display_right='prohibited' where id='fa750000-0000-4000-8000-000000000005';
set local role authenticated;
select throws_ok($test$select public.publish_common_library_restore(current_setting('app.restore_version')::uuid,
 current_setting('app.restore_preview'),current_setting('app.restore_check')::uuid)$test$,'40001','The comparison changed; review it again',
 'Changed historical source rights prevent restoration');
reset role;
update public.enrichment_source_policies set display_right='allowed' where id='fa750000-0000-4000-8000-000000000005';
create function pg_temp.reject_synthetic_restore() returns trigger language plpgsql as $$
begin if new.id=current_setting('app.restore_version')::uuid and new.status='active' then
  raise exception using errcode='P0001',message='Synthetic restoration failure'; end if; return new; end $$;
create trigger synthetic_restore_failure after update on public.drinking_window_reference_versions
 for each row execute function pg_temp.reject_synthetic_restore();
set local role authenticated;
select throws_ok($test$select public.publish_common_library_restore(current_setting('app.restore_version')::uuid,
 current_setting('app.restore_preview'),current_setting('app.restore_check')::uuid)$test$,'P0001','Synthetic restoration failure',
 'A restoration failure aborts the whole operation');
reset role;
select is((select status from public.drinking_window_reference_versions where id=current_setting('app.third_version')::uuid),'active',
 'A failed restoration leaves the current reference active');
select is((select count(*) from private.common_library_fact_version_members where version_id=current_setting('app.restore_version')::uuid),0::bigint,
 'A failed restoration leaves no partial fact manifest');
select is((select count(*) from private.common_library_fact_publications where version_id=current_setting('app.restore_version')::uuid),0::bigint,
 'A failed restoration leaves no publication record');
drop trigger synthetic_restore_failure on public.drinking_window_reference_versions;
set local role authenticated;
select is((public.publish_common_library_restore(current_setting('app.restore_version')::uuid,
 current_setting('app.restore_preview'),current_setting('app.restore_check')::uuid)->>'reused')::boolean,false,
 'A curator can atomically restore the checked historical reference');
set local request.jwt.claim.sub='fa750000-0000-4000-8000-000000000002';
select is(public.get_researched_wine_fact_suggestions('fa750000-0000-4000-8000-000000000022')->'values'->'grape_composition',
 '["Synthetic grape"]'::jsonb,'Restoring a common reference leaves the historical household suggestion available');
select is(public.get_researched_wine_fact_suggestions('fa750000-0000-4000-8000-000000000022')->'sources'->0->>'url',
 'https://example.invalid/cuvee','Restoration preserves historical source provenance');
set local request.jwt.claim.sub='fa750000-0000-4000-8000-000000000001';
select is((public.publish_common_library_restore(current_setting('app.restore_version')::uuid,
 current_setting('app.restore_preview'),current_setting('app.restore_check')::uuid)->>'reused')::boolean,true,
 'Retrying the current restoration is idempotent');
reset role;
select ok(exists(select 1 from private.common_library_fact_version_members where version_id=current_setting('app.restore_version')::uuid and revision_id=current_setting('app.first_fact')::uuid)
 and exists(select 1 from private.common_library_fact_version_members where version_id=current_setting('app.restore_version')::uuid and revision_id=current_setting('app.other_fact')::uuid)
 and not exists(select 1 from private.common_library_fact_version_members where version_id=current_setting('app.restore_version')::uuid and revision_id=current_setting('app.corrected_fact')::uuid),
 'Restoration reinstates the historical facts and preserves the unrelated fact');
set local role authenticated;
select ok((public.get_common_library_subject_facts('producer','fa750000-0000-4000-8000-000000000003',50,0)->'items') @>
 jsonb_build_array(jsonb_build_object('id',current_setting('app.first_fact')::uuid,'published',true)),
 'A restored historical fact reappears as published');
reset role;
select is((select enabled from private.drinking_window_runtime_switch where singleton),false,'Restoration does not activate a disabled engine');
insert into public.enrichment_places(id,parent_id,place_type,canonical_name) values
 ('fa750000-0000-4000-8000-000000000020',null,'region','Synthetic region'),
 ('fa750000-0000-4000-8000-000000000021','fa750000-0000-4000-8000-000000000020','appellation','Synthetic appellation');
insert into public.enrichment_evidence(id,source_id,source_policy_id,source_record_url,content_mode,claim_type,scope_level,place_id,
 review_status,reviewed_by,reviewed_at) values
 ('fa750000-0000-4000-8000-000000000022','fa750000-0000-4000-8000-000000000004','fa750000-0000-4000-8000-000000000005',
  'https://example.invalid/region','pointer-only','legal-definition','place','fa750000-0000-4000-8000-000000000020',
  'reviewed','fa750000-0000-4000-8000-000000000001',now()),
 ('fa750000-0000-4000-8000-000000000023','fa750000-0000-4000-8000-000000000004','fa750000-0000-4000-8000-000000000005',
  'https://example.invalid/appellation','pointer-only','legal-definition','place','fa750000-0000-4000-8000-000000000021',
  'reviewed','fa750000-0000-4000-8000-000000000001',now());
set local role authenticated;
select set_config('app.region_fact',(public.create_common_library_narrative_draft('fa750000-0000-4000-8000-000000000024',
 'region','fa750000-0000-4000-8000-000000000020','documented_fact','terroir','Synthetic regional terroir','fr')->>'revision_id'),true);
select public.attach_common_library_fact_evidence(current_setting('app.region_fact')::uuid,'fa750000-0000-4000-8000-000000000022','supports');
select set_config('app.region_hash',public.get_common_library_fact_review(current_setting('app.region_fact')::uuid)->>'content_sha256',true);
select public.review_common_library_fact(current_setting('app.region_fact')::uuid,current_setting('app.region_hash'),'Synthetic regional source checked.');
select set_config('app.region_version',(public.prepare_common_library_fact_revision('fa750000-0000-4000-8000-000000000025',
 current_setting('app.region_fact')::uuid,current_setting('app.region_hash'),'Add synthetic regional terroir.')->>'version_id'),true);
select is(public.preview_common_library_fact_revision(current_setting('app.region_version')::uuid)->>'profile_kind','region',
 'Regional knowledge uses the canonical region profile');
select set_config('app.region_preview',public.preview_common_library_fact_revision(current_setting('app.region_version')::uuid)->>'content_sha256',true);
select set_config('app.region_check',(public.check_common_library_fact_revision(current_setting('app.region_version')::uuid,current_setting('app.region_preview'))->>'check_id'),true);
select public.publish_common_library_fact_revision(current_setting('app.region_version')::uuid,current_setting('app.region_preview'),current_setting('app.region_check')::uuid);
select set_config('app.appellation_fact',(public.create_common_library_narrative_draft('fa750000-0000-4000-8000-000000000026',
 'appellation','fa750000-0000-4000-8000-000000000021','documented_fact','terroir','Synthetic appellation terroir','fr')->>'revision_id'),true);
select public.attach_common_library_fact_evidence(current_setting('app.appellation_fact')::uuid,'fa750000-0000-4000-8000-000000000023','supports');
select set_config('app.appellation_hash',public.get_common_library_fact_review(current_setting('app.appellation_fact')::uuid)->>'content_sha256',true);
select public.review_common_library_fact(current_setting('app.appellation_fact')::uuid,current_setting('app.appellation_hash'),'Synthetic appellation source checked.');
select set_config('app.appellation_version',(public.prepare_common_library_fact_revision('fa750000-0000-4000-8000-000000000027',
 current_setting('app.appellation_fact')::uuid,current_setting('app.appellation_hash'),'Add synthetic appellation terroir.')->>'version_id'),true);
select is(public.preview_common_library_fact_revision(current_setting('app.appellation_version')::uuid)->>'profile_kind','appellation',
 'Appellation knowledge uses the canonical appellation profile');
select set_config('app.appellation_preview',public.preview_common_library_fact_revision(current_setting('app.appellation_version')::uuid)->>'content_sha256',true);
select set_config('app.appellation_check',(public.check_common_library_fact_revision(current_setting('app.appellation_version')::uuid,current_setting('app.appellation_preview'))->>'check_id'),true);
select public.publish_common_library_fact_revision(current_setting('app.appellation_version')::uuid,current_setting('app.appellation_preview'),current_setting('app.appellation_check')::uuid);
reset role;
select is((select count(*) from private.common_library_fact_version_members where version_id=current_setting('app.appellation_version')::uuid),current_setting('app.initial_fact_count')::bigint+4,
 'Regional and appellation releases preserve producer knowledge');
set local role authenticated;
set local request.jwt.claim.sub='fa750000-0000-4000-8000-000000000002';
select throws_ok($test$select public.get_common_library_fact_removal(current_setting('app.region_fact')::uuid)$test$,
 '42501','An active curator grant for this profile type is required','An ordinary member cannot prepare removal of a common fact');
set local request.jwt.claim.sub='fa750000-0000-4000-8000-000000000001';
select set_config('app.fact_remove_candidate',public.get_common_library_fact_removal(current_setting('app.region_fact')::uuid)::text,true);
select throws_ok($test$select public.prepare_common_library_fact_removal('fa750000-0000-4000-8000-000000000040',
 current_setting('app.region_fact')::uuid,repeat('0',64),'Remove synthetic regional information.')$test$,
 '40001','The published information changed; review it again','A stale fact removal is rejected');
select set_config('app.fact_removal',(public.prepare_common_library_fact_removal('fa750000-0000-4000-8000-000000000040',
 current_setting('app.region_fact')::uuid,current_setting('app.fact_remove_candidate')::jsonb->>'content_sha256',
 'Remove synthetic regional information.')->>'version_id'),true);
select is((public.prepare_common_library_fact_removal('fa750000-0000-4000-8000-000000000040',
 current_setting('app.region_fact')::uuid,current_setting('app.fact_remove_candidate')::jsonb->>'content_sha256',
 'Remove synthetic regional information.')->>'reused')::boolean,true,'A fact removal retry is idempotent');
select throws_ok($test$select public.prepare_common_library_fact_removal('fa750000-0000-4000-8000-000000000040',
 current_setting('app.region_fact')::uuid,current_setting('app.fact_remove_candidate')::jsonb->>'content_sha256',
 'A different reason for the synthetic removal.')$test$,'23514','This request already describes another revision',
 'A request cannot silently change its reason');
select is(public.preview_common_library_fact_revision(current_setting('app.fact_removal')::uuid)->'changes'->0->>'action','remove',
 'The preview explicitly shows the information removal');
select is(public.preview_common_library_fact_revision(current_setting('app.fact_removal')::uuid)->'changes'->0->'previous'->'narrative'->>'terroir_text',
 'Synthetic regional terroir','The comparison shows the exact information being removed');
select is((public.preview_common_library_fact_revision(current_setting('app.fact_removal')::uuid)->'fact_summary'->>'removals')::integer,
 1,'The exact fact impact contains one removal');
select set_config('app.fact_removal_hash',public.preview_common_library_fact_revision(current_setting('app.fact_removal')::uuid)->>'content_sha256',true);
reset role;
update public.enrichment_source_policies set display_right='prohibited' where id='fa750000-0000-4000-8000-000000000005';
set local role authenticated;
select ok(jsonb_array_length(public.preview_common_library_fact_revision(current_setting('app.fact_removal')::uuid)->'issues')>0,
 'Changed source rights block a stale fact-removal comparison');
reset role;
update public.enrichment_source_policies set display_right='allowed' where id='fa750000-0000-4000-8000-000000000005';
set local role authenticated;
select is((public.check_common_library_fact_revision(current_setting('app.fact_removal')::uuid,current_setting('app.fact_removal_hash'))->>'issue_count')::integer,
 0,'The scoped removal passes its checks');
select set_config('app.fact_removal_check',(public.check_common_library_fact_revision(current_setting('app.fact_removal')::uuid,
 current_setting('app.fact_removal_hash'))->>'check_id'),true);
reset role;
create function pg_temp.reject_fact_removal_activation() returns trigger language plpgsql as $$
begin if new.id=current_setting('app.fact_removal')::uuid and new.status='active' then
 raise exception using errcode='P0001',message='Synthetic fact removal failure'; end if; return new; end $$;
create trigger synthetic_fact_removal_failure after update on public.drinking_window_reference_versions
 for each row execute function pg_temp.reject_fact_removal_activation();
set local role authenticated;
select throws_ok($test$select public.publish_common_library_fact_revision(current_setting('app.fact_removal')::uuid,
 current_setting('app.fact_removal_hash'),current_setting('app.fact_removal_check')::uuid)$test$,
 'P0001','Synthetic fact removal failure','An activation failure rolls back the complete removal');
reset role;
select is((select status from public.drinking_window_reference_versions where id=current_setting('app.appellation_version')::uuid),
 'active','A failed removal leaves the previous reference active');
select is((select count(*) from private.common_library_fact_version_members where version_id=current_setting('app.fact_removal')::uuid),
 0::bigint,'A failed removal leaves no partial manifest');
drop trigger synthetic_fact_removal_failure on public.drinking_window_reference_versions;
set local role authenticated;
select public.publish_common_library_fact_revision(current_setting('app.fact_removal')::uuid,current_setting('app.fact_removal_hash'),
 current_setting('app.fact_removal_check')::uuid);
reset role;
select ok(not exists(select 1 from private.common_library_fact_version_members where version_id=current_setting('app.fact_removal')::uuid
 and revision_id=current_setting('app.region_fact')::uuid) and exists(select 1 from public.common_library_fact_revisions
 where id=current_setting('app.region_fact')::uuid),'The fact is excluded from the new reference but preserved in history');
select is((select count(*) from private.common_library_fact_version_members where version_id=current_setting('app.fact_removal')::uuid),current_setting('app.initial_fact_count')::bigint+3,
 'The three unrelated facts remain published');
set local role authenticated;
select set_config('app.fact_undo',(public.prepare_common_library_restore('fa750000-0000-4000-8000-000000000041',
 current_setting('app.appellation_version')::uuid,'Restore synthetic information before removal.')->>'version_id'),true);
select is((public.preview_common_library_restore(current_setting('app.fact_undo')::uuid)->'fact_summary'->>'additions')::integer,
 1,'The restoration comparison identifies the returning fact');
select set_config('app.fact_undo_hash',public.preview_common_library_restore(current_setting('app.fact_undo')::uuid)->>'content_sha256',true);
select set_config('app.fact_undo_check',(public.check_common_library_restore(current_setting('app.fact_undo')::uuid,
 current_setting('app.fact_undo_hash'))->>'check_id'),true);
select public.publish_common_library_restore(current_setting('app.fact_undo')::uuid,current_setting('app.fact_undo_hash'),current_setting('app.fact_undo_check')::uuid);
reset role;
select ok(exists(select 1 from private.common_library_fact_version_members where version_id=current_setting('app.fact_undo')::uuid
 and revision_id=current_setting('app.region_fact')::uuid),'Restoration reinstates the historical fact by reference');
-- Emptying the published fact manifest must also remain a controlled release,
-- not a legacy-publisher bypass or an invalid NULL member.
select set_config('app.all_fact_ids',(select jsonb_agg(revision_id)::text from private.common_library_fact_version_members
 where version_id=current_setting('app.fact_undo')::uuid),true);
set local role authenticated;
do $$
declare v_id uuid; v_candidate jsonb; v_version uuid; v_hash text; v_check uuid;
begin
 for v_id in select value::uuid from jsonb_array_elements_text(current_setting('app.all_fact_ids')::jsonb) loop
  v_candidate:=public.get_common_library_fact_removal(v_id);
  v_version:=(public.prepare_common_library_fact_removal(gen_random_uuid(),v_id,v_candidate->>'content_sha256',
   'Remove one synthetic fact in a controlled empty-manifest test.')->>'version_id')::uuid;
  v_hash:=public.preview_common_library_fact_revision(v_version)->>'content_sha256';
  v_check:=(public.check_common_library_fact_revision(v_version,v_hash)->>'check_id')::uuid;
  perform public.publish_common_library_fact_revision(v_version,v_hash,v_check);
 end loop;
end;
$$;
reset role;
select is((select count(*) from private.common_library_fact_version_members m join public.drinking_window_reference_versions v
 on v.id=m.version_id and v.status='active'),0::bigint,'The last fact can be removed without creating a null manifest member');
select is((select count(*) from private.common_library_fact_version_members where version_id=current_setting('app.fact_undo')::uuid),current_setting('app.initial_fact_count')::bigint+4,
 'Emptying the current manifest does not erase the earlier four-fact history');
select * from finish();
rollback;
