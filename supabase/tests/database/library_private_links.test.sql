begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();

-- L2-05. Two separate private labels for one bottle identity. Write every
-- inventory, acquisition, observation, preference and linking gesture via
-- the authenticated app RPC. Only the fixture and the Storage upload are
-- supplied directly. Capture is a temporary owner session, not a wine FK.
create function pg_temp.ref(i int) returns uuid language sql immutable as $$
  select ('cd250000-0640-4000-8100-'||lpad(i::text,12,'0'))::uuid
$$;
insert into auth.users(id,email) values
 (pg_temp.ref(1),'slope-owner@example.test'),(pg_temp.ref(2),'slope-member@example.test');
insert into public.households(id,name) values (pg_temp.ref(10),'Contrebas');
insert into public.household_members(household_id,user_id,role) values
 (pg_temp.ref(10),pg_temp.ref(1),'owner'),(pg_temp.ref(10),pg_temp.ref(2),'member');
insert into public.devices(id,household_id,user_id,name)
  values(pg_temp.ref(11),pg_temp.ref(10),pg_temp.ref(1),'Handset');
insert into public.cellars(id,household_id,name) values
 (pg_temp.ref(20),pg_temp.ref(10),'Fontaine'),(pg_temp.ref(21),pg_temp.ref(10),'Porche');
insert into public.locations(id,household_id,cellar_id,code) values
 (pg_temp.ref(30),pg_temp.ref(10),pg_temp.ref(20),'A2'),(pg_temp.ref(31),pg_temp.ref(10),pg_temp.ref(21),'B4');

