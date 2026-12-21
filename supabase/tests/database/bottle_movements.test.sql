begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
create function pg_temp.b(i int) returns uuid language sql immutable as $$
  select ('cb735000-fa21-4000-8100-'||lpad(i::text,12,'0'))::uuid
$$;
insert into auth.users(id,email) values
 (pg_temp.b(1),'bottle-owner@example.test'),(pg_temp.b(2),'bottle-member@example.test'),
 (pg_temp.b(3),'bottle-neighbour@example.test');
insert into public.households(id,name) values (pg_temp.b(10),'Orchard'),(pg_temp.b(11),'Hill');
insert into public.household_members(household_id,user_id,role) values
 (pg_temp.b(10),pg_temp.b(1),'owner'),(pg_temp.b(10),pg_temp.b(2),'member'),
 (pg_temp.b(11),pg_temp.b(3),'owner');
insert into public.devices(id,household_id,user_id,name) values
 (pg_temp.b(12),pg_temp.b(10),pg_temp.b(1),'One'),
 (pg_temp.b(13),pg_temp.b(10),pg_temp.b(2),'Two'),
 (pg_temp.b(14),pg_temp.b(11),pg_temp.b(3),'Three');
insert into public.cellars(id,household_id,name) values
 (pg_temp.b(20),pg_temp.b(10),'Loft'),(pg_temp.b(21),pg_temp.b(10),'Garage'),
 (pg_temp.b(22),pg_temp.b(11),'Loft');
insert into public.locations(id,household_id,cellar_id,code,capacity) values
 (pg_temp.b(30),pg_temp.b(10),pg_temp.b(20),'C8',1),
 (pg_temp.b(31),pg_temp.b(10),pg_temp.b(20),'D9',null),
 (pg_temp.b(32),pg_temp.b(10),pg_temp.b(21),'C8',null),
 (pg_temp.b(33),pg_temp.b(10),pg_temp.b(21),'B5',null),
 (pg_temp.b(34),pg_temp.b(10),pg_temp.b(21),'F1',null),
 (pg_temp.b(35),pg_temp.b(11),pg_temp.b(22),'C8',null);
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml) values
 (pg_temp.b(40),pg_temp.b(10),'Maple Creek','Horizon',2024,'white',750),
 (pg_temp.b(41),pg_temp.b(10),'Wilson','Moor',null,'rose',375),
 (pg_temp.b(42),pg_temp.b(10),'Maple Creek','Horizon',2024,'white',1500),
 (pg_temp.b(43),pg_temp.b(11),'Maple Creek','Horizon',2024,'white',750),
 (pg_temp.b(44),pg_temp.b(10),'Maple Creek','Horizon',2013,'red',500);
insert into public.holdings(household_id,wine_id,location_id,quantity,revision) values
 (pg_temp.b(10),pg_temp.b(40),pg_temp.b(30),1,4),
 (pg_temp.b(10),pg_temp.b(41),pg_temp.b(31),1,8);

create function pg_temp.intent(key int,k text,wine int,src int,q int default 1,dst int default null,
  reason text default null,terms jsonb default '{}')
returns jsonb language sql stable as $$
  select jsonb_build_object('id',pg_temp.b(key),'household_id',pg_temp.b(10),
    'user_id',auth.uid(),'device_id',pg_temp.b(case when auth.uid()=pg_temp.b(2) then 13 else 12 end),
    'operation_type',k,'wine_id',pg_temp.b(wine),'source_location_id',pg_temp.b(src),
    'destination_location_id',pg_temp.b(dst),'quantity',q,'created_at_client','2026-11-18T16:40:00Z',
    'movement',terms || case when (k='COUNT' and not terms ? 'label') or (k='MOVE' and terms ? 'destination_revision')
      then (select jsonb_build_object('reviewed_identity',jsonb_build_array(
        producer,cuvee,vintage,color,format_ml,appellation,area)) from public.wines where id=pg_temp.b(wine))
      else '{}'::jsonb end,'remove_reason',reason)
$$;
create function pg_temp.act(r jsonb)
returns text language sql as $$
  select coalesce(operation_error_code,operation_status) from public.apply_bottle_movement(r)
$$;
create function pg_temp.link(parent int,rev int) returns jsonb language sql as $$
  select jsonb_build_object('allocation_id',pg_temp.b(parent),'allocation_revision',rev)
$$;
create function pg_temp.undo(k int,target int) returns text language sql as $$
  select pg_temp.act(pg_temp.intent(k,'UNDO',right(wine_id::text,2)::int,right(source_location_id::text,2)::int,
    quantity,right(destination_location_id::text,2)::int,null,jsonb_build_object('undo_of',id)))
  from public.inventory_operations where id=pg_temp.b(target)
$$;
create function pg_temp.overview() returns bigint[] language sql as $$
  with totals as (select coalesce(sum(quantity),0) rack,coalesce(sum(quantity-held_quantity),0) free from public.holdings),
  away as (select coalesce(sum(quantity),0) away from public.bottle_allocations where kind<>'HOLD')
  select array[rack+away,free,rack] from totals,away
