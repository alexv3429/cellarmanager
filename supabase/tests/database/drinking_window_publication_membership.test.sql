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
  'fa720000-0000-4000-8000-000000000002','red',2023,true,2025,2027,2031,'Synthetic other draft window.');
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
select throws_ok($test$select private.stage_drinking_window_revision_change(
 (select (result->>'version_id')::uuid from synthetic_producer_revision),'add',null,null,
 'fa720000-0000-4000-8000-000000000008',private.drinking_window_selective_subject_hash(
  'fa720000-0000-4000-8000-000000000008'))$test$,
 '23514','The proposed window is outside the selected profile','A region window cannot leak into a producer-only revision');
select is((select count(*) from public.drinking_window_reference_rows where id in
 ('fa720000-0000-4000-8000-000000000006','fa720000-0000-4000-8000-000000000007',
  'fa720000-0000-4000-8000-000000000008')),3::bigint,
 'Preparing a revision neither copies nor changes the source windows');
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
 '23514','Selective reference publication is not available yet','The legacy publisher cannot activate an incomplete selective snapshot');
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
