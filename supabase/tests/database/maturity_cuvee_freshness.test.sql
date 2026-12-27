begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
do $$begin perform public.install_pairing_knowledge(); perform public.install_expanded_pairing_knowledge(); perform public.install_refined_pairing_knowledge(); end$$;
update public.enrichment_source_policies set status='reviewed',effective_to=current_date,
 terms_checked_on=current_date,evidence_url='https://example.invalid/synthetic-cuvee',display_right='allowed',
 normalized_storage_right='prohibited',raw_payload_storage_right='prohibited',offline_sync_right='allowed',retention_right='allowed',cross_household_reuse_right='allowed'
where id in (select source_policy_id from public.enrichment_evidence where review_status='reviewed' and content_mode='pointer-only');
insert into auth.users(id,email) values ('bbd10000-0000-4000-8000-000000000001','cuvee@example.test');
insert into public.households(id,name) values ('bbd10000-0000-4000-8000-000000000010','Synthetic cuvee');
insert into public.household_members(household_id,user_id,role) values ('bbd10000-0000-4000-8000-000000000010','bbd10000-0000-4000-8000-000000000001','owner');
-- Derive two different reviewed cuvees of one producer at one place, and a
-- separate supported label place; no demonstration producer is selected.
create temp table cuvee_cases as
 with candidates as (
  select cp.profile_id,cp.product_id,cp.place_id,cp.wine_color,p.producer_id,
   row_number() over(partition by p.producer_id,cp.place_id,cp.wine_color order by cp.profile_id) seq,
   count(*) over(partition by p.producer_id,cp.place_id,cp.wine_color) n
  from public.enrichment_cuvee_profiles cp join public.enrichment_knowledge_versions k on k.id=cp.knowledge_version_id and k.status='active'
  join public.wine_reference_products p on p.id=cp.product_id
  join public.enrichment_place_profiles pp on pp.place_id=cp.place_id and pp.knowledge_version_id=cp.knowledge_version_id and pp.wine_color=cp.wine_color
  join public.enrichment_places leaf on leaf.id=cp.place_id where leaf.parent_id is not null
 ) select * from candidates where n>=2 and seq<=2;
select ok((select count(*)>=2 from cuvee_cases),'Fixture has two distinct cuvees sharing a producer and place');
create temp table chosen_cuvees as select * from cuvee_cases
 where (producer_id,place_id,wine_color)=(select producer_id,place_id,wine_color from cuvee_cases order by producer_id,place_id,wine_color limit 1);
create temp table chosen_label as
 select pp.place_id from public.enrichment_place_profiles pp join public.enrichment_knowledge_versions k on k.id=pp.knowledge_version_id and k.status='active'
 join public.enrichment_places root on root.id=pp.place_id and root.parent_id is null
 where pp.wine_color=(select wine_color from chosen_cuvees limit 1) and pp.place_id<>(select place_id from chosen_cuvees limit 1)
 order by pp.place_id limit 1;
insert into public.enrichment_place_aliases(place_id,alias_value) select place_id,'Synthetic Label Province' from chosen_label;
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml,appellation,wine_reference_id,wine_reference_type)
 select 'bbd10000-0000-4000-8000-000000000020','bbd10000-0000-4000-8000-000000000010','Synthetic Maker','Specific',2019,wine_color,750,'Synthetic Label Province',product_id,'product'
 from chosen_cuvees where seq=1;
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml,appellation)
 select 'bbd10000-0000-4000-8000-000000000021','bbd10000-0000-4000-8000-000000000010','Other Synthetic Maker','Control',2019,wine_color,750,'Synthetic Label Province'
 from chosen_cuvees where seq=1;
do $$begin perform public.process_maturity_enrichment_jobs('synthetic-cuvee',100); end$$;
select is((select i.source_place_id from private.maturity_projection_inputs i join public.wine_enrichment_projections p on p.id=i.projection_id
 where p.wine_id='bbd10000-0000-4000-8000-000000000020' and p.projection_type='maturity' and p.status='current'),
 (select place_id from chosen_cuvees where seq=1),'The model binds the cuvee place rather than its distinct label');
select is((select i.source_place_id from private.maturity_projection_inputs i join public.wine_enrichment_projections p on p.id=i.projection_id
 where p.wine_id='bbd10000-0000-4000-8000-000000000020' and p.projection_type='storage' and p.status='current'),
 (select place_id from chosen_cuvees where seq=1),'The storage projection binds that same cuvee place');
