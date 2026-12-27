begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions, pg_catalog;
select no_plan();
\ir ../fixtures/synthetic_model_support.inc

-- Artificial wines, not a copy of household inventory. 51 stronger candidates
-- in the second cellar would crowd the first cellar out of the old top 50.
do $$
begin
  perform public.install_pairing_knowledge();
  perform public.install_expanded_pairing_knowledge();
  perform public.install_refined_pairing_knowledge();
  perform set_config('test.dish_profile', (
    select d.profile_id::text from public.enrichment_dish_profiles d
    join public.enrichment_knowledge_versions k on k.id=d.knowledge_version_id
    where k.status='active' and d.dish_key='mushroom-risotto'),true);
end;
$$;
insert into auth.users(id,email) values
  ('d1000000-0000-4000-8100-000000000001','dinner-owner@example.test'),
  ('d1000000-0000-4000-8100-000000000002','dinner-reader@example.test'),
  ('d1000000-0000-4000-8100-000000000003','dinner-outsider@example.test');
insert into public.households(id,name) values
  ('d1000000-0000-4000-8100-000000000010','Table du pont'),
  ('d1000000-0000-4000-8100-000000000011','Table des quais');
insert into public.household_members(household_id,user_id,role) values
  ('d1000000-0000-4000-8100-000000000010','d1000000-0000-4000-8100-000000000001','owner'),
  ('d1000000-0000-4000-8100-000000000010','d1000000-0000-4000-8100-000000000002','member'),
  ('d1000000-0000-4000-8100-000000000011','d1000000-0000-4000-8100-000000000003','owner');
insert into public.devices(id,household_id,user_id,name) values
  ('d1000000-0000-4000-8100-000000000041','d1000000-0000-4000-8100-000000000010','d1000000-0000-4000-8100-000000000001','One'),
  ('d1000000-0000-4000-8100-000000000042','d1000000-0000-4000-8100-000000000010','d1000000-0000-4000-8100-000000000002','Two');
insert into public.cellars(id,household_id,name) values
  ('d1000000-0000-4000-8100-000000000020','d1000000-0000-4000-8100-000000000010','Jardin'),
  ('d1000000-0000-4000-8100-000000000021','d1000000-0000-4000-8100-000000000010','Grenier'),
  ('d1000000-0000-4000-8100-000000000022','d1000000-0000-4000-8100-000000000011','Terrasse');
insert into public.locations(id,household_id,cellar_id,code,storage_purpose) values
  ('d1000000-0000-4000-8100-000000000030','d1000000-0000-4000-8100-000000000010','d1000000-0000-4000-8100-000000000020','A2','mixed'),
  ('d1000000-0000-4000-8100-000000000031','d1000000-0000-4000-8100-000000000010','d1000000-0000-4000-8100-000000000021','B4','aging'),
  ('d1000000-0000-4000-8100-000000000032','d1000000-0000-4000-8100-000000000010','d1000000-0000-4000-8100-000000000020','A3','service');

insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml,area)
select ('d1000000-0000-4000-8200-'||lpad(n::text,12,'0'))::uuid,
  'd1000000-0000-4000-8100-000000000010','Domaine du Quai',
  case n when 1 then 'Rive claire' when 2 then 'Terre fraîche' when 3 then 'Rive douce'
    when 4 then 'Sous bois' when 5 then 'Lueur' when 6 then 'Équinoxe' when 7 then 'Sans profil'
    else format('Hors cave %s',n) end,
  case when n <> 6 then 2021 end, case when n in (1,5,6) then 'white' else 'red' end,
  case when n = 2 then 1500 else 750 end,'Vallée synthétique'
from generate_series(1,58) n;

insert into public.holdings(household_id,wine_id,location_id,quantity)
select household_id,id,case when right(id::text,2)::integer = 1 then 'd1000000-0000-4000-8100-000000000030'::uuid
  when right(id::text,2)::integer <= 7 then 'd1000000-0000-4000-8100-000000000032'::uuid
  else 'd1000000-0000-4000-8100-000000000031'::uuid end,1
