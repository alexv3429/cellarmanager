begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
insert into auth.users(id,email) values
 ('fb991100-0000-4000-8000-000000000001','editorial-curator@example.test'),
 ('fb991100-0000-4000-8000-000000000002','editorial-member@example.test');
insert into public.enrichment_curator_eligibilities(user_id,display_name,profile_scopes,rationale,granted_by)
 values('fb991100-0000-4000-8000-000000000001','Curator',array['drinking-window'],'Editorial test.','database-test');
insert into public.enrichment_places(id,place_type,canonical_name,country_code)
 values('fb991100-0000-4000-8000-000000000010','region','Editorial synthetic region','FR');
insert into public.enrichment_places(id,place_type,canonical_name,country_code,parent_id)
 values('fb991100-0000-4000-8000-000000000014','appellation','Editorial synthetic appellation','FR',
 'fb991100-0000-4000-8000-000000000010');
insert into public.households(id,name) values('fb991100-0000-4000-8000-000000000011','Synthetic cellar');
insert into public.household_members(household_id,user_id,role)
 values('fb991100-0000-4000-8000-000000000011','fb991100-0000-4000-8000-000000000001','owner');
insert into public.wines(id,household_id,producer,cuvee,vintage,color,area)
 values('fb991100-0000-4000-8000-000000000012','fb991100-0000-4000-8000-000000000011','Synthetic','Cuvée',2022,'red','Editorial synthetic region');
insert into public.wines(id,household_id,producer,cuvee,vintage,color,area,appellation)
 values('fb991100-0000-4000-8000-000000000015','fb991100-0000-4000-8000-000000000011',
 'Synthetic','Other cuvée',2023,'red','Editorial synthetic region','Editorial synthetic appellation');
insert into public.cellars(id,household_id,name)
 values('fb991100-0000-4000-8000-000000000040','fb991100-0000-4000-8000-000000000011','Synthetic cellar');
insert into public.locations(id,household_id,cellar_id,code,storage_purpose)
 values('fb991100-0000-4000-8000-000000000041','fb991100-0000-4000-8000-000000000011',
 'fb991100-0000-4000-8000-000000000040','S','service');
insert into public.holdings(household_id,wine_id,location_id,quantity)
 values('fb991100-0000-4000-8000-000000000011','fb991100-0000-4000-8000-000000000012',
 'fb991100-0000-4000-8000-000000000041',2);
insert into public.wine_reference_entities(id,entity_type) values
 ('fb991100-0000-4000-8000-000000000020','producer'),('fb991100-0000-4000-8000-000000000021','producer'),
 ('fb991100-0000-4000-8000-000000000022','product'),('fb991100-0000-4000-8000-000000000025','release');
insert into public.wine_reference_producers(id,canonical_name) values
 ('fb991100-0000-4000-8000-000000000020','Synthetic producer A'),('fb991100-0000-4000-8000-000000000021','Synthetic producer B');
insert into public.wine_reference_products(id,producer_id,canonical_name)
 values('fb991100-0000-4000-8000-000000000022','fb991100-0000-4000-8000-000000000020','Synthetic product');
insert into public.wine_reference_releases(id,product_id,vintage_year)
 values('fb991100-0000-4000-8000-000000000025','fb991100-0000-4000-8000-000000000022',2022);
insert into public.wines(id,household_id,producer,cuvee,vintage,color,area,appellation,format_ml,wine_reference_type,wine_reference_id)
 values('fb991100-0000-4000-8000-000000000013','fb991100-0000-4000-8000-000000000011',
 'Synthetic producer A','Synthetic product',2022,'red','Editorial synthetic region','Editorial synthetic appellation',750,
 'release','fb991100-0000-4000-8000-000000000025');
insert into public.wines(id,household_id,producer,cuvee,vintage,color,area,appellation,format_ml,wine_reference_type,wine_reference_id)
 values('fb991100-0000-4000-8000-000000000016','fb991100-0000-4000-8000-000000000011',
 'Synthetic producer A','Synthetic product',2022,'red','Editorial synthetic region','Editorial synthetic appellation',750,
 'release','fb991100-0000-4000-8000-000000000025');
