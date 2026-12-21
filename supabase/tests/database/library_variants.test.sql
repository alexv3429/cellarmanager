begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();

-- The same product can have two colours and several vintages. A different
-- product has an annotated 750 ml edition only. The last one changes colour
-- with the package. All source and recipient permissions are isolated here.
create function pg_temp.ref(i int) returns uuid language sql immutable as $$
  select ('cd250000-0640-4000-8200-'||lpad(i::text,12,'0'))::uuid
$$;
insert into auth.users(id,email) values (pg_temp.ref(1),'variant-owner@example.test');
insert into public.households(id,name) values (pg_temp.ref(10),'Grange');
insert into public.household_members(household_id,user_id,role) values(pg_temp.ref(10),pg_temp.ref(1),'owner');
insert into public.devices(id,household_id,user_id,name) values(pg_temp.ref(11),pg_temp.ref(10),pg_temp.ref(1),'Handset');
insert into public.cellars(id,household_id,name) values(pg_temp.ref(20),pg_temp.ref(10),'Mezzanine');
insert into public.locations(id,household_id,cellar_id,code) values(pg_temp.ref(30),pg_temp.ref(10),pg_temp.ref(20),'H6');

create function pg_temp.sheet() returns jsonb language sql immutable as $$
  select '{
   "format":"cellarmanager.producer_research","schema_version":"1.2.0","dataset_version":"1.1.1",
   "generated_on":"2025-03-19","language":"fr","status":"draft_for_curator_review",
   "scope":"producer_independent_of_any_household",
   "producer":{"id":"motte","name":"Clos de la Motte Haute","aliases":[],"country":"France",
       "region":"Hauts de Lucine","source_ids":["atlas"]},
   "cuvees":[
    {"id":"a","name":"Clairière","appellation":"Côtes du Pré","region":"Hauts de Lucine",
     "color":"other","identity_status":"research_candidate_not_reviewed","source_ids":["atlas"],"aliases":[],"name_history":[],
     "vintage_existence_policy":"never_infer_from_vintage_effect_or_name_history"},
    {"id":"b","name":"Regain","appellation":"Côtes du Pré","region":"Hauts de Lucine",
     "color":"white","traits":{"fortification":"none"},"identity_status":"research_candidate_not_reviewed",
     "source_ids":["atlas"],"aliases":[],"name_history":[],"classification":"Cru communal",
     "vintage_existence_policy":"never_infer_from_vintage_effect_or_name_history"},
    {"id":"c","name":"Avers","appellation":"Côtes du Pré","region":"Hauts de Lucine",
     "color":"other","identity_status":"research_candidate_not_reviewed","source_ids":["atlas"],"aliases":[],"name_history":[],
     "vintage_existence_policy":"never_infer_from_vintage_effect_or_name_history"}],
   "editions":[
    {"cuvee_id":"a","vintage":2017,"status":"not_produced","source_ids":["atlas"]},
    {"cuvee_id":"a","vintage":2018,"format_ml":750,"status":"produced","source_ids":["atlas"],
     "traits":{"color":"white","sparkling":false,"sweetness":"medium-sweet"}},
    {"cuvee_id":"a","vintage":2021,"format_ml":750,"status":"produced","source_ids":["atlas"],
     "traits":{"color":"white","sparkling":true,"sweetness":"sweet"}},
    {"cuvee_id":"a","vintage":2021,"format_ml":750,"status":"produced","source_ids":["atlas"],
     "traits":{"color":"red","sparkling":false,"sweetness":"dry"}},
    {"cuvee_id":"a","format_ml":750,"status":"non_vintage","source_ids":["atlas"],
     "traits":{"color":"orange","fortification":"muted"}},
    {"cuvee_id":"b","vintage":2019,"format_ml":750,"status":"produced","source_ids":["atlas"],
     "name":"Regain Réserve","classification":"Premier Cru","traits":{"color":"white","sparkling":true,"sweetness":"liquoreux"}},
    {"cuvee_id":"c","vintage":2022,"format_ml":375,"status":"produced","source_ids":["atlas"],
     "traits":{"color":"rose","sweetness":"off-dry","sparkling":true}},
    {"cuvee_id":"c","vintage":2022,"format_ml":1500,"status":"produced","source_ids":["atlas"],
     "traits":{"color":"red","sweetness":"dry","sparkling":false}}],
   "vintage_effects":[],"exact_release_calibrations":[],"external_drinking_observations":[
    {"cuvee_id":"a","vintage":2018,"format_ml":750,"source_id":"atlas","source_url":"https://example.invalid/motte",
     "original_claim_type":"explicit_optimum","best_start_year":2025,"best_end_year":2033},
    {"cuvee_id":"b","vintage":2019,"format_ml":750,"source_id":"atlas","source_url":"https://example.invalid/motte",
     "original_claim_type":"explicit_optimum","best_start_year":2027,"best_end_year":2032}],
   "sources":[
    {"id":"atlas","title":"Fiches techniques des Hauts","url":"https://example.invalid/motte","type":"producer","checked_on":"2025-03-18",
     "reuse":{"status":"rights_not_reviewed","store_raw_content":false,"pointer_candidate_only":true,
       "normalized_claim_publication":"requires_curator_and_rights_review"}}],
   "import_policy":{"canonical_source_of_truth":"cellarmanager_postgresql","review_required":true,
     "no_direct_household_inventory_write":true,"no_direct_production_publication":true,
     "release_existence":"never_generate_releases_by_cartesian_product_of_cuvees_and_vintages",
     "unknown_dates":"omit_dates_entirely_rather_than_synthesize_when_uncorroborated"}
 }'::jsonb
