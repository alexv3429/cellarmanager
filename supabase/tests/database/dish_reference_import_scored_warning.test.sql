begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
\ir ../fixtures/synthetic_model_support.inc
insert into auth.users(id,email) values ('bbd30000-0000-4000-8000-000000000001','dish-owner@example.test'),
 ('bbd30000-0000-4000-8000-000000000002','dish-other@example.test');
insert into public.households(id,name) values ('bbd30000-0000-4000-8000-000000000010','Synthetic table'),
 ('bbd30000-0000-4000-8000-000000000011','Synthetic other');
insert into public.household_members(household_id,user_id,role) values
 ('bbd30000-0000-4000-8000-000000000010','bbd30000-0000-4000-8000-000000000001','owner'),
 ('bbd30000-0000-4000-8000-000000000011','bbd30000-0000-4000-8000-000000000002','owner');
do $$begin perform public.install_pairing_knowledge(); perform public.install_expanded_pairing_knowledge(); perform public.install_refined_pairing_knowledge(); end$$;
create temp table chosen_profile as select d.profile_id,d.dish_key,d.dish_name from public.enrichment_dish_profiles d
 join public.enrichment_knowledge_versions k on k.id=d.knowledge_version_id and k.status='active'
 where exists(select 1 from public.enrichment_profile_evidence l join public.enrichment_evidence e on e.id=l.evidence_id
  where l.profile_id=d.profile_id and l.evidence_role='supports' and e.content_mode='pointer-only')
 order by (private.score_wine_pairing('{"body":2,"acidity":4,"tannin":2,"sweetness":0,"alcohol":3,"freshness":4,"savory":4,"concentration":2}'::jsonb,
  jsonb_build_object('intensity',d.intensity,'fat',d.fat,'acidity',d.acidity,'sweetness',d.sweetness,'salt',d.salt,
   'umami',d.umami,'spice',d.spice,'protein',d.protein,'fish',d.fish),null,null,null)->>'score')::numeric desc,d.dish_key limit 1;
update public.enrichment_source_policies set status='reviewed',effective_to=current_date,
 terms_checked_on=current_date,evidence_url='https://example.invalid/synthetic-dish-profile',display_right='allowed',
 normalized_storage_right='prohibited',raw_payload_storage_right='prohibited',offline_sync_right='allowed',retention_right='allowed',cross_household_reuse_right='allowed'
where id in (select e.source_policy_id from public.enrichment_profile_evidence l join public.enrichment_evidence e on e.id=l.evidence_id
 where l.profile_id=(select profile_id from chosen_profile) and l.evidence_role='supports');

select set_config('test.profile_key',(select dish_key from chosen_profile),true);
create function pg_temp.dish_doc() returns jsonb language sql stable as $$select jsonb_set($doc$
{"format":"cellarmanager.producer_research","schema_version":"1.2.0","dataset_version":"1.0.1","generated_on":"2025-01-02","language":"en","status":"draft_for_curator_review","scope":"producer_independent_of_any_household",
 "producer":{"id":"maker","name":"Synthetic Hill Estate","aliases":[],"country":"France","region":"Synthetic Valley","source_ids":["root"]},
 "cuvees":[{"id":"label","name":"Synthetic Terrace","appellation":"Synthetic Valley","region":"Synthetic Valley","color":"white","identity_status":"research_candidate_not_reviewed","source_ids":["root"],"aliases":[],"name_history":[],"vintage_existence_policy":"never_infer_from_vintage_effect_or_name_history"}],
 "vintage_effects":[],"exact_release_calibrations":[],
 "pairing_profiles":[{"cuvee_id":"label","scope":"general_cuvee_not_release","status":"proposed","source_ids":["root"],"hypothesis_basis":"structural_inference_not_directly_tasted","confidence":"medium","service":{},"cautions":[],"pairings":[
  {"dish_key":"placeholder","strength":"avoid","rationale":"The glaze obscures the wine.","source_ids":["one"],"evidence_basis":"structural_inference_not_directly_tasted"}]}],
 "sources":[
  {"id":"root","title":"Registry","url":"https://example.invalid/synthetic-dish/root","type":"producer","checked_on":"2025-01-01","reuse":{"status":"rights_not_reviewed","store_raw_content":false,"pointer_candidate_only":true,"normalized_claim_publication":"requires_curator_and_rights_review"}},
  {"id":"one","title":"First opinion","url":"https://example.invalid/synthetic-dish/one","type":"editorial","checked_on":"2025-01-01","reuse":{"status":"rights_not_reviewed","store_raw_content":false,"pointer_candidate_only":true,"normalized_claim_publication":"requires_curator_and_rights_review"}},
  {"id":"two","title":"Second opinion","url":"https://example.invalid/synthetic-dish/two","type":"editorial","checked_on":"2025-01-01","reuse":{"status":"rights_not_reviewed","store_raw_content":false,"pointer_candidate_only":true,"normalized_claim_publication":"requires_curator_and_rights_review"}}],
 "import_policy":{"canonical_source_of_truth":"cellarmanager_postgresql","review_required":true,"no_direct_household_inventory_write":true,"no_direct_production_publication":true,"release_existence":"never_generate_releases_by_cartesian_product_of_cuvees_and_vintages","unknown_dates":"omit_dates_entirely_rather_than_synthesize_when_uncorroborated"}}
$doc$::jsonb,'{pairing_profiles,0,pairings,0,dish_key}',to_jsonb(current_setting('test.profile_key')))$$;
grant execute on function pg_temp.dish_doc() to authenticated;
set local request.jwt.claim.sub='bbd30000-0000-4000-8000-000000000001'; set local role authenticated;
select is(public.deposit_library_document('bbd30000-0000-4000-8000-000000000010','synthetic.json',pg_temp.dish_doc())->>'status',
 'private','A valid deposit remains private before authorization');