$$;
create function pg_temp.slot(w int,l int) returns integer[] language sql as $$
  select coalesce((select array[quantity,quantity-held_quantity] from public.holdings
    where wine_id=pg_temp.b(w) and location_id=pg_temp.b(l)),array[0,0])
$$;
create function pg_temp.legacy(key int,k text,wine int,src int,dst int,q int default 1) returns text language sql as $$
  select coalesce(operation_error_code,operation_status) from public.apply_inventory_operation(pg_temp.b(key),
    pg_temp.b(10),pg_temp.b(12),k,pg_temp.b(wine),pg_temp.b(src),pg_temp.b(dst),q,
    '2026-11-16T18:00:00Z',case when k='REMOVE' then 'OTHER' end)
$$;
set local request.jwt.claim.sub='cb735000-fa21-4000-8100-000000000001';
set local role authenticated;
select is(pg_temp.overview(),array[2,2,2]::bigint[],'Two owned, two available, two on the rack');
select is(pg_temp.act(pg_temp.intent(101,'TAKE_OUT',40,30,terms=>'{"source_revision":4}')),
  'ACCEPTED','Take out the first bottle');
select is(pg_temp.act(pg_temp.intent(102,'TAKE_OUT',41,31,terms=>'{"source_revision":8}')),
  'ACCEPTED','Take out another format and wine');
select is(pg_temp.act(pg_temp.intent(102,'TAKE_OUT',41,31,terms=>'{"source_revision":8}')),
  'ACCEPTED','Replay the same intention');
select throws_ok($$ select pg_temp.act(pg_temp.intent(102,'TAKE_OUT',41,31,terms=>'{"source_revision":9}')) $$,
  '22023','operation_id was reused with a different payload','Reusing a key with changed conditions fails');
select is(pg_temp.overview(),array[2,0,0]::bigint[],'Off-rack wine remains sealed and unavailable');
select is(pg_temp.act(pg_temp.intent(103,'REMOVE',40,30,reason=>'DRANK',terms=>pg_temp.link(102,1))),
  'ALLOCATION_CHANGED','No sibling allocation can be used');
select is(pg_temp.act(pg_temp.intent(104,'REMOVE',40,30,reason=>'DRANK',terms=>pg_temp.link(101,1))),
  'ACCEPTED','Open one from the preparation');
select is(pg_temp.overview(),array[1,0,0]::bigint[],'One remains away');
select is(pg_temp.act(pg_temp.intent(104,'REMOVE',40,30,reason=>'DRANK',terms=>pg_temp.link(101,1))),
  'ACCEPTED','The opening receipt survives a retry');
select is(pg_temp.act(pg_temp.intent(105,'REMOVE',40,30,reason=>'DRANK',terms=>pg_temp.link(101,2))),
  'ALLOCATION_CHANGED','A settled allocation cannot be opened a second time');
select is(pg_temp.act(pg_temp.intent(106,'RETURN',41,31,1,31,terms=>pg_temp.link(102,1))),
  'ACCEPTED','Return the sealed unit to its actual origin');
select is(pg_temp.overview(),array[1,1,1]::bigint[],'One owned, available and present');
select is((select count(*) from public.inventory_operations where status='ACCEPTED' and remove_reason='DRANK'),
  1::bigint,'One drinking exit');
select is((select count(*) from public.inventory_operations where operation_type='ADD'),0::bigint,
  'Returning has never been a purchase');

-- Active in-place holds occupy slots and old clients can spend the
-- remaining free balance only. Every hold transition bumps the rack revision.
select is(pg_temp.legacy(110,'ADD',40,null,30,3),'ACCEPTED','The advisory capacity remains advisory');
select is(pg_temp.act(pg_temp.intent(111,'HOLD',40,30,terms=>'{"source_revision":6}')),'ACCEPTED','Hold one of three');
select is(pg_temp.act(pg_temp.intent(112,'TAKE_OUT',40,30,terms=>'{"source_revision":7}')),'ACCEPTED','Take the second out');
select is(pg_temp.slot(40,30),array[2,1],'Two in place, one available');
select is(pg_temp.legacy(113,'REMOVE',40,30,null,2),'INSUFFICIENT_STOCK','A legacy removal cannot spend a reservation');
select is(pg_temp.legacy(114,'MOVE',40,30,32,2),'INSUFFICIENT_STOCK','An old move cannot overdraw a partial reservation');
select is(pg_temp.legacy(115,'MOVE',40,30,32),'ACCEPTED','A legacy move can spend exactly the free balance');
select is(pg_temp.legacy(116,'MOVE',40,30,32),'INSUFFICIENT_STOCK','A legacy move cannot spend the fully held balance');
select is(pg_temp.slot(40,30),array[1,0],'One physical bottle remains on its original rack');
select is(pg_temp.slot(40,32),array[1,1],'An identical code in another cellar has only the moved quantity');
select is(pg_temp.act(pg_temp.intent(117,'RELEASE',40,30,terms=>pg_temp.link(111,1))),
  'ACCEPTED','Release without an increment of the physical quantity');
