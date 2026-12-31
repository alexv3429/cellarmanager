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

insert into public.enrichment_places(id,place_type,canonical_name,country_code)
 values('b8770000-0000-4567-8000-000000000010','region','Test Valley','FR');
insert into public.enrichment_places(id,place_type,canonical_name,country_code,parent_id)
select id::uuid,'appellation',place,'FR','b8770000-0000-4567-8000-000000000010'
from (values ('b8770000-0000-4567-8000-000000000011','Coral Plain'),
             ('b8770000-0000-4567-8000-000000000012','Coral Plain Hills')) v(id,place);
insert into public.enrichment_place_aliases(place_id,alias_value) values
 ('b8770000-0000-4567-8000-000000000011','Rose Shoal'),
 ('b8770000-0000-4567-8000-000000000011','Garnet Bank');

create temp table profile as
select (public.import_drinking_window_profile_exchange(jsonb_build_object(
  'format','cellarmanager.producer_research','schema_version','1.1.0','dataset_version','1.0.0',
  'scope','producer_independent_of_any_household','status','draft_for_curator_review','language','en',
  'import_policy',jsonb_build_object('no_direct_production_publication',true,'review_required',true),
  'producer',jsonb_build_object('name','Solstice Hill','country','France','region','Test Valley'),
  'cuvees',(select jsonb_agg(jsonb_build_object('region','Test Valley','appellation','Coral Plain',
    'color','red','identity_status','source_supported','source_ids',array['doc'])||item)
    from jsonb_array_elements('[
      {"id":"compound","name":"Coral Plain Windy Shelf"},
      {"id":"compound-alias","name":"Rose Shoal Ivory Vista","appellation":"Rose Shoal"},
      {"id":"graded","name":"Sky View Terrace","classification":"Premier Cru","aliases":["Sky View 1er Cru"]},
      {"id":"prefixed","name":"Coral Plain Windmill Heights","aliases":["Coral Plain Windmill"]},
      {"id":"literal","name":"Flint Ridge"},
      {"id":"aliased","name":"Dawn Terrace","appellation":"Rose Shoal"}
    ]') item),
  'exact_release_calibrations','[]'::jsonb,
  'sources',jsonb_build_array(jsonb_build_object('id','doc','title','Synthetic reference','url','https://example.test/soil'))
))->>'id')::uuid id;
select public.share_owned_editorial_profiles(array[id],true) from profile;
create temp table products as
select profile_key,canonical_id from private.common_library_profile_canonical_intake
where exchange_id=(select id from profile) and identity_kind='product';
create function pg_temp.match_key(label text, hue text default 'red', yr integer default 2020,
  ml integer default 750, place text default 'Coral Plain') returns text language sql stable as $$
 select profile_key from pg_temp.products where canonical_id::text=
   private.common_library_import_context_match('b8770000-0000-4567-8000-000000000002',
     'Solstice Hill',label,yr,hue,ml,'Test Valley',place)->>'product_id'
$$;

select is(pg_temp.match_key('Windy Shelf',place=>'Garnet Bank'),'compound',
 'An established alias corroborates the canonical prefix of a complete designation');
select is(pg_temp.match_key('Ivory Vista'),'compound-alias',
 'An appellation alias in the profile can prefix a complete designation');
select is(pg_temp.match_key('Windmill'),'prefixed','The source explicitly supplies the full alias with the place');
select is(pg_temp.match_key('Sky View',place=>'Coral Plain 1C'),'graded',
 'An explicit grade can complete the directly documented alias');
select is(pg_temp.match_key('Sky View',place=>'Coral Plain GC'),null,
 'A classified alias cannot cross grades');
select is(pg_temp.match_key('Flint Ridge'),'literal','Canonical appellations match');
select is(pg_temp.match_key('Flint Ridge',place=>'Rose Shoal'),'literal','Wine alone uses an alias');
select is(pg_temp.match_key('Dawn Terrace',place=>'Rose Shoal'),'aliased','Both use the same alias');
select is(pg_temp.match_key('Dawn Terrace'),'aliased','Profile alone uses an alias');
select is(pg_temp.match_key('Dawn Terrace',place=>'Garnet Bank'),'aliased','Two aliases resolve independently');

insert into public.wine_reference_entities(id,entity_type) values ('b8770000-0000-4567-8000-000000000020','release');
insert into public.wine_reference_releases(id,product_id,vintage_year)
select 'b8770000-0000-4567-8000-000000000020',canonical_id,2020 from products where profile_key='aliased';
insert into public.drinking_window_reference_versions(id,version_number)
 values('b8770000-0000-4567-8000-000000000021',998763);
insert into public.drinking_window_reference_rows
 (version_id,scope,producer_id,product_id,release_id,appellation_id,region_id,
  wine_color,vintage_year,format_ml,all_at_scope,first_trial_year,best_start_year,best_end_year,rationale)
select 'b8770000-0000-4567-8000-000000000021','release',p.producer_id,p.id,
 'b8770000-0000-4567-8000-000000000020','b8770000-0000-4567-8000-000000000011',
 'b8770000-0000-4567-8000-000000000010','red',2020,750,true,2023,2026,2035,'Synthetic geographical evidence'
from public.wine_reference_products p join products k on k.canonical_id=p.id where k.profile_key='aliased';
select set_config('app.drinking_window_publication','on',true);
update public.drinking_window_reference_versions v set status='active',published_at=now(),
 content_sha256=public.drinking_window_draft_fingerprint(v.id)
where v.id='b8770000-0000-4567-8000-000000000021';
insert into public.wines(household_id,producer,cuvee,vintage,color,area,appellation,format_ml)
select 'b8770000-0000-4567-8000-000000000002','Solstice Hill','Dawn Terrace',2020,'red','Test Valley',place,750
from (values ('Coral Plain'),('Garnet Bank')) v(place);
select is((select count(*) from public.wines w cross join lateral private.drinking_window_wine_reference_lineage(w) l
 where w.household_id='b8770000-0000-4567-8000-000000000002' and l.release_id='b8770000-0000-4567-8000-000000000020'),
 2::bigint,'Stored wines retain their release with an active window in both directions');
select is(pg_temp.match_key('Dawn Terrace',place=>'Garnet Bank'),'aliased','Import still resolves with an active window');
select is(pg_temp.match_key('Flint Ridge',place=>'Coral Plain Hills'),null,'Neither prefix nor shared parent is proof');
select is(pg_temp.match_key('Flint Ridge',place=>'Coral Plain North'),null,'A prefix alone cannot establish a place');
insert into public.enrichment_places(id,place_type,canonical_name,country_code)
 values('b8770000-0000-4567-8000-000000000022','region','Other Valley','FR');
select is(private.common_library_import_context_match('b8770000-0000-4567-8000-000000000002',
 'Solstice Hill','Dawn Terrace',2020,'red',750,'Other Valley','Garnet Bank')->>'product_id',
 null,'An incompatible explicit region vetoes matching aliases');
insert into public.enrichment_places(place_type,canonical_name,country_code,parent_id)
 values('appellation','Rose Shoal','FR','b8770000-0000-4567-8000-000000000010');
select is(pg_temp.match_key('Flint Ridge',place=>'Rose Shoal'),null,'An ambiguous wine alias is not proof');
select is(pg_temp.match_key('Dawn Terrace'),null,'An ambiguous profile alias is not proof');
select is(pg_temp.match_key('Dawn Terrace',place=>'Rose Shoal'),null,'An ambiguous spelling cannot prove itself');
select ok(private.wine_product_same_place('{}',null,'b8770000-0000-4567-8000-000000000010',
 'unlisted plain','Unlisted Plain','Test Valley','France',false),'Identical unindexed labels remain usable');
select is(private.wine_product_same_place('{}',null,'b8770000-0000-4567-8000-000000000022',
 'unlisted plain','Unlisted Plain','Test Valley','France',false),false,'Unindexed names cannot override a region conflict');
select is(private.wine_product_same_place('{}','b8770000-0000-4567-8000-000000000012',
 'b8770000-0000-4567-8000-000000000010','coral plain premier cru','Coral Plain','Test Valley','France',false),
 false,'A grade suffix cannot override contradictory geographical evidence');
select is(private.wine_product_same_place(array['b8770000-0000-4567-8000-000000000011'::uuid],null,null,
 'garnet bank','Coral Plain','Test Valley','Italy',false),false,'A conflicting country vetoes an exact alias');
select is(private.wine_product_same_place(array['b8770000-0000-4567-8000-000000000011'::uuid],null,null,
 'garnet bank','Coral Plain — Description','Test Valley','France',false,true),true,
 'A reviewed alias with a descriptive note retains the independently identified appellation');
select is(private.wine_product_same_place(array['b8770000-0000-4567-8000-000000000011'::uuid],null,null,
 'garnet bank','Coral Plain — Coral Plain Hills','Test Valley','France',false,true),false,
 'A reviewed alias with a conflicting indexed qualifier stays unresolved');
select * from finish();
rollback;