reset role;
select is((select count(*) from private.current_document_dish_items('bbd30000-0000-4000-8000-000000000010')),0::bigint,'Private material does not enter dish discovery');
do $$begin perform private.allow_library_document(pg_temp.dish_doc(),'bbd30000-0000-4000-8000-000000000010',array['identity','fact'],
 '{"root":"https://example.invalid/synthetic-dish/root","one":"https://example.invalid/synthetic-dish/one"}'::jsonb,'Synthetic independent permission'); end$$;
select is((select count(*) from private.current_document_dish_items('bbd30000-0000-4000-8000-000000000010')),1::bigint,'Only individually authorized structured items are visible');
select is((select strength from private.current_document_dish_items('bbd30000-0000-4000-8000-000000000010') where raw_key=current_setting('test.profile_key')),
 'avoid','An explicit warning retains its polarity');
select is((select count(*) from private.current_document_dish_items('bbd30000-0000-4000-8000-000000000011')),0::bigint,'Another household cannot discover an unshared contribution');


insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml,appellation,area,wine_reference_id,wine_reference_type)
select 'bbd30000-0000-4000-8000-000000000020','bbd30000-0000-4000-8000-000000000010','Synthetic Hill Estate','Synthetic Terrace',2020,'white',750,
 'Synthetic Valley','Synthetic Valley',product_id,'product'
from private.library_admitted_claims('bbd30000-0000-4000-8000-000000000010') where kind='product';

insert into public.cellars(id,household_id,name) values
 ('bbd30000-0000-4000-8000-000000000040','bbd30000-0000-4000-8000-000000000010','Synthetic near'),
 ('bbd30000-0000-4000-8000-000000000041','bbd30000-0000-4000-8000-000000000010','Synthetic far'),
 ('bbd30000-0000-4000-8000-000000000042','bbd30000-0000-4000-8000-000000000011','Synthetic foreign'),
 ('bbd30000-0000-4000-8000-000000000043','bbd30000-0000-4000-8000-000000000010','Synthetic retired');
update public.cellars set is_active=false where id='bbd30000-0000-4000-8000-000000000043';
insert into public.locations(id,household_id,cellar_id,code,storage_purpose) values
 ('bbd30000-0000-4000-8000-000000000050','bbd30000-0000-4000-8000-000000000010','bbd30000-0000-4000-8000-000000000040','N1','mixed'),
 ('bbd30000-0000-4000-8000-000000000051','bbd30000-0000-4000-8000-000000000010','bbd30000-0000-4000-8000-000000000041','F1','mixed');
insert into public.holdings(household_id,wine_id,location_id,quantity) values
 ('bbd30000-0000-4000-8000-000000000010','bbd30000-0000-4000-8000-000000000020','bbd30000-0000-4000-8000-000000000050',1),
 ('bbd30000-0000-4000-8000-000000000010','bbd30000-0000-4000-8000-000000000020','bbd30000-0000-4000-8000-000000000051',2);

select set_config('test.generation_before_profile',private.pairing_evidence_generation('bbd30000-0000-4000-8000-000000000010','bbd30000-0000-4000-8000-000000000001'),true);
insert into public.wine_enrichment_projections(household_id,wine_id,knowledge_version_id,projection_type,context_key,
 method,specificity,confidence,input_fingerprint,recommendation)
