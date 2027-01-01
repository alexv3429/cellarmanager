begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select plan(5);
\ir ../fixtures/synthetic_model_support.inc
\ir ../fixtures/storage_placement_worker.inc
select pg_temp.setup_placement_worker('service', p_priority => true);

update public.enrichment_demands set requested_at='1900-01-01' where household_id='af100000-0000-4000-8000-000000000010' and capability='maturity';
select public.enqueue_maturity_enrichment_jobs(100);
update public.enrichment_jobs set created_at='1900-01-01' where household_id='af100000-0000-4000-8000-000000000010' and capability='maturity' and job_status='queued';
select public.process_maturity_enrichment_jobs('synthetic-priority-placement',100);
select pg_temp.authorize_synthetic_model_support('af100000-0000-4000-8000-000000000010');

select is((select maturity_state from placement_worker_result),'priority','The wine is just past its optimum');
select is((select destination from placement_worker_result),'service','Priority targets service');
select is((select requested from placement_worker_result),2,'Priority requests both bottles');
select is(private.storage_destination_can_fit('af100000-0000-4000-8000-000000000020','service',1),true,
 'The service position is empty and compatible with one bottle');
select is((select possible from placement_worker_result),false,'One available position cannot fit the requested two bottles');
select * from finish();
rollback;
