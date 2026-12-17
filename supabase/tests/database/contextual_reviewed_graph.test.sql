begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
insert into auth.users(id,email) values ('9a430000-0000-4000-8000-000000000001','global-context@example.test');
insert into public.enrichment_curator_eligibilities(user_id,display_name,profile_scopes,rationale,granted_by)
 values('9a430000-0000-4000-8000-000000000001','Synthetic curator',array['drinking-window'],
 'Exercise reviewed contextual relationships.','database-test');
insert into public.households(id,name) values
 ('9a430000-0000-4000-8000-000000000010','First household'),
 ('9a430000-0000-4000-8000-000000000011','Second household');
insert into public.household_members(household_id,user_id,role) values
 ('9a430000-0000-4000-8000-000000000010','9a430000-0000-4000-8000-000000000001','owner'),
 ('9a430000-0000-4000-8000-000000000011','9a430000-0000-4000-8000-000000000001','owner');
insert into public.enrichment_places(id,place_type,canonical_name,country_code) values
 ('9a430000-0000-4000-8000-000000000020','region','Synthetic North','FR');
insert into public.enrichment_places(id,place_type,canonical_name,country_code,parent_id) values
 ('9a430000-0000-4000-8000-000000000021','appellation','Synthetic Valley Premier Cru','FR',
 '9a430000-0000-4000-8000-000000000020');
insert into public.wine_reference_entities(id,entity_type) values
 ('9a430000-0000-4000-8000-000000000030','producer'),
 ('9a430000-0000-4000-8000-000000000031','product'),
 ('9a430000-0000-4000-8000-000000000032','release'),
 ('9a430000-0000-4000-8000-000000000033','release'),
 ('9a430000-0000-4000-8000-000000000034','release');
insert into public.wine_reference_producers(id,canonical_name) values
 ('9a430000-0000-4000-8000-000000000030','Synthetic Celestial Estate');
insert into public.wine_reference_products(id,producer_id,canonical_name) values
 ('9a430000-0000-4000-8000-000000000031','9a430000-0000-4000-8000-000000000030','Synthetic Solar Reference');
insert into public.wine_reference_releases(id,product_id,vintage_year) values
 ('9a430000-0000-4000-8000-000000000032','9a430000-0000-4000-8000-000000000031',2019),
 ('9a430000-0000-4000-8000-000000000033','9a430000-0000-4000-8000-000000000031',2022),
 ('9a430000-0000-4000-8000-000000000034','9a430000-0000-4000-8000-000000000031',2018);
insert into public.wine_reference_household_producer_preferences(
 household_id,source_producer_normalized,source_producer_text,producer_id,decided_by) values
 ('9a430000-0000-4000-8000-000000000010','estate local','Estate local','9a430000-0000-4000-8000-000000000030','9a430000-0000-4000-8000-000000000001'),
 ('9a430000-0000-4000-8000-000000000011','estate local','Estate local','9a430000-0000-4000-8000-000000000030','9a430000-0000-4000-8000-000000000001');
insert into public.wines(id,household_id,producer,cuvee,vintage,color,area,appellation) values
 ('9a430000-0000-4000-8000-000000000040','9a430000-0000-4000-8000-000000000010','Estate local','Solaris',2022,'red','Synthetic North','Synthetic Valley Premier Cru'),
 ('9a430000-0000-4000-8000-000000000041','9a430000-0000-4000-8000-000000000011','Estate local','Solaris',2021,'red','Synthetic North','Synthetic Valley Premier Cru');
set local request.jwt.claim.sub='9a430000-0000-4000-8000-000000000001';
select set_config('test.document',$json${"format":"cellarmanager.producer_research","schema_version":"1.1.0",
 "dataset_version":"1.0.0","language":"fr","scope":"producer_independent_of_any_household","status":"draft_for_curator_review",
 "import_policy":{"no_direct_production_publication":true,"review_required":true},
 "producer":{"name":"Synthetic Celestial Estate","country":"France","region":"Synthetic North"},
 "cuvees":[{"id":"solar","name":"Solaris","region":"Synthetic North","appellation":"Synthetic Valley Premier Cru","color":"red"}],
 "exact_release_calibrations":[],"sources":[{"id":"synthetic","title":"Synthetic reference"}]}$json$,true);
