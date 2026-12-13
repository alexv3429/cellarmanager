begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions, pg_catalog;
select no_plan();

-- Synthetic-only identities. Every change below is rolled back.
insert into auth.users(id,email) values
 ('fa720000-0000-4000-8000-000000000001','snapshot-curator@example.test'),
 ('fa720000-0000-4000-8000-000000000009','snapshot-member@example.test');
insert into public.enrichment_curator_eligibilities(user_id,display_name,profile_scopes,rationale,granted_by)
values ('fa720000-0000-4000-8000-000000000001','Synthetic snapshot curator',array['drinking-window'],
 'Exercise a selective reference revision with synthetic data.','database-test');
insert into public.enrichment_places(id,place_type,canonical_name) values
 ('fa720000-0000-4000-8000-000000000002','region','Synthetic Snapshot Region');
insert into public.wine_reference_entities(id,entity_type) values
 ('fa720000-0000-4000-8000-000000000014','producer');
insert into public.wine_reference_producers(id,canonical_name) values
 ('fa720000-0000-4000-8000-000000000014','Synthetic Snapshot Producer');
insert into public.drinking_window_reference_versions(id,version_number) values
 ('fa720000-0000-4000-8000-000000000003',998821),
 ('fa720000-0000-4000-8000-000000000004',998822),
 ('fa720000-0000-4000-8000-000000000005',998823);
insert into public.drinking_window_reference_rows
 (id,version_id,scope,region_id,wine_color,vintage_year,all_at_scope,
  first_trial_year,best_start_year,best_end_year,rationale)
values
 ('fa720000-0000-4000-8000-000000000006','fa720000-0000-4000-8000-000000000003','region',
  'fa720000-0000-4000-8000-000000000002','red',2022,true,2024,2026,2030,'Synthetic published window.'),
 ('fa720000-0000-4000-8000-000000000007','fa720000-0000-4000-8000-000000000004','region',
  'fa720000-0000-4000-8000-000000000002','red',2022,true,2025,2027,2031,'Synthetic replacement window.'),
 ('fa720000-0000-4000-8000-000000000008','fa720000-0000-4000-8000-000000000005','region',
  'fa720000-0000-4000-8000-000000000002','red',2023,true,2025,2027,2031,'Synthetic other draft window.'),
 ('fa720000-0000-4000-8000-000000000017','fa720000-0000-4000-8000-000000000005','region',
  'fa720000-0000-4000-8000-000000000002','red',2020,true,2022,2024,2028,'Synthetic unrelated pending window.'),
 ('fa720000-0000-4000-8000-000000000023','fa720000-0000-4000-8000-000000000005','region',
  'fa720000-0000-4000-8000-000000000002','red',2022,true,2024,2026,2030,'Synthetic published window.');
insert into public.drinking_window_ageing_groups(id,version_id,scope,region_id,wine_color,group_key,definition)
values ('fa720000-0000-4000-8000-000000000011','fa720000-0000-4000-8000-000000000005',
 'region','fa720000-0000-4000-8000-000000000002','red','synthetic-long-ageing','Synthetic group definition.');
insert into public.drinking_window_reference_rows
 (id,version_id,scope,region_id,wine_color,vintage_year,all_at_scope,ageing_group_id,
  first_trial_year,best_start_year,best_end_year,rationale)
values ('fa720000-0000-4000-8000-000000000012','fa720000-0000-4000-8000-000000000005',
 'region','fa720000-0000-4000-8000-000000000002','red',2024,false,
 'fa720000-0000-4000-8000-000000000011',2026,2028,2033,'Synthetic grouped window.');
create temporary table synthetic_group_hash as
select private.drinking_window_selective_subject_hash('fa720000-0000-4000-8000-000000000012') value;
update public.drinking_window_ageing_groups set definition='Changed synthetic group definition.'
where id='fa720000-0000-4000-8000-000000000011';
select isnt(private.drinking_window_selective_subject_hash('fa720000-0000-4000-8000-000000000012'),
 (select value from synthetic_group_hash),'Changing the group invalidates the selected window fingerprint');
