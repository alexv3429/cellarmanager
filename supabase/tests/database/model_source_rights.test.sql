begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
do $$begin
 perform public.install_pairing_knowledge();
 perform public.install_expanded_pairing_knowledge();
 perform public.install_refined_pairing_knowledge();
end$$;
insert into auth.users(id,email) values ('bb500000-0000-4000-8000-000000000001','rights-synthetic@example.test');
insert into public.households(id,name) values ('bb500000-0000-4000-8000-000000000010','Synthetic rights');
insert into public.household_members(household_id,user_id,role) values
 ('bb500000-0000-4000-8000-000000000010','bb500000-0000-4000-8000-000000000001','owner');
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml,appellation) values
 ('bb500000-0000-4000-8000-000000000020','bb500000-0000-4000-8000-000000000010','Synthetic Domain','Slope',2019,'red',750,'Bourgogne');
do $$begin perform public.process_maturity_enrichment_jobs('synthetic-rights',100); end$$;
create temp table rights_profiles as
 select l.profile_id from public.wine_enrichment_projections p
 join public.wine_enrichment_projection_profiles l on l.projection_id=p.id
 where p.wine_id='bb500000-0000-4000-8000-000000000020' and p.projection_type='maturity' and p.status='current';
create temp table rights_policies as
 select distinct l.profile_id,e.source_policy_id policy_id from rights_profiles r
 join public.enrichment_profile_evidence l on l.profile_id=r.profile_id and l.evidence_role='supports'
 join public.enrichment_evidence e on e.id=l.evidence_id and e.review_status='reviewed';
-- This is an explicit, synthetic grant in a rollback-only database. It does
-- not assert any rights over the real source documents.
update public.enrichment_source_policies set status='reviewed',effective_to=current_date,
 terms_checked_on=current_date,evidence_url='https://example.invalid/synthetic-rights',display_right='allowed',
 normalized_storage_right='prohibited',raw_payload_storage_right='prohibited',offline_sync_right='allowed',
 retention_right='allowed',cross_household_reuse_right='allowed'
where id in (select policy_id from rights_policies);
create temp table multi_source as select profile_id from rights_policies group by profile_id having count(*)>1 limit 1;
select is((select count(*) from rights_profiles),2::bigint,'The real worker generated two contributing profiles');
select is((select count(*) from multi_source),1::bigint,'One profile has independently linked supporting sources');
set local request.jwt.claim.sub='bb500000-0000-4000-8000-000000000001';
set local role authenticated;
select is(public.get_wine_maturity('bb500000-0000-4000-8000-000000000020')->>'effective_source','model_estimate',
 'The model is usable while each contributing profile has current authorized support');
select is(public.get_wine_maturity('bb500000-0000-4000-8000-000000000020')#>>'{effective_maturity,offline_allowed}','true',
 'The dated decision is cacheable only when every contributing profile has offline support');
do $$begin
 perform set_config('test.offline_token',public.library_session('bb500000-0000-4000-8000-000000000010',null)
  ->'maturity_versions'->>'bb500000-0000-4000-8000-000000000020',true);
 perform set_config('test.offline_session',public.library_session('bb500000-0000-4000-8000-000000000010',null)->>'version',true);
end$$;
reset role;
update public.enrichment_source_policies set offline_sync_right='prohibited' where id in (
 select policy_id from rights_policies where profile_id=(select profile_id from multi_source));
set local role authenticated;
select is(public.get_wine_maturity('bb500000-0000-4000-8000-000000000020')->>'effective_source','model_estimate',
 'A source restriction limited to offline use does not suppress authorized online advice');
select is(public.get_wine_maturity('bb500000-0000-4000-8000-000000000020')#>>'{effective_maturity,offline_allowed}','false',
 'The same advice is marked unavailable offline when a required profile lacks offline permission');
select isnt(public.library_session('bb500000-0000-4000-8000-000000000010',current_setting('test.offline_session'))
 ->'maturity_versions'->>'bb500000-0000-4000-8000-000000000020',current_setting('test.offline_token'),
 'Loss of offline permission invalidates the previously cached wine decision');
reset role;
update public.enrichment_source_policies set offline_sync_right='allowed' where id=(
 select min(policy_id::text)::uuid from rights_policies where profile_id=(select profile_id from multi_source));
set local role authenticated;
select is(public.get_wine_maturity('bb500000-0000-4000-8000-000000000020')#>>'{effective_maturity,offline_allowed}','true',
 'An independent permitted offline source restores offline eligibility');
reset role;
update public.enrichment_source_policies set status='retired' where id=(
 select min(policy_id::text)::uuid from rights_policies where profile_id=(select profile_id from multi_source));
set local role authenticated;
select is(public.get_wine_maturity('bb500000-0000-4000-8000-000000000020')->>'effective_source','model_estimate',
 'A second independently authorized source preserves the supported profile');
reset role;
update public.enrichment_source_policies set status='retired' where id in (
 select policy_id from rights_policies where profile_id=(select profile_id from multi_source));
set local role authenticated;
select isnt(public.get_wine_maturity('bb500000-0000-4000-8000-000000000020')->>'effective_source','model_estimate',
 'The model is withheld immediately when a contributing profile loses all authorized support');
reset role;
update public.enrichment_source_policies set status='reviewed' where id=(
 select min(policy_id::text)::uuid from rights_policies where profile_id=(select profile_id from multi_source));
set local role authenticated;
select is(public.get_wine_maturity('bb500000-0000-4000-8000-000000000020')->>'effective_source','model_estimate',
 'Restoring a supporting right makes the preserved projection applicable again');
reset role;
create temp table saved_model_alias as select * from public.enrichment_place_aliases
 where normalized_value=private.normalize_wine_reference_text('Bourgogne');
delete from public.enrichment_place_aliases where normalized_value=private.normalize_wine_reference_text('Bourgogne');
set local role authenticated;
select isnt(public.get_wine_maturity('bb500000-0000-4000-8000-000000000020')->>'effective_source','model_estimate',
 'Removing the place alias immediately withholds the worker-generated maturity model');
reset role;
insert into public.enrichment_place_aliases(id,place_id,alias_value,locale,created_at)
 select id,place_id,alias_value,locale,created_at from saved_model_alias;
set local role authenticated;
select is(public.get_wine_maturity('bb500000-0000-4000-8000-000000000020')->>'effective_source','model_estimate',
 'Restoring the same place mapping restores the still-supported model');
reset role;
select * from finish();
rollback;