select set_config('test.exchange',(public.import_drinking_window_profile_exchange(current_setting('test.document')::jsonb)->>'id'),true);
alter table private.drinking_window_profile_identity_batches disable trigger record_drinking_window_reviewed_release_anchors;
insert into private.drinking_window_profile_identity_batches(id,exchange_id,document_sha256,plan_sha256,selected_release_keys,
 identity_map,created_by,review_reason,result)
 select '9a430000-0000-4000-8000-000000000050',id,document_sha256,repeat('a',64),array['solar|2019'],
 jsonb_build_object('producer_id','9a430000-0000-4000-8000-000000000030','cuvees',
 jsonb_build_object('solar','9a430000-0000-4000-8000-000000000031')),
 '9a430000-0000-4000-8000-000000000001','Synthetic context explicitly confirmed for this test.','{}'::jsonb
 from private.drinking_window_profile_exchanges where id=current_setting('test.exchange')::uuid;
alter table private.drinking_window_profile_identity_batches enable trigger record_drinking_window_reviewed_release_anchors;
insert into private.drinking_window_reviewed_release_anchors(batch_id,release_id,producer_id,product_id,region_id,
 appellation_id,wine_color,vintage_year,format_ml,name_keys) values
 ('9a430000-0000-4000-8000-000000000050','9a430000-0000-4000-8000-000000000032',
 '9a430000-0000-4000-8000-000000000030','9a430000-0000-4000-8000-000000000031',
 '9a430000-0000-4000-8000-000000000020','9a430000-0000-4000-8000-000000000021','red',2019,750,array['solaris']);
select ok((select context_no_recorded_name_history and context_classification='premier'
 from private.drinking_window_reviewed_release_anchors where batch_id='9a430000-0000-4000-8000-000000000050'),
 'Reviewed anchor stores reusable classification and name-history context');
select is((select l.product_id from public.wines w cross join lateral private.drinking_window_wine_reference_lineage(w) l
 where w.id='9a430000-0000-4000-8000-000000000040'), '9a430000-0000-4000-8000-000000000031'::uuid,
 'A shared reviewed cuvée relationship identifies another vintage');
select is((select l.release_id from public.wines w cross join lateral private.drinking_window_wine_reference_lineage(w) l
 where w.id='9a430000-0000-4000-8000-000000000040'), '9a430000-0000-4000-8000-000000000033'::uuid,
 'A unique existing release is reused for the requested vintage');
select is((select l.product_id from public.wines w cross join lateral private.drinking_window_wine_reference_lineage(w) l
 where w.id='9a430000-0000-4000-8000-000000000041'), '9a430000-0000-4000-8000-000000000031'::uuid,
 'Reviewed global context is reusable across households');
select is((select l.release_id from public.wines w cross join lateral private.drinking_window_wine_reference_lineage(w) l
 where w.id='9a430000-0000-4000-8000-000000000041'),null::uuid,
 'No release is invented when the target vintage is absent');
select set_config('test.cache_generation',(select generation::text from private.common_library_cache_generation),true);
savepoint cleared_batch_test;
alter table private.drinking_window_profile_identity_batches disable trigger record_drinking_window_reviewed_release_anchors;
insert into private.drinking_window_profile_identity_batches(exchange_id,document_sha256,plan_sha256,selected_release_keys,
 identity_map,created_by,review_reason,result)
 select id,document_sha256,repeat('d',64),array['solar|2019'],
 jsonb_build_object('producer_id','9a430000-0000-4000-8000-000000000030','cuvees','{}'::jsonb),
 '9a430000-0000-4000-8000-000000000001','Synthetic later decision clears this cuvée mapping.','{}'::jsonb
 from private.drinking_window_profile_exchanges where id=current_setting('test.exchange')::uuid;
alter table private.drinking_window_profile_identity_batches enable trigger record_drinking_window_reviewed_release_anchors;
select is((select count(*) from public.wines w cross join lateral private.drinking_window_wine_reference_lineage(w) l
 where w.id='9a430000-0000-4000-8000-000000000040' and l.product_id is not null),0::bigint,
 'A later cleared global cuvée mapping prevents reuse of an old anchor');
select ok((select generation from private.common_library_cache_generation)>current_setting('test.cache_generation')::bigint,
 'Clearing a batch mapping invalidates cached global identities');
