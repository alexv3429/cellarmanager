begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
do $$begin
 perform public.install_pairing_knowledge();
 perform public.install_expanded_pairing_knowledge();
 perform public.install_refined_pairing_knowledge();
end$$;
insert into auth.users(id,email) values ('bb800000-0000-4000-8000-000000000001','alias-owner@example.test');
insert into public.households(id,name) values ('bb800000-0000-4000-8000-000000000010','Synthetic alias');
insert into public.household_members(household_id,user_id,role) values
 ('bb800000-0000-4000-8000-000000000010','bb800000-0000-4000-8000-000000000001','owner');
-- Synthetic test grants are explicitly rolled back, and authorize no real use.
update public.enrichment_source_policies set status='reviewed',effective_to=current_date,
 terms_checked_on=current_date,evidence_url='https://example.invalid/synthetic-maturity',display_right='allowed',
 normalized_storage_right='prohibited',raw_payload_storage_right='prohibited',
 offline_sync_right='allowed',retention_right='allowed',cross_household_reuse_right='allowed'
where id in (select e.source_policy_id from public.enrichment_evidence e where e.review_status='reviewed' and e.content_mode='pointer-only');
create temp table synthetic_places as
 select pp.place_id,row_number() over(order by pp.place_id) n from public.enrichment_place_profiles pp
 join public.enrichment_knowledge_versions k on k.id=pp.knowledge_version_id and k.status='active'
 where pp.wine_color='white' group by pp.place_id;
select ok((select count(*)>=2 from synthetic_places),'Two independently reviewed place profiles exist in the fixture');
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml,appellation) values
 ('bb800000-0000-4000-8000-000000000020','bb800000-0000-4000-8000-000000000010','Synthetic maker','Hill',2018,'white',750,'Synthetic Arc');
do $$begin perform public.process_maturity_enrichment_jobs('synthetic-alias',100); end$$;
select is((select demand_status from public.enrichment_demands where wine_id='bb800000-0000-4000-8000-000000000020' and capability='maturity'),
 'needs-review','An unknown place settles without fabricating a window');
insert into public.enrichment_place_aliases(place_id,alias_value) select place_id,'Synthetic Arc' from synthetic_places where n=1;
do $$begin perform public.process_maturity_enrichment_jobs('synthetic-alias',100); end$$;
set local request.jwt.claim.sub='bb800000-0000-4000-8000-000000000001';
set local role authenticated;
select is(public.get_wine_maturity('bb800000-0000-4000-8000-000000000020')->>'effective_source','model_estimate',
 'Adding a supported alias wakes the terminal demand');
select is((select count(*) from public.wine_enrichment_projections where wine_id='bb800000-0000-4000-8000-000000000020'
 and projection_type='storage' and status='current'),1::bigint,'Matching storage advice is readable before remapping');
do $$begin perform set_config('test.first_maturity',public.get_wine_maturity('bb800000-0000-4000-8000-000000000020')#>>'{projection,id}',true); end$$;
reset role;
update public.enrichment_place_aliases set place_id=(select place_id from synthetic_places where n=2)
 where normalized_value=private.normalize_wine_reference_text('Synthetic Arc');
set local role authenticated;
select isnt(public.get_wine_maturity('bb800000-0000-4000-8000-000000000020')->>'effective_source','model_estimate',
 'A remapped alias immediately withholds the former maturity advice');
select is((select count(*) from public.wine_enrichment_projections where wine_id='bb800000-0000-4000-8000-000000000020'
 and projection_type='storage' and status='current'),0::bigint,'A remapped alias immediately withholds the former storage advice');
reset role;
do $$begin perform public.process_maturity_enrichment_jobs('synthetic-alias',100); end$$;
set local role authenticated;
select is(public.get_wine_maturity('bb800000-0000-4000-8000-000000000020')->>'effective_source','model_estimate',
 'The next worker cycle uses the newly mapped place');
select isnt(public.get_wine_maturity('bb800000-0000-4000-8000-000000000020')#>>'{projection,id}',current_setting('test.first_maturity'),
 'The remapped place creates a new projection');
reset role;
select is((public.process_maturity_enrichment_jobs('synthetic-alias',100)->>'processed')::integer,0,
 'The remapped place settles without a recurring worker loop');
select * from finish();
rollback;
