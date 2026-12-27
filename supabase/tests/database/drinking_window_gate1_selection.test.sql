begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions, pg_catalog;
select no_plan();

create function pg_temp.gate1_rejects(command text, expected_state text)
returns boolean language plpgsql as $$
begin
    execute command;
    return false;
exception when others then
    return sqlstate = expected_state;
end;
$$;

select ok(not has_table_privilege('authenticated',
    'private.household_producer_window_rules', 'SELECT')
    and not has_function_privilege('anon',
        'public.set_household_producer_window_rule(uuid,text,integer,integer,integer,text)',
        'EXECUTE'),
    'Private producer rules are not a browser-readable shared table');

-- No seeded households, real producers or pre-existing reference draft are
-- required. Each test identity exists only inside this rolled-back transaction.
insert into auth.users(id,email) values
 ('fc100000-0000-4000-8000-000000000001','gate1-owner@example.test'),
 ('fc100000-0000-4000-8000-000000000002','gate1-other@example.test'),
 ('fc100000-0000-4000-8000-000000000003','gate1-member@example.test');
insert into public.households(id,name) values
 ('fc100000-0000-4000-8000-000000000100','Gate one test cellar'),
 ('fc100000-0000-4000-8000-000000000200','Gate one other cellar');
insert into public.household_members(household_id,user_id,role) values
 ('fc100000-0000-4000-8000-000000000100','fc100000-0000-4000-8000-000000000001','owner'),
 ('fc100000-0000-4000-8000-000000000200','fc100000-0000-4000-8000-000000000002','owner'),
 ('fc100000-0000-4000-8000-000000000100','fc100000-0000-4000-8000-000000000003','member');
insert into public.enrichment_places(id,parent_id,place_type,canonical_name) values
 ('fc100000-0000-4000-8000-000000000004',null,'region','Gate One Region'),
 ('fc100000-0000-4000-8000-000000000005','fc100000-0000-4000-8000-000000000004',
  'appellation','Gate One Appellation');
insert into public.wine_reference_entities(id,entity_type) values
 ('fc100000-0000-4000-8000-000000000006','producer'),
 ('fc100000-0000-4000-8000-000000000007','product'),
 ('fc100000-0000-4000-8000-000000000008','release'),
 ('fc100000-0000-4000-8000-000000000009','product'),
 ('fc100000-0000-4000-8000-000000000010','release');
insert into public.wine_reference_producers(id,canonical_name)
values ('fc100000-0000-4000-8000-000000000006','Gate One Producer');
insert into public.wine_reference_products(id,producer_id,canonical_name) values
 ('fc100000-0000-4000-8000-000000000007','fc100000-0000-4000-8000-000000000006','Gate One Cuvée'),
 ('fc100000-0000-4000-8000-000000000009','fc100000-0000-4000-8000-000000000006','James');
insert into public.wine_reference_releases(id,product_id,vintage_year) values
 ('fc100000-0000-4000-8000-000000000008','fc100000-0000-4000-8000-000000000007',2022),
 ('fc100000-0000-4000-8000-000000000010','fc100000-0000-4000-8000-000000000009',2022);
insert into public.drinking_window_reference_versions(id,version_number)
values ('fc100000-0000-4000-8000-000000000011',998762);
insert into public.drinking_window_reference_rows
 (id,version_id,scope,producer_id,product_id,release_id,appellation_id,region_id,
  wine_color,vintage_year,format_ml,all_at_scope,first_trial_year,best_start_year,best_end_year,rationale)
values ('fc100000-0000-4000-8000-000000000012','fc100000-0000-4000-8000-000000000011',
 'release','fc100000-0000-4000-8000-000000000006','fc100000-0000-4000-8000-000000000007',
 'fc100000-0000-4000-8000-000000000008','fc100000-0000-4000-8000-000000000005',
 'fc100000-0000-4000-8000-000000000004','red',2022,750,true,2025,2028,2040,
 'Synthetic exact-release estimate for isolated selection tests.');
