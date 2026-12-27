-- Disposable Phase 3 upgrade fixture. Apply only to an isolated test database.
-- Existing seeded source policies are intentionally left unchanged.
\set ON_ERROR_STOP on
select public.install_pairing_knowledge(); select public.install_expanded_pairing_knowledge(); select public.install_refined_pairing_knowledge();
insert into auth.users(id,email) values ('bbf00000-0000-4000-8000-000000000001','synthetic-upgrade@example.test');
insert into public.households(id,name) values ('bbf00000-0000-4000-8000-000000000010','Synthetic upgrade');
insert into public.household_members(household_id,user_id,role) values ('bbf00000-0000-4000-8000-000000000010','bbf00000-0000-4000-8000-000000000001','owner');
insert into public.devices(id,household_id,user_id,name) values ('bbf00000-0000-4000-8000-000000000050','bbf00000-0000-4000-8000-000000000010','bbf00000-0000-4000-8000-000000000001','Synthetic device');
insert into public.cellars(id,household_id,name) values ('bbf00000-0000-4000-8000-000000000030','bbf00000-0000-4000-8000-000000000010','Test Cellar');
insert into public.locations(id,household_id,cellar_id,code,storage_purpose) values ('bbf00000-0000-4000-8000-000000000040','bbf00000-0000-4000-8000-000000000010','bbf00000-0000-4000-8000-000000000030','U1','mixed');
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml,appellation) values ('bbf00000-0000-4000-8000-000000000020','bbf00000-0000-4000-8000-000000000010','Synthetic maker','Upgrade',2019,'white',750,'Bourgogne');
insert into public.holdings(household_id,wine_id,location_id,quantity) values ('bbf00000-0000-4000-8000-000000000010','bbf00000-0000-4000-8000-000000000020','bbf00000-0000-4000-8000-000000000040',3);
insert into public.wine_pairing_preferences(household_id,user_id,dish_key,preferred_colors)
values ('bbf00000-0000-4000-8000-000000000010','bbf00000-0000-4000-8000-000000000001','synthetic-preparation',array['white']);
select set_config('request.jwt.claim.sub','bbf00000-0000-4000-8000-000000000001',false);
do $fixture$
declare outcome record;
begin
    select * into outcome from public.apply_bottle_movement(jsonb_build_object(
        'id','bbf00000-0000-4000-8000-000000000060',
        'household_id','bbf00000-0000-4000-8000-000000000010',
        'user_id','bbf00000-0000-4000-8000-000000000001',
        'device_id','bbf00000-0000-4000-8000-000000000050',
        'operation_type','HOLD', 'wine_id','bbf00000-0000-4000-8000-000000000020',
        'source_location_id','bbf00000-0000-4000-8000-000000000040',
        'quantity',1,'created_at_client','2026-12-01T10:00:00Z',
        'movement',jsonb_build_object('source_revision',(select revision from public.holdings
            where wine_id='bbf00000-0000-4000-8000-000000000020'))));
    if outcome.operation_status <> 'ACCEPTED' then
        raise exception 'Synthetic reservation failed: %', outcome.operation_error_code;
    end if;
end
$fixture$;
select public.process_maturity_enrichment_jobs('synthetic-upgrade',100);
select 'before' as phase, (select count(*) from public.wine_enrichment_projections where wine_id='bbf00000-0000-4000-8000-000000000020' and status='current') as current_models,
 (select quantity from public.holdings where wine_id='bbf00000-0000-4000-8000-000000000020') as quantity,
 (select held_quantity from public.holdings where wine_id='bbf00000-0000-4000-8000-000000000020') as held;
