begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions, pg_catalog;
select no_plan();

-- Exercise the app's complete-profile RPC sequence on a disposable database.
-- This is not a publication of owner-supplied research to the live project.
insert into auth.users(id,email) values
 ('fa620000-0000-4000-8000-000000000001','flow-curator@example.test'),
 ('fa620000-0000-4000-8000-000000000002','flow-owner@example.test');
insert into public.households(id,name) values
 ('fa620000-0000-4000-8000-000000000003','Synthetic flow A'),
 ('fa620000-0000-4000-8000-000000000004','Synthetic flow B');
insert into public.household_members(household_id,user_id,role) values
 ('fa620000-0000-4000-8000-000000000003','fa620000-0000-4000-8000-000000000001','owner'),
 ('fa620000-0000-4000-8000-000000000004','fa620000-0000-4000-8000-000000000002','owner');
insert into public.enrichment_places(id,parent_id,place_type,canonical_name) values
 ('fa620000-0000-4000-8000-000000000005',null,'region','Flow Test Region'),
 ('fa620000-0000-4000-8000-000000000006','fa620000-0000-4000-8000-000000000005',
  'appellation','Flow Test Appellation'),
 ('fa620000-0000-4000-8000-000000000012','fa620000-0000-4000-8000-000000000005',
  'appellation','Flow Other Appellation');
insert into public.wine_reference_entities(id,entity_type) values
 ('fa620000-0000-4000-8000-000000000007','producer'),
 ('fa620000-0000-4000-8000-000000000008','product'),
 ('fa620000-0000-4000-8000-000000000009','release');
insert into public.wine_reference_producers(id,canonical_name)
values ('fa620000-0000-4000-8000-000000000007','Flow Test Producer');
insert into public.wine_reference_products(id,producer_id,canonical_name)
values ('fa620000-0000-4000-8000-000000000008',
        'fa620000-0000-4000-8000-000000000007','Flow Test Cuvée');
insert into public.wine_reference_releases(id,product_id,vintage_year)
values ('fa620000-0000-4000-8000-000000000009',
        'fa620000-0000-4000-8000-000000000008',2022);
insert into public.wines(id,household_id,producer,cuvee,vintage,color,area,appellation,
 format_ml,wine_reference_id,wine_reference_type) values
 ('fa620000-0000-4000-8000-000000000010','fa620000-0000-4000-8000-000000000003',
  'Flow Test Producer','Flow Test Cuvée',2022,'red','Flow Test Region','Flow Test Appellation',1500,
  'fa620000-0000-4000-8000-000000000009','release'),
 ('fa620000-0000-4000-8000-000000000011','fa620000-0000-4000-8000-000000000004',
  'Flow Test Producer','Flow Test Cuvée',2022,'red','Flow Test Region','Flow Test Appellation',1500,
  'fa620000-0000-4000-8000-000000000009','release'),
 ('fa620000-0000-4000-8000-000000000013','fa620000-0000-4000-8000-000000000003',
  'Other Producer','Other Cuvée',2022,'red','Flow Test Region','Flow Test Appellation',750,null,null),
 ('fa620000-0000-4000-8000-000000000014','fa620000-0000-4000-8000-000000000004',
  'Another Producer','Another Cuvée',2022,'red','Flow Test Region','Flow Other Appellation',750,null,null);
update public.enrichment_knowledge_versions set status='superseded' where status='active';
insert into public.enrichment_knowledge_versions
 (id,version_number,label,model_key,model_version,status,content_sha256,published_at)
values ('fa620000-0000-4000-8000-000000000015',998761,
 'Synthetic legacy guidance','curated-inference','test','active',repeat('a',64),now());
insert into public.wine_enrichment_projections
 (household_id,wine_id,knowledge_version_id,projection_type,method,specificity,
  confidence,input_fingerprint,recommendation)