create temp table gate1_ids as
select version_id,id row_id,producer_id,product_id,release_id,appellation_id,region_id
from public.drinking_window_reference_rows
where id='fc100000-0000-4000-8000-000000000012';
insert into public.wines(id,household_id,producer,cuvee,vintage,color,area,appellation,
 format_ml,wine_reference_type,wine_reference_id)
values ('fc100000-0000-4000-8000-000000000110','fc100000-0000-4000-8000-000000000100',
 'Gate One Producer','Gate One Cuvée',2022,'red','Gate One Region','Gate One Appellation',750,
 'release','fc100000-0000-4000-8000-000000000008');
insert into public.wines
    (id, household_id, producer, cuvee, vintage, color, appellation, area,
     format_ml, wine_reference_id, wine_reference_type)
select 'fc100000-0000-4000-8000-000000000111',
    'fc100000-0000-4000-8000-000000000100', 'Gate One Producer',
    'James', 2022, 'red', 'Gate One Appellation', 'Gate One Region', 750, release.id, 'release'
from public.wine_reference_releases release
join public.wine_reference_products product on product.id = release.product_id
where product.producer_id = (select producer_id from gate1_ids)
  and pg_catalog.strpos(private.normalize_wine_reference_text(product.canonical_name),
      'james') > 0 and release.vintage_year = 2022
limit 1;
insert into public.wines
    (id, household_id, producer, cuvee, vintage, color, appellation, area,
     format_ml, wine_reference_id, wine_reference_type)
select 'fc100000-0000-4000-8000-000000000112',
    'fc100000-0000-4000-8000-000000000200', 'Gate One Producer',
    'Gate One Cuvée', 2022, 'red', 'Gate One Appellation', 'Gate One Region', 750,
    release_id, 'release' from gate1_ids;
insert into public.wines
    (id, household_id, producer, cuvee, vintage, color, appellation, area,
     format_ml, wine_reference_id, wine_reference_type)
select 'fc100000-0000-4000-8000-000000000113',
    'fc100000-0000-4000-8000-000000000100', 'Gate One Producer',
    'Gate One Cuvée', 2022, 'red', 'Gate One Appellation', 'Gate One Region', 1500,
    release_id, 'release' from gate1_ids;
insert into public.wines
    (id, household_id, producer, cuvee, vintage, color, appellation, area,
     format_ml, wine_reference_id, wine_reference_type)
select 'fc100000-0000-4000-8000-000000000114',
    'fc100000-0000-4000-8000-000000000100', 'Gate One Producer',
    'Gate One Cuvée', 2023, 'red', 'Gate One Appellation', 'Gate One Region', 750,
    product_id, 'product' from gate1_ids;
insert into public.wines
    (id, household_id, producer, cuvee, vintage, color, appellation, area,
     format_ml, wine_reference_id, wine_reference_type)
select 'fc100000-0000-4000-8000-000000000115',
    'fc100000-0000-4000-8000-000000000100', 'Gate One Producer',
    'Gate One Cuvée', 2022, 'white', 'Gate One Appellation', 'Gate One Region', 750,
    release_id, 'release' from gate1_ids;
select is((select count(*) from public.wines where id in
    ('fc100000-0000-4000-8000-000000000111',
     'fc100000-0000-4000-8000-000000000112',
     'fc100000-0000-4000-8000-000000000113',
     'fc100000-0000-4000-8000-000000000114',
     'fc100000-0000-4000-8000-000000000115')), 5::bigint,
    'The fixture includes another cuvée, household, size, vintage and colour');

set local role authenticated;
set local request.jwt.claim.sub = 'fc100000-0000-4000-8000-000000000002';
select ok(pg_temp.gate1_rejects($q$select public.set_household_producer_window_rule(
    'fc100000-0000-4000-8000-000000000110', 'product',
    2025, 2028, 2040, 'Other household must not edit')$q$, '42501'),
    'An owner cannot set dates in another cellar');
