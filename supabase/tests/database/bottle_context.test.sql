begin;
create extension if not exists pgtap with schema extensions;
select plan(32);

create function pg_temp.bottle_id(n integer) returns uuid language sql immutable as $$
    select ('00000000-0000-4000-8000-' || lpad(n::text,12,'0'))::uuid;
$$;
create function pg_temp.put(n integer, w integer, label text, region text, q integer default 1)
returns text language sql as $$
    select operation_status from public.apply_add_inventory_operation(
        pg_temp.bottle_id(n),pg_temp.bottle_id(100),pg_temp.bottle_id(101),pg_temp.bottle_id(w),
        'Vignes du Crêt','Lisière 1er Cru',2023,'red',label,region,750,pg_temp.bottle_id(121),q,'2026-03-04');
$$;
create function pg_temp.csv_bottle(w integer, label text, region text, quantity integer)
returns bigint language sql as $$
    select imported_bottle_count from public.commit_csv_import(
        pg_temp.bottle_id(82301), pg_temp.bottle_id(100), pg_temp.bottle_id(101),
        jsonb_build_array(jsonb_build_object(
            'record_number',2,'operation_id',pg_temp.bottle_id(82302),'requested_wine_id',pg_temp.bottle_id(w),
            'wine_action','reuse','wine_producer','Vignes du Crêt','wine_cuvee','Lisière Premier Cru',
            'wine_vintage',2023,'wine_format_ml',750,'wine_appellation',label,'wine_area',region,
            'wine_color','red','destination_location_id',case when quantity > 0 then pg_temp.bottle_id(121) end,
            'quantity',quantity)), '2026-03-04');
$$;

create function pg_temp.contextual(n int, w int, selection jsonb)
returns text language sql as $$
    select operation_status from public.apply_contextual_inventory_add(
        pg_temp.bottle_id(n),pg_temp.bottle_id(100),pg_temp.bottle_id(101),pg_temp.bottle_id(w),
        'Vignes du Crêt','Lisière 1er Cru',2023,'red','Haut Lac','Nord',750,pg_temp.bottle_id(122),1,'2026-03-04',selection);
$$;

insert into public.wines(id,household_id,producer,cuvee,vintage,color,appellation,area,format_ml) values
    (pg_temp.bottle_id(82001),pg_temp.bottle_id(100),'Vignes du Cret','Lisière Premier Cru',2023,'red','Haut-Lac','Nord',750);

set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-4000-8000-000000000001';
select is(pg_temp.put(82011,82002,'Haut Lac',null),'ACCEPTED','Spelling variants and partial context are accepted');
select is((select wine_id from public.inventory_operations where id=pg_temp.bottle_id(82011)),pg_temp.bottle_id(82001),
    'The existing bottle is used');
select throws_ok($$select pg_temp.put(82012,82001,'Bas-Lac','Nord')$$,'22023',null,
    'An existing UUID cannot replace the original appellation');
select throws_ok($$select pg_temp.put(82013,82001,'Haut-Lac','Sud')$$,'22023',null,
    'An existing UUID cannot replace the original region');
select is((select count(*) from public.inventory_operations where id in (pg_temp.bottle_id(82012),pg_temp.bottle_id(82013))),
    0::bigint,'Contradictory requests never moved stock');
select is(pg_temp.put(82014,82003,'Bas-Lac','Nord'),'ACCEPTED','A different label can enter separately');
select is((select wine_id from public.inventory_operations where id=pg_temp.bottle_id(82014)),pg_temp.bottle_id(82003),
    'No silent reuse on the old ADD RPC');
