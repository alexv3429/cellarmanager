begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
insert into auth.users(id,email) values
 ('fb993300-0000-4000-8000-000000000001','canonical-curator@example.test'),
 ('fb993300-0000-4000-8000-000000000002','canonical-member@example.test');
insert into public.enrichment_curator_eligibilities(user_id,display_name,profile_scopes,rationale,granted_by)
 values('fb993300-0000-4000-8000-000000000001','Curator',array['drinking-window'],'Synthetic intake test.','database-test');
set local request.jwt.claim.sub='fb993300-0000-4000-8000-000000000001';
set local role authenticated;
select set_config('test.place',(public.import_drinking_window_profile_exchange($json$
 {"format":"cellarmanager.place_profile","schema_version":"1.0.0","dataset_version":"1.0.0",
 "language":"fr","status":"draft_for_curator_review","profile_kind":"appellation",
 "place":{"name":"Synthetic Aurelia Cru","region":"Synthetic Aurelia Valley","country_code":"FR",
 "aliases":["Aurelia Appellation"]},"ageing_groups":[],"facts":[],"sources":[{"id":"source","title":"Synthetic reference","url":"https://example.test/region"}]}
 $json$::jsonb)->>'id'),true);
select set_config('test.producer',(public.import_drinking_window_profile_exchange($json$
 {"format":"cellarmanager.producer_research","schema_version":"1.1.0","dataset_version":"1.0.0",
 "scope":"producer_independent_of_any_household","status":"draft_for_curator_review","language":"fr",
 "import_policy":{"no_direct_production_publication":true,"review_required":true},
 "producer":{"name":"Domaine Synthetic Helios","country":"France","region":"Synthetic Aurelia Valley",
 "aliases":["Synthetic Helios"]},"cuvees":[{"id":"lune","name":"Synthetic Lune",
 "region":"Synthetic Aurelia Valley","appellation":"Synthetic Aurelia Cru","color":"red",
 "identity_status":"source_supported","aliases":["Synthetic Lune Speciale","Synthetic Old Lune","Old Lune"],
 "name_history":[{"name":"Synthetic Old Lune","through_vintage":2020}],"grape":"Gamay","source_ids":["source"]},
 {"id":"missing-source","name":"Synthetic Unverified Star","region":"Synthetic Aurelia Valley",
 "appellation":"Synthetic Aurelia Cru","color":"red","identity_status":"source_supported","source_ids":["absent"]}],
 "exact_release_calibrations":[{"cuvee_id":"lune","vintage":2022,"format_ml":750,
 "release_existence":{"status":"confirmed_by_named_vintage_source","source_ids":["source"]},"proposal":{
 "first_trial_year":2025,"best_start_year":2028,"best_end_year":2040,
 "date_origin":"curator_model_estimate_not_source_fact","rationale":"Synthetic editorial guidance for a distinct cuvée.",
 "supporting_source_ids":["source"],"supporting_source_urls":["https://example.test/helios"]}}],
 "sources":[{"id":"source","title":"Synthetic reference","url":"https://example.test/helios"}]}
 $json$::jsonb)->>'id'),true);
reset role;
select is((select count(*)::integer from public.wine_reference_producers where canonical_name='Domaine Synthetic Helios'),0,
 'Archiving a profile does not make its identities public');
set local role authenticated;
select lives_ok(format('select public.share_owned_editorial_profiles(array[%L::uuid,%L::uuid],true)',
 current_setting('test.place'),current_setting('test.producer')),'Authorized batch creates and prepares sufficiently precise identities');
reset role;
select is((select count(*)::integer from public.enrichment_places where canonical_name='Synthetic Aurelia Valley' and place_type='region'),1,
 'A missing region is created once');
select is((select count(*)::integer from public.enrichment_places p join public.enrichment_places r on r.id=p.parent_id
 where p.canonical_name='Synthetic Aurelia Cru' and p.place_type='appellation' and r.canonical_name='Synthetic Aurelia Valley'),1,
 'A missing appellation is linked to its explicit region');
select is((select count(*)::integer from public.wine_reference_producers where canonical_name='Domaine Synthetic Helios'),1,
 'A missing producer is created without an LWIN');
