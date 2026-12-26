begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions, pg_catalog;
select no_plan();
\ir ../fixtures/synthetic_model_support.inc

-- Set the clock inside this rollback-only test. No production RPC accepts
-- an as-of date, a test setting, or a request to change the decision clock.
create or replace function private.library_advice_day() returns date
language sql stable set search_path = '' as $$ select date '2028-10-15' $$;
create function pg_temp.ref(n int) returns uuid language sql immutable as $$
  select ('ab793000-9a21-4000-8100-'||lpad(n::text,12,'0'))::uuid
$$;
do $$
begin
  perform public.install_pairing_knowledge();
  perform public.install_expanded_pairing_knowledge();
  perform public.install_refined_pairing_knowledge();
end;
$$;
insert into auth.users(id,email) values
  (pg_temp.ref(1),'cobalt-owner@example.test'),(pg_temp.ref(2),'cobalt-reader@example.test');
insert into public.households(id,name) values (pg_temp.ref(10),'Cobalt');
insert into public.household_members(household_id,user_id,role) values
  (pg_temp.ref(10),pg_temp.ref(1),'owner'),(pg_temp.ref(10),pg_temp.ref(2),'member');
insert into public.cellars(id,household_id,name) values
  (pg_temp.ref(20),pg_temp.ref(10),'Village'), (pg_temp.ref(21),pg_temp.ref(10),'Colline');
insert into public.locations(id,household_id,cellar_id,code,storage_purpose) values
  (pg_temp.ref(30),pg_temp.ref(10),pg_temp.ref(20),'S4','service'),
  (pg_temp.ref(31),pg_temp.ref(10),pg_temp.ref(21),'H7','aging');

insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml,area,appellation)
select pg_temp.ref(w.n),pg_temp.ref(10),'Ferme du Genévrier','Vent salin',w.y,w.color,w.ml,'Estuaire du Levant','Baie des Vents'
from (values (101,2021,'white',750),(102,2021,'white',1500),(103,2021,'white',375),
             (104,2021,'red',750),(105,2018,'white',750)) w(n,y,color,ml);
insert into public.holdings(household_id,wine_id,location_id,quantity)
select pg_temp.ref(10),pg_temp.ref(n),pg_temp.ref(30),1 from generate_series(101,105) n;
insert into public.holdings(household_id,wine_id,location_id,quantity)
values(pg_temp.ref(10),pg_temp.ref(101),pg_temp.ref(31),2);
create temporary table initial_stock as select * from public.holdings where household_id=pg_temp.ref(10);

insert into public.wine_enrichment_projections(
  household_id,wine_id,knowledge_version_id,projection_type,context_key,
  method,specificity,confidence,input_fingerprint,recommendation)
select household_id,id,private.enrichment_seed_uuid('knowledge:pairing-v6'),
  'pairing','wine-profile','curated-inference','region',0.8,private.wine_enrichment_input_fingerprint(w),
  jsonb_build_object('wine_color',color,'traits',jsonb_build_object(
    'body',2,'acidity',4,'tannin',2,'sweetness',0,'alcohol',3,'freshness',4,'savory',4,'concentration',2))
from public.wines w where household_id=pg_temp.ref(10);
-- Synthetic profile has independent reviewed place provenance.
insert into private.pairing_profile_sources(projection_id,source_kind,source_signature)
 select p.id,'place',private.pairing_place_signature((select w from public.wines w where w.id=p.wine_id)) from public.wine_enrichment_projections p where p.household_id=pg_temp.ref(10) and p.projection_type='pairing' and p.context_key='wine-profile'
 on conflict(projection_id) do nothing;
insert into public.wine_enrichment_projections(
  household_id,wine_id,knowledge_version_id,projection_type,context_key,
  method,specificity,confidence,input_fingerprint,recommendation)
select household_id,id,private.enrichment_seed_uuid('knowledge:pairing-v6'),
  'maturity','','curated-inference','region',0.8,private.maturity_enrichment_input_fingerprint(w),
  jsonb_build_object('state','hold','as_of_year',extract(year from private.library_advice_day()),
    'state_label','Hold','headline','Hold','message','Wait before a first trial',
    'schema_version',1,'reasons','[]'::jsonb,'warnings','[]'::jsonb,'urgency','later','urgency_score',0,
    'first_trial_year',2029,'best_start_year',2031,
    'best_end_year',2035,'drink_by_year',2040,'confidence_label','high')
from public.wines w where household_id=pg_temp.ref(10);