update public.drinking_window_ageing_groups set definition='Synthetic group definition.'
where id='fa720000-0000-4000-8000-000000000011';
insert into public.drinking_window_ageing_group_memberships
 (version_id,group_id,member_kind,member_place_id,rationale)
values ('fa720000-0000-4000-8000-000000000005','fa720000-0000-4000-8000-000000000011',
 'place','fa720000-0000-4000-8000-000000000002','Synthetic membership.');
select isnt(private.drinking_window_selective_subject_hash('fa720000-0000-4000-8000-000000000012'),
 (select value from synthetic_group_hash),'Adding group membership invalidates the selected window fingerprint');
select set_config('app.drinking_window_publication','on',true);
update public.drinking_window_reference_versions set status='superseded' where status='active';
update public.drinking_window_reference_versions set status='active',published_at=now(),content_sha256=repeat('a',64)
where id='fa720000-0000-4000-8000-000000000003';
select set_config('app.drinking_window_publication','off',true);

set local request.jwt.claim.sub = 'fa720000-0000-4000-8000-000000000009';
select throws_ok($test$select private.prepare_drinking_window_revision('fa720000-0000-4000-8000-000000000010','region','fa720000-0000-4000-8000-000000000002')$test$,
 '42501','An active curator grant for this profile type is required','A non-curator cannot prepare a revision');
set local request.jwt.claim.sub = 'fa720000-0000-4000-8000-000000000001';
create temporary table synthetic_revision_result as
select private.prepare_drinking_window_revision('fa720000-0000-4000-8000-000000000010','region','fa720000-0000-4000-8000-000000000002') result;
select is((select result->>'base_version_id' from synthetic_revision_result),
 'fa720000-0000-4000-8000-000000000003','A revision starts from the active published version');
select is((select count(*) from private.drinking_window_version_members
 where version_id=(select (result->>'version_id')::uuid from synthetic_revision_result)),1::bigint,
 'The baseline contains the existing published window by reference');
select is((select reference_row_id from public.drinking_window_preview_draft_match(
 (select (result->>'version_id')::uuid from synthetic_revision_result),null,null,null,null,
 'fa720000-0000-4000-8000-000000000002','red',2022,null,null)),
 'fa720000-0000-4000-8000-000000000006'::uuid,
 'The selector reads an unchanged fact from its original version');
select is((select reference_row_id from public.drinking_window_preview_draft_match(
 'fa720000-0000-4000-8000-000000000003',null,null,null,null,
 'fa720000-0000-4000-8000-000000000002','red',2022,null,null)),
 'fa720000-0000-4000-8000-000000000006'::uuid,
 'The selector still reads historical versions that own their rows');
select is((private.prepare_drinking_window_revision('fa720000-0000-4000-8000-000000000010','region','fa720000-0000-4000-8000-000000000002')->>'version_id'),
 (select result->>'version_id' from synthetic_revision_result),'Retrying the same request reuses the revision');
select throws_ok($test$select private.prepare_drinking_window_revision('fa720000-0000-4000-8000-000000000010',
 'producer','fa720000-0000-4000-8000-000000000014')$test$,
 '23514','Revision request already belongs to another profile','An idempotency key cannot silently select another profile');
create temporary table synthetic_producer_revision as
select private.prepare_drinking_window_revision('fa720000-0000-4000-8000-000000000015',
 'producer','fa720000-0000-4000-8000-000000000014') result;
select ok(exists (select 1 from private.drinking_window_revision_readiness_issues(
 (select (result->>'version_id')::uuid from synthetic_producer_revision)) where issue_code='no_changes'),
 'An empty selective revision cannot pass preflight');
select throws_ok($test$select private.stage_drinking_window_revision_change(
 (select (result->>'version_id')::uuid from synthetic_producer_revision),'add',null,null,
 'fa720000-0000-4000-8000-000000000008',private.drinking_window_selective_subject_hash(
  'fa720000-0000-4000-8000-000000000008'))$test$,
 '23514','The proposed window is outside the selected profile','A region window cannot leak into a producer-only revision');
