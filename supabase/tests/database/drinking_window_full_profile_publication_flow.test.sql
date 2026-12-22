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
insert into public.enrichment_places(id,parent_id,place_type,canonical_name) values
 ('fa620000-0000-4000-8000-000000000020',null,'region','Flow Test Region Ambiguous'),
 ('fa620000-0000-4000-8000-000000000021',null,'region','Flow Test Other Region');
insert into public.enrichment_place_aliases(place_id,alias_value) values
 ('fa620000-0000-4000-8000-000000000005','Flow Test Region Alias'),
 ('fa620000-0000-4000-8000-000000000005','Flow Test Region Ambiguous'),
 ('fa620000-0000-4000-8000-000000000006','Flow Test Appellation Alias');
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
 (select private.maturity_enrichment_input_fingerprint(w) from public.wines w where w.id='fa620000-0000-4000-8000-000000000010'),'{"schema_version":1,"state":"ready","urgency":"ready","first_trial_year":2023,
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
select set_config('app.alias_flow_version',gen_random_uuid()::text,true);
insert into public.drinking_window_reference_versions(id,version_number)
values(current_setting('app.alias_flow_version')::uuid,
 (select max(version_number)+1 from public.drinking_window_reference_versions));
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
    ->> 'effective_source','unavailable',
    'An old model without a supporting profile is withheld before publication');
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
select set_config('app.flow_region_alias_import',(public.import_drinking_window_profile_exchange(
 jsonb_set(jsonb_set(current_setting('app.flow_region_document')::jsonb,'{dataset_version}','"1.0.10"'::jsonb),
 '{place,name}','"Flow Test Region Alias"'::jsonb))->>'id'),true);
select is(public.preview_drinking_window_place_profile_exchange(current_setting('app.flow_region_alias_import')::uuid,
 current_setting('app.profile_flow_version')::uuid)->'groups'->0->>'region_id',
 'fa620000-0000-4000-8000-000000000005','A region profile reuses a known common alias');
select set_config('app.flow_appellation_alias_import',(public.import_drinking_window_profile_exchange(
 jsonb_set(jsonb_set(jsonb_set(current_setting('app.flow_appellation_document')::jsonb,'{dataset_version}','"1.0.10"'::jsonb),
 '{place,name}','"Flow Test Appellation Alias"'::jsonb),'{place,region}','"Flow Test Region Alias"'::jsonb))->>'id'),true);
select is(public.preview_drinking_window_place_profile_exchange(current_setting('app.flow_appellation_alias_import')::uuid,
 current_setting('app.profile_flow_version')::uuid)->'groups'->0->>'appellation_id',
 'fa620000-0000-4000-8000-000000000006','An appellation profile reuses common aliases under the confirmed parent region');
select is((public.stage_selected_drinking_window_place_profile(current_setting('app.flow_region_alias_import')::uuid,
 current_setting('app.alias_flow_version')::uuid,public.preview_selectable_drinking_window_place_profile(
 current_setting('app.flow_region_alias_import')::uuid,current_setting('app.alias_flow_version')::uuid)->>'preview_sha256',
 'Reviewed the synthetic region alias and its selected window.',true,array['flow_region_red:2022'])->>'staged')::integer,1,
 'A region profile using a known alias can stage its selected window');
select is((public.stage_selected_drinking_window_place_profile(current_setting('app.flow_appellation_alias_import')::uuid,
 current_setting('app.alias_flow_version')::uuid,public.preview_selectable_drinking_window_place_profile(
 current_setting('app.flow_appellation_alias_import')::uuid,current_setting('app.alias_flow_version')::uuid)->>'preview_sha256',
 'Reviewed the synthetic appellation alias and its selected window.',true,array['flow_appellation_red:2022'])->>'staged')::integer,1,
 'An appellation profile using known aliases can stage its selected window');
select set_config('app.flow_region_ambiguous_import',(public.import_drinking_window_profile_exchange(
 jsonb_set(jsonb_set(current_setting('app.flow_region_document')::jsonb,'{dataset_version}','"1.0.11"'::jsonb),
 '{place,name}','"Flow Test Region Ambiguous"'::jsonb))->>'id'),true);
select is(public.preview_drinking_window_place_profile_exchange(current_setting('app.flow_region_ambiguous_import')::uuid,
 current_setting('app.profile_flow_version')::uuid)->'groups'->0->>'status','quarantined',
 'A region name that matches an alias and a different canonical name is not guessed');
select set_config('app.flow_wrong_parent_import',(public.import_drinking_window_profile_exchange(
 jsonb_set(jsonb_set(jsonb_set(current_setting('app.flow_appellation_document')::jsonb,'{dataset_version}','"1.0.11"'::jsonb),
 '{place,name}','"Flow Test Appellation Alias"'::jsonb),'{place,region}','"Flow Test Other Region"'::jsonb))->>'id'),true);
select is(public.preview_drinking_window_place_profile_exchange(current_setting('app.flow_wrong_parent_import')::uuid,
 current_setting('app.profile_flow_version')::uuid)->'groups'->0->>'status','quarantined',
 'An appellation alias never bypasses the selected parent region');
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

-- The same reviewed regional candidate can be checked separately without
-- selecting or modifying its producer and appellation neighbours. This is
-- still an internal preflight, not a selective publication.
reset role;
select set_config('app.synthetic_region_candidate',(select id::text from public.drinking_window_reference_rows
 where version_id=current_setting('app.profile_flow_version')::uuid and scope='region'),true);
select ok(not has_function_privilege('anon','public.prepare_common_library_revision(uuid,uuid,text,uuid,text,text)','execute'),
 'Anonymous users cannot prepare a shared revision');
set local role authenticated;
set local request.jwt.claim.sub = 'fa620000-0000-4000-8000-000000000002';
select throws_ok($test$select public.get_common_library_revision_candidate(current_setting('app.synthetic_region_candidate')::uuid)$test$,
 '42501','An active curator grant for this profile type is required','A regular household owner cannot inspect the curator preparation');
select throws_ok($test$select public.publish_common_library_revision(gen_random_uuid(),repeat('0',64))$test$,
 '42501','An active curator grant for this profile type is required','A regular household owner cannot publish common knowledge');
select throws_ok($test$select public.prepare_common_library_restore(gen_random_uuid(),gen_random_uuid(),'Synthetic restoration request.')$test$,
 '42501','An active curator grant for this profile type is required','A regular household owner cannot prepare a common restore');
select throws_ok($test$select public.get_common_library_publication_history()$test$,
 '42501','An active curator grant for this profile type is required','A regular household owner cannot inspect curator publication history');
select throws_ok($test$select public.preview_common_library_restore(gen_random_uuid())$test$,
 '42501','An active curator grant for this profile type is required','A regular household owner cannot inspect a restore comparison');
select throws_ok($test$select public.publish_common_library_restore(gen_random_uuid(),repeat('0',64),gen_random_uuid())$test$,
 '42501','An active curator grant for this profile type is required','A regular household owner cannot publish a restored common reference');
