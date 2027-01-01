begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
\ir ../fixtures/synthetic_model_support.inc
\ir ../fixtures/storage_placement_worker.inc
select pg_temp.setup_placement_worker('mixed');

update public.enrichment_demands set requested_at='1900-01-01' where household_id='af100000-0000-4000-8000-000000000010' and capability='maturity';
select public.enqueue_maturity_enrichment_jobs(100);
update public.enrichment_jobs set created_at='1900-01-01' where household_id='af100000-0000-4000-8000-000000000010' and capability='maturity' and job_status='queued';
select public.process_maturity_enrichment_jobs('synthetic-mixed-placement',100);
select pg_temp.authorize_synthetic_model_support('af100000-0000-4000-8000-000000000010');
select is((select maturity_state from placement_worker_result),'ready','The worker assesses the wine inside its optimum');
select is((select destination from placement_worker_result),'service','The worker targets service');
select is((select requested from placement_worker_result),1,'The worker requests exactly one bottle before checking capacity');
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
select is((select maturity_state from placement_worker_result),'ready','The movement preserves the ready state');
select is((select requested from placement_worker_result),0,'The mixed bottle fulfills the service target');
select is((select recommendation#>>'{current,service_bottles}' from public.wine_enrichment_projections
 where wine_id='af100000-0000-4000-8000-000000000020' and projection_type='storage' and status='current'),
 '1','The refreshed flat worker counts a mixed bottle toward service');
select is((select recommendation#>>'{move,needed}' from public.wine_enrichment_projections
 where wine_id='af100000-0000-4000-8000-000000000020' and projection_type='storage' and status='current'),
 'false','The refreshed flat worker does not ask for a redundant move');
select * from finish();
rollback;