-- Leave contributions empty: the coverage inventory must read the persisted
-- relationship itself, rather than a derived list of explanation layers.
insert into public.wine_enrichment_projection_profiles(projection_id,knowledge_version_id,profile_id,contribution_order)
select p.id,p.knowledge_version_id,e.id,1
from public.wine_enrichment_projections p
join public.enrichment_profiles e on e.knowledge_version_id=p.knowledge_version_id
where p.wine_id=pg_temp.ref(101) and p.projection_type='maturity'
  and e.review_status='reviewed' and e.profile_type='vintage'
order by e.id limit 1;
update public.enrichment_demands set demand_status='complete',last_completed_at=now()
where wine_id=pg_temp.ref(101) and capability='maturity';

-- These source permissions belong only to the fixture. The document remains
-- an unreviewed draft. The call as postgres emulates a verified external grant.
create function pg_temp.document(s text, ml int, trial int, start_y int, end_y int)
returns jsonb language sql as $$
  select jsonb_build_object(
    'format','cellarmanager.producer_research','schema_version','1.2.0',
    'dataset_version','1.0.0','generated_on','2026-12-01','language','fr',
    'status','draft_for_curator_review','scope','producer_independent_of_any_household',
    'producer','{"id":"juniper","name":"Ferme du Genévrier","aliases":[],"country":"France",
      "region":"Estuaire du Levant","source_ids":["catalog"]}'::jsonb,
    'cuvees','[{"id":"brise","name":"Vent salin","aliases":[],"appellation":"Baie des Vents",
      "region":"Estuaire du Levant","color":"white","identity_status":"research_candidate_not_reviewed",
      "name_history":[],"source_ids":["catalog"],
      "vintage_existence_policy":"never_infer_from_vintage_effect_or_name_history"}]'::jsonb,
    'vintage_effects','[]'::jsonb,
    'exact_release_calibrations',case when trial is null then '[]'::jsonb else jsonb_build_array(
      jsonb_build_object('cuvee_id','brise','vintage',2021,'format_ml',ml,
        'release_existence','{"status":"confirmed_by_named_vintage_source","source_ids":["catalog"],
        "source_urls":["https://example.invalid/juniper/catalog"]}'::jsonb,
        'proposal',jsonb_build_object('first_trial_year',trial,'best_start_year',start_y,'best_end_year',end_y,
          'date_origin','curator_model_estimate_not_source_fact','confidence','medium',
          'rationale','Comparaison synthétique limitée à la bouteille indiquée.',
          'supporting_source_ids',jsonb_build_array(s),
          'supporting_source_urls',jsonb_build_array('https://example.invalid/juniper/'||s),
          'review_status','candidate_not_approved',
          'milestone_support','{"first_trial_year":"Ouverture","best_start_year":"Équilibre","best_end_year":"Maintien"}'::jsonb))) end,
    'sources', (select jsonb_agg(jsonb_build_object(
      'id',i,'url','https://example.invalid/juniper/'||i,'title','Test '||i,'type','producer',
      'checked_on','2026-11-30','reuse','{"status":"rights_not_reviewed","store_raw_content":false,
       "pointer_candidate_only":true,"normalized_claim_publication":"requires_curator_and_rights_review"}'::jsonb))
      from unnest(array['catalog',s]) i),
    'import_policy','{"canonical_source_of_truth":"cellarmanager_postgresql","review_required":true,
       "no_direct_household_inventory_write":true,"no_direct_production_publication":true,
       "release_existence":"never_generate_releases_by_cartesian_product_of_cuvees_and_vintages",
       "unknown_dates":"omit_dates_entirely_rather_than_synthesize_when_uncorroborated"}'::jsonb)
$$;
create function pg_temp.admit(d jsonb, kinds text[] default '{identity,window}')
returns uuid language sql as $$
  select private.allow_library_document(d,pg_temp.ref(10),kinds,
    (select jsonb_object_agg(s->>'id',s->>'url') from jsonb_array_elements(d->'sources') s),
    'Isolated test only. Source pointers and intended circle verified independently.')
$$;
create function pg_temp.deposit(d jsonb) returns jsonb language sql as $$
  select public.deposit_library_document(pg_temp.ref(10),'juniper.json',d)
$$;
create function pg_temp.menu(colors text[] default null) returns jsonb language sql as $$
  select public.get_dinner_pairing_suggestions(pg_temp.ref(10),'mushroom-risotto',null,colors,null,
    array[pg_temp.ref(20)],20)
$$;
create function pg_temp.item(n int) returns jsonb language sql as $$
  select public.get_wine_maturity(pg_temp.ref(n))->'effective_maturity'
