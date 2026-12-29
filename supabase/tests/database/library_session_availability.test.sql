-- Independent household, real model lineage, no application writes retained.
-- The client-facing calls below each run under the normal eight-second cap.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
insert into auth.users(id,email) values ('c1010000-0000-4000-8000-000000000001','orchard-owner@example.test');
do $$begin
 perform public.install_pairing_knowledge();
 perform public.install_expanded_pairing_knowledge();
 perform public.install_refined_pairing_knowledge();
end$$;

create function pg_temp.ref(i int) returns uuid language sql immutable as $$
 select ('c1010000-0000-4000-8000-'||lpad(i::text,12,'0'))::uuid
$$;
insert into public.households(id,name) values (pg_temp.ref(10),'Orchard Lab');
insert into public.household_members(household_id,user_id,role)
 values(pg_temp.ref(10),'c1010000-0000-4000-8000-000000000001','owner');
insert into public.cellars(id,household_id,name)
 select pg_temp.ref(n+20),pg_temp.ref(10),'Gallery '||n from generate_series(1,5) n;
insert into public.locations(id,household_id,cellar_id,code,storage_purpose)
 select pg_temp.ref(n+100),pg_temp.ref(10),pg_temp.ref(21+(n-1)%5),'A'||n,'mixed' from generate_series(1,100) n;

-- Keep this data independent of the importer's choices: some holdings have
-- explicit product links, others have only their labels, and most have no file.
create temporary table labels as
select n,(n-1)/10+1 estate,
  coalesce((array['Cedar Estate 01','Blue Crossing','Eastwater','Flint Acres',
    'Moonrise Bend','High Lantern','Winding Oak','Pine Cottage','Cloud Brook',
    'Hillside Row','Thistle Garden','Chalk Stream','Silver Hollow','Dawn Ridge'])[(n-1)/10+1],
    'Cedar Estate '||lpad(((n-1)/10+1)::text,2,'0')) producer,
  case when n<=140 then (array['Parcel 001','Breeze','Willow','Apricot','Riverbank',
    'Stone Gate','Copper','Sunbeam','Equinox','Pavilion'])[(n-1)%10+1]
    else 'Parcel '||lpad(n::text,3,'0') end cuvee,
  2016+n%8 vintage,case when n%2=0 then 'red' else 'white' end color,
  case when n%2=0 then 'Monthelie' else 'Vire-Clesse' end appellation
from generate_series(1,900) n;

