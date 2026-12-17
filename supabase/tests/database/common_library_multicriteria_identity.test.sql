begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();

insert into auth.users(id,email) values
 ('ab771100-0000-4000-8000-000000000001','matching-owner@example.test'),
 ('ab771100-0000-4000-8000-000000000002','matching-outsider@example.test');
insert into public.enrichment_curator_eligibilities(user_id,display_name,profile_scopes,rationale,granted_by)
 values('ab771100-0000-4000-8000-000000000001','Curator',array['drinking-window'],
 'Synthetic matching test.','database-test');
insert into public.households(id,name) values('ab771100-0000-4000-8000-000000000010','Matching test');
insert into public.household_members(household_id,user_id,role)
 values('ab771100-0000-4000-8000-000000000010','ab771100-0000-4000-8000-000000000001','owner');
insert into public.enrichment_places(id,place_type,canonical_name,country_code)
 values('ab771100-0000-4000-8000-000000000011','region','Synthetic Bourgogne','FR'),
 ('ab771100-0000-4000-8000-000000000013','region','Synthetic Southwest','FR');
insert into public.enrichment_places(id,place_type,canonical_name,country_code,parent_id)
 values('ab771100-0000-4000-8000-000000000012','appellation','Synthetic Morgon','FR',
 'ab771100-0000-4000-8000-000000000011'),
 ('ab771100-0000-4000-8000-000000000014','appellation','Synthetic Madiran','FR',
 'ab771100-0000-4000-8000-000000000013');
insert into public.wine_reference_entities(id,entity_type) values
 ('ab771100-0000-4000-8000-000000000020','producer'),
 ('ab771100-0000-4000-8000-000000000021','product'),
 ('ab771100-0000-4000-8000-000000000022','release'),
 ('ab771100-0000-4000-8000-000000000023','producer'),
 ('ab771100-0000-4000-8000-000000000024','product'),
 ('ab771100-0000-4000-8000-000000000025','release');
insert into public.wine_reference_producers(id,canonical_name) values
 ('ab771100-0000-4000-8000-000000000020','Domaine Astral'),
 ('ab771100-0000-4000-8000-000000000023','Domaine Boréal');
insert into public.wine_reference_products(id,producer_id,canonical_name) values
 ('ab771100-0000-4000-8000-000000000021','ab771100-0000-4000-8000-000000000020','Les Caillerets'),
 ('ab771100-0000-4000-8000-000000000024','ab771100-0000-4000-8000-000000000023','Les Caillerets');
insert into public.wine_reference_releases(id,product_id,vintage_year)
 values('ab771100-0000-4000-8000-000000000022','ab771100-0000-4000-8000-000000000021',2022),
 ('ab771100-0000-4000-8000-000000000025','ab771100-0000-4000-8000-000000000024',2022);
insert into public.wine_reference_aliases(entity_id,entity_type,alias_value,normalized_value)
 values('ab771100-0000-4000-8000-000000000020','producer','Maison des Étoiles','maison des etoiles');
insert into public.wines(id,household_id,producer,cuvee,vintage,color,area,appellation)
 values('ab771100-0000-4000-8000-000000000030','ab771100-0000-4000-8000-000000000010',
 'Astral','Caillerets',2022,'red','Synthetic Bourgogne','Synthetic Morgon');
insert into public.wines(id,household_id,producer,cuvee,vintage,color,area,appellation)
 values('ab771100-0000-4000-8000-000000000032','ab771100-0000-4000-8000-000000000010',
 'Domaine Astral','Cailleretz',2022,'red','Synthetic Bourgogne','Synthetic Morgon');

select is(private.common_library_identity_text('Vosne-Romanée 1C'),
 'vosne romanee premier cru','Normalizes accents and Premier Cru abbreviations');
select is(private.common_library_identity_text('Vosne-Romanée GC'),
 'vosne romanee grand cru','Normalizes Grand Cru abbreviations without conflating classifications');
select isnt(private.common_library_identity_text('Vosne-Romanée GC'),
 private.common_library_identity_text('Vosne-Romanée 1C'),'Grand and Premier Cru stay distinct');
select is(private.common_library_identity_name_score('Les Caillerets 1C','Les Caillerets GC',false),
 0::real,'A high textual similarity cannot override an explicit classification conflict');
select is(private.common_library_region_for_wine('ab771100-0000-4000-8000-000000000010',
 'Synthetic Bourgogne wine region','Synthetic Madiran'),null::uuid,
 'A fuzzy region is not accepted when an independently known appellation contradicts it');
select is(private.common_library_best_product('Astral','Caillerets',2022,'red',null,null,null)->>'status',
 'automatic','A strong producer and cuvée combination resolves automatically');
