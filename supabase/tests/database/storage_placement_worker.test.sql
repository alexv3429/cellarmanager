begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
\ir ../fixtures/synthetic_model_support.inc
\ir ../fixtures/storage_placement_worker.inc
select pg_temp.setup_placement_worker('service');

-- Prioritize only these synthetic demands; unrelated populated jobs remain intact.
update public.enrichment_demands set requested_at='1900-01-01' where household_id='af100000-0000-4000-8000-000000000010' and capability='maturity';
select public.enqueue_maturity_enrichment_jobs(100);
update public.enrichment_jobs set created_at='1900-01-01' where household_id='af100000-0000-4000-8000-000000000010' and capability='maturity';
create temp table claims as select * from public.claim_maturity_enrichment_jobs('synthetic-placement',100,120);
select is((select count(*) from claims where wine_id='af100000-0000-4000-8000-000000000020'),1::bigint,'The actual worker leases the synthetic wine job');
select lives_ok(format('select private.calculate_maturity_projection(%L::uuid)',(select job_id from claims where wine_id='af100000-0000-4000-8000-000000000020')),
 'The actual flat maturity worker completes with a valid placement');
select pg_temp.authorize_synthetic_model_support('af100000-0000-4000-8000-000000000010');
select is((select maturity_state from placement_worker_result),'ready','The worker assesses the wine inside its optimum');
select is((select destination from placement_worker_result),'service','The worker targets service');
select is((select requested from placement_worker_result),1,'The worker requests exactly one bottle before checking capacity');
select is((select recommendation#>>'{move,possible}' from public.wine_enrichment_projections
 where wine_id='af100000-0000-4000-8000-000000000020' and projection_type='storage' and status='current'),
 'true','The stored projection initially has a feasible destination');
insert into public.holdings(household_id,wine_id,location_id,quantity) values
 ('af100000-0000-4000-8000-000000000010','af100000-0000-4000-8000-000000000021','af100000-0000-4000-8000-000000000041',1);
select is((select private.maturity_projection_applicable(p.id,w) from public.wine_enrichment_projections p
 join public.wines w on w.id=p.wine_id where p.wine_id='af100000-0000-4000-8000-000000000020' and p.projection_type='storage' and p.status='current'),
 false,'A different wine filling the destination immediately invalidates the stored placement');
select is((select private.maturity_projection_applicable(p.id,w) from public.wine_enrichment_projections p
 join public.wines w on w.id=p.wine_id where p.wine_id='af100000-0000-4000-8000-000000000020' and p.projection_type='maturity' and p.status='current'),
 true,'The same stock change preserves the independently applicable drinking decision');
select is(private.storage_destination_can_fit('af100000-0000-4000-8000-000000000020','service',1),false,
 'The live destination check rejects the full position');
select * from finish();
rollback;
