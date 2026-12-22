begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
\ir ../fixtures/synthetic_model_support.inc
create function pg_temp.b(i int) returns uuid language sql immutable as $$
  select ('ec630000-019b-4300-8989-'||lpad(i::text,12,'0'))::uuid
$$;
do $$begin
  perform public.install_pairing_knowledge();
  perform public.install_expanded_pairing_knowledge();
  perform public.install_refined_pairing_knowledge();
end$$;
insert into auth.users(id,email) values
 (pg_temp.b(1),'keeper@example.test'),(pg_temp.b(2),'reader@example.test');
insert into public.households(id,name) values (pg_temp.b(10),'Orchard House');
insert into public.household_members(household_id,user_id,role) values
 (pg_temp.b(10),pg_temp.b(1),'owner'),(pg_temp.b(10),pg_temp.b(2),'member');
insert into public.devices(id,household_id,user_id,name) values (pg_temp.b(12),pg_temp.b(10),pg_temp.b(1),'Kitchen');
insert into public.cellars(id,household_id,name) values
 (pg_temp.b(20),pg_temp.b(10),'Pantry'), (pg_temp.b(21),pg_temp.b(10),'Transport');
insert into public.locations(id,household_id,cellar_id,code,storage_purpose) values
 (pg_temp.b(30),pg_temp.b(10),pg_temp.b(20),'H6','aging'),
 (pg_temp.b(31),pg_temp.b(10),pg_temp.b(21),'H6','service'),
 (pg_temp.b(32),pg_temp.b(10),pg_temp.b(20),'K8','service');
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml,area,appellation) values
 (pg_temp.b(40),pg_temp.b(10),'Alder Grove','Stone Lane',2022,'white',750,'Moorlands','Silver Coast'),
 (pg_temp.b(41),pg_temp.b(10),'Blue Finch','High Water',2019,'white',750,'Moorlands','Silver Coast');
insert into public.holdings(id,household_id,wine_id,location_id,quantity,revision) values
 (pg_temp.b(50),pg_temp.b(10),pg_temp.b(40),pg_temp.b(30),1,7),
 (pg_temp.b(51),pg_temp.b(10),pg_temp.b(40),pg_temp.b(31),2,8),
 (pg_temp.b(52),pg_temp.b(10),pg_temp.b(41),pg_temp.b(32),1,9);
insert into public.wine_enrichment_projections(
  household_id,wine_id,knowledge_version_id,projection_type,context_key,
  method,specificity,confidence,input_fingerprint,recommendation)
select household_id,id,private.enrichment_seed_uuid('knowledge:pairing-v6'),
  'pairing','wine-profile','curated-inference','region',0.8,private.wine_enrichment_input_fingerprint(w),
  jsonb_build_object('wine_color',color,'traits',jsonb_build_object(
    'body',2,'acidity',4,'tannin',2,'sweetness',0,'alcohol',3,'freshness',4,'savory',4,'concentration',2))
from public.wines w where household_id=pg_temp.b(10);
-- Synthetic profile has independent reviewed place provenance.
insert into private.pairing_profile_sources(projection_id,source_kind,source_signature)
 select p.id,'place',private.pairing_place_signature((select w from public.wines w where w.id=p.wine_id)) from public.wine_enrichment_projections p where p.household_id=pg_temp.b(10) and p.projection_type='pairing' and p.context_key='wine-profile'
 on conflict(projection_id) do nothing;
insert into public.wine_maturity_overrides(
  household_id,wine_id,first_trial_year,best_start_year,best_end_year,drink_by_year,created_by)
select household_id,id,2023,2024,2045,2050,pg_temp.b(1) from public.wines w where household_id=pg_temp.b(10);
do $$begin perform pg_temp.authorize_synthetic_model_support(pg_temp.b(10)); end$$;
select private.bind_wine_override(w,'maturity') from public.wines w where household_id=pg_temp.b(10);

create function pg_temp.menu(c int default 20,n int default 1) returns jsonb language sql as $$
  select public.get_dinner_pairing_suggestions(pg_temp.b(10),'mushroom-risotto',null,null,null,
    array[pg_temp.b(c)],n)->'suggestions'
$$;
set local request.jwt.claim.sub='ec630000-019b-4300-8989-000000000001';
create function pg_temp.move(key int,k text,src int,rev int,q int default 1,dst int default null,
  allocation int default null,reason text default null,extra jsonb default '{}',wine int default 40)