-- Distinct receipts for existence and editorial guidance. Exercise both
-- inherited shared exchanges and recipient-scoped documentary grants.
create temporary table dossiers as
with parcels as (
  select *, 'plot-'||n product_key, 'https://example.invalid/estate-'||estate||'/' base_url
  from labels where estate<=14
)
select estate,jsonb_build_object(
  'format','cellarmanager.producer_research','schema_version',case when estate<=4 then '1.2.0' else '1.1.0' end,
  'dataset_version','1.0.0','generated_on','2026-12-01','language','en',
  'status','draft_for_curator_review','scope','producer_independent_of_any_household',
  'producer',jsonb_build_object('id','estate-'||estate,'name',producer,'aliases','[]'::jsonb,
    'country','France','region','Bourgogne','source_ids','["catalog"]'::jsonb),
  'cuvees',jsonb_agg(jsonb_build_object(
    'id',product_key,'name',cuvee,'aliases',jsonb_build_array('Block '||n),'appellation',appellation,
    'region','Bourgogne','color',color,'identity_status','research_candidate_not_reviewed',
    'name_history','[]'::jsonb,'source_ids','["catalog"]'::jsonb,
    'vintage_existence_policy','never_infer_from_vintage_effect_or_name_history')
    || case when estate<=4 then jsonb_build_object('traits',jsonb_build_object(
      'sweetness',case when n%3=0 then 'off-dry' else 'dry' end)) else '{}'::jsonb end order by n),
  -- Nine dish items on each of 100 archived products: keep the full
  -- documentary workload, including wines that do not match this meal.
  'pairing_profiles',coalesce(jsonb_agg(jsonb_build_object(
    'cuvee_id',product_key,'scope','style_de_cuvee','confidence','medium',
    'hypothesis_basis','structural_inference_not_directly_tasted','source_ids','["tasting"]'::jsonb,
    'service',jsonb_build_object('temperature_c',jsonb_build_array(12,14)),
    'pairings',(select jsonb_agg(jsonb_build_object(
      'dish_key','orchard_plate_'||n||'_'||i,'strength',case when i=2 then 'avoid' else 'possible' end,
      'rationale','An independent synthetic preparation.','source_ids','["tasting"]'::jsonb) order by i)
      from generate_series(1,9) i)) order by n) filter(where estate>4),'[]'::jsonb),
  'vintage_effects','[]'::jsonb,
  'exact_release_calibrations',jsonb_agg(jsonb_build_object(
    'cuvee_id',product_key,'vintage',vintage,'format_ml',750,
    'release_existence',jsonb_build_object('status','confirmed_by_named_vintage_source',
      'source_ids','["catalog"]'::jsonb,'source_urls',jsonb_build_array(base_url||'catalog')),
    'proposal',jsonb_build_object('first_trial_year',vintage+6,'best_start_year',vintage+8,'best_end_year',vintage+14,
      'date_origin','curator_model_estimate_not_source_fact','confidence','medium',
      'rationale','Synthetic dated comparison for the selected bottle only.',
      'supporting_source_ids','["tasting"]'::jsonb,'supporting_source_urls',jsonb_build_array(base_url||'tasting'),
      'review_status','candidate_not_approved',
      'milestone_support','{"first_trial_year":"Opening","best_start_year":"Balance","best_end_year":"Preservation"}'::jsonb)) order by n),
  'structure_profiles',jsonb_agg(jsonb_build_object(
    'cuvee_id',product_key,'scope','cuvee_general_not_exact_release','color',color,
    'values_are','structural_inference_not_direct_tasting_not_measured_chemistry','confidence','medium',
    'traits_0_to_5',jsonb_build_object('body',2+n%3,'acidity',3,'tannin',n%2,'sweetness',0,'alcohol',3,
      'freshness',3,'savoury',2,'concentration',3),
    'aroma_families','[]'::jsonb,'source_ids','["tasting"]'::jsonb) order by n),
  'sources',(select jsonb_agg(jsonb_build_object(
    'id',i,'url',base_url||i,'title','Test '||i,'type','producer','checked_on','2026-11-30',
    'reuse','{"status":"rights_not_reviewed","store_raw_content":false,"pointer_candidate_only":true,
      "normalized_claim_publication":"requires_curator_and_rights_review"}'::jsonb) order by i)
    from unnest(array['catalog','tasting']) i),
  'import_policy','{"canonical_source_of_truth":"cellarmanager_postgresql","review_required":true,
    "no_direct_household_inventory_write":true,"no_direct_production_publication":true,
    "release_existence":"never_generate_releases_by_cartesian_product_of_cuvees_and_vintages",
    "unknown_dates":"omit_dates_entirely_rather_than_synthesize_when_uncorroborated"}'::jsonb
) doc from parcels group by estate,producer,base_url;
grant select on dossiers to authenticated;

-- The ordinary member below is not the curator who shares the exchanges.
insert into auth.users(id,email) values (pg_temp.ref(2),'orchard-editor@example.test');
insert into public.enrichment_curator_eligibilities(user_id,display_name,profile_scopes,rationale,granted_by)
 values(pg_temp.ref(2),'Synthetic curator',array['drinking-window'],'Synthetic release evidence.','database-test');
set local request.jwt.claim.sub='c1010000-0000-4000-8000-000000000002';
set local role authenticated;
do $$
declare exchanges uuid[];
begin
  select array_agg((public.import_drinking_window_profile_exchange(doc)->>'id')::uuid order by estate)
    into exchanges from dossiers where estate>4;
  perform public.share_owned_editorial_profiles(exchanges,true);
end$$;
reset role;
do $$
begin
  perform private.allow_library_document(doc,pg_temp.ref(10),array['identity','window','traits','fact'],
    (select jsonb_object_agg(s->>'id',s->>'url') from jsonb_array_elements(doc->'sources') s),
    'Isolated test only. Source pointers and intended circle verified independently.')
  from dossiers where estate<=4;
end$$;
set local request.jwt.claim.sub='c1010000-0000-4000-8000-000000000001';
set local role authenticated;
do $$
begin
  perform public.deposit_library_document(pg_temp.ref(10),'estate-'||estate||'.json',doc)
  from dossiers where estate<=4;