create function pg_temp.sheet() returns jsonb language sql immutable as $$
  select '{
   "format":"cellarmanager.producer_research","schema_version":"1.2.0","dataset_version":"1.0.1",
   "generated_on":"2025-03-19","language":"fr","status":"draft_for_curator_review",
   "scope":"producer_independent_of_any_household",
   "producer":{"id":"gite","name":"Clos des Tuiles","aliases":[],"country":"France",
       "region":"Portes du Levant","source_ids":["source"]},
   "cuvees":[{"id":"slope","name":"Versant Est","appellation":"Côtes du Pin","region":"Portes du Levant",
      "color":"white","identity_status":"research_candidate_not_reviewed",
      "source_ids":["source"],"aliases":[],"name_history":[],
      "classification_history":[{"classification":"Premier Cru","from_year":2022,"source_ids":["source"]}],
      "vintage_existence_policy":"never_infer_from_vintage_effect_or_name_history",
      "traits":{"color":"white","sparkling":false,"sweetness":"off-dry"}}],
   "vintage_effects":[],"exact_release_calibrations":[],"external_drinking_observations":[
      {"cuvee_id":"slope","vintage":2020,"format_ml":750,"source_id":"source","source_url":"https://example.invalid/slope",
       "original_claim_type":"explicit_optimum","best_start_year":2027,"best_end_year":2031}],
   "sources":[
      {"id":"source","title":"Fiche des Tuiles","url":"https://example.invalid/slope","type":"producer","checked_on":"2025-03-18",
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
    '{"source":"https://example.invalid/slope"}','Synthetic fixture for linking only');
end$$;
create function pg_temp.item() returns jsonb language sql stable as $$
  select public.search_library_directory(pg_temp.ref(10),'tuiles',2020)#>'{items,0}'
$$;
create function pg_temp.identity(n int) returns jsonb language sql stable as $$
  select public.get_library_link(pg_temp.ref(n))
$$;
create function pg_temp.identify(action text) returns jsonb language sql as $$
  select public.set_library_link(pg_temp.ref(42),
    case when action='link' then (pg_temp.item()->>'product_id')::uuid end,
    case when action='link' then pg_temp.item()->>'version' end,
    action,pg_temp.identity(42)->>'token')
$$;
create function pg_temp.add_label() returns text language sql as $$
  select operation_status from public.apply_contextual_inventory_add(
    pg_temp.ref(52),pg_temp.ref(10),pg_temp.ref(11),pg_temp.ref(42),
    'Tuiles ?','Étiquette privée 42',2020,'white',null,null,750,pg_temp.ref(30),1,
    '2026-03-11T12:05:00Z','{"deferred":true}')
$$;

set local role authenticated;
set local request.jwt.claim.sub='cd250000-0640-4000-8100-000000000001';
select is(public.deposit_library_document(pg_temp.ref(10),'tuiles.json',pg_temp.sheet())->>'status',
  'shared','A shared identity is discoverable before any purchase');
select is(pg_temp.item()->>'classification',null,'No classification in 2020');
select is(public.search_library_directory(pg_temp.ref(10),'tuiles',2022)#>>'{items,0,classification}',
  'Premier Cru','Classification begins two years later');
select is((select operation_status from public.apply_contextual_inventory_add(
  pg_temp.ref(51),pg_temp.ref(10),pg_temp.ref(11),pg_temp.ref(41),
  'Clos des Tuiles','Versant Est',2020,'white','Côtes du Pin','Portes du Levant',
  750,pg_temp.ref(31),2,'2026-03-10T12:05:00Z',jsonb_build_object(
    'product_id',pg_temp.item()->>'product_id','version',pg_temp.item()->>'version'))),
  'ACCEPTED','Two identified bottles accepted in B4');
select is(pg_temp.identity(41)->>'status','linked','First purchase resolved to the shared product');
select is(pg_temp.add_label(),'ACCEPTED','One private label stored separately in A2');
select is(pg_temp.identity(42)->>'status','deferred','Ambiguous label awaits identification');
select is(pg_temp.identity(42)#>>'{traits,sweetness}',null,'No borrowed sweetness before linking');
select isnt(public.get_wine_maturity(pg_temp.ref(42))#>>'{effective_maturity,effective_source}',
  'editorial_estimate','No edition recommendation before identification');
select is(public.upsert_wine_acquisition(pg_temp.ref(61),pg_temp.ref(41),
  'PURCHASE',2,'2026-03-10',18.75,'EUR','Boutique du quai','Bon privé 61'),pg_temp.ref(61),
  'Two bottles on one distinct invoice');
select is(public.upsert_wine_acquisition(pg_temp.ref(62),pg_temp.ref(42),
  'PURCHASE',1,'2026-03-11',22.40,'EUR','Marché du pont','Bon privé 62'),pg_temp.ref(62),
  'A separate purchase and price for the private label');

-- Simulate only the JPEG upload metadata as in capture_photo_storage.test.
create temporary table shot as select public.create_capture_session(pg_temp.ref(10),
  '[{"content_type":"image/jpeg","size_bytes":4812}]') result;
reset role;
insert into storage.objects(bucket_id,name,metadata)
 select 'capture-labels',result#>>'{objects,0,object_name}','{"mimetype":"image/jpeg","size":4812}'::jsonb from shot;
set local role authenticated;
select is((select public.complete_capture_session((result->>'session_id')::uuid)->>'state' from shot),
  'ready','Owner finalized a private capture with the expected JPEG slot');
select is(public.save_wine_observation(pg_temp.ref(42),null,'personal','tasting','2026-03-12',
  'youthful',null,null,2,4,1,5,'Note privée 42')#>>'{observations,0,note}',
  'Note privée 42','The private note belongs to its original author and label');
select is(public.set_wine_serving_override_checked(pg_temp.ref(41), public.get_wine_personal_guidance(pg_temp.ref(41))->>'wine_identity_token',10,12,10,20,'open-ahead','Service B4')
  #>>'{serving,override,method}','open-ahead','Serving guidance on the first purchase');
select is(public.set_wine_serving_override_checked(pg_temp.ref(42), public.get_wine_personal_guidance(pg_temp.ref(42))->>'wine_identity_token',12,14,30,40,'open-ahead','Service A2')
  #>>'{serving,override,method}','open-ahead','Independent serving guidance on the second purchase');
select is(public.set_wine_maturity_override_checked(pg_temp.ref(41), public.get_wine_maturity(pg_temp.ref(41))->>'wine_identity_token',2025,2026,2027,2030,null,'Réglage B4')
  #>>'{override,best_start_year}','2026','First private maturity window');
select is(public.set_wine_maturity_override_checked(pg_temp.ref(42), public.get_wine_maturity(pg_temp.ref(42))->>'wine_identity_token',2029,2030,2034,2036,null,'Réglage A2')
  #>>'{override,best_start_year}','2030','Second private maturity window diverges from both the first and the library');
select is(public.set_member_maturity_calibration(2)->>'year_shift','2','Owner prefers later opening');
set local request.jwt.claim.sub='cd250000-0640-4000-8100-000000000002';
select is(public.set_member_maturity_calibration(-1)->>'year_shift','-1','Member prefers earlier opening');
select is(public.save_wine_observation(pg_temp.ref(42),null,'personal','tasting','2026-03-13',
  'too-young',null,null,3,5,1,4,'Avis du second membre')#>>'{observations,0,note}',
  'Avis du second membre','Other member keeps a separate observation');
select throws_ok($$ select pg_temp.identify('link') $$,'42501',null,'A member cannot change the identity');
set local request.jwt.claim.sub='cd250000-0640-4000-8100-000000000001';
reset role;

-- Capture complete rows including primary keys, actors, timestamps, prices
-- and upload metadata. Only the two reference columns on wine 42 may change.
create temporary table stages (
  step integer primary key, label text, data jsonb, decisions int, product uuid
);
create function pg_temp.record_stage(i int, caption text) returns void language sql as $$
  insert into stages values(i,caption,
    jsonb_build_object(
      'labels',(select jsonb_agg(case when id=pg_temp.ref(42) then to_jsonb(w)-'wine_reference_id'-'wine_reference_type'
        else to_jsonb(w) end order by id) from public.wines w where household_id=pg_temp.ref(10)),
      'stock',(select jsonb_agg(h order by wine_id) from public.holdings h where household_id=pg_temp.ref(10)),
      'operations',(select jsonb_agg(o order by id) from public.inventory_operations o where household_id=pg_temp.ref(10)),
      'intents',(select jsonb_agg(t order by operation_id) from private.inventory_add_intents t
        where operation_id in (pg_temp.ref(51),pg_temp.ref(52))),
      'history',(select jsonb_agg(e order by event_key) from public.inventory_reporting_events e where household_id=pg_temp.ref(10)),
      'purchases',(select jsonb_agg(a order by id) from public.wine_acquisitions a where household_id=pg_temp.ref(10)),
      'notes',(select jsonb_agg(b order by recorded_by) from public.household_wine_observations b where household_id=pg_temp.ref(10)),
      'windows',(select jsonb_agg(m order by wine_id) from public.wine_maturity_overrides m where household_id=pg_temp.ref(10)),
      'serving',(select jsonb_agg(s order by wine_id) from public.wine_serving_overrides s where household_id=pg_temp.ref(10)),
      'preferences',(select jsonb_agg(c order by user_id) from private.member_maturity_calibrations c
        where user_id in (pg_temp.ref(1),pg_temp.ref(2))),
      'capture',(select jsonb_agg(jsonb_build_array(a,c,o) order by a.id) from private.capture_sessions c
        join private.capture_assets a on a.session_id=c.id
        join storage.objects o on o.bucket_id='capture-labels' and o.name=a.object_name
        where c.household_id=pg_temp.ref(10))
    ),
    (select count(*) from private.household_wine_identity_decisions where wine_id=pg_temp.ref(42)),
    (select wine_reference_id from public.wines where id=pg_temp.ref(42)));
$$;
do $$begin perform pg_temp.record_stage(0,'deferred'); end$$;
select is((select sum(quantity) from public.holdings where household_id=pg_temp.ref(10)),3::bigint,'Three bottles in all');
select ok((select data->'stock' @> jsonb_build_array(
  jsonb_build_object('wine_id',pg_temp.ref(41),'location_id',pg_temp.ref(31),'quantity',2),
  jsonb_build_object('wine_id',pg_temp.ref(42),'location_id',pg_temp.ref(30),'quantity',1))
  and data->'purchases' @> '[{"quantity":2,"unit_price_amount":18.75},{"quantity":1,"unit_price_amount":22.40}]'
  and data->'windows' @> '[{"best_start_year":2026},{"best_start_year":2030}]'
  and data->'preferences' @> '[{"year_shift":2},{"year_shift":-1}]'
  and data#>>'{capture,0,0,state}'='uploaded'
  from stages where step=0),'Private labels, distinct prices, windows, calibrations and uploaded photo are present before linking');
select ok((select bool_and(jsonb_array_length(value)=case when key='capture' then 1 else 2 end)
  and count(value)=11 from stages cross join lateral jsonb_each(data) where step=0),
  'Every comparison has real input, including two journal events, receipts and acquisition records');

set local role authenticated;
select is(pg_temp.identify('link')->>'status','linked','Relate the ambiguous label without replacing it');
select is(pg_temp.identity(42)#>>'{product,product_id}',pg_temp.identity(41)#>>'{product,product_id}',
  'Both private labels now point to the same canonical wine');
select is(pg_temp.identity(42)#>>'{product,classification}',null,'Linking a 2020 vintage cannot apply its 2022 classification');
select is(pg_temp.identity(42)#>>'{traits,sweetness}','off-dry','Admitted traits are visible only after identification');
select is(public.get_wine_maturity(pg_temp.ref(42))#>>'{effective_maturity,effective_source}',
  'manual','The private maturity override remains authoritative despite documentary advice');
reset role;
do $$begin perform pg_temp.record_stage(1,'link'); end$$;

set local role authenticated;
select is(pg_temp.identify('detach')->>'status','deferred','Detach the label and preserve deliberate postponement');
select is(pg_temp.identity(42)#>>'{traits,sweetness}',null,'No borrowed characteristics after detaching');
select is(pg_temp.identity(41)->>'status','linked','The first label is unaffected by detachment');
reset role;
do $$begin perform pg_temp.record_stage(2,'detach'); end$$;

set local role authenticated;
select is(pg_temp.identify('link')->>'status','linked','Confirm the same product a second time');
select is(pg_temp.identity(42)#>>'{product,classification}',null,'Still no premature classification after relinking');
select is(pg_temp.add_label(),'ACCEPTED','Retrying the original ADD after relinking only reads its receipt');
select is(pg_temp.identity(42)->>'status','linked','Stock retry cannot override a later link');
select is(public.get_wine_personal_guidance(pg_temp.ref(42))#>>'{observations,0,note}',
  'Note privée 42','Owner still sees their own note');
select ok(public.get_wine_personal_guidance(pg_temp.ref(42))::text not like '%Avis du second membre%',
  'The other personal note stays private');
set local request.jwt.claim.sub='cd250000-0640-4000-8100-000000000002';
select is(public.get_wine_personal_guidance(pg_temp.ref(42))#>>'{observations,0,note}',
  'Avis du second membre','The second author retains their opinion');
select ok(public.get_wine_personal_guidance(pg_temp.ref(42))::text not like '%Note privée 42%',
  'Relinking never widens the audience for private notes');
select throws_ok($$ select public.list_capture_sessions(pg_temp.ref(10)) $$,'42501',null,
  'The other member cannot list the capture');
select ok(pg_temp.item()::text !~ 'privé|22.40|4812|Bon privé|Étiquette|Marché du pont|Service A2',
  'Private purchases, preferences, spelling and photo data are absent from directory results');
reset role;
do $$begin perform pg_temp.record_stage(3,'relink'); end$$;

select is(data,(select data from stages where step=0),label||' preserves all recorded private rows')
from stages where step>0 order by step;
select is((select array_agg(decisions order by step) from stages),array[0,1,2,3],
  'Only the identity journal gains three decisions on the original wine');
select is((select array_agg(product order by step) from stages),
  array[null,(pg_temp.item()->>'product_id')::uuid,null,(pg_temp.item()->>'product_id')::uuid],
  'Physical wine foreign key follows each decision in order');
select is((select count(*) from public.wine_merge_events where household_id=pg_temp.ref(10)),0::bigint,
  'Sharing one canonical product does not merge private wine histories');
select * from finish();
rollback;