select is(pg_temp.slot(40,30),array[1,1],'Release restores availability');
select is(pg_temp.legacy(116,'MOVE',40,30,32),'INSUFFICIENT_STOCK','A stale failed receipt stays rejected');
select is(pg_temp.act(pg_temp.intent(118,'HOLD',40,30,terms=>'{"source_revision":10}')),'ACCEPTED','Hold the same bottle again');
select is(pg_temp.act(pg_temp.intent(119,'COUNT',40,30,terms=>
  '{"source_revision":10,"observed":0,"expected":1,"reason":"unknown"}')),'STALE_REVISION',
  'An allocation-only change invalidates a preview');
select is(pg_temp.act(pg_temp.intent(120,'COUNT',40,30,terms=>
  '{"source_revision":11,"observed":0,"expected":1,"reason":"unknown"}')),'HOLD_CONFLICT',
  'A count cannot erase a hold');
select is(pg_temp.act(pg_temp.intent(121,'REMOVE',40,30,reason=>'DRANK',terms=>pg_temp.link(118,1))),
  'ACCEPTED','Opening a held bottle consumes it and its reservation');
select is(pg_temp.slot(40,30),array[0,0],'Held opening removes only from the actual source');
select is(pg_temp.slot(40,32),array[1,1],'Alternate position was unaffected');

-- A pickup does not reserve the return slot. Failures must leave the
-- preparation whole, including when another format has filled the slot.
select public.set_bottle_limits(pg_temp.b(31),1,null);
select is(pg_temp.act(pg_temp.intent(130,'HOLD',41,31,terms=>'{"source_revision":10}')),'ACCEPTED','Reserve the remaining half bottle');
select is(pg_temp.legacy(131,'ADD',42,null,31),'LOCATION_FULL','A hold occupies its physical slot');
select is(pg_temp.act(pg_temp.intent(132,'PICK_UP',41,31,terms=>pg_temp.link(130,1))),
  'ACCEPTED','Pickup creates a linked off-rack allocation');
select is(pg_temp.legacy(133,'ADD',42,null,31),'ACCEPTED','The vacated slot can be used');
select is(pg_temp.act(pg_temp.intent(134,'RETURN',41,31,1,31,terms=>pg_temp.link(132,1))),
  'LOCATION_FULL','A return cannot evict other stock');
select public.set_bottle_limits(pg_temp.b(33),null,array[750,1500]);
select is(pg_temp.act(pg_temp.intent(135,'RETURN',41,31,1,33,terms=>pg_temp.link(132,1))),
  'FORMAT_NOT_ALLOWED','Incompatible format is refused');
select is((select quantity from public.bottle_allocations where id=pg_temp.b(132)),1,
  'Failures do not consume the outstanding unit');
select is(pg_temp.act(pg_temp.intent(136,'RETURN',41,31,1,32,terms=>pg_temp.link(132,1))),
  'ACCEPTED','A different destination accepts the return');
select is(pg_temp.act(pg_temp.intent(137,'REMOVE',40,30,reason=>'GIFTED',terms=>pg_temp.link(112,1))),
  'ACCEPTED','An off-rack gift is a single exit');

-- A journey tracks the outstanding balance independently of planned slots.
select is(pg_temp.legacy(140,'ADD',40,null,32,4),'ACCEPTED','Stock a different cellar');
select is(pg_temp.act(pg_temp.intent(141,'DEPART',40,32,5,33,terms=>'{"source_revision":2}')),
  'ACCEPTED','Confirm departure');
select is(pg_temp.slot(40,32),array[0,0],'All five bottles have left the source');
select is(pg_temp.slot(40,33),array[0,0],'No automatic arrival');
select is(pg_temp.act(pg_temp.intent(142,'ARRIVE',40,32,1,33,terms=>pg_temp.link(141,1))),
  'ACCEPTED','Receive one at the intended location');
select is(pg_temp.act(pg_temp.intent(142,'ARRIVE',40,32,1,33,terms=>pg_temp.link(141,1))),
  'ACCEPTED','Arrival replay is idempotent');
select is(pg_temp.slot(40,33),array[1,1],'Only one available bottle at destination');
select is(pg_temp.act(pg_temp.intent(143,'ARRIVE',40,32,1,30,terms=>pg_temp.link(141,1))),
  'ALLOCATION_CHANGED','A stale arrival is refused while the trip remains open');
select is(pg_temp.act(pg_temp.intent(144,'ARRIVE',40,32,1,30,terms=>pg_temp.link(141,2))),
  'ACCEPTED','Redirect one to another cellar');