end$$;
reset role;
select ok((select count(distinct producer_id)=4 and count(distinct product_id)=40 and count(distinct vintage)=8
  and count(distinct release_id)=40 and bool_and(sources#>>'{0,id}'='tasting')
  from private.library_admitted_claims(pg_temp.ref(10)) where kind='window'),
  'Each documented release retains its own editorial evidence across eight vintages');

-- Real geographical ancestors and place aliases exercise both signature branches.
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml,area,appellation,
  wine_reference_type,wine_reference_id)
 select pg_temp.ref(1000+n),pg_temp.ref(10),producer,cuvee,vintage,color,750,'Bourgogne',appellation,
   case when canonical_id is not null then 'product' end,canonical_id
 from labels left join private.common_library_profile_canonical_intake
   on identity_kind='product' and profile_key='plot-'||n and estate between 5 and 9;
insert into public.holdings(household_id,wine_id,location_id,quantity)
 select pg_temp.ref(10),pg_temp.ref(1001+(n-1)%900),pg_temp.ref(101+(n-1+n/901)%100),
   case when n<=400 then 2 else 1 end from generate_series(1,1000) n;

insert into public.wine_enrichment_projections(
 household_id,wine_id,knowledge_version_id,projection_type,context_key,
 method,specificity,confidence,input_fingerprint,recommendation)
select household_id,w.id,private.enrichment_seed_uuid('knowledge:pairing-v6'),
 kind,case when kind='pairing' then 'wine-profile' else '' end,'curated-inference','region',0.8,
 case when kind='pairing' then private.wine_enrichment_input_fingerprint(w)
      else private.maturity_enrichment_input_fingerprint(w) end,
 case kind when 'pairing' then jsonb_build_object('wine_color',w.color,'traits',traits)
 when 'storage' then '{}'::jsonb else jsonb_build_object('schema_version',1,'state','ready',
 'urgency','ready','reasons','[]'::jsonb,'warnings','[]'::jsonb,'confidence_label','high',
 'first_trial_year',y-2,'best_start_year',y-1,'best_end_year',y+4,'drink_by_year',y+6,'traits',traits) end
from public.wines w cross join unnest(array['pairing','maturity','storage']) kind
cross join lateral (select extract(year from current_date)::integer + case when w.vintage=2023 then 3 else 0 end y,
 jsonb_build_object('body',case when color='white' then 2 else 3 end,'acidity',4,'tannin',2,'sweetness',0,
 'alcohol',3,'freshness',4,'savory',4,'concentration',2) traits) inputs
where w.household_id=pg_temp.ref(10) and (kind<>'storage' or w.id<=pg_temp.ref(1700));

insert into public.wine_enrichment_projection_profiles(projection_id,knowledge_version_id,profile_id,contribution_order)
 select p.id,p.knowledge_version_id,pp.profile_id,1 from public.wine_enrichment_projections p
 join public.wines w on w.id=p.wine_id
 join public.enrichment_place_aliases a on a.alias_value=w.appellation
 join public.enrichment_place_profiles pp on pp.place_id=a.place_id and pp.knowledge_version_id=p.knowledge_version_id and pp.wine_color=w.color
 where p.household_id=pg_temp.ref(10);
-- Authorize only pointer evidence in the disposable test installation.
update public.enrichment_source_policies set status='reviewed',effective_to=current_date,
 terms_checked_on=current_date,evidence_url='https://example.invalid/orchard',
 display_right='allowed',offline_sync_right='allowed',retention_right='allowed',
 cross_household_reuse_right='allowed',normalized_storage_right='prohibited',raw_payload_storage_right='prohibited'
 where id in (select e.source_policy_id from public.enrichment_evidence e where e.content_mode='pointer-only');
insert into private.pairing_profile_sources(projection_id,source_kind,source_signature)
 select p.id,'place',private.pairing_place_signature(w)
 from public.wine_enrichment_projections p join public.wines w on w.id=p.wine_id
 where p.household_id=pg_temp.ref(10) and p.projection_type='pairing';
-- These rows are uncommitted and therefore invisible to autoanalyze.
-- Collect ordinary planner statistics as on a populated installation.
analyze public.wines, public.holdings, public.locations, public.cellars,
  public.wine_enrichment_projections, public.wine_enrichment_projection_profiles,
  public.wine_enrichment_projection_evidence, private.maturity_projection_inputs,
  private.pairing_profile_sources, public.enrichment_profiles, public.enrichment_profile_evidence,
  public.enrichment_place_profiles, public.enrichment_place_aliases,
  private.library_claims, private.library_claim_authorizations, private.library_document_grants,
  private.common_library_editorial_shares, private.common_library_editorial_window_shares;

