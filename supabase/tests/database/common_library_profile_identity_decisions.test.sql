begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
insert into auth.users(id,email) values ('fa800000-0000-4000-8000-000000000001','curator-identities@example.test'),
 ('fa800000-0000-4000-8000-000000000002','member-identities@example.test');
insert into public.enrichment_curator_eligibilities(user_id,display_name,profile_scopes,rationale,granted_by)
 values('fa800000-0000-4000-8000-000000000001','Synthetic curator',array['drinking-window'],
 'Exercise reviewed profile identity decisions without vintages.','database-test');
insert into public.wine_reference_entities(id,entity_type) values
 ('fa800000-0000-4000-8000-000000000003','producer'),('fa800000-0000-4000-8000-000000000004','product'),
 ('fa800000-0000-4000-8000-000000000005','producer'),('fa800000-0000-4000-8000-000000000006','product');
insert into public.wine_reference_producers(id,canonical_name) values
 ('fa800000-0000-4000-8000-000000000003','Synthetic producer'),('fa800000-0000-4000-8000-000000000005','Other producer');
insert into public.wine_reference_products(id,producer_id,canonical_name) values
 ('fa800000-0000-4000-8000-000000000004','fa800000-0000-4000-8000-000000000003','Synthetic cuvée'),
 ('fa800000-0000-4000-8000-000000000006','fa800000-0000-4000-8000-000000000005','Other cuvée');
set local request.jwt.claim.sub='fa800000-0000-4000-8000-000000000001';
select set_config('app.identity_document',$profile${"format":"cellarmanager.producer_research","schema_version":"1.1.0",
 "dataset_version":"1.0.0","language":"fr","scope":"producer_independent_of_any_household","status":"draft_for_curator_review",
 "producer":{"id":"synthetic-identities","name":"Synthetic producer","country":"France","region":"Test region",
 "general_style":"A synthetic researched style.","source_ids":["source"]},
 "cuvees":[{"id":"cuvee","name":"Synthetic cuvée","region":"Test region","appellation":"Test appellation","color":"red",
 "grape":"Gamay","source_ids":["source"]}],"exact_release_calibrations":[],
 "sources":[{"id":"source","title":"Synthetic reference","url":"https://example.test/identity"}],
 "import_policy":{"review_required":true,"no_direct_production_publication":true}}$profile$,true);
select set_config('app.identity_exchange',(public.import_drinking_window_profile_exchange(current_setting('app.identity_document')::jsonb)->>'id'),true);
select set_config('app.identity_cuvees',jsonb_build_object('cuvee','fa800000-0000-4000-8000-000000000004')::text,true);
select is(public.preview_common_library_profile_identities(current_setting('app.identity_exchange')::uuid,
 'fa800000-0000-4000-8000-000000000003','{}'::jsonb)->>'status','ready',
 'A producer may be confirmed on its own without any cuvée or vintage');
select set_config('app.identity_preview',public.preview_common_library_profile_identities(current_setting('app.identity_exchange')::uuid,
 'fa800000-0000-4000-8000-000000000003',current_setting('app.identity_cuvees')::jsonb)::text,true);
select is(current_setting('app.identity_preview')::jsonb->>'status','ready','Known producer and cuvée can be confirmed without a vintage');
select is(current_setting('app.identity_preview')::jsonb#>>'{cuvee_items,0,shared_name}','Synthetic cuvée',
 'The confirmation shows the actual shared cuvée name');
select is(current_setting('app.identity_preview')::jsonb->>'producer_name','Synthetic producer',
 'The confirmation shows the actual shared producer name');
select is(public.preview_common_library_profile_identities(current_setting('app.identity_exchange')::uuid,
 'fa800000-0000-4000-8000-000000000003','{"cuvee":"not-a-uuid"}'::jsonb)->>'status','conflict',
 'Invalid identifiers cannot be chosen');
select is(public.preview_common_library_profile_identities(current_setting('app.identity_exchange')::uuid,
 'fa800000-0000-4000-8000-000000000003','{"cuvee":"fa800000-0000-4000-8000-000000000006"}'::jsonb)->>'status','conflict',
 'A cuvée belonging to another producer cannot be chosen');
select throws_ok($test$ select public.confirm_common_library_profile_identities(current_setting('app.identity_exchange')::uuid,
 'fa800000-0000-4000-8000-000000000003',current_setting('app.identity_cuvees')::jsonb,
 current_setting('app.identity_preview')::jsonb->>'preview_sha256','Synthetic identities checked against reference.',false) $test$,
 '22023','Confirm the identities and explain the decision','An explicit decision is required');
select throws_ok($test$ select public.confirm_common_library_profile_identities(current_setting('app.identity_exchange')::uuid,
 'fa800000-0000-4000-8000-000000000003',current_setting('app.identity_cuvees')::jsonb,repeat('0',64),
 'Synthetic identities checked against reference.',true) $test$,'40001','The identities changed; review the preview again',
 'An outdated comparison cannot be confirmed');