values ('fa620000-0000-4000-8000-000000000003','fa620000-0000-4000-8000-000000000010',
 'fa620000-0000-4000-8000-000000000015','maturity','curated-inference','regional-style',0.5,
 repeat('a',64),'{"schema_version":1,"state":"ready","urgency":"ready","first_trial_year":2023,
 "best_start_year":2024,"best_end_year":2030,"drink_by_year":2032,"warnings":[],"reasons":[]}'::jsonb);
insert into public.enrichment_curator_eligibilities
    (user_id, display_name, profile_scopes, rationale, granted_by)
values ('fa620000-0000-4000-8000-000000000001', 'Synthetic profile publisher',
    array['drinking-window'], 'Tests the complete profile exchange through publication.',
    'database-test');
select set_config('app.profile_flow_version', gen_random_uuid()::text, true);
insert into public.drinking_window_reference_versions (id, version_number)
values (current_setting('app.profile_flow_version')::uuid,
    (select max(version_number) + 1 from public.drinking_window_reference_versions));
select set_config('app.profile_flow_release', 'fa620000-0000-4000-8000-000000000009', true);
select set_config('app.profile_flow_product', (select product_id::text
    from public.wine_reference_releases
    where id = current_setting('app.profile_flow_release')::uuid), true);
select set_config('app.profile_flow_producer', (select producer_id::text
    from public.wine_reference_products
    where id = current_setting('app.profile_flow_product')::uuid), true);
select set_config('app.profile_flow_map', jsonb_build_object(
    'producer_id', current_setting('app.profile_flow_producer'),
    'cuvees', jsonb_build_object('py', current_setting('app.profile_flow_product')))::text, true);
select set_config('app.profile_flow_document', $$
{
  "format":"cellarmanager.producer_research",
  "schema_version":"1.1.0",
  "dataset_version":"1.0.0",
  "scope":"producer_independent_of_any_household",
  "status":"draft_for_curator_review",
  "producer":{"name":"Domaine Flow Test Producer"},
  "cuvees":[{"id":"py","name":"Flow Test Cuvée","appellation":"Flow Test Appellation","region":"Flow Test Region","color":"red"}],
  "sources":[{"id":"context","url":"https://example.org/synthetic-py-context"}],
  "exact_release_calibrations":[
    {"cuvee_id":"py","vintage":2022,"format_ml":1500,
     "proposal":{"first_trial_year":2026,"best_start_year":2029,"best_end_year":2038,
       "rationale":"A synthetic editorial estimate for the 1500 ml Flow Test Cuvée release, not producer-published dates.",
       "supporting_source_ids":["context"],
       "supporting_source_urls":["https://example.org/synthetic-py-context"]}}
  ],
  "import_policy":{"review_required":true,"no_direct_production_publication":true}
}
$$, true);

set local role authenticated;
set local request.jwt.claim.sub = 'fa620000-0000-4000-8000-000000000001';
select is(public.get_wine_maturity('fa620000-0000-4000-8000-000000000010')
    ->> 'effective_source','model_estimate',
    'Before publication, the old model remains explicitly labelled');
select set_config('app.profile_flow_import',
    (public.import_drinking_window_profile_exchange(
        current_setting('app.profile_flow_document')::jsonb)->>'id'), true);
select is((public.import_drinking_window_profile_exchange(
    current_setting('app.profile_flow_document')::jsonb)->>'inserted')::boolean, false,
    'The complete profile is retained once across re-imports');
select is((public.preview_drinking_window_profile_exchange(
    current_setting('app.profile_flow_import')::uuid,
    current_setting('app.profile_flow_version')::uuid,
    current_setting('app.profile_flow_map')::jsonb)->'rows'->0->>'status'),
    'ready', 'Canonical identity mapping makes the exact release stageable');
select set_config('app.profile_flow_hash',
    public.preview_drinking_window_profile_exchange(
        current_setting('app.profile_flow_import')::uuid,
        current_setting('app.profile_flow_version')::uuid,
        current_setting('app.profile_flow_map')::jsonb)->>'preview_sha256', true);