insert into public.holdings(household_id,wine_id,location_id,quantity)
 values('fb991100-0000-4000-8000-000000000011','fb991100-0000-4000-8000-000000000013',
 'fb991100-0000-4000-8000-000000000041',1);
insert into public.holdings(household_id,wine_id,location_id,quantity)
 values('fb991100-0000-4000-8000-000000000011','fb991100-0000-4000-8000-000000000016',
 'fb991100-0000-4000-8000-000000000041',1);
insert into public.wine_reference_aliases(entity_id,entity_type,alias_value,normalized_value)
 values('fb991100-0000-4000-8000-000000000020','producer','Synthetic','synthetic');
set local request.jwt.claim.sub='fb991100-0000-4000-8000-000000000001';
set local role authenticated;
select set_config('test.exchange',(public.import_knowledge_library_document('editorial/profile.json','json',
 $json${"format":"cellarmanager.place_profile","schema_version":"1.0.0","dataset_version":"1.0.0",
 "language":"fr","status":"draft_for_curator_review","profile_kind":"region",
 "place":{"name":"Editorial synthetic region","country_code":"FR"},"ageing_groups":[{
 "id":"regional-group","name":"Synthetic regional group","definition":"Synthetic editorial ageing group with explicit applicability.",
 "color":"red","source_ids":["source"],"members":[{"kind":"place","name":"Editorial synthetic appellation",
 "rationale":"Synthetic explicit membership for this appellation.","source_ids":["source"]}],"windows":[{
 "vintage":2023,"first_trial_year":2025,"best_start_year":2027,"best_end_year":2034,
 "rationale":"Synthetic editorial estimate for this regional group.","source_ids":["source"]}]}],
 "facts":[{"kind":"style","text":"Synthetic editorial style.","source_ids":["source"]},
 {"kind":"serving","text":"Serve fresh.","source_ids":["source"]},
 {"kind":"pairing","text":"Try with mushrooms.","source_ids":["source"]}],
 "sources":[{"id":"source","title":"Synthetic reference","url":"https://example.test/region"}]}$json$)->>'exchange_id'),true);
select set_config('test.preparation',public.prepare_knowledge_library_profile_facts(current_setting('test.exchange')::uuid)::text,true);
select set_config('test.producer_exchange',(public.import_knowledge_library_document('editorial/producer.json','json',
 $json${"format":"cellarmanager.producer_research","schema_version":"1.1.0","dataset_version":"1.0.0",
 "scope":"producer_independent_of_any_household","status":"draft_for_curator_review","language":"fr",
 "import_policy":{"no_direct_production_publication":true,"review_required":true},
 "producer":{"name":"Synthetic producer A"},"cuvees":[{"id":"synthetic","name":"Synthetic product",
 "region":"Editorial synthetic region","appellation":"Editorial synthetic appellation",
 "color":"red","grape":"Gamay","source_ids":["source"]}],"exact_release_calibrations":[{
 "cuvee_id":"synthetic","vintage":2022,"format_ml":750,
 "release_existence":{"status":"confirmed_by_named_vintage_source"},"proposal":{
 "first_trial_year":2025,"best_start_year":2028,"best_end_year":2040,
 "date_origin":"curator_model_estimate_not_source_fact","rationale":"Synthetic editorial guidance for a distinct vintage and cuvée.",
 "supporting_source_ids":["source"],"supporting_source_urls":["https://example.test/producer"]}}],
 "sources":[{"id":"source","title":"Synthetic reference","url":"https://example.test/producer"}]}$json$)->>'exchange_id'),true);
reset role;
insert into private.common_library_profile_identity_decisions(exchange_id,identity_map,reason,reviewed_by)
 values(current_setting('test.producer_exchange')::uuid,
 '{"producer_id":"fb991100-0000-4000-8000-000000000020","cuvees":{"synthetic":"fb991100-0000-4000-8000-000000000022"}}'::jsonb,
 'Synthetic test identity decision.','fb991100-0000-4000-8000-000000000001');
set local role authenticated;
select set_config('test.structure_revision',(public.create_common_library_modelled_structure(
 'fb991100-0000-4000-8000-000000000024','product','fb991100-0000-4000-8000-000000000022',
 3,4,2,1,2,4,null,3,array['Cherry'],'medium','fr',null,null,'red')->>'revision_id'),true);