select is(private.common_library_best_product('Astral','Caillerets',2022,'red',null,null,null)->>'release_id',
 'ab771100-0000-4000-8000-000000000022','An unambiguous exact vintage resolves to its canonical release');
select is(private.common_library_best_product('Maison des Étoiles','Caillerets',2022,'red',null,null,null)->>'producer_id',
 'ab771100-0000-4000-8000-000000000020','Existing curated producer aliases are reused');
select is(private.common_library_best_product('Domaine Astral','Cailleretz',2022,'red',null,null,null)->>'status',
 'automatic','A small spelling variation needs and uses the matching vintage as independent support');
select is(private.common_library_best_product('Domaine Astral','Cailleretz',2021,'red',null,null,null)->>'status',
 'ambiguous','A spelling variation without independent support is not silently selected');
select is((select product_id::text from private.drinking_window_wine_reference_lineage(
 (select w from public.wines w where w.id='ab771100-0000-4000-8000-000000000030'))),
 'ab771100-0000-4000-8000-000000000021','Existing, manual and imported wines use the same read-through lineage');
select is((select wine_reference_id::text from public.wines where id='ab771100-0000-4000-8000-000000000030'),
 null,'Automatic matching does not overwrite the household wine');
select is(private.common_library_best_product('Astral','Caillerets',2021,'red',null,null,null)->>'release_id',
 null,'An absent vintage is never invented');