select is((select count(*) from public.drinking_window_reference_rows where id in
 ('fa720000-0000-4000-8000-000000000006','fa720000-0000-4000-8000-000000000007',
  'fa720000-0000-4000-8000-000000000008')),3::bigint,
 'Preparing a revision neither copies nor changes the source windows');
select throws_ok($test$select private.stage_drinking_window_revision_change(
 (select (result->>'version_id')::uuid from synthetic_revision_result),'modify',
 'fa720000-0000-4000-8000-000000000006',private.drinking_window_selective_subject_hash('fa720000-0000-4000-8000-000000000006'),
 'fa720000-0000-4000-8000-000000000023',private.drinking_window_selective_subject_hash('fa720000-0000-4000-8000-000000000023'))$test$,
 '23514','The proposed window is unchanged','An identical re-import does not create another window revision');
update public.drinking_window_reference_rows set rationale='A corrected synthetic editorial explanation.'
where id='fa720000-0000-4000-8000-000000000023';
select isnt(private.drinking_window_semantic_hash('fa720000-0000-4000-8000-000000000023'),
 private.drinking_window_semantic_hash('fa720000-0000-4000-8000-000000000006'),
 'An editorial-only correction is a semantic change even when all dates match');
select is((select array[first_trial_year,best_start_year,best_end_year] from public.drinking_window_reference_rows
 where id='fa720000-0000-4000-8000-000000000023'),
 (select array[first_trial_year,best_start_year,best_end_year] from public.drinking_window_reference_rows
 where id='fa720000-0000-4000-8000-000000000006'),
 'An editorial-only correction does not change the three years');
select is((select rationale from public.drinking_window_reference_rows
 where id='fa720000-0000-4000-8000-000000000006'),
 'Synthetic published window.','The published explanation remains intact');
update public.drinking_window_reference_rows set rationale='Synthetic published window.'
where id='fa720000-0000-4000-8000-000000000023';
create temporary table synthetic_change_result as
select private.stage_drinking_window_revision_change(
 (select (result->>'version_id')::uuid from synthetic_revision_result),'modify',
 'fa720000-0000-4000-8000-000000000006',private.drinking_window_selective_subject_hash('fa720000-0000-4000-8000-000000000006'),
 'fa720000-0000-4000-8000-000000000007',private.drinking_window_selective_subject_hash('fa720000-0000-4000-8000-000000000007')) result;
select is((private.stage_drinking_window_revision_change(
 (select (result->>'version_id')::uuid from synthetic_revision_result),'modify',
 'fa720000-0000-4000-8000-000000000006',private.drinking_window_selective_subject_hash('fa720000-0000-4000-8000-000000000006'),
 'fa720000-0000-4000-8000-000000000007',private.drinking_window_selective_subject_hash('fa720000-0000-4000-8000-000000000007'))->>'change_id'),
 (select result->>'change_id' from synthetic_change_result),'Retrying an identical correction is idempotent');
select throws_ok($test$select private.stage_drinking_window_revision_change(
 (select (result->>'version_id')::uuid from synthetic_revision_result),'remove',
 'fa720000-0000-4000-8000-000000000006',private.drinking_window_selective_subject_hash('fa720000-0000-4000-8000-000000000006'),null,null)$test$,
 '23514','Another change already targets this window','A conflicting removal cannot silently overwrite the correction');
select throws_ok($test$select private.stage_drinking_window_revision_change(
 (select (result->>'version_id')::uuid from synthetic_revision_result),'add',null,null,
 'fa720000-0000-4000-8000-000000000007',private.drinking_window_selective_subject_hash('fa720000-0000-4000-8000-000000000007'))$test$,
 '23514','This window already exists in the baseline','An existing applicability cannot be added twice');
select lives_ok($test$select private.stage_drinking_window_revision_change(
 (select (result->>'version_id')::uuid from synthetic_revision_result),'add',null,null,
 'fa720000-0000-4000-8000-000000000008',private.drinking_window_selective_subject_hash('fa720000-0000-4000-8000-000000000008'))$test$,
 'A distinct vintage can be staged as an addition');