select set_config('test.producer_structure_revision',(public.create_common_library_modelled_structure(
 'fb991100-0000-4000-8000-000000000027','producer','fb991100-0000-4000-8000-000000000020',
 null,null,null,null,null,null,4,null,array[]::text[],'medium','fr',null,null,'red')->>'revision_id'),true);
reset role;
do $$ begin
  if not exists(select 1 from public.enrichment_dish_profiles d join public.enrichment_knowledge_versions v
    on v.id=d.knowledge_version_id and v.status='active' where d.dish_key='salad-vinaigrette') then
    perform public.install_pairing_knowledge();
  end if;
end $$;
insert into public.wine_enrichment_projections(id,household_id,wine_id,knowledge_version_id,projection_type,
 context_key,method,specificity,confidence,input_fingerprint,recommendation)
 select 'fb991100-0000-4000-8000-000000000026','fb991100-0000-4000-8000-000000000011',
 'fb991100-0000-4000-8000-000000000013',v.id,'pairing','wine-profile','curated-inference','region',0.8,(select private.wine_enrichment_input_fingerprint(w) from public.wines w where w.id='fb991100-0000-4000-8000-000000000013'),
 '{"wine_color":"red","traits":{"body":2,"acidity":1,"tannin":2,"sweetness":1,"alcohol":2,"freshness":2,"savory":2,"concentration":2},"warnings":[]}'::jsonb
 from public.enrichment_knowledge_versions v where v.status='active';
-- Synthetic profile has independent reviewed place provenance.
insert into private.pairing_profile_sources(projection_id,source_kind,source_signature)
 select p.id,'place',private.pairing_place_signature((select w from public.wines w where w.id=p.wine_id)) from public.wine_enrichment_projections p where p.id='fb991100-0000-4000-8000-000000000026' and p.projection_type='pairing' and p.context_key='wine-profile'
 on conflict(projection_id) do nothing;
insert into private.common_library_cuvee_structure_imports(exchange_id,item_index,revision_id,imported_by)
 values(current_setting('test.producer_exchange')::uuid,0,current_setting('test.structure_revision')::uuid,
 'fb991100-0000-4000-8000-000000000001');
insert into private.common_library_cuvee_structure_imports(exchange_id,item_index,revision_id,imported_by)
 values(current_setting('test.producer_exchange')::uuid,1,current_setting('test.producer_structure_revision')::uuid,
 'fb991100-0000-4000-8000-000000000001');
set local role authenticated;
select set_config('test.pairing_before',public.get_pairing_suggestions('fb991100-0000-4000-8000-000000000011',
 'salad-vinaigrette','{"intensity":2,"fat":1,"acidity":4,"sweetness":0,"salt":2,"umami":1,"spice":0,"protein":0,"fish":0}'::jsonb,
 array['red'],null,5)::text,true);
select is(jsonb_array_length(current_setting('test.pairing_before')::jsonb->'suggestions'),0,
 'The existing scorer does not recommend the synthetic legacy structure for this dish');
select set_config('test.producer_sharing',public.share_owned_editorial_profiles(array[current_setting('test.producer_exchange')::uuid],true)::text,true);
select is((current_setting('test.producer_sharing')::jsonb->>'prepared')::integer,1,
 'An unambiguously mapped cuvée grape is prepared automatically');
select is((current_setting('test.producer_sharing')::jsonb->>'prepared_windows')::integer,1,
 'An unambiguously mapped editorial vintage window is prepared automatically');
select is((current_setting('test.producer_sharing')::jsonb->>'shared')::integer,
 3,'Collective sharing includes prepared cuvée and structure facts');
select set_config('test.producer_sharing_repeat',public.share_owned_editorial_profiles(array[current_setting('test.producer_exchange')::uuid],true)::text,true);
select is((current_setting('test.producer_sharing_repeat')::jsonb->>'prepared_windows')::integer,0,
 'Repeating a producer share does not duplicate JSON vintage windows');
select is((current_setting('test.producer_sharing_repeat')::jsonb->>'shared_windows')::integer,0,
 'Repeating a producer share does not duplicate shared-window links');