rollback to cleared_batch_test;
savepoint cleared_direct_test;
insert into private.common_library_profile_identity_decisions(exchange_id,identity_map,reason,reviewed_by)
 values(current_setting('test.exchange')::uuid,jsonb_build_object('producer_id','9a430000-0000-4000-8000-000000000030',
 'cuvees','{}'::jsonb),'Synthetic direct decision clears the mapping.','9a430000-0000-4000-8000-000000000001');
select is((select count(*) from public.wines w cross join lateral private.drinking_window_wine_reference_lineage(w) l
 where w.id='9a430000-0000-4000-8000-000000000040' and l.product_id is not null),0::bigint,
 'A later direct profile decision prevents reuse of an old anchor');
select ok((select generation from private.common_library_cache_generation)>current_setting('test.cache_generation')::bigint,
 'A direct identity correction invalidates cached global identities');
rollback to cleared_direct_test;
update public.wines set classification='Grand Cru' where id='9a430000-0000-4000-8000-000000000040';
select is((select count(*) from public.wines w cross join lateral private.drinking_window_wine_reference_lineage(w) l
 where w.id='9a430000-0000-4000-8000-000000000040' and l.product_id is not null),0::bigint,
 'An explicit Grand Cru / Premier Cru conflict blocks the shared context');
update public.wines set classification=null where id='9a430000-0000-4000-8000-000000000040';
set local role authenticated;
select is(public.preview_common_library_import_matches('9a430000-0000-4000-8000-000000000010',
 '[{"record_number":1,"producer":"Estate local","cuvee":"Solaris","vintage":2022,"color":"red","format_ml":750,"area":"Synthetic North","appellation":"Synthetic Valley Premier Cru"}]'::jsonb)#>>'{0,candidate_wine_ids,0}',
 '9a430000-0000-4000-8000-000000000040','A future import uses the same global contextual identity');
reset role;
insert into public.wine_reference_entities(id,entity_type) values ('9a430000-0000-4000-8000-000000000035','product');
insert into public.wine_reference_products(id,producer_id,canonical_name) values
 ('9a430000-0000-4000-8000-000000000035','9a430000-0000-4000-8000-000000000030','Synthetic Other Product');
insert into public.wines(id,household_id,producer,cuvee,vintage,color,area,appellation,wine_reference_type,wine_reference_id) values
 ('9a430000-0000-4000-8000-000000000042','9a430000-0000-4000-8000-000000000010','Estate local','Solaris',2020,'red',
  'Synthetic North','Synthetic Other Appellation','product','9a430000-0000-4000-8000-000000000035');
select is((select l.product_id from public.wines w cross join lateral private.drinking_window_wine_reference_lineage(w) l
 where w.id='9a430000-0000-4000-8000-000000000040'), '9a430000-0000-4000-8000-000000000031'::uuid,
 'A different confirmed appellation does not block an exact global context');
insert into public.wines(id,household_id,producer,cuvee,vintage,color,area,appellation,wine_reference_type,wine_reference_id) values
 ('9a430000-0000-4000-8000-000000000043','9a430000-0000-4000-8000-000000000010','Estate local','Solaris',2020,'red',
  'Synthetic North','Synthetic Valley Premier Cru','product','9a430000-0000-4000-8000-000000000035');
select is((select count(*) from public.wines w cross join lateral private.drinking_window_wine_reference_lineage(w) l
 where w.id='9a430000-0000-4000-8000-000000000040' and l.product_id is not null),0::bigint,
 'A different personal product in the same context blocks the global inference');
update public.wines set wine_reference_type=null,wine_reference_id=null where id='9a430000-0000-4000-8000-000000000043';

insert into public.wine_reference_entities(id,entity_type) values ('9a430000-0000-4000-8000-000000000036','release');
insert into public.wine_reference_releases(id,product_id,vintage_year) values
 ('9a430000-0000-4000-8000-000000000036','9a430000-0000-4000-8000-000000000035',2018);
select set_config('test.conflicting_exchange',(public.import_drinking_window_profile_exchange(jsonb_set(
 current_setting('test.document')::jsonb,'{dataset_version}','"1.0.2"'::jsonb))->>'id'),true);