-- Populate the existing derived cache as its normal background job does.
-- This is NOT a cache of the session, a decision, a dish or an RPC result.
do $$
begin
  for i in 1..30 loop
    perform private.refresh_common_library_wine_cache(100);
    exit when (select count(*) from private.common_library_wine_cache
      where household_id=pg_temp.ref(10))=900;
  end loop;
end $$;
analyze private.common_library_wine_cache;
select is((select count(*) from private.common_library_wine_cache where household_id=pg_temp.ref(10)),900::bigint,'Fixture context cache populated');
select is((select sum(quantity) from public.holdings where household_id=pg_temp.ref(10)),1400::bigint,'Representative cellar stock');
select is((select count(*) from public.wine_enrichment_projections where household_id=pg_temp.ref(10)),2500::bigint,'Full set of projections');

select ok((select count(*)=50 and bool_and(editorial_window is not null and pairing_traits<>'{}'::jsonb)
  from private.common_library_wine_cache where wine_id between pg_temp.ref(1041) and pg_temp.ref(1090)),
  'Linked products retain their shared editorial estimates and structure in the populated cache');

set local statement_timeout = '8s';
-- Exercise the documented-only route, not just discovery and ranking.
-- Resolve the test dishes through authorized evidence rather than inventing IDs.
do $$
declare positive uuid; caution uuid; n integer;
begin
  select count(*),min(dish_id::text) filter(where raw_key='orchard_plate_41_1'),
    min(dish_id::text) filter(where raw_key='orchard_plate_41_2')
  into n,positive,caution from private.current_dish_items(pg_temp.ref(10));
  if n<600 or positive is null or caution is null then raise exception 'Missing documented dish fixture'; end if;
  perform set_config('test.positive',positive::text,true);
  perform set_config('test.caution',caution::text,true);
end $$;
set local request.jwt.claim.sub = 'c1010000-0000-4000-8000-000000000001';
set local role authenticated;
do $$
declare h uuid:=pg_temp.ref(10); t timestamptz:=clock_timestamp(); s jsonb;
begin
  s:=public.library_session(h);
  raise notice 'Initial session: % ms',round(1000*extract(epoch from clock_timestamp()-t),1);
  if not (s->'wines' ? pg_temp.ref(1001)::text) or (select count(*) from jsonb_object_keys(s->'identity_tokens'))<>900 then raise exception 'Unexpected household'; end if;
  if (select count(*) from jsonb_object_keys(s->'wines'))<>40 or
     s#>>array['wines',pg_temp.ref(1003)::text,'traits','sweetness'] is distinct from 'off-dry' then
    raise exception 'Missing scoped product links or traits';
  end if;
  perform set_config('test.session',s->>'version',true);
end $$;
do $$
declare h uuid:=pg_temp.ref(10); t timestamptz:=clock_timestamp(); s jsonb;
begin
  s:=public.library_session(h,current_setting('test.session'));
  raise notice 'Unchanged: % ms',round(1000*extract(epoch from clock_timestamp()-t),1);
  if s->>'version' is distinct from current_setting('test.session') or s ? 'wines'
    or (s->>'source_deadline')::timestamptz <= (s->>'server_time')::timestamptz then
    raise exception 'Invalid unchanged session';
  end if;
end $$;
do $$
declare h uuid:=pg_temp.ref(10); t timestamptz:=clock_timestamp(); s jsonb;
begin
  s:=public.get_household_maturity_overview_page(h,null,40);
  raise notice 'First page: % ms',round(1000*extract(epoch from clock_timestamp()-t),1);
  if jsonb_array_length(s->'items')<>40 or not exists(select from jsonb_array_elements(s->'items') i
      where i->>'state'='ready' and i->>'wine_edit_token' is not null) then raise exception 'Missing guidance'; end if;
  if not exists(select from jsonb_array_elements(s->'items') i where i->>'wine_id'=pg_temp.ref(1001)::text
      and i->>'effective_source'='editorial_estimate' and i->>'best_end_year'='2031') then
    raise exception 'Missing documented window';
  end if;
end $$;
do $$
declare h uuid:=pg_temp.ref(10); t timestamptz:=clock_timestamp();
begin
  perform public.get_pairing_dish_profiles(h);
  perform public.get_pairing_dish_references(h);
  raise notice 'Dish discovery: % ms',round(1000*extract(epoch from clock_timestamp()-t),1);
