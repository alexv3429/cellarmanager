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
  {"dish_key":"placeholder","strength":"strong","rationale":"The preparation complements the finish.","source_ids":["one"],"evidence_basis":"structural_inference_not_directly_tasted"}]}],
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
 'strong','An explicit positive contribution retains its polarity');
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


-- Score before joining documentary evidence: a useful control against a
-- contribution being converted into an undocumented numerical bonus.
set local request.jwt.claim.sub='bbd30000-0000-4000-8000-000000000001'; set local role authenticated;
do $$declare result jsonb; begin
 result:=public.get_dinner_pairing_with_origin('bbd30000-0000-4000-8000-000000000010',current_setting('test.profile_key'),
  null,null,null,array['bbd30000-0000-4000-8000-000000000040'::uuid],3,null);
 if result#>>'{suggestions,0,projection_id}' is null then raise exception 'Missing scored control: %',result; end if;
 perform set_config('test.d3_score_before',(select recommendation->>'score' from public.wine_enrichment_projections
  where id=(result#>>'{suggestions,0,projection_id}')::uuid),true);
end$$;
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

set local role service_role;
select is(public.import_reviewed_dish_reference(pg_temp.scored_reference(1))->>'status','imported',
 'D3 a reviewed reference links a preparation without direct private mapping writes');
reset role;
select set_config('test.d3_id',(select dish_id::text from private.dish_reference_import_keys where reference='synthetic-scored-flow'),true);

-- Test documentary suggestions without an active scoring model: a missing
-- model is not an implicit score, and the separately tested scorer remains independent.
update public.enrichment_source_policies set status='retired' where id in (
 select e.source_policy_id from public.enrichment_profile_evidence l join public.enrichment_evidence e on e.id=l.evidence_id
 where l.profile_id=(select profile_id from chosen_profile) and l.evidence_role='supports');
select set_config('test.item_digest',(select distinct source_ref from private.current_document_dish_items('bbd30000-0000-4000-8000-000000000010')),true);
create function pg_temp.item_manifest(ref text,ver integer,include_item boolean,first_year integer default 2021) returns jsonb language sql stable as $$
 select jsonb_build_object('format','cellarmanager.dish_reference','schema_version',1,'reference',ref,'version',ver,'entries','[]'::jsonb,
  'items',case when include_item then jsonb_build_array(jsonb_build_object('source_kind','document','source_ref',current_setting('test.item_digest'),
   'source_digest',current_setting('test.item_digest'),'profile_index',0,'item_index',0,'resolution','precise',
   'identity_ref','synthetic-scored-flow/reviewed-preparation','first_vintage',first_year,'last_vintage',2022,'format_ml',750,'wine_color','white',
   'reviewed_by','a1111111-1111-4111-8111-111111111111','review_basis','Reviewed exact source item scope',
   'rights_basis','Reviewed structured mapping rights')) else '[]'::jsonb end)
$$;
select set_config('test.before_items',private.library_generation('bbd30000-0000-4000-8000-000000000010'),true);
set local role authenticated;
select throws_ok(format('select public.import_reviewed_dish_reference(%L::jsonb)',pg_temp.item_manifest('scope-unauthorized',1,true)), '42501', null,'Ordinary members cannot publish source item mappings');
select throws_ok($q$select public.list_reviewed_dish_source_items('bbd30000-0000-4000-8000-000000000010')$q$, '42501', null,'Ordinary members cannot list operator source coordinates');
reset role;
set local role service_role;
select is(jsonb_array_length(public.list_reviewed_dish_source_items('bbd30000-0000-4000-8000-000000000010')),1,'The operator can identify the authorized exact item');
select is(jsonb_array_length(public.list_reviewed_dish_source_items('bbd30000-0000-4000-8000-000000000011')),0,'The listing cannot import an unshared document into another household');
select throws_ok(format('select public.import_reviewed_dish_reference(%L::jsonb)',jsonb_set(pg_temp.item_manifest('scope-invalid',1,true),'{items,0,source_digest}',to_jsonb(repeat('0',64)))),null,null,'A source-content mismatch is rejected');
select is(public.import_reviewed_dish_reference(pg_temp.item_manifest('scope-alpha',1,true))->>'status','imported','A reviewed item scope is published through the supported importer');
reset role;
select isnt(private.library_generation('bbd30000-0000-4000-8000-000000000010'),current_setting('test.before_items'),'Publishing the item invalidates the mounted evidence generation');
select is((select first_vintage from private.current_document_dish_items('bbd30000-0000-4000-8000-000000000010')),2021,'Exact item retains reviewed first vintage');
select is((select last_vintage from private.current_document_dish_items('bbd30000-0000-4000-8000-000000000010')),2022,'Exact item retains reviewed last vintage');
select is((select format_ml from private.current_document_dish_items('bbd30000-0000-4000-8000-000000000010')),750,'Exact item retains reviewed format');
select is((select wine_color from private.current_document_dish_items('bbd30000-0000-4000-8000-000000000010')),'white','Exact item retains reviewed color');
set local role authenticated;
select is((select count(*) from jsonb_array_elements(public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000020')) x where x->>'id'=current_setting('test.d3_id')),0::bigint,'A 2020 bottle does not receive a 2021-22 item');
reset role;
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml,appellation,area,wine_reference_id,wine_reference_type)
select 'bbd30000-0000-4000-8000-000000000021',household_id,producer,cuvee,2021,color,format_ml,appellation,area,wine_reference_id,wine_reference_type from public.wines where id='bbd30000-0000-4000-8000-000000000020';
insert into public.holdings(household_id,wine_id,location_id,quantity) values
 ('bbd30000-0000-4000-8000-000000000010','bbd30000-0000-4000-8000-000000000021','bbd30000-0000-4000-8000-000000000050',1);
create function pg_temp.offline_manifest(ref text,ver integer) returns jsonb language sql stable as $$
 select jsonb_set(pg_temp.item_manifest(ref,ver,true),'{items,0,offline}',jsonb_build_object(
  'language','en','text',replace(current_setting('test.profile_key'),'_',' '),
  'valid_until',to_char((statement_timestamp()+interval '2 hours') at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS"Z"'),
  'label_basis','Synthetic license expressly allows offline display of this exact label',
  'relationship_basis','Synthetic license expressly allows offline display of this wine relationship',
  'audience',jsonb_build_object('scope','household','household_id','bbd30000-0000-4000-8000-000000000010')))
$$;
set local role authenticated;
select is((select x->'offline_labels' from jsonb_array_elements(public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000021')) x where x->>'id'=current_setting('test.d3_id')),'[]'::jsonb,
 'An online source grant alone does not grant offline display');
reset role;
set local role service_role;
select throws_ok(format('select public.import_reviewed_dish_reference(%L::jsonb)',jsonb_set(pg_temp.offline_manifest('scope-invalid-label',1),'{items,0,offline,text}',to_jsonb('Different unlicensed text'::text))),null,null,
 'An offline grant cannot substitute a different source label');
select throws_ok(format('select public.import_reviewed_dish_reference(%L::jsonb)',pg_temp.offline_manifest('scope-licensed',1)#-'{items,0,offline,relationship_basis}'),null,null,
 'A separate express offline relationship right is required');
select throws_ok(format('select public.import_reviewed_dish_reference(%L::jsonb)',jsonb_set(pg_temp.offline_manifest('scope-no-recipient',1),'{items,0,offline,audience}','{"scope":"household"}'::jsonb)),null,null,
 'A household audience without its exact recipient is rejected');
select throws_ok(format('select public.import_reviewed_dish_reference(%L::jsonb)',jsonb_set(pg_temp.offline_manifest('scope-invalid-recipient',1),'{items,0,offline,audience}',
 '{"scope":"household","household_id":"not-a-uuid"}'::jsonb)),null,null,
 'A malformed household recipient is rejected at import');
select throws_ok(format('select public.import_reviewed_dish_reference(%L::jsonb)',jsonb_set(pg_temp.offline_manifest('scope-contradiction',1),'{items,0,offline,audience}',
 '{"scope":"all-authorized-households","household_id":"bbd30000-0000-4000-8000-000000000010"}'::jsonb)),null,null,
 'Contradictory global and household audience terms are rejected');
select is(public.import_reviewed_dish_reference(pg_temp.offline_manifest('scope-alpha',2))->>'status','imported',
 'A separately licensed exact source item is imported by the authorized operator');
reset role;
set local role authenticated;
select set_config('test.offline_label',(select (x->'offline_labels'->0)::text from jsonb_array_elements(public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000021')) x where x->>'id'=current_setting('test.d3_id')),true);
select is(current_setting('test.offline_label')::jsonb->>'text',replace(current_setting('test.profile_key'),'_',' '),'Only the exact licensed source label can be retained');
select is(current_setting('test.offline_label')::jsonb->>'language','en','The retained label keeps its source language');
select is(current_setting('test.offline_label')::jsonb->>'user_id','bbd30000-0000-4000-8000-000000000001','The lease is bound to the authenticated user');
select is(current_setting('test.offline_label')::jsonb->>'household_id','bbd30000-0000-4000-8000-000000000010','The lease is bound to the household');
select is(current_setting('test.offline_label')::jsonb->>'wine_id','bbd30000-0000-4000-8000-000000000021','The lease is bound to the exact applicable wine');
select is(current_setting('test.offline_label')::jsonb->>'wine_edit_token',(select x->>'wine_edit_token' from jsonb_array_elements(public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000021')) x where x->>'id'=current_setting('test.d3_id')),
 'The lease carries the live wine identity token');
select ok((current_setting('test.offline_label')::jsonb->>'expires_at')::timestamptz>(current_setting('test.offline_label')::jsonb->>'server_time')::timestamptz
 and (current_setting('test.offline_label')::jsonb->>'expires_at')::timestamptz<=(current_setting('test.offline_label')::jsonb->>'server_time')::timestamptz+interval '1 hour',
 'The offline lease is bounded to one hour and server time');
select is((select count(*) from jsonb_array_elements(public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000020')) x where x->'offline_labels'<>'[]'::jsonb),0::bigint,
 'The license cannot extend to the excluded vintage');
select is(current_setting('test.offline_label')::jsonb->'wine_identity',
 (select x->'wine_identity' from jsonb_array_elements(public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000021')) x where x->>'id'=current_setting('test.d3_id')),
 'The lease carries the exact live wine identity snapshot');
set local request.jwt.claim.sub='bbd30000-0000-4000-8000-000000000002';
select throws_ok($q$select public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000021')$q$,'42501',null,
 'Another household member cannot receive the label or relationship');
set local request.jwt.claim.sub='bbd30000-0000-4000-8000-000000000001';
reset role;
-- Independently bounded editorial permission must shorten the lease too.
insert into private.library_editor_rules(id,membership_id,household_id,editor_id,scope,kinds,individual_review,accreditation,editorial_clearance,received_from,valid_until)
 select 'bbd30000-0000-4000-8000-000000000099',id,household_id,user_id,'[]'::jsonb,array['identity','fact'],'{}'::text[],
  'Synthetic editorial accreditation','Synthetic editorial clearance',statement_timestamp()-interval '1 minute',statement_timestamp()+interval '15 minutes'
 from public.household_members where household_id='bbd30000-0000-4000-8000-000000000010' and user_id='bbd30000-0000-4000-8000-000000000001';
update private.library_document_grants set rule_id='bbd30000-0000-4000-8000-000000000099'
 where household_id='bbd30000-0000-4000-8000-000000000010' and digest=current_setting('test.item_digest') and revoked_at is null;
select set_config('test.rule_expiry',(select valid_until::text from private.library_editor_rules where id='bbd30000-0000-4000-8000-000000000099'),true);
set local role authenticated;
select ok((select (x#>>'{offline_labels,0,expires_at}')::timestamptz<=current_setting('test.rule_expiry')::timestamptz
 from jsonb_array_elements(public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000021')) x where x->>'id'=current_setting('test.d3_id')),
 'The offline lease cannot outlast its independent editorial authorization');
select is((select jsonb_array_length(x->'offline_labels') from jsonb_array_elements(public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000021')) x where x->>'id'=current_setting('test.d3_id')),1,
 'One licensed source returns only its own language');
reset role;
create function pg_temp.french_source() returns jsonb language sql stable as $$
 select jsonb_set(jsonb_set(pg_temp.dish_doc(),'{language}','"fr"'),'{pairing_profiles,0,pairings,0,dish_key}','"racines_roties"')
$$;
grant execute on function pg_temp.french_source() to authenticated;
set local role authenticated;
select is(public.deposit_library_document('bbd30000-0000-4000-8000-000000000010','independent-fr.json',pg_temp.french_source())->>'status','private',
 'The independent French synthetic document follows the supported deposit workflow');
reset role;
select private.allow_library_document(pg_temp.french_source(),'bbd30000-0000-4000-8000-000000000010',array['identity','fact'],
 '{"root":"https://example.invalid/synthetic-dish/root","one":"https://example.invalid/synthetic-dish/one"}'::jsonb,'Independently licensed French synthetic source');
select set_config('test.fr_digest',private.library_document_hash(pg_temp.french_source()),true);
set local role service_role;
select is(public.import_reviewed_dish_reference(
 jsonb_set(jsonb_set(jsonb_set(jsonb_set(pg_temp.offline_manifest('scope-fr',1),
  '{items,0,source_ref}',to_jsonb(current_setting('test.fr_digest'))),'{items,0,source_digest}',to_jsonb(current_setting('test.fr_digest'))),
  '{items,0,offline,language}','"fr"'),'{items,0,offline,text}','"racines roties"'))->>'status','imported',
 'An independently licensed French source is explicitly mapped to the same preparation');
reset role;
set local role authenticated;
select is((select jsonb_agg(label->>'language' order by label->>'language') from jsonb_array_elements(public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000021')) x
 cross join lateral jsonb_array_elements(x->'offline_labels') label where x->>'id'=current_setting('test.d3_id')),'["en","fr"]'::jsonb,
 'Both independently licensed source languages are returned without translation');
select is((select label->>'text' from jsonb_array_elements(public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000021')) x
 cross join lateral jsonb_array_elements(x->'offline_labels') label where x->>'id'=current_setting('test.d3_id') and label->>'language'='fr'),
 'racines roties','The French lease carries only the exact separately licensed source label');
reset role;
set local role service_role;
select is(public.import_reviewed_dish_reference(pg_temp.item_manifest('scope-fr',2,false))->>'status','imported',
 'The French reference can be withdrawn independently');
reset role;
set local role authenticated;
select is((select jsonb_agg(label->>'language' order by label->>'language') from jsonb_array_elements(public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000021')) x
 cross join lateral jsonb_array_elements(x->'offline_labels') label where x->>'id'=current_setting('test.d3_id')),'["en"]'::jsonb,
 'Withdrawing the French license preserves only the independently licensed English label');
reset role;
select private.revoke_library_authorization(id,'Synthetic French source withdrawn') from private.library_document_grants
 where household_id='bbd30000-0000-4000-8000-000000000010' and digest=current_setting('test.fr_digest') and revoked_at is null;
set local role authenticated;
reset role;
select private.allow_library_document(pg_temp.dish_doc(),'bbd30000-0000-4000-8000-000000000011',array['identity','fact'],
 '{"root":"https://example.invalid/synthetic-dish/root","one":"https://example.invalid/synthetic-dish/one"}'::jsonb,'Independently verified second household permission');
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml,appellation,area,wine_reference_id,wine_reference_type)
select 'bbd30000-0000-4000-8000-000000000024','bbd30000-0000-4000-8000-000000000011',producer,cuvee,2021,color,format_ml,appellation,area,wine_reference_id,wine_reference_type
 from public.wines where id='bbd30000-0000-4000-8000-000000000021';
set local request.jwt.claim.sub='bbd30000-0000-4000-8000-000000000002';
set local role authenticated;
select is((select count(*) from jsonb_array_elements(public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000024')) x where x->>'id'=current_setting('test.d3_id')),1::bigint,
 'A second household can independently have the same online source right');
select is((select x->'offline_labels' from jsonb_array_elements(public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000024')) x where x->>'id'=current_setting('test.d3_id')),'[]'::jsonb,
 'A household-only license does not authorize another online recipient offline');
reset role;
set local role service_role;
select is(public.import_reviewed_dish_reference(jsonb_set(pg_temp.offline_manifest('scope-alpha',3),'{items,0,offline,audience}', '{"scope":"all-authorized-households"}'::jsonb))->>'status','imported',
 'An operator may explicitly attest a globally licensed audience');
reset role;
set local role authenticated;
select is((select x#>>'{offline_labels,0,household_id}' from jsonb_array_elements(public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000024')) x where x->>'id'=current_setting('test.d3_id')),
 'bbd30000-0000-4000-8000-000000000011','Explicit global rights allow the second independently authorized household');
select is((select x#>>'{offline_labels,0,user_id}' from jsonb_array_elements(public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000024')) x where x->>'id'=current_setting('test.d3_id')),
 'bbd30000-0000-4000-8000-000000000002','A globally licensed source still issues an individually bound lease');
set local request.jwt.claim.sub='bbd30000-0000-4000-8000-000000000001';
select is((select count(*) from jsonb_array_elements(public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000021')) x where x->>'id'=current_setting('test.d3_id')),1::bigint,'A 2021 matching bottle receives the authorized item');
select is(public.get_dish_editorial_suggestions('bbd30000-0000-4000-8000-000000000010',current_setting('test.d3_id')::uuid,array['bbd30000-0000-4000-8000-000000000040'::uuid],null,null,3)#>>'{suggestions,0,wine_id}',
 'bbd30000-0000-4000-8000-000000000021','Fresh dish search recommends only the matching edition');
select is(public.get_dish_editorial_suggestions('bbd30000-0000-4000-8000-000000000010',current_setting('test.d3_id')::uuid,array['bbd30000-0000-4000-8000-000000000040'::uuid],null,'bbd30000-0000-4000-8000-000000000020',3)->>'origin_reason',
 null,'A nonmatching vintage is not injected by wine-origin navigation');
select is(public.get_dish_editorial_suggestions('bbd30000-0000-4000-8000-000000000010',current_setting('test.d3_id')::uuid,array['bbd30000-0000-4000-8000-000000000040'::uuid],null,'bbd30000-0000-4000-8000-000000000021',3)->>'origin_reason',
 'available','The matching vintage is available on the wine-origin path');
reset role;
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml,appellation,area,wine_reference_id,wine_reference_type)
select 'bbd30000-0000-4000-8000-000000000022',household_id,producer,cuvee,2021,color,1500,appellation,area,wine_reference_id,wine_reference_type from public.wines where id='bbd30000-0000-4000-8000-000000000020';
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml,appellation,area,wine_reference_id,wine_reference_type)
select 'bbd30000-0000-4000-8000-000000000023',household_id,producer,cuvee,2021,'red',750,appellation,area,wine_reference_id,wine_reference_type from public.wines where id='bbd30000-0000-4000-8000-000000000020';
set local role authenticated;
select is((select count(*) from jsonb_array_elements(public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000022')) x where x->>'id'=current_setting('test.d3_id')),0::bigint,'Different format does not receive the scoped item');
select is((select count(*) from jsonb_array_elements(public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000023')) x where x->>'id'=current_setting('test.d3_id')),0::bigint,'Different color does not receive the scoped item');
reset role;
set local role service_role;
select is(public.import_reviewed_dish_reference(pg_temp.item_manifest('scope-beta',1,true))->>'status','imported','A second independent reference can support the identical mapping');
select is(public.import_reviewed_dish_reference(jsonb_set(pg_temp.scored_reference(2),'{entries}','[]'::jsonb))->>'status','imported','The identity reference may itself be withdrawn');
reset role;
select is((select dish_id from private.current_document_dish_items('bbd30000-0000-4000-8000-000000000010')),null::uuid,'An item does not retain an independently withdrawn identity');
set local role authenticated;
select is((select count(*) from jsonb_array_elements(public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000021')) x where x->'offline_labels'<>'[]'::jsonb),0::bigint,
 'Withdrawing the reviewed identity invalidates its offline relationship');
reset role;
set local role service_role;
select is(public.import_reviewed_dish_reference(pg_temp.scored_reference(3))->>'status','imported','The same reviewed identity may be reauthorized');
reset role;
select is((select dish_id::text from private.current_document_dish_items('bbd30000-0000-4000-8000-000000000010')),current_setting('test.d3_id'),'Reauthorization restores the original stable identity');
set local role service_role;
select throws_ok(format('select public.import_reviewed_dish_reference(%L::jsonb)',pg_temp.item_manifest('scope-conflict',1,true,2020)),null,null,'A conflicting independent scope is rejected atomically');
select is(public.import_reviewed_dish_reference(pg_temp.item_manifest('scope-alpha',4,false))->>'status','imported','The first independent assertion can be withdrawn');
reset role;
select is((select first_vintage from private.current_document_dish_items('bbd30000-0000-4000-8000-000000000010')),2021,'The independent remaining assertion still controls the item');
set local role authenticated;
select is((select x->'offline_labels' from jsonb_array_elements(public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000021')) x where x->>'id'=current_setting('test.d3_id')),'[]'::jsonb,
 'A remaining unlicensed reference does not inherit withdrawn offline rights');
reset role;
set local role service_role;
select is(public.import_reviewed_dish_reference(jsonb_set(pg_temp.offline_manifest('scope-short',1),'{items,0,offline,valid_until}',to_jsonb(to_char((statement_timestamp()+interval '3 seconds') at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS"Z"'))))->>'status','imported',
 'A short bounded independent license is accepted');
reset role;
set local role authenticated;
select ok((select x->'offline_labels'<>'[]'::jsonb from jsonb_array_elements(public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000021')) x where x->>'id'=current_setting('test.d3_id')),
 'The unexpired independent license is effective');
select pg_sleep(4);
select is((select x->'offline_labels' from jsonb_array_elements(public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000021')) x where x->>'id'=current_setting('test.d3_id')),'[]'::jsonb,
 'Offline rights expire independently without a new import');
reset role;
select private.revoke_library_authorization(id,'Synthetic source right revoked') from private.library_document_grants
 where household_id='bbd30000-0000-4000-8000-000000000010' and digest=current_setting('test.item_digest') and revoked_at is null;
set local role authenticated;
select is(jsonb_array_length(public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000021')),0,
 'Withdrawing the documentary authorization removes the source and any offline grant');
reset role;
select private.allow_library_document(pg_temp.dish_doc(),'bbd30000-0000-4000-8000-000000000010',array['identity','fact'],
 '{"root":"https://example.invalid/synthetic-dish/root","one":"https://example.invalid/synthetic-dish/one"}'::jsonb,'Synthetic independent permission');
set local role service_role;
select is(public.import_reviewed_dish_reference(pg_temp.item_manifest('scope-short',2,false))->>'status','imported','The expired license does not itself withdraw its identity assertion');
select is(public.import_reviewed_dish_reference(pg_temp.item_manifest('scope-beta',2,false))->>'status','imported','The final assertion can be withdrawn');
reset role;
select is((select dish_id from private.current_document_dish_items('bbd30000-0000-4000-8000-000000000010')),null::uuid,'Final withdrawal is unresolved and never broadens the source item');
set local role authenticated;
select is((select count(*) from jsonb_array_elements(public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000021')) x where x->>'id'=current_setting('test.d3_id')),0::bigint,'A withdrawn mapping no longer supports wine-origin advice');
reset role;
select * from finish();
rollback;