select set_config('app.synthetic_next_info',public.get_common_library_revision_candidate(
 'fa720000-0000-4000-8000-000000000008')::text,true);
select is(public.add_common_library_revision_candidate((select (result->>'version_id')::uuid from synthetic_revision_result),
 'fa720000-0000-4000-8000-000000000008',current_setting('app.synthetic_next_info')::jsonb->>'candidate_sha256',
 null,null,'Synthetic reason for another vintage.')->>'version_id',
 (select result->>'version_id' from synthetic_revision_result),
 'The application can add another selected vintage to the same profile revision');
select throws_ok($test$select public.add_common_library_revision_candidate(
 (select (result->>'version_id')::uuid from synthetic_producer_revision),
 'fa720000-0000-4000-8000-000000000008',current_setting('app.synthetic_next_info')::jsonb->>'candidate_sha256',
 null,null,'Synthetic reason for another vintage.')$test$,
 '23514','The proposed window is outside the selected profile','The application cannot add another profile to this revision');
select is(jsonb_array_length(private.preview_drinking_window_revision(
 (select (result->>'version_id')::uuid from synthetic_revision_result))->'changes'),2,
 'The exact change preview contains only the selected addition and correction');
select is((private.preview_drinking_window_revision(
 (select (result->>'version_id')::uuid from synthetic_revision_result))->>'publication_ready')::boolean,false,
 'A preparation preview is never represented as publication approval');
select is((select reference_row_id from public.drinking_window_preview_draft_match(
 (select (result->>'version_id')::uuid from synthetic_revision_result),null,null,null,null,
 'fa720000-0000-4000-8000-000000000002','red',2022,null,null)),
 'fa720000-0000-4000-8000-000000000006'::uuid,
 'Staging a correction does not silently change the effective snapshot');
create temporary table synthetic_removal_revision as
select private.prepare_drinking_window_revision('fa720000-0000-4000-8000-000000000013','region','fa720000-0000-4000-8000-000000000002') result;
select lives_ok($test$select private.stage_drinking_window_revision_change(
 (select (result->>'version_id')::uuid from synthetic_removal_revision),'remove',
 'fa720000-0000-4000-8000-000000000006',private.drinking_window_selective_subject_hash(
  'fa720000-0000-4000-8000-000000000006'),null,null)$test$,
 'A removal can be explicitly proposed without deleting the original');
select is((select count(*) from public.drinking_window_reference_rows
 where id='fa720000-0000-4000-8000-000000000006'),1::bigint,
 'Staging a removal leaves the original fact untouched');
select lives_ok($test$select private.stage_drinking_window_revision_change(
 (select (result->>'version_id')::uuid from synthetic_revision_result),'add',null,null,
 'fa720000-0000-4000-8000-000000000012',private.drinking_window_selective_subject_hash(
  'fa720000-0000-4000-8000-000000000012'))$test$,
 'A grouped regional window can be staged');
select ok(exists (select 1 from private.drinking_window_revision_candidate_issues(
 (select (result->>'version_id')::uuid from synthetic_revision_result))
 where issue_code='missing_first_trial_support' and subject_id='fa720000-0000-4000-8000-000000000007'),
 'The selected correction still needs evidence for its proposed dates');
select ok(exists (select 1 from private.drinking_window_revision_candidate_issues(
 (select (result->>'version_id')::uuid from synthetic_revision_result))
 where issue_code='missing_current_approval' and subject_id='fa720000-0000-4000-8000-000000000007'),
 'The selected correction still needs a current curator decision');
select ok(exists (select 1 from private.drinking_window_revision_candidate_issues(
 (select (result->>'version_id')::uuid from synthetic_revision_result))
 where issue_code='missing_group_definition_support' and subject_id='fa720000-0000-4000-8000-000000000011'),
 'A selected grouped window also requires evidence for its group');
