begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
insert into auth.users(id,email) values
 ('fb994400-0000-4000-8000-000000000001','maturity-owner@example.test'),
 ('fb994400-0000-4000-8000-000000000002','maturity-outsider@example.test');
insert into public.households(id,name) values('fb994400-0000-4000-8000-000000000010','Synthetic cellar');
insert into public.household_members(household_id,user_id,role)
 values('fb994400-0000-4000-8000-000000000010','fb994400-0000-4000-8000-000000000001','owner');
insert into public.wines(id,household_id,producer,cuvee,vintage,color,area) values
 ('fb994400-0000-4000-8000-000000000011','fb994400-0000-4000-8000-000000000010','Synthetic producer','One',2020,'red','Synthetic'),
 ('fb994400-0000-4000-8000-000000000012','fb994400-0000-4000-8000-000000000010','Synthetic producer','Two',2021,'white','Synthetic'),
 ('fb994400-0000-4000-8000-000000000013','fb994400-0000-4000-8000-000000000010','Synthetic producer','Three',2022,'red','Synthetic');
set local request.jwt.claim.sub='fb994400-0000-4000-8000-000000000001';
set local role authenticated;
select set_config('test.full',public.get_household_maturity_overview('fb994400-0000-4000-8000-000000000010')::text,true);
select set_config('test.first',public.get_household_maturity_overview_page('fb994400-0000-4000-8000-000000000010',null,2)::text,true);
select set_config('test.second',public.get_household_maturity_overview_page('fb994400-0000-4000-8000-000000000010',
 (current_setting('test.first')::jsonb->>'next_cursor')::uuid,2)::text,true);
select is(jsonb_array_length(current_setting('test.first')::jsonb->'items'),2,'First page is bounded');
select is(jsonb_array_length(current_setting('test.second')::jsonb->'items'),1,'Next page contains the remaining wine');
select is(current_setting('test.second')::jsonb->>'next_cursor',null,'Final page has no continuation');
select is((select jsonb_agg(value order by value->>'wine_id') from jsonb_array_elements(
 (current_setting('test.first')::jsonb->'items') || (current_setting('test.second')::jsonb->'items'))),
 (select jsonb_agg(value order by value->>'wine_id') from jsonb_array_elements(current_setting('test.full')::jsonb)),
 'All paged recommendations equal the original overview');
select ok(not exists(select 1 from jsonb_array_elements(current_setting('test.first')::jsonb->'items') item
 where item ? '__reference_context'),'Internal reuse context is not exposed');
select ok(not has_function_privilege('authenticated','private.household_maturity_batch(uuid,uuid[])','execute')
 and not has_function_privilege('anon','public.get_household_maturity_overview_page(uuid,uuid,integer)','execute'),
 'Internal batch helpers and anonymous pages are not callable');
select throws_ok($q$select public.get_household_maturity_overview_page('fb994400-0000-4000-8000-000000000010',null,51)$q$,
 '22023','Choose a page size between 1 and 50','The page size is bounded');
set local request.jwt.claim.sub='fb994400-0000-4000-8000-000000000002';
select throws_ok($q$select public.get_household_maturity_overview_page('fb994400-0000-4000-8000-000000000010',null,2)$q$,
 '42501',null,'A non-member cannot read household pages');
reset role;
select * from finish();
rollback;