set local request.jwt.claim.sub = 'fa620000-0000-4000-8000-000000000001';
select set_config('app.synthetic_candidate_info',public.get_common_library_revision_candidate(
 current_setting('app.synthetic_region_candidate')::uuid)::text,true);
select set_config('app.synthetic_selective_revision',public.prepare_common_library_revision(
 'fa620000-0000-4000-8000-000000000016',current_setting('app.synthetic_region_candidate')::uuid,
 current_setting('app.synthetic_candidate_info')::jsonb->>'candidate_sha256',null,null,
 'Synthetic regional profile added after checking its provenance.')->>'version_id',true);
select is(public.prepare_common_library_revision('fa620000-0000-4000-8000-000000000016',
 current_setting('app.synthetic_region_candidate')::uuid,current_setting('app.synthetic_candidate_info')::jsonb->>'candidate_sha256',
 null,null,'Synthetic regional profile added after checking its provenance.')->>'version_id',
 current_setting('app.synthetic_selective_revision'),'The application can retry preparation without duplicate changes');
select is(public.preview_common_library_revision(current_setting('app.synthetic_selective_revision')::uuid)
 ->'changes'->0->>'region_name','Flow Test Region','The application preview names the selected region');
select ok(jsonb_array_length(public.preview_common_library_revision(current_setting('app.synthetic_selective_revision')::uuid)
 ->'changes'->0->'sources')>0,'The application preview includes the selected source provenance');
select throws_ok($test$select public.prepare_common_library_revision('fa620000-0000-4000-8000-000000000016',
 current_setting('app.synthetic_region_candidate')::uuid,current_setting('app.synthetic_candidate_info')::jsonb->>'candidate_sha256',
 null,null,'A different explanation for the same request.')$test$,
 '23514','This request already describes another revision','A request identifier cannot silently change its contents');
reset role;
select is((select count(*) from private.drinking_window_revision_readiness_issues(
 current_setting('app.synthetic_selective_revision')::uuid)),0::bigint,
 'A reviewed region can pass selective checks without publishing unrelated profiles');
select is((public.check_common_library_revision(current_setting('app.synthetic_selective_revision')::uuid,
 private.drinking_window_revision_fingerprint(current_setting('app.synthetic_selective_revision')::uuid))->>'issue_count')::integer,
 0,'The checked selective preflight records zero blockers');
select set_config('app.synthetic_selective_hash',private.drinking_window_revision_fingerprint(
 current_setting('app.synthetic_selective_revision')::uuid),true);
select throws_ok($test$select private.materialize_drinking_window_revision(
 current_setting('app.synthetic_selective_revision')::uuid,current_setting('app.synthetic_selective_hash'))$test$,
 '42501','Materialization requires the atomic publication transaction',
 'A checked draft cannot be materialized outside the guarded transaction');
select throws_ok($test$select private.publish_drinking_window_selective_revision(
 current_setting('app.synthetic_selective_revision')::uuid,current_setting('app.synthetic_selective_hash'))$test$,
 '23514','Review the current selective impact before publication',
 'A selective publication requires its own impact preview');
select set_config('app.drinking_window_selective_commit','on',true);
select throws_ok($test$select * from public.publish_drinking_window_reference(
 current_setting('app.synthetic_selective_revision')::uuid)$test$,
 '23514','A selective revision cannot use the legacy publisher',
 'The old global publisher rejects selective drafts even with the transaction flag');
select set_config('app.drinking_window_selective_commit','off',true);
select set_config('app.synthetic_source_count',(select count(*)::text from public.enrichment_sources),true);
select is((public.preview_common_library_revision_impact(current_setting('app.synthetic_selective_revision')::uuid,
 current_setting('app.synthetic_selective_hash'))->'summary'->>'additions')::integer,1,
 'The selective impact preview reports exactly one addition');
select throws_ok($test$select private.publish_drinking_window_selective_revision(
 current_setting('app.synthetic_selective_revision')::uuid,repeat('0',64))$test$,
 '40001','The revision changed; check it again','A stale publication fingerprint is rejected');
set local request.jwt.claim.sub = 'fa620000-0000-4000-8000-000000000002';
select throws_ok($test$select private.publish_drinking_window_selective_revision(
 current_setting('app.synthetic_selective_revision')::uuid,current_setting('app.synthetic_selective_hash'))$test$,
 '42501','An active curator grant for this profile type is required','A household owner without curator rights cannot publish');
set local request.jwt.claim.sub = 'fa620000-0000-4000-8000-000000000001';
create function pg_temp.abort_synthetic_selective_insert() returns trigger language plpgsql as $$
begin
  if new.version_id=current_setting('app.synthetic_selective_revision')::uuid then
    raise exception 'Synthetic failure after group preparation';
  end if;
  return new;
end;
$$;
create trigger synthetic_abort_selective_insert before insert on public.drinking_window_reference_rows
for each row execute function pg_temp.abort_synthetic_selective_insert();
select throws_ok($test$select private.publish_drinking_window_selective_revision(
 current_setting('app.synthetic_selective_revision')::uuid,current_setting('app.synthetic_selective_hash'))$test$,
 'P0001','Synthetic failure after group preparation','A failure during publication aborts the operation');
drop trigger synthetic_abort_selective_insert on public.drinking_window_reference_rows;
select is((select count(*) from private.drinking_window_revision_group_copies
 where version_id=current_setting('app.synthetic_selective_revision')::uuid),0::bigint,
 'Failed publication rolls back partially created groups');
select is((select status from public.drinking_window_reference_versions
 where id=current_setting('app.synthetic_selective_revision')::uuid),'draft',
 'Failed publication leaves the revision unpublished');
set local role authenticated;
select is((public.publish_common_library_revision(current_setting('app.synthetic_selective_revision')::uuid,
 current_setting('app.synthetic_selective_hash'))->>'change_count')::integer,1,
 'The checked regional change is published atomically as one new fact');
select is((public.publish_common_library_revision(current_setting('app.synthetic_selective_revision')::uuid,
 current_setting('app.synthetic_selective_hash'))->>'reused')::boolean,true,
 'Retrying the same publication is idempotent');
select is((public.get_common_library_revision_candidate(current_setting('app.synthetic_region_candidate')::uuid)
 ->>'unchanged')::boolean,true,'An identical re-import is recognized after publication');
reset role;
select is((select count(*) from private.drinking_window_version_members
 where version_id=current_setting('app.synthetic_selective_revision')::uuid),1::bigint,
 'Only the selected regional window is in the new snapshot');
select is((select count(*)::text from public.enrichment_sources),current_setting('app.synthetic_source_count'),
 'Materializing a change reuses rather than duplicates sources');
select ok((select jsonb_array_length(source_snapshot->'evidence')>0
 and jsonb_array_length(source_snapshot->'reviews')>0 and jsonb_array_length(source_snapshot->'notes')>0
 and jsonb_array_length(source_snapshot->'approval_subjects')>0
 from private.drinking_window_revision_materializations
 where version_id=current_setting('app.synthetic_selective_revision')::uuid),
 'The source, curator decisions and change reason are retained in the audit snapshot');
