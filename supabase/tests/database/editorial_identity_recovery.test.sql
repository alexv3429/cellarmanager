begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
insert into auth.users(id,email) values ('c0264000-0000-4000-8000-000000000001','recovery@example.test');
insert into public.enrichment_curator_eligibilities(user_id,display_name,profile_scopes,rationale,granted_by)
 values('c0264000-0000-4000-8000-000000000001','Curator',array['drinking-window'],'Synthetic identity test.','database-test');
set local request.jwt.claim.sub='c0264000-0000-4000-8000-000000000001';

create function pg_temp.archive(estate text, version text, definitions jsonb)
returns uuid language sql as $$
 with entries as (
   select item,n from jsonb_array_elements(definitions) with ordinality t(item,n)
 )
 select (public.import_drinking_window_profile_exchange(jsonb_build_object(
   'format','cellarmanager.producer_research','schema_version','1.1.0','dataset_version',version,
   'scope','producer_independent_of_any_household','status','draft_for_curator_review','language','en',
   'import_policy',jsonb_build_object('no_direct_production_publication',true,'review_required',true),
   'producer',jsonb_build_object('name',estate,'country','France','region','Synthetic Estuary'),
   'cuvees',(select jsonb_agg(jsonb_build_object(
     'region','Synthetic Estuary','appellation','Synthetic Banks','color','red',
     'identity_status','source_supported','source_ids',array['doc'])||(item-'year'-'ml') order by n) from entries),
   'exact_release_calibrations',coalesce((select jsonb_agg(jsonb_build_object(
     'cuvee_id',item->>'id','vintage',item->'year','format_ml',coalesce((item->>'ml')::int,750),
     'release_existence',jsonb_build_object('status','confirmed_by_named_vintage_source','source_ids',array['doc']),
     'proposal',jsonb_build_object('first_trial_year',2026,'best_start_year',2029,'best_end_year',2035,
       'date_origin','curator_model_estimate_not_source_fact','rationale','An independent synthetic estimate.',
       'supporting_source_ids',array['doc'],'supporting_source_urls',array['https://example.test/evidence']))
     order by n) from entries where item ? 'year'),'[]'::jsonb),
   'sources',jsonb_build_array(jsonb_build_object('id','doc','title','Synthetic reference','url','https://example.test/evidence'))
 ))->>'id')::uuid
$$;
create function pg_temp.product(doc uuid,k text) returns uuid language sql stable as $$
 select canonical_id from private.common_library_profile_canonical_intake
 where exchange_id=doc and identity_kind='product' and profile_key=k
$$;

-- Seed historical automatic bindings, not a bypass of the current planner:
-- only the intake ledger and the canonical catalogue predate authorization.
create temporary table fixtures(case_name text, doc uuid, producer uuid, product uuid, vintage uuid);
insert into fixtures
select name,pg_temp.archive(name,'1.0.0',defs),gen_random_uuid(),gen_random_uuid(),gen_random_uuid()
from (values
 ('River Song', '[{"id":"base","name":"Oak Field","year":2020},{"id":"side","name":"Oak Field Ridge","year":2021}]'::jsonb),
 ('North Wood', '[{"id":"side","name":"Oak Field Ridge","year":2021},{"id":"base","name":"Oak Field","year":2020}]'),
 ('Forest Path', '[{"id":"base","name":"Oak Field"},{"id":"side","name":"Oak Field Ridge"}]'),
 ('Cedar Lake', '[{"id":"base","name":"Oak Field","year":2020},{"id":"side","name":"Oak Field Ridge","year":2021,"grape":"Merlot"}]'),
 ('Lost Pines', '[{"id":"base","name":"Oak Field","year":2020},{"id":"side","name":"Oak Field Ridge","year":2021}]'),
 ('Seaside Pines', '[{"id":"base","name":"Oak Field","year":2020,"name_history":[{"name":"Sun Rise","through_vintage":2015,"source_ids":["doc"]}]},{"id":"side","name":"Oak Field Ridge","aliases":["Sun Rise"],"year":2021}]'),
 ('East Lake', '[{"id":"base","name":"Oak Field","year":2020},{"id":"side","name":"Oak Field Ridge","year":2021}]')
) x(name,defs);
insert into public.wine_reference_entities(id,entity_type)
 select producer,'producer' from fixtures union all select product,'product' from fixtures
 union all select vintage,'release' from fixtures where case_name<>'Forest Path';
insert into public.wine_reference_producers(id,canonical_name) select producer,case_name from fixtures;
insert into public.wine_reference_products(id,producer_id,canonical_name) select product,producer,'Oak Field' from fixtures;
insert into public.wine_reference_releases(id,product_id,vintage_year)
 select vintage,product,2021 from fixtures where case_name<>'Forest Path';
insert into private.common_library_profile_canonical_intake(exchange_id,identity_kind,profile_key,canonical_id)
 select doc,'producer','producer',producer from fixtures
 union all select doc,'product',k,product from fixtures cross join unnest(array['base','side']) k
 union all select doc,'release','side:2021',vintage from fixtures where case_name<>'Forest Path';
insert into public.wine_reference_aliases(entity_type,entity_id,alias_value,normalized_value,source_name)
 select 'product',product,'Oak Field Ridge','oak field ridge','profile:'||doc from fixtures;