select is(pg_temp.act(pg_temp.intent(145,'ARRIVE',40,32,1,32,terms=>pg_temp.link(141,3))),
  'ACCEPTED','Accept a physical return to the origin');
select is(pg_temp.act(pg_temp.intent(146,'ARRIVE',40,32,1,31,terms=>pg_temp.link(141,4))),
  'LOCATION_FULL','An unsuccessful arrival is still in transit');
select is(pg_temp.act(pg_temp.intent(147,'REMOVE',40,32,reason=>'BROKEN',terms=>pg_temp.link(141,4))),
  'ACCEPTED','Breakage in transit reduces only the remainder');
select is(pg_temp.act(pg_temp.intent(148,'REMOVE',40,32,reason=>'LOST',terms=>pg_temp.link(141,5))),
  'ACCEPTED','Account for a loss before arrival');
select is((select quantity from public.bottle_allocations where id=pg_temp.b(141)),0,'Trip settled');
select is((select count(*) from public.inventory_operations where status='ACCEPTED' and remove_reason='DRANK'),
  2::bigint,'Gift, loss and breakage are not drinking exits');
select is(pg_temp.overview(),array[5,5,5]::bigint[],'Every remaining unit is available exactly once');

-- Reconcile against a rack, including a zero-balance wine. No purchase,
-- removal reason or automatic rating can be introduced by a count.
select is(pg_temp.act(pg_temp.intent(150,'COUNT',44,30,3,terms=>
  '{"source_revision":0,"expected":0,"observed":3,"reason":"unknown"}')),'ACCEPTED','Three found on a new position');
select is(pg_temp.act(pg_temp.intent(151,'MOVE',44,30,1,32,terms=>
  '{"source_revision":1,"destination_revision":0}')),'ACCEPTED','One paired discrepancy becomes one atomic transfer');
select is(pg_temp.slot(44,30),array[2,2],'Source reconciled');
select is(pg_temp.slot(44,32),array[1,1],'Destination reconciled');
select is(pg_temp.act(pg_temp.intent(152,'MOVE',44,30,1,32,terms=>
  '{"source_revision":2,"destination_revision":0}')),'STALE_REVISION','A stale paired destination blocks both legs');
select is(pg_temp.act(pg_temp.intent(153,'COUNT',44,30,2,terms=>
  '{"source_revision":2,"expected":2,"observed":0,"reason":"unknown"}')),'ACCEPTED','An explicit zero is a valid observation');
select is((select array_agg((movement->>'delta')::int order by id) from public.inventory_operations
    where wine_id=pg_temp.b(44) and status='ACCEPTED'),array[3,0,-2],
  'Signed reconciliation includes zero net movement and the negative count');
select ok((select movement @> '{"expected":2,"observed":0,"delta":-2,"reason":"unknown","source_revision":2}'
  and received_at_server is not null and user_id=pg_temp.b(1) and source_location_id=pg_temp.b(30)
  and remove_reason is null from public.inventory_operations where id=pg_temp.b(153)),
  'Count history preserves the verified quantity, actor, time, place, revision and cause');
select throws_ok($$ select pg_temp.act(pg_temp.intent(154,'COUNT',44,30,terms=>
  '{"source_revision":3,"expected":0,"observed":0,"reason":"unknown"}')) $$,'22023',null,
  'An unchanged count creates no stock event');
select throws_ok($$ select pg_temp.act(pg_temp.intent(155,'COUNT',44,30,terms=>
  '{"source_revision":3,"expected":0,"reason":"unknown"}')) $$,'22023',null,'Blank is not zero');
select is(pg_temp.act(pg_temp.intent(156,'COUNT',44,30,terms=>
  '{"source_revision":3,"expected":0,"observed":1,"reason":"recount"}')),'ACCEPTED','A known zero balance is countable');
select is(pg_temp.undo(157,156),'ACCEPTED','Reverse a correction without a purchase or removal');
select is(pg_temp.undo(157,156),'ACCEPTED','A replay reads the compensation receipt');
select is(pg_temp.undo(158,156),'UNDO_UNAVAILABLE','A second operation cannot compensate twice');
select is(pg_temp.undo(159,151),'STALE_REVISION','Later dependencies prevent reversal of a changed position');
select is((select sum((movement->>'delta')::integer) from public.inventory_operations
  where status='ACCEPTED' and wine_id=pg_temp.b(44)),1::bigint,'One genuine find remains after compensation');
select is(pg_temp.act(pg_temp.intent(160,'MOVE',44,32,1,30,terms=>'{"source_revision":1}')),
  'ACCEPTED','Direct relocation');
select is(pg_temp.undo(161,160),'ACCEPTED','Restore both legs together');
select is(pg_temp.slot(44,32),array[1,1],'Only the original position holds one after reversal');
select is(pg_temp.slot(44,30),array[0,0],'No phantom destination balance');
select is(pg_temp.act(pg_temp.intent(162,'REMOVE',44,32,reason=>'DRANK',terms=>'{"source_revision":3}')),
  'ACCEPTED','Open directly');