end $$;
do $$
declare h uuid:=pg_temp.ref(10); t timestamptz:=clock_timestamp(); s jsonb;
begin
  s:=public.get_dish_editorial_suggestions(h,current_setting('test.positive')::uuid);
  raise notice 'All-cellar documented results: % ms',round(1000*extract(epoch from clock_timestamp()-t),1);
  if s->>'status' is distinct from 'unscored' or (s->>'total_count')::int is distinct from 1
    or s#>>'{suggestions,0,wine_id}' is distinct from pg_temp.ref(1041)::text
    or s#>>'{suggestions,0,evidence,0,sources,0,reuse_right}' is distinct from 'owned_editorial'
    or s#>'{suggestions,0,score}' is distinct from 'null'::jsonb then
    raise exception 'Expected a sourced, unscored suggestion';
  end if;
end $$;
do $$
declare h uuid:=pg_temp.ref(10); t timestamptz:=clock_timestamp(); s jsonb;
begin
  s:=public.get_dish_editorial_suggestions(h,current_setting('test.caution')::uuid,array[pg_temp.ref(21)]);
  raise notice 'Cellar documented warnings: % ms',round(1000*extract(epoch from clock_timestamp()-t),1);
  if s->'suggestions' is distinct from '[]'::jsonb or s#>>'{warnings,0,polarity}' is distinct from 'avoid'
    or s#>>'{warnings,0,wine_id}' is distinct from pg_temp.ref(1041)::text then
    raise exception 'A warning is not a suggestion';
  end if;
end $$;
do $$
declare h uuid:=pg_temp.ref(10); t timestamptz:=clock_timestamp(); s jsonb;
begin
  s:=public.get_dinner_pairing_suggestions(h,'mushroom-risotto',null,null,null,null,3);
  raise notice 'Ranking: % ms',round(1000*extract(epoch from clock_timestamp()-t),1);
  if coalesce(jsonb_array_length(s->'suggestions'),0)<1 then raise exception 'No eligible bottles'; end if;
end $$;

do $$
declare h uuid:=pg_temp.ref(10); t timestamptz:=clock_timestamp(); s jsonb;
begin
  s:=public.get_dinner_pairing_with_origin(h,'mushroom-risotto',null,null,null,null,3,null);
  raise notice 'Ranking with generation: % ms',round(1000*extract(epoch from clock_timestamp()-t),1);
  if coalesce(jsonb_array_length(s->'suggestions'),0)<1 or s->>'advice_generation' is null then
    raise exception 'Missing current ranking or generation';
  end if;
end $$;

do $$
declare h uuid:=pg_temp.ref(10); t timestamptz:=clock_timestamp(); s jsonb;
begin
  s:=public.get_dinner_pairing_suggestions(h,'mushroom-risotto',null,null,null,array[pg_temp.ref(21)],3);
  raise notice 'Ranking one cellar: % ms',round(1000*extract(epoch from clock_timestamp()-t),1);
  if coalesce(jsonb_array_length(s->'suggestions'),0)<1 then raise exception 'No eligible bottles in selected cellar'; end if;
end $$;

reset role;
select pass('Member receives checked advice, short refresh and eligible wines within the RPC budget');
update public.wine_enrichment_projections set confidence=0.73
 where wine_id=pg_temp.ref(1004) and projection_type='maturity';
set local role authenticated;
select isnt(public.library_session(pg_temp.ref(10),current_setting('test.session'))->>'version',
 current_setting('test.session'),'Replacing a single input changes the session');
reset role;
select ok(not has_function_privilege('authenticated','private.library_advice_versions(uuid,uuid)','execute'),
 'An untrusted caller cannot query the private generation helper');
select ok(not has_function_privilege('authenticated','private.dish_reference_product(public.wines,boolean,uuid[])','execute'),
 'The internal product reader cannot be invoked by a member directly');
delete from public.household_members where household_id=pg_temp.ref(10);
set local role authenticated;
select throws_ok(format('select public.library_session(%L,%L)',pg_temp.ref(10),current_setting('test.session')),
 '42501',null,'A known generation cannot bypass membership revocation');
select throws_ok(format('select public.get_dish_editorial_suggestions(%L,%L)',pg_temp.ref(10),current_setting('test.positive')),
 '42501',null,'An earlier dish selection cannot bypass membership revocation');
reset role;
select * from finish();
rollback;
