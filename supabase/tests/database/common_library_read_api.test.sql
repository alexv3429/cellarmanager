begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions, pg_catalog;
select no_plan();

-- All names and windows below are synthetic and the transaction rolls back.
insert into auth.users(id,email) values
 ('fa710000-0000-4000-8000-000000000001','library-curator@example.test'),
 ('fa710000-0000-4000-8000-000000000002','library-member@example.test');
insert into public.enrichment_curator_eligibilities(user_id,display_name,profile_scopes,rationale,granted_by)
values ('fa710000-0000-4000-8000-000000000001','Synthetic library curator',array['drinking-window'],
 'Exercise common-library read boundaries with synthetic data.','database-test');
insert into public.enrichment_places(id,parent_id,place_type,canonical_name) values
 ('fa710000-0000-4000-8000-000000000003',null,'region','Library Synthetic Region'),
 ('fa710000-0000-4000-8000-000000000004','fa710000-0000-4000-8000-000000000003','appellation','Library Synthetic Appellation'),
 ('fa710000-0000-4000-8000-000000000018','fa710000-0000-4000-8000-000000000003','subregion','Library Synthetic Subregion');
insert into public.enrichment_place_aliases(place_id,alias_value)
values ('fa710000-0000-4000-8000-000000000004','Library Alternate Place');
insert into public.wine_reference_entities(id,entity_type) values
 ('fa710000-0000-4000-8000-000000000005','producer'),
 ('fa710000-0000-4000-8000-000000000006','producer'),
 ('fa710000-0000-4000-8000-000000000007','product'),
 ('fa710000-0000-4000-8000-000000000008','release'),
 ('fa710000-0000-4000-8000-000000000009','package'),
 ('fa710000-0000-4000-8000-000000000010','package');
insert into public.wine_reference_producers(id,canonical_name) values
 ('fa710000-0000-4000-8000-000000000005','Library Synthetic Producer'),
 ('fa710000-0000-4000-8000-000000000006','Library Synthetic Producer');
insert into public.wine_reference_products(id,producer_id,canonical_name)
values ('fa710000-0000-4000-8000-000000000007','fa710000-0000-4000-8000-000000000005','Library Synthetic Cuvée');
insert into public.wine_reference_releases(id,product_id,vintage_year)
values ('fa710000-0000-4000-8000-000000000008','fa710000-0000-4000-8000-000000000007',2022);
insert into public.wine_reference_packages(id,release_id,volume_ml,unit_count) values
 ('fa710000-0000-4000-8000-000000000009','fa710000-0000-4000-8000-000000000008',750,1),
 ('fa710000-0000-4000-8000-000000000010','fa710000-0000-4000-8000-000000000008',1500,1);
insert into public.wine_reference_aliases(entity_id,entity_type,alias_value,normalized_value)
values ('fa710000-0000-4000-8000-000000000005','producer','Library Alternate Producer',
 private.normalize_wine_reference_text('Library Alternate Producer'));
insert into public.drinking_window_reference_versions(id,version_number) values
 ('fa710000-0000-4000-8000-000000000011',998810),
 ('fa710000-0000-4000-8000-000000000012',998811);
insert into public.drinking_window_reference_rows
 (id,version_id,scope,region_id,appellation_id,producer_id,product_id,release_id,wine_color,
 vintage_year,format_ml,all_at_scope,first_trial_year,best_start_year,best_end_year,rationale) values
 ('fa710000-0000-4000-8000-000000000013','fa710000-0000-4000-8000-000000000011','release',
  'fa710000-0000-4000-8000-000000000003','fa710000-0000-4000-8000-000000000004',
  'fa710000-0000-4000-8000-000000000005','fa710000-0000-4000-8000-000000000007',
  'fa710000-0000-4000-8000-000000000008','red',2022,750,true,2025,2028,2035,'Synthetic published reference.'),
 ('fa710000-0000-4000-8000-000000000014','fa710000-0000-4000-8000-000000000012','release',
  'fa710000-0000-4000-8000-000000000003','fa710000-0000-4000-8000-000000000004',
  'fa710000-0000-4000-8000-000000000005','fa710000-0000-4000-8000-000000000007',
  'fa710000-0000-4000-8000-000000000008','red',2022,1500,true,2026,2029,2038,'Synthetic pending revision.');