set local request.jwt.claim.sub = 'fc100000-0000-4000-8000-000000000001';
select ok(pg_temp.gate1_rejects($q$select public.set_household_producer_window_rule(
    'fc100000-0000-4000-8000-000000000110', 'product',
    2025, 2028, 2040, '')$q$, '22023'),
    'A cellar rule needs an explicit reason');
select ok(pg_temp.gate1_rejects($q$select public.set_household_producer_window_rule(
    'fc100000-0000-4000-8000-000000000110', 'product',
    2025, 2040, 2028, 'Invalid order')$q$, '22023'),
    'A cellar rule cannot mix unordered dates');
select set_config('test.gate1_product_rule', (public.set_household_producer_window_rule(
    'fc100000-0000-4000-8000-000000000110', 'product',
    2026, 2030, 2041, 'My cuvée timing') ->> 'rule_id'), true);
select ok(current_setting('test.gate1_product_rule') <> '',
    'Owner sets an explicit cuvée/vintage rule');
select is(public.get_wine_maturity('fc100000-0000-4000-8000-000000000110')
    ->> 'effective_source', 'cellar_producer',
    'Cellar producer dates work before any shared publication');
select is(public.get_wine_maturity('fc100000-0000-4000-8000-000000000110')
    #>> '{producer_rules,selected,best_end_year}', '2041',
    'All three cellar dates come from the selected private record');
set local request.jwt.claim.sub = 'fc100000-0000-4000-8000-000000000003';
select is(public.get_wine_maturity('fc100000-0000-4000-8000-000000000110')
    ->> 'effective_source', 'cellar_producer',
    'The owner’s producer rule applies to another member of the cellar');
select ok(pg_temp.gate1_rejects($q$select public.set_household_producer_window_rule(
    'fc100000-0000-4000-8000-000000000110', 'product',
    2025, 2028, 2040, 'Member edit is forbidden')$q$, '42501'),
    'A cellar member cannot alter the owner’s producer rule');
set local request.jwt.claim.sub = 'fc100000-0000-4000-8000-000000000001';
select is(public.get_wine_maturity('fc100000-0000-4000-8000-000000000111')
    #>> '{producer_rules,selected,id}', null::text,
    'James does not silently inherit a Gate One Cuvée cuvée rule');
select is(public.get_wine_maturity('fc100000-0000-4000-8000-000000000114')
    #>> '{producer_rules,selected,id}', null::text,
    'A 2022 cellar rule cannot silently cover the 2023 vintage');
select is(public.get_wine_maturity('fc100000-0000-4000-8000-000000000115')
    #>> '{producer_rules,selected,id}', null::text,
    'A red cellar rule cannot silently cover a white wine');
set local request.jwt.claim.sub = 'fc100000-0000-4000-8000-000000000002';
select is(public.get_wine_maturity('fc100000-0000-4000-8000-000000000112')
    #>> '{producer_rules,selected,id}', null::text,
    'Another household cannot inherit the private rule');
set local request.jwt.claim.sub = 'fc100000-0000-4000-8000-000000000001';
select set_config('test.gate1_app_rule', (public.set_household_producer_window_rule(
    'fc100000-0000-4000-8000-000000000110', 'producer_appellation',
    2025, 2029, 2038, 'All Burgaud Gate One Appellation here') ->> 'rule_id'), true);
select ok(current_setting('test.gate1_app_rule') <> '',
    'Owner explicitly chooses a broader appellation scope');
select is(public.get_wine_maturity('fc100000-0000-4000-8000-000000000111')
    #>> '{producer_rules,selected,scope}', 'producer_appellation',
    'James gets only the expressly selected appellation rule');
select is(public.get_wine_maturity('fc100000-0000-4000-8000-000000000110')
    #>> '{producer_rules,selected,scope}', 'product',
    'The more specific cellar rule wins without mixing dates');