from public.wines where household_id = 'd1000000-0000-4000-8100-000000000010';
insert into public.holdings(household_id,wine_id,location_id,quantity) values
  ('d1000000-0000-4000-8100-000000000010','d1000000-0000-4000-8200-000000000001','d1000000-0000-4000-8100-000000000031',2);

insert into public.wine_enrichment_projections(
  household_id,wine_id,knowledge_version_id,projection_type,context_key,
  method,specificity,confidence,input_fingerprint,recommendation)
select household_id,id,private.enrichment_seed_uuid('knowledge:pairing-v6'),
  'pairing','wine-profile','curated-inference','region',0.8,private.wine_enrichment_input_fingerprint(w),
  jsonb_build_object('wine_color',color,'traits',jsonb_build_object(
    'body',case when right(id::text,2)::integer in (1,4,5,6) then 2 else 3 end,
    'acidity',4,'tannin',2,'sweetness',case when cuvee='Rive douce' then 4 else 0 end,
    'alcohol',3,'freshness',4,'savory',4,'concentration',2))
from public.wines w where household_id='d1000000-0000-4000-8100-000000000010' and cuvee <> 'Sans profil';
-- Synthetic profile has independent reviewed place provenance.
insert into private.pairing_profile_sources(projection_id,source_kind,source_signature)
 select p.id,'place',private.pairing_place_signature((select w from public.wines w where w.id=p.wine_id)) from public.wine_enrichment_projections p where p.household_id='d1000000-0000-4000-8100-000000000010' and p.projection_type='pairing' and p.context_key='wine-profile'
 on conflict(projection_id) do nothing;

-- The stored state is deliberately stale. Only the annual milestones decide.
insert into public.wine_enrichment_projections(
  household_id,wine_id,knowledge_version_id,projection_type,context_key,
  method,specificity,confidence,input_fingerprint,recommendation)
select household_id,id,private.enrichment_seed_uuid('knowledge:pairing-v6'),
  'maturity','','curated-inference','region',0.8,private.maturity_enrichment_input_fingerprint(w),
  jsonb_build_object('state','priority','first_trial_year',y-1,'best_start_year',y,
    'best_end_year',y+1,'drink_by_year',y+5,'confidence_label','high')
from public.wines w cross join (select extract(year from current_date)::integer y) today
where household_id='d1000000-0000-4000-8100-000000000010' and cuvee <> 'Équinoxe';

insert into public.wine_maturity_overrides(
  household_id,wine_id,first_trial_year,best_start_year,best_end_year,drink_by_year,created_by)
select household_id,id,y+n,y+n+1,y+n+2,y+7,'d1000000-0000-4000-8100-000000000001'
from public.wines cross join (select extract(year from current_date)::integer y) today
join (values ('Terre fraîche',2),('Rive douce',-5),('Sous bois',0),('Lueur',-3)) as windows(label,n)
  on true
where household_id='d1000000-0000-4000-8100-000000000010' and cuvee=label;
do $$begin perform pg_temp.authorize_synthetic_model_support('d1000000-0000-4000-8100-000000000010'); end$$;
select private.bind_wine_override(w,'maturity') from public.wines w join public.wine_maturity_overrides o on o.wine_id=w.id where w.household_id='d1000000-0000-4000-8100-000000000010';

set local request.jwt.claim.sub='d1000000-0000-4000-8100-000000000001';
set local role authenticated;

create function pg_temp.menu(
  ids uuid[] default '{d1000000-0000-4000-8100-000000000020}',
  max_items integer default null, dish jsonb default null)
returns jsonb language sql as $$
  select public.get_dinner_pairing_suggestions(
    'd1000000-0000-4000-8100-000000000010','mushroom-risotto',dish,null,null,ids,max_items);