select is((public.stage_drinking_window_profile_exchange(
    current_setting('app.profile_flow_import')::uuid,
    current_setting('app.profile_flow_version')::uuid,
    current_setting('app.profile_flow_hash'),
    'I checked the exact synthetic release, its three dates, and its context source before sharing.',
    true, current_setting('app.profile_flow_map')::jsonb)->>'staged')::integer, 1,
    'One curator stages and approves the mapped release in a single reviewed batch');

-- Import and approve a place profile at each fallback scope through the same
-- curator RPCs used by the application; membership is explicitly reviewed.
select set_config('app.flow_appellation_document', $$
{
  "format":"cellarmanager.place_profile","schema_version":"1.0.0",
  "dataset_version":"1.0.0","status":"draft_for_curator_review",
  "profile_kind":"appellation",
  "place":{"name":"Flow Test Appellation","region":"Flow Test Region","country_code":"FR","source_ids":["context"]},
  "sources":[{"id":"context","url":"https://example.org/synthetic-appellation"}],
  "ageing_groups":[{
    "id":"flow_appellation_red","name":"Synthetic appellation reds","color":"red",
    "definition":"Synthetic appellation group, explicitly restricted to its reviewed member.",
    "source_ids":["context"],
    "members":[{"kind":"place","name":"Flow Test Appellation",
      "rationale":"Explicit synthetic appellation member for the test.","source_ids":["context"]}],
    "windows":[{"vintage":2022,"first_trial_year":2024,"best_start_year":2027,
      "best_end_year":2035,"rationale":"Synthetic appellation editorial estimate.","source_ids":["context"]}]
  }]
}
$$,true);
select set_config('app.flow_region_document', $$
{
  "format":"cellarmanager.place_profile","schema_version":"1.0.0",
  "dataset_version":"1.0.0","status":"draft_for_curator_review",
  "profile_kind":"region",
  "place":{"name":"Flow Test Region","country_code":"FR","source_ids":["context"]},
  "sources":[{"id":"context","url":"https://example.org/synthetic-region"}],
  "ageing_groups":[{
    "id":"flow_region_red","name":"Synthetic regional reds","color":"red",
    "definition":"Synthetic regional group, explicitly restricted to its reviewed member.",
    "source_ids":["context"],
    "members":[{"kind":"place","name":"Flow Other Appellation",
      "rationale":"Explicit synthetic regional member for the test.","source_ids":["context"]}],
    "windows":[{"vintage":2022,"first_trial_year":2023,"best_start_year":2026,
      "best_end_year":2032,"rationale":"Synthetic regional editorial estimate.","source_ids":["context"]}]
  }]
}
$$,true);
select set_config('app.flow_appellation_import',
 (public.import_drinking_window_profile_exchange(current_setting('app.flow_appellation_document')::jsonb)->>'id'),true);
select set_config('app.flow_region_import',
 (public.import_drinking_window_profile_exchange(current_setting('app.flow_region_document')::jsonb)->>'id'),true);
select is((public.preview_drinking_window_place_profile_exchange(
 current_setting('app.flow_appellation_import')::uuid,current_setting('app.profile_flow_version')::uuid)
 ->'groups'->0->>'status'),'ready','The synthetic appellation profile resolves its explicit member');
select set_config('app.flow_place_hash',public.preview_drinking_window_place_profile_exchange(
 current_setting('app.flow_appellation_import')::uuid,current_setting('app.profile_flow_version')::uuid)->>'preview_sha256',true);
select is((public.stage_drinking_window_place_profile_exchange(
 current_setting('app.flow_appellation_import')::uuid,current_setting('app.profile_flow_version')::uuid,
 current_setting('app.flow_place_hash'),'Reviewed synthetic appellation group and its dates for this isolated test.',true)
 ->>'staged_windows')::integer,1,'The curator stages the appellation profile');
