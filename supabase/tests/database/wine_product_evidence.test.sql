begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
insert into auth.users(id,email) values ('b8770000-0000-4567-8000-000000000001','resolver@example.test');
insert into public.households(id,name) values ('b8770000-0000-4567-8000-000000000002','Resolver');
insert into public.household_members(household_id,user_id,role)
 values ('b8770000-0000-4567-8000-000000000002','b8770000-0000-4567-8000-000000000001','owner');
insert into public.enrichment_curator_eligibilities(user_id,display_name,profile_scopes,rationale,granted_by)
 values('b8770000-0000-4567-8000-000000000001','Curator',array['drinking-window'],'Synthetic identity test.','database-test');
set local request.jwt.claim.sub='b8770000-0000-4567-8000-000000000001';

-- Exercise both the canonical graph and the server's real import resolver.
create temp table profile as
select (public.import_drinking_window_profile_exchange(jsonb_build_object(
  'format','cellarmanager.producer_research','schema_version','1.1.0','dataset_version','1.0.0',
  'scope','producer_independent_of_any_household','status','draft_for_curator_review','language','en',
  'import_policy',jsonb_build_object('no_direct_production_publication',true,'review_required',true),
  'producer',jsonb_build_object('name','Solstice Hill','country','France','region','Test Valley'),
  'cuvees',(select jsonb_agg(jsonb_build_object('region','Test Valley','appellation','Opal Vale',
    'color','red','identity_status','source_supported','source_ids',array['doc'])||item)
    from jsonb_array_elements('[
      {"id":"base","name":"Orchard Ridge"},
      {"id":"south","name":"Orchard Ridge South Terrace","aliases":["South Terrace"]},
      {"id":"north","name":"Orchard Ridge North Terrace"},
      {"id":"special","name":"Orchard Ridge Reserve"},
      {"id":"pale","name":"Silver Rain Blanc","color":"white"},
      {"id":"dark","name":"Silver Rain Rouge"},
      {"id":"mag","name":"Cinder Tower","format_constraint_ml":1500},
      {"id":"lone","name":"Glass Meadow","aliases":["Vitrail"]},
      {"id":"prefix","name":"Reserve Glass Meadow"},
      {"id":"standard","name":"Valley Light Rouge"},
      {"id":"variant","name":"Valley Light Reserve Rouge"},
      {"id":"lone-variant","name":"Oak Lane Reserve"},
      {"id":"bare","name":"Marble Hollow"},
      {"id":"upper","name":"Marble Hollow Grand Cru","classification":"Grand Cru"},
      {"id":"cru","name":"Opal Vale Premier Cru Sunset Path","classification":"Premier Cru",
       "appellation":"Opal Vale Premier Cru Sunset Path","aliases":["Sunset Paths"]},
      {"id":"suffix","name":"West Winds Premier Cru","classification":"Premier Cru","appellation":"Opal Vale Premier Cru"},
      {"id":"color-base","name":"Frost Point Rouge"},
      {"id":"color-variant","name":"Frost Point Reserve"},
      {"id":"current","name":"Crescent Bluff","classification":"Grand Cru",
       "name_history":[{"name":"Sunset Bluff","through_vintage":2016,"source_ids":["doc"]}],
       "classification_history":[{"classification":"Premier Cru","from_year":1990,"to_year":2016,"source_ids":["doc"]}]}
    ]') item),
  'exact_release_calibrations','[]'::jsonb,
  'sources',jsonb_build_array(jsonb_build_object('id','doc','title','Synthetic reference','url','https://example.test/soil'))
))->>'id')::uuid id;
select public.share_owned_editorial_profiles(array[id],true) from profile;
create temp table products as
select profile_key,canonical_id from private.common_library_profile_canonical_intake
where exchange_id=(select id from profile) and identity_kind='product';
select is((select count(distinct canonical_id) from products),19::bigint,'The fixture has independent identities');
create function pg_temp.match_key(label text, hue text default 'red', yr integer default 2020,
  ml integer default 750, place text default 'Opal Vale') returns text language sql stable as $$
 select profile_key from pg_temp.products where canonical_id::text=
   private.common_library_import_context_match('b8770000-0000-4567-8000-000000000002',
     'Solstice Hill',label,yr,hue,ml,'Test Valley',place)->>'product_id'
$$;
select is(pg_temp.match_key('Orchard Ridge South Terrace'),'south','A full vineyard name beats a partial match');
select is(pg_temp.match_key('Orchard-Ridge Nôrth Terrace'),'north','Punctuation and accents preserve a named vineyard');
select is(pg_temp.match_key('Orchard Ridge Reserve'),'special','A commercial designation is meaningful');
select is(pg_temp.match_key('Orchard Ridge'),null,'The unqualified base is not proof against named siblings');
select is(pg_temp.match_key('South Terrace'),'south','Direct, sourced alias on the canonical definition');
select is(pg_temp.match_key('Silver Rain'),'dark','Compatible color separates otherwise similar labels');
select is(pg_temp.match_key('Silver Rain','white'),'pale','The opposite color resolves independently');
select is(pg_temp.match_key('Silver Rain',null),null,'No color cannot choose between variants');
select is(pg_temp.match_key('Cinder Tower'),null,'A format-specific cuvée does not apply to a different bottle');
select is(pg_temp.match_key('Cinder Tower','red',2020,1500),'mag','A matching documented format is usable');
select is(pg_temp.match_key('Vitrail'),'lone','Direct documented synonym without a window');
insert into public.wine_reference_aliases(entity_id,entity_type,alias_value,normalized_value,source_name)
 select canonical_id,'product','Borrowed Name','borrowed name','profile:'||id
 from products cross join profile where profile_key='lone';
select is(pg_temp.match_key('Borrowed Name'),null,'An inferred alias cannot serve as independent proof');

select is(pg_temp.match_key('Glass Meadow'),null,'A prefixed commercial variant cannot be ruled out');
select is(pg_temp.match_key('Valley Light Rouge'),null,'An internal qualifier cannot be assumed absent');
select is(pg_temp.match_key('Valley Light Reserve Rouge'),'variant','The full commercial designation is decisive');
select is(pg_temp.match_key('Crescent Bluff','red',2020,750,'Opal Vale GC'),'current','The current grade is compatible');
select is(pg_temp.match_key('Sunset Bluff','red',2015,750,'Opal Vale 1C'),'current','A documented historical name and grade identify the predecessor');
select is(pg_temp.match_key('Sunset Bluff','red',2020,750,'Opal Vale 1C'),null,'The historical name expires');
select is(pg_temp.match_key('Crescent Bluff','red',2020,750,'Opal Vale 1C'),null,'The former grade expires');
select is(pg_temp.match_key('Sunset Bluff','red',2015,750,'Opal Vale GC'),null,'The current grade cannot displace the historical grade');
select is(pg_temp.match_key('Orchard Ridge Reserve','red',2020,750,'Opal Vale Hills'),null,'A geographical prefix does not prove equivalence');

select is(pg_temp.match_key('Sunset Bluff','red',2020,750,'Opal Vale GC'),null,'The current grade cannot revive an expired name');
select is(pg_temp.match_key('Oak Lane'),null,'A lone qualified name cannot prove a missing designation');
select is(pg_temp.match_key('Marble Hollow'),null,'Unknown grade is not evidence against a classified sibling');
select is(pg_temp.match_key('Marble Hollow Grand Cru'),'upper','Explicit grade identifies a qualified sibling');
select is(pg_temp.match_key('Marble Hollow Grand Cru','red',2020,750,'Opal Vale 1C'),null,'Conflicting explicit grades veto the match');

select is(pg_temp.match_key('Sunset Path','red',2020,750,'Opal Vale 1C'),'cru','The full designation may repeat its classified vineyard');
select is(pg_temp.match_key('Sunset Paths','red',2020,750,'Opal Vale 1C'),'cru','A documented spelling can complete a classified designation');
select is(pg_temp.match_key('West Winds','red',2020,750,'Opal Vale 1C'),'suffix','A grade recorded on the appellation can complete the label');

select is(pg_temp.match_key('Frost Point'),null,'A redundant color suffix cannot disprove a sibling without that suffix');
select is(pg_temp.match_key('Frost Point Reserve'),'color-variant','The commercial sibling is still identifiable');

select * from finish();
rollback;
