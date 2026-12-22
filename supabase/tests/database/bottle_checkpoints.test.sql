begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
create function pg_temp.k(n int) returns uuid language sql immutable as $$
  select ('cab91990-e707-4c81-a310-'||lpad(n::text,12,'0'))::uuid
$$;
insert into auth.users(id,email) values (pg_temp.k(1),'bottle-checkpoints@example.test');
insert into public.households(id,name) values (pg_temp.k(2),'Summer House');
insert into public.household_members(household_id,user_id,role) values(pg_temp.k(2),pg_temp.k(1),'owner');
insert into public.devices(id,household_id,user_id,name) values(pg_temp.k(3),pg_temp.k(2),pg_temp.k(1),'Tablet');
insert into public.cellars(id,household_id,name) values(pg_temp.k(4),pg_temp.k(2),'Garden');
insert into public.locations(id,household_id,cellar_id,code) values
  (pg_temp.k(5),pg_temp.k(2),pg_temp.k(4),'A7'),(pg_temp.k(6),pg_temp.k(2),pg_temp.k(4),'Z5');
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml) values
  (pg_temp.k(7),pg_temp.k(2),'Greystone','Mist',2018,'red',500),
  (pg_temp.k(8),pg_temp.k(2),'Independent','North',2020,'white',750),
  (pg_temp.k(9),pg_temp.k(2),'Independent','South',2021,'rose',750);

create function pg_temp.request(n int, action text, options jsonb, dest int default null) returns text language sql as $$
  select operation_status from public.apply_bottle_movement(jsonb_build_object(
    'id',pg_temp.k(n),'user_id',pg_temp.k(1),'household_id',pg_temp.k(2),'device_id',pg_temp.k(3),
    'operation_type',action,'wine_id',pg_temp.k(7),'source_location_id',pg_temp.k(5),
    'destination_location_id',pg_temp.k(dest),'created_at_client','2026-03-05T05:30:00Z',
    'movement',options,'quantity',1))
$$;
create function pg_temp.legacy(n int, action text, src int, dst int, qty int) returns text language sql as $$
  select operation_status from public.apply_inventory_operation(pg_temp.k(n),pg_temp.k(2),pg_temp.k(3),
    action,pg_temp.k(7),pg_temp.k(src),pg_temp.k(dst),qty,'2026-03-05T05:15:00Z',
    case when action='REMOVE' then 'DRANK' end)
$$;
create function pg_temp.proof(n int) returns jsonb language sql as $$
  select stock_change from public.inventory_operations where id=pg_temp.k(n)
$$;
set local request.jwt.claim.sub='cab91990-e707-4c81-a310-000000000001';
set local role authenticated;
select is((select operation_status from public.apply_inventory_operation(pg_temp.k(31),pg_temp.k(2),pg_temp.k(3),
  'ADD',pg_temp.k(8),null,pg_temp.k(5),2,'2026-03-05T05:15:00Z',null)),'ACCEPTED','First control wine has an accepted movement');
select is((select operation_status from public.apply_inventory_operation(pg_temp.k(32),pg_temp.k(2),pg_temp.k(3),
  'ADD',pg_temp.k(9),null,pg_temp.k(6),3,'2026-03-05T05:15:00Z',null)),'ACCEPTED','Second control wine has an accepted movement');
