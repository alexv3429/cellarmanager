begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions, pg_catalog;
select no_plan();

insert into auth.users(id,email) values
 ('c0f81000-0000-4000-8000-000000000001','window-isolation@example.test'),
 ('c0f81000-0000-4000-8000-000000000002','window-reader@example.test');
insert into public.enrichment_curator_eligibilities(user_id,display_name,profile_scopes,rationale,granted_by)
 values('c0f81000-0000-4000-8000-000000000001','Synthetic curator',array['drinking-window'],
 'Synthetic window isolation test.','database-test');
set local request.jwt.claim.sub='c0f81000-0000-4000-8000-000000000001';

-- Two distinct cuvée keys resolve to one product. One vintage overlaps,
-- one does not. A different product must survive both conflicts.
create function pg_temp.sample(estate text, prefix text, backwards boolean)
returns jsonb language sql as $$
 with entries(n, k, label, vintage, trial) as (values
   (1,'solo','Bright River',2020,2023),
   (2,'east','Eastern Vale',2021,2024),
   (3,'west','Eastern Vale',2021,2025),
   (4,'west','Eastern Vale',2022,2026)),
 cuvees as (select distinct k,label from entries)
 select jsonb_build_object(
   'format','cellarmanager.producer_research','schema_version','1.1.0','dataset_version','1.0.0',
   'scope','producer_independent_of_any_household','status','draft_for_curator_review','language','en',
   'import_policy',jsonb_build_object('no_direct_production_publication',true,'review_required',true),
   'producer',jsonb_build_object('name',estate,'country','France','region','Synthetic Delta'),
   'cuvees',(select jsonb_agg(jsonb_build_object(
       'id',prefix||k,'name',label,'region','Synthetic Delta','appellation','Synthetic Hills',
       'color','red','identity_status','research_candidate_not_reviewed','source_ids',array['evidence'])
       order by case when backwards then k end desc,k) from cuvees),
   'exact_release_calibrations',(select jsonb_agg(jsonb_build_object(
       'cuvee_id',prefix||k,'vintage',vintage,'format_ml',750,
       'release_existence',jsonb_build_object('status','confirmed_by_named_vintage_source','source_ids',array['evidence']),
       'proposal',jsonb_build_object('first_trial_year',trial,'best_start_year',trial+2,'best_end_year',trial+6,
         'date_origin','curator_model_estimate_not_source_fact',
         'rationale','Synthetic evidence for the editorial window integration test.',
         'supporting_source_ids',array['evidence'],'supporting_source_urls',array['https://example.test/record']))
       order by case when backwards then -n else n end) from entries),
   'sources',jsonb_build_array(jsonb_build_object('id','evidence','title','Test record','url','https://example.test/record')))
$$;

select set_config('test.north',(public.import_drinking_window_profile_exchange(
 pg_temp.sample('Synthetic Northern Light','x-',false))->>'id'),true);
select set_config('test.south',(public.import_drinking_window_profile_exchange(
 pg_temp.sample('Synthetic Southern Winds','y-',true))->>'id'),true);

set local role authenticated;
select set_config('test.result',public.share_owned_editorial_profiles(
 array[current_setting('test.south')::uuid,current_setting('test.north')::uuid],true)::text,true);
reset role;
select is((current_setting('test.result')::jsonb->>'prepared_windows')::int,2,
 'A collision cannot roll back independent windows in either document order');
select is((current_setting('test.result')::jsonb->>'skipped')::int,6,
 'All ambiguous entries are counted, including non-overlapping vintages');
create temp table saved as
 select s.* from private.common_library_editorial_window_shares s
 where exchange_id in (current_setting('test.north')::uuid,current_setting('test.south')::uuid);
select is((select count(*) from saved),2::bigint,'Exactly the two independent windows are shared');
select is((select count(*) from saved s join public.drinking_window_reference_rows r on r.id=s.reference_row_id
 join public.wine_reference_products p on p.id=r.product_id where p.canonical_name='Bright River'
 and r.vintage_year=2020 and s.content_sha256=private.common_library_editorial_window_fingerprint(r.id)),2::bigint,
 'Both shares have the correct release and full fingerprint');