select is((select count(*) from public.drinking_window_reference_rows
 where version_id=current_setting('app.profile_flow_version')::uuid),3::bigint,
 'Selective checking leaves all three source draft windows untouched');
select set_config('app.synthetic_published_region_row',(select reference_row_id::text
 from private.drinking_window_version_members where version_id=current_setting('app.synthetic_selective_revision')::uuid),true);
select set_config('app.synthetic_producer_revision',private.prepare_drinking_window_revision(
 'fa620000-0000-4000-8000-000000000017','producer',
 'fa620000-0000-4000-8000-000000000007')->>'version_id',true);
select set_config('app.synthetic_producer_candidate',(select id::text from public.drinking_window_reference_rows
 where version_id=current_setting('app.profile_flow_version')::uuid and scope='release'),true);
select set_config('app.synthetic_producer_change',private.stage_drinking_window_revision_change(
 current_setting('app.synthetic_producer_revision')::uuid,'add',null,null,
 current_setting('app.synthetic_producer_candidate')::uuid,
 private.drinking_window_selective_subject_hash(current_setting('app.synthetic_producer_candidate')::uuid))->>'change_id',true);
select private.record_drinking_window_revision_change_reason(current_setting('app.synthetic_producer_change')::uuid,
 'Synthetic producer profile added after checking its provenance.');
select set_config('app.synthetic_producer_hash',private.drinking_window_revision_fingerprint(
 current_setting('app.synthetic_producer_revision')::uuid),true);
select is((private.record_drinking_window_selective_preflight(current_setting('app.synthetic_producer_revision')::uuid,
 current_setting('app.synthetic_producer_hash'))->>'issue_count')::integer,0,
 'A second profile passes its own selective preflight');
select is((private.record_drinking_window_selective_impact(current_setting('app.synthetic_producer_revision')::uuid,
 current_setting('app.synthetic_producer_hash'))->'summary'->>'unchanged')::integer,1,
 'The second impact preview explicitly preserves the first published window');
select is((private.publish_drinking_window_selective_revision(current_setting('app.synthetic_producer_revision')::uuid,
 current_setting('app.synthetic_producer_hash'))->>'change_count')::integer,1,
 'A second profile can be published independently');
select is((select reference_row_id::text from private.drinking_window_version_members
 where version_id=current_setting('app.synthetic_producer_revision')::uuid
   and reference_row_id=current_setting('app.synthetic_published_region_row')::uuid),
 current_setting('app.synthetic_published_region_row'),'A later publication reuses the first fact without duplicating it');
select is((select count(*) from public.drinking_window_reference_rows
 where version_id=current_setting('app.profile_flow_version')::uuid),3::bigint,
 'Successive selective releases preserve the entire source draft');
select set_config('app.synthetic_published_producer_row',(select m.reference_row_id::text
 from private.drinking_window_version_members m join public.drinking_window_reference_rows r on r.id=m.reference_row_id
 where m.version_id=current_setting('app.synthetic_producer_revision')::uuid and r.scope='release'),true);
select set_config('app.synthetic_correction_source',gen_random_uuid()::text,true);
insert into public.drinking_window_reference_versions(id,version_number)
values(current_setting('app.synthetic_correction_source')::uuid,
 (select max(version_number)+1 from public.drinking_window_reference_versions));
select set_config('app.synthetic_region_revised_document',jsonb_set(jsonb_set(
 current_setting('app.flow_region_document')::jsonb,'{dataset_version}','"1.0.1"'::jsonb),
 '{ageing_groups,0,windows,0,best_end_year}','2034'::jsonb)::text,true);
select set_config('app.synthetic_region_revised_import',(public.import_drinking_window_profile_exchange(
 current_setting('app.synthetic_region_revised_document')::jsonb)->>'id'),true);
select set_config('app.synthetic_region_revised_hash',(public.preview_drinking_window_place_profile_exchange(
 current_setting('app.synthetic_region_revised_import')::uuid,
 current_setting('app.synthetic_correction_source')::uuid)->>'preview_sha256'),true);
select is((public.stage_drinking_window_place_profile_exchange(
 current_setting('app.synthetic_region_revised_import')::uuid,current_setting('app.synthetic_correction_source')::uuid,
 current_setting('app.synthetic_region_revised_hash'),'Synthetic regional correction reviewed for an isolated test.',true)
 ->>'staged_windows')::integer,1,'A new reviewed regional revision can be prepared independently');
select set_config('app.synthetic_corrected_candidate',(select id::text from public.drinking_window_reference_rows
 where version_id=current_setting('app.synthetic_correction_source')::uuid and scope='region'),true);
select set_config('app.synthetic_correction_revision',private.prepare_drinking_window_revision(
 'fa620000-0000-4000-8000-000000000018','region',
 'fa620000-0000-4000-8000-000000000005')->>'version_id',true);
select set_config('app.synthetic_correction_change',private.stage_drinking_window_revision_change(
 current_setting('app.synthetic_correction_revision')::uuid,'modify',
 current_setting('app.synthetic_published_region_row')::uuid,
 private.drinking_window_selective_subject_hash(current_setting('app.synthetic_published_region_row')::uuid),
 current_setting('app.synthetic_corrected_candidate')::uuid,
 private.drinking_window_selective_subject_hash(current_setting('app.synthetic_corrected_candidate')::uuid))->>'change_id',true);
select private.record_drinking_window_revision_change_reason(current_setting('app.synthetic_correction_change')::uuid,
 'Synthetic regional correction after checking the revised sources.');
select set_config('app.synthetic_correction_hash',private.drinking_window_revision_fingerprint(
 current_setting('app.synthetic_correction_revision')::uuid),true);
select is((private.record_drinking_window_selective_preflight(current_setting('app.synthetic_correction_revision')::uuid,
 current_setting('app.synthetic_correction_hash'))->>'issue_count')::integer,0,
 'The corrected region passes a separate selective preflight');
select is((private.record_drinking_window_selective_impact(current_setting('app.synthetic_correction_revision')::uuid,
 current_setting('app.synthetic_correction_hash'))->'summary'->>'corrections')::integer,1,
 'The impact preview distinguishes a correction from an addition');
select is((private.publish_drinking_window_selective_revision(current_setting('app.synthetic_correction_revision')::uuid,
 current_setting('app.synthetic_correction_hash'))->>'change_count')::integer,1,
 'One reviewed regional correction is published');
select ok(exists (select 1 from private.drinking_window_version_members
 where version_id=current_setting('app.synthetic_correction_revision')::uuid
   and reference_row_id=current_setting('app.synthetic_published_producer_row')::uuid),
 'Correcting the region retains the already published producer fact');
select ok(not exists (select 1 from private.drinking_window_version_members
 where version_id=current_setting('app.synthetic_correction_revision')::uuid
   and reference_row_id=current_setting('app.synthetic_published_region_row')::uuid),
 'The old regional revision is no longer active but remains in history');
select is(private.drinking_window_active_match('fa620000-0000-4000-8000-000000000010')->>'matched_scope',
 'release','The producer remains active after the region correction');