set local request.jwt.claim.sub='bbd10000-0000-4000-8000-000000000001'; set local role authenticated;
select is(public.get_wine_maturity('bbd10000-0000-4000-8000-000000000020')->>'effective_source','model_estimate','Cuvee model is initially visible');
select is((select count(*) from public.wine_enrichment_projections where wine_id='bbd10000-0000-4000-8000-000000000020' and projection_type='storage' and status='current'),1::bigint,'Cuvee storage is initially visible');
reset role;
update public.enrichment_places set parent_id=null where id=(select place_id from chosen_cuvees where seq=1);
set local role authenticated;
select isnt(public.get_wine_maturity('bbd10000-0000-4000-8000-000000000020')->>'effective_source','model_estimate','Changed cuvee ancestry hides the old maturity model');
select is((select count(*) from public.wine_enrichment_projections where wine_id='bbd10000-0000-4000-8000-000000000020' and projection_type='storage' and status='current'),0::bigint,'Changed cuvee ancestry hides old storage');
select is(public.get_wine_maturity('bbd10000-0000-4000-8000-000000000021')->>'effective_source','model_estimate','The independent label-place control remains visible');
reset role;
do $$begin perform public.process_maturity_enrichment_jobs('synthetic-cuvee',100); end$$;
set local role authenticated;
select is(public.get_wine_maturity('bbd10000-0000-4000-8000-000000000020')->>'effective_source','model_estimate','The cuvee model recovers after ordinary processing');
select is((select count(*) from public.wine_enrichment_projections where wine_id='bbd10000-0000-4000-8000-000000000020' and projection_type='storage' and status='current'),1::bigint,'Cuvee storage recovers after processing');
reset role;
-- The label lookup is still used by the flat projection writer. Make it
-- temporarily unavailable, then restore it without changing the cuvee.
create temp table saved_label as select * from public.enrichment_place_aliases where normalized_value=private.normalize_wine_reference_text('Synthetic Label Province');
delete from public.enrichment_place_aliases where normalized_value=private.normalize_wine_reference_text('Synthetic Label Province');
do $$begin perform public.process_maturity_enrichment_jobs('synthetic-cuvee',100); end$$;
select is((select demand_status from public.enrichment_demands where wine_id='bbd10000-0000-4000-8000-000000000020' and capability='maturity'),
 'needs-review','A missing label lookup settles instead of guessing');
insert into public.enrichment_place_aliases(id,place_id,alias_value,locale,created_at)
 select id,place_id,alias_value,locale,created_at from saved_label;
do $$begin perform public.process_maturity_enrichment_jobs('synthetic-cuvee',100); end$$;
select is((select demand_status from public.enrichment_demands where wine_id='bbd10000-0000-4000-8000-000000000020' and capability='maturity'),
 'complete','Restoring the flat label lookup wakes the terminal cuvee demand');
set local role authenticated;
select is(public.get_wine_maturity('bbd10000-0000-4000-8000-000000000020')->>'effective_source','model_estimate',
 'The recovered cuvee advice is actually visible');
select is((select count(*) from public.wine_enrichment_projections where wine_id='bbd10000-0000-4000-8000-000000000020' and projection_type='storage' and status='current'),
 1::bigint,'The recovered cuvee storage projection is actually visible');
reset role;
select is((public.process_maturity_enrichment_jobs('synthetic-cuvee',100)->>'processed')::integer,0,
 'The restored label converges without a worker loop');
-- An independent provider identity reaches the first cuvee through one
-- verified alias. A second possible cuvee must immediately invalidate it.
insert into public.wine_reference_entities(id,entity_type) values ('bbd10000-0000-4000-8000-000000000030','product');
insert into public.wine_reference_products(id,producer_id,canonical_name)
 select 'bbd10000-0000-4000-8000-000000000030',producer_id,'Synthetic provider product' from chosen_cuvees where seq=1;
insert into public.wine_reference_aliases(entity_id,entity_type,alias_value,normalized_value,source_name)
 select product_id,'product','Synthetic Relay',private.normalize_wine_reference_text('Synthetic Relay'),'synthetic-test' from chosen_cuvees where seq=1;
insert into public.enrichment_place_aliases(place_id,alias_value) select place_id,'Synthetic Same Place' from chosen_cuvees where seq=1;
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml,appellation,wine_reference_id,wine_reference_type)
 select 'bbd10000-0000-4000-8000-000000000022','bbd10000-0000-4000-8000-000000000010','Synthetic Maker','Synthetic Relay',2019,wine_color,750,'Synthetic Same Place','bbd10000-0000-4000-8000-000000000030','product'
 from chosen_cuvees where seq=1;
do $$begin perform public.process_maturity_enrichment_jobs('synthetic-cuvee',100); end$$;
set local role authenticated;
select is(public.get_wine_maturity('bbd10000-0000-4000-8000-000000000022')->>'effective_source','model_estimate','The unique confirmed-producer alias yields a current model');
reset role;
select ok(exists(select 1 from public.wine_enrichment_projections p join public.wine_enrichment_projection_profiles pl on pl.projection_id=p.id
 where p.wine_id='bbd10000-0000-4000-8000-000000000022' and p.projection_type='maturity' and p.status='current'
 and pl.profile_id=(select profile_id from chosen_cuvees where seq=1)),'The current model used the uniquely matched cuvee profile');