select ok(exists (select 1 from private.drinking_window_revision_readiness_issues(
 (select (result->>'version_id')::uuid from synthetic_revision_result))
 where issue_code='missing_current_approval' and subject_id='fa720000-0000-4000-8000-000000000007'),
 'The combined preflight retains the missing-approval blocker');
select ok(jsonb_array_length(private.preview_drinking_window_revision(
 (select (result->>'version_id')::uuid from synthetic_revision_result))->'readiness_issues')>0,
 'The preview exposes the combined preflight blockers');
select matches(private.preview_drinking_window_revision(
 (select (result->>'version_id')::uuid from synthetic_revision_result))->>'preflight_sha256',
 '^[0-9a-f]{64}$','The preview identifies exactly which revision was checked');
select ok(exists (select 1 from private.drinking_window_revision_readiness_issues(
 (select (result->>'version_id')::uuid from synthetic_revision_result))
 where issue_code='missing_change_reason' and subject_id=(select (result->>'change_id')::uuid from synthetic_change_result)),
 'A change without an explanation remains blocked');
create temporary table synthetic_change_note as
select private.record_drinking_window_revision_change_reason(
 (select (result->>'change_id')::uuid from synthetic_change_result),'Synthetic reason for the correction.') result;
select is(private.record_drinking_window_revision_change_reason(
 (select (result->>'change_id')::uuid from synthetic_change_result),'Synthetic reason for the correction.')->>'note_id',
 (select result->>'note_id' from synthetic_change_note),'Retrying an identical reason is idempotent');
select throws_ok($test$update private.drinking_window_revision_change_notes set rationale='Silent replacement of the reason'
 where id=(select (result->>'note_id')::bigint from synthetic_change_note)$test$,
 '23514','Revision change history is immutable','A recorded reason cannot be silently edited');
select ok(not exists (select 1 from private.drinking_window_revision_readiness_issues(
 (select (result->>'version_id')::uuid from synthetic_revision_result))
 where issue_code='missing_change_reason' and subject_id=(select (result->>'change_id')::uuid from synthetic_change_result)),
 'A recorded reason resolves that change’s explanation blocker');
create temporary table synthetic_preflight_hash as select private.drinking_window_revision_fingerprint(
 (select (result->>'version_id')::uuid from synthetic_revision_result)) value;
select public.record_drinking_window_reference_review('fa720000-0000-4000-8000-000000000005','row',
 'fa720000-0000-4000-8000-000000000017',private.drinking_window_review_subject_hash(
 'fa720000-0000-4000-8000-000000000005','row','fa720000-0000-4000-8000-000000000017'),
 'approve','Synthetic unrelated approval.');
select is(private.drinking_window_revision_fingerprint(
 (select (result->>'version_id')::uuid from synthetic_revision_result)),(select value from synthetic_preflight_hash),
 'An unrelated draft review does not invalidate this revision');
select public.record_drinking_window_reference_review('fa720000-0000-4000-8000-000000000004','row',
 'fa720000-0000-4000-8000-000000000007',private.drinking_window_review_subject_hash(
 'fa720000-0000-4000-8000-000000000004','row','fa720000-0000-4000-8000-000000000007'),
 'approve','Synthetic selected approval.');
select isnt(private.drinking_window_revision_fingerprint(
 (select (result->>'version_id')::uuid from synthetic_revision_result)),(select value from synthetic_preflight_hash),
 'A selected curator decision changes the revision fingerprint');
select throws_ok($test$select private.record_drinking_window_selective_preflight(
 (select (result->>'version_id')::uuid from synthetic_revision_result),repeat('0',64))$test$,
 '40001','The revision changed; refresh before checking','An outdated preflight fingerprint is rejected');
create temporary table synthetic_preflight_record as
select private.record_drinking_window_selective_preflight(
 (select (result->>'version_id')::uuid from synthetic_revision_result),private.drinking_window_revision_fingerprint(
 (select (result->>'version_id')::uuid from synthetic_revision_result))) result;
select ok((select (result->>'issue_count')::integer from synthetic_preflight_record)>0,
 'A preflight records the actual outstanding blockers');