select is(pg_temp.undo(163,162),'ACCEPTED','A mistaken consumption has a linked correction');
select is((select movement->>'undo_of' from public.inventory_operations where id=pg_temp.b(163)),pg_temp.b(162)::text,
  'The correction identifies its original drinking event');
select is(pg_temp.slot(44,32),array[1,1],'Reversing the mistake restores the bottle');
select is(pg_temp.act(pg_temp.intent(164,'HOLD',44,32,terms=>'{"source_revision":5}')),'ACCEPTED','Reserve the recovered bottle');
select is(pg_temp.act(pg_temp.intent(165,'PICK_UP',44,32,terms=>pg_temp.link(164,1))),'ACCEPTED','Pick it up');
select is(pg_temp.undo(166,165),'ACCEPTED','Reverse pickup, restoring physical and held counts');
select is(pg_temp.slot(44,32),array[1,0],'Original reservation restored without a duplicate');
select ok((select movement @> jsonb_build_object('restored_allocation_id',pg_temp.b(164),
    'closed_allocation_id',pg_temp.b(165),'allocation_revision_after',3,'closed_allocation_revision_after',2)
    from public.inventory_operations where id=pg_temp.b(166)),
  'A compensation receipt identifies both allocation legs for offline reconciliation');
select is(pg_temp.undo(167,164),'STALE_REVISION','A restored allocation has a new revision');
select is(pg_temp.act(pg_temp.intent(168,'RELEASE',44,32,terms=>pg_temp.link(164,3))),'ACCEPTED','Release restored reservation');

-- A rejected provisional find cannot create a catalogue entry. Later space
-- must not convert a replay into a new count or change the prior refusal.
select is(pg_temp.act(pg_temp.intent(170,'COUNT',45,31,terms=>
  '{"source_revision":0,"expected":0,"observed":1,"reason":"unknown","label":"Loose bottle"}')),
  'LOCATION_FULL','A new label also checks the destination');
select public.set_bottle_limits(pg_temp.b(31),null,null);
select is(pg_temp.act(pg_temp.intent(170,'COUNT',45,31,terms=>
  '{"source_revision":0,"expected":0,"observed":1,"reason":"unknown","label":"Loose bottle"}')),
  'LOCATION_FULL','The failed label retains a durable refusal');
select ok(not exists(select from public.wines where id=pg_temp.b(45)),'No provisional wine leaked from a failed count');
select is(pg_temp.act(pg_temp.intent(171,'COUNT',45,31,terms=>
  '{"source_revision":0,"expected":0,"observed":1,"reason":"unknown","label":"Loose bottle"}')),
  'ACCEPTED','Resolve the count to a separate private label without a purchase');
select is(public.get_library_link(pg_temp.b(45))->>'status','deferred','The provisional label remains private');
select is((select count(*) from public.inventory_operations where wine_id=pg_temp.b(45) and operation_type='ADD'),
  0::bigint,'No purchase for the provisional label');

-- Explicit stop, altered request and lost reply. The original owner can
-- settle the local queue independently of later stock events.
select is(public.stop_inventory_upload(pg_temp.b(180),pg_temp.intent(180,'HOLD',45,31,terms=>'{"source_revision":1}'))->>'status',
  'STOPPED','Stop before processing');
select is(pg_temp.act(pg_temp.intent(180,'HOLD',45,31,terms=>'{"source_revision":1}')),
  'USER_CANCELLED','A stopped action cannot reach stock');
select throws_ok($$ select pg_temp.act(pg_temp.intent(180,'HOLD',45,31,terms=>'{"source_revision":2}')) $$,
  '22023',null,'Stopped payloads are immutable');
select is(pg_temp.act(pg_temp.intent(181,'TAKE_OUT',45,31,terms=>
  jsonb_build_object('source_revision',1,'dependencies',jsonb_build_array(pg_temp.b(180))))),
  'DEPENDENCY_FAILED','An explicitly stopped predecessor blocks the dependent work');
select is(pg_temp.act(pg_temp.intent(182,'TAKE_OUT',46,31,terms=>
  jsonb_build_object('dependencies',jsonb_build_array(pg_temp.b(181)),'add_id',pg_temp.b(181)))),
  'DEPENDENCY_FAILED','An unavailable provisional identity cannot redirect the dependent work');
select is(public.stop_inventory_upload(pg_temp.b(182),pg_temp.intent(182,'TAKE_OUT',46,31,terms=>
  jsonb_build_object('dependencies',jsonb_build_array(pg_temp.b(181)),'add_id',pg_temp.b(181))))->>'status',
  'REJECTED','The private refusal survives a subsequent stop');
select is(public.stop_inventory_upload(pg_temp.b(101),pg_temp.intent(101,'TAKE_OUT',40,30,terms=>
  '{"source_revision":4}')||'{"wine_label":"Updated text"}')->>'status',
  'ACCEPTED','Stop after a lost response retrieves the receipt and leaves stock alone');