select is(private.drinking_window_active_match('fa620000-0000-4000-8000-000000000014')->>'best_end_year',
 '2034','The corrected regional dates are active before restoration');
select set_config('app.synthetic_restore_revision',private.prepare_drinking_window_selective_restore(
 'fa620000-0000-4000-8000-000000000019',current_setting('app.synthetic_selective_revision')::uuid,
 'Restore the earlier synthetic shared reference after review.')->>'version_id',true);
select throws_ok($test$select public.create_drinking_window_working_draft(
 current_setting('app.synthetic_selective_revision')::uuid)$test$,
 '23514','Use the history restoration comparison for selective versions',
 'The legacy copier cannot silently omit selective reference members');
select is((select (item->>'window_count')::integer from jsonb_array_elements(
 public.get_common_library_publication_history()->'items') item
 where item->>'version_id'=current_setting('app.synthetic_correction_revision')),2,
 'Publication history counts actual reused selective members');
select ok(exists (select 1 from jsonb_array_elements(public.get_common_library_publication_history()->'restores') item
 where item->>'version_id'=current_setting('app.synthetic_restore_revision')),
 'An interrupted restoration remains available to review');
select ok(exists (select 1 from jsonb_array_elements(public.preview_common_library_restore(
 current_setting('app.synthetic_restore_revision')::uuid)->'changes') item
 where item->>'action'='remove' and item->>'producer_name'='Flow Test Producer'),
 'The restore comparison names the producer affected by a removal');
select is((private.preview_drinking_window_selective_restore(current_setting('app.synthetic_restore_revision')::uuid)
 ->'summary'->>'removals')::integer,1,'Restore preview makes the producer removal explicit');
select is((private.preview_drinking_window_selective_restore(current_setting('app.synthetic_restore_revision')::uuid)
 ->'summary'->>'corrections')::integer,1,'Restore preview makes the regional date change explicit');
update public.enrichment_curator_eligibilities set eligibility_status='revoked',revoked_at=now()
where user_id='fa620000-0000-4000-8000-000000000001';
select ok(exists (select 1 from private.drinking_window_restore_issues(current_setting('app.synthetic_restore_revision')::uuid)
 where issue_code='historical_approval_no_longer_valid'),
 'Restoration blocks a previous approval when the reviewer no longer has permission');
update public.enrichment_curator_eligibilities set eligibility_status='active',revoked_at=null
where user_id='fa620000-0000-4000-8000-000000000001';
select set_config('app.synthetic_restore_hash',private.drinking_window_restore_fingerprint(
 current_setting('app.synthetic_restore_revision')::uuid),true);
select throws_ok($test$select private.publish_drinking_window_selective_restore(
 current_setting('app.synthetic_restore_revision')::uuid,current_setting('app.synthetic_restore_hash'),gen_random_uuid())$test$,
 '23514','A current successful restore comparison is required','Restoration requires a reviewed current comparison');
select set_config('app.synthetic_restore_check',(private.check_drinking_window_selective_restore(
 current_setting('app.synthetic_restore_revision')::uuid,current_setting('app.synthetic_restore_hash'))->>'check_id'),true);
select is((private.publish_drinking_window_selective_restore(current_setting('app.synthetic_restore_revision')::uuid,
 current_setting('app.synthetic_restore_hash'),current_setting('app.synthetic_restore_check')::uuid)->>'reused')::boolean,false,
 'A reviewed previous selective version is restored as a new publication');
select is((private.publish_drinking_window_selective_restore(current_setting('app.synthetic_restore_revision')::uuid,
 current_setting('app.synthetic_restore_hash'),current_setting('app.synthetic_restore_check')::uuid)->>'reused')::boolean,true,
 'Retrying the restoration is idempotent');
select is((select reference_row_id::text from private.drinking_window_version_members
 where version_id=current_setting('app.synthetic_restore_revision')::uuid),
 current_setting('app.synthetic_published_region_row'),'Restoration reuses the original window without copying it');
select is((select count(*) from public.drinking_window_reference_rows
 where version_id=current_setting('app.profile_flow_version')::uuid),3::bigint,
 'Restoration does not modify the original research draft');
set local role authenticated;
set local request.jwt.claim.sub = 'fa620000-0000-4000-8000-000000000002';
select is(public.get_wine_maturity('fa620000-0000-4000-8000-000000000014') #>> '{reference,matched_scope}',
 'region','The selectively published region reaches another household');
select is(public.get_wine_maturity('fa620000-0000-4000-8000-000000000014') #>> '{reference,best_end_year}',
 '2032','The second household receives the restored regional dates');
