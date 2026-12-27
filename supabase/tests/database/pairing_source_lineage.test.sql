begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
\ir ../fixtures/synthetic_model_support.inc
do $$begin
 perform public.install_pairing_knowledge();
 perform public.install_expanded_pairing_knowledge();
 perform public.install_refined_pairing_knowledge();
end$$;
insert into auth.users(id,email) values ('bb300000-0000-4000-8000-000000000001','lineage-owner@example.test');
insert into public.households(id,name) values ('bb300000-0000-4000-8000-000000000010','Synthetic household');
insert into public.household_members(household_id,user_id,role) values
 ('bb300000-0000-4000-8000-000000000010','bb300000-0000-4000-8000-000000000001','owner');
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml) values
 ('bb300000-0000-4000-8000-000000000041','bb300000-0000-4000-8000-000000000010','Synthetic Vale','Ridge',2020,'white',750);
insert into public.wine_enrichment_projections(id,household_id,wine_id,knowledge_version_id,projection_type,context_key,method,specificity,confidence,input_fingerprint,recommendation)
select 'bb300000-0000-4000-8000-000000000051',w.household_id,w.id,private.enrichment_seed_uuid('knowledge:pairing-v6'),
 'maturity','','curated-inference','region',0.8,private.maturity_enrichment_input_fingerprint(w),
 jsonb_build_object('state','ready','first_trial_year',2024,'best_start_year',2026,'best_end_year',2032,'drink_by_year',2038,
 'traits',jsonb_build_object('body',2,'acidity',4,'tannin',1,'sweetness',0,'alcohol',3,'freshness',4,'savory',3,'concentration',2))
from public.wines w where w.id='bb300000-0000-4000-8000-000000000041';
insert into public.wine_enrichment_projections(id,household_id,wine_id,knowledge_version_id,projection_type,context_key,method,specificity,confidence,input_fingerprint,recommendation)
select 'bb300000-0000-4000-8000-000000000052',w.household_id,w.id,private.enrichment_seed_uuid('knowledge:pairing-v6'),
 'pairing','wine-profile','curated-inference','region',0.8,private.wine_enrichment_input_fingerprint(w),
 jsonb_build_object('kind','wine-profile','wine_color','white','traits',jsonb_build_object(
 'body',5,'acidity',4,'tannin',1,'sweetness',0,'alcohol',3,'freshness',4,'savory',3,'concentration',2))
from public.wines w where w.id='bb300000-0000-4000-8000-000000000041';
do $$begin perform pg_temp.authorize_synthetic_model_support('bb300000-0000-4000-8000-000000000010'); end$$;
update public.enrichment_demands set demand_status='complete',last_completed_at=now()
 where wine_id='bb300000-0000-4000-8000-000000000041' and capability='pairing-profile';
set local request.jwt.claim.sub='bb300000-0000-4000-8000-000000000001';
set local role authenticated;
select is((select count(*) from public.wine_enrichment_projections where id='bb300000-0000-4000-8000-000000000052'),0::bigint,
 'An old profile without provable provenance is withheld');
reset role;
select is((select count(*) from public.wine_enrichment_projections where id='bb300000-0000-4000-8000-000000000052'),1::bigint,
 'The unverified historical profile is preserved');
do $$begin perform public.process_pairing_profile_jobs('synthetic-lineage',100); end$$;
select is((select p.recommendation#>>'{traits,body}' from public.wine_enrichment_projections p
 where p.wine_id='bb300000-0000-4000-8000-000000000041' and p.projection_type='pairing' and p.context_key='wine-profile' and p.status='current'),
 '2','An ordinary worker cycle rebuilds from the current maturity structure');
select is((select s.source_kind from private.pairing_profile_sources s join public.wine_enrichment_projections p on p.id=s.projection_id
 where p.wine_id='bb300000-0000-4000-8000-000000000041' and p.status='current' and p.context_key='wine-profile'),
 'maturity','The actual source is retained privately');
select is((public.process_pairing_profile_jobs('synthetic-lineage',100)->>'processed')::integer,0,'A second ordinary cycle is quiet');
update public.wine_enrichment_projections set recommendation=jsonb_set(recommendation,'{traits,body}','3')
 where id='bb300000-0000-4000-8000-000000000051';