select is((select (result->>'publication_enabled')::boolean from synthetic_preflight_record),false,
 'Recording a preflight never enables publication');
select throws_ok($test$update private.drinking_window_selective_preflights set issue_count=0
 where id=(select (result->>'preflight_id')::uuid from synthetic_preflight_record)$test$,
 '23514','Selective preflight history is immutable','A previous preflight cannot be silently changed');
select private.record_drinking_window_revision_change_reason(
 (select (result->>'change_id')::uuid from synthetic_change_result),'Synthetic updated explanation for the correction.');
select isnt(private.drinking_window_revision_fingerprint(
 (select (result->>'version_id')::uuid from synthetic_revision_result)),
 (select result->>'content_sha256' from synthetic_preflight_record),
 'Changing a reason invalidates the recorded preflight');
select ok(jsonb_array_length(private.preview_drinking_window_revision(
 (select (result->>'version_id')::uuid from synthetic_revision_result))->'candidate_issues')>0,
 'The change preview reports missing source and approval checks');
select is((select count(*) from private.drinking_window_revision_candidate_issues(
 (select (result->>'version_id')::uuid from synthetic_revision_result))
 where subject_id='fa720000-0000-4000-8000-000000000017'),0::bigint,
 'An unrelated pending window is not included in the selected candidate checks');
select is((select count(*) from private.drinking_window_revision_overlap_issues(
 (select (result->>'version_id')::uuid from synthetic_revision_result))),0::bigint,
 'The selected independent vintages do not create an overlap');
insert into public.drinking_window_reference_rows
 (id,version_id,scope,region_id,wine_color,vintage_year,all_at_scope,ageing_group_id,
  first_trial_year,best_start_year,best_end_year,rationale)
values ('fa720000-0000-4000-8000-000000000018','fa720000-0000-4000-8000-000000000005',
 'region','fa720000-0000-4000-8000-000000000002','red',2022,false,
 'fa720000-0000-4000-8000-000000000011',2025,2028,2034,'Synthetic overlapping grouped window.');
create temporary table synthetic_overlap_revision as
select private.prepare_drinking_window_revision('fa720000-0000-4000-8000-000000000019',
 'region','fa720000-0000-4000-8000-000000000002') result;
select lives_ok($test$select private.stage_drinking_window_revision_change(
 (select (result->>'version_id')::uuid from synthetic_overlap_revision),'add',null,null,
 'fa720000-0000-4000-8000-000000000018',private.drinking_window_selective_subject_hash(
  'fa720000-0000-4000-8000-000000000018'))$test$,'A potentially conflicting grouped addition can be prepared for checking');
select ok(exists (select 1 from private.drinking_window_revision_overlap_issues(
 (select (result->>'version_id')::uuid from synthetic_overlap_revision)) where issue_code='all_scope_overlap'),
 'An all-scope and grouped window from different versions are flagged as overlapping');
select ok(jsonb_array_length(private.preview_drinking_window_revision(
 (select (result->>'version_id')::uuid from synthetic_overlap_revision))->'overlap_issues')>0,
 'The change preview reports overlaps in the prospective state');
update public.drinking_window_ageing_groups set definition='Edited after selection.'
where id='fa720000-0000-4000-8000-000000000011';
select is((select count(*) from private.drinking_window_snapshot_issues(
 (select (result->>'version_id')::uuid from synthetic_revision_result)) where issue_code='stale_candidate'),1::bigint,
 'A change in a selected group is caught before publication');
update public.drinking_window_ageing_groups set definition='Synthetic group definition.'
where id='fa720000-0000-4000-8000-000000000011';
update public.drinking_window_reference_rows set best_end_year=2032
where id='fa720000-0000-4000-8000-000000000007';
select is((select count(*) from private.drinking_window_snapshot_issues(
 (select (result->>'version_id')::uuid from synthetic_revision_result)) where issue_code='stale_candidate'),1::bigint,
 'A candidate edited after selection is reported as stale');
update public.drinking_window_reference_rows set best_end_year=2031
where id='fa720000-0000-4000-8000-000000000007';