select is((public.preview_drinking_window_place_profile_exchange(
 current_setting('app.flow_region_import')::uuid,current_setting('app.profile_flow_version')::uuid)
 ->'groups'->0->>'status'),'ready','The synthetic region profile resolves its explicit member');
select set_config('app.flow_place_hash',public.preview_drinking_window_place_profile_exchange(
 current_setting('app.flow_region_import')::uuid,current_setting('app.profile_flow_version')::uuid)->>'preview_sha256',true);
select is((public.stage_drinking_window_place_profile_exchange(
 current_setting('app.flow_region_import')::uuid,current_setting('app.profile_flow_version')::uuid,
 current_setting('app.flow_place_hash'),'Reviewed synthetic region group and its dates for this isolated test.',true)
 ->>'staged_windows')::integer,1,'The curator stages the region profile');
select isnt(public.get_wine_maturity('fa620000-0000-4000-8000-000000000010')
    ->> 'effective_source','reviewed_reference',
    'A reviewed but unpublished row still cannot become live advice');
select is((public.check_drinking_window_working_draft(
    current_setting('app.profile_flow_version')::uuid)->>'issue_count')::integer, 0,
    'The complete-profile draft passes publication preflight');
select is((public.preview_drinking_window_publication_impact(
    current_setting('app.profile_flow_version')::uuid)->>'matched_count')::integer, 4,
    'Impact preview finds exact and broader matches in two separate cellars');
select ok((public.publish_reviewed_drinking_window_draft(
    current_setting('app.profile_flow_version')::uuid)->>'content_sha256') is not null,
    'The same curator publishes the complete-profile draft without a developer or second approval');
select is(public.get_wine_maturity('fa620000-0000-4000-8000-000000000010')
    ->> 'effective_source', 'reviewed_reference',
    'The published producer profile outranks the existing model estimate');
select is(public.get_wine_maturity('fa620000-0000-4000-8000-000000000010')
    #>> '{reference,best_end_year}','2038',
    'The exact published dates reach the wine-card reader');
select is(public.get_wine_maturity('fa620000-0000-4000-8000-000000000013')
    #>> '{reference,matched_scope}', 'appellation',
    'The published appellation profile reaches the first cellar reader');
set local request.jwt.claim.sub = 'fa620000-0000-4000-8000-000000000002';
select is(public.get_wine_maturity('fa620000-0000-4000-8000-000000000011')
    ->> 'effective_source', 'reviewed_reference',
    'The second cellar receives the same published profile window');
select is(public.get_wine_maturity('fa620000-0000-4000-8000-000000000014')
    #>> '{reference,matched_scope}', 'region',
    'The published region profile reaches the second cellar reader');
select throws_ok($test$
  select public.get_wine_maturity('fa620000-0000-4000-8000-000000000010')
$test$, '42501', null, 'A household member cannot read another household wine');
select is(public.set_wine_maturity_override('fa620000-0000-4000-8000-000000000011',
 2029,2031,2042,null,null,'Synthetic private dates')->>'effective_source','manual',
 'The second household can keep its own explicit dates');

reset role;
set local role service_role;
select is(public.set_drinking_window_reference_enabled(false,
    current_setting('app.profile_flow_version')::uuid,'Synthetic emergency rollback test'),false,
    'The trusted emergency switch disables the published version');
set local role authenticated;
set local request.jwt.claim.sub = 'fa620000-0000-4000-8000-000000000002';
select isnt(public.get_wine_maturity('fa620000-0000-4000-8000-000000000011')
    ->> 'effective_source','reviewed_reference',
    'Disabling the reference stops its advice in the second household');