returns text language sql as $$
  select operation_status from public.apply_bottle_movement(jsonb_build_object(
    'id',pg_temp.b(key),'household_id',pg_temp.b(10),'user_id',auth.uid(),'device_id',pg_temp.b(12),
    'operation_type',k,'wine_id',pg_temp.b(wine),'source_location_id',pg_temp.b(src),
    'destination_location_id',case when dst is not null then pg_temp.b(dst) end,'quantity',q,
    'created_at_client','2026-09-11T13:41:00Z','remove_reason',reason,
    'movement',extra||case when k='COUNT' then
      jsonb_build_object('reviewed_identity',jsonb_build_array('Alder Grove','Stone Lane',2022,'white',750,'Silver Coast','Moorlands'))
      else '{}'::jsonb end||case when allocation is not null then
      jsonb_build_object('allocation_id',pg_temp.b(allocation),'allocation_revision',rev)
      when rev is not null then jsonb_build_object('source_revision',rev) else '{}'::jsonb end))
$$;
select ok(not has_table_privilege('authenticated','private.available_bottles','select'),
  'Only authorized functions can read the free stock relation');
set local role authenticated;
select is(pg_temp.menu()#>>'{0,producer}','Alder Grove','Initial top suggestion in the selected cellar');
select is(pg_temp.menu()#>>'{0,quantity_elsewhere}','2','Two other bottles are initially available elsewhere');
do $$begin perform set_config('test.decision',
  public.get_wine_maturity(pg_temp.b(40))#>>'{effective_maturity,decision_version}',true); end$$;
select is(pg_temp.move(101,'HOLD',30,7),'ACCEPTED','Set aside the only local bottle');
select is(pg_temp.menu()#>>'{0,producer}','Blue Finch','Filtering before limiting promotes the next wine');
select is(jsonb_array_length(pg_temp.menu(20,30)),1,'The other cellar cannot replace that position');
select is(pg_temp.menu(21)#>>'{0,quantity_elsewhere}','0','A hold does not count as available elsewhere');
select is(public.get_wine_maturity(pg_temp.b(40))#>>'{effective_storage,current,total_bottles}','2',
  'Placement sees only free stock');
select is(public.get_wine_maturity(pg_temp.b(40))#>>'{effective_maturity,decision_version}',
  current_setting('test.decision'),'Physical availability does not change maturity');
select is(pg_temp.move(102,'RELEASE',30,1,allocation=>101),'ACCEPTED','Release without a capacity debit');
select is(pg_temp.menu()#>>'{0,producer}','Alder Grove','Release restores the actual position');
select is(pg_temp.move(103,'DEPART',30,9,dst=>31),'ACCEPTED','Dispatch the same bottle');
select is(pg_temp.menu()#>>'{0,producer}','Blue Finch','A trip is unavailable at source');
select is(pg_temp.menu(21)#>>'{0,quantity}','2','A trip has not yet arrived');
select is(pg_temp.move(104,'ARRIVE',30,1,dst=>31,allocation=>103),'ACCEPTED','Receive the same unit');
select is(pg_temp.menu(21)#>>'{0,quantity}','3','Actual arrival makes the destination available');
select is(pg_temp.move(105,'REMOVE',31,9,reason=>'DRANK'),'ACCEPTED','One drinking exit');
select is((select sum(consumed_quantity) from public.inventory_reporting_events
  where household_id=pg_temp.b(10)),1::bigint,'One effective consumption');
select is(pg_temp.move(106,'UNDO',31,null,extra=>jsonb_build_object('undo_of',pg_temp.b(105))),
  'ACCEPTED','Compensate while revisions permit it');
select is(pg_temp.move(107,'COUNT',31,11,extra=>'{"expected":3,"observed":4,"reason":"unknown"}'),
  'ACCEPTED','A count increase is a signed adjustment');
select is(pg_temp.move(108,'COUNT',31,11,extra=>'{"expected":3,"observed":2,"reason":"unknown"}'),
  'REJECTED','A stale count cannot overwrite a later one');
set local request.jwt.claim.sub='ec630000-019b-4300-8989-000000000002';
select is((select count(*) from public.inventory_reporting_events where household_id=pg_temp.b(10)),7::bigint,
  'The member sees the seven accepted events only');
select ok((select sum(stock_delta)=1 and sum(consumed_quantity)=0 and bool_or(is_compensated and event_type='REMOVE')
  and not bool_or(event_type='ADD') from public.inventory_reporting_events where household_id=pg_temp.b(10)),
  'The exit remains auditable. The reversal removes consumption and only the positive count changes stock');
select is(pg_temp.menu(21)#>>'{0,quantity}','4','Member sees the effective balance of the correct variant');
select * from finish();
rollback;