alter table private.drinking_window_profile_identity_batches disable trigger record_drinking_window_reviewed_release_anchors;
insert into private.drinking_window_profile_identity_batches(id,exchange_id,document_sha256,plan_sha256,selected_release_keys,
 identity_map,created_by,review_reason,result)
 select '9a430000-0000-4000-8000-000000000052',id,document_sha256,repeat('c',64),array['solar|2018'],
 jsonb_build_object('producer_id','9a430000-0000-4000-8000-000000000030','cuvees',
 jsonb_build_object('solar','9a430000-0000-4000-8000-000000000035')),
 '9a430000-0000-4000-8000-000000000001','Synthetic conflicting identity confirmed for this test.','{}'::jsonb
 from private.drinking_window_profile_exchanges where id=current_setting('test.conflicting_exchange')::uuid;
alter table private.drinking_window_profile_identity_batches enable trigger record_drinking_window_reviewed_release_anchors;
insert into private.drinking_window_reviewed_release_anchors(batch_id,release_id,producer_id,product_id,region_id,
 appellation_id,wine_color,vintage_year,format_ml,name_keys) values
 ('9a430000-0000-4000-8000-000000000052','9a430000-0000-4000-8000-000000000036',
 '9a430000-0000-4000-8000-000000000030','9a430000-0000-4000-8000-000000000035',
 '9a430000-0000-4000-8000-000000000020','9a430000-0000-4000-8000-000000000021','red',2018,750,array['solaris']);
select is((select count(*) from public.wines w cross join lateral private.drinking_window_wine_reference_lineage(w) l
 where w.id='9a430000-0000-4000-8000-000000000040' and l.product_id is not null),0::bigint,
 'Two reviewed products with the same full context stay ambiguous');
delete from private.drinking_window_reviewed_release_anchors where batch_id='9a430000-0000-4000-8000-000000000052';

select set_config('test.history_document',jsonb_set(jsonb_set(current_setting('test.document')::jsonb,
 '{dataset_version}','"1.0.1"'::jsonb),'{cuvees,0,name_history}',
 '[{"name":"Old Solaris","through_vintage":2020}]'::jsonb)::text,true);
select set_config('test.history_exchange',(public.import_drinking_window_profile_exchange(current_setting('test.history_document')::jsonb)->>'id'),true);
alter table private.drinking_window_profile_identity_batches disable trigger record_drinking_window_reviewed_release_anchors;
insert into private.drinking_window_profile_identity_batches(id,exchange_id,document_sha256,plan_sha256,selected_release_keys,
 identity_map,created_by,review_reason,result)
 select '9a430000-0000-4000-8000-000000000051',id,document_sha256,repeat('b',64),array['solar|2018'],
 jsonb_build_object('producer_id','9a430000-0000-4000-8000-000000000030','cuvees',
 jsonb_build_object('solar','9a430000-0000-4000-8000-000000000031')),
 '9a430000-0000-4000-8000-000000000001','Synthetic historical context confirmed for this test.','{}'::jsonb
 from private.drinking_window_profile_exchanges where id=current_setting('test.history_exchange')::uuid;
alter table private.drinking_window_profile_identity_batches enable trigger record_drinking_window_reviewed_release_anchors;
insert into private.drinking_window_reviewed_release_anchors(batch_id,release_id,producer_id,product_id,region_id,
 appellation_id,wine_color,vintage_year,format_ml,name_keys) values
 ('9a430000-0000-4000-8000-000000000051','9a430000-0000-4000-8000-000000000034',
 '9a430000-0000-4000-8000-000000000030','9a430000-0000-4000-8000-000000000031',
 '9a430000-0000-4000-8000-000000000020','9a430000-0000-4000-8000-000000000021','red',2018,750,array['solaris']);
select ok(not (select context_no_recorded_name_history from private.drinking_window_reviewed_release_anchors
 where batch_id='9a430000-0000-4000-8000-000000000051'), 'A dated historical name is not treated as timeless');
select is((select count(*) from public.wines w cross join lateral private.drinking_window_wine_reference_lineage(w) l
 where w.id='9a430000-0000-4000-8000-000000000040' and l.product_id is not null),0::bigint,
 'A conflicting historical source prevents unbounded reuse');
select ok(not has_function_privilege('authenticated',
 'private.drinking_window_contextual_reviewed_product(public.wines,uuid,uuid,uuid,text)','execute'),
 'The global graph helper is not exposed as an unrestricted RPC');

select * from finish();
rollback;