$$;
create function pg_temp.compare_five(n int) returns jsonb language plpgsql as $$
declare list_item jsonb; detail jsonb; tracking jsonb; dinner jsonb; placement jsonb; d jsonb;
begin
  -- Inventory and tracking both use the same paged RPC in the app. Query
  -- twice with different page sizes, then compare the independently read data.
  select value into list_item from jsonb_array_elements(
     public.get_household_maturity_overview_page(pg_temp.ref(10),null,40)->'items') where value->>'wine_id'=pg_temp.ref(n)::text;
  select value into tracking from jsonb_array_elements(
     public.get_household_maturity_overview_page(pg_temp.ref(10),null,20)->'items') where value->>'wine_id'=pg_temp.ref(n)::text;
  d:=public.get_wine_maturity(pg_temp.ref(n));
  detail:=d->'effective_maturity';
  placement:=d#>'{effective_storage,decision}';
  select value into dinner from jsonb_array_elements(pg_temp.menu()->'suggestions') where value->>'wine_id'=pg_temp.ref(n)::text;
  return jsonb_build_object(
    'list',list_item->'decision_version','detail',detail->'decision_version',
    'tracking',tracking->'decision_version','score',dinner->'maturity_version','storage',placement->'decision_version',
    'state',detail->'state','storage_state',placement->'state','score_state',dinner->'maturity_state',
    'first',detail->'first_trial_year','start',detail->'best_start_year','end',detail->'best_end_year',
    'source',detail->'effective_source','as_of',detail->'as_of_date',
    'direct_equality',list_item=tracking and detail=tracking and detail=dinner->'maturity'
      and detail @> placement and dinner->>'maturity_version'=detail->>'decision_version');
end;
$$;

-- A relink invalidates the old model until a worker produces a new profile.
-- Independent admitted windows remain shared across the available consumers.
create function pg_temp.no_stale_score(n int) returns boolean language sql as $$
  select coalesce(j->>'list'=j->>'detail' and j->>'tracking'=j->>'detail'
    and (j->>'storage' is null or j->>'storage'=j->>'detail')
    and j->'score'='null'::jsonb,false)
  from (select pg_temp.compare_five(n) j) q
$$;

do $$begin perform pg_temp.authorize_synthetic_model_support(pg_temp.ref(10)); end$$;
set local request.jwt.claim.sub='ab793000-9a21-4000-8100-000000000001';
set local role authenticated;
select ok(pg_temp.item(101) @> '{"profile_layers":[],"profile_inventory":{"vintage":"known","producer":"absent","cuvee":"absent"}}',
  'Direct membership evidence distinguishes a known vintage and two absent profiles with an empty summary');
select ok(pg_temp.item(104) @> '{"profile_layers":[],"profile_inventory":{"vintage":"unknown","producer":"unknown","cuvee":"unknown"}}',
  'A summary without linked inputs does not establish an absence');
select ok(pg_temp.compare_five(101) @> '{"direct_equality":true,"state":"hold","source":"model_estimate",
  "first":2029,"start":2031,"end":2035,"storage_state":"hold","score_state":"hold","as_of":"2028-10-15"}',
  'Before admission the model is shared by the five actual consumers');
do $$begin perform pg_temp.deposit(pg_temp.document('amber',750,2026,2027,2031)); end$$;
select is(pg_temp.item(101)->>'state','hold','Private archive alone cannot change guidance');
reset role;
do $$begin perform pg_temp.admit(pg_temp.document('amber',750,2026,2027,2031)); end$$;
set local role authenticated;
select ok(pg_temp.compare_five(101) @> '{"direct_equality":true,"state":"ready","source":"editorial_estimate",
  "first":2026,"start":2027,"end":2031,"storage_state":"ready","score_state":"ready","as_of":"2028-10-15"}',
  'The admitted estimate reaches inventory, detail, tracking, dinner score and placement');