select throws_ok($$ select public.stop_inventory_upload(pg_temp.b(101),pg_temp.intent(101,'TAKE_OUT',40,30,
  terms=>'{"source_revision":7}')) $$,'22023',null,'Stop cannot acknowledge a different payload');

-- An offline ADD may resolve to a previously known wine. The queue sends
-- the original provisional ID and the exact operation, never a fuzzy match.
select is((select operation_status from public.apply_contextual_inventory_add(pg_temp.b(190),pg_temp.b(10),
  pg_temp.b(12),pg_temp.b(46),'Wilson','Moor',null,'rose',null,null,375,pg_temp.b(30),1,
  '2026-11-18T16:21:00Z',null)),'ACCEPTED','Accept a provisional ADD for an existing identity');
-- The device knows the ADD, but cannot predict a revision at the
-- canonical destination. Only the original variant and writer may stand in.
create function pg_temp.child(key int) returns jsonb language sql stable as $$
  select pg_temp.intent(key,'TAKE_OUT',46,30,terms=>jsonb_build_object(
    'dependencies',jsonb_build_array(pg_temp.b(190)),'add_id',pg_temp.b(190)))
$$;
savepoint changed;
select is(public.update_wine_catalog(pg_temp.b(41),'Wilson','Moor',null,'rose',null,null,750),
  pg_temp.b(41),'The owner can edit the format before preparation');
select is(pg_temp.act(pg_temp.child(250)),'WINE_CHANGED','A provisional reference cannot silently follow another format');
select is(pg_temp.slot(41,30),array[1,1],'The rejected preparation keeps all physical and free units');
select ok(not exists(select from public.bottle_allocations where id=pg_temp.b(250)),'No allocation for an edited label');
select is(public.update_wine_catalog(pg_temp.b(41),'Wilson','Moor',null,'rose',null,null,375),
  pg_temp.b(41),'Restore the label');
select is(pg_temp.act(pg_temp.child(250)),'WINE_CHANGED','Restoring the format cannot rewrite a refusal');
select is(pg_temp.act(pg_temp.child(251)),'STALE_REVISION','A changed and restored position needs a new review');
select is(public.update_wine_catalog(pg_temp.b(41),'Wilson','Moor',2019,'rose',null,null,375),
  pg_temp.b(41),'The owner can set a vintage');
select is(pg_temp.act(pg_temp.child(252)),'WINE_CHANGED','The original undated ADD does not follow a vintage');
select is(public.update_wine_catalog(pg_temp.b(41),'Wilson','Moor',null,'white',null,null,375),
  pg_temp.b(41),'Edit only the original color');
select is(pg_temp.act(pg_temp.child(253)),'WINE_CHANGED','The provisional action also checks color');
rollback to changed;
select is(pg_temp.legacy(254,'REMOVE',41,30,null),'ACCEPTED','A different action takes the new bottle');
select is(pg_temp.legacy(255,'ADD',41,null,30),'ACCEPTED','Replace it with one identical unit');
select is(pg_temp.act(pg_temp.child(256)),'STALE_REVISION','An old ADD cannot claim an unrelated replacement');
rollback to changed;
release savepoint changed;
select is(pg_temp.act(pg_temp.intent(191,'TAKE_OUT',46,30,terms=>jsonb_build_object(
  'dependencies',jsonb_build_array(pg_temp.b(190)),'add_id',pg_temp.b(190)))),
  'ACCEPTED','Follow only the accepted ADD resolution');
select is((select wine_id from public.bottle_allocations where id=pg_temp.b(191)),pg_temp.b(41),
  'No duplicate or sibling identity');
select is(pg_temp.act(pg_temp.intent(192,'RETURN',46,30,1,30,terms=>pg_temp.link(191,1)||jsonb_build_object(
  'dependencies',jsonb_build_array(pg_temp.b(190),pg_temp.b(191)),'add_id',pg_temp.b(190)))),
  'ACCEPTED','Queue a return from that same provisional reference');
select is(pg_temp.slot(41,30),array[1,1],'Exactly one available after the chain');
select is(pg_temp.act(pg_temp.intent(193,'TAKE_OUT',47,30,terms=>jsonb_build_object(
  'dependencies',jsonb_build_array(pg_temp.b(190)),'add_id',pg_temp.b(190)))),
  'DEPENDENCY_FAILED','Another provisional label cannot borrow the resolved ID');
select is((select operation_status from public.apply_contextual_inventory_add(pg_temp.b(194),pg_temp.b(10),
  pg_temp.b(12),pg_temp.b(48),'To identify','Anonymous label',null,'other',null,null,750,pg_temp.b(34),2,
  '2026-11-18T16:21:00Z','{"deferred":true}')),'ACCEPTED','Confirm a new private label');