select ok(not has_table_privilege('authenticated','private.drinking_window_version_members','select'),
 'An ordinary authenticated account cannot inspect snapshot internals');
select ok(not has_table_privilege('anon','private.drinking_window_version_lineage','insert'),
 'Anonymous clients cannot modify snapshot lineage');
insert into private.drinking_window_version_lineage(version_id,base_version_id,profile_kind,profile_id,created_by)
values ('fa720000-0000-4000-8000-000000000004','fa720000-0000-4000-8000-000000000003','region',
 'fa720000-0000-4000-8000-000000000002',
 'fa720000-0000-4000-8000-000000000001');
select throws_ok($test$update private.drinking_window_version_lineage set base_version_id=null
 where version_id='fa720000-0000-4000-8000-000000000004'$test$,
 '23514','Snapshot lineage is immutable','Lineage cannot be silently rebased');
select throws_ok($test$insert into private.drinking_window_version_lineage(version_id,base_version_id,profile_kind,profile_id,created_by)
 values ('fa720000-0000-4000-8000-000000000005','fa720000-0000-4000-8000-000000000004','region',
 'fa720000-0000-4000-8000-000000000002',
 'fa720000-0000-4000-8000-000000000001')$test$,
 '23514','Snapshot base must be a published version','An unrelated mutable draft is not a publication base');

insert into private.drinking_window_version_members(version_id,reference_row_id,identity_key,subject_sha256)
values ('fa720000-0000-4000-8000-000000000004','fa720000-0000-4000-8000-000000000006',repeat('0',64),repeat('0',64));
select is((select count(*) from public.drinking_window_reference_rows where id='fa720000-0000-4000-8000-000000000006'),
 1::bigint,'An unchanged fact is referenced instead of duplicated');
select isnt((select identity_key from private.drinking_window_version_members where version_id='fa720000-0000-4000-8000-000000000004'),
 repeat('0',64),'The canonical identity is computed by the database, not trusted from input');
select matches((select subject_sha256 from private.drinking_window_version_members where version_id='fa720000-0000-4000-8000-000000000004'),
 '^[0-9a-f]{64}$','The selected fact and its evidence are fingerprinted');
select throws_ok($test$insert into private.drinking_window_version_members(version_id,reference_row_id,identity_key,subject_sha256)
 values ('fa720000-0000-4000-8000-000000000004','fa720000-0000-4000-8000-000000000008',repeat('0',64),repeat('0',64))$test$,
 '23514','A snapshot cannot reference another mutable draft','An unrelated draft cannot become a published fact by reference');
select throws_ok($test$insert into private.drinking_window_version_members(version_id,reference_row_id,identity_key,subject_sha256)
 values ('fa720000-0000-4000-8000-000000000004','fa720000-0000-4000-8000-000000000007',repeat('0',64),repeat('0',64))$test$,
 '23505',null,'Two windows for the same canonical applicability cannot coexist in one snapshot');

delete from private.drinking_window_version_members where version_id='fa720000-0000-4000-8000-000000000004';
insert into private.drinking_window_version_members(version_id,reference_row_id,identity_key,subject_sha256)
values ('fa720000-0000-4000-8000-000000000004','fa720000-0000-4000-8000-000000000007',repeat('0',64),repeat('0',64));
update public.drinking_window_reference_rows set best_end_year=2032
where id='fa720000-0000-4000-8000-000000000007';
select isnt((select subject_sha256 from private.drinking_window_version_members where version_id='fa720000-0000-4000-8000-000000000004'),
 private.drinking_window_selective_subject_hash('fa720000-0000-4000-8000-000000000007'),
 'A changed draft has a stale selection fingerprint and needs a fresh check');
select is((select count(*) from private.drinking_window_snapshot_issues('fa720000-0000-4000-8000-000000000004')
 where issue_code='stale_subject'),1::bigint,'A changed selected fact is reported before publication');
