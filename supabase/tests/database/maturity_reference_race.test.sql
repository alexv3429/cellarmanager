begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
do $$begin perform public.install_pairing_knowledge(); perform public.install_expanded_pairing_knowledge(); perform public.install_refined_pairing_knowledge(); end$$;
insert into auth.users(id,email) values ('bbd20000-0000-4000-8000-000000000001','reference-race@example.test');
insert into public.households(id,name) values ('bbd20000-0000-4000-8000-000000000010','Synthetic race');
insert into public.household_members(household_id,user_id,role) values ('bbd20000-0000-4000-8000-000000000010','bbd20000-0000-4000-8000-000000000001','owner');
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml,appellation) values
 ('bbd20000-0000-4000-8000-000000000020','bbd20000-0000-4000-8000-000000000010','Synthetic maker','Unknown',2019,'white',750,'Synthetic Blink');
-- This test-only hook changes and restores the same missing reference while
-- the real worker claims the job. The final wine fingerprint is unchanged.
create function pg_temp.blink_reference() returns trigger language plpgsql as $$
begin
 if new.wine_id='bbd20000-0000-4000-8000-000000000020' and new.job_status='leased' then
  insert into public.enrichment_place_aliases(place_id,alias_value)
   select pp.place_id,'Synthetic Blink' from public.enrichment_place_profiles pp
   join public.enrichment_knowledge_versions k on k.id=pp.knowledge_version_id and k.status='active'
   where pp.wine_color='white' order by pp.place_id limit 1;
  delete from public.enrichment_place_aliases where normalized_value=private.normalize_wine_reference_text('Synthetic Blink');
 end if;
 return new;
end $$;
create trigger synthetic_blink after update on public.enrichment_jobs for each row execute function pg_temp.blink_reference();
select throws_ok($$select public.process_maturity_enrichment_jobs('synthetic-reference-race',100)$$,
 '55P03',null,'A transient reference change aborts an otherwise terminal unsupported result');
select is((select demand_status from public.enrichment_demands where wine_id='bbd20000-0000-4000-8000-000000000020' and capability='maturity'),
 'queued','The rolled-back worker preserves its pending demand');
select is((select attempt_count from public.enrichment_demands where wine_id='bbd20000-0000-4000-8000-000000000020' and capability='maturity'),
 0,'The rolled-back worker consumes no attempt');
drop trigger synthetic_blink on public.enrichment_jobs;
do $$begin perform public.process_maturity_enrichment_jobs('synthetic-reference-race',100); end$$;
select is((select demand_status from public.enrichment_demands where wine_id='bbd20000-0000-4000-8000-000000000020' and capability='maturity'),
 'needs-review','A quiet subsequent cycle settles the genuinely unknown reference');
select is((public.process_maturity_enrichment_jobs('synthetic-reference-race',100)->>'processed')::integer,0,
 'The settled unknown reference does not spin');
update public.enrichment_demands set demand_status='queued',last_completed_at=null,last_error_code=null,
 attempt_count=0,next_attempt_at=null where wine_id='bbd20000-0000-4000-8000-000000000020' and capability='maturity';
create function pg_temp.blink_household_preference() returns trigger language plpgsql as $$
begin
 if new.wine_id='bbd20000-0000-4000-8000-000000000020' and new.job_status='leased' then
  insert into public.wine_reference_household_producer_preferences(household_id,source_producer_normalized,source_producer_text,producer_id,decided_by)
   select 'bbd20000-0000-4000-8000-000000000010',private.normalize_wine_reference_text('Synthetic maker'),
    'Synthetic maker',p.id,'bbd20000-0000-4000-8000-000000000001' from public.wine_reference_producers p order by p.id limit 1;
  delete from public.wine_reference_household_producer_preferences where household_id='bbd20000-0000-4000-8000-000000000010'
   and source_producer_normalized=private.normalize_wine_reference_text('Synthetic maker');
 end if;
 return new;
end $$;
create trigger synthetic_household_blink after update on public.enrichment_jobs for each row execute function pg_temp.blink_household_preference();
do $$begin
 perform public.process_maturity_enrichment_jobs('synthetic-household-race',100);
 perform set_config('test.household_race_result','unexpected-success',true);
 exception when lock_not_available or serialization_failure then
  perform set_config('test.household_race_result',sqlstate,true);
end$$;
select ok(current_setting('test.household_race_result') in ('55P03','40001'),
 'A transient household preference change aborts an unsupported result or its obsolete lease');
select is((select demand_status from public.enrichment_demands where wine_id='bbd20000-0000-4000-8000-000000000020' and capability='maturity'),
 'queued','The household-reference race preserves the pending demand');
select is((select attempt_count from public.enrichment_demands where wine_id='bbd20000-0000-4000-8000-000000000020' and capability='maturity'),
 0,'The household-reference race consumes no retry');
drop trigger synthetic_household_blink on public.enrichment_jobs;
do $$begin perform public.process_maturity_enrichment_jobs('synthetic-household-race',100); end$$;
select is((select demand_status from public.enrichment_demands where wine_id='bbd20000-0000-4000-8000-000000000020' and capability='maturity'),
 'needs-review','A quiet subsequent cycle settles the household-scoped case');
select * from finish();
rollback;
