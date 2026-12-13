begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions, pg_catalog;
select no_plan();

-- Synthetic drafts only: the existing active reference is not changed.
create temporary table editorial_active_before as
select id, status, content_sha256 from public.drinking_window_reference_versions where status='active';
insert into public.enrichment_places(id,place_type,canonical_name)
values ('ea010000-0000-4000-8000-000000000001','region','Synthetic Editorial Region');
insert into public.drinking_window_reference_versions(id,version_number)
values ('ea010000-0000-4000-8000-000000000002',989891),
       ('ea010000-0000-4000-8000-000000000003',989892);
insert into public.drinking_window_reference_rows
  (id,version_id,scope,region_id,wine_color,vintage_year,all_at_scope,
   first_trial_year,best_start_year,best_end_year,rationale)
values
  ('ea010000-0000-4000-8000-000000000004','ea010000-0000-4000-8000-000000000002',
   'region','ea010000-0000-4000-8000-000000000001','red',2022,true,2025,2028,2040,
   'Synthetic historical text before review.'),
  ('ea010000-0000-4000-8000-000000000005','ea010000-0000-4000-8000-000000000003',
   'region','ea010000-0000-4000-8000-000000000001','red',2022,true,2025,2028,2040,
   'Synthetic historical text before review.');

select is(private.drinking_window_semantic_hash('ea010000-0000-4000-8000-000000000004'),
 private.drinking_window_semantic_hash('ea010000-0000-4000-8000-000000000005'),
 'Identical explanations and dates have the same semantic fingerprint');
select is(private.drinking_window_row_identity_key('ea010000-0000-4000-8000-000000000004'),
 private.drinking_window_row_identity_key('ea010000-0000-4000-8000-000000000005'),
 'The two drafts identify the same applicability');
update public.drinking_window_reference_rows set rationale='Synthetic reviewed editorial explanation.'
where id='ea010000-0000-4000-8000-000000000005';
select isnt(private.drinking_window_semantic_hash('ea010000-0000-4000-8000-000000000004'),
 private.drinking_window_semantic_hash('ea010000-0000-4000-8000-000000000005'),
 'A change to the explanation is detected even if all dates stay the same');
select is(private.drinking_window_row_identity_key('ea010000-0000-4000-8000-000000000004'),
 private.drinking_window_row_identity_key('ea010000-0000-4000-8000-000000000005'),
 'Correcting the explanation does not change canonical applicability');
select is((select array[first_trial_year,best_start_year,best_end_year] from public.drinking_window_reference_rows
  where id='ea010000-0000-4000-8000-000000000005'), array[2025,2028,2040],
 'Correcting the explanation leaves the three milestones unchanged');
select is((select rationale from public.drinking_window_reference_rows
  where id='ea010000-0000-4000-8000-000000000004'), 'Synthetic historical text before review.',
 'The original explanation remains intact');
select is((select count(*) from ((select * from editorial_active_before except
  select id,status,content_sha256 from public.drinking_window_reference_versions where status='active')
  union all (select id,status,content_sha256 from public.drinking_window_reference_versions where status='active'
  except select * from editorial_active_before)) diff),0::bigint,
 'The existing active reference is unchanged');
select * from finish();
rollback;