select is(pg_temp.act(pg_temp.intent(195,'TAKE_OUT',48,34,2,terms=>jsonb_build_object(
  'dependencies',jsonb_build_array(pg_temp.b(194)),'add_id',pg_temp.b(194)))),
  'ACCEPTED','The deferred label can be prepared');
select is(public.archive_location(pg_temp.b(34)),pg_temp.b(34),'An empty remembered origin may be archived');
select is(pg_temp.act(pg_temp.intent(196,'RETURN',48,34,1,34,terms=>pg_temp.link(195,1))),
  'INACTIVE_LOCATION','The inactive return slot cannot be used');
select is(pg_temp.act(pg_temp.intent(197,'RETURN',48,34,1,32,terms=>pg_temp.link(195,1))),
  'ACCEPTED','An archived origin does not strand off-rack bottles');
select is(public.get_library_link(pg_temp.b(48))->>'status','deferred','Changing positions does not publish private knowledge');
select throws_ok($$ select pg_temp.act(pg_temp.intent(198,'RETURN',48,34,1,35,terms=>pg_temp.link(195,2))) $$,
  '22023',null,'No return to a different household');
select throws_ok($$ select pg_temp.act(pg_temp.intent(199,'MOVE',40,32,1,32,terms=>'{"source_revision":4}')) $$,
  '22023',null,'A self move has no effect');
select throws_ok($$ select pg_temp.legacy(162,'REMOVE',44,32,null) $$,'22023',null,
  'An older client cannot reinterpret an allocated request ID');

select is(pg_temp.act(pg_temp.intent(205,'HOLD',41,30,terms=>jsonb_build_object(
  'dependencies',jsonb_build_array(pg_temp.b(190))))),'STALE_REVISION',
  'An arbitrary old receipt cannot replace the expected position revision');
select is(pg_temp.act(pg_temp.intent(206,'TAKE_OUT',45,31,terms=>'{"source_revision":1}')),
  'ACCEPTED','Take out the separately counted bottle');
select is(pg_temp.act(pg_temp.intent(207,'REMOVE',45,31,reason=>'GIFTED',terms=>pg_temp.link(206,1))),
  'ACCEPTED','Resolve the allocation off the rack');
-- Save the same device's two observations before any edits. Do not fetch
-- a new stamp at submission time, even if the same wine UUID still exists.
select is(pg_temp.slot(45,32),array[0,0],'No prior balance at this position');
select ok(not exists(select from public.holdings where wine_id=pg_temp.b(45) and location_id=pg_temp.b(32)),
  'There has never been a position for this wine and rack');
do $$begin
  perform set_config('test.absent',pg_temp.intent(310,'COUNT',45,32,terms=>
    '{"source_revision":0,"expected":0,"observed":1,"reason":"unknown"}')::text,true);
  perform set_config('test.zero',pg_temp.intent(311,'COUNT',45,31,terms=>
    '{"source_revision":2,"expected":0,"observed":1,"reason":"unknown"}')::text,true);
end$$;
reset role;
update public.wines set format_ml=375 where id=pg_temp.b(45);
set local role authenticated;
select is(pg_temp.act(current_setting('test.absent')::jsonb),'WINE_CHANGED','Refuse a count after a format edit without a prior position');
select is(pg_temp.act(current_setting('test.zero')::jsonb),'WINE_CHANGED','Also refuse a stale count with an existing zero balance');
select is(pg_temp.slot(45,32),array[0,0],'No wrong-format bottle introduced');
select is(pg_temp.act(current_setting('test.absent')::jsonb),'WINE_CHANGED','Offline retry replays the original refusal');
select throws_ok($$ select pg_temp.act(pg_temp.intent(310,'COUNT',45,32,terms=>
  '{"source_revision":0,"expected":0,"observed":1,"reason":"unknown"}')) $$,
  '22023',null,'Retry cannot replace the original stamp with an updated one');
select is(pg_temp.undo(208,207),'WINE_CHANGED','An off-rack exit cannot be restored to an edited variant');
select is(pg_temp.act(pg_temp.intent(209,'COUNT',45,31,terms=>
  '{"source_revision":2,"expected":0,"observed":1,"reason":"unknown"}')),'STALE_REVISION',
  'Changing the wine variant also invalidates a zero-stock count preview');
select is(pg_temp.slot(45,31),array[0,0],'Editing the variant did not change quantity');