select w.household_id,w.id,k.id,'pairing','wine-profile','curated-inference','region',0.8,
 private.wine_enrichment_input_fingerprint(w),jsonb_build_object('wine_color',w.color,'traits',jsonb_build_object(
 'body',2,'acidity',4,'tannin',2,'sweetness',0,'alcohol',3,'freshness',4,'savory',4,'concentration',2))
from public.wines w cross join public.enrichment_knowledge_versions k where w.id='bbd30000-0000-4000-8000-000000000020'
 and k.status='active' and k.id=private.enrichment_seed_uuid('knowledge:pairing-v6');
select isnt(private.pairing_evidence_generation('bbd30000-0000-4000-8000-000000000010','bbd30000-0000-4000-8000-000000000001'),
 current_setting('test.generation_before_profile'),'A wine-profile change invalidates both comparison routes');
insert into private.pairing_profile_sources(projection_id,source_kind,source_signature)
 select p.id,'place',private.pairing_place_signature(w) from public.wine_enrichment_projections p
 join public.wines w on w.id=p.wine_id where p.wine_id='bbd30000-0000-4000-8000-000000000020'
 and p.projection_type='pairing' and p.context_key='wine-profile' and p.status='current';
select pg_temp.authorize_synthetic_model_support('bbd30000-0000-4000-8000-000000000010');
select ok(private.dish_wine_profile_complete((select w from public.wines w where w.id='bbd30000-0000-4000-8000-000000000020')),
 'A supported complete synthetic wine profile is recognized by the shared structural ingredients');

-- A second authorized document retains its own source and claim. The reviewed
-- reference is the only mechanism used to join these documents to the profile.
create function pg_temp.other_dish_doc() returns jsonb language sql stable as $$
 select jsonb_set(jsonb_set(jsonb_set(jsonb_set(pg_temp.dish_doc(),'{generated_on}','"2025-01-03"'),
  '{sources,1,url}','"https://example.invalid/synthetic-dish/independent"'),
  '{pairing_profiles,0,pairings,0,strength}','"strong"'),
  '{pairing_profiles,0,pairings,0,rationale}','"The preparation complements the finish."')
$$;
grant execute on function pg_temp.other_dish_doc() to authenticated;
set local request.jwt.claim.sub='bbd30000-0000-4000-8000-000000000001';
set local role authenticated;
select is(public.deposit_library_document('bbd30000-0000-4000-8000-000000000010','second.json',pg_temp.other_dish_doc())->>'status',
 'private','A second independent synthetic document is retained');
reset role;

create function pg_temp.scored_reference(ver integer) returns jsonb language sql stable as $$
 select jsonb_build_object('format','cellarmanager.dish_reference','schema_version',1,'reference','synthetic-scored-flow','version',ver,
  'entries',jsonb_build_array(jsonb_build_object('key','reviewed-preparation','profile_key',(select dish_key from chosen_profile),
   'names',jsonb_build_object('en',(select dish_name from chosen_profile)),
   'reviewed_by','a1111111-1111-4111-8111-111111111111','review_basis','Independently reviewed preparation',
   'rights_basis','Shared display and reuse authorized',
   'aliases',jsonb_build_array(jsonb_build_object('language','en','text',replace((select dish_key from chosen_profile),'-',' '),
    'reviewed_by','a1111111-1111-4111-8111-111111111111','review_basis','Verified preparation equivalence',
    'rights_basis','Shared display and reuse authorized')))))
$$;
grant select on chosen_profile to service_role;
select set_config('test.profile_key',(select dish_key from chosen_profile),true);
set local role authenticated;
select set_config('test.before',public.get_dinner_pairing_with_origin('bbd30000-0000-4000-8000-000000000010',current_setting('test.profile_key'),
 null,null,null,array['bbd30000-0000-4000-8000-000000000040'::uuid],3,null)::text,true);