select is(pg_temp.item(101)#>>'{window_opinions,0,sources,0,id}','amber','The original pointer is retained');
select ok(pg_temp.item(101) @> '{"profile_layers":[],"profile_inventory":{"vintage":"known","producer":"known","cuvee":"known"}}',
  'The admitted producer, cuvée and edition are present before any model refresh');
select is(pg_temp.item(102)->>'state','hold','No implicit propagation to another format');
select is(pg_temp.item(104)->>'state','hold','No propagation to a different colour');
select is(pg_temp.item(105)->>'state','hold','No propagation to a different vintage');
do $$begin
  perform set_config('test.first',pg_temp.item(101)::text,true);
  perform set_config('test.snapshot',public.get_household_maturity_overview_page(pg_temp.ref(10))->>'snapshot_version',true);
  perform set_config('test.guidance',(public.get_wine_personal_guidance(pg_temp.ref(101))#>'{serving,model}')::text,true);
  perform pg_temp.deposit(pg_temp.document('breeze',1500,2030,2033,2040));
end$$;
reset role;
do $$begin perform pg_temp.admit(pg_temp.document('breeze',1500,2030,2033,2040)); end$$;
set local role authenticated;
select is(pg_temp.item(101)->>'decision_version',current_setting('test.first')::jsonb->>'decision_version',
  'A new magnum does not churn the bottle decision');
select is(pg_temp.item(101)->>'other_formats','true','Other bottle sizes are called out without transferring dates');
select isnt(public.get_household_maturity_overview_page(pg_temp.ref(10))->>'snapshot_version',current_setting('test.snapshot'),
  'A mixed set of pages can be detected after admission');
select ok(pg_temp.compare_five(102) @> '{"direct_equality":true,"state":"hold","first":2030,"end":2040}',
  'The magnum has its own five-way decision');
select is(public.get_wine_personal_guidance(pg_temp.ref(101))#>'{serving,model}',current_setting('test.guidance')::jsonb,
  'Unrelated documents cannot replace a serving source');

do $$begin
  perform set_config('test.magnum',pg_temp.item(102)::text,true);
  perform pg_temp.deposit(pg_temp.document('cloud',750,2030,2031,2035));
end$$;
reset role;
do $$begin perform pg_temp.admit(pg_temp.document('cloud',750,2030,2031,2035)); end$$;
set local role authenticated;
select ok(pg_temp.item(101) @> '{"window_conflict":true,"first_trial_year":null,"best_start_year":null,
  "best_end_year":null,"state":null,"effective_storage":null,"effective_source":"unavailable"}',
  'Equal-authority disagreement clears dates, assured readiness and placement');
select is(jsonb_array_length(pg_temp.item(101)->'window_opinions'),2,'Both provenance records remain visible');
select is((select value->>'maturity_state' from jsonb_array_elements(pg_temp.menu()->'suggestions')
  where value->>'wine_id'=pg_temp.ref(101)::text),null,'No readiness advantage in the kitchen');
select is(pg_temp.item(102)->>'decision_version',current_setting('test.magnum')::jsonb->>'decision_version',
  'The conflict is limited to the exact bottle');

reset role;
insert into public.wine_maturity_overrides(
  household_id,wine_id,first_trial_year,best_start_year,best_end_year,drink_by_year,created_by)
values(pg_temp.ref(10),pg_temp.ref(101),2022,2028,2030,2033,pg_temp.ref(1));
select private.bind_wine_override(w,'maturity') from public.wines w where w.id=pg_temp.ref(101);
set local role authenticated;
select ok(pg_temp.item(101) @> '{"state":"ready","effective_source":"manual"}',
  'An applicable manual override still wins');
reset role;
delete from public.wine_maturity_overrides where wine_id=pg_temp.ref(101);
do $$begin
  perform private.withdraw_library_claim(
    (select claim_id from private.library_admitted_claims(pg_temp.ref(10))
      where kind='window' and sources#>>'{0,id}'='cloud'),
    'Confirmed correction for the single 750 ml review in this fixture.');
end$$;
set local role authenticated;
do $$begin perform pg_temp.deposit(pg_temp.document('cloud',750,2030,2031,2035)); end$$;
select is(pg_temp.item(101)->>'decision_version',current_setting('test.first')::jsonb->>'decision_version',
  'A targeted withdrawal restores the prior decision even after replay');
select ok(pg_temp.compare_five(101) @> '{"direct_equality":true,"state":"ready","first":2026,"start":2027,"end":2031}',
  'Withdrawal is reflected by all five consumers');
select is(pg_temp.item(102)->>'decision_version',current_setting('test.magnum')::jsonb->>'decision_version',
  'The independent magnum is untouched');
reset role;

create function pg_temp.reading(optimum boolean)
returns jsonb language sql as $$
  with inputs as (
    select jsonb_build_object('cuvee_id','brise','vintage',2021,'format_ml',375,
      'source_id','lagoon','source_url','https://example.invalid/juniper/lagoon') base
  )
  select pg_temp.document('lagoon',375,null,null,null) || jsonb_build_object(
    'external_drinking_observations',case when optimum then
      jsonb_build_array(base || '{"original_claim_type":"explicit_optimum","best_start_year":2027,"best_end_year":2033}')
    else jsonb_build_array(
      base || '{"original_claim_type":"drinking_range","start_year":2026,"end_year":2032}',
      base || '{"original_claim_type":"duration","note":"Around five years after bottling."}',
      base || '{"original_claim_type":"open_end","end_year":2035}') end)
  from inputs
$$;
do $$begin perform pg_temp.admit(pg_temp.reading(false)); perform pg_temp.admit(pg_temp.reading(true)); end$$;
set local role authenticated;
do $$begin perform pg_temp.deposit(pg_temp.reading(false)); end$$;
select ok(pg_temp.item(103) @> '{"effective_source":"model_estimate","state":"hold"}'
  and not (pg_temp.item(103) ? 'window_opinions'),
  'A duration, a drinking range and an open bound do not create an optimum or a deadline');
do $$begin perform pg_temp.deposit(pg_temp.reading(true)); end$$;
select ok(pg_temp.compare_five(103) @> '{"direct_equality":true,"first":null,"start":2027,"end":2033,
  "state":"ready","source":"editorial_estimate"}' and pg_temp.item(103)->>'drink_by_year' is null,
  'An explicit optimum applies without fabricating a first trial year or deadline');
reset role;
create or replace function private.library_advice_day() returns date
language sql stable set search_path = '' as $$ select date '2026-12-20' $$;
set local role authenticated;
select ok(pg_temp.item(103) @> '{"state":null,"optimum_only":true,"first_trial_year":null,
  "best_start_year":2027,"best_end_year":2033,"effective_storage":null}',
  'Before an explicit optimum, unknown first trial does not justify hold or movement');
reset role;
create or replace function private.library_advice_day() returns date
language sql stable set search_path = '' as $$ select date '2028-10-15' $$;

set local role authenticated;
do $$begin perform public.set_member_maturity_calibration(2); end$$;
select ok(pg_temp.compare_five(101) @> '{"direct_equality":true,"first":2028,"start":2029,"end":2033}'
  and pg_temp.item(101)#>>'{window_opinions,0,first_trial_year}'='2026',
  'An existing personal preference offsets dates without rewriting the original statement');
set local request.jwt.claim.sub='ab793000-9a21-4000-8100-000000000002';
select is(pg_temp.item(101)->>'decision_version',current_setting('test.first')::jsonb->>'decision_version',
  'An ordinary member of the same household sees the unadjusted common guidance');
set local request.jwt.claim.sub='ab793000-9a21-4000-8100-000000000001';
do $$begin perform public.clear_member_maturity_calibration(); end$$;
select is(pg_temp.item(101)->>'decision_version',current_setting('test.first')::jsonb->>'decision_version',
  'Removing the personal preference restores the initial decision');
reset role;

create function pg_temp.characteristics()
returns jsonb language sql as $$
  select pg_temp.document('harvest',375,null,null,null) || '{
    "editions":[
      {"cuvee_id":"brise","vintage":2021,"format_ml":375,"status":"produced","source_ids":["harvest"],
        "traits":{"color":"white","sparkling":true,"sweetness":"sweet","fortification":"muted"}},
      {"cuvee_id":"brise","vintage":2021,"format_ml":1500,"status":"produced","source_ids":["harvest"],
        "traits":{"sweetness":"off-dry","sparkling":false,"fortification":null}}
    ],
    "structure_profiles":[{
      "cuvee_id":"brise","scope":"cuvee_style_not_vintage_specific","color":"white",
      "traits_0_to_5":{"body":4,"acidity":4,"tannin":2,"sweetness":0,"alcohol":3,"freshness":4,"savoury":4,"concentration":2},
      "aroma_families":[],"source_ids":["harvest"],"values_are":"editorial estimates","confidence":"medium"
    }]}'::jsonb