select set_config('test.pairing_after',public.get_pairing_suggestions('fb991100-0000-4000-8000-000000000011',
 'salad-vinaigrette','{"intensity":2,"fat":1,"acidity":4,"sweetness":0,"salt":2,"umami":1,"spice":0,"protein":0,"fish":0}'::jsonb,
 array['red'],null,5)::text,true);
select is(current_setting('test.pairing_after')::jsonb#>>'{suggestions,0,wine_id}',
 'fb991100-0000-4000-8000-000000000013','Shared structure changes the actual pairing ranking');
select ok(exists(select 1 from jsonb_array_elements(current_setting('test.pairing_after')::jsonb->'suggestions') s
  where s.value->>'wine_id'='fb991100-0000-4000-8000-000000000016'),
 'A complete shared structure participates without any legacy wine-profile projection');
select is((current_setting('test.pairing_after')::jsonb->>'assessed_candidates')::integer,2,
 'Pairing candidate counts include the library-only wine');
select is(current_setting('test.pairing_after')::jsonb#>>'{suggestions,0,library_structure,status}',
 'editorial_estimate','Pairing results identify the shared estimate used for scoring');
select is(current_setting('test.pairing_after')::jsonb#>>'{suggestions,0,library_structure,source_profiles,0}',
 'Synthetic producer A','Pairing results retain the provenance of the scoring input');
select public.review_wine_pairing_projection((current_setting('test.pairing_after')::jsonb#>>'{suggestions,0,projection_id}')::uuid,
 'useful','Synthetic personal feedback');
select set_config('test.pairing_with_feedback',public.get_pairing_suggestions('fb991100-0000-4000-8000-000000000011',
 'salad-vinaigrette','{"intensity":2,"fat":1,"acidity":4,"sweetness":0,"salt":2,"umami":1,"spice":0,"protein":0,"fish":0}'::jsonb,
 array['red'],null,5)::text,true);
select ok((current_setting('test.pairing_with_feedback')::jsonb#>'{suggestions,0,reasons}')
  @> '["You previously liked this wine with this dish profile."]'::jsonb,
 'Personal feedback still adjusts the library-based pairing score');
select isnt(current_setting('test.pairing_with_feedback')::jsonb#>>'{suggestions,0,projection_id}',
 current_setting('test.pairing_after')::jsonb#>>'{suggestions,0,projection_id}',
 'A changed personal input produces a new traceable projection');
select is((select value#>>'{grape,name}' from jsonb_array_elements(
 public.get_shared_editorial_facts('product','fb991100-0000-4000-8000-000000000022')->'items') where value->>'family'='grape'),
 'Gamay','An authorized cuvée grape is available to the shared reader');
select is((select value#>>'{structure,interpretation}' from jsonb_array_elements(
 public.get_shared_editorial_facts('product','fb991100-0000-4000-8000-000000000022')->'items') where value->>'family'='structure'),
 'modelled_hypothesis','Shared structure remains explicitly labelled as modelled');
select is((select value#>>'{structure,aromas,0}' from jsonb_array_elements(
 public.get_shared_editorial_facts('product','fb991100-0000-4000-8000-000000000022')->'items') where value->>'family'='structure'),
 'Cherry','Shared structure retains its aromas');
reset role;
select is((private.common_library_effective_pairing_traits('fb991100-0000-4000-8000-000000000013',
 '{"body":2,"acidity":1,"tannin":2,"sweetness":1,"alcohol":2,"freshness":2,"savory":2,"concentration":2}'::jsonb)->>'acidity')::numeric,
 4::numeric,'Shared cuvée structure replaces the legacy acidity in the scorer input');
select is((private.common_library_effective_pairing_traits('fb991100-0000-4000-8000-000000000013',
 '{"body":2,"acidity":1,"tannin":2,"sweetness":1,"alcohol":2,"freshness":2,"savory":2,"concentration":2}'::jsonb)->>'savory')::numeric,
 4::numeric,'A missing cuvée trait falls back to the shared producer before the legacy model');