$$;
create function pg_temp.first_page()
returns jsonb language sql as $$
  select public.get_household_maturity_overview_page('d1000000-0000-4000-8100-000000000010',null,7);
$$;
create function pg_temp.open_bottle(operation_id uuid, device_id uuid)
returns jsonb language sql as $$
  select to_jsonb(receipt) from public.apply_inventory_operation(
    operation_id,'d1000000-0000-4000-8100-000000000010',device_id,'REMOVE',
    (current_setting('test.menu')::jsonb#>>'{suggestions,0,wine_id}')::uuid,
    (current_setting('test.menu')::jsonb#>>'{suggestions,0,locations,0,location_id}')::uuid,
    null,1,now(),'DRANK') receipt;
$$;
do $$
begin
  perform set_config('test.menu',pg_temp.menu()::text,true);
  perform set_config('test.page',pg_temp.first_page()::text,true);
end;
$$;
-- Explain an origin from the same complete, cellar-scoped candidate ordering.
select ok(not has_function_privilege('anon',
 'public.get_dinner_pairing_with_origin(uuid,text,jsonb,text[],text,uuid[],integer,uuid)','execute'),
 'Anonymous clients cannot request an origin explanation');
select ok(has_function_privilege('authenticated',
 'public.get_dinner_pairing_with_origin(uuid,text,jsonb,text[],text,uuid[],integer,uuid)','execute'),
 'A household member can request an origin explanation');
select set_config('test.origin_fourth',public.get_dinner_pairing_with_origin(
 'd1000000-0000-4000-8100-000000000010','mushroom-risotto',null,null,null,
 array['d1000000-0000-4000-8100-000000000020'::uuid],3,
 (current_setting('test.menu')::jsonb#>>'{suggestions,3,wine_id}')::uuid)::text,true);
select is(current_setting('test.origin_fourth')::jsonb#>>'{origin_decision,rank}','4',
 'A fourth-ranked origin is explained without being promoted into the first three');
select is(current_setting('test.origin_fourth')::jsonb->'suggestions',pg_temp.menu(max_items=>3)->'suggestions',
 'Origin context preserves exactly the original ranked candidates and order');
select is(public.get_dinner_pairing_with_origin(
 'd1000000-0000-4000-8100-000000000010','mushroom-risotto',null,null,null,
 array['d1000000-0000-4000-8100-000000000020'::uuid],3,
 'd1000000-0000-4000-8200-000000000003')#>>'{origin_decision,suitable}','false',
 'A structurally incompatible wine is distinguished from a fourth-ranked wine');
select is(public.get_dinner_pairing_with_origin(
 'd1000000-0000-4000-8100-000000000010','mushroom-risotto',null,null,null,
 array['d1000000-0000-4000-8100-000000000020'::uuid],3,
 'd1000000-0000-4000-8200-000000000058')->'origin_decision','null'::jsonb,
 'An origin outside the selected cellar contributes no candidate or disclosure');
select is(current_setting('test.menu')::jsonb->>'stock_wines','7','Only accessible stocked wines enter this request');
select is(current_setting('test.menu')::jsonb->>'unavailable_profiles','1','Missing traits stay unassessed');
select is(current_setting('test.menu')::jsonb->>'total_count','5','The sweet wine is excluded before preferences');
select is(pg_temp.menu(max_items=>3)->>'total_count','5','Limit 3 reports all five admissible pairings');
select is(pg_temp.menu(max_items=>6),current_setting('test.menu')::jsonb,
  'Limit 6 expands through the same five candidates and preserves their IDs');
select is(pg_temp.menu(max_items=>3)->'suggestions',
  jsonb_path_query_array(current_setting('test.menu')::jsonb,'$.suggestions[0 to 2]'),
  'Expanding a page preserves the initial three recommendations and their order');
select is(current_setting('test.menu')::jsonb#>>'{best_rejected,cuvee}','Rive douce','Sweetness safeguard retained');
select is(current_setting('test.menu')::jsonb#>>'{suggestions,0,cuvee}','Rive claire',
  'Ready wine comes first despite the 51 better matches in an excluded cellar');
select is(current_setting('test.menu')::jsonb#>>'{suggestions,0,locations,0,location}','A2','Precise source location');
select is(current_setting('test.menu')::jsonb#>>'{suggestions,0,locations,0,location_id}',
  'd1000000-0000-4000-8100-000000000030','Stable location ID for the direct opening');
select is(current_setting('test.menu')::jsonb#>>'{suggestions,0,quantity}','1','One available here');
select is(current_setting('test.menu')::jsonb#>>'{suggestions,0,quantity_elsewhere}','2','Two elsewhere');
select is((select array_agg(value->>'readiness' order by ordinality)
  from jsonb_array_elements(current_setting('test.menu')::jsonb->'suggestions') with ordinality),
  array['ready','trial','young','past','unknown'],'Alternatives distinguish timing and uncertainty');
select is((select array_agg(value->>'maturity_state' order by ordinality)
  from jsonb_array_elements(current_setting('test.menu')::jsonb->'suggestions') with ordinality),
  array['ready','assess','hold','assess-now',null],'Stored priority and historical fourth date cannot override the triplet');
select ok((select bool_and((s.value->'maturity') = m.value
    and m.value = public.get_wine_maturity((m.value->>'wine_id')::uuid)->'effective_maturity'
    and (s.value->>'maturity_state') is not distinct from
      public.get_wine_personal_guidance((m.value->>'wine_id')::uuid)#>>'{serving,maturity_state}')
  from jsonb_array_elements(current_setting('test.menu')::jsonb->'suggestions') s
  join jsonb_array_elements(current_setting('test.page')::jsonb->'items') m
    on s.value->>'wine_id' = m.value->>'wine_id'), 'Detail, overview, pairing and service use the same timed decision');
select is(current_setting('test.menu')::jsonb#>>'{suggestions,0,maturity,effective_storage,current,total_bottles}',
  '3','Placement reads all current positions independently of dinner scope');
select is(current_setting('test.menu')::jsonb#>>'{suggestions,0,maturity,move_needed}','false',
  'Mixed location counts toward service and aging');
select is(current_setting('test.page')::jsonb->>'total_count','58','Full catalog size in page manifest');
select is(jsonb_array_length(current_setting('test.page')::jsonb->'expected_wine_ids'),7,'Manifest includes every expected key');
select is(public.get_household_maturity_overview_page('d1000000-0000-4000-8100-000000000010',
  (current_setting('test.page')::jsonb->>'next_cursor')::uuid,7)->>'snapshot_version',
  current_setting('test.page')::jsonb->>'snapshot_version','One snapshot for all pages');
select is(pg_temp.menu()#>>'{suggestions,0,projection_id}',
  current_setting('test.menu')::jsonb#>>'{suggestions,0,projection_id}','An equivalent request reuses the saved projection');
select is(jsonb_array_length(public.get_dinner_pairing_suggestions(
  'd1000000-0000-4000-8100-000000000010','mushroom-risotto',null,null,null,
  '{d1000000-0000-4000-8100-000000000020}')->'suggestions'),3,'Three suggestions by default');
select is(pg_temp.menu('{d1000000-0000-4000-8100-000000000020,d1000000-0000-4000-8100-000000000021}',1)->>'total_count',
  '56','All eligible wines counted before limit, including those past the old 50-candidate cutoff');
select is((select value->>'quantity' from jsonb_array_elements(pg_temp.menu(null)->'suggestions')
  where value->>'cuvee'='Rive claire'),'3','All cellars count a position exactly once per wine');
select is(pg_temp.menu('{}')->>'stock_wines','0','Empty selection does not default to all cellars');
select throws_ok($q$select pg_temp.menu('{d1000000-0000-4000-8100-000000000022}')$q$,
  '22023','Invalid cellar selection','Reject another household’s cellar');
select throws_ok($q$select pg_temp.menu(null,1,'{"body":3}')$q$,
  '22023',null,'Reject incomplete recipe attributes');
select throws_ok($q$select public.get_dinner_pairing_suggestions(
  'd1000000-0000-4000-8100-000000000010','nonexistent-dish',null,null,null,null)$q$,
  '22023','Unknown pairing dish profile','No automatic substitution for an unknown dish');
select ok(not has_function_privilege('anon',
  'public.get_dinner_pairing_suggestions(uuid,text,jsonb,text[],text,uuid[],integer)','execute'),
  'Anonymous pairing is denied');

do $$
begin
  perform public.review_wine_pairing_projection(
    (current_setting('test.menu')::jsonb#>>'{suggestions,0,projection_id}')::uuid,'useful','Private dinner note');
  perform public.set_member_maturity_calibration(3);
end;
$$;
select isnt(pg_temp.first_page()->>'snapshot_version',current_setting('test.page')::jsonb->>'snapshot_version',
  'Personal calibration invalidates a concurrent page read');
select is(public.get_wine_maturity('d1000000-0000-4000-8200-000000000001')#>>'{effective_maturity,state}',
  'hold','The member adjustment delays the model decision');
select is(public.get_wine_maturity('d1000000-0000-4000-8200-000000000002')#>>'{effective_maturity,first_trial_year}',
  (extract(year from current_date)::integer+2)::text,'An explicit household window is exempt from the adjustment');
select ok((select value->>'maturity_state'='hold' and value->>'feedback_verdict'='useful'
  from jsonb_array_elements(pg_temp.menu()->'suggestions') where value->>'cuvee'='Rive claire'),
  'Updated timing and private verdict are reflected in the next dinner');
select is((select value->>'feedback_verdict' from jsonb_array_elements(pg_temp.menu(
  dish => jsonb_set(current_setting('test.menu')::jsonb#>'{dish,attributes}','{salt}','1'))->'suggestions')
  where value->>'cuvee'='Rive claire'),null,'A feedback verdict does not migrate to another preparation');
do $$
begin
  perform set_config('test.own_projection',pg_temp.menu()#>>'{suggestions,0,projection_id}',true);
end;
$$;
select ok(exists(select 1 from public.wine_enrichment_projections
  where id=current_setting('test.own_projection')::uuid and status='current'),
  'The author can read the stored projection of their dinner');
select is((select note from public.wine_enrichment_projection_feedback
  where projection_id=(current_setting('test.menu')::jsonb#>>'{suggestions,0,projection_id}')::uuid),
  'Private dinner note','The author retains the note on their superseded dinner');

set local request.jwt.claim.sub='d1000000-0000-4000-8100-000000000002';
-- Until this member requests a dinner, the dish link belongs only to the
-- first member. The review endpoint must not confirm that association.
select throws_ok($q$select public.request_enrichment_profile_review(
  'd1000000-0000-4000-8100-000000000010','d1000000-0000-4000-8200-000000000001',
  current_setting('test.dish_profile')::uuid,'other','Synthetic profile review')$q$,
  '42501','This published profile is not part of the current guidance for that wine',
  'Profile reports cannot infer a different member’s dish link');
select is(pg_temp.menu()#>>'{suggestions,0,maturity_state}','ready','Read-only member sees their own readiness');
select is(pg_temp.menu()#>>'{suggestions,0,feedback_verdict}',null,'Member does not receive another member’s verdict');
select ok(not exists(select 1 from public.wine_enrichment_projections
  where id=current_setting('test.own_projection')::uuid),
  'Direct projection reads cannot expose another member’s personal dinner');
select ok(not exists(select 1 from public.wine_enrichment_projection_feedback
  where projection_id=(current_setting('test.menu')::jsonb#>>'{suggestions,0,projection_id}')::uuid),
  'Direct feedback reads cannot expose another member’s verdict or note');
select ok(not has_table_privilege('authenticated','public.wine_enrichment_projection_profiles','select')
  and not has_table_privilege('authenticated','public.wine_enrichment_projection_evidence','select'),
  'Direct reads of the projection profile and evidence links remain restricted');
select throws_ok($q$select public.review_wine_pairing_projection(
  current_setting('test.own_projection')::uuid,'useful',null)$q$,
  '42501',null,'Even a known projection UUID cannot cross the member boundary');
select throws_ok($q$select pg_temp.open_bottle(
  'd1000000-0000-4000-8100-000000000050','d1000000-0000-4000-8100-000000000042')$q$,
  '42501',null,'Seeing a suggestion does not let a read-only member open it');
set local request.jwt.claim.sub='d1000000-0000-4000-8100-000000000003';
select throws_ok('select pg_temp.menu()', '42501',null,'Non-member cannot request household suggestions');

reset role;
select ok((select (score->>'score')::numeric >= 55 and not (score->>'culinary_suitable')::boolean
  from (select private.score_wine_pairing(
    '{"body":0,"acidity":5,"tannin":2,"sweetness":0,"alcohol":3,"freshness":4,"savory":3,"concentration":3}',
    '{"intensity":3.9,"fat":0,"acidity":0,"sweetness":0,"salt":0,"umami":0,"spice":0,"protein":0,"fish":0}',
    'ready','fresh','useful') score) scored),
  'An incompatible food score of 54.7 cannot be promoted by rounding, preferences or readiness');

set local role authenticated;
set local request.jwt.claim.sub='d1000000-0000-4000-8100-000000000001';
do $$
begin
  perform set_config('test.opened',pg_temp.open_bottle(
    'd1000000-0000-4000-8100-000000000051','d1000000-0000-4000-8100-000000000041')::text,true);
end;
$$;
select is(current_setting('test.opened')::jsonb->>'operation_status','ACCEPTED','Open the recommended position');
select is(pg_temp.open_bottle('d1000000-0000-4000-8100-000000000051','d1000000-0000-4000-8100-000000000041'),
  current_setting('test.opened')::jsonb,'Replaying the opening returns its original receipt');
select is(pg_temp.open_bottle('d1000000-0000-4000-8100-000000000052','d1000000-0000-4000-8100-000000000041')
  ->>'operation_error_code','INSUFFICIENT_STOCK','A stale second opening cannot fall back to another cellar');
set local request.jwt.claim.sub='d1000000-0000-4000-8100-000000000002';
select is((select count(*) from jsonb_array_elements(pg_temp.menu()->'suggestions')
  where value->>'cuvee'='Rive claire'),0::bigint,'After opening A2 the wine disappears from this dinner');
select is((select value->>'quantity' from jsonb_array_elements(
  pg_temp.menu('{d1000000-0000-4000-8100-000000000021}')->'suggestions') where value->>'cuvee'='Rive claire'),
  '2','The other cellar keeps its two bottles');
select is(public.get_wine_maturity('d1000000-0000-4000-8200-000000000001')#>>'{effective_storage,current,total_bottles}',
  '2','Placement updates when a position reaches zero');
reset role;
-- The manual window is independently valid, but the culinary ranking can
-- still depend on a model with a shorter lifetime. Explicit synthetic rights
-- here allow the control to distinguish that case from a general denial.
update public.enrichment_source_policies set status='reviewed',effective_to=current_date,
 terms_checked_on=current_date,evidence_url='https://example.invalid/synthetic-dish',display_right='allowed',
 offline_sync_right='allowed',retention_right='allowed',cross_household_reuse_right='allowed'
where id in (select e.source_policy_id from public.enrichment_profile_evidence l
 join public.enrichment_evidence e on e.id=l.evidence_id
 where l.profile_id=current_setting('test.dish_profile')::uuid and l.evidence_role='supports');
update public.wine_enrichment_projections set recommendation=recommendation||jsonb_build_object('traits',
 jsonb_build_object('body',3,'acidity',4,'tannin',2,'sweetness',0,'alcohol',3,'freshness',4,'savory',4,'concentration',2)),
 valid_until=statement_timestamp()+((((statement_timestamp() at time zone 'UTC')::date+1)::timestamp at time zone 'UTC')-statement_timestamp())/2
where wine_id='d1000000-0000-4000-8200-000000000002' and projection_type='maturity' and status='current';
set local role authenticated;
set local request.jwt.claim.sub='d1000000-0000-4000-8100-000000000001';
select is((select value->>'offline_allowed' from jsonb_array_elements(pg_temp.menu()->'suggestions')
 where value->>'cuvee'='Terre fraîche'),'true',
 'Independent place traits and a bound manual window remain available offline');
reset role;
update private.pairing_profile_sources s set source_kind='maturity',source_signature=(select private.maturity_structure_signature(id)
 from public.wine_enrichment_projections where wine_id='d1000000-0000-4000-8200-000000000002' and projection_type='maturity' and status='current')
from public.wine_enrichment_projections p where s.projection_id=p.id and p.wine_id='d1000000-0000-4000-8200-000000000002'
 and p.projection_type='pairing' and p.context_key='wine-profile' and p.status='current';
set local role authenticated;
select is((select value->>'offline_allowed' from jsonb_array_elements(pg_temp.menu()->'suggestions')
 where value->>'cuvee'='Terre fraîche'),'false',
 'A ranking derived from an intraday-expiring model is not cached through midnight');
select is(public.get_wine_maturity('d1000000-0000-4000-8200-000000000002')#>>'{effective_maturity,offline_allowed}','true',
 'The separately bound manual window remains usable offline');
do $$begin
 perform set_config('test.mounted_meal',pg_temp.menu()#>>'{suggestions,0,projection_id}',true);
 perform set_config('test.before_deadline',public.library_session('d1000000-0000-4000-8100-000000000010',null)->>'version',true);
end$$;
reset role;
update public.wine_enrichment_projections set valid_until=statement_timestamp()+interval '1 hour'
 where id=current_setting('test.mounted_meal')::uuid;
set local role authenticated;
select isnt(public.library_session('d1000000-0000-4000-8100-000000000010',current_setting('test.before_deadline'))->>'version',
 current_setting('test.before_deadline'),'A new meal deadline invalidates the mounted result');
do $$begin perform set_config('test.before_withdrawal',public.library_session('d1000000-0000-4000-8100-000000000010',null)->>'version',true); end$$;
reset role;
update public.wine_enrichment_projections set status='withdrawn' where id=current_setting('test.mounted_meal')::uuid;
set local role authenticated;
select isnt(public.library_session('d1000000-0000-4000-8100-000000000010',current_setting('test.before_withdrawal'))->>'version',
 current_setting('test.before_withdrawal'),'Withdrawing a mounted meal invalidates its cached result');
do $$begin
 perform set_config('test.mounted_meal',pg_temp.menu()#>>'{suggestions,0,projection_id}',true);
 perform set_config('test.before_supersession',public.library_session('d1000000-0000-4000-8100-000000000010',null)->>'version',true);
end$$;
reset role;
update public.wine_enrichment_projections set status='superseded' where id=current_setting('test.mounted_meal')::uuid;
set local role authenticated;
select isnt(public.library_session('d1000000-0000-4000-8100-000000000010',current_setting('test.before_supersession'))->>'version',
 current_setting('test.before_supersession'),'A standalone supersession invalidates its mounted result');
reset role;
select * from finish();
rollback;