$$;
do $$begin
  perform private.allow_library_document(pg_temp.sheet(),pg_temp.ref(10),array['identity','window','traits'],
    '{"atlas":"https://example.invalid/motte"}','Synthetic recipient and catalogue for size and colour tests only');
end$$;
create function pg_temp.items(q text,y int default null) returns setof jsonb language sql stable as $$
  select jsonb_array_elements(public.search_library_directory(pg_temp.ref(10),q,y)->'items')
$$;
-- Resolve the product/version pair only. A second pair would be an error,
-- and neither the test nor the old client selects an arbitrary first row.
create function pg_temp.product(q text) returns jsonb language sql stable as $$
  select (select distinct jsonb_build_object('product_id',j->'product_id','version',j->'version') from pg_temp.items(q) j)
$$;
create function pg_temp.add(n int, label text, year_no int, shade text, ml int, q text default null)
returns text language sql as $$
  select operation_status from public.apply_contextual_inventory_add(
    pg_temp.ref(n+100),pg_temp.ref(10),pg_temp.ref(11),pg_temp.ref(n),
    'Clos de la Motte Haute',label,year_no,shade,'Côtes du Pré','Hauts de Lucine',
    ml,pg_temp.ref(30),1,'2026-03-12T13:40:00Z',case when q is null then '{"deferred":true}' else pg_temp.product(q) end)
$$;
create function pg_temp.link(n int) returns jsonb language sql stable as $$
  select public.get_library_link(pg_temp.ref(n))
$$;
create function pg_temp.pick(n int, yr int, shade text, ml int, condition text default 'produced', q text default 'clairiere')
returns jsonb language sql as $$
  select public.set_library_link(pg_temp.ref(n),(p->>'product_id')::uuid,p->>'version','link',
    pg_temp.link(n)->>'token',condition='non_vintage',
    jsonb_build_object('vintage',yr,'color',shade,'format_ml',ml,'status',condition))
  from pg_temp.product(q) p
$$;
create function pg_temp.detach(n int) returns jsonb language sql as $$
  select public.set_library_link(pg_temp.ref(n),null,null,'detach',pg_temp.link(n)->>'token')
$$;
create function pg_temp.window_for(n int) returns jsonb language sql stable as $$
  select public.get_wine_maturity(pg_temp.ref(n))->'effective_maturity'
$$;

set local role authenticated;
set local request.jwt.claim.sub='cd250000-0640-4000-8200-000000000001';
select is(public.deposit_library_document(pg_temp.ref(10),'motte.json',pg_temp.sheet())->>'status',
  'shared','Synthetic producer admitted with verified sources');
select is((select array_agg(item->>'color' order by item->>'color') from pg_temp.items('clairiere',2021) item),
  array['red','white'],'Search returns both variants of the same year');
select is((select count(*) from pg_temp.items('regain',2019)),1::bigint,'One edition despite a separate window');
select ok((select j @> '{"format_ml":750,"cuvee":"Regain Réserve","classification":"Premier Cru",
    "traits":{"color":"white","sparkling":true,"sweetness":"liquoreux","fortification":"none"}}'
  and j->'base' @> '{"cuvee":"Regain","classification":"Cru communal","traits":{"color":"white","fortification":"none"}}'
  and not j#>'{base,traits}' ?| array['sparkling','sweetness'] from pg_temp.items('regain',2019) j),
  'The search response separates stable information from size-specific name, classification and traits');