set local request.jwt.claim.sub='ab771100-0000-4000-8000-000000000001';
set local role authenticated;
select set_config('test.import_matches',public.preview_common_library_import_matches(
 'ab771100-0000-4000-8000-000000000010',
 '[{"record_number":1,"producer":"Domaine Astral","cuvee":"Cailleretz","vintage":2022,"color":"red","format_ml":750,"area":"Synthetic Bourgogne","appellation":"Synthetic Morgon"},
   {"record_number":2,"producer":"Domaine Astral","cuvee":"Cailleretz","vintage":2022,"color":"red","format_ml":1500,"area":"Synthetic Bourgogne","appellation":"Synthetic Morgon"}]'::jsonb)::text,true);
select is(current_setting('test.import_matches')::jsonb#>>'{0,candidate_wine_ids,0}',
 'ab771100-0000-4000-8000-000000000030','Spreadsheet preview reuses the same reliable shared product');
select is(jsonb_array_length(current_setting('test.import_matches')::jsonb#>'{0,candidate_wine_ids}'),2,
 'Two existing cellar wines remain an explicit spreadsheet ambiguity');
select is(jsonb_array_length(current_setting('test.import_matches')::jsonb#>'{1,candidate_wine_ids}'),0,
 'Spreadsheet reconciliation never merges different bottle formats');
select is(public.preview_household_wine_identity_reconciliation(
 array['ab771100-0000-4000-8000-000000000032'::uuid])#>>'{0,candidates,0,match_basis}',
 'multicriteria','The existing household review can display a spelling-variant suggestion');
select is(public.preview_household_wine_identity_reconciliation(
 array['ab771100-0000-4000-8000-000000000032'::uuid])#>>'{0,automatic}',
 'true','A reliable read-through match is not presented as requiring confirmation');
set local request.jwt.claim.sub='ab771100-0000-4000-8000-000000000002';
select throws_ok($test$ select public.preview_common_library_import_matches(
 'ab771100-0000-4000-8000-000000000010',
 '[{"record_number":1,"producer":"Domaine Astral","cuvee":"Cailleretz","vintage":2022,"color":"red","format_ml":750}]'::jsonb) $test$,
 '42501','User is not a member of this household','Spreadsheet matching cannot read another household');
set local request.jwt.claim.sub='ab771100-0000-4000-8000-000000000001';
select set_config('test.profile',(public.import_drinking_window_profile_exchange(
 $json${"format":"cellarmanager.producer_research","schema_version":"1.1.0","dataset_version":"1.0.0",
 "scope":"producer_independent_of_any_household","status":"draft_for_curator_review",
 "import_policy":{"no_direct_production_publication":true,"review_required":true},
 "producer":{"name":"Domaine Astral"},"cuvees":[{"id":"caillerets","name":"Caillerets",
 "region":"Synthetic Bourgogne","appellation":"Synthetic Morgon","color":"red"}],
 "exact_release_calibrations":[],"sources":[{"id":"source","title":"Synthetic reference"}]}$json$::jsonb)->>'id'),true);
select set_config('test.reviewed_mapping',public.get_reviewed_profile_identity_mappings(current_setting('test.profile')::uuid)::text,true);
reset role;
select set_config('test.mapping',private.common_library_effective_profile_mappings(current_setting('test.profile')::uuid)::text,true);
select is(current_setting('test.mapping')::jsonb->>'producer_id','ab771100-0000-4000-8000-000000000020',
 'The imported profile reuses the same canonical producer');
select is(current_setting('test.mapping')::jsonb#>>'{cuvees,caillerets}','ab771100-0000-4000-8000-000000000021',
 'The imported profile uses the same cuvée matching rules');
select is(current_setting('test.mapping')::jsonb->>'automatic_producer','true',
 'The inferred profile mapping is explicitly marked automatic');
select is(current_setting('test.reviewed_mapping')::jsonb->>'producer_id',null,
 'Automatic inference never appears as a reviewed mapping');
select is((select count(*)::integer from private.common_library_profile_identity_decisions
 where exchange_id=current_setting('test.profile')::uuid),0,'Automatic mapping does not manufacture a curator decision');

set local role authenticated;
select public.manage_household_wine_identity('ab771100-0000-4000-8000-000000000030','link',
 'ab771100-0000-4000-8000-000000000025',
 (public.get_household_wine_identity_status('ab771100-0000-4000-8000-000000000030')->>'source_fingerprint'),null);
reset role;
insert into public.wines(id,household_id,producer,cuvee,vintage,color,area,appellation)
 values('ab771100-0000-4000-8000-000000000033','ab771100-0000-4000-8000-000000000010',
 'Astral','Caillerets',2022,'red','Synthetic Bourgogne','Synthetic Morgon');
select is((select product_id::text from private.drinking_window_wine_reference_lineage(
 (select w from public.wines w where w.id='ab771100-0000-4000-8000-000000000033'))),
 'ab771100-0000-4000-8000-000000000024','A confirmed private correction is reused for the same source identity');
insert into public.wines(id,household_id,producer,cuvee,vintage,color,area,appellation,format_ml)
 values('ab771100-0000-4000-8000-000000000034','ab771100-0000-4000-8000-000000000010',
 'Astral','Caillerets',2020,'red','Synthetic Bourgogne','Synthetic Morgon',1500);
select is((select product_id::text from private.drinking_window_wine_reference_lineage(
 (select w from public.wines w where w.id='ab771100-0000-4000-8000-000000000034'))),
 'ab771100-0000-4000-8000-000000000024','A confirmed cuvée mapping can be reused across vintages and formats');
select is((select release_id::text from private.drinking_window_wine_reference_lineage(
 (select w from public.wines w where w.id='ab771100-0000-4000-8000-000000000034'))),
 null,'A different vintage never inherits the confirmed release itself');
set local role authenticated;
select public.manage_household_wine_identity('ab771100-0000-4000-8000-000000000030','remove',null,
 (public.get_household_wine_identity_status('ab771100-0000-4000-8000-000000000030')->>'source_fingerprint'),
 'ab771100-0000-4000-8000-000000000025');
reset role;
select is((select product_id::text from private.drinking_window_wine_reference_lineage(
 (select w from public.wines w where w.id='ab771100-0000-4000-8000-000000000030'))),
 null,'A deliberately removed identity is not silently reinstated');

-- A homonymous producer and cuvée must not be resolved arbitrarily.
update public.wine_reference_producers set canonical_name='Domaine Astral'
 where id='ab771100-0000-4000-8000-000000000023';
insert into public.wines(id,household_id,producer,cuvee,vintage,color,area,appellation)
 values('ab771100-0000-4000-8000-000000000031','ab771100-0000-4000-8000-000000000010',
 'Astral','Caillerets',2021,'red','Synthetic Bourgogne','Synthetic Morgon');
select is(private.common_library_best_product('Astral','Caillerets',2021,'red',null,null,null)->>'status',
 'ambiguous','Close competing identities stay ambiguous');
select is((select product_id::text from private.drinking_window_wine_reference_lineage(
 (select w from public.wines w where w.id='ab771100-0000-4000-8000-000000000031'))),
 null,'No shared cuvée is chosen when candidates are ambiguous');
insert into public.wine_reference_supersessions(predecessor_entity_id,successor_entity_id,entity_type,relationship_type)
 values('ab771100-0000-4000-8000-000000000021','ab771100-0000-4000-8000-000000000024','product','merge');
select is(private.common_library_best_product('Astral','Caillerets',2022,'red',null,null,
 'ab771100-0000-4000-8000-000000000020')->>'status','unmatched',
 'A superseded canonical product is never newly selected');
select ok(not has_function_privilege('authenticated',
 'private.common_library_product_candidates(text,text,integer,text,uuid,uuid,uuid)','execute'),
 'The internal cross-household matcher is not exposed as an unrestricted RPC');

select * from finish();
rollback;