select isnt(private.score_wine_pairing(private.common_library_effective_pairing_traits('fb991100-0000-4000-8000-000000000013',
 '{"body":2,"acidity":1,"tannin":2,"sweetness":1,"alcohol":2,"freshness":2,"savory":2,"concentration":2}'::jsonb),
 '{"intensity":3,"fat":1,"acidity":4,"sweetness":0,"salt":1,"umami":1,"spice":0,"protein":0,"fish":0}'::jsonb,
 'ready',null,null)->>'score',private.score_wine_pairing(
 '{"body":2,"acidity":1,"tannin":2,"sweetness":1,"alcohol":2,"freshness":2,"savory":2,"concentration":2}'::jsonb,
 '{"intensity":3,"fat":1,"acidity":4,"sweetness":0,"salt":1,"umami":1,"spice":0,"protein":0,"fish":0}'::jsonb,
 'ready',null,null)->>'score','Shared structure changes the existing pairing score');
set local role authenticated;
select is(public.get_wine_maturity('fb991100-0000-4000-8000-000000000013')#>>'{editorial_reference,best_end_year}',
 '2040','A JSON vintage window is available through the existing maturity reader');
select is(jsonb_array_length(public.get_shared_editorial_facts('region','fb991100-0000-4000-8000-000000000010')->'items'),0,
 'An imported profile is not exposed before its ownership is attested');
select is(public.get_wine_editorial_identity('fb991100-0000-4000-8000-000000000012')->>'region_id',
 'fb991100-0000-4000-8000-000000000010','A household member can resolve their own regional identity');
select is(public.get_wine_editorial_identity('fb991100-0000-4000-8000-000000000012')->>'producer_id',
 'fb991100-0000-4000-8000-000000000020','A unique canonical producer alias can be reused without changing the wine');
reset role;
select is((select l.producer_id from public.wines w cross join lateral private.drinking_window_wine_reference_lineage(w) l
 where w.id='fb991100-0000-4000-8000-000000000012'),'fb991100-0000-4000-8000-000000000020'::uuid,
 'The shared resolver reuses an unambiguous producer alias for all wine inputs');
insert into public.wine_reference_aliases(entity_id,entity_type,alias_value,normalized_value)
 values('fb991100-0000-4000-8000-000000000021','producer','Synthetic','synthetic');
set local role authenticated;
select is(public.get_wine_editorial_identity('fb991100-0000-4000-8000-000000000012')->>'producer_id',null,
 'An ambiguous alias does not choose a producer');
reset role;
insert into public.wine_reference_household_producer_preferences
 (household_id,source_producer_normalized,source_producer_text,producer_id,decided_by)
 values('fb991100-0000-4000-8000-000000000011','synthetic','Synthetic',
 'fb991100-0000-4000-8000-000000000021','fb991100-0000-4000-8000-000000000001');
set local role authenticated;
select is(public.get_wine_editorial_identity('fb991100-0000-4000-8000-000000000012')->>'producer_id',
 'fb991100-0000-4000-8000-000000000021','The existing household producer decision takes precedence');
reset role;
insert into public.drinking_window_reference_versions(id,version_number,status)
 values('fb991100-0000-4000-8000-000000000030',987654321,'draft');
insert into public.drinking_window_reference_rows
 (id,version_id,scope,region_id,wine_color,vintage_year,all_at_scope,first_trial_year,best_start_year,best_end_year,rationale)
 values('fb991100-0000-4000-8000-000000000031','fb991100-0000-4000-8000-000000000030','region',
 'fb991100-0000-4000-8000-000000000010','red',2022,true,2025,2028,2038,'Synthetic editorial estimate');
insert into private.drinking_window_profile_exchange_links(exchange_id,version_id,reference_row_id,source_key,approved_by)
 values(current_setting('test.exchange')::uuid,'fb991100-0000-4000-8000-000000000030',
 'fb991100-0000-4000-8000-000000000031','synthetic-window','fb991100-0000-4000-8000-000000000001');
select is(private.common_library_editorial_window_for_wine('fb991100-0000-4000-8000-000000000012'),null,
 'Unshared editorial windows cannot affect recommendations');
select set_config('test.document_sha',(select content_sha256 from private.knowledge_library_documents
 where exchange_id=current_setting('test.exchange')::uuid limit 1),true);
set local role authenticated;
select is(public.preview_owned_editorial_documents(array[current_setting('test.document_sha')])#>>'{0,shared}',
 'false','Batch preview identifies an archived profile not yet shared');
