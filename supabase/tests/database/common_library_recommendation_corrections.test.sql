begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
insert into auth.users(id,email) values ('fb992200-0000-4000-8000-000000000001','correction-curator@example.test');
insert into public.enrichment_curator_eligibilities(user_id,display_name,profile_scopes,rationale,granted_by)
 values('fb992200-0000-4000-8000-000000000001','Curator',array['drinking-window'],'Synthetic test.','database-test');
insert into public.households(id,name) values('fb992200-0000-4000-8000-000000000011','Synthetic cellar');
insert into public.household_members(household_id,user_id,role)
 values('fb992200-0000-4000-8000-000000000011','fb992200-0000-4000-8000-000000000001','owner');
insert into public.enrichment_places(id,place_type,canonical_name,country_code)
 values('fb992200-0000-4000-8000-000000000010','region','Synthetic correction region','FR');
insert into public.enrichment_places(id,place_type,canonical_name,country_code,parent_id)
 values('fb992200-0000-4000-8000-000000000014','appellation','Synthetic correction appellation','FR','fb992200-0000-4000-8000-000000000010');
insert into public.enrichment_places(id,place_type,canonical_name,country_code,parent_id)
 values('fb992200-0000-4000-8000-000000000016','appellation','Synthetic other appellation','FR','fb992200-0000-4000-8000-000000000010');
insert into public.wine_reference_entities(id,entity_type) values
 ('fb992200-0000-4000-8000-000000000020','producer'),('fb992200-0000-4000-8000-000000000021','product'),
 ('fb992200-0000-4000-8000-000000000022','release');
insert into public.wine_reference_producers(id,canonical_name) values('fb992200-0000-4000-8000-000000000020','Synthetic correction producer');
insert into public.wine_reference_products(id,producer_id,canonical_name)
 values('fb992200-0000-4000-8000-000000000021','fb992200-0000-4000-8000-000000000020','Synthetic correction cuvee');
insert into public.wine_reference_releases(id,product_id,vintage_year)
 values('fb992200-0000-4000-8000-000000000022','fb992200-0000-4000-8000-000000000021',2022);
insert into public.wines(id,household_id,producer,cuvee,vintage,color,area,appellation,format_ml,wine_reference_type,wine_reference_id)
 values('fb992200-0000-4000-8000-000000000012','fb992200-0000-4000-8000-000000000011',
 'Synthetic correction producer','Synthetic correction cuvee',2022,'red','Synthetic correction region','Synthetic correction appellation',750,
 'product','fb992200-0000-4000-8000-000000000021'),
 ('fb992200-0000-4000-8000-000000000013','fb992200-0000-4000-8000-000000000011',
 'Synthetic correction producer','Synthetic correction cuvee',2023,'red','Synthetic correction region','Synthetic correction appellation',750,
 'product','fb992200-0000-4000-8000-000000000021'),
 ('fb992200-0000-4000-8000-000000000015','fb992200-0000-4000-8000-000000000011',
 'Synthetic correction producer','Synthetic correction cuvee',2022,'red','Synthetic correction region',null,750,
 'product','fb992200-0000-4000-8000-000000000021');
insert into public.wines(id,household_id,producer,cuvee,vintage,color,area,appellation,format_ml) values
 ('fb992200-0000-4000-8000-000000000017','fb992200-0000-4000-8000-000000000011',
 'Synthetic correction producer','Synthetic correction cuvee',2021,'red','Synthetic correction region','Synthetic correction appellation',750),
 ('fb992200-0000-4000-8000-000000000018','fb992200-0000-4000-8000-000000000011',
 'Synthetic correction producer','Unrelated wine name',2021,'red','Synthetic correction region','Synthetic correction appellation',750);
insert into public.cellars(id,household_id,name) values('fb992200-0000-4000-8000-000000000030','fb992200-0000-4000-8000-000000000011','Synthetic storage');
insert into public.locations(id,household_id,cellar_id,code,storage_purpose) values
 ('fb992200-0000-4000-8000-000000000031','fb992200-0000-4000-8000-000000000011','fb992200-0000-4000-8000-000000000030','M','mixed'),
 ('fb992200-0000-4000-8000-000000000032','fb992200-0000-4000-8000-000000000011','fb992200-0000-4000-8000-000000000030','S','service'),
 ('fb992200-0000-4000-8000-000000000033','fb992200-0000-4000-8000-000000000011','fb992200-0000-4000-8000-000000000030','A','aging');
insert into public.holdings(household_id,wine_id,location_id,quantity) values
 ('fb992200-0000-4000-8000-000000000011','fb992200-0000-4000-8000-000000000012','fb992200-0000-4000-8000-000000000031',2),
 ('fb992200-0000-4000-8000-000000000011','fb992200-0000-4000-8000-000000000013','fb992200-0000-4000-8000-000000000032',2);