set local role authenticated;
select is((select count(*) from public.wine_enrichment_projections p where p.wine_id='bb300000-0000-4000-8000-000000000041'
 and p.projection_type='pairing' and p.context_key='wine-profile' and p.status='current'),0::bigint,
 'Changed maturity traits immediately invalidate their dependent pairing profile');
reset role;
do $$begin perform public.process_pairing_profile_jobs('synthetic-lineage',100); end$$;
select is((select p.recommendation#>>'{traits,body}' from public.wine_enrichment_projections p
 where p.wine_id='bb300000-0000-4000-8000-000000000041' and p.projection_type='pairing' and p.context_key='wine-profile' and p.status='current'),
 '3','The next ordinary cycle picks up the changed source');
select is((public.process_pairing_profile_jobs('synthetic-lineage',100)->>'processed')::integer,0,'The repaired source does not cause a retry loop');
update public.wine_enrichment_projections set status='superseded'
 where wine_id='bb300000-0000-4000-8000-000000000041' and projection_type='pairing'
   and context_key='wine-profile' and status='current';
update public.enrichment_demands set input_fingerprint=repeat('a',64),demand_status='complete'
 where wine_id='bb300000-0000-4000-8000-000000000041' and capability='pairing-profile';
do $$begin perform public.process_pairing_profile_jobs('synthetic-stale-demand',100); end$$;
select is((select d.input_fingerprint from public.enrichment_demands d where d.wine_id='bb300000-0000-4000-8000-000000000041'
 and d.capability='pairing-profile'),(select private.wine_enrichment_input_fingerprint(w) from public.wines w
 where w.id='bb300000-0000-4000-8000-000000000041'),'Repair refreshes a historical stale demand fingerprint');
select is((public.process_pairing_profile_jobs('synthetic-stale-demand',100)->>'processed')::integer,0,
 'Repair of a stale fingerprint converges without a worker loop');
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml) values
 ('bb300000-0000-4000-8000-000000000042','bb300000-0000-4000-8000-000000000010','Other Synthetic Estate','Bank',2020,'white',750);
do $$begin perform public.enqueue_pairing_profile_jobs(100); end$$;
update public.enrichment_jobs set max_attempts=1 where wine_id='bb300000-0000-4000-8000-000000000042'
 and capability='pairing-profile' and job_status='queued';
do $$begin perform public.process_pairing_profile_jobs('synthetic-failure',100); end$$;
select is((select demand_status from public.enrichment_demands where wine_id='bb300000-0000-4000-8000-000000000042'
 and capability='pairing-profile'),'failed','Exhausting a pending-source retry reaches a terminal state');
select is((public.process_pairing_profile_jobs('synthetic-failure',100)->>'processed')::integer,0,
 'The unchanged failed source does not loop after retry exhaustion');
insert into public.wine_enrichment_projections(household_id,wine_id,knowledge_version_id,projection_type,context_key,method,specificity,confidence,input_fingerprint,recommendation)
select w.household_id,w.id,private.enrichment_seed_uuid('knowledge:pairing-v6'),
 'maturity','','curated-inference','region',0.8,private.maturity_enrichment_input_fingerprint(w),
 jsonb_build_object('state','ready','first_trial_year',2024,'best_start_year',2026,'best_end_year',2032,'drink_by_year',2038,
 'traits',jsonb_build_object('body',1,'acidity',4,'tannin',1,'sweetness',0,'alcohol',3,'freshness',4,'savory',3,'concentration',2))
from public.wines w where w.id='bb300000-0000-4000-8000-000000000042';
do $$begin perform pg_temp.authorize_synthetic_model_support('bb300000-0000-4000-8000-000000000010'); end$$;
do $$begin perform public.process_pairing_profile_jobs('synthetic-failure',100); end$$;
select is((select p.recommendation#>>'{traits,body}' from public.wine_enrichment_projections p
 where p.wine_id='bb300000-0000-4000-8000-000000000042' and p.projection_type='pairing' and p.context_key='wine-profile' and p.status='current'),
 '1','A newly available source wakes a previously failed profile');
reset role;
select * from finish();
rollback;