select public.share_owned_editorial_profiles(array[doc],true) from fixtures;
insert into private.common_library_profile_identity_decisions(exchange_id,identity_map,reason,reviewed_by)
 select doc,jsonb_build_object('producer_id',producer,'cuvees',jsonb_build_object('base',product)),
 'Curator deliberately withheld the second definition.',auth.uid() from fixtures where case_name='East Lake';

insert into private.drinking_window_profile_lwin_reviews(exchange_id,cuvee_id,producer_id,product_id,lwin7,curator_id,review_reason)
 select doc,'side',producer,product,'1234501',auth.uid(),'A separate recorded LWIN association must remain binding.'
 from fixtures where case_name='Lost Pines';

-- The collision guard in migration 272 would now exclude this legacy row.
insert into public.enrichment_places(id,place_type,canonical_name,country_code)
 values('c0264000-0000-4000-8000-000000000002','region','Synthetic Estuary','FR');
insert into public.enrichment_places(id,place_type,canonical_name,country_code,parent_id)
 values('c0264000-0000-4000-8000-000000000003','appellation','Synthetic Banks','FR','c0264000-0000-4000-8000-000000000002');
insert into public.drinking_window_reference_rows(version_id,scope,producer_id,product_id,release_id,
  region_id,appellation_id,wine_color,vintage_year,format_ml,all_at_scope,first_trial_year,best_start_year,best_end_year,rationale)
select private.common_library_editorial_workspace_id(),'release',producer,product,vintage,
  'c0264000-0000-4000-8000-000000000002','c0264000-0000-4000-8000-000000000003','red',2021,750,true,2026,2029,2035,'An independent synthetic estimate.'
from fixtures where case_name in ('River Song','North Wood');
insert into private.drinking_window_profile_exchange_links(exchange_id,version_id,reference_row_id,source_key,approved_by)
select f.doc,r.version_id,r.id,'side · 2021 · 750 ml',auth.uid()
from fixtures f join public.drinking_window_reference_rows r on r.release_id=f.vintage
where f.case_name in ('River Song','North Wood');
insert into private.common_library_editorial_window_shares(reference_row_id,exchange_id,content_sha256,authorized_by)
select l.reference_row_id,l.exchange_id,private.common_library_editorial_window_fingerprint(l.reference_row_id),auth.uid()
from private.drinking_window_profile_exchange_links l join fixtures f on f.doc=l.exchange_id
where l.source_key='side · 2021 · 750 ml';

create temporary table previous_windows as
 select s.exchange_id, r.id,r.product_id,r.release_id,r.first_trial_year,r.best_start_year,r.best_end_year,s.content_sha256
 from public.drinking_window_reference_rows r join private.common_library_editorial_window_shares s on s.reference_row_id=r.id
 join fixtures f on f.doc=s.exchange_id and r.release_id=f.vintage;

select ok((select bool_and(pg_temp.product(doc,'side')=product) from fixtures),'Historical siblings share one product');
select is((select count(*) from previous_windows where exchange_id in
 (select doc from fixtures where case_name in ('River Song','North Wood'))),2::bigint,'Two misattributed editorial estimates before repair');
select is(private.recover_editorial_products(),2,'Exactly two independent separations, irrespective of document order');
select ok((select bool_and(pg_temp.product(doc,'base')=product and
  (pg_temp.product(doc,'side')<>product)=(case_name in ('River Song','North Wood'))) from fixtures),
 'An unsupported sibling, an exclusive immutable fact and a deliberate omission remain untouched');
select is((select count(*) from fixtures f join previous_windows old on old.exchange_id=f.doc
 join public.drinking_window_reference_rows r on r.id=old.id
 join public.wine_reference_releases v on v.id=r.release_id
 join private.common_library_editorial_window_shares s on s.reference_row_id=r.id
 join private.editorial_product_recoveries j on j.exchange_id=f.doc
 where v.product_id=r.product_id and v.vintage_year=2021 and r.release_id<>old.release_id
 and r.product_id=pg_temp.product(doc,'side') and s.exchange_id=f.doc
 and (r.first_trial_year,r.best_start_year,r.best_end_year)=(old.first_trial_year,old.best_start_year,old.best_end_year)
 and s.content_sha256=private.common_library_editorial_window_fingerprint(r.id)
 and j.draft_bindings->0->>'from'=old.content_sha256 and j.original_product=f.product
 and j.release_bindings->0->>'from'=f.vintage::text),2::bigint,
 'Exact release, existing dates, share, old fingerprint and release journal survive');
select is((select count(*) from fixtures f join public.wine_reference_aliases a
 on a.entity_id=pg_temp.product(f.doc,'side') and a.entity_id<>f.product
 where a.source_name='profile:'||f.doc),2::bigint,'Only attributable aliases moved');
select ok((select bool_and(pg_temp.product(doc,'side')=product) from fixtures
 where case_name in ('Lost Pines','Seaside Pines')), 'Independent LWIN reviews and competing former names veto automatic separation');
select is(private.recover_editorial_products(),0,'Replaying the plan changes nothing');
select is((select count(*) from private.editorial_product_recoveries),2::bigint,'No duplicate receipts');
select ok(not has_function_privilege('authenticated','private.recover_editorial_products()','execute')
 and not has_table_privilege('authenticated','private.editorial_product_recoveries','select'),
 'No client access to the repair function or private receipts');
select * from finish();
rollback;