set local role authenticated;
select is((public.confirm_common_library_profile_identities(current_setting('app.identity_exchange')::uuid,
 'fa800000-0000-4000-8000-000000000003',current_setting('app.identity_cuvees')::jsonb,
 current_setting('app.identity_preview')::jsonb->>'preview_sha256','Synthetic identities checked against reference.',true)->>'published')::boolean,
 false,'Confirming identities does not publish information');
select is(public.get_reviewed_profile_identity_mappings(current_setting('app.identity_exchange')::uuid)#>>'{cuvees,cuvee}',
 'fa800000-0000-4000-8000-000000000004','The confirmed cuvée is available through the existing mapping reader');
select is(public.preview_common_library_producer_style(current_setting('app.identity_exchange')::uuid,'fr')->>'status',
 'ready','The producer information can be prepared without a vintage');
select is(public.preview_common_library_cuvee_fact(current_setting('app.identity_exchange')::uuid,'cuvee','grape')->>'status',
 'ready','The cuvée information can be prepared without a vintage');
select is((public.confirm_common_library_profile_identities(current_setting('app.identity_exchange')::uuid,
 'fa800000-0000-4000-8000-000000000003',current_setting('app.identity_cuvees')::jsonb,
 public.preview_common_library_profile_identities(current_setting('app.identity_exchange')::uuid,
 'fa800000-0000-4000-8000-000000000003',current_setting('app.identity_cuvees')::jsonb)->>'preview_sha256',
 'Synthetic identities checked against reference.',true)->>'reused')::boolean,true,'A repeated confirmation is idempotent');
select set_config('app.identity_next',(public.import_drinking_window_profile_exchange(jsonb_set(
 current_setting('app.identity_document')::jsonb,'{dataset_version}','"1.0.1"'::jsonb))->>'id'),true);
select is(public.get_reviewed_profile_identity_mappings(current_setting('app.identity_next')::uuid)#>>'{cuvees,cuvee}',
 'fa800000-0000-4000-8000-000000000004','An unchanged later profile reuses the reviewed identity');
select set_config('app.identity_changed',(public.import_drinking_window_profile_exchange(jsonb_set(jsonb_set(
 current_setting('app.identity_document')::jsonb,'{dataset_version}','"1.0.2"'::jsonb),
 '{cuvees,0,appellation}','"Different appellation"'::jsonb))->>'id'),true);
select is(public.get_reviewed_profile_identity_mappings(current_setting('app.identity_changed')::uuid)#>>'{cuvees,cuvee}',
 null,'A changed cuvée descriptor is not silently mapped');
select is(public.preview_common_library_profile_identities(current_setting('app.identity_exchange')::uuid,
 'fa800000-0000-4000-8000-000000000005','{}'::jsonb)->>'status','conflict','A confirmed producer cannot be silently replaced');
set local request.jwt.claim.sub='fa800000-0000-4000-8000-000000000002';
select throws_ok($test$ select public.get_reviewed_profile_identity_mappings(current_setting('app.identity_exchange')::uuid) $test$,
 '42501','An active curator grant for this profile type is required','Identity decisions remain curator-only');
reset role;
select is((select count(*) from public.wine_reference_releases where product_id='fa800000-0000-4000-8000-000000000004'),
 0::bigint,'Identity review creates no vintage');
select is((select count(*) from private.common_library_profile_identity_decisions where exchange_id=current_setting('app.identity_exchange')::uuid),
 1::bigint,'The identity decision has one immutable audited record');
alter table private.drinking_window_profile_identity_batches disable trigger record_drinking_window_reviewed_release_anchors;
insert into private.drinking_window_profile_identity_batches(exchange_id,document_sha256,plan_sha256,selected_release_keys,
 identity_map,created_by,review_reason,result)
 select id,document_sha256,repeat('b',64),array['cuvee|2022'],
 jsonb_build_object('producer_id','fa800000-0000-4000-8000-000000000005'),
 'fa800000-0000-4000-8000-000000000001','Conflicting synthetic legacy identity for testing.','{}'::jsonb
 from private.drinking_window_profile_exchanges where id=current_setting('app.identity_exchange')::uuid;
alter table private.drinking_window_profile_identity_batches enable trigger record_drinking_window_reviewed_release_anchors;
set local request.jwt.claim.sub='fa800000-0000-4000-8000-000000000001';
select is((public.get_reviewed_profile_identity_mappings(current_setting('app.identity_exchange')::uuid)->>'identity_conflict')::boolean,
 true,'Disagreeing old and new identity decisions are exposed as a conflict');
select is(public.preview_common_library_producer_style(current_setting('app.identity_exchange')::uuid,'fr')->>'status',
 'missing_identity','Conflicting producer decisions cannot silently prepare a fact');
select is(public.preview_common_library_profile_identities(current_setting('app.identity_exchange')::uuid,
 'fa800000-0000-4000-8000-000000000003',current_setting('app.identity_cuvees')::jsonb)->>'status','conflict',
 'A conflicting legacy decision blocks confirmation');
select * from finish();
rollback;
