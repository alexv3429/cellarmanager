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
-- Independent wines share a previously confirmed product, release or package.
insert into public.wine_reference_entities(id,entity_type) values('fb992200-0000-4000-8000-000000000070','package');
insert into public.wine_reference_packages(id,release_id,volume_ml) values('fb992200-0000-4000-8000-000000000070','fb992200-0000-4000-8000-000000000022',750);
insert into public.wines(id,household_id,producer,cuvee,vintage,color,area,appellation,format_ml,wine_reference_type,wine_reference_id)
select v.id,w.household_id,w.producer,w.cuvee,w.vintage,w.color,w.area,w.appellation,w.format_ml,v.kind,v.reference
from public.wines w cross join (values
 ('fb992200-0000-4000-8000-000000000061'::uuid,'product','fb992200-0000-4000-8000-000000000021'::uuid),
 ('fb992200-0000-4000-8000-000000000062'::uuid,'product','fb992200-0000-4000-8000-000000000021'::uuid),
 ('fb992200-0000-4000-8000-000000000063'::uuid,'product','fb992200-0000-4000-8000-000000000021'::uuid),
 ('fb992200-0000-4000-8000-000000000064'::uuid,'product','fb992200-0000-4000-8000-000000000021'::uuid),
 ('fb992200-0000-4000-8000-000000000065'::uuid,'release','fb992200-0000-4000-8000-000000000022'::uuid),
 ('fb992200-0000-4000-8000-000000000066'::uuid,'package','fb992200-0000-4000-8000-000000000070'::uuid),
 ('fb992200-0000-4000-8000-000000000067'::uuid,'package','fb992200-0000-4000-8000-000000000070'::uuid),
 ('fb992200-0000-4000-8000-000000000068'::uuid,'product','fb992200-0000-4000-8000-000000000021'::uuid)
) v(id,kind,reference) where w.id='fb992200-0000-4000-8000-000000000015';
select set_config('test.stock_before',(select jsonb_agg(jsonb_build_array(wine_id,location_id,quantity,held_quantity) order by wine_id,location_id)::text from public.holdings where household_id='fb992200-0000-4000-8000-000000000011'),true);
set local role authenticated;
select is(public.get_wine_maturity('fb992200-0000-4000-8000-000000000061')#>>'{editorial_reference,best_end_year}','2040','Original edition receives its reviewed exact window');
reset role;
set local role authenticated;
select public.update_wine_catalog('fb992200-0000-4000-8000-000000000061','Synthetic correction producer','Synthetic correction cuvee',2022,'red',null,'Synthetic correction region',1500);
reset role;
select is((select wine_reference_id from public.wines where id='fb992200-0000-4000-8000-000000000061'),'fb992200-0000-4000-8000-000000000021'::uuid,'Size edit preserves the confirmed product');
set local role authenticated;
select is(public.get_wine_maturity('fb992200-0000-4000-8000-000000000061')#>>'{editorial_reference,best_end_year}',null,'Size edit immediately excludes the 750ml-specific window');
reset role;
select is((private.common_library_effective_pairing_traits('fb992200-0000-4000-8000-000000000061','{}')->>'body')::numeric,4::numeric,'Size edit retains valid cuvee-level structure');
set local role authenticated;
select public.update_wine_catalog('fb992200-0000-4000-8000-000000000062','Synthetic correction producer','Synthetic correction cuvee',2024,'red',null,'Synthetic correction region',750);
reset role;
select is((select wine_reference_id from public.wines where id='fb992200-0000-4000-8000-000000000062'),'fb992200-0000-4000-8000-000000000021'::uuid,'Vintage edit preserves the confirmed product');
set local role authenticated;
select is(public.get_wine_maturity('fb992200-0000-4000-8000-000000000062')#>>'{editorial_reference,best_end_year}',null,'Vintage edit excludes the former vintage window');
reset role;
select is((private.common_library_effective_pairing_traits('fb992200-0000-4000-8000-000000000062','{}')->>'body')::numeric,4::numeric,'Vintage edit retains the valid general cuvee structure');
set local role authenticated;
select public.update_wine_catalog('fb992200-0000-4000-8000-000000000063','Synthetic correction producer','Synthetic correction cuvee',2022,'white',null,'Synthetic correction region',750);
reset role;
select is((select wine_reference_id from public.wines where id='fb992200-0000-4000-8000-000000000063'),null::uuid,'Color changes do not preserve an unverified product association');
select is(private.common_library_effective_pairing_traits('fb992200-0000-4000-8000-000000000063','{}')->>'body',null,'Color edit does not reuse the red structure');
set local role authenticated;
select public.update_wine_catalog('fb992200-0000-4000-8000-000000000064','Synthetic correction producer','Other unverified cuvee',2022,'red',null,'Synthetic correction region',750);
reset role;
select is((select wine_reference_id from public.wines where id='fb992200-0000-4000-8000-000000000064'),null::uuid,'A cuvee identity change invalidates the association');
set local role authenticated;
select public.update_wine_catalog('fb992200-0000-4000-8000-000000000065','Synthetic correction producer','Synthetic correction cuvee',2022,'red',null,'Synthetic correction region',1700);
reset role;
select is((select wine_reference_type from public.wines where id='fb992200-0000-4000-8000-000000000065'),'release','A release identity survives a format-only edit');
select is((select wine_reference_id from public.wines where id='fb992200-0000-4000-8000-000000000065'),'fb992200-0000-4000-8000-000000000022'::uuid,'The original release remains unchanged');
set local role authenticated;
select public.update_wine_catalog('fb992200-0000-4000-8000-000000000065','Synthetic correction producer','Synthetic correction cuvee',2026,'red',null,'Synthetic correction region',1700);
reset role;
select is((select wine_reference_type from public.wines where id='fb992200-0000-4000-8000-000000000065'),'product','A changed vintage drops release specificity');
select is((select wine_reference_id from public.wines where id='fb992200-0000-4000-8000-000000000065'),'fb992200-0000-4000-8000-000000000021'::uuid,'A changed vintage retains only the release recorded parent');
set local role authenticated;
select public.update_wine_catalog('fb992200-0000-4000-8000-000000000066','Synthetic correction producer','Synthetic correction cuvee',2022,'red',null,'Synthetic correction region',1600);
reset role;
select is((select wine_reference_type from public.wines where id='fb992200-0000-4000-8000-000000000066'),'release','A changed package size drops package specificity');
select is((select wine_reference_id from public.wines where id='fb992200-0000-4000-8000-000000000066'),'fb992200-0000-4000-8000-000000000022'::uuid,'A package size change retains its recorded release');
set local role authenticated;
select public.update_wine_catalog('fb992200-0000-4000-8000-000000000067','Synthetic correction producer','Synthetic correction cuvee',2025,'red',null,'Synthetic correction region',750);
reset role;
select is((select wine_reference_type from public.wines where id='fb992200-0000-4000-8000-000000000067'),'product','A package vintage change drops package and release specificity');
select is((select wine_reference_id from public.wines where id='fb992200-0000-4000-8000-000000000067'),'fb992200-0000-4000-8000-000000000021'::uuid,'A package vintage change retains only recorded product lineage');
update public.wines set format_ml=1500,wine_reference_id='fb992200-0000-4000-8000-000000000022',wine_reference_type='release' where id='fb992200-0000-4000-8000-000000000068';
select is((select wine_reference_id from public.wines where id='fb992200-0000-4000-8000-000000000068'),null::uuid,'A different reference supplied in the same edit is not treated as an established ancestor');
set local role authenticated;
select is(public.get_wine_maturity('fb992200-0000-4000-8000-000000000012')#>>'{editorial_reference,best_end_year}','2040','An unrelated original wine keeps the exact release window');
reset role;
select is((select jsonb_agg(jsonb_build_array(wine_id,location_id,quantity,held_quantity) order by wine_id,location_id)::text from public.holdings where household_id='fb992200-0000-4000-8000-000000000011'),current_setting('test.stock_before'),'Identity and evidence checks do not change physical or held stock');
-- Trigger elevation must not bypass the public edit RPC's household checks.
insert into auth.users(id,email) values ('fb992200-0000-4000-8000-000000000099','outside-lineage@example.test');
set local request.jwt.claim.sub='fb992200-0000-4000-8000-000000000099';
set local role authenticated;
select throws_ok($q$select public.update_wine_catalog('fb992200-0000-4000-8000-000000000061','Synthetic correction producer','Synthetic correction cuvee',2022,'red',null,'Synthetic correction region',1800)$q$,
 '42501',null,'An unrelated user cannot edit or relink another household wine');
reset role;
select is((select format_ml from public.wines where id='fb992200-0000-4000-8000-000000000061'),1500,'The unauthorized edit leaves the wine unchanged');
select * from finish();
rollback;