insert into public.enrichment_sources(id,source_key,source_name,source_kind)
values ('fa710000-0000-4000-8000-000000000015','synthetic-library-source','Synthetic Library Source','cellarmanager');
insert into public.enrichment_source_policies(id,source_id,policy_version,effective_from)
values ('fa710000-0000-4000-8000-000000000016','fa710000-0000-4000-8000-000000000015',1,current_date);
insert into public.enrichment_evidence(id,source_id,source_policy_id,source_record_url,content_mode,claim_type,scope_level,release_id)
values ('fa710000-0000-4000-8000-000000000017','fa710000-0000-4000-8000-000000000015',
 'fa710000-0000-4000-8000-000000000016','https://example.invalid/synthetic','pointer-only',
 'maturity-window','release','fa710000-0000-4000-8000-000000000008');
insert into public.drinking_window_reference_evidence(version_id,reference_row_id,evidence_id,claim_part)
values ('fa710000-0000-4000-8000-000000000012','fa710000-0000-4000-8000-000000000014',
 'fa710000-0000-4000-8000-000000000017','first_trial');

-- Locally simulate one active version alongside a draft; the transaction rolls back.
select set_config('app.drinking_window_publication','on',true);
update public.drinking_window_reference_versions set status='superseded' where status='active';
update public.drinking_window_reference_versions set status='active',published_at=now(),content_sha256=repeat('a',64)
where id='fa710000-0000-4000-8000-000000000011';
select set_config('app.drinking_window_publication','off',true);

select ok(not has_function_privilege('anon','public.search_common_library_subjects(text,text,uuid,integer,integer)','execute'),
 'Anonymous users cannot execute the curator library search');
select ok(not has_function_privilege('anon','public.get_common_library_subject(text,uuid,integer,integer)','execute'),
 'Anonymous users cannot execute the curator subject reader');
set local role authenticated;
set local request.jwt.claim.sub = 'fa710000-0000-4000-8000-000000000002';
select throws_ok($test$select public.search_common_library_subjects('producer','Library Synthetic',null,30,0)$test$,
 '42501','An active curator grant for this profile type is required','A non-curator cannot inspect shared drafts');
select throws_ok($test$select public.get_common_library_subject('producer','fa710000-0000-4000-8000-000000000005',50,0)$test$,
 '42501','An active curator grant for this profile type is required','A non-curator cannot read the curator subject');
set local request.jwt.claim.sub = 'fa710000-0000-4000-8000-000000000001';
select is(jsonb_array_length(public.search_common_library_subjects('producer','Library Synthetic Producer',null,30,0)->'items'),2,
 'Two same-named canonical producers remain distinct');
select is((public.search_common_library_subjects('producer','Library Alternate Producer',null,30,0)->'items'->0->>'id'),
 'fa710000-0000-4000-8000-000000000005','A curated alias finds its existing canonical producer');
select is((public.search_common_library_subjects('appellation','Library Alternate Place',null,30,0)->'items'->0->>'id'),
 'fa710000-0000-4000-8000-000000000004','A geographic alias finds its existing canonical place');
select is(jsonb_array_length(public.get_common_library_subject('region','fa710000-0000-4000-8000-000000000003',50,0)->'children'->'items'),2,
 'A region exposes both direct appellations and subregions');
select is((public.search_common_library_subjects('place','','fa710000-0000-4000-8000-000000000003',1,1)->'items'->0->>'kind'),
 'region','Mixed geographic children remain accessible across pages');
select is((public.search_common_library_subjects('product','cuvee','fa710000-0000-4000-8000-000000000005',30,0)->'items'->0->>'id'),
 'fa710000-0000-4000-8000-000000000007','Producer-scoped search finds a cuvée despite accents');
select is((public.search_common_library_subjects('release','2022','fa710000-0000-4000-8000-000000000007',30,0)->'items'->0->>'id'),
 'fa710000-0000-4000-8000-000000000008','Cuvée-scoped search finds the actual vintage');
select is(jsonb_array_length(public.search_common_library_subjects('package','','fa710000-0000-4000-8000-000000000008',30,0)->'items'),2,
 'Vintage-scoped search finds both bottle formats');
select is((public.search_common_library_subjects('producer','Library Synthetic Producer',null,1,0)->>'has_more')::boolean,true,
 'Search reports another page without merging identities');
select is(jsonb_array_length(public.search_common_library_subjects('producer','Library Synthetic Producer',null,1,1)->'items'),1,
 'The second page is accessible');
select is((public.get_common_library_subject('producer','fa710000-0000-4000-8000-000000000005',50,0)->'children'->'items'->0->>'id'),
 'fa710000-0000-4000-8000-000000000007','A canonical producer exposes its canonical cuvées');
select is(jsonb_array_length(public.get_common_library_subject('release','fa710000-0000-4000-8000-000000000008',50,0)->'windows'->'items'),2,
 'One release exposes both its published and pending reference windows');
select is((public.get_common_library_subject('release','fa710000-0000-4000-8000-000000000008',50,0)->'windows'->'items'->0->>'version_status'),
 'draft','The newer pending window is explicitly labelled draft');