select is(pg_temp.add(41,'Une étiquette',2021,'other',750),'ACCEPTED','Unknown colour entered privately');
select is(pg_temp.add(42,'Une autre étiquette',null,'white',750),'ACCEPTED','Unknown year entered privately');
select is(pg_temp.add(43,'Étiquette blanche',2021,'white',750),'ACCEPTED','Known white label entered privately');
select is(pg_temp.add(44,'Étiquette ancienne',2021,'other',750),'ACCEPTED','Legacy selection fixture');
select is(pg_temp.add(45,'Étiquette sans année',null,'other',750),'ACCEPTED','No assumed vintage or colour');
create temporary table first_stock as select * from public.holdings where household_id=pg_temp.ref(10);

select is(pg_temp.pick(41,2021,'white',750)->>'status','linked','Explicit white selection accepted');
select ok(pg_temp.link(41) @> '{"product":{"vintage":2021,"color":"white","format_ml":750},
  "traits":{"color":"white","sparkling":true,"sweetness":"sweet"}}','Fresh read retains the chosen white');
select is(public.library_session(pg_temp.ref(10))#>array['wines',pg_temp.ref(41)::text,'traits'],
  pg_temp.link(41)->'traits','The session projection and direct read agree');
select is(pg_temp.detach(41)->>'status','deferred','Detach the white');
select ok(not pg_temp.link(41)->'traits' ?| array['color','sparkling','sweetness'],'No borrowed traits after detachment');
select is(pg_temp.pick(41,2021,'red',750)->>'status','linked','Explicit red selection accepted on the same label');
select ok(pg_temp.link(41) @> '{"product":{"vintage":2021,"color":"red"},"traits":{"sparkling":false,"sweetness":"dry"}}',
  'The second decision supersedes the first independently of sort order');