set local request.jwt.claim.sub='fb992200-0000-4000-8000-000000000001';
select is(private.drinking_window_wine_context('fb992200-0000-4000-8000-000000000012')->>'release_id',
 'fb992200-0000-4000-8000-000000000022','A linked cuvee resolves its unique matching vintage');
select is(private.drinking_window_wine_context('fb992200-0000-4000-8000-000000000013')->>'release_id',null,
 'A different vintage never borrows the known release');
select is(private.common_library_editorial_storage('fb992200-0000-4000-8000-000000000012',2100,2101,2110)#>>'{move,needed}',
 'false','Mixed stock already satisfies ageing and does not prompt a move');
select is(private.common_library_editorial_storage('fb992200-0000-4000-8000-000000000012',2000,2001,2110)#>>'{move,needed}',
 'false','Mixed stock also satisfies service');
select is(private.common_library_editorial_storage('fb992200-0000-4000-8000-000000000013',2100,2101,2110)#>>'{move,needed}',
 'true','Stock solely in service can still be recommended for ageing');
update public.locations set is_active=false where id='fb992200-0000-4000-8000-000000000033';
select is(private.common_library_editorial_storage('fb992200-0000-4000-8000-000000000013',2100,2101,2110)#>>'{move,needed}',
 'false','No move is recommended without an active compatible destination');
update public.locations set is_active=true where id='fb992200-0000-4000-8000-000000000033';
set local role authenticated;
select set_config('test.exchange',(public.import_knowledge_library_document('test/corrected-producer.json','json',
 $json${"format":"cellarmanager.producer_research","schema_version":"1.1.0","dataset_version":"1.0.0",
 "scope":"producer_independent_of_any_household","status":"draft_for_curator_review","language":"fr",
 "import_policy":{"no_direct_production_publication":true,"review_required":true},
 "producer":{"name":"Synthetic correction producer"},"cuvees":[{"id":"synthetic","name":"Synthetic correction cuvee",
 "region":"Synthetic correction region","appellation":"Synthetic correction appellation","color":"red","source_ids":["source"]}],
 "exact_release_calibrations":[{"cuvee_id":"synthetic","vintage":2022,"format_ml":750,
 "release_existence":{"status":"confirmed_by_named_vintage_source"},"proposal":{
 "first_trial_year":2025,"best_start_year":2028,"best_end_year":2040,
 "date_origin":"curator_model_estimate_not_source_fact","rationale":"Synthetic editorial release window.",
 "supporting_source_ids":["source"],"supporting_source_urls":["https://example.test/producer"]}}],
 "structure_profiles":[{"cuvee_id":"synthetic","scope":"cuvee_general_not_exact_release",
 "values_are":"structural_inference_not_direct_tasting_not_measured_chemistry","confidence":"medium","color":"red",
 "traits_0_to_5":{"body":4,"acidity":3,"tannin":3,"sweetness":0,"alcohol":3,"freshness":3,"savoury":2,"concentration":3},
 "aroma_families":[],"source_ids":["source"]}],
 "sources":[{"id":"source","title":"Synthetic reference","url":"https://example.test/producer"}]}$json$)->>'exchange_id'),true);
reset role;
insert into private.common_library_profile_identity_decisions(exchange_id,identity_map,reason,reviewed_by)
 values(current_setting('test.exchange')::uuid,
 '{"producer_id":"fb992200-0000-4000-8000-000000000020","cuvees":{"synthetic":"fb992200-0000-4000-8000-000000000021"}}'::jsonb,
 'Synthetic identity for testing.','fb992200-0000-4000-8000-000000000001');
set local role authenticated;
select is(public.preview_common_library_cuvee_structure(current_setting('test.exchange')::uuid,0)->>'status',
 'ready','An actual non-vintage-specific structure exchange format is accepted');
select set_config('test.shared',public.share_owned_editorial_profiles(array[current_setting('test.exchange')::uuid],true)::text,true);
select is((current_setting('test.shared')::jsonb->>'prepared')::integer,1,'The authorized structure is prepared');
select is((current_setting('test.shared')::jsonb->>'prepared_windows')::integer,1,'The exact-vintage estimate is prepared');
select is(public.get_wine_maturity('fb992200-0000-4000-8000-000000000015')#>>'{editorial_reference,best_end_year}',
 '2040','Exact cuvee and vintage use the release window when no appellation is recorded');
