begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
insert into auth.users(id,email) values ('ef100000-0000-4000-8000-000000000001','placement-owner@example.test');
insert into public.households(id,name) values('ef100000-0000-4000-8000-000000000010','Synthetic placement');
insert into public.household_members(household_id,user_id,role) values('ef100000-0000-4000-8000-000000000010','ef100000-0000-4000-8000-000000000001','owner');
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml) values
 ('ef100000-0000-4000-8000-000000000020','ef100000-0000-4000-8000-000000000010','Synthetic Ridge','First',2021,'white',750),
 ('ef100000-0000-4000-8000-000000000021','ef100000-0000-4000-8000-000000000010','Synthetic Ridge','Other',2021,'white',750);
insert into public.cellars(id,household_id,name) values('ef100000-0000-4000-8000-000000000030','ef100000-0000-4000-8000-000000000010','Synthetic');
insert into public.locations(id,household_id,cellar_id,code,storage_purpose,hard_capacity,allowed_formats_ml) values
 ('ef100000-0000-4000-8000-000000000040','ef100000-0000-4000-8000-000000000010','ef100000-0000-4000-8000-000000000030','A','aging',null,null),
 ('ef100000-0000-4000-8000-000000000041','ef100000-0000-4000-8000-000000000010','ef100000-0000-4000-8000-000000000030','S','service',1,array[750]);
insert into public.holdings(household_id,wine_id,location_id,quantity) values
 ('ef100000-0000-4000-8000-000000000010','ef100000-0000-4000-8000-000000000020','ef100000-0000-4000-8000-000000000040',2),
 ('ef100000-0000-4000-8000-000000000010','ef100000-0000-4000-8000-000000000021','ef100000-0000-4000-8000-000000000041',1);
select set_config('test.full_fingerprint',(select private.maturity_enrichment_input_fingerprint(w) from public.wines w where id='ef100000-0000-4000-8000-000000000020'),true);
select is(private.hierarchical_storage_recommendation('ef100000-0000-4000-8000-000000000020','ready')#>>'{move,possible}','false','A hard-full destination is not feasible');
select is(private.library_place_for_decision('ef100000-0000-4000-8000-000000000020','{"state":"ready"}')#>>'{move,possible}','false','Editorial placement also blocks a full destination');
select is(private.library_place_for_decision('ef100000-0000-4000-8000-000000000020','{"state":"ready"}')#>>'{move,message}',
 'Check available locations, space and bottle format before moving.','The blocking issue remains visible instead of a move instruction');
delete from public.holdings where wine_id='ef100000-0000-4000-8000-000000000021';
select isnt((select private.maturity_enrichment_input_fingerprint(w) from public.wines w where id='ef100000-0000-4000-8000-000000000020'),
 current_setting('test.full_fingerprint'),'A different wine freeing the destination invalidates stored placement');
select set_config('test.empty_fingerprint',(select private.maturity_enrichment_input_fingerprint(w) from public.wines w where id='ef100000-0000-4000-8000-000000000020'),true);
update public.locations set allowed_formats_ml=array[1500] where id='ef100000-0000-4000-8000-000000000041';
select is(private.hierarchical_storage_recommendation('ef100000-0000-4000-8000-000000000020','ready')#>>'{move,possible}','false','A format-incompatible destination is not feasible');
select is(private.library_place_for_decision('ef100000-0000-4000-8000-000000000020','{"state":"ready"}')#>>'{move,possible}','false','Editorial placement also blocks incompatible formats');
select isnt((select private.maturity_enrichment_input_fingerprint(w) from public.wines w where id='ef100000-0000-4000-8000-000000000020'),
 current_setting('test.empty_fingerprint'),'A destination format edit invalidates stored placement');
update public.locations set allowed_formats_ml=array[750] where id='ef100000-0000-4000-8000-000000000041';
select is(private.hierarchical_storage_recommendation('ef100000-0000-4000-8000-000000000020','ready')#>>'{move,possible}','true','A compatible location with room is feasible');
-- An unrelated location must not requeue every wine when effective capacity
-- is unchanged, including another unlimited location of the same purpose.
update public.locations set hard_capacity=null where id='ef100000-0000-4000-8000-000000000041';
select set_config('test.unlimited_fingerprint',(select private.maturity_enrichment_input_fingerprint(w) from public.wines w where id='ef100000-0000-4000-8000-000000000020'),true);
insert into public.locations(id,household_id,cellar_id,code,storage_purpose) values
 ('ef100000-0000-4000-8000-000000000042','ef100000-0000-4000-8000-000000000010','ef100000-0000-4000-8000-000000000030','X','service');
select is((select private.maturity_enrichment_input_fingerprint(w) from public.wines w where id='ef100000-0000-4000-8000-000000000020'),
 current_setting('test.unlimited_fingerprint'),'Another unlimited compatible position does not change effective capacity');
update public.locations set storage_purpose='overflow' where id='ef100000-0000-4000-8000-000000000042';
select is((select private.maturity_enrichment_input_fingerprint(w) from public.wines w where id='ef100000-0000-4000-8000-000000000020'),
 current_setting('test.unlimited_fingerprint'),'An unrelated overflow location does not invalidate placement');
update public.locations set hard_capacity=1 where id='ef100000-0000-4000-8000-000000000041';
insert into public.devices(id,household_id,user_id,name) values
 ('ef100000-0000-4000-8000-000000000060','ef100000-0000-4000-8000-000000000010','ef100000-0000-4000-8000-000000000001','Synthetic device');
set local request.jwt.claim.sub='ef100000-0000-4000-8000-000000000001';
set local role authenticated;
select is((select operation_status from public.apply_bottle_movement(jsonb_build_object(
 'id','ef100000-0000-4000-8000-000000000070','household_id','ef100000-0000-4000-8000-000000000010',
 'user_id','ef100000-0000-4000-8000-000000000001','device_id','ef100000-0000-4000-8000-000000000060',
 'operation_type','MOVE','wine_id','ef100000-0000-4000-8000-000000000020',
 'source_location_id','ef100000-0000-4000-8000-000000000040','destination_location_id','ef100000-0000-4000-8000-000000000041',
 'quantity',1,'created_at_client',now(),'movement',jsonb_build_object('source_revision',0)))),'ACCEPTED',
 'The actual inventory connector accepts one partial move to the compatible destination');
reset role;
select is((select sum(quantity) from public.holdings where wine_id='ef100000-0000-4000-8000-000000000020'),2::bigint,
 'The partial move conserves owned bottles');
select is(private.library_place_for_decision('ef100000-0000-4000-8000-000000000020','{"state":"ready"}')#>>'{move,needed}','false',
 'After the partial move the updated split placement needs no further movement');
select * from finish();
rollback;