select is((public.share_owned_editorial_documents(array[current_setting('test.document_sha')],true)->>'shared')::int,3,
 'Three editorial revisions are shared in a batch without re-importing the document');
select is(public.preview_owned_editorial_documents(array[current_setting('test.document_sha')])#>>'{0,shared}',
 'true','Batch preview detects the existing collective authorization');
select is(public.get_wine_maturity('fb991100-0000-4000-8000-000000000015')#>>'{editorial_reference,best_end_year}',
 '2034','A region-profile vintage window applies to its explicitly mapped member');
reset role;
select is(private.common_library_editorial_window_for_wine('fb991100-0000-4000-8000-000000000012')->>'best_start_year','2028',
 'A shared, applicable window is available to the common resolver');
set local role authenticated;
select is(public.get_wine_maturity('fb991100-0000-4000-8000-000000000012')->>'effective_source','editorial_estimate',
 'The existing maturity reader selects the shared editorial estimate before the legacy model');
select is(public.get_wine_maturity('fb991100-0000-4000-8000-000000000012')#>>'{editorial_reference,best_start_year}','2028',
 'The maturity reader returns the selected editorial years');
select is((select value->>'effective_source' from jsonb_array_elements(
 public.get_household_maturity_overview('fb991100-0000-4000-8000-000000000011'))
 where value->>'wine_id'='fb991100-0000-4000-8000-000000000012'),'editorial_estimate',
 'The household maturity overview uses the same shared editorial estimate');
select is((select value->>'storage_purpose' from jsonb_array_elements(
 public.get_household_maturity_overview('fb991100-0000-4000-8000-000000000011'))
 where value->>'wine_id'='fb991100-0000-4000-8000-000000000012'),
 public.get_wine_maturity('fb991100-0000-4000-8000-000000000012')#>>'{effective_storage,purpose}',
 'Placement uses the same selected years in both views');
select is(public.get_wine_personal_guidance('fb991100-0000-4000-8000-000000000012')#>>'{editorial_guidance,service,0,text}',
 'Serve fresh.','The existing guidance reader includes the shared editorial service advice');
select is(public.get_wine_personal_guidance('fb991100-0000-4000-8000-000000000012')#>>'{editorial_guidance,pairing,0,text}',
 'Try with mushrooms.','The existing guidance reader includes the shared editorial pairing advice');
select public.set_wine_maturity_override_checked('fb991100-0000-4000-8000-000000000012', public.get_wine_maturity('fb991100-0000-4000-8000-000000000012')->>'wine_identity_token',2026,2030,2040,2041,null,'Synthetic personal dates');
select is(public.get_wine_maturity('fb991100-0000-4000-8000-000000000012')->>'effective_source','manual',
 'Personal dates keep priority over shared editorial estimates');
select public.set_wine_maturity_override_checked('fb991100-0000-4000-8000-000000000012', public.get_wine_maturity('fb991100-0000-4000-8000-000000000012')->>'wine_identity_token',2026,2030,2040,2041,'aging','Synthetic preference');
select is(public.get_wine_maturity('fb991100-0000-4000-8000-000000000012')#>>'{override,storage_purpose}','aging',
 'An explicit personal placement preference remains unchanged');
select is(public.get_wine_maturity('fb991100-0000-4000-8000-000000000012')->'effective_storage',null,
 'Computed placement does not replace an explicit personal placement preference');
select public.clear_wine_maturity_override_checked('fb991100-0000-4000-8000-000000000012', public.get_wine_maturity('fb991100-0000-4000-8000-000000000012')->>'wine_identity_token');
reset role;
update public.drinking_window_reference_rows set best_end_year=2039 where id='fb991100-0000-4000-8000-000000000031';
select is(private.common_library_editorial_window_for_wine('fb991100-0000-4000-8000-000000000012'),null,
 'Changing a draft does not silently change a shared window');
set local role authenticated;
select is((public.share_owned_editorial_profiles(array[current_setting('test.exchange')::uuid],true)->>'shared')::int,0,
 'Repeating authorization does not duplicate records');
select throws_ok($q$select public.share_owned_editorial_profiles(array[current_setting('test.exchange')::uuid],false)$q$,
 '22023','Confirm ownership of selected editorial profiles','Ownership must be explicitly confirmed');
