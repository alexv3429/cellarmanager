begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions, pg_catalog;
select no_plan();
\ir ../fixtures/synthetic_model_support.inc
do $$begin
 perform public.install_pairing_knowledge();
 perform public.install_expanded_pairing_knowledge();
 perform public.install_refined_pairing_knowledge();
end$$;
insert into auth.users(id,email) values ('bb100000-0000-4000-8000-000000000001','owner-validity@example.test');
insert into public.households(id,name) values ('bb100000-0000-4000-8000-000000000010','Synthetic household');
insert into public.household_members(household_id,user_id,role) values
 ('bb100000-0000-4000-8000-000000000010','bb100000-0000-4000-8000-000000000001','owner');
insert into public.cellars(id,household_id,name) values
 ('bb100000-0000-4000-8000-000000000020','bb100000-0000-4000-8000-000000000010','Synthetic cellar');
insert into public.locations(id,household_id,cellar_id,code,storage_purpose) values
 ('bb100000-0000-4000-8000-000000000030','bb100000-0000-4000-8000-000000000010','bb100000-0000-4000-8000-000000000020','D2','mixed');
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml,area) values
 ('bb100000-0000-4000-8000-000000000041','bb100000-0000-4000-8000-000000000010','Test Hills','Alpha',2019,'white',750,'West'),
 ('bb100000-0000-4000-8000-000000000042','bb100000-0000-4000-8000-000000000010','Test Hills','Beta',2020,'white',750,'West');
insert into public.holdings(household_id,wine_id,location_id,quantity)
select household_id,id,'bb100000-0000-4000-8000-000000000030',2 from public.wines
where household_id='bb100000-0000-4000-8000-000000000010';
insert into public.wine_enrichment_projections(household_id,wine_id,knowledge_version_id,projection_type,context_key,method,specificity,confidence,input_fingerprint,recommendation)
select w.household_id,w.id,private.enrichment_seed_uuid('knowledge:pairing-v6'),'maturity','','curated-inference','region',0.8,
 private.maturity_enrichment_input_fingerprint(w),
 jsonb_build_object('schema_version',1,'state','ready','urgency','ready','reasons','[]'::jsonb,'warnings','[]'::jsonb,
 'first_trial_year',2021,'best_start_year',2023,'best_end_year',2030,'drink_by_year',2035,
 'traits',jsonb_build_object('body',5,'acidity',5,'tannin',5,'sweetness',5,'alcohol',5,'freshness',5,'savory',5,'concentration',5))
from public.wines w where w.household_id='bb100000-0000-4000-8000-000000000010';
insert into public.wine_enrichment_projections(household_id,wine_id,knowledge_version_id,projection_type,context_key,method,specificity,confidence,input_fingerprint,recommendation)
select w.household_id,w.id,private.enrichment_seed_uuid('knowledge:pairing-v6'),'pairing','wine-profile','curated-inference','region',0.8,
 private.wine_enrichment_input_fingerprint(w),jsonb_build_object('wine_color','white','traits',jsonb_build_object('body',2,'acidity',4,'tannin',1,'sweetness',0,'alcohol',3,'freshness',4,'savory',3,'concentration',2))
from public.wines w where w.household_id='bb100000-0000-4000-8000-000000000010';
do $$begin perform pg_temp.authorize_synthetic_model_support('bb100000-0000-4000-8000-000000000010'); end$$;
-- This fixture represents profiles produced from the matching current model.
insert into private.pairing_profile_sources(projection_id,source_kind,source_signature)
select p.id,'maturity',private.maturity_structure_signature(m.id)
from public.wine_enrichment_projections p join public.wine_enrichment_projections m
 on m.household_id=p.household_id and m.wine_id=p.wine_id and m.projection_type='maturity' and m.status='current'