select is(pg_temp.legacy(21,'ADD',null,5,4),'ACCEPTED','Accept an ordinary addition');
select ok((select movement is null and stock_change->>'id'=id::text and
  stock_change#>>'{positions,0,quantity}'='4' from public.inventory_operations where id=pg_temp.k(21)),
  'Legacy ADD keeps its request shape and identifies the actual writer');
select is(pg_temp.legacy(22,'MOVE',5,6,1),'ACCEPTED','Accept a legacy transfer');
select is((select count(*) from public.holdings where stock_change=pg_temp.proof(22)),2::bigint,
  'Both positions carry the same accepted operation ID');
select ok(pg_temp.proof(22)#>>'{positions,0,quantity}'='3' and pg_temp.proof(22)#>>'{positions,1,quantity}'='1'
  and pg_temp.proof(22)#>>'{positions,0,revision}'='2' and pg_temp.proof(22)#>>'{positions,1,revision}'='1',
  'Both physical postconditions use actual quantities and revisions');
select is(pg_temp.legacy(23,'REMOVE',6,null,1),'ACCEPTED','An older removal can consume the transferred bottle');
select is(pg_temp.legacy(22,'MOVE',5,6,1),'ACCEPTED','Replaying the older transfer retrieves its receipt');
select is((select stock_change from public.holdings where wine_id=pg_temp.k(7) and location_id=pg_temp.k(6)),pg_temp.proof(23),
  'An old receipt cannot relabel a newer change');
select is(pg_temp.request(24,'TAKE_OUT','{"source_revision":2}'),'ACCEPTED','Start a preparation');
select is((select stock_change from public.bottle_allocations where id=pg_temp.k(24)),pg_temp.proof(24),
  'Allocation and receipt describe the same transition');
select ok(pg_temp.proof(24)#>>'{positions,0,quantity}'='2' and pg_temp.proof(24)#>>'{allocations,0,quantity}'='1',
  'One receipt reconciles both rack occupancy and ownership');
select is(pg_temp.request(25,'MOVE','{"source_revision":2}',6),'REJECTED','The competing move loses');
select ok(pg_temp.proof(25) is null and (select stock_change=pg_temp.proof(24) from public.holdings
  where wine_id=pg_temp.k(7) and location_id=pg_temp.k(5)), 'A refusal cannot stamp a position');
select is(pg_temp.request(26,'RETURN',jsonb_build_object('allocation_id',pg_temp.k(24),'allocation_revision',1),6),
  'ACCEPTED','Put the bottle away in a different rack');
select ok(pg_temp.proof(26)#>>'{allocations,0,quantity}'='0' and pg_temp.proof(26)#>>'{positions,1,quantity}'='1',
  'The terminal revision is carried with the receipt and destination');
select is(pg_temp.request(27,'UNDO',jsonb_build_object('undo_of',pg_temp.k(26)),6),'ACCEPTED','Reverse the return');
select ok(pg_temp.proof(27)#>>'{allocations,0,quantity}'='1' and pg_temp.proof(27)#>>'{positions,1,quantity}'='0',
  'Compensation supplies the exact restored balance');
select is(pg_temp.request(28,'RETURN',jsonb_build_object('allocation_id',pg_temp.k(24),'allocation_revision',3),5),
  'ACCEPTED','Put the bottle back at its origin');
select ok(pg_temp.proof(28)->>'version'='7' and pg_temp.proof(28)#>>'{positions,1,writer_id}'=pg_temp.k(27)::text
  and pg_temp.proof(28)#>>'{positions,0,writer_id}'=pg_temp.k(28)::text,
  'Sequence excludes refusals and retries, unchanged positions retain their own writer');
select is(pg_temp.legacy(29,'ADD',null,6,1),'ACCEPTED','Accept a subsequent addition');
select ok(pg_temp.proof(29)->'allocations'='[]'::jsonb and pg_temp.proof(29)#>>'{positions,0,quantity}'='3',
  'A new checkpoint carries earlier rack balances without accumulating closed allocations');
reset role;
create temporary table control_before on commit drop as
  select wine_id,location_id,quantity,revision,stock_change from public.holdings where wine_id in (pg_temp.k(8),pg_temp.k(9));
select is((select count(*) from control_before where stock_change is not null),2::bigint,'Both independent controls carry movement metadata');
update public.wines set vintage=2017 where id=pg_temp.k(7);
select is((select count(*) from public.holdings where wine_id=pg_temp.k(7) and stock_change is not null),0::bigint,
  'A later identity edit cannot claim an old movement revision');
select results_eq(
  'select wine_id,location_id,quantity,revision,stock_change from public.holdings where wine_id in (pg_temp.k(8),pg_temp.k(9)) order by wine_id,location_id',
  'select wine_id,location_id,quantity,revision,stock_change from control_before order by wine_id,location_id',
  'Editing one wine preserves both independent wines and their movement metadata');
select * from finish();
rollback;