select ok((current_setting('test.before')::jsonb#>>'{suggestions,0,wine_id}') is not null,
 'The unlinked scoring profile produces a real eligible candidate before documentary mapping');
select is(current_setting('test.before')::jsonb#>>'{suggestions,0,score_label}','Excellent match',
 'The measured baseline is a strong numeric match before any documentary warning');
select set_config('test.score',(select recommendation->>'score' from public.wine_enrichment_projections
 where id=(current_setting('test.before')::jsonb#>>'{suggestions,0,projection_id}')::uuid),true);
reset role;
set local role service_role;
select is(public.import_reviewed_dish_reference(pg_temp.scored_reference(1))->>'status','imported',
 'An authorized structured reference connects the reviewed warning to the scoring profile');
reset role;
set local role authenticated;
select set_config('test.warning',public.get_dinner_pairing_with_origin('bbd30000-0000-4000-8000-000000000010',current_setting('test.profile_key'),
 null,null,null,array['bbd30000-0000-4000-8000-000000000040'::uuid],3,null)::text,true);
select is(current_setting('test.warning')::jsonb#>>'{suggestions,0,score_label}','Pairing discouraged',
 'An imported documented warning qualifies the scored fresh-search result');
select is(current_setting('test.warning')::jsonb#>>'{suggestions,0,wine_id}',current_setting('test.before')::jsonb#>>'{suggestions,0,wine_id}',
 'The warning does not change the candidate selected by the numeric model');
select is((select recommendation->>'score' from public.wine_enrichment_projections
 where id=(current_setting('test.warning')::jsonb#>>'{suggestions,0,projection_id}')::uuid),current_setting('test.score'),
 'Documentary warning does not invent a numeric score penalty');
select is(public.get_dinner_pairing_with_origin('bbd30000-0000-4000-8000-000000000010',current_setting('test.profile_key'),
 null,null,null,array['bbd30000-0000-4000-8000-000000000040'::uuid],3,'bbd30000-0000-4000-8000-000000000020')
 #>>'{suggestions,0,score_label}','Pairing discouraged','Wine-origin navigation retains the same warning');
reset role;
select private.allow_library_document(pg_temp.other_dish_doc(),'bbd30000-0000-4000-8000-000000000010',array['identity','fact'],
 '{"root":"https://example.invalid/synthetic-dish/root","one":"https://example.invalid/synthetic-dish/independent"}'::jsonb,'Synthetic independent permission');
set local role service_role;
select is(public.import_reviewed_dish_reference(pg_temp.scored_reference(2))->>'status','imported',
 'A later reviewed reference preserves the verified preparation while independent evidence changes');
reset role;
select set_config('test.reference_dish',(select value->>'id' from jsonb_array_elements(
 public.get_pairing_dish_references('bbd30000-0000-4000-8000-000000000010')) value
 where value#>>'{profile,key}'=current_setting('test.profile_key') limit 1),true);
select isnt(current_setting('test.reference_dish'),'','The supported discovery response exposes the current reviewed identity');
select is((select count(distinct source_ref) from private.current_dish_items('bbd30000-0000-4000-8000-000000000010')
 where raw_key=current_setting('test.profile_key') and dish_id=current_setting('test.reference_dish')::uuid),
 2::bigint,'The verified preparation retains the independent source documents');
set local role authenticated;
select is(public.get_dinner_pairing_with_origin('bbd30000-0000-4000-8000-000000000010',current_setting('test.profile_key'),
 null,null,null,array['bbd30000-0000-4000-8000-000000000040'::uuid],3,null)#>>'{suggestions,0,score_label}',
 'Conflicting pairing evidence','Fresh search exposes conflicting documentary evidence');
select is(public.get_dinner_pairing_with_origin('bbd30000-0000-4000-8000-000000000010',current_setting('test.profile_key'),
 null,null,null,array['bbd30000-0000-4000-8000-000000000040'::uuid],3,'bbd30000-0000-4000-8000-000000000020')
 #>>'{suggestions,0,score_label}','Conflicting pairing evidence','Wine-origin navigation exposes the same conflict');
-- The client requests both responses for a documented preparation with a
-- scoring profile. Complete wines must not get a duplicate unscored result.
do $$
declare h uuid:='bbd30000-0000-4000-8000-000000000010'; chosen uuid[]; ranked jsonb; editorial jsonb;
begin
 for chosen in select null::uuid[] union all select array['bbd30000-0000-4000-8000-000000000040'::uuid] loop
  ranked:=public.get_dinner_pairing_with_origin(h,current_setting('test.profile_key'),null,null,null,chosen,3,null);
  editorial:=public.get_dish_editorial_suggestions(h,current_setting('test.reference_dish')::uuid,chosen,null,
    'bbd30000-0000-4000-8000-000000000020');
  if editorial->>'status' is distinct from 'scored'
     or editorial->>'advice_generation' is distinct from ranked->>'advice_generation'
     or editorial->>'origin_reason' is distinct from 'conflicting-evidence'
     or editorial->'suggestions' is distinct from '[]'::jsonb or editorial->'warnings' is distinct from '[]'::jsonb
     or ranked#>>'{suggestions,0,score_label}' is distinct from 'Conflicting pairing evidence' then
   raise exception 'Scored and documented responses disagree';
  end if;
 end loop;
end $$;
select * from finish();
rollback;