reset role;
insert into public.drinking_window_reference_rows(version_id,scope,producer_id,product_id,release_id,
 appellation_id,region_id,wine_color,vintage_year,format_ml,all_at_scope,first_trial_year,best_start_year,best_end_year,rationale)
 select version_id,'release','fb992200-0000-4000-8000-000000000020','fb992200-0000-4000-8000-000000000021',
 'fb992200-0000-4000-8000-000000000022','fb992200-0000-4000-8000-000000000016',
 'fb992200-0000-4000-8000-000000000010','red',2022,750,true,2025,2028,2045,'Unshared synthetic draft.'
 from private.common_library_editorial_workspace;
set local role authenticated;
select is(public.get_wine_maturity('fb992200-0000-4000-8000-000000000015')#>>'{editorial_reference,best_end_year}',
 '2040','An unshared conflicting draft cannot hide the authorized window');
reset role;
update public.wines set appellation='Synthetic other appellation' where id='fb992200-0000-4000-8000-000000000015';
set local role authenticated;
select is(public.get_wine_maturity('fb992200-0000-4000-8000-000000000015')->>'effective_source','unavailable',
 'A recorded conflicting appellation does not use the authorized window');
reset role;
select is((private.common_library_effective_pairing_traits('fb992200-0000-4000-8000-000000000012','{}'::jsonb)->>'body')::numeric,
 4::numeric,'Shared editorial structure supplies a scoring trait');
select is(private.common_library_effective_pairing_traits('fb992200-0000-4000-8000-000000000012','{}'::jsonb)#>>'{_library,status}',
 'editorial_estimate','The scoring trait remains an editorial estimate');
select ok((select private.common_library_pairing_may_apply(w) from public.wines w where w.id='fb992200-0000-4000-8000-000000000017'),
 'The pairing prefilter keeps an unlinked wine with a plausible cuvee');
select isnt((private.common_library_effective_pairing_traits('fb992200-0000-4000-8000-000000000017','{}'::jsonb)->>'body'),null,
 'A plausible automatically matched cuvee retains the structure input');
select ok(not (select private.common_library_pairing_may_apply(w) from public.wines w where w.id='fb992200-0000-4000-8000-000000000018'),
 'The pairing prefilter skips a wine with no plausible shared product');
select ok((select private.common_library_pairing_may_apply_prepared(w,
 '[{"producer_id":"fb992200-0000-4000-8000-000000000020","producer":"synthetic correction producer","product":"synthetic correction cuvee","producer_aliases":[],"product_aliases":[],"anchors":[]}]'::jsonb,
 false,'{}'::text[]) from public.wines w where w.id='fb992200-0000-4000-8000-000000000017'),
 'The request-wide candidate list keeps a plausible automatically matched cuvee');
select ok(not (select private.common_library_pairing_may_apply_prepared(w,
 '[{"producer_id":"fb992200-0000-4000-8000-000000000020","producer":"synthetic correction producer","product":"synthetic correction cuvee","producer_aliases":[],"product_aliases":[],"anchors":[]}]'::jsonb,
 false,'{}'::text[]) from public.wines w where w.id='fb992200-0000-4000-8000-000000000018'),
 'The request-wide candidate list skips an unrelated product');
select is((private.common_library_pairing_traits_prevalidated('fb992200-0000-4000-8000-000000000012','{}'::jsonb,
 (select array_agg(revision_id::text||':'||exchange_id::text) from private.common_library_editorial_shares
  where exchange_id=current_setting('test.exchange')::uuid), '{}', '[]', true, '{}')->>'body')::numeric,
 4::numeric,'A request-wide validated share retains the original scoring trait');
select is(private.common_library_pairing_traits_prevalidated('fb992200-0000-4000-8000-000000000012','{}'::jsonb,
 '{}','{}','[]',true,'{}')->>'body',null,'An unvalidated share cannot contribute to the optimized scorer');
select ok(not has_function_privilege('authenticated',
 'private.common_library_pairing_traits_prevalidated(uuid,jsonb,text[],text[],jsonb,boolean,text[])','execute'),
 'Callers cannot provide their own validation cache');
select is((select command from cron.job where jobname='cellarmanager-library-authorized-refresh'),
 'select private.refresh_authorized_editorial_profiles(5)','The existing worker refreshes authorized profiles in bounded batches');
set local role authenticated;
select is(jsonb_array_length(public.get_household_maturity_overview_page('fb992200-0000-4000-8000-000000000011',null,1)->'page_cursors'),
 4,'The first page advertises the remaining page boundaries');
select is(jsonb_array_length(public.get_household_maturity_overview_page('fb992200-0000-4000-8000-000000000011',null,1)->'items'),
 1,'The optimized page returns only its selected wine');
reset role;
select * from finish();
rollback;
