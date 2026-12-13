begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions, pg_catalog;
select no_plan();
insert into auth.users(id,email) values
 ('ea020000-0000-4000-8000-000000000001','editorial-curator@example.test'),
 ('ea020000-0000-4000-8000-000000000002','editorial-member@example.test');
insert into public.enrichment_curator_eligibilities(user_id,display_name,profile_scopes,rationale,granted_by)
values ('ea020000-0000-4000-8000-000000000001','Synthetic curator',array['drinking-window'],
 'Exercise editorial translations with synthetic data.','database-test');
insert into public.enrichment_places(id,place_type,canonical_name)
values ('ea020000-0000-4000-8000-000000000003','region','Synthetic Editorial Translation Region');
insert into public.drinking_window_reference_versions(id,version_number)
values ('ea020000-0000-4000-8000-000000000004',989893);
insert into public.drinking_window_reference_rows
 (id,version_id,scope,region_id,wine_color,vintage_year,all_at_scope,first_trial_year,best_start_year,best_end_year,rationale)
values ('ea020000-0000-4000-8000-000000000005','ea020000-0000-4000-8000-000000000004','region',
 'ea020000-0000-4000-8000-000000000003','red',2022,true,2025,2028,2040,'Synthetic historical explanation.');
create temp table historical_hash as select
 private.drinking_window_review_subject_hash('ea020000-0000-4000-8000-000000000004','row','ea020000-0000-4000-8000-000000000005') review_hash,
 private.drinking_window_semantic_hash('ea020000-0000-4000-8000-000000000005') semantic_hash;
select is((select review_hash from historical_hash),
 private.drinking_window_review_subject_hash_v1('ea020000-0000-4000-8000-000000000004','row','ea020000-0000-4000-8000-000000000005'),
 'A historical row uses its exact original approval contract');
select is((select semantic_hash from historical_hash),
 private.drinking_window_semantic_hash_v1('ea020000-0000-4000-8000-000000000005'),
 'A historical row uses its exact original semantic contract');
select set_config('request.jwt.claim.sub','ea020000-0000-4000-8000-000000000002',true);
select throws_ok($test$select public.set_drinking_window_editorial_language(
 'ea020000-0000-4000-8000-000000000004','ea020000-0000-4000-8000-000000000005',
 (select review_hash from historical_hash),'en','fr','Justification synthétique.')$test$,
 '42501','An active curator grant for this profile type is required','A non-curator cannot edit translations');
select set_config('request.jwt.claim.sub','ea020000-0000-4000-8000-000000000001',true);
select public.set_drinking_window_editorial_language('ea020000-0000-4000-8000-000000000004',
 'ea020000-0000-4000-8000-000000000005',(select review_hash from historical_hash),
 'en','fr','Justification synthétique.');
create temp table translated_hash as select private.drinking_window_review_subject_hash(
 'ea020000-0000-4000-8000-000000000004','row','ea020000-0000-4000-8000-000000000005') value;
select isnt((select value from translated_hash),(select review_hash from historical_hash),
 'Adding a translation changes the approval hash');
select is(private.drinking_window_editorial_issue('ea020000-0000-4000-8000-000000000005'),null,
 'Translation is current for the original text');
create temp table copied_editorial_draft as
 select (public.create_drinking_window_working_draft('ea020000-0000-4000-8000-000000000004')->>'version_id')::uuid version_id;
select is((select t.translated_text from private.drinking_window_editorial_translations t
 join public.drinking_window_reference_rows r on r.id=t.row_id
 where r.version_id=(select version_id from copied_editorial_draft) and t.language='fr'),
 'Justification synthétique.', 'A historical working-draft copy retains its translation');
select is((select l.source_sha256 from private.drinking_window_editorial_languages l
 join public.drinking_window_reference_rows r on r.id=l.row_id
 where r.version_id=(select version_id from copied_editorial_draft)),
 private.drinking_window_editorial_source_hash('Synthetic historical explanation.'),
 'A historical working-draft copy retains its original-language fingerprint');
select throws_ok($test$select public.set_drinking_window_editorial_language(
 'ea020000-0000-4000-8000-000000000004','ea020000-0000-4000-8000-000000000005',
 (select review_hash from historical_hash),'en','fr','Another synthetic translation.')$test$,
 '40001','This draft changed; refresh before correcting it','A stale approval hash cannot edit a translation');
update public.drinking_window_reference_rows set rationale='Changed synthetic original explanation.'
where id='ea020000-0000-4000-8000-000000000005';
select is(private.drinking_window_editorial_issue('ea020000-0000-4000-8000-000000000005'),
 'editorial_source_changed','Changing the original makes its translation stale');
select isnt(private.drinking_window_review_subject_hash('ea020000-0000-4000-8000-000000000004',
 'row','ea020000-0000-4000-8000-000000000005'),(select value from translated_hash),
 'Changing the original invalidates the previously approved content');
select * from finish();
rollback;
