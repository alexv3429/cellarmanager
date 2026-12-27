begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
\ir ../fixtures/synthetic_model_support.inc
-- Fresh installs may have no active knowledge. Preserve any existing active
-- version; install the synthetic test baseline only when none exists.
do $$begin
 if not exists(select 1 from public.enrichment_knowledge_versions where status='active') then
  perform public.install_expanded_maturity_knowledge();
 end if;
end$$;
insert into auth.users(id,email) values ('af100000-0000-4000-8000-000000000001','placement-review@example.test');
insert into public.households(id,name) values('af100000-0000-4000-8000-000000000010','Synthetic placement review');
insert into public.household_members(household_id,user_id,role) values('af100000-0000-4000-8000-000000000010','af100000-0000-4000-8000-000000000001','owner');
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml,appellation) values
 ('af100000-0000-4000-8000-000000000020','af100000-0000-4000-8000-000000000010','Synthetic Cloud','White Ledger',(extract(year from current_date)::integer-7),'white',750,'Bourgogne'),
 ('af100000-0000-4000-8000-000000000021','af100000-0000-4000-8000-000000000010','Synthetic Cloud','Other',(extract(year from current_date)::integer-6),'white',750,'Bourgogne');
insert into public.cellars(id,household_id,name) values('af100000-0000-4000-8000-000000000030','af100000-0000-4000-8000-000000000010','Synthetic');
insert into public.locations(id,household_id,cellar_id,code,storage_purpose,hard_capacity,allowed_formats_ml) values
 ('af100000-0000-4000-8000-000000000040','af100000-0000-4000-8000-000000000010','af100000-0000-4000-8000-000000000030','A','aging',null,null),
 ('af100000-0000-4000-8000-000000000041','af100000-0000-4000-8000-000000000010','af100000-0000-4000-8000-000000000030','M','mixed',1,array[750]);
insert into public.holdings(household_id,wine_id,location_id,quantity) values
 ('af100000-0000-4000-8000-000000000010','af100000-0000-4000-8000-000000000020','af100000-0000-4000-8000-000000000040',2);

update public.enrichment_demands set requested_at='1900-01-01' where household_id='af100000-0000-4000-8000-000000000010' and capability='maturity';
select public.enqueue_maturity_enrichment_jobs(100);
update public.enrichment_jobs set created_at='1900-01-01' where household_id='af100000-0000-4000-8000-000000000010' and capability='maturity' and job_status='queued';
select public.process_maturity_enrichment_jobs('synthetic-mixed-placement',100);
select pg_temp.authorize_synthetic_model_support('af100000-0000-4000-8000-000000000010');
select is((select recommendation#>>'{move,possible}' from public.wine_enrichment_projections
 where wine_id='af100000-0000-4000-8000-000000000020' and projection_type='storage' and status='current'),
 'true','The flat worker recognizes an empty compatible mixed location');
insert into public.devices(id,household_id,user_id,name) values
 ('af100000-0000-4000-8000-000000000050','af100000-0000-4000-8000-000000000010','af100000-0000-4000-8000-000000000001','Synthetic device');
set local request.jwt.claim.sub='af100000-0000-4000-8000-000000000001';
set local role authenticated;
select is((select operation_status from public.apply_bottle_movement(jsonb_build_object(
 'id','af100000-0000-4000-8000-000000000060','household_id','af100000-0000-4000-8000-000000000010',
 'user_id','af100000-0000-4000-8000-000000000001','device_id','af100000-0000-4000-8000-000000000050',
 'operation_type','MOVE','wine_id','af100000-0000-4000-8000-000000000020',
 'source_location_id','af100000-0000-4000-8000-000000000040','destination_location_id','af100000-0000-4000-8000-000000000041',
 'quantity',1,'created_at_client',now(),'movement',jsonb_build_object('source_revision',0)))),'ACCEPTED',
 'The actual stock operation moves one bottle into mixed storage');
reset role;
select public.enqueue_maturity_enrichment_jobs(100);
update public.enrichment_jobs set created_at='1900-01-01' where household_id='af100000-0000-4000-8000-000000000010' and capability='maturity' and job_status='queued';
select public.process_maturity_enrichment_jobs('synthetic-mixed-placement-after',100);
select pg_temp.authorize_synthetic_model_support('af100000-0000-4000-8000-000000000010');
select is((select recommendation#>>'{current,service_bottles}' from public.wine_enrichment_projections
 where wine_id='af100000-0000-4000-8000-000000000020' and projection_type='storage' and status='current'),
 '1','The refreshed flat worker counts a mixed bottle toward service');
select is((select recommendation#>>'{move,needed}' from public.wine_enrichment_projections
 where wine_id='af100000-0000-4000-8000-000000000020' and projection_type='storage' and status='current'),
 'false','The refreshed flat worker does not ask for a redundant move');
select * from finish();
rollback;