select set_config('test.gate1_region_rule', (public.set_household_producer_window_rule(
    'fc100000-0000-4000-8000-000000000110', 'producer_region',
    2024, 2027, 2035, 'All Burgaud Gate One Region here') ->> 'rule_id'), true);
select ok(current_setting('test.gate1_region_rule') <> '',
    'Owner may also state an explicit regional producer scope');
select is(public.get_wine_maturity('fc100000-0000-4000-8000-000000000111')
    #>> '{producer_rules,selected,scope}', 'producer_appellation',
    'Appellation rule outranks the broader producer-region rule');
select is(public.set_member_maturity_calibration(2) ->> 'year_shift', '2',
    'The account can retain a personal preference');
select is(public.get_wine_maturity('fc100000-0000-4000-8000-000000000110')
    #>> '{calibration,active}', 'false',
    'Personal timing is not added to explicit cellar producer dates');
select is((select item ->> 'effective_source' from jsonb_array_elements(
    public.get_household_maturity_overview(
        'fc100000-0000-4000-8000-000000000100')) item
    where item ->> 'wine_id' = 'fc100000-0000-4000-8000-000000000110'),
    'cellar_producer', 'Catalogue selection agrees with wine detail');
reset role;

-- A synthetic publication in this rollback-only suite tests reader selection,
-- not curator approval or actual live rollout.
select set_config('app.drinking_window_publication', 'on', true);
update public.drinking_window_reference_versions version
set status = 'active', published_at = now(),
    content_sha256 = public.drinking_window_draft_fingerprint(version.id)
where version.id = (select version_id from gate1_ids);
insert into private.drinking_window_publications
    (version_id, content_sha256, reviewed_household_count)
select id, content_sha256, 1 from public.drinking_window_reference_versions
where id = (select version_id from gate1_ids);
set local request.jwt.claim.sub = 'fc100000-0000-4000-8000-000000000001';
insert into private.drinking_window_household_rollouts
    (household_id, version_id, approved_report_id, enabled)
select 'fc100000-0000-4000-8000-000000000100',
    (select version_id from gate1_ids), report.report_id, true
from public.record_drinking_window_shadow_report(
    (select version_id from gate1_ids),
    'fc100000-0000-4000-8000-000000000100') report;
update private.drinking_window_runtime_switch
set enabled = true, version_id = (select version_id from gate1_ids)
where singleton;
select is(private.drinking_window_active_match(
    'fc100000-0000-4000-8000-000000000110') ->> 'reference_row_id',
    (select row_id::text from gate1_ids),
    '750 ml bottle receives the exact size-specific release');
select is(private.drinking_window_active_match(
    'fc100000-0000-4000-8000-000000000113') ->> 'status', 'no_match',
    'The 750 ml exact release is not applied to a 1500 ml bottle');

set local role authenticated;
select is(public.get_wine_maturity('fc100000-0000-4000-8000-000000000110')
    ->> 'effective_source', 'cellar_producer',
    'Cellar producer rule stays ahead of the published exact release');
select is(public.clear_household_producer_window_rule(
    current_setting('test.gate1_product_rule')::uuid), true,
    'Owner removes the cuvée rule');
select is(public.get_wine_maturity('fc100000-0000-4000-8000-000000000110')
    #>> '{producer_rules,selected,scope}', 'producer_appellation',
    'Removing the cuvée rule restores the next cellar rule');
select is(public.clear_household_producer_window_rule(
    current_setting('test.gate1_app_rule')::uuid), true,
    'Owner removes the appellation rule');
select is(public.clear_household_producer_window_rule(
    current_setting('test.gate1_region_rule')::uuid), true,
    'Owner removes the regional producer rule');
select is(public.get_wine_maturity('fc100000-0000-4000-8000-000000000110')
    ->> 'effective_source', 'reviewed_reference',
    'Removing private producer rules reveals the published exact release');
select is(public.get_wine_maturity('fc100000-0000-4000-8000-000000000110')
    #>> '{reference,first_trial_year}', '2025',
    'The selected reference preserves its unshifted base date');