insert into private.drinking_window_version_members(version_id,reference_row_id,identity_key,subject_sha256)
values ('fa720000-0000-4000-8000-000000000005','fa720000-0000-4000-8000-000000000008',repeat('0',64),repeat('0',64));
select set_config('app.drinking_window_publication','on',true);
select throws_ok($test$update public.drinking_window_reference_versions set status='active',published_at=now(),content_sha256=repeat('b',64)
 where id='fa720000-0000-4000-8000-000000000004'$test$,
 '23514','Selective reference publication requires its guarded transaction','The legacy publisher cannot activate an incomplete selective snapshot');
update public.drinking_window_reference_versions set status='superseded'
where id='fa720000-0000-4000-8000-000000000003';
update public.drinking_window_reference_versions set status='active',published_at=now(),content_sha256=repeat('b',64)
where id='fa720000-0000-4000-8000-000000000005';
select set_config('app.drinking_window_publication','off',true);
create temporary table synthetic_group_revision as
select private.prepare_drinking_window_revision('fa720000-0000-4000-8000-000000000016',
 'region','fa720000-0000-4000-8000-000000000002') result;
select is((select reference_row_id from public.drinking_window_preview_draft_match(
 (select (result->>'version_id')::uuid from synthetic_group_revision),null,null,null,null,
 'fa720000-0000-4000-8000-000000000002','red',2024,null,null)),
 'fa720000-0000-4000-8000-000000000012'::uuid,
 'A reused grouped fact retains its original group membership');
insert into public.drinking_window_ageing_groups(id,version_id,scope,region_id,wine_color,group_key,definition)
values ('fa720000-0000-4000-8000-000000000020','fa720000-0000-4000-8000-000000000004',
 'region','fa720000-0000-4000-8000-000000000002','red','synthetic-other-group','Synthetic other group.');
insert into public.drinking_window_ageing_group_memberships
 (version_id,group_id,member_kind,member_place_id,rationale)
values ('fa720000-0000-4000-8000-000000000004','fa720000-0000-4000-8000-000000000020',
 'place','fa720000-0000-4000-8000-000000000002','Synthetic overlapping place.');
insert into public.drinking_window_reference_rows
 (id,version_id,scope,region_id,wine_color,vintage_year,all_at_scope,ageing_group_id,
  first_trial_year,best_start_year,best_end_year,rationale)
values ('fa720000-0000-4000-8000-000000000021','fa720000-0000-4000-8000-000000000004',
 'region','fa720000-0000-4000-8000-000000000002','red',2024,false,
 'fa720000-0000-4000-8000-000000000020',2026,2028,2034,'Synthetic overlapping group.');
create temporary table synthetic_group_overlap_revision as
select private.prepare_drinking_window_revision('fa720000-0000-4000-8000-000000000022',
 'region','fa720000-0000-4000-8000-000000000002') result;
select lives_ok($test$select private.stage_drinking_window_revision_change(
 (select (result->>'version_id')::uuid from synthetic_group_overlap_revision),'add',null,null,
 'fa720000-0000-4000-8000-000000000021',private.drinking_window_selective_subject_hash(
  'fa720000-0000-4000-8000-000000000021'))$test$,'An additional group can be prepared for overlap checking');
select ok(exists (select 1 from private.drinking_window_revision_overlap_issues(
 (select (result->>'version_id')::uuid from synthetic_group_overlap_revision))
 where issue_code in ('membership_group_overlap','membership_place_overlap')),
 'Overlapping group memberships from different versions are detected');
select is((select count(*) from private.drinking_window_snapshot_issues('fa720000-0000-4000-8000-000000000004')
 where issue_code='stale_base'),1::bigint,'A changed active base is detected, rather than overwritten');
select throws_ok($test$delete from private.drinking_window_version_members
 where version_id='fa720000-0000-4000-8000-000000000005'$test$,
 '23514','Published snapshot membership is immutable','Published membership cannot be removed');
select throws_ok($test$update private.drinking_window_version_members set identity_key=repeat('1',64)
 where version_id='fa720000-0000-4000-8000-000000000005'$test$,
 '23514','Published snapshot membership is immutable','Published membership cannot be edited');

select * from finish();
rollback;
