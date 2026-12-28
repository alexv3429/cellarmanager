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

-- Real geographical ancestors and place aliases exercise both signature branches.
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml,area,appellation)
 select pg_temp.ref(1000+n),pg_temp.ref(10),'Cedar Estate '||lpad(((n-1)/10+1)::text,2,'0'),
   'Parcel '||lpad(n::text,3,'0'),2016+n%8,case when n%2=0 then 'red' else 'white' end,
   750,'Bourgogne',case when n%2=0 then 'Monthelie' else 'Vire-Clesse' end
 from generate_series(1,900) n;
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
create function pg_temp.document(s text, ml int, trial int, start_y int, end_y int)
returns jsonb language sql as $$
  select jsonb_build_object(
    'format','cellarmanager.producer_research','schema_version','1.2.0',
    'dataset_version','1.0.0','generated_on','2026-12-01','language','en',
    'status','draft_for_curator_review','scope','producer_independent_of_any_household',
    'producer','{"id":"juniper","name":"Cedar Estate 01","aliases":[],"country":"France",
      "region":"Bourgogne","source_ids":["catalog"]}'::jsonb,
    'cuvees','[{"id":"brise","name":"Parcel 001","aliases":[],"appellation":"Vire-Clesse",
      "region":"Bourgogne","color":"white","identity_status":"research_candidate_not_reviewed",
      "name_history":[],"source_ids":["catalog"],
      "vintage_existence_policy":"never_infer_from_vintage_effect_or_name_history"}]'::jsonb,
    'vintage_effects','[]'::jsonb,
    'exact_release_calibrations',case when trial is null then '[]'::jsonb else jsonb_build_array(
      jsonb_build_object('cuvee_id','brise','vintage',2017,'format_ml',ml,
        'release_existence','{"status":"confirmed_by_named_vintage_source","source_ids":["catalog"],
        "source_urls":["https://example.invalid/juniper/catalog"]}'::jsonb,
        'proposal',jsonb_build_object('first_trial_year',trial,'best_start_year',start_y,'best_end_year',end_y,
          'date_origin','curator_model_estimate_not_source_fact','confidence','medium',
          'rationale','Synthetic dated comparison for the selected bottle only.',
          'supporting_source_ids',jsonb_build_array(s),
          'supporting_source_urls',jsonb_build_array('https://example.invalid/juniper/'||s),
          'review_status','candidate_not_approved',
          'milestone_support','{"first_trial_year":"Opening","best_start_year":"Balance","best_end_year":"Preservation"}'::jsonb))) end,
    'sources', (select jsonb_agg(jsonb_build_object(
      'id',i,'url','https://example.invalid/juniper/'||i,'title','Test '||i,'type','producer',
      'checked_on','2026-11-30','reuse','{"status":"rights_not_reviewed","store_raw_content":false,
       "pointer_candidate_only":true,"normalized_claim_publication":"requires_curator_and_rights_review"}'::jsonb))
      from unnest(array['catalog',s]) i),
    'import_policy','{"canonical_source_of_truth":"cellarmanager_postgresql","review_required":true,
       "no_direct_household_inventory_write":true,"no_direct_production_publication":true,
       "release_existence":"never_generate_releases_by_cartesian_product_of_cuvees_and_vintages",
       "unknown_dates":"omit_dates_entirely_rather_than_synthesize_when_uncorroborated"}'::jsonb)
$$;
create function pg_temp.admit(d jsonb, kinds text[] default '{identity,window}')
returns uuid language sql as $$
  select private.allow_library_document(d,pg_temp.ref(10),kinds,
    (select jsonb_object_agg(s->>'id',s->>'url') from jsonb_array_elements(d->'sources') s),
    'Isolated test only. Source pointers and intended circle verified independently.')
$$;
create function pg_temp.deposit(d jsonb) returns jsonb language sql as $$
  select public.deposit_library_document(pg_temp.ref(10),'juniper.json',d)
$$;

do $$begin perform pg_temp.admit(pg_temp.document('tasting',750,2023,2025,2031));end$$;
set local request.jwt.claim.sub='c1010000-0000-4000-8000-000000000001';
set local role authenticated;
do $$begin perform pg_temp.deposit(pg_temp.document('tasting',750,2023,2025,2031));end$$;
reset role;

-- These rows are uncommitted and therefore invisible to autoanalyze.
-- Collect ordinary planner statistics as on a populated installation.
analyze public.wines, public.holdings, public.locations, public.cellars,
  public.wine_enrichment_projections, public.wine_enrichment_projection_profiles,
  public.wine_enrichment_projection_evidence, private.maturity_projection_inputs,
  private.pairing_profile_sources, public.enrichment_profiles, public.enrichment_profile_evidence,
  public.enrichment_place_profiles, public.enrichment_place_aliases;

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

set local statement_timeout = '8s';
set local request.jwt.claim.sub = 'c1010000-0000-4000-8000-000000000001';
set local role authenticated;
do $$
declare h uuid:=pg_temp.ref(10); t timestamptz:=clock_timestamp(); s jsonb;
begin
  s:=public.library_session(h);
  raise notice 'Initial session: % ms',round(1000*extract(epoch from clock_timestamp()-t),1);
  if not (s->'wines' ? pg_temp.ref(1001)::text) or (select count(*) from jsonb_object_keys(s->'identity_tokens'))<>900 then raise exception 'Unexpected household'; end if;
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
delete from public.household_members where household_id=pg_temp.ref(10);
set local role authenticated;
select throws_ok(format('select public.library_session(%L,%L)',pg_temp.ref(10),current_setting('test.session')),
 '42501',null,'A known generation cannot bypass membership revocation');
reset role;
select * from finish();
rollback;