set local request.jwt.claim.sub='fb991100-0000-4000-8000-000000000002';
select throws_ok($q$select public.get_wine_editorial_identity('fb991100-0000-4000-8000-000000000012')$q$,
 '42501','User is not a member of this household','Other households cannot resolve a private wine');
reset role;
insert into public.household_members(household_id,user_id,role)
 values('fb991100-0000-4000-8000-000000000011','fb991100-0000-4000-8000-000000000002','member');
set local role authenticated;
select is(public.get_wine_personal_guidance('fb991100-0000-4000-8000-000000000012')#>>'{editorial_guidance,pairing,0,text}',
 'Try with mushrooms.','A non-curator household member can use shared editorial advice');
select is(jsonb_array_length(public.get_shared_editorial_facts('region','fb991100-0000-4000-8000-000000000010')->'items'),3,
 'Authenticated non-curator can read the authorized typed editorial fact');
select is(public.get_shared_editorial_facts('region','fb991100-0000-4000-8000-000000000010')#>>'{items,0,status}','editorial',
 'Sharing does not describe the estimate as reviewed');
select is(public.get_shared_editorial_facts('region','fb991100-0000-4000-8000-000000000010')#>>'{items,0,sources,0,review_status}','unreviewed',
 'Provenance is identified without describing sources as reviewed');
select throws_ok($q$select public.share_owned_editorial_profiles(array[current_setting('test.exchange')::uuid],true)$q$,
 '42501','An active curator grant for this profile type is required','Non-curator cannot authorize sharing');
reset role;
select ok(not has_table_privilege('authenticated','private.knowledge_library_documents','select'),
 'The original document remains private');
select is((select review_status from public.common_library_fact_revisions where id=(current_setting('test.preparation')::jsonb#>>'{items,0,revision_id}')::uuid),
 'draft','Sharing does not create a review decision');
select is((select count(*) from public.common_library_fact_evidence where revision_id=(current_setting('test.preparation')::jsonb#>>'{items,0,revision_id}')::uuid),
 0::bigint,'Sharing does not create fictitious evidence');
update public.drinking_window_ageing_group_memberships set rationale='Changed synthetic group membership rationale.'
 where group_id=(select group_id from private.drinking_window_profile_group_links
   where exchange_id=current_setting('test.exchange')::uuid limit 1);
select is(private.common_library_editorial_window_for_wine('fb991100-0000-4000-8000-000000000015'),null,
 'Editing a group membership invalidates the previously shared window');
set local request.jwt.claim.sub='fb991100-0000-4000-8000-000000000001';
set local role authenticated;
select set_config('test.conflicting_structure',(public.create_common_library_modelled_structure(
 'fb991100-0000-4000-8000-000000000028','product','fb991100-0000-4000-8000-000000000022',
 null,5,null,null,null,null,null,null,array[]::text[],'medium','fr',null,null,'red')->>'revision_id'),true);
reset role;
insert into private.common_library_cuvee_structure_imports(exchange_id,item_index,revision_id,imported_by)
 values(current_setting('test.producer_exchange')::uuid,2,current_setting('test.conflicting_structure')::uuid,
 'fb991100-0000-4000-8000-000000000001');
set local role authenticated;
select public.share_owned_editorial_profiles(array[current_setting('test.producer_exchange')::uuid],true);
reset role;
select is((private.common_library_effective_pairing_traits('fb991100-0000-4000-8000-000000000013',
 '{"body":2,"acidity":1,"tannin":2,"sweetness":1,"alcohol":2,"freshness":2,"savory":2,"concentration":2}'::jsonb)->>'acidity')::numeric,
 1::numeric,'Conflicting same-level characteristics do not select an arbitrary winner');
select ok(private.common_library_effective_pairing_traits('fb991100-0000-4000-8000-000000000013',
 '{"body":2,"acidity":1,"tannin":2,"sweetness":1,"alcohol":2,"freshness":2,"savory":2,"concentration":2}'::jsonb)
 #>'{_library,conflicting_fields}' @> '["acidity"]'::jsonb,'Conflicting scoring characteristics are reported');
select * from finish();
rollback;