select is(pg_temp.pick(42,2021,'white',750)#>>'{product,vintage}','2021','Choose a year for an undated label');
select ok(pg_temp.link(42)->'traits' @> '{"vintage":2021,"sparkling":true,"sweetness":"sweet"}',
  '2021 is preserved on a separate read');
select is(pg_temp.detach(42)#>>'{product,vintage}',null,'Removing the link removes the documentary vintage');
select is(pg_temp.pick(42,2018,'white',750)->>'status','linked','Relink the label to the earlier white');
select ok(pg_temp.link(42) @> '{"product":{"vintage":2018},"traits":{"vintage":2018,"sparkling":false,"sweetness":"medium-sweet"}}',
  'Earlier wine retains its own sweetness and year on re-read');
select ok(pg_temp.window_for(42) @> '{"effective_source":"editorial_estimate","best_start_year":2025,"best_end_year":2033}',
  'The explicit year selects the matching optimum despite the missing private year');
select is((select vintage from public.wines where id=pg_temp.ref(42)),null,'No change to the original private vintage');
select is((select color from public.wines where id=pg_temp.ref(41)),'other','No change to the original private colour');
select throws_ok($$ select pg_temp.pick(43,2021,'red',750) $$,'22023',null,'A known white cannot be linked to the red');
select throws_ok($$ select pg_temp.pick(43,2018,'white',750) $$,'22023',null,'The private year cannot be overwritten');
select throws_ok($$ select pg_temp.pick(43,2021,'white',375) $$,'22023',null,'A different volume cannot be selected');
select throws_ok($$ select pg_temp.pick(45,2017,null,null,'not_produced') $$,'22023',null,'A non-production is never selectable');
select throws_ok($$ select pg_temp.pick(45,2021,'rose',750) $$,'22023',null,'An invented colour is unavailable');
select throws_ok($$ select pg_temp.pick(45,2021,'red',null) $$,'22023',null,'The caller cannot erase a documented size');
select is(pg_temp.link(43)->>'status','deferred','All failed attempts leave the private label untouched');
select is(pg_temp.link(45)#>>'{traits,non_vintage}',null,'Unknown year is not a non-vintage declaration');
select is(pg_temp.pick(45,null,'orange',750,'non_vintage')->>'status','linked','Explicit NV edition selected');
select ok(pg_temp.link(45)->'traits' @> '{"non_vintage":true,"color":"orange","fortification":"muted"}',
  'An explicitly non-vintage selection survives re-reading');
select is(pg_temp.detach(45)->>'status','deferred','The NV choice can be reversed');
select is(pg_temp.link(45)#>>'{traits,non_vintage}',null,'Re-reading the detached label restores uncertainty');

select is((select public.set_library_link(pg_temp.ref(44),(p->>'product_id')::uuid,p->>'version',
  'link',pg_temp.link(44)->>'token',false)->>'status' from pg_temp.product('clairiere') p),
  'linked','A client without a variant may still link the product');
select ok(pg_temp.link(44)#>>'{product,color}' is null and not pg_temp.link(44)->'traits' ?| array['color','sweetness','sparkling'],
  'A product-only decision cannot choose the first of two variants');
select is(pg_temp.detach(42)->>'status','deferred','Remove the chosen vintage before using an older client');
select is((select public.set_library_link(pg_temp.ref(42),(p->>'product_id')::uuid,p->>'version',
  'link',pg_temp.link(42)->>'token',false)->>'status' from pg_temp.product('clairiere') p),
  'linked','Product-only link on a label of known colour but unknown vintage');
select ok(pg_temp.link(42)#>>'{product,vintage}' is null and pg_temp.link(42)#>>'{traits,color}'='white'
    and not pg_temp.link(42)->'traits' ?| array['vintage','non_vintage','sparkling','sweetness']
    and pg_temp.window_for(42)->>'best_start_year' is null,
  'No implicit year, NV declaration or old optimum after a product-only decision');
select is((select count(*) from public.inventory_operations where household_id=pg_temp.ref(10)),5::bigint,
  'Linking, detaching and re-linking generated no stock event');
select results_eq($$ select * from public.holdings where household_id=pg_temp.ref(10) order by id $$,
  $$ select * from first_stock order by id $$,'All physical positions remain byte-for-byte identical');

select is(pg_temp.add(51,'Regain Réserve',2019,'white',750,'regain'),'ACCEPTED','Accept the documented size');
select is(pg_temp.add(52,'Regain',2019,'white',1500,'regain'),'ACCEPTED','Accept an independently entered magnum');
select ok(pg_temp.link(51) @> '{"status":"linked","product":{"cuvee":"Regain Réserve","format_ml":750,"classification":"Premier Cru"},
   "traits":{"color":"white","sweetness":"liquoreux","sparkling":true,"fortification":"none"}}',
  'The 750 ml edition has its own attributes');
select ok(pg_temp.link(52) @> '{"status":"linked","product":{"cuvee":"Regain","format_ml":1500,
   "classification":"Cru communal","status":"unknown"},"traits":{"color":"white","fortification":"none"}}'
   and not pg_temp.link(52)->'traits' ?| array['sparkling','sweetness'],
  'The magnum keeps stable attributes, without inheriting the edition title, classification or traits');
select ok(pg_temp.window_for(51) @> '{"effective_source":"editorial_estimate","best_start_year":2027,"best_end_year":2032}',
  'Only the documented bottle receives its optimum');
select is(pg_temp.window_for(52)->>'best_start_year',null,'The magnum receives no unsupported window');
select is((select format_ml from public.wines where id=pg_temp.ref(52)),1500,'The selected physical size is retained');
select is(pg_temp.detach(52)->>'status','deferred','Detach the magnum');
select throws_ok($$select pg_temp.pick(52,2019,'white',750,'produced','regain')$$,'22023',null,
  'An explicit incompatible edition cannot be attached to the magnum');
select ok(pg_temp.link(52)->>'status'='deferred' and pg_temp.link(52)#>>'{traits,fortification}' is null,
  'A failed replacement leaves the detached magnum without borrowed cuvée traits');
select is(pg_temp.link(51)#>>'{traits,sweetness}','liquoreux','The 750 ml edition remains available after the size change');

select is(pg_temp.add(53,'Avers',2022,'rose',375,'avers'),'ACCEPTED','Accept the sparkling rosé half bottle');
select is(pg_temp.add(54,'Avers',2022,'red',1500,'avers'),'ACCEPTED','Accept the still red magnum');
select ok(pg_temp.link(53) @> '{"product":{"format_ml":375,"color":"rose"},"traits":{"sweetness":"off-dry","sparkling":true}}',
 'The half bottle retains only its rosé profile');
select ok(pg_temp.link(54) @> '{"product":{"format_ml":1500,"color":"red"},"traits":{"sweetness":"dry","sparkling":false}}',
 'The magnum retains only its red profile');
select ok((select sum(quantity)=9 and count(distinct wine_id)=9 from public.holdings
   where household_id=pg_temp.ref(10) and location_id=pg_temp.ref(30)),
  'Nine intentional additions, no inferred movement or merge');
select * from finish();
rollback;
