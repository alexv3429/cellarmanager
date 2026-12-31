begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
insert into auth.users(id,email) values ('c0261000-0000-4000-8000-000000000001','evidence@example.test');
insert into public.enrichment_curator_eligibilities(user_id,display_name,profile_scopes,rationale,granted_by)
 values('c0261000-0000-4000-8000-000000000001','Curator',array['drinking-window'],'Synthetic identity test.','database-test');
set local request.jwt.claim.sub='c0261000-0000-4000-8000-000000000001';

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

create temporary table docs(label text primary key,id uuid);
insert into docs values ('family',pg_temp.archive('Zephyr Orchard','1.0.0','[
 {"id":"base","name":"Flint Ridge","year":2020,"grape":"Merlot"},
 {"id":"plot","name":"Flint Ridge Upper Terrace","year":2021,"ml":1500,"grape":"Syrah"},
 {"id":"special","name":"Flint Ridge Reserve","year":2022,"grape":"Cabernet Franc"},
 {"id":"other","name":"Night Sky","year":2023,"grape":"Pinot Noir"}]'));
select public.share_owned_editorial_profiles(array[id],true) from docs;
select is((select count(distinct canonical_id) from private.common_library_profile_canonical_intake
 where exchange_id=(select id from docs where label='family') and identity_kind='product'),4::bigint,
 'The generic wine, vineyard, commercial variant and unrelated sibling are distinct');
select is((select count(*) from private.common_library_editorial_window_shares
 where exchange_id=(select id from docs where label='family')),4::bigint,
 'All four eligible windows survive intake, including different vintages and formats');
select is((select count(*) from public.wine_reference_aliases where alias_value like 'Flint Ridge%'),0::bigint,
 'A substring match must not create self-reinforcing aliases');
select is((select count(distinct f.wine_entity_id) from docs d
 join private.common_library_editorial_shares s on s.exchange_id=d.id
 join public.common_library_fact_revisions f on f.id=s.revision_id
 join public.common_library_grape_facts g on g.revision_id=f.id
 where f.wine_entity_id=pg_temp.product(d.id,case g.grape_name when 'Merlot' then 'base'
   when 'Syrah' then 'plot' when 'Cabernet Franc' then 'special' when 'Pinot Noir' then 'other' end)),
 4::bigint,'Typed facts belong to the correct four canonical products');
insert into docs values ('reverse',pg_temp.archive('Solstice Winery','1.0.0','[
 {"id":"R1","name":"Flint Ridge Reserve"},{"id":"R2","name":"Flint Ridge Upper Terrace"},
 {"id":"R3","name":"Flint Ridge"}]'));
select public.share_owned_editorial_profiles(array[id],true) from docs where label='reverse';
select is((select count(distinct pg_temp.product(id,k)) from docs cross join unnest(array['R1','R2','R3']) k
 where label='reverse'),3::bigint,'Renamed IDs and reversed input also preserve siblings without any vintage');

-- An old auto-generated alias isn't evidence that a different named vineyard
-- is the base wine, even if region, appellation and color all agree.
insert into public.wine_reference_aliases(entity_id,entity_type,alias_value,normalized_value,source_name)
 select pg_temp.product(id,'base'),'product','Flint Ridge Terrace','flint ridge terrace','profile:'||id
 from docs where label='family';
insert into docs values ('later',pg_temp.archive('Zephyr Orchard','2.0.0','[
 {"id":"a","name":"Flint Ridge Terrace","year":2024},
 {"id":"b","name":"Flînt-Ridge","year":2023},
 {"id":"c","name":"Flint Ridge","color":"white"},
 {"id":"d","name":"Flint Ridge","appellation":"Synthetic Plateau"}]'));
select public.share_owned_editorial_profiles(array[id],true) from docs where label='later';
select is(pg_temp.product(t.id,'b'),pg_temp.product(b.id,'base'),'Accent and punctuation differences preserve identity')
 from docs b,docs t where b.label='family' and t.label='later';
select is((select count(distinct pg_temp.product(id,k)) from docs cross join unnest(array['a','b','c','d']) k
 where label='later'),4::bigint,'Contaminated aliases, incompatible colors and appellations never collapse siblings');

-- Direct aliases can be reused; an alias of an alias is not a declaration
-- about the canonical product. Never read a rejected sibling alias back.
insert into docs values ('terms',pg_temp.archive('Juniper Lantern','1.0.0','[
 {"id":"sun","name":"Amber Sky","aliases":["Ciel Doré"]},
 {"id":"dusk","name":"Amber Sky Reserve","aliases":["Amber Sky"]}]'));
select public.share_owned_editorial_profiles(array[id],true) from docs where label='terms';
insert into docs values ('syn',pg_temp.archive('Juniper Lantern','1.1.0','[
 {"id":"local","name":"Ciel Doré","aliases":["Borrowed Label"]}]'));
select public.share_owned_editorial_profiles(array[id],true) from docs where label='syn';
select is(pg_temp.product(t.id,'local'),pg_temp.product(b.id,'sun'),'Direct documented alias is reusable')
 from docs b,docs t where b.label='terms' and t.label='syn';
select is_empty($q$select from public.wine_reference_aliases where alias_value in ('Amber Sky','Borrowed Label')$q$,
 'Neither a sibling alias nor a second-hop alias can become a canonical synonym');
insert into docs values ('again',pg_temp.archive('Juniper Lantern','1.2.0','[
 {"id":"new","name":"Borrowed Label"},{"id":"old","name":"Amber Sky"}]'));
select public.share_owned_editorial_profiles(array[id],true) from docs where label='again';
select ok(pg_temp.product(t.id,'new')<>pg_temp.product(b.id,'sun') and pg_temp.product(t.id,'old')=pg_temp.product(b.id,'sun'),
 'Subsequent imports use the direct anchor and not a transitive association')
 from docs b,docs t where b.label='terms' and t.label='again';

-- Isolate each ordering on the same initial graph. Compare the partitions
-- of the submitted keys, not just the number of products: ABD/C and ABC/D
-- both have two products but give different advice to the same wines.
create function pg_temp.gate_sequence(sequence text) returns text[] language plpgsql as $$
declare
  definitions jsonb := '{
    "A":{"id":"old","name":"Sun Gate","classification":"Premier Cru","year":2017},
    "B":{"id":"current","name":"South Gate","classification":"Grand Cru","year":2024,
      "name_history":[{"name":"Sun Gate","through_vintage":2018,"source_ids":["doc"]}],
      "classification_history":[{"classification":"Premier Cru","from_year":1990,"to_year":2018,"source_ids":["doc"]}]},
    "C":{"id":"next","name":"South Gate","classification":"Grand Cru","year":2025},
    "D":{"id":"late","name":"Sun Gate","classification":"Premier Cru","year":2021}}';
  k text; exchange uuid; submissions uuid[] := '{}'; groups text[] := '{}'; original uuid[];
begin
  for n in 1..4 loop
    k := substr(sequence,n,1);
    exchange := pg_temp.archive('Mistral Oaks',strpos('ABCD',k)||'.0.0',jsonb_build_array(definitions->k));
    insert into docs values(k,exchange);
    perform public.share_owned_editorial_profiles(array[exchange],true);
    submissions := array_prepend(exchange,submissions);
    if n>=2 then
      groups := array_append(groups,(select string_agg(members,'/' order by members) from (
        select string_agg(label,'' order by label) as members
        from docs join private.common_library_profile_canonical_intake
          on exchange_id=id and identity_kind='product' and profile_key=definitions->label->>'id'
        where id=any(submissions) group by canonical_id
      ) partitions));
    end if;
  end loop;
  select array_agg(pg_temp.product(id,definitions->label->>'id') order by label)
    into original from docs where id=any(submissions);
  perform public.share_owned_editorial_profiles(submissions,true);
  if original is distinct from (select array_agg(pg_temp.product(id,definitions->label->>'id') order by label)
      from docs where id=any(submissions)) then raise exception 'Reprocessing changed a product association'; end if;
  -- Roll back only this synthetic sequence, retaining the local result.
  -- Each permutation must see the same producer and the same empty graph.
  raise sqlstate 'ZT261' using message='Reset synthetic lineage';
exception when sqlstate 'ZT261' then
  return groups;
end $$;

select is(pg_temp.gate_sequence('ABCD'),array['AB','ABC','ABC/D'],'Old name first: current name continues without repeating history');
select is(pg_temp.gate_sequence('BACD'),array['AB','ABC','ABC/D'],'New name first: the same identities survive');
select is(pg_temp.gate_sequence('ABDC'),array['AB','AB/D','ABC/D'],'Old name first: the former name and grade expire together');
select is(pg_temp.gate_sequence('BADC'),array['AB','AB/D','ABC/D'],'New name first: a late old name cannot displace the current product');
select is(pg_temp.gate_sequence('BDCA'),array['B/D','BC/D','ABC/D'],'An earlier vintage follows its dated declaration even if the reused name arrived first');
select is(pg_temp.gate_sequence('ADBC'),array['AD','AD','AD/C'],'If the old dates were already grouped, hold the partial bridge; do not reassign the originals');
select is(pg_temp.gate_sequence('ACBD'),array['A/C','A/C','A/C'],'If both products already exist, hold the conflicting rename and do not extend the expired name');

-- A dated bridge is evidence only for the corresponding period.
insert into docs values ('history',pg_temp.archive('Mistral Oaks','1.0.0','[
 {"id":"current","name":"South Gate","classification":"Grand Cru","year":2024,
  "name_history":[{"name":"Sun Gate","through_vintage":2018,"source_ids":["doc"]}],
  "classification_history":[{"classification":"Premier Cru","from_year":1990,"to_year":2018,"source_ids":["doc"]}]}]'));
select public.share_owned_editorial_profiles(array[id],true) from docs where label='history';
insert into docs values ('past',pg_temp.archive('Mistral Oaks','2.0.0','[
 {"id":"old","name":"Sun Gate","classification":"1er Cru","year":2017}]'));
select public.share_owned_editorial_profiles(array[id],true) from docs where label='past';
select is(pg_temp.product(t.id,'old'),pg_temp.product(b.id,'current'),'Sourced rename and reclassification cover the earlier vintage')
 from docs b,docs t where b.label='history' and t.label='past';
insert into docs values ('later_name',pg_temp.archive('Mistral Oaks','3.0.0','[
 {"id":"late","name":"Sun Gate","classification":"Grand Cru","year":2021},
 {"id":"low","name":"South Gate","classification":"Premier Cru","year":2023},
 {"id":"high","name":"South Gate","classification":"GC","year":2022}]'));
select public.share_owned_editorial_profiles(array[id],true) from docs where label='later_name';
select ok(pg_temp.product(t.id,'high')=pg_temp.product(b.id,'current')
 and pg_temp.product(t.id,'low')<>pg_temp.product(b.id,'current')
 and pg_temp.product(t.id,'late')<>pg_temp.product(b.id,'current'),
 'Class abbreviations are equivalent but a former name and former rank do not outlive their evidence')
 from docs b,docs t where b.label='history' and t.label='later_name';

insert into docs values ('incomplete',pg_temp.archive('Zephyr Orchard','3.0.0','[
 {"id":"none","name":"Flint Ridge","color":"other"},
 {"id":"nowhere","name":"Flint Ridge","region":""},
 {"id":"dup","name":"Pine Glade","year":2020},{"id":"dup2","name":"Pine Glade","year":2022},
 {"id":"unique","name":"Pebble Lake","year":2024}]'));
select public.share_owned_editorial_profiles(array[id],true) from docs where label='incomplete';
select is((select count(*) from private.common_library_profile_canonical_intake
 where exchange_id=(select id from docs where label='incomplete') and identity_kind='product'),1::bigint,
 'Unknown colors, absent geography and indistinguishable siblings cannot gain automatic mappings');
select is((select count(*) from docs cross join lateral jsonb_array_elements(
 public.get_common_library_producer_contribution_status(id)->'cuvees') e where label='incomplete'
 and e->>'status'='not_integrated' and e->>'reason' ~ 'Specify|Overlapping'),4::bigint,
 'The curator can distinguish insufficient evidence from a sibling collision');
select is((select count(*) from private.common_library_editorial_window_shares
 where exchange_id=(select id from docs where label='incomplete')),1::bigint,
 'Unresolved siblings cannot suppress an eligible independent window');
insert into docs values ('review',pg_temp.archive('Zephyr Orchard','4.0.0','[
 {"id":"omitted","name":"Flint Ridge","aliases":["Forbidden Alias"],"year":2012},
 {"id":"chosen","name":"Starlit Field","grape":"Syrah"}]'));
insert into private.common_library_profile_identity_decisions(exchange_id,identity_map,reason,reviewed_by)
 select t.id,jsonb_build_object('producer_id',p.producer_id,'cuvees',jsonb_build_object('chosen',p.id)),
 'Independent explicit mapping, with a withheld sibling.',auth.uid()
 from docs b join public.wine_reference_products p on p.id=pg_temp.product(b.id,'other')
 cross join docs t where b.label='family' and t.label='review';
select public.share_owned_editorial_profiles(array[id],true) from docs where label='review';
select ok(pg_temp.product(t.id,'chosen')=pg_temp.product(b.id,'other')
 and pg_temp.product(t.id,'omitted') is null,'A partial explicit mapping is authoritative, including its omission')
 from docs b,docs t where b.label='family' and t.label='review';
select is_empty($q$select from public.wine_reference_aliases where alias_value in ('Forbidden Alias','Starlit Field')$q$,
 'No alias leaks from an omission or inferred spelling');
select is_empty($q$select from private.common_library_profile_canonical_intake
 where exchange_id=(select id from docs where label='review') and identity_kind='release'$q$,
 'Withheld keys generate no release');

-- Authorize the same independent shapes in opposite orders, then retry
-- all exchanges in one reversed batch. Source IDs do not choose winners.
insert into docs values
 ('plain1',pg_temp.archive('Opal Quay','1.0.0','[{"id":"one","name":"High Water"}]')),
 ('named1',pg_temp.archive('Opal Quay','2.0.0','[{"id":"two","name":"High Water Quartz","year":2024}]')),
 ('plain2',pg_temp.archive('Moonlit Trail','1.0.0','[{"id":"uno","name":"High Water"}]')),
 ('named2',pg_temp.archive('Moonlit Trail','2.0.0','[{"id":"dos","name":"High Water Quartz","year":2024}]'));
select public.share_owned_editorial_profiles(array[id],true) from docs where label in ('plain1','named2');
select public.share_owned_editorial_profiles(array[id],true) from docs where label in ('named1','plain2');
select is((select count(distinct canonical_id) from docs join private.common_library_profile_canonical_intake
 on exchange_id=id where label in ('plain1','plain2','named1','named2') and identity_kind='product'),4::bigint,
 'A named sibling stays distinct whichever profile is authorized first');
create temporary table original_links as select p.* from private.common_library_profile_canonical_intake p join docs d on d.id=p.exchange_id;
select public.share_owned_editorial_profiles(array_agg(id order by label desc),true) from docs;
select set_eq('select * from original_links',
 'select p.* from private.common_library_profile_canonical_intake p join docs d on d.id=p.exchange_id',
 'A reversed batch retry changes no mapping, release or attribution');
select is((select count(*) from public.wine_reference_products p
 join public.wine_reference_producers a on a.id=p.producer_id where a.canonical_name in ('Opal Quay','Moonlit Trail')),
 4::bigint,'Retries leave no additional canonical products');

-- Canonical products are name-only; do not treat an absence of evidence
-- as a match, or mint a duplicate just because the graph is incomplete.
with fresh as (insert into public.wine_reference_entities(entity_type) values('product') returning id)
 insert into public.wine_reference_products(id,producer_id,canonical_name)
 select fresh.id,p.id,'Quiet Reach' from fresh,public.wine_reference_producers p where p.canonical_name='Zephyr Orchard';
insert into public.enrichment_place_aliases(place_id,alias_value)
 select id,'Banks District' from public.enrichment_places where canonical_name='Synthetic Banks';
insert into docs values ('geo',pg_temp.archive('Zephyr Orchard','5.0.0','[
 {"id":"bare","name":"Quiet Reach"},{"id":"district","name":"Night Sky","appellation":"Banks District"}]'));
select public.share_owned_editorial_profiles(array[id],true) from docs where label='geo';
select is(pg_temp.product(t.id,'district'),pg_temp.product(b.id,'other'),'A documented place alias does not duplicate a product')
 from docs b,docs t where b.label='family' and t.label='geo';
select ok(pg_temp.product(id,'bare') is null and
 (select count(*)=1 from public.wine_reference_products where canonical_name='Quiet Reach'),
 'A name-only candidate lacks positive color and geography evidence') from docs where label='geo';
select ok(not has_function_privilege('authenticated','private.editorial_product_plan(jsonb,uuid,jsonb)','execute')
 and not has_function_privilege('anon','private.editorial_product_terms(jsonb,jsonb)','execute'),
 'Private source definitions are not exposed through the planner');

-- Simulate an alias admitted by the old loop before it saw a sibling.
insert into public.wine_reference_aliases(entity_id,entity_type,alias_value,normalized_value,source_name)
 select pg_temp.product(id,'dusk'),'product','Amber Sky','amber sky','profile:'||id from docs where label='terms';
insert into docs values ('clean',pg_temp.archive('Juniper Lantern','1.3.0','[
 {"id":"sunrise","name":"Amber Sky"}]'));
select public.share_owned_editorial_profiles(array[id],true) from docs where label='clean';
select is(pg_temp.product(t.id,'sunrise'),pg_temp.product(b.id,'sun'),
 'An old sibling alias cannot contradict the direct identity')
 from docs b,docs t where b.label='terms' and t.label='clean';
select is((select cardinality(x.vintages) from docs d join private.drinking_window_profile_exchanges e on e.id=d.id
 cross join lateral private.editorial_product_terms(e.document#>'{cuvees,0}',jsonb_set(e.document,
   '{exact_release_calibrations,0,release_existence,source_ids}','["absent"]')) x where d.label='past'),0,
 'An unsupported vintage cannot open a dated identity bridge');

insert into docs values ('foundation',pg_temp.archive('Cedar Rise','1.0.0','[
 {"id":"current","name":"South Gate","classification":"Grand Cru","year":2024,
  "classification_history":[{"classification":"Premier Cru","from_year":1990,"to_year":2018,"source_ids":["doc"]}]}]'));
select public.share_owned_editorial_profiles(array[id],true) from docs where label='foundation';
insert into docs values ('grade',pg_temp.archive('Cedar Rise','4.0.0','[
 {"id":"same","name":"South Gate","classification":"Premier Cru","year":2016}]'));
select public.share_owned_editorial_profiles(array[id],true) from docs where label='grade';
insert into docs values ('repeat',pg_temp.archive('Cedar Rise','5.0.0','[
 {"id":"same","name":"South Gate","classification":"Grand Cru","year":2024}]'));
select public.share_owned_editorial_profiles(array[id],true) from docs where label='repeat';
select is(pg_temp.product(t.id,'same'),pg_temp.product(b.id,'current'),
 'The historical classification is valid during its documented period')
 from docs b,docs t where b.label='foundation' and t.label='grade';
select is(pg_temp.product(t.id,'same'),pg_temp.product(b.id,'current'),
 'The current classification still resolves after a dated old classification')
 from docs b,docs t where b.label='foundation' and t.label='repeat';
-- A grant may predate the first intake. It does not imply a prior decision.
insert into docs values ('granted',pg_temp.archive('Glacier Falls','1.0.0','[
 {"id":"first","name":"Mist Garden","grape":"Syrah"}]'));
insert into private.common_library_owned_editorial_profiles(exchange_id,document_sha256,authorized_by)
 select e.id,e.document_sha256,auth.uid() from private.drinking_window_profile_exchanges e
 join docs d on e.id=d.id where d.label='granted';
select public.share_owned_editorial_profiles(array[id],true) from docs where label='granted';
select isnt(pg_temp.product(id,'first'),null::uuid,'An authorized profile can receive its first product mapping')
 from docs where label='granted';
select * from finish();
rollback;