select is((select count(*) from jsonb_array_elements(public.get_common_library_producer_contribution_status(
 current_setting('test.south')::uuid)->'windows') x where x->>'status'='not_integrated'
 and x->>'reason' like '%cu%v%'),3::bigint,'A curator can see why every conflicting window was excluded');
select is((public.share_owned_editorial_profiles(
 array[current_setting('test.north')::uuid,current_setting('test.south')::uuid],true)->>'shared_windows')::int,0,
 'Reversing profile order on retry creates no new share');
select is_empty('select * from saved except select * from private.common_library_editorial_window_shares',
 'Existing shares and their provenance remain intact');

-- Separate documents can be submitted together but retried one at a
-- time. Neither input order nor a singleton retry may elect a winner.
select set_config('test.base',(select (d||jsonb_build_object(
 'cuvees',jsonb_build_array(d#>'{cuvees,1}'),
 'exact_release_calibrations',jsonb_build_array(d#>'{exact_release_calibrations,0}')))::text
 from (select pg_temp.sample('Synthetic Woodland','w-',false) d) q),true);
select set_config('test.left',(public.import_drinking_window_profile_exchange(
 current_setting('test.base')::jsonb)->>'id'),true);
select set_config('test.right',(public.import_drinking_window_profile_exchange(
 jsonb_set(jsonb_set(current_setting('test.base')::jsonb,'{dataset_version}','"2.0.0"'),
 '{exact_release_calibrations,0,proposal,best_end_year}','2042'))->>'id'),true);
select is((public.share_owned_editorial_profiles(array[current_setting('test.right')::uuid,
 current_setting('test.left')::uuid],true)->>'skipped')::int,2,
 'Two documents targeting one release and format are both excluded');
select is((public.share_owned_editorial_profiles(array[current_setting('test.left')::uuid],true)
 ->>'prepared_windows')::int,0,'A singleton replay cannot bypass an authorized conflicting sibling');
select is((public.share_owned_editorial_profiles(array[current_setting('test.right')::uuid,
 current_setting('test.left')::uuid],true)->>'shared_windows')::int,0,
 'Neither competing source wins even on retry');

-- A later document can contribute facts without requesting a window workspace.
select set_config('test.window_doc',jsonb_set(current_setting('test.base')::jsonb,
 '{producer,name}','"Synthetic Clear Meadow"')::text,true);
select set_config('test.with_window',(public.import_drinking_window_profile_exchange(
 current_setting('test.window_doc')::jsonb)->>'id'),true);
set local role authenticated;
select is((public.share_owned_editorial_profiles(array[current_setting('test.with_window')::uuid],true)
 ->>'shared_windows')::int,1,'The first version shares its independent release');
reset role;
create temp table saved_release as
 select s.* from private.common_library_editorial_window_shares s
 where exchange_id=current_setting('test.with_window')::uuid;
select set_config('test.facts_only',(public.import_drinking_window_profile_exchange(
 jsonb_set(current_setting('test.window_doc')::jsonb ||
   '{"dataset_version":"2.0.0","exact_release_calibrations":[]}'::jsonb,
   '{cuvees,0,grape}','"Gamay"'))->>'id'),true);
set local role authenticated;
select is((public.share_owned_editorial_profiles(array[current_setting('test.facts_only')::uuid],true)
 ->>'shared')::int,1,'A facts-only version of the same product shares its grape independently');
select is((public.share_owned_editorial_profiles(array[current_setting('test.facts_only')::uuid],true)
 ->>'shared')::int,0,'Retrying the facts-only document shares nothing new');
reset role;
select is((select count(*) from private.common_library_editorial_shares s
 join public.common_library_grape_facts g on g.revision_id=s.revision_id
 join public.common_library_fact_revisions f on f.id=s.revision_id
 join public.drinking_window_reference_rows w on w.product_id=f.wine_entity_id
 join saved_release a on a.reference_row_id=w.id
 where s.exchange_id=current_setting('test.facts_only')::uuid and g.grape_name='Gamay'),1::bigint,
 'The shared grape belongs to the same canonical product as the existing window');
select results_eq($q$select s.reference_row_id,s.exchange_id,s.content_sha256,
 private.common_library_editorial_window_fingerprint(s.reference_row_id)
 from private.common_library_editorial_window_shares s
 where exchange_id in (current_setting('test.with_window')::uuid,current_setting('test.facts_only')::uuid)$q$,
 'select reference_row_id,exchange_id,content_sha256,content_sha256 from saved_release',
 'Only the original window remains, with unchanged attribution and content');

-- Simulate two different labels deliberately mapped to one product.
-- The sibling has no window at all and still prevents product reuse.
with known as (
  select private.common_library_effective_profile_mappings(current_setting('test.north')::uuid) m
), fixture as (
  select m,jsonb_build_object('cuvees',jsonb_build_array(
    jsonb_build_object('id','one','name','Bright River'),
    jsonb_build_object('id','two','name','Bright River Reserve')),
    'exact_release_calibrations',jsonb_build_array(jsonb_build_object('cuvee_id','one'))) d
  from known
)
select is(private.isolate_editorial_window_conflicts(d,jsonb_build_object('cuvees',
 jsonb_build_object('one',m#>>'{cuvees,x-solo}','two',m#>>'{cuvees,x-solo}')),
 (m->>'producer_id')::uuid,jsonb_build_array(jsonb_build_object('status','ready','color','red',
 'product_id',m#>>'{cuvees,x-solo}')) )#>>'{0,status}','quarantined',
 'A different, uncalibrated cuvée on the same product also blocks an unsafe assignment')
from fixture;

-- Unsupported metadata in one entry must not reintroduce a batch error.
select is(private.isolate_editorial_window_conflicts(
 '{"cuvees":[{"id":"a"},{"id":"a"}],"exact_release_calibrations":[{"cuvee_id":"a"}]}',
 '{}',null,'[{"status":"ready","color":"red"}]')#>>'{0,reason}',
 'Duplicate cuvée ID: give every cuvée its own identifier','Duplicate IDs never select the first definition');
select is(private.isolate_editorial_window_conflicts(
 '{"cuvees":[{"id":"a"}],"exact_release_calibrations":[{"cuvee_id":"a"}]}',
 '{}',null,'[{"status":"ready"}]')#>>'{0,status}','quarantined',
 'Missing color cannot reach the not-null constraint');
select is((select count(*) from jsonb_array_elements(private.isolate_editorial_window_conflicts(
 '{"cuvees":[{"id":"a"}],"exact_release_calibrations":[{"cuvee_id":"a"},{"cuvee_id":"a"}]}',
 '{}',null,'[{"key":"repeated","color":"white","status":"ready"},{"key":"repeated","color":"white","status":"ready"}]'))
 x where x->>'status'='quarantined'),2::bigint,'Repeated source keys have no winner');

insert into public.households(id,name) values('c0f81000-0000-4000-8000-000000000011','Synthetic cellar');
insert into public.household_members(household_id,user_id,role)
 values('c0f81000-0000-4000-8000-000000000011','c0f81000-0000-4000-8000-000000000002','owner');
insert into public.wines(id,household_id,producer,cuvee,vintage,color,area,appellation,format_ml,wine_reference_type,wine_reference_id)
 select 'c0f81000-0000-4000-8000-000000000012','c0f81000-0000-4000-8000-000000000011',
 'Synthetic Northern Light','Bright River',2020,'red','Synthetic Delta','Synthetic Hills',750,'product',canonical_id
 from private.common_library_profile_canonical_intake
 where exchange_id=current_setting('test.north')::uuid and identity_kind='product' and profile_key='x-solo';
set local request.jwt.claim.sub='c0f81000-0000-4000-8000-000000000002';
set local role authenticated;
select set_config('test.choice',public.get_wine_maturity('c0f81000-0000-4000-8000-000000000012')::text,true) is not null;
reset role;
select is(current_setting('test.choice')::jsonb->>'effective_source',
 'editorial_estimate','An ordinary member gets an estimate, never a published decision');
select is(current_setting('test.choice')::jsonb#>>'{effective_maturity,best_start_year}',
 '2025','The independent dates reach the effective decision');
select throws_ok($t$select public.get_common_library_producer_contribution_status(current_setting('test.north')::uuid)$t$,
 '42501',null,'Private conflict details are curator-only');
reset role;
select * from finish();
rollback;
