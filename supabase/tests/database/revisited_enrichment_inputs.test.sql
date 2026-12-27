begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions, pg_catalog;
select no_plan();
do $$begin
 perform public.install_pairing_knowledge();
 perform public.install_expanded_pairing_knowledge();
 perform public.install_refined_pairing_knowledge();
end$$;
insert into auth.users(id,email) values ('bc100000-0000-4000-8000-000000000001','queue-owner@example.test');
insert into public.households(id,name) values ('bc100000-0000-4000-8000-000000000010','Synthetic household');
insert into public.household_members(household_id,user_id,role) values
 ('bc100000-0000-4000-8000-000000000010','bc100000-0000-4000-8000-000000000001','owner');
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml) values
 ('bc100000-0000-4000-8000-000000000020','bc100000-0000-4000-8000-000000000010','Synthetic estate','Ridge',2020,'white',750),
 ('bc100000-0000-4000-8000-000000000021','bc100000-0000-4000-8000-000000000010','Synthetic estate','Hill',2019,'white',750);
-- Emulate a completed old attempt for both capabilities. Re-entering that
-- fingerprint must reactivate the existing IDs instead of stranding demand.
insert into public.enrichment_jobs(id,demand_id,household_id,wine_id,capability,input_fingerprint,knowledge_version_id,job_status,completed_at)
select case d.capability when 'maturity' then 'bc100000-0000-4000-8000-000000000031'::uuid else 'bc100000-0000-4000-8000-000000000032'::uuid end,
 d.id,d.household_id,d.wine_id,d.capability,d.input_fingerprint,k.id,'succeeded',now()
from public.enrichment_demands d cross join public.enrichment_knowledge_versions k
where d.wine_id='bc100000-0000-4000-8000-000000000020' and k.status='active';
select lives_ok($$select public.enqueue_maturity_enrichment_jobs(100)$$,'Maturity enqueue accepts a revisited input');
select lives_ok($$select public.enqueue_pairing_profile_jobs(100)$$,'Pairing enqueue accepts a revisited input');
select is((select job_status from public.enrichment_jobs where id='bc100000-0000-4000-8000-000000000031'),'queued','The prior maturity job is retried using its existing ID');
select is((select job_status from public.enrichment_jobs where id='bc100000-0000-4000-8000-000000000032'),'queued','The prior pairing job is retried using its existing ID');
select is((select count(*) from public.enrichment_jobs where id in ('bc100000-0000-4000-8000-000000000031','bc100000-0000-4000-8000-000000000032')),2::bigint,'Job reuse does not duplicate old IDs');
select lives_ok($$select public.enqueue_maturity_enrichment_jobs(1)$$,'An active prior job does not break another enqueue');
select is((select count(*) from public.enrichment_jobs where wine_id='bc100000-0000-4000-8000-000000000021' and capability='maturity'),1::bigint,'Another queued wine is not starved by an active job');
select * from finish();
rollback;