-- Simulate a later active version, then restore the previous one by copying
-- it into a fresh draft. The existing version and its audit are immutable.
reset role;
insert into public.drinking_window_reference_versions(id,version_number)
values ('fa620000-0000-4000-8000-000000000016',998762);
select set_config('app.drinking_window_publication','on',true);
update public.drinking_window_reference_versions set status='superseded'
where id=current_setting('app.profile_flow_version')::uuid;
update public.drinking_window_reference_versions set status='active',published_at=now(),
 content_sha256=public.drinking_window_draft_fingerprint(id)
where id='fa620000-0000-4000-8000-000000000016';
select set_config('app.drinking_window_publication','off',true);
update private.drinking_window_runtime_switch set enabled=true,
 version_id='fa620000-0000-4000-8000-000000000016' where singleton;
set local role authenticated;
set local request.jwt.claim.sub = 'fa620000-0000-4000-8000-000000000002';
select throws_ok($test$
  select public.create_drinking_window_working_draft(current_setting('app.profile_flow_version')::uuid)
$test$, '42501', 'An active curator grant for this profile type is required',
 'A non-curator cannot restore a previous common reference');
set local request.jwt.claim.sub = 'fa620000-0000-4000-8000-000000000001';
select ok((public.get_drinking_window_release_workspace()->'versions') @>
 jsonb_build_array(jsonb_build_object('version_id',current_setting('app.profile_flow_version'),
                                      'status','superseded')),
 'The curator can find the previous published version');
select set_config('app.flow_restore',public.create_drinking_window_working_draft(
 current_setting('app.profile_flow_version')::uuid)->>'version_id',true);
select ok((public.check_drinking_window_working_draft(current_setting('app.flow_restore')::uuid)
 ->>'issue_count')::integer > 0,'A restored draft requires fresh review');
select throws_ok($test$
  select public.publish_reviewed_drinking_window_draft(current_setting('app.flow_restore')::uuid)
$test$, '23514', 'The draft still has publication issues',
 'Copying a previous version does not bypass review or publish it');

reset role;
create temp table restore_review_subjects as
select 'group'::text kind,id from public.drinking_window_ageing_groups
 where version_id=current_setting('app.flow_restore')::uuid
union all select 'membership',id from public.drinking_window_ageing_group_memberships
 where version_id=current_setting('app.flow_restore')::uuid
union all select 'row',id from public.drinking_window_reference_rows
 where version_id=current_setting('app.flow_restore')::uuid;
alter table restore_review_subjects add column subject_hash text;
update restore_review_subjects set subject_hash=private.drinking_window_review_subject_hash(
 current_setting('app.flow_restore')::uuid,kind,id);
grant select on restore_review_subjects to authenticated;
set local role authenticated;
select ok((select bool_and(public.record_drinking_window_reference_review(
 current_setting('app.flow_restore')::uuid,kind,id,subject_hash,'approve',
 'Reviewed this synthetic restored reference and its evidence.') is not null)
 from restore_review_subjects),'The curator reviews each restored subject');
select is((public.check_drinking_window_working_draft(current_setting('app.flow_restore')::uuid)
 ->>'issue_count')::integer,0,'The reviewed restored draft passes preflight');
select ok((public.preview_drinking_window_publication_impact(current_setting('app.flow_restore')::uuid)
 ->>'content_sha256') is not null,'The curator previews the restored draft impact');
select ok((public.publish_reviewed_drinking_window_draft(current_setting('app.flow_restore')::uuid)
 ->>'content_sha256') is not null,'The reviewed restored draft can be published');
select is(public.get_wine_maturity('fa620000-0000-4000-8000-000000000010')
 #>> '{reference,best_end_year}','2038','The restored producer dates are visible again');
set local request.jwt.claim.sub = 'fa620000-0000-4000-8000-000000000002';
select is(public.get_wine_maturity('fa620000-0000-4000-8000-000000000011')
 ->> 'effective_source','manual','Republication preserves the other household’s private dates');
select is(public.get_wine_maturity('fa620000-0000-4000-8000-000000000011')
 #>> '{override,best_end_year}','2042','The private window is not overwritten during restoration');

select * from finish();
rollback;
