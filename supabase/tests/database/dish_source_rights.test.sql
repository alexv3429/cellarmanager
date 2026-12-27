begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
do $$begin
 perform public.install_pairing_knowledge();
 perform public.install_expanded_pairing_knowledge();
 perform public.install_refined_pairing_knowledge();
end$$;
insert into auth.users(id,email) values ('bb600000-0000-4000-8000-000000000001','dish-rights@example.test');
insert into public.households(id,name) values ('bb600000-0000-4000-8000-000000000010','Synthetic rights');
insert into public.household_members(household_id,user_id,role) values
 ('bb600000-0000-4000-8000-000000000010','bb600000-0000-4000-8000-000000000001','owner');
create temp table dish_rights as select distinct e.source_policy_id id from public.enrichment_dish_profiles d
 join public.enrichment_knowledge_versions k on k.id=d.knowledge_version_id and k.status='active'
 join public.enrichment_profile_evidence l on l.profile_id=d.profile_id and l.evidence_role='supports'
 join public.enrichment_evidence e on e.id=l.evidence_id
 where d.dish_key='salmon-lemon';
set local request.jwt.claim.sub='bb600000-0000-4000-8000-000000000001';
set local role authenticated;
select ok(exists(select 1 from jsonb_array_elements(public.get_pairing_dish_profiles('bb600000-0000-4000-8000-000000000010')) x
 where x->>'key'='salmon-lemon'),'An authorized reviewed dish is discoverable');
reset role;
update public.enrichment_source_policies set status='retired' where id in (select id from dish_rights);
set local role authenticated;
select ok(not exists(select 1 from jsonb_array_elements(public.get_pairing_dish_profiles('bb600000-0000-4000-8000-000000000010')) x
 where x->>'key'='salmon-lemon'),'A dish with no current support disappears from discovery');
select throws_ok($$select public.get_dinner_pairing_suggestions('bb600000-0000-4000-8000-000000000010','salmon-lemon',null,null,null,null,3)$$,
 '22023',null,'A known key cannot bypass the current source policy');
select throws_ok($$select public.get_pairing_suggestions('bb600000-0000-4000-8000-000000000010','salmon-lemon',null,null,null,3)$$,
 '22023',null,'The older ranking route also rejects the unsupported dish');
select throws_ok($$select public.set_pairing_preference('bb600000-0000-4000-8000-000000000010','salmon-lemon',array['white'],null)$$,
 '22023',null,'A preference request cannot expose the unsupported key');
reset role;
update public.enrichment_source_policies set status='reviewed' where id in (select id from dish_rights);
set local role authenticated;
select ok(exists(select 1 from jsonb_array_elements(public.get_pairing_dish_profiles('bb600000-0000-4000-8000-000000000010')) x
 where x->>'key'='salmon-lemon'),'Restoring the original policy restores discovery without resubmission');
reset role;
select * from finish();
rollback;
