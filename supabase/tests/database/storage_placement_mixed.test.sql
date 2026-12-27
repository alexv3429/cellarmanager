begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
insert into auth.users(id,email) values ('be100000-0000-4000-8000-000000000001','mixed-review@example.test');
insert into public.households(id,name) values('be100000-0000-4000-8000-000000000010','Synthetic mixed review');
insert into public.household_members(household_id,user_id,role) values('be100000-0000-4000-8000-000000000010','be100000-0000-4000-8000-000000000001','owner');
insert into public.devices(id,household_id,user_id,name) values('be100000-0000-4000-8000-000000000050','be100000-0000-4000-8000-000000000010','be100000-0000-4000-8000-000000000001','Synthetic device');
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml) values
 ('be100000-0000-4000-8000-000000000020','be100000-0000-4000-8000-000000000010','Synthetic Grove','Review',2019,'white',750),
 ('be100000-0000-4000-8000-000000000021','be100000-0000-4000-8000-000000000010','Synthetic Grove','Other',2020,'white',750);
insert into public.cellars(id,household_id,name) values('be100000-0000-4000-8000-000000000030','be100000-0000-4000-8000-000000000010','Synthetic');
insert into public.locations(id,household_id,cellar_id,code,storage_purpose,hard_capacity,allowed_formats_ml) values
 ('be100000-0000-4000-8000-000000000040','be100000-0000-4000-8000-000000000010','be100000-0000-4000-8000-000000000030','A','aging',null,null),
 ('be100000-0000-4000-8000-000000000041','be100000-0000-4000-8000-000000000010','be100000-0000-4000-8000-000000000030','M','mixed',1,array[750]);
insert into public.holdings(household_id,wine_id,location_id,quantity,revision) values
 ('be100000-0000-4000-8000-000000000010','be100000-0000-4000-8000-000000000020','be100000-0000-4000-8000-000000000040',2,1);
select set_config('request.jwt.claim.sub','be100000-0000-4000-8000-000000000001',true);

select is(private.hierarchical_storage_recommendation('be100000-0000-4000-8000-000000000020','ready')#>>'{move,possible}','true',
 'A compatible mixed destination can satisfy the hierarchical recommendation');
select is(private.library_place_for_decision('be100000-0000-4000-8000-000000000020','{"state":"ready"}')#>>'{move,possible}','true',
 'The editorial decision recognizes the same mixed destination');
select set_config('test.empty_fingerprint',(select private.maturity_enrichment_input_fingerprint(w) from public.wines w where id='be100000-0000-4000-8000-000000000020'),true);
savepoint before_move;
set local role authenticated;
select is((select operation_status from public.apply_bottle_movement(jsonb_build_object(
 'id','be100000-0000-4000-8000-000000000060','household_id','be100000-0000-4000-8000-000000000010',
 'user_id','be100000-0000-4000-8000-000000000001','device_id','be100000-0000-4000-8000-000000000050',
 'operation_type','MOVE','wine_id','be100000-0000-4000-8000-000000000020',
 'source_location_id','be100000-0000-4000-8000-000000000040','destination_location_id','be100000-0000-4000-8000-000000000041',
 'quantity',1,'created_at_client','2026-12-01T10:00:00Z','movement',jsonb_build_object('source_revision',1)))),
 'ACCEPTED','The actual inventory operation accepts a compatible mixed destination');
reset role;
select is(private.hierarchical_storage_recommendation('be100000-0000-4000-8000-000000000020','ready')#>>'{current,service_bottles}','1',
 'The hierarchical model counts a mixed bottle toward service');
select is(private.library_place_for_decision('be100000-0000-4000-8000-000000000020','{"state":"ready"}')#>>'{current,service_bottles}','1',
 'The editorial decision agrees on mixed service stock');
select is(private.hierarchical_storage_recommendation('be100000-0000-4000-8000-000000000020','ready')#>>'{move,needed}','false',
 'No further move is needed after the actual partial transfer');
select is((select sum(quantity) from public.holdings where wine_id='be100000-0000-4000-8000-000000000020'),2::bigint,
 'The partial move conserves both bottles');
rollback to savepoint before_move;
update public.locations set allowed_formats_ml=array[1500] where id='be100000-0000-4000-8000-000000000041';
select is(private.storage_destination_can_fit('be100000-0000-4000-8000-000000000020','service',1),false,
 'A mixed location with an incompatible format is blocked');
select isnt((select private.maturity_enrichment_input_fingerprint(w) from public.wines w where id='be100000-0000-4000-8000-000000000020'),
 current_setting('test.empty_fingerprint'),'A mixed destination format change invalidates storage advice');
update public.locations set allowed_formats_ml=array[750] where id='be100000-0000-4000-8000-000000000041';
insert into public.holdings(household_id,wine_id,location_id,quantity) values
 ('be100000-0000-4000-8000-000000000010','be100000-0000-4000-8000-000000000021','be100000-0000-4000-8000-000000000041',1);
select is(private.storage_destination_can_fit('be100000-0000-4000-8000-000000000020','service',1),false,
 'A full mixed location remains blocked');
select isnt((select private.maturity_enrichment_input_fingerprint(w) from public.wines w where id='be100000-0000-4000-8000-000000000020'),
 current_setting('test.empty_fingerprint'),'Another wine filling mixed storage invalidates the advice');
select * from finish();
rollback;