select is(public.get_wine_maturity('fc100000-0000-4000-8000-000000000110')
    #>> '{reference,effective_first_trial_year}', '2027',
    'The account sees the first reviewed date shifted by two years');
select is(public.get_wine_maturity('fc100000-0000-4000-8000-000000000110')
    #>> '{reference,effective_best_end_year}', '2042',
    'All three reviewed years shift together without mutating the reference');
set local request.jwt.claim.sub = 'fc100000-0000-4000-8000-000000000003';
select is(public.get_wine_maturity('fc100000-0000-4000-8000-000000000110')
    #>> '{reference,effective_first_trial_year}', '2025',
    'The owner’s personal offset does not shift another member’s reference');
set local request.jwt.claim.sub = 'fc100000-0000-4000-8000-000000000001';
select is(public.get_wine_maturity('fc100000-0000-4000-8000-000000000110')
    #>> '{calibration,active}', 'true',
    'Personal timing is active for a reviewed reference');
select is((select item ->> 'first_trial_year' from jsonb_array_elements(
    public.get_household_maturity_overview(
        'fc100000-0000-4000-8000-000000000100')) item
    where item ->> 'wine_id' = 'fc100000-0000-4000-8000-000000000110'),
    '2027', 'Catalogue displays the same personalized reviewed year');
select is(public.set_wine_maturity_override_checked(
    'fc100000-0000-4000-8000-000000000110', public.get_wine_maturity('fc100000-0000-4000-8000-000000000110')->>'wine_identity_token',
    2028, 2031, 2043, null, null, 'My exact wine dates') ->> 'effective_source',
    'manual', 'Wine-specific manual dates outrank reviewed dates');
select is(public.get_wine_maturity('fc100000-0000-4000-8000-000000000110')
    #>> '{calibration,active}', 'false',
    'Personal timing is not applied a second time to manual dates');
select is(public.clear_wine_maturity_override_checked(
    'fc100000-0000-4000-8000-000000000110', public.get_wine_maturity('fc100000-0000-4000-8000-000000000110')->>'wine_identity_token') ->> 'effective_source',
    'reviewed_reference', 'Clearing manual dates restores reviewed advice');
reset role;

-- A package link carries the same exact release and the stated bottle size.
-- It must not silently match an unrelated vintage or format.
insert into public.wine_reference_entities(id, entity_type)
values ('fc100000-0000-4000-8000-000000000116', 'package');
insert into public.wine_reference_packages(id, release_id, volume_ml)
select 'fc100000-0000-4000-8000-000000000116', release_id, 750
from gate1_ids;
update public.wines set wine_reference_type = 'package',
    wine_reference_id = 'fc100000-0000-4000-8000-000000000116'
where id = 'fc100000-0000-4000-8000-000000000110';
select is(private.drinking_window_wine_context(
    'fc100000-0000-4000-8000-000000000110') ->> 'status', 'ready',
    'A confirmed package resolves to its canonical release');
select is(private.drinking_window_wine_context(
    'fc100000-0000-4000-8000-000000000110') ->> 'release_id',
    (select release_id::text from gate1_ids),
    'Package lineage preserves the exact vintage release');
select is(private.drinking_window_active_match(
    'fc100000-0000-4000-8000-000000000110') ->> 'reference_row_id',
    (select row_id::text from gate1_ids),
    'The published reader selects the exact window for a 750 ml package link');
select is(private.drinking_window_producer_rule_identity(
    'fc100000-0000-4000-8000-000000000110') ->> 'status', 'ok',
    'A package link also supports cellar-only producer rules');
update public.wines set format_ml = 1500
where id = 'fc100000-0000-4000-8000-000000000110';
select isnt(private.drinking_window_active_match(
    'fc100000-0000-4000-8000-000000000110') ->> 'status',
    'match',
    'Changing the bottle size cannot retain the package-specific window');

select * from finish();
rollback;