select matches((public.get_common_library_subject('release','fa710000-0000-4000-8000-000000000008',50,0)->'windows'->'items'->0->>'subject_hash'),
 '^[0-9a-f]{64}$','Only the draft exposes its current fingerprint for safe editing');
select is((public.get_common_library_subject('release','fa710000-0000-4000-8000-000000000008',50,0)->'windows'->'items'->1->>'version_status'),
 'active','The earlier window is explicitly labelled active');
select is((public.get_common_library_subject('release','fa710000-0000-4000-8000-000000000008',50,0)->'windows'->'items'->1->>'subject_hash'),
 null,'Published content has no editable draft fingerprint');
select is((public.get_common_library_subject('release','fa710000-0000-4000-8000-000000000008',1,0)->'windows'->>'published_count')::integer,
 1,'The subject reports its full published count even when results are paginated');
select is((public.get_common_library_subject('release','fa710000-0000-4000-8000-000000000008',1,0)->'windows'->>'draft_count')::integer,
 1,'The subject independently reports its full draft count');
select is((public.get_common_library_subject('release','fa710000-0000-4000-8000-000000000008',50,0)->'windows'->'items'->0->'sources'->0->>'name'),
 'Synthetic Library Source','Relational source attribution is retained');
select is(jsonb_array_length(public.get_common_library_subject('package','fa710000-0000-4000-8000-000000000009',50,0)->'windows'->'items'),1,
 'A 750 ml package does not inherit a 1500 ml-only window');
select is((public.get_common_library_subject('package','fa710000-0000-4000-8000-000000000009',50,0)->'windows'->'items'->0->>'version_status'),
 'active','The package receives only its own eligible format');
select is((public.get_common_library_subject('producer','fa710000-0000-4000-8000-000000000005',1,0)->'windows'->>'has_more')::boolean,true,
 'Large subject window lists are bounded and pageable');
select ok(position('household_id' in public.get_common_library_subject('producer','fa710000-0000-4000-8000-000000000005',50,0)::text)=0,
 'The common subject response contains no household identifier');
select throws_ok($test$select public.search_common_library_subjects('producer','x',null,51,0)$test$,
 '22023','Invalid common-library search','Search page size is bounded');
select throws_ok($test$select public.get_common_library_subject('region','fa710000-0000-4000-8000-000000000005',50,0)$test$,
 '22023','Common-library subject not found','A producer ID cannot be treated as a region');

-- Model a future completed selective publication solely to test reading it.
-- This fixture-only trigger change and every inserted row roll back; the
-- production migration still blocks publication of incomplete snapshots.
reset role;
insert into public.drinking_window_reference_versions(id,version_number)
values ('fa710000-0000-4000-8000-000000000019',998812);
insert into private.drinking_window_version_lineage(version_id,base_version_id,profile_kind,profile_id,created_by)
values ('fa710000-0000-4000-8000-000000000019','fa710000-0000-4000-8000-000000000011',
 'producer','fa710000-0000-4000-8000-000000000005','fa710000-0000-4000-8000-000000000001');
insert into private.drinking_window_version_members(version_id,reference_row_id,identity_key,subject_sha256)
values ('fa710000-0000-4000-8000-000000000019','fa710000-0000-4000-8000-000000000013',repeat('0',64),repeat('0',64));
alter table public.drinking_window_reference_versions disable trigger drinking_window_block_incomplete_selective_publication;
select set_config('app.drinking_window_publication','on',true);
update public.drinking_window_reference_versions set status='superseded'
where id='fa710000-0000-4000-8000-000000000011';
update public.drinking_window_reference_versions set status='active',published_at=now(),content_sha256=repeat('b',64)
where id='fa710000-0000-4000-8000-000000000019';
select set_config('app.drinking_window_publication','off',true);
alter table public.drinking_window_reference_versions enable trigger drinking_window_block_incomplete_selective_publication;
set local role authenticated;
select is((public.get_common_library_subject('release','fa710000-0000-4000-8000-000000000008',50,0)->'windows'->>'published_count')::integer,
 1,'The library still displays a published window reused from an earlier version');
select is((select item->>'version_id' from jsonb_array_elements(public.get_common_library_subject(
 'release','fa710000-0000-4000-8000-000000000008',50,0)->'windows'->'items') item
 where item->>'version_status'='active'),'fa710000-0000-4000-8000-000000000019',
 'The library attributes reused facts to the current published snapshot');
select is((public.get_common_library_subject('release','fa710000-0000-4000-8000-000000000008',50,0)->'windows'->>'draft_count')::integer,
 1,'An unrelated pending contribution remains separate from the published state');
select * from finish();
rollback;