where p.household_id='bb100000-0000-4000-8000-000000000010' and p.projection_type='pairing' and p.context_key='wine-profile';
set local request.jwt.claim.sub='bb100000-0000-4000-8000-000000000001';
set local role authenticated;
select is((public.get_wine_maturity('bb100000-0000-4000-8000-000000000041')#>>'{effective_maturity,first_trial_year}'),'2021','Current model is used before the edit');
select ok(public.get_wine_personal_guidance('bb100000-0000-4000-8000-000000000041')#>'{serving,model}' <> 'null'::jsonb,'Current serving profile is available');
do $$begin perform set_config('test.advice_token',public.library_session('bb100000-0000-4000-8000-000000000010',null)->'maturity_versions'->>'bb100000-0000-4000-8000-000000000041',true); end$$;
select isnt(current_setting('test.advice_token'),'','The loaded advice has a per-wine freshness token');
reset role;
update public.holdings set quantity=quantity-1,revision=revision+1 where wine_id='bb100000-0000-4000-8000-000000000041';
set local role authenticated;
select is((public.get_wine_maturity('bb100000-0000-4000-8000-000000000041')#>>'{effective_maturity,first_trial_year}'),'2021','A stock-only change preserves the applicable window');
select is(public.library_session('bb100000-0000-4000-8000-000000000010',null)->'maturity_versions'->>'bb100000-0000-4000-8000-000000000041',current_setting('test.advice_token'),'A stock-only change does not churn the advice token');
reset role;
update public.wine_enrichment_projections set status='superseded'
 where wine_id='bb100000-0000-4000-8000-000000000041' and projection_type='maturity' and status='current';
insert into public.wine_enrichment_projections(household_id,wine_id,knowledge_version_id,projection_type,context_key,method,specificity,confidence,input_fingerprint,recommendation)
select p.household_id,p.wine_id,p.knowledge_version_id,p.projection_type,p.context_key,p.method,p.specificity,p.confidence,
 private.maturity_enrichment_input_fingerprint(w),p.recommendation
from public.wine_enrichment_projections p join public.wines w on w.id=p.wine_id
where p.wine_id='bb100000-0000-4000-8000-000000000041' and p.projection_type='maturity' and p.status='superseded';
do $$begin perform pg_temp.authorize_synthetic_model_support('bb100000-0000-4000-8000-000000000010'); end$$;
set local role authenticated;
select ok(public.get_wine_personal_guidance('bb100000-0000-4000-8000-000000000041')#>'{serving,model}' <> 'null'::jsonb,
 'An equivalent new maturity projection after a stock change retains serving advice');
select isnt(public.library_session('bb100000-0000-4000-8000-000000000010',null)->'maturity_versions'->>'bb100000-0000-4000-8000-000000000041',
 current_setting('test.advice_token'),'An equivalent replacement refreshes the projection review handle');
select is(public.get_wine_maturity('bb100000-0000-4000-8000-000000000041')#>>'{effective_maturity,first_trial_year}',
 '2021','The equivalent replacement retains the applicable date');
reset role;
update public.wines set vintage=2024 where id='bb100000-0000-4000-8000-000000000041';
set local role authenticated;
select is((public.get_wine_maturity('bb100000-0000-4000-8000-000000000041')#>>'{effective_maturity,first_trial_year}'),null,'Old maturity dates are withheld immediately after an identity change');
select isnt(public.library_session('bb100000-0000-4000-8000-000000000010',null)->'maturity_versions'->>'bb100000-0000-4000-8000-000000000041',current_setting('test.advice_token'),'A changed wine identity invalidates the advice token');
select is((public.get_wine_maturity('bb100000-0000-4000-8000-000000000041')#>>'{projection,id}'),null,'Old raw model details are also withheld');
select is((select count(*) from public.wine_enrichment_projections where wine_id='bb100000-0000-4000-8000-000000000041' and projection_type='maturity'),0::bigint,'An older direct table reader cannot see the stale model');
select is((public.get_wine_personal_guidance('bb100000-0000-4000-8000-000000000041')#>>'{serving,model,method}'),null,'Old serving profile is withheld');
reset role;
do $$begin perform public.process_pairing_profile_jobs('synthetic-pairing-first',100); end$$;
set local role authenticated;
select is((select count(*) from public.wine_enrichment_projections p
 where p.wine_id='bb100000-0000-4000-8000-000000000041' and p.projection_type='pairing'
   and p.context_key='wine-profile' and p.status='current'),0::bigint,
 'A pairing worker running before maturity cannot republish the old traits');
select is((public.get_wine_maturity('bb100000-0000-4000-8000-000000000042')#>>'{effective_maturity,first_trial_year}'),'2021','An unrelated wine keeps its own model');
reset role;
select is((select quantity from public.holdings where wine_id='bb100000-0000-4000-8000-000000000041'),1,'Read checks do not alter the explicit stock change');
insert into public.wine_enrichment_projections(id,household_id,wine_id,knowledge_version_id,projection_type,context_key,method,specificity,confidence,input_fingerprint,recommendation)
select 'bb100000-0000-4000-8000-000000000090',w.household_id,w.id,private.enrichment_seed_uuid('knowledge:pairing-v6'),
 'storage','','curated-inference','region',0.8,private.maturity_enrichment_input_fingerprint(w),'{}'::jsonb
from public.wines w where w.id='bb100000-0000-4000-8000-000000000042';
do $$begin
 perform pg_temp.authorize_synthetic_model_support('bb100000-0000-4000-8000-000000000010');
 perform set_config('test.reservation_identity',(select private.maturity_identity_fingerprint(w) from public.wines w
   where w.id='bb100000-0000-4000-8000-000000000042'),true);
end$$;
update public.holdings set held_quantity=1,revision=revision+1 where wine_id='bb100000-0000-4000-8000-000000000042';
select is((select private.maturity_identity_fingerprint(w) from public.wines w where w.id='bb100000-0000-4000-8000-000000000042'),
 current_setting('test.reservation_identity'),'A reservation leaves the wine maturity identity unchanged');
select ok(not (select private.maturity_projection_applicable('bb100000-0000-4000-8000-000000000090',w) from public.wines w
 where w.id='bb100000-0000-4000-8000-000000000042'),'A reservation immediately invalidates stale storage advice');
select is((select demand_status from public.enrichment_demands where wine_id='bb100000-0000-4000-8000-000000000042'
 and capability='maturity'),'queued','A hold-only change queues refreshed placement');
set local role authenticated;
select is(public.get_wine_maturity('bb100000-0000-4000-8000-000000000042')#>>'{effective_maturity,first_trial_year}',
 '2021','A reservation does not erase the still-applicable maturity window');
reset role;
select * from finish();
rollback;