select is((select count(*)::integer from public.wine_reference_products x join public.wine_reference_producers p on p.id=x.producer_id
 where p.canonical_name='Domaine Synthetic Helios' and x.canonical_name='Synthetic Lune'),1,'A sourced cuvée is created under the producer');
select is((select count(*)::integer from public.wine_reference_products where canonical_name='Synthetic Unverified Star'),0,
 'An unresolved source reference does not create an identity');
select is((select count(*)::integer from public.wine_reference_releases r join public.wine_reference_products x on x.id=r.product_id
 where x.canonical_name='Synthetic Lune' and r.vintage_year=2022),1,'A documented vintage receives a release identity');
select is((select count(*)::integer from public.wine_reference_aliases where alias_value='Synthetic Lune Speciale'),1,
 'A non-conflicting current cuvée alias is retained');
select is((select count(*)::integer from public.wine_reference_aliases where alias_value='Synthetic Old Lune'),0,
 'A dated historical name is not stored as a timeless alias');
select is((select count(*)::integer from public.wine_reference_aliases where alias_value='Old Lune'),0,
 'A shortened historical name is not stored as a timeless alias');
select is((select count(*)::integer from private.common_library_profile_identity_decisions where exchange_id=current_setting('test.producer')::uuid),0,
 'Automatic intake does not manufacture a reviewed identity decision');
select is((select count(*)::integer from private.common_library_profile_canonical_intake where exchange_id=current_setting('test.producer')::uuid),3,
 'Producer, product and vintage retain profile provenance');
select is((select count(*)::integer from private.common_library_editorial_shares s
 where s.exchange_id=current_setting('test.producer')::uuid),1,
 'The cuvée fact is usable from the newly established identity');
select is((select count(*)::integer from private.common_library_editorial_window_shares s
 where s.exchange_id=current_setting('test.producer')::uuid),1,
 'The exact vintage window is usable from the newly established identity');
set local role authenticated;
select lives_ok(format('select public.share_owned_editorial_profiles(array[%L::uuid,%L::uuid],true)',
 current_setting('test.place'),current_setting('test.producer')),'Sharing again is idempotent');
reset role;
select is((select count(*)::integer from public.wine_reference_producers where canonical_name='Domaine Synthetic Helios'),1,'Re-sharing creates no producer duplicate');
select is((select count(*)::integer from public.wine_reference_aliases where alias_value='Synthetic Lune Speciale'),1,'Re-sharing creates no alias duplicate');
select is((select count(*)::integer from public.wine_reference_releases r join public.wine_reference_products x on x.id=r.product_id
 where x.canonical_name='Synthetic Lune' and r.vintage_year=2022),1,'Re-sharing creates no vintage duplicate');
select set_config('test.updated_document',(select jsonb_set(jsonb_set(jsonb_set(document,
 '{dataset_version}','"1.0.1"'::jsonb),'{producer,name}','"Domaine Synthetic Helios Nouveau"'::jsonb),
 '{cuvees,0,name}','"Synthetic Lune Speciale"'::jsonb)::text from private.drinking_window_profile_exchanges
 where id=current_setting('test.producer')::uuid),true);
set local role authenticated;
select set_config('test.updated',(public.import_drinking_window_profile_exchange(current_setting('test.updated_document')::jsonb)->>'id'),true);
select lives_ok(format('select public.share_owned_editorial_profiles(array[%L::uuid],true)',current_setting('test.updated')),
 'A later profile version reuses identities through documented aliases');
reset role;
select is((select count(*)::integer from public.wine_reference_producers where canonical_name like 'Domaine Synthetic Helios%'),1,
 'A documented producer alias does not create a duplicate producer');
select is((select count(*)::integer from public.wine_reference_products p join public.wine_reference_producers d on d.id=p.producer_id
 where d.canonical_name='Domaine Synthetic Helios'),1,'A documented cuvée alias does not create a duplicate product');
set local request.jwt.claim.sub='fb993300-0000-4000-8000-000000000002';
set local role authenticated;
select throws_ok(format('select public.share_owned_editorial_profiles(array[%L::uuid],true)',current_setting('test.producer')),
 '42501',null,'A non-curator cannot trigger identity creation');
reset role;
select * from finish();
rollback;
