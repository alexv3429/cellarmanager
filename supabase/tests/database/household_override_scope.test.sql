begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions, pg_catalog;
select no_plan();
insert into auth.users(id,email) values ('bb200000-0000-4000-8000-000000000001','owner-override@example.test');
insert into public.households(id,name) values ('bb200000-0000-4000-8000-000000000010','Synthetic household');
insert into public.household_members(household_id,user_id,role) values
 ('bb200000-0000-4000-8000-000000000010','bb200000-0000-4000-8000-000000000001','owner');
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml,sweetness_category) values
 ('bb200000-0000-4000-8000-000000000041','bb200000-0000-4000-8000-000000000010','Synthetic Estate','Cliff',2020,'white',750,'dry'),
 ('bb200000-0000-4000-8000-000000000042','bb200000-0000-4000-8000-000000000010','Synthetic Estate','Cliff',2020,'white',750,'sweet');
set local request.jwt.claim.sub='bb200000-0000-4000-8000-000000000001';
set local role authenticated;
do $$begin
 perform set_config('test.maturity_token',public.get_wine_maturity('bb200000-0000-4000-8000-000000000041')->>'wine_identity_token',true);
 perform set_config('test.serving_token',public.get_wine_personal_guidance('bb200000-0000-4000-8000-000000000041')->>'wine_identity_token',true);
end$$;
select throws_ok($$select public.set_wine_maturity_override_checked('bb200000-0000-4000-8000-000000000042',current_setting('test.maturity_token'),2024,2026,2032,null,null,'wrong wine')$$,'40001',null,'A sibling cannot use another wine’s token');
select lives_ok($$select public.set_wine_maturity_override_checked('bb200000-0000-4000-8000-000000000041',current_setting('test.maturity_token'),2024,2026,2032,null,null,'preserve me')$$,'Owner saves a bound maturity override');
select lives_ok($$select public.set_wine_serving_override_checked('bb200000-0000-4000-8000-000000000041',current_setting('test.serving_token'),9,11,15,20,'open-ahead','preserve serving')$$,'Owner saves a bound serving override');
select ok(public.wine_override_applicable('bb200000-0000-4000-8000-000000000041','maturity'),'Maturity applies to the saved identity');
select ok(public.wine_override_applicable('bb200000-0000-4000-8000-000000000041','serving'),'Serving applies to the saved identity');
reset role;
update public.wines set sweetness_category='sweet' where id='bb200000-0000-4000-8000-000000000041';
set local role authenticated;
select ok(not public.wine_override_applicable('bb200000-0000-4000-8000-000000000041','maturity'),'Sweetness edit invalidates old maturity');
select ok(not public.wine_override_applicable('bb200000-0000-4000-8000-000000000041','serving'),'Sweetness edit invalidates old serving');
do $$declare rec jsonb; begin
 rec:=public.get_wine_override_recovery('bb200000-0000-4000-8000-000000000041');
 perform set_config('test.reconfirm',rec#>>'{maturity,confirmation_token}',true);
 perform set_config('test.stale',public.get_wine_maturity('bb200000-0000-4000-8000-000000000041')->>'wine_identity_token',true);
end$$;
select throws_ok($$select public.set_wine_maturity_override_checked('bb200000-0000-4000-8000-000000000041',current_setting('test.stale'),2025,2027,2033,null,null,'replace')$$,'40001',null,'Unreviewed saved guidance cannot be overwritten');
select lives_ok($$select public.reconfirm_wine_override('bb200000-0000-4000-8000-000000000041','maturity',current_setting('test.reconfirm'))$$,'Owner may reaffirm preserved maturity');
select throws_ok($$select public.clear_wine_maturity_override_checked('bb200000-0000-4000-8000-000000000041',current_setting('test.stale'))$$,'40001',null,'Reaffirmation invalidates a concurrent stale clear');
select is(public.get_wine_maturity('bb200000-0000-4000-8000-000000000041')#>>'{override,note}','preserve me','Stale clear preserves saved content');
select throws_ok($$select public.clear_wine_serving_override('bb200000-0000-4000-8000-000000000041')$$,'40001',null,'Legacy clear is refused rather than silently deleting');
select * from finish();
rollback;
