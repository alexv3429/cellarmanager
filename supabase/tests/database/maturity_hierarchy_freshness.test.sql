begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
do $$begin perform public.install_pairing_knowledge(); perform public.install_expanded_pairing_knowledge(); perform public.install_refined_pairing_knowledge(); end$$;
update public.enrichment_source_policies set status='reviewed',effective_to=current_date,
 terms_checked_on=current_date,evidence_url='https://example.invalid/synthetic-hierarchy',display_right='allowed',
 normalized_storage_right='prohibited',raw_payload_storage_right='prohibited',offline_sync_right='allowed',retention_right='allowed',cross_household_reuse_right='allowed'
where id in (select source_policy_id from public.enrichment_evidence where review_status='reviewed' and content_mode='pointer-only');
insert into auth.users(id,email) values ('bbd00000-0000-4000-8000-000000000001','hierarchy@example.test');
insert into public.households(id,name) values ('bbd00000-0000-4000-8000-000000000010','Synthetic hierarchy');
insert into public.household_members(household_id,user_id,role) values ('bbd00000-0000-4000-8000-000000000010','bbd00000-0000-4000-8000-000000000001','owner');
create temp table hierarchy_case as
 select leaf.id, parent.parent_id grandparent,parent_adjustment.profile_id parent_profile from public.enrichment_place_profiles pp
 join public.enrichment_knowledge_versions k on k.id=pp.knowledge_version_id and k.status='active'
 join public.enrichment_places leaf on leaf.id=pp.place_id join public.enrichment_places parent on parent.id=leaf.parent_id
 join public.enrichment_place_adjustment_profiles parent_adjustment on parent_adjustment.place_id=parent.id
  and parent_adjustment.wine_color=pp.wine_color and parent_adjustment.knowledge_version_id=pp.knowledge_version_id
 where pp.wine_color='red' and parent.parent_id is not null limit 1;
select is((select count(*) from hierarchy_case),1::bigint,'Fixture has a direct place and a distinct inherited adjustment');
insert into public.enrichment_place_aliases(place_id,alias_value) select id,'Synthetic Hierarchy Vale' from hierarchy_case;
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml,appellation) values
 ('bbd00000-0000-4000-8000-000000000020','bbd00000-0000-4000-8000-000000000010','Synthetic Maker','Ridge',2020,'red',750,'Synthetic Hierarchy Vale'),
 ('bbd00000-0000-4000-8000-000000000021','bbd00000-0000-4000-8000-000000000010','Other Synthetic Maker','Plain',2020,'red',750,'Bourgogne');
do $$begin perform public.process_maturity_enrichment_jobs('synthetic-hierarchy',100); end$$;
select ok(exists(select 1 from public.wine_enrichment_projections p join public.wine_enrichment_projection_profiles pl on pl.projection_id=p.id
 where p.wine_id='bbd00000-0000-4000-8000-000000000020' and p.projection_type='maturity' and p.status='current'
 and pl.profile_id=(select parent_profile from hierarchy_case)),'The actual worker used the inherited adjustment');
set local request.jwt.claim.sub='bbd00000-0000-4000-8000-000000000001';
set local role authenticated;
select is(public.get_wine_maturity('bbd00000-0000-4000-8000-000000000020')->>'effective_source','model_estimate','The calculated model is initially applicable');
select is(public.get_wine_maturity('bbd00000-0000-4000-8000-000000000021')->>'effective_source','model_estimate','An unrelated model is initially applicable');
reset role;
update public.enrichment_places set parent_id=(select grandparent from hierarchy_case) where id=(select id from hierarchy_case);
set local role authenticated;
select isnt(public.get_wine_maturity('bbd00000-0000-4000-8000-000000000020')->>'effective_source','model_estimate',
 'Changing the actual place ancestry immediately withholds the old model');
select is((select count(*) from public.wine_enrichment_projections where wine_id='bbd00000-0000-4000-8000-000000000020'
 and projection_type='storage' and status='current'),0::bigint,'The old placement projection is withheld as well');
select is(public.get_wine_maturity('bbd00000-0000-4000-8000-000000000021')->>'effective_source','model_estimate',
 'An unrelated place change leaves the control wine applicable');
reset role;
do $$begin perform public.process_maturity_enrichment_jobs('synthetic-hierarchy',100); end$$;
set local role authenticated;
select is(public.get_wine_maturity('bbd00000-0000-4000-8000-000000000020')->>'effective_source','model_estimate',
 'The ordinary worker recalculates from the updated hierarchy');
reset role;
select ok(not exists(select 1 from public.wine_enrichment_projections p join public.wine_enrichment_projection_profiles pl on pl.projection_id=p.id
 where p.wine_id='bbd00000-0000-4000-8000-000000000020' and p.projection_type='maturity' and p.status='current'
 and pl.profile_id=(select parent_profile from hierarchy_case)),'The rebuilt model no longer uses the former parent adjustment');
select is((public.process_maturity_enrichment_jobs('synthetic-hierarchy',100)->>'processed')::integer,0,'The new hierarchy settles without a worker loop');
select * from finish();
rollback;