-- An accepted recheck of this undated wine remains replayable.
select is(pg_temp.act(pg_temp.intent(312,'COUNT',45,32,terms=>
  '{"source_revision":0,"expected":0,"observed":1,"reason":"unknown"}') #- '{movement,reviewed_identity}'),
  'WINE_CHANGED','An old queued count without identity must be rechecked');
do $$begin
  perform set_config('test.current',pg_temp.intent(313,'COUNT',45,32,terms=>
    '{"source_revision":0,"expected":0,"observed":1,"reason":"unknown"}')::text,true);
end$$;
select is(pg_temp.act(current_setting('test.current')::jsonb),'ACCEPTED','Fresh count works for an undated wine without a prior row');
reset role;
update public.wines set vintage=2010 where id=pg_temp.b(45);
set local role authenticated;
select is(pg_temp.act(current_setting('test.current')::jsonb),'ACCEPTED','An accepted request keeps its receipt after an edit');
select is(pg_temp.slot(45,32),array[1,1],'Receipt replay does not apply the count twice');
select is(pg_temp.act(current_setting('test.absent')::jsonb),'WINE_CHANGED','The original refusal survives an unrelated success');

-- Each field can change independently while an offline request is waiting.
-- Neither a rack without a row nor a paired discrepancy may change wine.
reset role;
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml)
  select pg_temp.b(i),pg_temp.b(10),'Cedar Valley','Gravel '||i,2019,'white',750
  from generate_series(401,407) i;
insert into public.holdings(household_id,wine_id,location_id,quantity,revision)
  select pg_temp.b(10),pg_temp.b(i),pg_temp.b(32),1,7 from generate_series(401,407) i;
create temp table queued_counts as
  select i,pg_temp.intent(i+100,'COUNT',i,31,terms=>
    '{"source_revision":0,"expected":0,"observed":1,"reason":"unknown"}') as adjustment,
    pg_temp.intent(i+200,'MOVE',i,32,1,31,terms=>'{"source_revision":7,"destination_revision":0}') as paired
  from generate_series(401,407) i;
grant select on queued_counts to authenticated;
update public.wines set vintage=null where id=pg_temp.b(401);
update public.wines set color='red' where id=pg_temp.b(402);
update public.wines set format_ml=375 where id=pg_temp.b(403);
update public.wines set producer='Other Valley' where id=pg_temp.b(404);
update public.wines set cuvee='Clay' where id=pg_temp.b(405);
update public.wines set appellation='West Point' where id=pg_temp.b(406);
update public.wines set area='High Ridge' where id=pg_temp.b(407);
set local role authenticated;
select is(pg_temp.act(adjustment),'WINE_CHANGED','No stale count at an absent rack for wine '||i) from queued_counts;
select is(pg_temp.act(paired),'WINE_CHANGED','No stale transfer from paired counts for wine '||i) from queued_counts;
select ok((select count(*)=7 and sum(h.quantity)=7 and bool_and(h.location_id=pg_temp.b(32))
  from public.holdings h join queued_counts q on h.wine_id=pg_temp.b(q.i)),
  'Both legs of every changed observation stay intact');
set local request.jwt.claim.sub='cb735000-fa21-4000-8100-000000000002';
select is((select quantity from public.bottle_allocations where id=pg_temp.b(195)),1,'A member sees the remaining bottle');
select throws_ok($$ select pg_temp.act(pg_temp.intent(201,'RETURN',48,34,1,32,terms=>pg_temp.link(195,2))) $$,
  '42501',null,'Members cannot act on an allocation');
select throws_ok($$ select public.set_bottle_limits(pg_temp.b(30),5,null) $$,'42501',null,
  'Only an owner may configure limits');
select ok(not has_table_privilege('authenticated','public.bottle_allocations','update')
  and not has_table_privilege('authenticated','private.bottle_intents','select')
  and not has_function_privilege('authenticated','private.apply_bottle_transition(public.inventory_operations)','execute')
  and not has_function_privilege('anon','public.apply_bottle_movement(jsonb)','execute')
  and has_table_privilege('powersync_role','public.bottle_allocations','select')
  and not has_table_privilege('powersync_role','private.bottle_intents','select'),
  'Browser and sync permissions are read-only and exclude the private intent store');
select ok(not exists(select from pg_publication where pubname='powersync')
   or exists(select from pg_publication_tables where pubname='powersync' and schemaname='public' and tablename='bottle_allocations'),
   'The PowerSync publication includes the allocation lifecycle');
set local request.jwt.claim.sub='cb735000-fa21-4000-8100-000000000003';
select is((select count(*) from public.bottle_allocations),0::bigint,'Other household cannot see allocations');
reset role;
select throws_ok($$ update public.wines set color='red' where id=pg_temp.b(48) $$,'22023',null,
  'A new variant cannot replace a wine while it is away');
update public.devices set revoked_at=clock_timestamp() where id=pg_temp.b(12);
set local request.jwt.claim.sub='cb735000-fa21-4000-8100-000000000001';
set local role authenticated;
select throws_ok($$ select pg_temp.act(pg_temp.intent(202,'RETURN',48,34,1,32,terms=>pg_temp.link(195,2))) $$,
  '42501',null,'A revoked registration cannot upload an old queued action');
select is(pg_temp.act(pg_temp.intent(197,'RETURN',48,34,1,32,terms=>pg_temp.link(195,1))),
  'ACCEPTED','An existing receipt is replayable without another debit');
select is((select quantity from public.bottle_allocations where id=pg_temp.b(195)),1,'Revocation preserves the outstanding bottle');
reset role;
select * from finish();
rollback;
