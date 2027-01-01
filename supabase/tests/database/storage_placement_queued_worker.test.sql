begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
\ir ../fixtures/synthetic_model_support.inc
\ir ../fixtures/storage_placement_worker.inc
select pg_temp.setup_placement_worker('service');

-- Queue the first job against an empty destination, then make that input stale.
update public.enrichment_demands set requested_at='1900-01-01' where household_id='af100000-0000-4000-8000-000000000010' and capability='maturity';
select public.enqueue_maturity_enrichment_jobs(100);
create temp table queued_before as select id,input_fingerprint from public.enrichment_jobs
 where wine_id='af100000-0000-4000-8000-000000000020' and capability='maturity' and job_status='queued';
select is((select count(*) from queued_before),1::bigint,'One synthetic placement job was queued against the old destination');
select is(private.storage_destination_can_fit('af100000-0000-4000-8000-000000000020','service',1),true,
 'The queued job starts with enough space for its one-bottle move');
insert into public.holdings(household_id,wine_id,location_id,quantity) values
 ('af100000-0000-4000-8000-000000000010','af100000-0000-4000-8000-000000000021','af100000-0000-4000-8000-000000000041',1);
select public.enqueue_maturity_enrichment_jobs(100);
update public.enrichment_jobs set created_at='1900-01-01' where household_id='af100000-0000-4000-8000-000000000010' and capability='maturity' and job_status='queued';
select public.process_maturity_enrichment_jobs('synthetic-stale-placement',100);
select pg_temp.authorize_synthetic_model_support('af100000-0000-4000-8000-000000000010');
select is((select maturity_state from placement_worker_result),'ready','The worker assesses the wine inside its optimum');
select is((select destination from placement_worker_result),'service','The worker targets service');
select is((select requested from placement_worker_result),1,'The worker requests exactly one bottle before checking capacity');
select is((select j.job_status from public.enrichment_jobs j join queued_before b on b.id=j.id),'cancelled',
 'The stale queued job is cancelled before producing a placement');
select is((select j.last_error_code from public.enrichment_jobs j join queued_before b on b.id=j.id),'stale-maturity-input',
 'The stale job retains its explicit reason');
select is((select p.recommendation#>>'{move,possible}' from public.wine_enrichment_projections p
 join public.wines w on w.id=p.wine_id where p.wine_id='af100000-0000-4000-8000-000000000020' and p.projection_type='storage'
 and p.status='current' and private.maturity_projection_applicable(p.id,w)),'false',
 'The replacement worker reflects the newly full destination');
select * from finish();
rollback;