set local request.jwt.claim.sub = 'fa620000-0000-4000-8000-000000000001';
select isnt(public.get_wine_maturity('fa620000-0000-4000-8000-000000000010') #>> '{reference,matched_scope}',
 'release','Restoring the earlier version removes the later producer window as previewed');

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
select is(public.set_wine_maturity_override_checked('fa620000-0000-4000-8000-000000000011', public.get_wine_maturity('fa620000-0000-4000-8000-000000000011')->>'wine_identity_token',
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

-- A pre-existing whole-version publication can also be restored by
-- reference, provided its original fingerprint, evidence and reviews match.
reset role;
set local request.jwt.claim.sub = 'fa620000-0000-4000-8000-000000000001';
select is(private.drinking_window_historical_fingerprint(current_setting('app.profile_flow_version')::uuid),
 (select content_sha256 from public.drinking_window_reference_versions where id=current_setting('app.profile_flow_version')::uuid),
 'The legacy version still matches its published sources and review fingerprint');
select set_config('app.synthetic_legacy_restore',private.prepare_drinking_window_selective_restore(
 'fa620000-0000-4000-8000-000000000020',current_setting('app.profile_flow_version')::uuid,
 'Restore the previously published synthetic legacy reference.')->>'version_id',true);
select is((private.preview_drinking_window_selective_restore(current_setting('app.synthetic_legacy_restore')::uuid)
 ->'summary'->>'unchanged')::integer,3,'Equivalent historical facts are recognized without false differences');
select is((private.preview_drinking_window_selective_restore(current_setting('app.synthetic_legacy_restore')::uuid)
 ->'summary'->>'corrections')::integer,0,'Copied identifiers do not create false corrections');
update public.enrichment_curator_eligibilities set rationale='A different synthetic curator grant explanation.'
where user_id='fa620000-0000-4000-8000-000000000001';
select ok(exists(select 1 from private.drinking_window_restore_issues(current_setting('app.synthetic_legacy_restore')::uuid)
 where issue_code='historical_source_changed'),
 'Changed historical source or approval metadata blocks a legacy restore');
update public.enrichment_curator_eligibilities set rationale='Tests the complete profile exchange through publication.'
where user_id='fa620000-0000-4000-8000-000000000001';
select set_config('app.synthetic_legacy_restore_hash',private.drinking_window_restore_fingerprint(
 current_setting('app.synthetic_legacy_restore')::uuid),true);
create temporary table synthetic_legacy_restore_check as select private.check_drinking_window_selective_restore(
 current_setting('app.synthetic_legacy_restore')::uuid,current_setting('app.synthetic_legacy_restore_hash')) result;
select is((select (result->>'issue_count')::integer from synthetic_legacy_restore_check),0,
 'An unchanged reviewed legacy publication passes no-copy restore checks');
select is((select count(*) from public.drinking_window_reference_rows
 where version_id=current_setting('app.synthetic_legacy_restore')::uuid),0::bigint,
 'Restoring a legacy version does not copy its window facts');
select is((private.publish_drinking_window_selective_restore(current_setting('app.synthetic_legacy_restore')::uuid,
 current_setting('app.synthetic_legacy_restore_hash'),(select (result->>'check_id')::uuid from synthetic_legacy_restore_check))
 ->>'reused')::boolean,false,'The checked legacy reference can be restored as a new no-copy publication');
set local role authenticated;
set local request.jwt.claim.sub = 'fa620000-0000-4000-8000-000000000002';
select is(public.get_wine_maturity('fa620000-0000-4000-8000-000000000011')->>'effective_source',
 'manual','No-copy restoration leaves another household’s private window intact');
reset role;
set local request.jwt.claim.sub = 'fa620000-0000-4000-8000-000000000001';
select set_config('app.synthetic_second_legacy_restore',private.prepare_drinking_window_selective_restore(
 'fa620000-0000-4000-8000-000000000021',current_setting('app.flow_restore')::uuid,
 'Restore a second synthetic legacy publication for comparison.')->>'version_id',true);
select set_config('app.synthetic_second_legacy_hash',private.drinking_window_restore_fingerprint(
 current_setting('app.synthetic_second_legacy_restore')::uuid),true);
select set_config('app.synthetic_second_legacy_check',(private.check_drinking_window_selective_restore(
 current_setting('app.synthetic_second_legacy_restore')::uuid,current_setting('app.synthetic_second_legacy_hash'))->>'check_id'),true);
select private.publish_drinking_window_selective_restore(current_setting('app.synthetic_second_legacy_restore')::uuid,
 current_setting('app.synthetic_second_legacy_hash'),current_setting('app.synthetic_second_legacy_check')::uuid);
select set_config('app.synthetic_mixed_restore',private.prepare_drinking_window_selective_restore(
 'fa620000-0000-4000-8000-000000000022',current_setting('app.synthetic_legacy_restore')::uuid,
 'Restore a selective state containing previously reviewed legacy facts.')->>'version_id',true);
select is((select count(*) from private.drinking_window_restore_issues(current_setting('app.synthetic_mixed_restore')::uuid)),0::bigint,
 'A selective snapshot can restore unchanged, historically verified legacy facts');

-- Publish a separate synthetic fact, then update an existing window. The
-- combined publisher must carry the fact, preserve private cellar choices,
-- and roll back both manifests if activation fails.
insert into public.enrichment_sources(id,source_key,source_name,source_kind)
 values('fa620000-0000-4000-8000-000000000030','flow-combined-source','Synthetic combined source','producer');
insert into public.enrichment_source_policies(id,source_id,policy_version,effective_from,status,terms_checked_on,evidence_url,
 display_right,normalized_storage_right,raw_payload_storage_right,offline_sync_right,retention_right,cross_household_reuse_right)
 values('fa620000-0000-4000-8000-000000000031','fa620000-0000-4000-8000-000000000030',1,current_date,'reviewed',current_date,
 'https://example.invalid/terms','allowed','allowed','prohibited','prohibited','allowed','allowed');
insert into public.enrichment_evidence(id,source_id,source_policy_id,source_record_url,content_mode,claim_type,scope_level,producer_id,
 review_status,reviewed_by,reviewed_at) values('fa620000-0000-4000-8000-000000000032','fa620000-0000-4000-8000-000000000030',
 'fa620000-0000-4000-8000-000000000031','https://example.invalid/producer','pointer-only','producer-style','producer',
 'fa620000-0000-4000-8000-000000000007','reviewed','fa620000-0000-4000-8000-000000000001',now());
set local role authenticated;
select set_config('app.combined_fact',(public.create_common_library_narrative_draft('fa620000-0000-4000-8000-000000000033',
 'producer','fa620000-0000-4000-8000-000000000007','producer_statement','history','Synthetic domain history','fr')->>'revision_id'),true);
select public.attach_common_library_fact_evidence(current_setting('app.combined_fact')::uuid,'fa620000-0000-4000-8000-000000000032','supports');
select set_config('app.combined_fact_hash',public.get_common_library_fact_review(current_setting('app.combined_fact')::uuid)->>'content_sha256',true);
select public.review_common_library_fact(current_setting('app.combined_fact')::uuid,current_setting('app.combined_fact_hash'),'Synthetic producer information checked.');
select set_config('app.combined_fact_version',(public.prepare_common_library_fact_revision('fa620000-0000-4000-8000-000000000034',
 current_setting('app.combined_fact')::uuid,current_setting('app.combined_fact_hash'),'Add synthetic producer history.')->>'version_id'),true);
select set_config('app.combined_fact_preview',public.preview_common_library_fact_revision(current_setting('app.combined_fact_version')::uuid)->>'content_sha256',true);
select set_config('app.combined_fact_check',(public.check_common_library_fact_revision(current_setting('app.combined_fact_version')::uuid,
 current_setting('app.combined_fact_preview'))->>'check_id'),true);
select public.publish_common_library_fact_revision(current_setting('app.combined_fact_version')::uuid,
 current_setting('app.combined_fact_preview'),current_setting('app.combined_fact_check')::uuid);
select set_config('app.combined_window_candidate',public.get_common_library_revision_candidate(current_setting('app.synthetic_corrected_candidate')::uuid)::text,true);
select set_config('app.combined_window_version',(public.prepare_common_library_revision('fa620000-0000-4000-8000-000000000035',
 current_setting('app.synthetic_corrected_candidate')::uuid,current_setting('app.combined_window_candidate')::jsonb->>'candidate_sha256',
 (current_setting('app.combined_window_candidate')::jsonb->>'previous_id')::uuid,
 current_setting('app.combined_window_candidate')::jsonb->>'previous_sha256','Synthetic region correction with facts preserved.')->>'version_id'),true);
select set_config('app.combined_window_hash',public.preview_common_library_revision(current_setting('app.combined_window_version')::uuid)->>'preflight_sha256',true);
select is((public.check_common_library_revision(current_setting('app.combined_window_version')::uuid,current_setting('app.combined_window_hash'))->>'issue_count')::integer,
 0,'Window and fact baseline pass the combined selective preflight');
select public.preview_common_library_revision_impact(current_setting('app.combined_window_version')::uuid,current_setting('app.combined_window_hash'));
reset role;
create function pg_temp.abort_combined_window_activation() returns trigger language plpgsql as $$
begin if new.id=current_setting('app.combined_window_version')::uuid and new.status='active' then
  raise exception using errcode='P0001',message='Synthetic combined window failure'; end if; return new; end $$;
create trigger synthetic_abort_combined_window after update on public.drinking_window_reference_versions
 for each row execute function pg_temp.abort_combined_window_activation();
set local role authenticated;
select throws_ok($test$select public.publish_common_library_revision(current_setting('app.combined_window_version')::uuid,
 current_setting('app.combined_window_hash'))$test$,'P0001','Synthetic combined window failure',
 'A combined window activation failure rolls back the entire release');
reset role;
select is((select count(*) from private.common_library_fact_version_members where version_id=current_setting('app.combined_window_version')::uuid),0::bigint,
 'Failed combined publication leaves no partial common fact manifest');
select is((select status from public.drinking_window_reference_versions where id=current_setting('app.combined_fact_version')::uuid),'active',
 'Failed combined publication keeps the previous common reference active');
drop trigger synthetic_abort_combined_window on public.drinking_window_reference_versions;
set local role authenticated;
select is((public.publish_common_library_revision(current_setting('app.combined_window_version')::uuid,
 current_setting('app.combined_window_hash'))->>'reused')::boolean,false,'A checked window can be published with existing facts');
select is((public.publish_common_library_revision(current_setting('app.combined_window_version')::uuid,
 current_setting('app.combined_window_hash'))->>'reused')::boolean,true,'A combined window publication retry is idempotent');
reset role;
select ok(exists(select 1 from private.common_library_fact_version_members where version_id=current_setting('app.combined_window_version')::uuid
 and revision_id=current_setting('app.combined_fact')::uuid),'The window release retains the unrelated published fact by reference');
select is((select subject_sha256 from private.common_library_fact_member_hashes where version_id=current_setting('app.combined_window_version')::uuid
 and revision_id=current_setting('app.combined_fact')::uuid),current_setting('app.combined_fact_hash'),
 'The window release preserves the existing fact and source fingerprint');
set local role authenticated;
set local request.jwt.claim.sub='fa620000-0000-4000-8000-000000000002';
select is(public.get_wine_maturity('fa620000-0000-4000-8000-000000000011')->>'effective_source','manual',
 'The combined window release preserves the other household private dates');

-- Remove one published synthetic window through the curator workflow. The
-- historical row and an unrelated published fact remain intact.
reset role;
select set_config('app.published_removal_row',(select m.reference_row_id::text from private.drinking_window_version_members m
 where m.version_id=(select id from public.drinking_window_reference_versions where status='active')
 and m.identity_key=private.drinking_window_row_identity_key(current_setting('app.synthetic_corrected_candidate')::uuid) limit 1),true);
select set_config('app.before_removal_count',(select count(*)::text from private.drinking_window_version_members
 where version_id=(select id from public.drinking_window_reference_versions where status='active')),true);
set local role authenticated;
select throws_ok($test$ select public.get_common_library_window_removal(current_setting('app.synthetic_corrected_candidate')::uuid) $test$,
 '42501','An active curator grant for this profile type is required','An ordinary member cannot prepare a common removal');
set local request.jwt.claim.sub='fa620000-0000-4000-8000-000000000001';
select set_config('app.removal_candidate',public.get_common_library_window_removal(current_setting('app.published_removal_row')::uuid)::text,true);
select throws_ok($test$select public.prepare_common_library_window_removal('fa620000-0000-4000-8000-000000000040',
 current_setting('app.published_removal_row')::uuid,repeat('0',64),'Remove this synthetic published window.')$test$,
 '40001','The published window changed; review it again','A stale removal preview is rejected');
select set_config('app.removal',(public.prepare_common_library_window_removal('fa620000-0000-4000-8000-000000000040',
 current_setting('app.published_removal_row')::uuid,current_setting('app.removal_candidate')::jsonb->>'subject_sha256',
 'Remove this synthetic published window.')->>'version_id'),true);
select is((public.prepare_common_library_window_removal('fa620000-0000-4000-8000-000000000040',
 current_setting('app.published_removal_row')::uuid,current_setting('app.removal_candidate')::jsonb->>'subject_sha256',
 'Remove this synthetic published window.')->>'reused')::boolean,true,'A removal request can be retried safely');
select is(public.preview_common_library_revision(current_setting('app.removal')::uuid)->'changes'->0->>'action','remove',
 'The preview explicitly shows the removal');
select ok(jsonb_array_length(public.preview_common_library_revision(current_setting('app.removal')::uuid)->'changes'->0->'sources')>0,
 'The preview retains the sources of the window being removed');
select set_config('app.removal_hash',public.preview_common_library_revision(current_setting('app.removal')::uuid)->>'preflight_sha256',true);
select is((public.check_common_library_revision(current_setting('app.removal')::uuid,current_setting('app.removal_hash'))->>'issue_count')::integer,
 0,'A valid scoped removal passes its checks');
select is((public.preview_common_library_revision_impact(current_setting('app.removal')::uuid,current_setting('app.removal_hash'))->'summary'->>'removals')::integer,
 1,'The impact reports exactly one removed window');
select public.publish_common_library_revision(current_setting('app.removal')::uuid,current_setting('app.removal_hash'));
reset role;
select ok(exists(select 1 from public.drinking_window_reference_rows where id=current_setting('app.published_removal_row')::uuid),
 'Removing a window never deletes its historical row');
select ok(not exists(select 1 from private.drinking_window_version_members where version_id=current_setting('app.removal')::uuid
 and reference_row_id=current_setting('app.published_removal_row')::uuid),'The new snapshot excludes only the selected window');
select is((select count(*) from private.drinking_window_version_members where version_id=current_setting('app.removal')::uuid),
 current_setting('app.before_removal_count')::bigint-1,'All unrelated published windows remain in the new snapshot');
select ok(exists(select 1 from private.common_library_fact_version_members where version_id=current_setting('app.removal')::uuid
 and revision_id=current_setting('app.combined_fact')::uuid),'The removal preserves unrelated published facts');
set local role authenticated;
select set_config('app.restore_removed',(public.prepare_common_library_restore('fa620000-0000-4000-8000-000000000041',
 current_setting('app.combined_window_version')::uuid,'Restore the synthetic reference before removal.')->>'version_id'),true);
select is((public.preview_common_library_restore(current_setting('app.restore_removed')::uuid)->'summary'->>'additions')::integer,
 1,'Restoration explicitly identifies the window that will return');
select set_config('app.restore_removed_hash',public.preview_common_library_restore(current_setting('app.restore_removed')::uuid)->>'content_sha256',true);
select set_config('app.restore_removed_check',(public.check_common_library_restore(current_setting('app.restore_removed')::uuid,
 current_setting('app.restore_removed_hash'))->>'check_id'),true);
select public.publish_common_library_restore(current_setting('app.restore_removed')::uuid,current_setting('app.restore_removed_hash'),
 current_setting('app.restore_removed_check')::uuid);
reset role;
select ok(exists(select 1 from private.drinking_window_version_members where version_id=current_setting('app.restore_removed')::uuid
 and reference_row_id=current_setting('app.published_removal_row')::uuid),'The checked restoration returns the same historical window');

-- End-to-end editorial-only correction using a synthetic published release.
select set_config('app.editorial_base',(select id::text from public.drinking_window_reference_versions where status='active'),true);
select set_config('app.editorial_source',(select m.reference_row_id::text from private.drinking_window_version_members m
 join public.drinking_window_reference_rows r on r.id=m.reference_row_id
 where m.version_id=current_setting('app.editorial_base')::uuid and r.scope='release' limit 1),true);
select set_config('app.editorial_source_hash',private.drinking_window_selective_subject_hash(current_setting('app.editorial_source')::uuid),true);
select set_config('app.editorial_original',(select rationale from public.drinking_window_reference_rows where id=current_setting('app.editorial_source')::uuid),true);
select set_config('app.editorial_count',(select count(*)::text from private.drinking_window_version_members where version_id=current_setting('app.editorial_base')::uuid),true);
set local role authenticated;
select set_config('app.editorial_copy',public.prepare_drinking_window_editorial_correction(
 'fa620000-0000-4000-8000-000000000050',current_setting('app.editorial_base')::uuid,
 current_setting('app.editorial_source')::uuid,current_setting('app.editorial_source_hash'))::text,true);
select is((current_setting('app.editorial_copy')::jsonb->>'reused')::boolean,false,
 'An editorial correction creates one unapproved candidate');
select is((public.prepare_drinking_window_editorial_correction('fa620000-0000-4000-8000-000000000050',
 current_setting('app.editorial_base')::uuid,current_setting('app.editorial_source')::uuid,
 current_setting('app.editorial_source_hash'))->>'reused')::boolean,true,'Retrying the correction request is idempotent');
select set_config('app.editorial_candidate',current_setting('app.editorial_copy')::jsonb->>'row_id',true);
select set_config('app.editorial_draft',current_setting('app.editorial_copy')::jsonb->>'version_id',true);
select set_config('app.editorial_draft_state',public.get_drinking_window_draft_row_correction(
 current_setting('app.editorial_draft')::uuid,current_setting('app.editorial_candidate')::uuid)::text,true);
select public.correct_drinking_window_draft_row(current_setting('app.editorial_draft')::uuid,
 current_setting('app.editorial_candidate')::uuid,current_setting('app.editorial_draft_state')::jsonb->>'hash',
 (current_setting('app.editorial_draft_state')::jsonb->>'first_trial_year')::integer,
 (current_setting('app.editorial_draft_state')::jsonb->>'best_start_year')::integer,
 (current_setting('app.editorial_draft_state')::jsonb->>'best_end_year')::integer,
 'A revised synthetic editorial explanation.');
select set_config('app.editorial_draft_state',public.get_drinking_window_draft_row_correction(
 current_setting('app.editorial_draft')::uuid,current_setting('app.editorial_candidate')::uuid)::text,true);
select set_config('app.editorial_hash',public.set_drinking_window_editorial_language(
 current_setting('app.editorial_draft')::uuid,current_setting('app.editorial_candidate')::uuid,
 current_setting('app.editorial_draft_state')::jsonb->>'hash','en','fr','Une explication éditoriale synthétique révisée.'),true);
select public.record_drinking_window_reference_review(current_setting('app.editorial_draft')::uuid,'row',
 current_setting('app.editorial_candidate')::uuid,current_setting('app.editorial_hash'),'approve',
 'Reviewed the synthetic original and translated explanation.');
select set_config('app.editorial_hash_changed',public.set_drinking_window_editorial_language(
 current_setting('app.editorial_draft')::uuid,current_setting('app.editorial_candidate')::uuid,
 current_setting('app.editorial_hash'),'en','fr','Une explication éditoriale synthétique corrigée.'),true);
select isnt(current_setting('app.editorial_hash_changed'),current_setting('app.editorial_hash'),
 'Changing a translation after approval invalidates the previously approved hash');
reset role;
select ok(exists(select 1 from public.drinking_window_review_issues(current_setting('app.editorial_draft')::uuid)
 where issue_code='missing_current_approval' and subject_id=current_setting('app.editorial_candidate')::uuid),
 'The changed translation has no current approval and cannot pass the review gate');
set local role authenticated;
select set_config('app.editorial_candidate_info',public.get_common_library_revision_candidate(current_setting('app.editorial_candidate')::uuid)::text,true);
select set_config('app.editorial_revision',(public.prepare_common_library_revision('fa620000-0000-4000-8000-000000000051',
 current_setting('app.editorial_candidate')::uuid,current_setting('app.editorial_candidate_info')::jsonb->>'candidate_sha256',
 (current_setting('app.editorial_candidate_info')::jsonb->>'previous_id')::uuid,
 current_setting('app.editorial_candidate_info')::jsonb->>'previous_sha256','Correct the synthetic explanation only.')->>'version_id'),true);
select set_config('app.editorial_unapproved_hash',public.preview_common_library_revision(current_setting('app.editorial_revision')::uuid)->>'preflight_sha256',true);
select throws_ok($test$select public.publish_common_library_revision(current_setting('app.editorial_revision')::uuid,
 current_setting('app.editorial_unapproved_hash'))$test$,'23514',null,
 'Publication rejects a translation without a current approval');
select public.record_drinking_window_reference_review(current_setting('app.editorial_draft')::uuid,'row',
 current_setting('app.editorial_candidate')::uuid,current_setting('app.editorial_hash_changed'),'approve',
 'Reviewed the updated synthetic translation and original.');
select set_config('app.editorial_publish_hash',public.preview_common_library_revision(current_setting('app.editorial_revision')::uuid)->>'preflight_sha256',true);
select is(public.preview_common_library_revision(current_setting('app.editorial_revision')::uuid)
 ->'changes'->0->'candidate_editorial'->'translations'->0->>'text',
 'Une explication éditoriale synthétique corrigée.',
 'The publication preview includes the exact proposed translation');
select is(public.preview_common_library_revision(current_setting('app.editorial_revision')::uuid)
 ->'changes'->0->'candidate'->>'rationale', 'A revised synthetic editorial explanation.',
 'The publication preview includes the exact proposed original');
select is((public.check_common_library_revision(current_setting('app.editorial_revision')::uuid,current_setting('app.editorial_publish_hash'))->>'issue_count')::integer,
 0,'The reviewed editorial-only correction passes preflight');
select is((public.preview_common_library_revision_impact(current_setting('app.editorial_revision')::uuid,
 current_setting('app.editorial_publish_hash'))->'summary'->>'corrections')::integer,1,
 'The preview contains exactly one editorial correction');
select public.publish_common_library_revision(current_setting('app.editorial_revision')::uuid,current_setting('app.editorial_publish_hash'));
reset role;
select is((select count(*) from private.drinking_window_version_members where version_id=current_setting('app.editorial_revision')::uuid),
 current_setting('app.editorial_count')::bigint,'An editorial publication preserves the other windows');
select is((select rationale from public.drinking_window_reference_rows where id=current_setting('app.editorial_source')::uuid),
 current_setting('app.editorial_original'),'The historical original is not changed');
select is((select t.translated_text from private.drinking_window_version_members m
 join private.drinking_window_editorial_translations t on t.row_id=m.reference_row_id
 where m.version_id=current_setting('app.editorial_revision')::uuid and t.language='fr'),
 'Une explication éditoriale synthétique corrigée.','The approved translation is included in the published snapshot');
select throws_ok($test$update private.drinking_window_editorial_translations set translated_text='Unauthorized replacement.'
 where row_id=(select reference_row_id from private.drinking_window_version_members m
   join private.drinking_window_editorial_translations t on t.row_id=m.reference_row_id
   where m.version_id=current_setting('app.editorial_revision')::uuid and t.language='fr')$test$,
 '23514','Published editorial text is immutable','A published translation cannot be modified in place');
select is((select private.drinking_window_row_identity_key(m.reference_row_id) from private.drinking_window_version_members m
 join private.drinking_window_editorial_translations t on t.row_id=m.reference_row_id
 where m.version_id=current_setting('app.editorial_revision')::uuid and t.language='fr'),
 private.drinking_window_row_identity_key(current_setting('app.editorial_source')::uuid),
 'An editorial-only publication preserves the canonical window identity');
select is((select array[r.first_trial_year,r.best_start_year,r.best_end_year] from private.drinking_window_version_members m
 join private.drinking_window_editorial_translations t on t.row_id=m.reference_row_id
 join public.drinking_window_reference_rows r on r.id=m.reference_row_id
 where m.version_id=current_setting('app.editorial_revision')::uuid and t.language='fr'),
 (select array[first_trial_year,best_start_year,best_end_year] from public.drinking_window_reference_rows
 where id=current_setting('app.editorial_source')::uuid),
 'An editorial-only publication preserves all three drinking years');
select is((select source_snapshot->'editorial'->'translations'->0->>'text' from private.drinking_window_revision_materializations
 where version_id=current_setting('app.editorial_revision')::uuid),
 'Une explication éditoriale synthétique corrigée.','The reviewed translation is preserved in the publication audit');
set local role authenticated;
select set_config('app.editorial_restore',(public.prepare_common_library_restore('fa620000-0000-4000-8000-000000000052',
 current_setting('app.editorial_base')::uuid,'Restore the synthetic pre-correction snapshot.')->>'version_id'),true);
select set_config('app.editorial_restore_hash',public.preview_common_library_restore(current_setting('app.editorial_restore')::uuid)->>'content_sha256',true);
select set_config('app.editorial_restore_check',(public.check_common_library_restore(current_setting('app.editorial_restore')::uuid,
 current_setting('app.editorial_restore_hash'))->>'check_id'),true);
select public.publish_common_library_restore(current_setting('app.editorial_restore')::uuid,
 current_setting('app.editorial_restore_hash'),current_setting('app.editorial_restore_check')::uuid);
reset role;
select ok(exists(select 1 from private.drinking_window_version_members where version_id=current_setting('app.editorial_restore')::uuid
 and reference_row_id=current_setting('app.editorial_source')::uuid),
 'Restoration returns the untouched historical window and its historical translations');
set local role authenticated;
select set_config('app.editorial_restore_translated',(public.prepare_common_library_restore('fa620000-0000-4000-8000-000000000053',
 current_setting('app.editorial_revision')::uuid,'Restore the translated synthetic snapshot.')->>'version_id'),true);
select set_config('app.editorial_restore_translated_hash',public.preview_common_library_restore(
 current_setting('app.editorial_restore_translated')::uuid)->>'content_sha256',true);
select set_config('app.editorial_restore_translated_check',(public.check_common_library_restore(
 current_setting('app.editorial_restore_translated')::uuid,current_setting('app.editorial_restore_translated_hash'))->>'check_id'),true);
select public.publish_common_library_restore(current_setting('app.editorial_restore_translated')::uuid,
 current_setting('app.editorial_restore_translated_hash'),current_setting('app.editorial_restore_translated_check')::uuid);
reset role;
select is((select t.translated_text from private.drinking_window_version_members m
 join private.drinking_window_editorial_translations t on t.row_id=m.reference_row_id
 where m.version_id=current_setting('app.editorial_restore_translated')::uuid and t.language='fr'),
 'Une explication éditoriale synthétique corrigée.','Restoring the translated revision restores its approved translation');
select set_config('app.editorial_region_source',(select m.reference_row_id::text
 from private.drinking_window_version_members m join public.drinking_window_reference_rows r on r.id=m.reference_row_id
 where m.version_id=current_setting('app.editorial_restore_translated')::uuid and r.scope='region' and r.ageing_group_id is not null limit 1),true);
select set_config('app.editorial_region_source_hash',private.drinking_window_selective_subject_hash(current_setting('app.editorial_region_source')::uuid),true);
set local role authenticated;
select set_config('app.editorial_region_copy',public.prepare_drinking_window_editorial_correction(
 'fa620000-0000-4000-8000-000000000054',current_setting('app.editorial_restore_translated')::uuid,
 current_setting('app.editorial_region_source')::uuid,current_setting('app.editorial_region_source_hash'))::text,true);
reset role;
select is(private.drinking_window_row_identity_key((current_setting('app.editorial_region_copy')::jsonb->>'row_id')::uuid),
 private.drinking_window_row_identity_key(current_setting('app.editorial_region_source')::uuid),
 'Copying a grouped regional window preserves its canonical applicability');
select is((select count(*) from public.drinking_window_ageing_group_memberships m join public.drinking_window_reference_rows r
 on r.ageing_group_id=m.group_id where r.id=(current_setting('app.editorial_region_copy')::jsonb->>'row_id')::uuid),
 (select count(*) from public.drinking_window_ageing_group_memberships m join public.drinking_window_reference_rows r
 on r.ageing_group_id=m.group_id where r.id=current_setting('app.editorial_region_source')::uuid),
 'The correction draft preserves the grouped window membership');
select set_config('app.editorial_region_draft',current_setting('app.editorial_region_copy')::jsonb->>'version_id',true);
select set_config('app.editorial_region_row',current_setting('app.editorial_region_copy')::jsonb->>'row_id',true);
set local role authenticated;
set local request.jwt.claim.sub='fa620000-0000-4000-8000-000000000002';
select throws_ok($test$select public.get_drinking_window_editorial(current_setting('app.editorial_region_draft')::uuid,
 current_setting('app.editorial_region_row')::uuid)$test$,'42501',null,
 'A household member cannot read curator-only translation drafts');
set local request.jwt.claim.sub='fa620000-0000-4000-8000-000000000001';
select set_config('app.editorial_region_state',public.get_drinking_window_editorial(
 current_setting('app.editorial_region_draft')::uuid,current_setting('app.editorial_region_row')::uuid)::text,true);
select public.set_drinking_window_editorial_language(current_setting('app.editorial_region_draft')::uuid,
 current_setting('app.editorial_region_row')::uuid,current_setting('app.editorial_region_state')::jsonb->>'hash',
 'en','fr','Estimation régionale synthétique.');
select is(public.get_drinking_window_editorial(current_setting('app.editorial_region_draft')::uuid,
 current_setting('app.editorial_region_row')::uuid)->'editorial'->'translations'->0->>'text',
 'Estimation régionale synthétique.','A curator can prepare a regional-window translation');
reset role;

select * from finish();
rollback;
