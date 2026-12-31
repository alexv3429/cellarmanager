begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
insert into auth.users(id,email) values ('f0276000-0000-4567-8000-000000000001','country@example.test');
insert into public.households(id,name) values ('f0276000-0000-4567-8000-000000000002','Resolver');
insert into public.household_members(household_id,user_id,role)
 values ('f0276000-0000-4567-8000-000000000002','f0276000-0000-4567-8000-000000000001','owner');
insert into public.enrichment_curator_eligibilities(user_id,display_name,profile_scopes,rationale,granted_by)
 values('f0276000-0000-4567-8000-000000000001','Curator',array['drinking-window'],'Synthetic identity test.','database-test');
set local request.jwt.claim.sub='f0276000-0000-4567-8000-000000000001';


-- A country spelling is not an alias for an appellation. Exercise both
-- comparisons through authorized documentary intake and the actual wine path.
insert into public.enrichment_places(id,place_type,canonical_name,country_code) values
 ('f0276000-0000-4567-8000-000000000010','region','Crystal Estuary','DE'),
 ('f0276000-0000-4567-8000-000000000011','country','Example Republic','DE'),
 ('f0276000-0000-4567-8000-000000000012','country','Border Republic','AT');
insert into public.enrichment_places(id,place_type,canonical_name,country_code,parent_id) values
 ('f0276000-0000-4567-8000-000000000020','appellation','Quartz Ridge','DE','f0276000-0000-4567-8000-000000000010'),
 ('f0276000-0000-4567-8000-000000000021','appellation','Quartz Ridge Hills','DE','f0276000-0000-4567-8000-000000000010');
insert into public.enrichment_place_aliases(place_id,alias_value) values
 ('f0276000-0000-4567-8000-000000000020','Ivory Shelf'),
 ('f0276000-0000-4567-8000-000000000020','White Terraces'),
 ('f0276000-0000-4567-8000-000000000011','Northern Republic'),
 ('f0276000-0000-4567-8000-000000000011','Border Republic');

create temporary table examples(estate text, country text, expected boolean, doc uuid);
insert into examples(estate,country,expected) values
 ('Winter Compass','DE',true), ('Harbor Orchard','Germany',true),
 ('Star Compass','Allemagne',true), ('Glacier Vale','Deutschland',true),
 ('West Wind','Example Republic',true), ('Forest Vale','Northern Republic',true),
 ('Crystal Oak','Border Republic',false), ('Granite Bank','AT',false),
 ('Golden Firs','Not a registered country',false);

update examples set doc=(public.import_drinking_window_profile_exchange(jsonb_build_object(
 'format','cellarmanager.producer_research','schema_version','1.1.0','dataset_version','1.0.0',
 'scope','producer_independent_of_any_household','status','draft_for_curator_review','language','en',
 'import_policy',jsonb_build_object('no_direct_production_publication',true,'review_required',true),
 'producer',jsonb_build_object('name',estate,'country',country,'region','Crystal Estuary'),
 'cuvees','[{"id":"slope","name":"Stone Lantern","color":"red","region":"Crystal Estuary",
 "appellation":"Ivory Shelf","identity_status":"source_supported","source_ids":["catalogue"]}]'::jsonb,
 'exact_release_calibrations','[]'::jsonb,
 'sources','[{"id":"catalogue","title":"Synthetic estate register","url":"https://example.test/estate"}]'::jsonb
))->>'id')::uuid;
select public.share_owned_editorial_profiles(array[doc],true) from examples;

create function pg_temp.match_country(estate text, place text, color text default 'red') returns uuid
language sql stable as $$
 select (private.common_library_import_context_match('f0276000-0000-4567-8000-000000000002',
    estate,'Stone Lantern',2020,color,750,'Crystal Estuary',place)->>'product_id')::uuid
$$;
select is(count(*),9::bigint,'All synthetic sources contributed a product')
from examples e join private.common_library_profile_canonical_intake i
 on i.exchange_id=e.doc and i.identity_kind='product' and i.profile_key='slope';
select is(pg_temp.match_country(e.estate,'White Terraces'),
 case when e.expected then i.canonical_id end, 'Country evidence: '||e.country)
from examples e join private.common_library_profile_canonical_intake i
 on i.exchange_id=e.doc and i.identity_kind='product' and i.profile_key='slope' order by e.estate;
select is(pg_temp.match_country('Harbor Orchard','Quartz Ridge Hills'),null,
 'A common region and a geographical prefix do not prove the same appellation');
select is(pg_temp.match_country('Harbor Orchard','Quartz Ridge','white'),null,
 'A compatible country never overrides a color conflict');
select is(pg_temp.match_country('Star Compass','Quartz Ridge GC'),null,
 'A registered appellation does not establish a different classification');

-- A country alias is not allowed to contradict a code, nor can a dangling
-- country silently erase an otherwise meaningful geographical constraint.
insert into public.enrichment_place_aliases(place_id,alias_value) values
 ('f0276000-0000-4567-8000-000000000012','Germany'),
 ('f0276000-0000-4567-8000-000000000012','DE');
select is(pg_temp.match_country('Harbor Orchard','White Terraces'),null,
 'A country record contradicting a known country name vetoes the match');
select is(pg_temp.match_country('Winter Compass','White Terraces'),null,
 'A conflicting alias cannot override an explicit country code');
update public.enrichment_places set country_code=null
 where id='f0276000-0000-4567-8000-000000000011';
select is(pg_temp.match_country('Forest Vale','White Terraces'),null,
 'A country alias with no usable country code cannot establish compatibility');
select * from finish();
rollback;