$$;
do $$begin
  perform set_config('test.harvest',pg_temp.admit(pg_temp.characteristics(),'{identity,traits,fact}')::text,true);
end$$;
set local role authenticated;
do $$begin perform pg_temp.deposit(pg_temp.characteristics()); end$$;
select ok(public.get_wine_personal_guidance(pg_temp.ref(103))#>'{serving,characteristics}' @>
  '{"color":"white","sparkling":true,"sweetness":"sweet","fortification":"muted",
    "sources":{"sweetness":{"sources":[{"id":"harvest"}]}}}',
  'Colour, sweetness, bubbles and mutage coexist with a source and sweet remains sweet');
select ok(public.get_wine_personal_guidance(pg_temp.ref(103))#>'{serving,model}' @>
  '{"temperature_min_c":6,"temperature_max_c":9}',
  'Documented bubbles change the actual serving advice for this size only');
select ok((public.get_wine_personal_guidance(pg_temp.ref(102))#>'{serving,characteristics}') @>
  '{"sweetness":"off-dry","sparkling":false}'
  and public.get_wine_personal_guidance(pg_temp.ref(102))#>>'{serving,characteristics,fortification}' is null,
  'Off-dry, explicitly still and unknown fortification are independent of another size');
select ok((public.get_wine_personal_guidance(pg_temp.ref(101))#>'{serving,model}') @>
  '{"temperature_min_c":10,"temperature_max_c":13}',
  'An applicable sourced structure changes the serving model for the same cuvée');
select ok(exists(select from jsonb_array_elements(pg_temp.menu()->'suggestions') s
    where s->>'wine_id'=pg_temp.ref(101)::text and s#>>'{library_structure,origin}'='document')
  and not exists(select from jsonb_array_elements(pg_temp.menu()->'suggestions') s
    where s->>'wine_id'=pg_temp.ref(103)::text),
  'The dish scorer uses the structure and excludes a now incompatible sweet bottle');
select is(pg_temp.item(101)->>'decision_version',current_setting('test.first')::jsonb->>'decision_version',
  'Structural claims cannot change a maturity decision');
reset role;
-- Also exercise the first reading of a newly stocked cuvée. Neither
-- structural scoring nor exact windows require a previously computed model.
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml,area,appellation)
values (pg_temp.ref(106),pg_temp.ref(10),'Ferme du Genévrier','Vent salin',2021,'white',
  750,'Estuaire du Levant','Baie des Vents');
set local role authenticated;
select ok(pg_temp.item(106) @> '{"effective_source":"editorial_estimate","state":"ready","first_trial_year":2026}',
  'An applicable estimate also works before the first background model');
select ok(public.get_wine_personal_guidance(pg_temp.ref(106))#>'{serving,model}' @>
  '{"temperature_min_c":10,"temperature_max_c":13}',
  'A complete sourced structure supplies service guidance before the first background model');
reset role;
do $$begin
  perform private.revoke_library_authorization(current_setting('test.harvest')::uuid,
    'Verified withdrawal of the synthetic structure and its characteristics');
end$$;
set local role authenticated;
select is(public.get_wine_personal_guidance(pg_temp.ref(101))#>'{serving,model}',current_setting('test.guidance')::jsonb,
  'Serving falls back to the original model when sharing ends');
select ok(exists(select from jsonb_array_elements(pg_temp.menu()->'suggestions') s
    where s->>'wine_id'=pg_temp.ref(103)::text and s#>>'{library_structure,origin}' is null
      and s#>>'{characteristics,sweetness}' is null),
  'The original bottle qualifies again without a withdrawn trait or source');

do $$begin
  perform public.set_library_link(pg_temp.ref(101),null,null,'detach',
    public.get_library_link(pg_temp.ref(101))->>'token');
end$$;
select ok(not (pg_temp.item(101) ? 'window_opinions') and pg_temp.item(101)->>'effective_source'<>'editorial_estimate',
  'An explicit detach prevents automatic matching on the next read');
do $$declare chosen jsonb; begin
  select value into strict chosen from jsonb_array_elements(
    public.search_library_directory(pg_temp.ref(10),'Vent salin',2021)->'items') where value->>'format_ml'='750';
  perform public.set_library_link(pg_temp.ref(101),(chosen->>'product_id')::uuid,chosen->>'version','link',
    public.get_library_link(pg_temp.ref(101))->>'token');
end$$;
select ok(pg_temp.item(101) @> '{"effective_source":"editorial_estimate","state":"ready","first_trial_year":2026}'
  and pg_temp.item(101)#>>'{window_opinions,0,sources,0,id}'='amber',
  'A new explicit link restores the applicable source, without resurrecting a withdrawn claim');
select ok(pg_temp.item(101) @> '{"state":"ready","first_trial_year":2026,"best_start_year":2027,"best_end_year":2031}'
  and pg_temp.no_stale_score(101),
  'The restored source supplies consistent dates while the old pairing profile is withheld');
reset role;
do $$begin
  perform private.withdraw_library_claim(
    (select claim_id from private.library_admitted_claims(pg_temp.ref(10))
      where kind='window' and sources#>>'{0,id}'='amber'),
    'End of publication for the synthetic first estimate');
end$$;
set local role authenticated;
select ok(pg_temp.item(101) @> '{"effective_source":"unavailable","state":null,"first_trial_year":null}'
  and not (pg_temp.item(101) ? 'window_opinions') and pg_temp.no_stale_score(101),
  'Withdrawal clears the estimate and does not revive the pre-relink model');
reset role;

select ok(not exists(select from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  cross join unnest(array['anon','authenticated','service_role','powersync_role']) role_name
  where n.nspname='private' and p.proname in ('library_window_offers','library_place_for_decision',
    'library_structures','library_structure_for','library_score_pairing','library_scoring_traits','library_serving_style')
    and has_function_privilege(role_name,p.oid,'execute')),
  'No application or replication role can bypass the household checks through a private helper');
select ok(not exists(table initial_stock except select * from public.holdings where household_id=pg_temp.ref(10))
  and not exists(select * from public.holdings where household_id=pg_temp.ref(10) except table initial_stock),
  'Inventory remains unchanged');

-- A private variant choice, a parallel colour, and a colourless estimate.
-- Use fresh producers with independent scopes to avoid relying on source IDs,
-- row order, a specific spelling, or a previous maturity model.
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml,area,appellation)
select pg_temp.ref(n),pg_temp.ref(10),producer,'Tilleul',y,tint,ml,'Estuaire du Levant','Baie des Vents'
from (values
  (201,'Jardins de Sable',2019,'white',750), (202,'Jardins de Sable',2019,'white',750),
  (203,'Jardins de Sable',2019,'red',750), (204,'Jardins de Sable',2019,'other',750),
  (205,'Jardins de Sable',null,'other',750), (206,'Atelier des Trois Baies',2019,'white',750),
  (207,'Atelier des Trois Baies',2019,'white',1500)
) wines(n,producer,y,tint,ml);
insert into public.holdings(household_id,wine_id,location_id,quantity)
select pg_temp.ref(10),pg_temp.ref(n),pg_temp.ref(30),1 from generate_series(201,207) n;
insert into public.wine_enrichment_projections(
  household_id,wine_id,knowledge_version_id,projection_type,context_key,
  method,specificity,confidence,input_fingerprint,recommendation)
select household_id,id,private.enrichment_seed_uuid('knowledge:pairing-v6'),
  'pairing','wine-profile','curated-inference','region',0.8,private.wine_enrichment_input_fingerprint(w),
  jsonb_build_object('wine_color',color,'traits',jsonb_build_object(
    'body',2,'acidity',4,'tannin',2,'sweetness',0,'alcohol',3,'freshness',4,'savory',4,'concentration',2))
from public.wines w where id between pg_temp.ref(201) and pg_temp.ref(207);
-- Synthetic profile has independent reviewed place provenance.
insert into private.pairing_profile_sources(projection_id,source_kind,source_signature)
 select p.id,'place',private.pairing_place_signature((select w from public.wines w where w.id=p.wine_id)) from public.wine_enrichment_projections p where p.wine_id between pg_temp.ref(201) and pg_temp.ref(207) and p.projection_type='pairing' and p.context_key='wine-profile'
 on conflict(projection_id) do nothing;

do $$begin perform pg_temp.authorize_synthetic_model_support(pg_temp.ref(10)); end$$;
create function pg_temp.tint_doc(producer text, colour text, start_y int, edition_only boolean)
returns jsonb language sql as $$
  select jsonb_set(jsonb_set(jsonb_set(pg_temp.document('bloom',750,null,null,null),
    '{producer,name}',to_jsonb(producer)),'{cuvees,0,name}','"Tilleul"'),
    '{cuvees,0,color}',to_jsonb(case when edition_only then 'other' else colour end)) ||
  jsonb_build_object(
    'editions',case when colour='other' then '[]'::jsonb else jsonb_build_array(jsonb_build_object(
      'cuvee_id','brise','vintage',2019,'status','produced','format_ml',750,
      'source_ids',jsonb_build_array('catalog'),'traits',jsonb_build_object('color',colour))) end,
    'external_drinking_observations',case when start_y is null then '[]'::jsonb else
      jsonb_build_array(jsonb_build_object('cuvee_id','brise','vintage',2019,'format_ml',750,
        'source_id','catalog','source_url','https://example.invalid/juniper/catalog',
        'original_claim_type','explicit_optimum','best_start_year',start_y,'best_end_year',2036)) end)
$$;
create function pg_temp.choose_white(n int) returns void language plpgsql as $$
declare chosen jsonb;
begin
  select value into strict chosen from jsonb_array_elements(
    public.search_library_directory(pg_temp.ref(10),'Jardins',2019)->'items')
    where value->>'color'='white' and value->>'format_ml'='750';
  perform public.set_library_link(pg_temp.ref(n),(chosen->>'product_id')::uuid,chosen->>'version','link',
    public.get_library_link(pg_temp.ref(n))->>'token',false,jsonb_build_object('color','white',
      'format_ml',750,'vintage',2019,'status','produced'));
end$$;
create function pg_temp.wine_version(n int) returns text language sql as $$
  select public.library_session(pg_temp.ref(10))#>>array['wines',pg_temp.ref(n)::text,'version']
$$;
do $$begin
  perform pg_temp.admit(pg_temp.tint_doc('Jardins de Sable','white',2027,false),'{identity,traits,window}');
  perform pg_temp.admit(pg_temp.tint_doc('Jardins de Sable','red',2032,false),'{identity,traits,window}');
  perform pg_temp.admit(pg_temp.tint_doc('Atelier des Trois Baies','other',2025,true),'{identity,traits,window}');
  perform pg_temp.admit(pg_temp.tint_doc('Atelier des Trois Baies','white',null,true),'{identity,traits,window}');
  perform set_config('test.red_permission',pg_temp.admit(
    pg_temp.tint_doc('Atelier des Trois Baies','red',null,true),'{identity,traits,window}')::text,true);
end$$;
set local role authenticated;
do $$begin
  perform pg_temp.deposit(pg_temp.tint_doc('Jardins de Sable','white',2027,false));
  perform pg_temp.choose_white(201);
  perform set_config('test.white',pg_temp.item(201)::text,true);
  perform pg_temp.deposit(pg_temp.tint_doc('Jardins de Sable','red',2032,false));
end$$;
select ok(public.get_library_link(pg_temp.ref(201))->>'status'='linked'
  and pg_temp.item(201)->>'decision_version'=current_setting('test.white')::jsonb->>'decision_version'
  and pg_temp.item(201) @> '{"first_trial_year":null,"best_start_year":2027,"best_end_year":2036,"state":"ready"}'
  and pg_temp.no_stale_score(201),
  'A parallel red edition preserves the white decision without using its stale profile');
select ok(pg_temp.compare_five(202) @> '{"direct_equality":true,"start":2027,"end":2036,"state":"ready"}'
  and pg_temp.item(203)->>'best_start_year'='2032' and pg_temp.item(204)->>'best_start_year' is null,
  'Automatic matches separate both colours and leave an ambiguous bottle undecided');
do $$begin perform pg_temp.choose_white(205); end$$;
select ok(pg_temp.item(205) @> '{"best_start_year":2027,"best_end_year":2036,"state":"ready"}'
  and pg_temp.no_stale_score(205) and public.get_library_link(pg_temp.ref(205))#>>'{traits,vintage}'='2019',
  'Explicit variant evidence supplies consistent dates without reusing an old profile');
do $$begin
  perform pg_temp.deposit(pg_temp.tint_doc('Atelier des Trois Baies','other',2025,true));
  perform pg_temp.deposit(pg_temp.tint_doc('Atelier des Trois Baies','white',null,true));
end$$;
set local request.jwt.claim.sub='ab793000-9a21-4000-8100-000000000002';
select ok(pg_temp.compare_five(206) @> '{"direct_equality":true,"state":"ready","start":2025}'
  and pg_temp.item(207)->>'best_start_year' is null,
  'Only one compatible colour supports a colourless optimum, restricted to 750 ml');
do $$begin
  perform set_config('test.white_session',pg_temp.wine_version(206),true);
  perform set_config('test.other_volume',pg_temp.wine_version(207),true);
  perform set_config('test.first_session',public.library_session(pg_temp.ref(10))->>'version',true);
end$$;
set local request.jwt.claim.sub='ab793000-9a21-4000-8100-000000000001';
do $$begin perform pg_temp.deposit(pg_temp.tint_doc('Atelier des Trois Baies','red',null,true)); end$$;
set local request.jwt.claim.sub='ab793000-9a21-4000-8100-000000000002';
select ok(public.library_session(pg_temp.ref(10),current_setting('test.first_session')) ? 'wines'
  and pg_temp.wine_version(206)<>current_setting('test.white_session')
  and pg_temp.wine_version(207)=current_setting('test.other_volume'),
  'A second member receives a changed bottle token even though the new colour differs, without touching the magnum');
select ok(pg_temp.item(206) @> '{"state":null,"best_start_year":null,"effective_storage":null}'
  and pg_temp.compare_five(206) @> '{"score_state":null,"storage_state":null,"source":"unavailable"}',
  'Ambiguous colourless advice cannot drive a dinner bonus or a movement');
reset role;
do $$begin
  perform private.revoke_library_authorization(current_setting('test.red_permission')::uuid,
    'Withdraw only the second colour for this synthetic producer');
end$$;
set local role authenticated;
select ok(pg_temp.wine_version(206)=current_setting('test.white_session')
  and pg_temp.compare_five(206) @> '{"direct_equality":true,"state":"ready","start":2025}',
  'A targeted withdrawal restores the unambiguous decision and token');
reset role;
select ok((select vintage is null and color='other' and format_ml=750 from public.wines where id=pg_temp.ref(205))
  and (select sum(quantity)=7 from public.holdings where wine_id between pg_temp.ref(201) and pg_temp.ref(207)),
  'Variant selection leaves the original private label and all quantities unchanged');
select * from finish();
rollback;