select is((select appellation from public.wines where id=pg_temp.bottle_id(82003)),'Bas-Lac','Original geography is preserved');
select is(pg_temp.put(82011,82002,'Haut Lac',null),'ACCEPTED','A lost receipt is replayable even after the catalogue changed');
select is(pg_temp.put(82011,82002,'Haut Lac',null),'ACCEPTED','A second replay is also harmless');
select throws_ok($$select pg_temp.put(82011,82002,'Bas-Lac',null)$$,'22023',null,'Changing geography with the same key is rejected');
select throws_ok($$select pg_temp.put(82011,82002,'Haut Lac',null,2)$$,'22023',null,'Changing quantity with the same key is rejected');
select is((select quantity from public.holdings where wine_id=pg_temp.bottle_id(82001)),1,'Exactly one accepted intention');
select is(pg_temp.put(82015,82004,'Haut Lac',null),'ACCEPTED','A second intentional purchase is accepted');
select is((select quantity from public.holdings where wine_id=pg_temp.bottle_id(82001)),2,'Both purchases are retained');
select throws_ok($$select pg_temp.csv_bottle(82001,'Bas-Lac','Nord',1)$$,'22023',null,'Nonzero import rechecks the supplied label');
select throws_ok($$select pg_temp.csv_bottle(82001,'Haut Lac','Sud',0)$$,'22023',null,'Catalogue-only import rechecks the supplied region');
select is(pg_temp.csv_bottle(82001,'Haut Lac','Nord',1),1::bigint,'The same file with compatible geography can be retried');
select throws_ok($$select pg_temp.contextual(82400,82001,'{"deferred":true}')$$,'22023',null,
    'A private label cannot replace an existing choice');
select is(pg_temp.contextual(82401,82402,'{"deferred":true}'),'ACCEPTED','An uncertain bottle is accepted in private');
select is(pg_temp.contextual(82401,82402,'{"deferred":true}'),'ACCEPTED','Replaying a private label consumes its receipt');
select is((select quantity from public.holdings where wine_id=pg_temp.bottle_id(82402)),1,'The label has its own single bottle');
select is(public.get_library_link(pg_temp.bottle_id(82402))->>'status','deferred','The new label does not inherit advice');
select throws_ok($$select pg_temp.contextual(82401,82402,'{"product_id":"00000000-0000-4000-8000-000000000777","version":"old"}')$$,'22023',null,
    'A different library choice cannot replay the same stock gesture');
select throws_ok($$select pg_temp.contextual(82403,82404,'{"product_id":"00000000-0000-4000-8000-000000000777","version":"v","non_vintage":true}')$$,
    '22023',null,'An explicitly dated bottle cannot claim to be non-vintage');
select throws_ok($$select pg_temp.contextual(82403,82404,'{"deferred":true,"foreign":"not allowed"}')$$,
    '22023',null,'A selection cannot smuggle arbitrary fields');
select is(pg_temp.contextual(82405,82001,'{"product_id":"00000000-0000-4000-8000-000000000777","version":"obsolete"}'),
    'ACCEPTED','A lost common identity cannot discard an offline purchase');
select isnt((select wine_id from public.inventory_operations where id=pg_temp.bottle_id(82405)),pg_temp.bottle_id(82001),
    'An obsolete pick cannot pour new stock into a preselected homonym');
select is(public.get_library_link((select wine_id from public.inventory_operations where id=pg_temp.bottle_id(82405)))->>'status',
    'deferred','A stale common selection becomes a private label');
select is(pg_temp.contextual(82405,82001,'{"product_id":"00000000-0000-4000-8000-000000000777","version":"obsolete"}'),
    'ACCEPTED','The original request still recovers this receipt');
select is((select sum(quantity) from public.holdings where location_id=pg_temp.bottle_id(122)
    and wine_id=(select wine_id from public.inventory_operations where id=pg_temp.bottle_id(82405))),
    1::bigint,'One bottle despite the replay');
set local request.jwt.claim.sub = '00000000-0000-4000-8000-000000000002';
select throws_ok($$select pg_temp.contextual(82403,82404,'{"deferred":true}')$$,
    '42501',null,'Another household cannot submit a private label');

select * from finish();
rollback;
