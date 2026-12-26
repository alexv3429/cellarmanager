begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
do $$begin
 perform public.install_pairing_knowledge();
 perform public.install_expanded_pairing_knowledge();
 perform public.install_refined_pairing_knowledge();
end$$;
insert into auth.users(id,email) values ('bb700000-0000-4000-8000-000000000001','place-owner@example.test');
insert into public.households(id,name) values ('bb700000-0000-4000-8000-000000000010','Synthetic place');
insert into public.household_members(household_id,user_id,role) values
 ('bb700000-0000-4000-8000-000000000010','bb700000-0000-4000-8000-000000000001','owner');
-- This grant is test-only and rolled back; it does not assert rights for real sources.
update public.enrichment_source_policies set status='reviewed',effective_to=current_date,
 terms_checked_on=current_date,evidence_url='https://example.invalid/synthetic-place',display_right='allowed',
 offline_sync_right='allowed',retention_right='allowed',cross_household_reuse_right='allowed'
where id in (select e.source_policy_id from public.enrichment_place_aliases a
 join public.enrichment_place_profiles pp on pp.place_id=a.place_id and pp.wine_color='white'
 join public.enrichment_profile_evidence l on l.profile_id=pp.profile_id and l.evidence_role='supports'
 join public.enrichment_evidence e on e.id=l.evidence_id and e.content_mode='pointer-only'
 where a.normalized_value=private.normalize_wine_reference_text('Bourgogne'));
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml,appellation) values
 ('bb700000-0000-4000-8000-000000000020','bb700000-0000-4000-8000-000000000010','Synthetic producer','Harbor',2021,'white',750,'Bourgogne');
do $$begin perform public.process_pairing_profile_jobs('synthetic-place',100); end$$;
select is((select s.source_kind from private.pairing_profile_sources s join public.wine_enrichment_projections p on p.id=s.projection_id
 where p.wine_id='bb700000-0000-4000-8000-000000000020' and p.status='current' and p.context_key='wine-profile'),
 'place','The real worker records an independently supported place profile');
do $$begin perform set_config('test.original_place_projection',(select p.id::text from public.wine_enrichment_projections p
 where p.wine_id='bb700000-0000-4000-8000-000000000020' and p.status='current' and p.context_key='wine-profile'),true); end$$;
set local request.jwt.claim.sub='bb700000-0000-4000-8000-000000000001';
set local role authenticated;
select is((select count(*) from public.wine_enrichment_projections where wine_id='bb700000-0000-4000-8000-000000000020'
 and projection_type='pairing' and context_key='wine-profile' and status='current'),1::bigint,'The current place profile is visible');
reset role;
create temp table saved_place_alias as select * from public.enrichment_place_aliases
 where normalized_value=private.normalize_wine_reference_text('Bourgogne');
delete from public.enrichment_place_aliases where normalized_value=private.normalize_wine_reference_text('Bourgogne');
set local role authenticated;
select is((select count(*) from public.wine_enrichment_projections where wine_id='bb700000-0000-4000-8000-000000000020'
 and projection_type='pairing' and context_key='wine-profile' and status='current'),0::bigint,'Removing the alias immediately withholds the stale profile');
reset role;
do $$begin perform public.process_pairing_profile_jobs('synthetic-place',100); end$$;
select ok(not exists(select 1 from public.wine_enrichment_projections p where p.wine_id='bb700000-0000-4000-8000-000000000020'
 and p.projection_type='pairing' and p.context_key='wine-profile' and private.pairing_profile_applicable(p.id)),
 'A worker scan cannot republish the old place after the alias disappears');
insert into public.enrichment_place_aliases(id,place_id,alias_value,locale,created_at)
 select id,place_id,alias_value,locale,created_at from saved_place_alias;
update public.enrichment_jobs set next_attempt_at=now() where wine_id='bb700000-0000-4000-8000-000000000020'
 and capability='pairing-profile' and job_status='retrying';
update public.enrichment_demands set next_attempt_at=now() where wine_id='bb700000-0000-4000-8000-000000000020'
 and capability='pairing-profile' and demand_status='retrying';
do $$begin perform set_config('test.restored_place_worker',public.process_pairing_profile_jobs('synthetic-place',100)::text,true); end$$;
select ok((current_setting('test.restored_place_worker')::jsonb->>'processed')::integer>0,
 'The ordinary worker processes the restored source');
select is((select demand_status from public.enrichment_demands where wine_id='bb700000-0000-4000-8000-000000000020'
 and capability='pairing-profile'),'complete','The repaired demand reaches complete');
select isnt((select p.id::text from public.wine_enrichment_projections p
 where p.wine_id='bb700000-0000-4000-8000-000000000020' and p.status='current' and p.context_key='wine-profile'),
 current_setting('test.original_place_projection'),'Recovery produces a newly linked projection');
set local role authenticated;
select is((select count(*) from public.wine_enrichment_projections where wine_id='bb700000-0000-4000-8000-000000000020'
 and projection_type='pairing' and context_key='wine-profile' and status='current'),1::bigint,
 'The restored alias permits recovery without resubmitting evidence');
reset role;
select is((public.process_pairing_profile_jobs('synthetic-place',100)->>'processed')::integer,0,
 'The restored source converges without a worker loop');
select * from finish();
rollback;