insert into public.wine_reference_aliases(entity_id,entity_type,alias_value,normalized_value,source_name)
 select product_id,'product','Synthetic Relay',private.normalize_wine_reference_text('Synthetic Relay'),'synthetic-test' from chosen_cuvees where seq=2;
set local role authenticated;
select isnt(public.get_wine_maturity('bbd10000-0000-4000-8000-000000000022')->>'effective_source','model_estimate',
 'A second cuvee alias invalidates the old model even when the fallback place is unchanged');
reset role;
do $$begin perform public.process_maturity_enrichment_jobs('synthetic-cuvee',100); end$$;
set local role authenticated;
select is(public.get_wine_maturity('bbd10000-0000-4000-8000-000000000022')->>'effective_source','model_estimate',
 'Ambiguity retains the independently supported place model');
reset role;
select ok(not exists(select 1 from public.wine_enrichment_projections p join public.wine_enrichment_projection_profiles pl on pl.projection_id=p.id
 where p.wine_id='bbd10000-0000-4000-8000-000000000022' and p.projection_type='maturity' and p.status='current'
 and pl.profile_id in (select profile_id from chosen_cuvees)),'The ambiguous recalculation omits both candidate cuvee layers');
delete from public.wine_reference_aliases where entity_id=(select product_id from chosen_cuvees where seq=2)
 and normalized_value=private.normalize_wine_reference_text('Synthetic Relay') and source_name='synthetic-test';
do $$begin perform public.process_maturity_enrichment_jobs('synthetic-cuvee',100); end$$;
set local role authenticated;
select is(public.get_wine_maturity('bbd10000-0000-4000-8000-000000000022')->>'effective_source','model_estimate',
 'The recovered unique-cuvee model is applicable to the member');
reset role;
select ok(exists(select 1 from public.wine_enrichment_projections p join public.wine_enrichment_projection_profiles pl on pl.projection_id=p.id
 where p.wine_id='bbd10000-0000-4000-8000-000000000022' and p.projection_type='maturity' and p.status='current'
 and pl.profile_id=(select profile_id from chosen_cuvees where seq=1)),'Removing the ambiguity restores the proven cuvee layer');
-- Two release identities can share a product and vintage without having a
-- cuvee profile. Repointing a package must still invalidate its old result.
insert into public.wine_reference_entities(id,entity_type) values
 ('bbd10000-0000-4000-8000-000000000031','release'),('bbd10000-0000-4000-8000-000000000032','release'),
 ('bbd10000-0000-4000-8000-000000000033','package');
insert into public.wine_reference_releases(id,product_id,vintage_year,release_designator) values
 ('bbd10000-0000-4000-8000-000000000031','bbd10000-0000-4000-8000-000000000030',2019,'Synthetic A'),
 ('bbd10000-0000-4000-8000-000000000032','bbd10000-0000-4000-8000-000000000030',2019,'Synthetic B');
insert into public.wine_reference_packages(id,release_id,volume_ml) values
 ('bbd10000-0000-4000-8000-000000000033','bbd10000-0000-4000-8000-000000000031',750);
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml,appellation,wine_reference_id,wine_reference_type)
 select 'bbd10000-0000-4000-8000-000000000023','bbd10000-0000-4000-8000-000000000010','Synthetic Maker','Independent Package',2019,wine_color,750,'Synthetic Same Place','bbd10000-0000-4000-8000-000000000033','package'
 from chosen_cuvees where seq=1;
do $$begin perform public.process_maturity_enrichment_jobs('synthetic-cuvee',100); end$$;
set local role authenticated;
select is(public.get_wine_maturity('bbd10000-0000-4000-8000-000000000023')->>'effective_source','model_estimate','The package model is initially visible');
reset role;
update public.wine_reference_packages set release_id='bbd10000-0000-4000-8000-000000000032'
 where id='bbd10000-0000-4000-8000-000000000033';
set local role authenticated;
select isnt(public.get_wine_maturity('bbd10000-0000-4000-8000-000000000023')->>'effective_source','model_estimate',
 'Repointing the package immediately withholds the old model');
reset role;
do $$begin perform public.process_maturity_enrichment_jobs('synthetic-cuvee',100); end$$;
set local role authenticated;
select is(public.get_wine_maturity('bbd10000-0000-4000-8000-000000000023')->>'effective_source','model_estimate','The remapped package gets a current model');
reset role;
select is((public.process_maturity_enrichment_jobs('synthetic-cuvee',100)->>'processed')::integer,0,'The package transition converges quietly');
select * from finish();
rollback;
