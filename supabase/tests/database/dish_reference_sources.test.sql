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
create function pg_temp.dish_doc() returns jsonb language sql immutable as $$select $doc$
{"format":"cellarmanager.producer_research","schema_version":"1.2.0","dataset_version":"1.0.1","generated_on":"2025-01-02","language":"en","status":"draft_for_curator_review","scope":"producer_independent_of_any_household",
 "producer":{"id":"maker","name":"Synthetic Hill Estate","aliases":[],"country":"France","region":"Synthetic Valley","source_ids":["root"]},
 "cuvees":[{"id":"label","name":"Synthetic Terrace","appellation":"Synthetic Valley","region":"Synthetic Valley","color":"white","identity_status":"research_candidate_not_reviewed","source_ids":["root"],"aliases":[],"name_history":[],"vintage_existence_policy":"never_infer_from_vintage_effect_or_name_history"}],
 "vintage_effects":[],"exact_release_calibrations":[],
 "pairing_profiles":[{"cuvee_id":"label","scope":"general_cuvee_not_release","status":"proposed","source_ids":["root"],"hypothesis_basis":"structural_inference_not_directly_tasted","confidence":"medium","service":{},"cautions":[],"pairings":[
  {"dish_key":"roasted_celeriac","strength":"strong","rationale":"The roasted surface complements the finish.","source_ids":["one"],"evidence_basis":"structural_inference_not_directly_tasted"},
  {"dish_key":"glazed_turnip","strength":"avoid","rationale":"The glaze obscures the wine.","source_ids":["one"],"evidence_basis":"structural_inference_not_directly_tasted"},
  {"dish_key":"steamed_squash","strength":"possible","rationale":"The texture is delicate.","source_ids":["two"],"evidence_basis":"structural_inference_not_directly_tasted"}]}],
 "sources":[
  {"id":"root","title":"Registry","url":"https://example.invalid/synthetic-dish/root","type":"producer","checked_on":"2025-01-01","reuse":{"status":"rights_not_reviewed","store_raw_content":false,"pointer_candidate_only":true,"normalized_claim_publication":"requires_curator_and_rights_review"}},
  {"id":"one","title":"First opinion","url":"https://example.invalid/synthetic-dish/one","type":"editorial","checked_on":"2025-01-01","reuse":{"status":"rights_not_reviewed","store_raw_content":false,"pointer_candidate_only":true,"normalized_claim_publication":"requires_curator_and_rights_review"}},
  {"id":"two","title":"Second opinion","url":"https://example.invalid/synthetic-dish/two","type":"editorial","checked_on":"2025-01-01","reuse":{"status":"rights_not_reviewed","store_raw_content":false,"pointer_candidate_only":true,"normalized_claim_publication":"requires_curator_and_rights_review"}}],
 "import_policy":{"canonical_source_of_truth":"cellarmanager_postgresql","review_required":true,"no_direct_household_inventory_write":true,"no_direct_production_publication":true,"release_existence":"never_generate_releases_by_cartesian_product_of_cuvees_and_vintages","unknown_dates":"omit_dates_entirely_rather_than_synthesize_when_uncorroborated"}}
$doc$::jsonb$$;
grant execute on function pg_temp.dish_doc() to authenticated;
set local request.jwt.claim.sub='bbd30000-0000-4000-8000-000000000001'; set local role authenticated;
select is(public.deposit_library_document('bbd30000-0000-4000-8000-000000000010','synthetic.json',pg_temp.dish_doc())->>'status',
 'private','A valid deposit remains private before authorization');
reset role;
select is((select count(*) from private.current_document_dish_items('bbd30000-0000-4000-8000-000000000010')),0::bigint,'Private material does not enter dish discovery');
do $$begin perform private.allow_library_document(pg_temp.dish_doc(),'bbd30000-0000-4000-8000-000000000010',array['identity','fact'],
 '{"root":"https://example.invalid/synthetic-dish/root","one":"https://example.invalid/synthetic-dish/one"}'::jsonb,'Synthetic independent permission'); end$$;
select is((select count(*) from private.current_document_dish_items('bbd30000-0000-4000-8000-000000000010')),2::bigint,'Only individually authorized structured items are visible');
select is((select strength from private.current_document_dish_items('bbd30000-0000-4000-8000-000000000010') where raw_key='glazed_turnip'),
 'avoid','An explicit warning retains its polarity');
select is((select count(*) from private.current_document_dish_items('bbd30000-0000-4000-8000-000000000011')),0::bigint,'Another household cannot discover an unshared contribution');

-- Equivalent claims from two distinct authorized documents must not keep an
-- item-specific mapping alive when only its own grant is withdrawn.
create function pg_temp.twinned_grant_doc() returns jsonb language sql immutable as $$
 select jsonb_set(pg_temp.dish_doc(),'{generated_on}','"2025-01-03"'::jsonb)
$$;
grant execute on function pg_temp.twinned_grant_doc() to authenticated;
set local role authenticated;
select is(public.deposit_library_document('bbd30000-0000-4000-8000-000000000010','synthetic-twin.json',pg_temp.twinned_grant_doc())->>'status',
 'private','A second independently authorized synthetic document is retained');
reset role;
do $$begin perform private.allow_library_document(pg_temp.twinned_grant_doc(),'bbd30000-0000-4000-8000-000000000010',array['identity','fact'],
 '{"root":"https://example.invalid/synthetic-dish/root","one":"https://example.invalid/synthetic-dish/one"}'::jsonb,'Synthetic parallel permission'); end$$;
select set_config('test.claim_versions',(select string_agg(c.version,',' order by c.claim_id) from private.library_admitted_claims('bbd30000-0000-4000-8000-000000000010') c),true);
select set_config('test.source_generation',private.library_generation('bbd30000-0000-4000-8000-000000000010'),true);
set local role authenticated;
select set_config('test.session_generation',public.library_session('bbd30000-0000-4000-8000-000000000010')->>'version',true);
reset role;
select private.revoke_library_authorization(id,'Synthetic source withdrawal') from private.library_document_grants
 where household_id='bbd30000-0000-4000-8000-000000000010' and digest=private.library_document_hash(pg_temp.dish_doc()) and revoked_at is null;
select is((select string_agg(c.version,',' order by c.claim_id) from private.library_admitted_claims('bbd30000-0000-4000-8000-000000000010') c),
 current_setting('test.claim_versions'),'The independent twin keeps the same admitted claim versions');
select isnt(private.library_generation('bbd30000-0000-4000-8000-000000000010'),current_setting('test.source_generation'),
 'Withdrawing one document still changes the source-specific recommendation generation');
set local role authenticated;
select isnt(public.library_session('bbd30000-0000-4000-8000-000000000010')->>'version',current_setting('test.session_generation'),
 'The mounted session also sees the source-specific grant withdrawal');
reset role;
select ok(not exists(select 1 from private.current_document_dish_items('bbd30000-0000-4000-8000-000000000010')
 where source_ref=private.library_document_hash(pg_temp.dish_doc())), 'Only the withdrawn source items disappear');
select ok(exists(select 1 from private.current_document_dish_items('bbd30000-0000-4000-8000-000000000010')
 where source_ref=private.library_document_hash(pg_temp.twinned_grant_doc())), 'The independently authorized twin remains');
select private.revoke_library_authorization(id,'End synthetic parallel control') from private.library_document_grants
 where household_id='bbd30000-0000-4000-8000-000000000010' and digest=private.library_document_hash(pg_temp.twinned_grant_doc()) and revoked_at is null;
do $$begin perform private.allow_library_document(pg_temp.dish_doc(),'bbd30000-0000-4000-8000-000000000010',array['identity','fact'],
 '{"root":"https://example.invalid/synthetic-dish/root","one":"https://example.invalid/synthetic-dish/one"}'::jsonb,'Restore synthetic permission'); end$$;

insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml,appellation,area,wine_reference_id,wine_reference_type)
select 'bbd30000-0000-4000-8000-000000000020','bbd30000-0000-4000-8000-000000000010','Synthetic Hill Estate','Synthetic Terrace',2020,'white',750,
 'Synthetic Valley','Synthetic Valley',product_id,'product'
from private.library_admitted_claims('bbd30000-0000-4000-8000-000000000010') where kind='product';
set local role authenticated;
select is(jsonb_array_length(public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000020')),2,
 'The associated wine exposes exactly its two authorized structured items');
select is((select count(*) from jsonb_array_elements(public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000020')) x
 where x->>'polarity'='avoid'),1::bigint,'A warning is not transformed into a positive link');
select ok(exists(select 1 from jsonb_array_elements(public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000020')) x,
 jsonb_array_elements(x->'evidence') e where e#>>'{scope,wine_color}'='white' and e#>>'{scope,kind}'='document'),
 'The authorized documentary explanation retains its applicable source scope');
select is((select count(*) from jsonb_array_elements(public.get_pairing_dish_references('bbd30000-0000-4000-8000-000000000010')) x
 where x->'source_names' @> '[{"language":"en","text":"roasted celeriac"}]'::jsonb
    or x->'source_names' @> '[{"language":"en","text":"glazed turnip"}]'::jsonb),2::bigint,
 'Both authorized preparations enter household discovery alongside the public catalog');
select ok(not exists(select 1 from jsonb_array_elements(public.get_pairing_dish_references('bbd30000-0000-4000-8000-000000000010')) x
 where x->'source_names' @> '[{"language":"en","text":"steamed squash"}]'::jsonb),
 'An item from an unverified source never enters discovery');
select throws_ok($$select public.get_pairing_dish_references('bbd30000-0000-4000-8000-000000000011')$$,
 '42501',null,'Another household cannot be enumerated');
set local request.jwt.claim.sub='bbd30000-0000-4000-8000-000000000002';
select throws_ok($$select public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000020')$$,
 '42501','Wine is not accessible','Another household cannot inspect a known wine ID');
select throws_ok($$select public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000099')$$,
 '42501','Wine is not accessible','An unknown wine is indistinguishable from an inaccessible wine');
reset role;
insert into private.library_deferred_wines(wine_id,actor) values
 ('bbd30000-0000-4000-8000-000000000020','bbd30000-0000-4000-8000-000000000001');
set local request.jwt.claim.sub='bbd30000-0000-4000-8000-000000000001'; set local role authenticated;
select is(jsonb_array_length(public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000020')),0,
 'A deliberate deferred link cannot be bypassed by the older identity reader');
reset role;
delete from private.library_deferred_wines where wine_id='bbd30000-0000-4000-8000-000000000020';
create temp table first_identity as select dish_id from private.current_document_dish_items('bbd30000-0000-4000-8000-000000000010') where raw_key='roasted_celeriac';
do $$begin
 perform private.revoke_library_authorization(id,'Synthetic rights revised') from private.library_document_grants
 where household_id='bbd30000-0000-4000-8000-000000000010' and revoked_at is null;
 perform private.allow_library_document(pg_temp.dish_doc(),'bbd30000-0000-4000-8000-000000000010',array['identity','fact'],
 '{"root":"https://example.invalid/synthetic-dish/root","one":"https://example.invalid/synthetic-dish/one","two":"https://example.invalid/synthetic-dish/two"}'::jsonb,'Synthetic expanded permission');
end$$;
select is((select count(*) from private.current_document_dish_items('bbd30000-0000-4000-8000-000000000010')),3::bigint,'A newly authorized source appears without resubmitting the document');
select is((select dish_id from private.current_document_dish_items('bbd30000-0000-4000-8000-000000000010') where raw_key='roasted_celeriac'),
 (select dish_id from first_identity),'An independently retained item keeps its opaque identity when another source changes');
insert into private.dish_reference_mappings(source_kind,source_ref,profile_index,item_index,resolution)
 values('document',private.library_document_hash(pg_temp.dish_doc()),0,2,'ambiguous');
set local role authenticated;
select ok(not exists(select 1 from jsonb_array_elements(public.get_pairing_dish_references('bbd30000-0000-4000-8000-000000000010')) x
 where x->'source_names' @> '[{"language":"en","text":"steamed squash"}]'::jsonb),
 'An explicitly ambiguous source item does not become a selectable preparation');
select is((select count(*) from jsonb_array_elements(public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000020')) x
 where x->>'polarity'='unresolved' and x->'id'='null'::jsonb),1::bigint,
 'The authorized ambiguous item remains attributed context without an invented dish identity');
reset role;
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
do $$begin
 perform set_config('test.positive_dish',(select dish_id::text from first_identity),true);
 perform set_config('test.negative_dish',(select dish_id::text from private.current_document_dish_items('bbd30000-0000-4000-8000-000000000010') where raw_key='glazed_turnip'),true);
end$$;
set local role authenticated;
select is(public.get_dish_editorial_suggestions('bbd30000-0000-4000-8000-000000000010',current_setting('test.positive_dish')::uuid,
 array['bbd30000-0000-4000-8000-000000000040'::uuid],null,null,3)#>>'{suggestions,0,quantity}','1',
 'An unscored suggestion uses only free stock in the selected cellar');
select is(public.get_dish_editorial_suggestions('bbd30000-0000-4000-8000-000000000010',current_setting('test.positive_dish')::uuid,
 null,null,'bbd30000-0000-4000-8000-000000000020',3)#>>'{suggestions,0,quantity}','3',
 'A null cellar selection includes all active cellars');
select is(public.get_dish_editorial_suggestions('bbd30000-0000-4000-8000-000000000010',current_setting('test.positive_dish')::uuid,
 '{}'::uuid[],null,'bbd30000-0000-4000-8000-000000000020',3)->>'total_count','0',
 'An explicitly empty cellar selection never expands to all cellars');
select is(public.get_dish_editorial_suggestions('bbd30000-0000-4000-8000-000000000010',current_setting('test.positive_dish')::uuid,
 '{}'::uuid[],null,'bbd30000-0000-4000-8000-000000000020',3)->>'origin_reason','outside-selection',
 'The origin stays outside an explicitly empty selection');
select throws_ok($$select public.get_dish_editorial_suggestions('bbd30000-0000-4000-8000-000000000010',current_setting('test.positive_dish')::uuid,
 array['bbd30000-0000-4000-8000-000000000040'::uuid,'bbd30000-0000-4000-8000-000000000099'::uuid],null,null,3)$$,
 '22023','Choose valid pairing filters','A mixed valid and unknown cellar selection is rejected');
select throws_ok($$select public.get_dish_editorial_suggestions('bbd30000-0000-4000-8000-000000000010',current_setting('test.positive_dish')::uuid,
 array['bbd30000-0000-4000-8000-000000000042'::uuid],null,null,3)$$,
 '22023','Choose valid pairing filters','A foreign cellar selection is rejected');
select throws_ok($$select public.get_dish_editorial_suggestions('bbd30000-0000-4000-8000-000000000010',current_setting('test.positive_dish')::uuid,
 array['bbd30000-0000-4000-8000-000000000043'::uuid],null,'bbd30000-0000-4000-8000-000000000020',3)$$,
 '22023','Choose valid pairing filters','A retired cellar is rejected even when explaining an origin');
select is(public.get_dish_editorial_suggestions('bbd30000-0000-4000-8000-000000000010',current_setting('test.positive_dish')::uuid,
 array['bbd30000-0000-4000-8000-000000000040'::uuid],null,'bbd30000-0000-4000-8000-000000000020',3)->>'origin_elsewhere','2',
 'The optional origin reports separately available stock elsewhere');
select is(jsonb_array_length(public.get_dish_editorial_suggestions('bbd30000-0000-4000-8000-000000000010',current_setting('test.negative_dish')::uuid,
 array['bbd30000-0000-4000-8000-000000000040'::uuid],null,null,3)->'warnings'),1,
 'A fresh search retains a scoped negative relationship as a warning');
select is(public.get_dish_editorial_suggestions('bbd30000-0000-4000-8000-000000000010',current_setting('test.negative_dish')::uuid,
 array['bbd30000-0000-4000-8000-000000000040'::uuid],null,null,3)->>'total_count','0',
 'A warning is never offered as a positive unscored suggestion');
select is(jsonb_array_length(public.get_dish_editorial_suggestions('bbd30000-0000-4000-8000-000000000010',current_setting('test.negative_dish')::uuid,
 '{}'::uuid[],null,null,3)->'warnings'),0,
 'Warnings do not disclose wines outside the selected cellars');
select is(public.get_dish_editorial_suggestions('bbd30000-0000-4000-8000-000000000010',current_setting('test.negative_dish')::uuid,
 array['bbd30000-0000-4000-8000-000000000040'::uuid],null,'bbd30000-0000-4000-8000-000000000020',3)->>'origin_reason','discouraged',
 'A negative assertion remains a warning, not a positive suggestion');
reset role;
update public.holdings set held_quantity=1,revision=revision+1 where wine_id='bbd30000-0000-4000-8000-000000000020'
 and location_id='bbd30000-0000-4000-8000-000000000050';
set local role authenticated;
select is(public.get_dish_editorial_suggestions('bbd30000-0000-4000-8000-000000000010',current_setting('test.positive_dish')::uuid,
 array['bbd30000-0000-4000-8000-000000000040'::uuid],null,'bbd30000-0000-4000-8000-000000000020',3)->>'total_count','0',
 'A held last bottle is excluded before the unscored limit');
select lives_ok($$select public.get_dish_editorial_suggestions('bbd30000-0000-4000-8000-000000000010',
 current_setting('test.positive_dish')::uuid,array['bbd30000-0000-4000-8000-000000000040'::uuid],null,null,102)$$,
 'Showing more than one hundred does not invalidate the documentary comparison');
select is(public.get_dish_editorial_suggestions('bbd30000-0000-4000-8000-000000000010',current_setting('test.positive_dish')::uuid,
 array['bbd30000-0000-4000-8000-000000000040'::uuid],null,'bbd30000-0000-4000-8000-000000000020',3)->>'origin_reason','held',
 'The origin retains its specific held-bottle explanation');
reset role;
update public.holdings set held_quantity=0,revision=revision+1 where wine_id='bbd30000-0000-4000-8000-000000000020'
 and location_id='bbd30000-0000-4000-8000-000000000050';
set local role authenticated;
select is(public.get_dish_editorial_suggestions('bbd30000-0000-4000-8000-000000000010',current_setting('test.positive_dish')::uuid,
 array['bbd30000-0000-4000-8000-000000000040'::uuid],array['red'], 'bbd30000-0000-4000-8000-000000000020',3)->>'origin_reason','color-filter',
 'A user-selected color filter remains in force');
reset role;
-- Duplicate profile bodies and a sibling cuvee must not borrow a mapping from
-- an unverified profile or another product in the same document.
create function pg_temp.twinned_doc() returns jsonb language sql immutable as $$
 select jsonb_set(jsonb_set(pg_temp.dish_doc(),'{cuvees}',(pg_temp.dish_doc()->'cuvees')||
   jsonb_build_array((pg_temp.dish_doc()#>'{cuvees,0}')||'{"id":"sibling","name":"Synthetic Other Terrace"}'::jsonb)),
  '{pairing_profiles}',(pg_temp.dish_doc()->'pairing_profiles')||jsonb_build_array(
   (pg_temp.dish_doc()#>'{pairing_profiles,0}')||'{"source_ids":["two"]}'::jsonb,
   (pg_temp.dish_doc()#>'{pairing_profiles,0}')||'{"cuvee_id":"sibling"}'::jsonb))
$$;
grant execute on function pg_temp.twinned_doc() to authenticated;
set local request.jwt.claim.sub='bbd30000-0000-4000-8000-000000000002'; set local role authenticated;
select is(public.deposit_library_document('bbd30000-0000-4000-8000-000000000011','twinned.json',pg_temp.twinned_doc())->>'status',
 'private','The separate household deposits its own synthetic document');
reset role;
do $$begin perform private.allow_library_document(pg_temp.twinned_doc(),'bbd30000-0000-4000-8000-000000000011',array['identity','fact'],
 '{"root":"https://example.invalid/synthetic-dish/root","one":"https://example.invalid/synthetic-dish/one"}'::jsonb,'Synthetic separate permission'); end$$;
insert into private.dish_reference_identities(id,names) values
 ('bbd30000-0000-4000-8000-000000000030','{"en":"Synthetic verified dish"}');
insert into private.dish_reference_mappings(source_kind,source_ref,profile_index,item_index,dish_id)
 values('document',private.library_document_hash(pg_temp.twinned_doc()),1,0,'bbd30000-0000-4000-8000-000000000030'),
 ('document',private.library_document_hash(pg_temp.twinned_doc()),2,0,'bbd30000-0000-4000-8000-000000000030');
select ok(not exists(select 1 from private.current_document_dish_items('bbd30000-0000-4000-8000-000000000011')
 where profile_index=1),'An unverified top-level profile cannot lend an identity mapping');
select is((select count(distinct product_id) from private.current_document_dish_items('bbd30000-0000-4000-8000-000000000011')
 where raw_key='roasted_celeriac'),2::bigint,'Independently admitted sibling products remain separate');
select ok(not exists(select 1 from private.current_document_dish_items('bbd30000-0000-4000-8000-000000000011')
 where profile_index=0 and dish_id='bbd30000-0000-4000-8000-000000000030'),
 'A sibling product cannot lend its mapping to the first product');
create function pg_temp.hidden_trait_doc() returns jsonb language sql immutable as $$
 select jsonb_set(jsonb_set(pg_temp.dish_doc(),'{cuvees,0,color}','"other"'::jsonb),
  '{cuvees,0,traits}','{"color":"white"}'::jsonb,true)
$$;
grant execute on function pg_temp.hidden_trait_doc() to authenticated;
set local request.jwt.claim.sub='bbd30000-0000-4000-8000-000000000002'; set local role authenticated;
select is(public.deposit_library_document('bbd30000-0000-4000-8000-000000000011','hidden-trait.json',pg_temp.hidden_trait_doc())->>'status',
 'private','The separate household deposits a document with a protected trait');
reset role;
do $$begin perform private.allow_library_document(pg_temp.hidden_trait_doc(),'bbd30000-0000-4000-8000-000000000011',array['identity','fact'],
 '{"root":"https://example.invalid/synthetic-dish/root","one":"https://example.invalid/synthetic-dish/one"}'::jsonb,'Synthetic identity and fact permission'); end$$;
select ok((select count(*)>0 and bool_and(wine_color is null) from private.current_document_dish_items('bbd30000-0000-4000-8000-000000000011')
 where source_ref=private.library_document_hash(pg_temp.hidden_trait_doc())),
 'An ungranted private color never determines the scope of an admitted pairing');
do $$begin perform public.install_pairing_knowledge(); perform public.install_expanded_pairing_knowledge(); perform public.install_refined_pairing_knowledge(); end$$;
create temp table chosen_profile as select d.profile_id,d.dish_key from public.enrichment_dish_profiles d
 join public.enrichment_knowledge_versions k on k.id=d.knowledge_version_id and k.status='active'
 where exists(select 1 from public.enrichment_profile_evidence l join public.enrichment_evidence e on e.id=l.evidence_id
  where l.profile_id=d.profile_id and l.evidence_role='supports' and e.content_mode='pointer-only') order by d.dish_key limit 1;
update public.enrichment_source_policies set status='reviewed',effective_to=current_date,
 terms_checked_on=current_date,evidence_url='https://example.invalid/synthetic-dish-profile',display_right='allowed',
 normalized_storage_right='prohibited',raw_payload_storage_right='prohibited',offline_sync_right='allowed',retention_right='allowed',cross_household_reuse_right='allowed'
where id in (select e.source_policy_id from public.enrichment_profile_evidence l join public.enrichment_evidence e on e.id=l.evidence_id
 where l.profile_id=(select profile_id from chosen_profile) and l.evidence_role='supports');
-- The reviewed scoring profile is automatically bootstrapped using the same
-- stable identity that discovery returned before a reference import.
select set_config('test.profile_dish_id',(select i.id::text from private.dish_reference_identities i
 join chosen_profile p on p.dish_key=i.profile_key where i.status='active'),true);
update private.dish_reference_identities set names='{"en":"Synthetic verified reference"}' where id=current_setting('test.profile_dish_id')::uuid;
insert into private.dish_reference_mappings(source_kind,source_ref,profile_index,item_index,dish_id)
 values('document',private.library_document_hash(pg_temp.dish_doc()),0,0,current_setting('test.profile_dish_id')::uuid);

insert into private.dish_reference_aliases(dish_id,language,alias,verified,display_allowed,cross_household_reuse_allowed,reviewed_by,review_basis,rights_basis)
 values(current_setting('test.profile_dish_id')::uuid,'en','restricted synthetic alias',true,false,true,
 'bbd30000-0000-4000-8000-000000000001','Synthetic independently reviewed alias','Synthetic controlled rights record');
select isnt(private.dish_identity_for_item('document','synthetic',0,0,'restricted synthetic alias','en'),
 current_setting('test.profile_dish_id')::uuid,'A match-only alias cannot be used without display rights');
set local request.jwt.claim.sub='bbd30000-0000-4000-8000-000000000002'; set local role authenticated;
select ok(exists(select 1 from jsonb_array_elements(public.get_pairing_dish_references('bbd30000-0000-4000-8000-000000000011')) x
 where x->>'id'=current_setting('test.profile_dish_id')), 'An unrelated household retains the independently authorized dish profile');
select ok(not exists(select 1 from jsonb_array_elements(public.get_pairing_dish_references('bbd30000-0000-4000-8000-000000000011')) x
 where x->'aliases' @> '[{"language":"en","text":"restricted synthetic alias"}]'::jsonb),
 'A match-only alias is not exposed to another household');
reset role;
update private.dish_reference_aliases set display_allowed=true,cross_household_reuse_allowed=false
 where alias='restricted synthetic alias';
select isnt(private.dish_identity_for_item('document','synthetic',0,0,'restricted synthetic alias','en'),
 current_setting('test.profile_dish_id')::uuid,'A display-only alias cannot become a global matching rule');
set local role authenticated;
select ok(not exists(select 1 from jsonb_array_elements(public.get_pairing_dish_references('bbd30000-0000-4000-8000-000000000011')) x
 where x->'aliases' @> '[{"language":"en","text":"restricted synthetic alias"}]'::jsonb),
 'A display-only alias is not exposed as a searchable global alias');
reset role;
update private.dish_reference_aliases set cross_household_reuse_allowed=true,valid_until=clock_timestamp()+interval '3 seconds'
 where alias='restricted synthetic alias';
select is(private.dish_identity_for_item('document','synthetic',0,0,'restricted synthetic alias','en'),
 current_setting('test.profile_dish_id')::uuid,'An independently reviewed reusable alias applies before expiry');
select set_config('test.alias_before_expiry',private.library_generation('bbd30000-0000-4000-8000-000000000010'),true);
set local role authenticated;
select set_config('test.alias_session_before',public.library_session('bbd30000-0000-4000-8000-000000000011')::text,true);
select ok((current_setting('test.alias_session_before')::jsonb->>'source_deadline')::timestamptz<=clock_timestamp()+interval '3 seconds',
 'The client receives the next authorized alias deadline');
select ok(exists(select 1 from jsonb_array_elements(public.get_pairing_dish_references('bbd30000-0000-4000-8000-000000000011')) x
 where x->'aliases' @> '[{"language":"en","text":"restricted synthetic alias"}]'::jsonb),
 'A genuinely globally reusable alias is searchable before its deadline');
reset role;
select pg_sleep(3.2);
select isnt(private.library_generation('bbd30000-0000-4000-8000-000000000010'),current_setting('test.alias_before_expiry'),
 'Natural alias expiry changes the mounted session and saved recommendation generation without a write');
select isnt(private.dish_identity_for_item('document','synthetic',0,0,'restricted synthetic alias','en'),
 current_setting('test.profile_dish_id')::uuid,'An expired alias is not used for matching');
set local role authenticated;
select isnt(public.library_session('bbd30000-0000-4000-8000-000000000011',
 current_setting('test.alias_session_before')::jsonb->>'version')->>'version',current_setting('test.alias_session_before')::jsonb->>'version',
 'The public mounted session changes naturally when the alias expires');
select ok(not exists(select 1 from jsonb_array_elements(public.get_pairing_dish_references('bbd30000-0000-4000-8000-000000000011')) x
 where x->'aliases' @> '[{"language":"en","text":"restricted synthetic alias"}]'::jsonb),
 'An expired alias is not exposed to another household');
reset role;
select is((select dish_id from private.current_document_dish_items('bbd30000-0000-4000-8000-000000000010')
 where source_ref=private.library_document_hash(pg_temp.dish_doc()) and raw_key='roasted_celeriac'),
 current_setting('test.profile_dish_id')::uuid,'Alias expiry preserves an independent explicit item mapping');
delete from private.dish_reference_aliases where alias='restricted synthetic alias';
set local request.jwt.claim.sub='bbd30000-0000-4000-8000-000000000001';


insert into private.dish_reference_aliases(dish_id,language,alias,verified,display_allowed,cross_household_reuse_allowed,reviewed_by,review_basis,rights_basis)
 values(current_setting('test.profile_dish_id')::uuid,'en','roasted celeriac',true,true,true,
 'bbd30000-0000-4000-8000-000000000001','Synthetic independently reviewed alias','Synthetic global display and reuse rights');
do $$begin perform private.allow_library_document(pg_temp.twinned_grant_doc(),'bbd30000-0000-4000-8000-000000000010',array['identity','fact'],
 '{"root":"https://example.invalid/synthetic-dish/root","one":"https://example.invalid/synthetic-dish/one"}'::jsonb,'Synthetic parallel permission'); end$$;
select is((select dish_id from private.current_document_dish_items('bbd30000-0000-4000-8000-000000000010')
 where source_ref=private.library_document_hash(pg_temp.twinned_grant_doc()) and raw_key='roasted_celeriac'),
 current_setting('test.profile_dish_id')::uuid,
 'A previously verified contextual alias resolves a new authorized document without per-document intervention');

select isnt(private.dish_identity_for_item('document','synthetic',0,0,'roasted/celeriac','en'),
 current_setting('test.profile_dish_id')::uuid,
 'A slash is not inferred to mean the same thing as spacing or hyphenation');
select isnt(private.dish_identity_for_item('document','synthetic',0,0,'roasted celeriac','enigma'),
 current_setting('test.profile_dish_id')::uuid,
 'An unrecognized language tag cannot authorize an alias');
insert into private.dish_reference_aliases(dish_id,language,alias,verified,display_allowed,cross_household_reuse_allowed,reviewed_by,review_basis,rights_basis)
 values(current_setting('test.profile_dish_id')::uuid,'en','roots + leaves',true,true,true,
 'bbd30000-0000-4000-8000-000000000001','Synthetic independently reviewed punctuation','Synthetic global display and reuse rights');
select isnt(private.dish_identity_for_item('document','synthetic',0,0,'roots / leaves','en'),
 current_setting('test.profile_dish_id')::uuid,
 'Different meaningful punctuation cannot borrow a verified preparation');

insert into private.dish_reference_aliases(dish_id,language,alias,verified,display_allowed,cross_household_reuse_allowed,reviewed_by,review_basis,rights_basis)
 values('bbd30000-0000-4000-8000-000000000030','en','roasted-celeriac',true,true,true,
 'bbd30000-0000-4000-8000-000000000001','Synthetic competing reviewed alias','Synthetic global display and reuse rights');
select is((select dish_id from private.current_document_dish_items('bbd30000-0000-4000-8000-000000000010')
 where source_ref=private.library_document_hash(pg_temp.twinned_grant_doc()) and raw_key='roasted_celeriac'),null::uuid,
 'Competing verified identities leave the new source as unresolved context');
select is((select dish_id from private.current_document_dish_items('bbd30000-0000-4000-8000-000000000010')
 where source_ref=private.library_document_hash(pg_temp.dish_doc()) and raw_key='roasted_celeriac'),
 current_setting('test.profile_dish_id')::uuid,
 'An explicit item mapping survives an unrelated alias ambiguity');
delete from private.dish_reference_aliases where dish_id='bbd30000-0000-4000-8000-000000000030';
select private.revoke_library_authorization(id,'End synthetic parallel alias control') from private.library_document_grants
 where household_id='bbd30000-0000-4000-8000-000000000010' and digest=private.library_document_hash(pg_temp.twinned_grant_doc()) and revoked_at is null;

set local request.jwt.claim.sub='bbd30000-0000-4000-8000-000000000001'; set local role authenticated;
select is(public.get_dish_editorial_suggestions('bbd30000-0000-4000-8000-000000000010',
 current_setting('test.profile_dish_id')::uuid,array['bbd30000-0000-4000-8000-000000000040'::uuid],null,
 'bbd30000-0000-4000-8000-000000000020',3)->>'status','scored',
 'A documented preparation with an active scoring profile is identified without manufacturing a score');
select is(jsonb_array_length(public.get_dish_editorial_suggestions('bbd30000-0000-4000-8000-000000000010',
 current_setting('test.profile_dish_id')::uuid,array['bbd30000-0000-4000-8000-000000000040'::uuid],null,
 'bbd30000-0000-4000-8000-000000000020',3)->'suggestions'),1,
 'A linked wine with incomplete attributes remains a separate unscored association even when the dish has a scoring profile');

select is(public.get_dish_editorial_suggestions('bbd30000-0000-4000-8000-000000000010',
 current_setting('test.profile_dish_id')::uuid,array['bbd30000-0000-4000-8000-000000000040'::uuid],null,
 'bbd30000-0000-4000-8000-000000000020',3)->>'origin_reason','profile-incomplete',
 'A free linked wine with incomplete structure gets an explicit unassessed reason');
reset role;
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
select set_config('test.source_generation',private.pairing_response_generation('bbd30000-0000-4000-8000-000000000010','bbd30000-0000-4000-8000-000000000001'),true);
savepoint temporarily_remove_profile_source;
delete from private.pairing_profile_sources where projection_id in (select id from public.wine_enrichment_projections
 where wine_id='bbd30000-0000-4000-8000-000000000020' and projection_type='pairing' and context_key='wine-profile' and status='current');
select ok(not private.dish_wine_profile_complete((select w from public.wines w where w.id='bbd30000-0000-4000-8000-000000000020')),
 'A wine profile without its source lineage becomes inapplicable');
select isnt(private.pairing_response_generation('bbd30000-0000-4000-8000-000000000010','bbd30000-0000-4000-8000-000000000001'),
 current_setting('test.source_generation'),'A lost profile source changes the shared response generation');
rollback to savepoint temporarily_remove_profile_source;
select set_config('test.stock_generation',private.pairing_response_generation('bbd30000-0000-4000-8000-000000000010','bbd30000-0000-4000-8000-000000000001'),true);
select set_config('test.lineage_generation',private.pairing_evidence_generation('bbd30000-0000-4000-8000-000000000010','bbd30000-0000-4000-8000-000000000001'),true);
savepoint temporarily_change_stock;
update public.holdings set held_quantity=1 where wine_id='bbd30000-0000-4000-8000-000000000020' and location_id='bbd30000-0000-4000-8000-000000000050';
select isnt(private.pairing_response_generation('bbd30000-0000-4000-8000-000000000010','bbd30000-0000-4000-8000-000000000001'),
 current_setting('test.stock_generation'),'A reservation changes the shared response generation');
select is(private.pairing_evidence_generation('bbd30000-0000-4000-8000-000000000010','bbd30000-0000-4000-8000-000000000001'),
 current_setting('test.lineage_generation'),'A stock-only change does not invalidate persisted recipe lineage');
rollback to savepoint temporarily_change_stock;
select set_config('test.profile_key',(select dish_key from chosen_profile),true);
select set_config('test.shared_response_generation',private.pairing_response_generation('bbd30000-0000-4000-8000-000000000010','bbd30000-0000-4000-8000-000000000001'),true);
set local request.jwt.claim.sub='bbd30000-0000-4000-8000-000000000001'; set local role authenticated;
select is(public.get_dinner_pairing_with_origin('bbd30000-0000-4000-8000-000000000010',current_setting('test.profile_key'),null,null,null,
 array['bbd30000-0000-4000-8000-000000000040'::uuid],3,null)->>'advice_generation',
 current_setting('test.shared_response_generation'),'A fresh search obtains the same generation without inventing an origin');
select is(public.get_dish_editorial_suggestions('bbd30000-0000-4000-8000-000000000010',current_setting('test.profile_dish_id')::uuid,
 array['bbd30000-0000-4000-8000-000000000040'::uuid],null,null,3)->>'advice_generation',
 current_setting('test.shared_response_generation'),'The editorial and scored routes expose the same live input generation');
select set_config('test.dinner_positive',public.get_dinner_pairing_suggestions('bbd30000-0000-4000-8000-000000000010',current_setting('test.profile_key'),null,null,null,
 array['bbd30000-0000-4000-8000-000000000040'::uuid],3)::text,true);
select set_config('test.dinner_positive_score',(select recommendation->>'score' from public.wine_enrichment_projections
 where id=(current_setting('test.dinner_positive')::jsonb#>>'{suggestions,0,projection_id}')::uuid),true);
reset role;
savepoint feedback_recency;
insert into public.wine_enrichment_projection_feedback(projection_id,household_id,wine_id,reviewed_by,verdict,updated_at)
 values((current_setting('test.dinner_positive')::jsonb#>>'{suggestions,0,projection_id}')::uuid,
 'bbd30000-0000-4000-8000-000000000010','bbd30000-0000-4000-8000-000000000020',
 'bbd30000-0000-4000-8000-000000000001','useful','2024-01-01');
select set_config('test.feedback_generation',private.pairing_response_generation('bbd30000-0000-4000-8000-000000000010','bbd30000-0000-4000-8000-000000000001'),true);
update public.wine_enrichment_projection_feedback set updated_at='2024-02-01' where projection_id=(current_setting('test.dinner_positive')::jsonb#>>'{suggestions,0,projection_id}')::uuid;
select isnt(private.pairing_response_generation('bbd30000-0000-4000-8000-000000000010','bbd30000-0000-4000-8000-000000000001'),
 current_setting('test.feedback_generation'),'A feedback recency change invalidates both response routes');
rollback to savepoint feedback_recency;
savepoint changed_during_comparison;
create function pg_temp.simulate_stock_change_during_comparison() returns trigger language plpgsql as $$
begin
 if new.wine_id='bbd30000-0000-4000-8000-000000000020' and new.projection_type='pairing' and new.context_key like 'dish:%' then
  update public.holdings set held_quantity=1 where wine_id=new.wine_id and location_id='bbd30000-0000-4000-8000-000000000050';
 end if;
 return new;
end $$;
create trigger synthetic_comparison_stock_change after insert on public.wine_enrichment_projections
 for each row execute function pg_temp.simulate_stock_change_during_comparison();
set local role authenticated;
select throws_ok(format('select public.get_dinner_pairing_with_origin(%L::uuid,%L,null,null,%L,array[%L::uuid],3,null)',
 'bbd30000-0000-4000-8000-000000000010',current_setting('test.profile_key'),'rich','bbd30000-0000-4000-8000-000000000040'),
 '40001','Pairing inputs changed; retry the comparison','A stock change during ranking is rejected instead of publishing mixed inputs');
reset role;
select is((select held_quantity from public.holdings where wine_id='bbd30000-0000-4000-8000-000000000020'
 and location_id='bbd30000-0000-4000-8000-000000000050'),0,'A rejected comparison rolls back its synthetic stock change');
rollback to savepoint changed_during_comparison;
-- Replace only the linked documentary support with an independently reviewed
-- warning; the quantitative model inputs and stock do not change.
delete from private.dish_reference_mappings where source_kind='document' and source_ref=private.library_document_hash(pg_temp.dish_doc())
 and profile_index=0 and item_index=0;
delete from private.dish_reference_aliases where dish_id=current_setting('test.profile_dish_id')::uuid;
insert into private.dish_reference_mappings(source_kind,source_ref,profile_index,item_index,dish_id)
 values('document',private.library_document_hash(pg_temp.dish_doc()),0,1,current_setting('test.profile_dish_id')::uuid);
set local role authenticated;
select set_config('test.dinner_warning',public.get_dinner_pairing_suggestions('bbd30000-0000-4000-8000-000000000010',current_setting('test.profile_key'),null,null,null,
 array['bbd30000-0000-4000-8000-000000000040'::uuid],3)::text,true);
select is(current_setting('test.dinner_warning')::jsonb#>>'{suggestions,0,score_label}','Pairing discouraged',
 'An applicable explicit warning is not presented as an unconditional positive match');
select is(current_setting('test.dinner_warning')::jsonb#>>'{suggestions,0,wine_id}',current_setting('test.dinner_positive')::jsonb#>>'{suggestions,0,wine_id}',
 'Adding a documentary warning does not reorder the candidates');
select is((select recommendation->>'score' from public.wine_enrichment_projections
 where id=(current_setting('test.dinner_warning')::jsonb#>>'{suggestions,0,projection_id}')::uuid),current_setting('test.dinner_positive_score'),
 'Adding a documentary warning does not alter the quantitative score');
reset role;
-- Restore the independent positive item to form an explicit conflict.
insert into private.dish_reference_mappings(source_kind,source_ref,profile_index,item_index,dish_id)
 values('document',private.library_document_hash(pg_temp.dish_doc()),0,0,current_setting('test.profile_dish_id')::uuid);
insert into private.dish_reference_aliases(dish_id,language,alias,verified,display_allowed,cross_household_reuse_allowed,reviewed_by,review_basis,rights_basis)
 values(current_setting('test.profile_dish_id')::uuid,'en','roasted celeriac',true,true,true,
 'bbd30000-0000-4000-8000-000000000001','Synthetic independently reviewed alias','Synthetic global display and reuse rights');
set local role authenticated;
select ok(exists(select 1 from jsonb_array_elements(public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000020')) x
 where x->>'id'=current_setting('test.profile_dish_id') and x->>'profile_key' is not null),
 'An explicitly verified mapping can expose a currently authorized scoring profile');
select ok((public.get_dinner_pairing_suggestions('bbd30000-0000-4000-8000-000000000010',current_setting('test.profile_key'),null,null,null,
 array['bbd30000-0000-4000-8000-000000000040'::uuid],3)#>>'{suggestions,0,score_label}')='Conflicting pairing evidence',
 'The dinner result qualifies a conflicting documentary warning');
select set_config('test.legacy_result',public.get_pairing_suggestions('bbd30000-0000-4000-8000-000000000010',current_setting('test.profile_key'),null,null,null,3)::text,true);
select is(current_setting('test.legacy_result')::jsonb#>>'{suggestions,0,score_label}','Conflicting pairing evidence',
 'The legacy result also qualifies a conflicting documentary warning');
select is((select recommendation->>'score_label' from public.wine_enrichment_projections
 where id=(current_setting('test.legacy_result')::jsonb#>>'{suggestions,0,projection_id}')::uuid),
 'Conflicting pairing evidence','The directly readable saved legacy projection retains the qualified verdict');
select ok((select not (recommendation ? 'structured_pairing') from public.wine_enrichment_projections
 where id=(current_setting('test.legacy_result')::jsonb#>>'{suggestions,0,projection_id}')::uuid),
 'The saved legacy projection does not persist live source details');

reset role;
do $$begin perform private.allow_library_document(pg_temp.twinned_grant_doc(),'bbd30000-0000-4000-8000-000000000010',array['identity','fact'],
 '{"root":"https://example.invalid/synthetic-dish/root","one":"https://example.invalid/synthetic-dish/one"}'::jsonb,'Synthetic parallel permission'); end$$;
set local role authenticated;
select set_config('test.legacy_before_withdrawal',public.get_pairing_suggestions('bbd30000-0000-4000-8000-000000000010',current_setting('test.profile_key'),null,null,null,3)::text,true);
select ok(public.is_current_model_projection((current_setting('test.legacy_before_withdrawal')::jsonb#>>'{suggestions,0,projection_id}')::uuid),
 'The saved conflict verdict is current with both grants in effect');
reset role;
select private.revoke_library_authorization(id,'Withdraw only mapped synthetic document') from private.library_document_grants
 where household_id='bbd30000-0000-4000-8000-000000000010' and digest=private.library_document_hash(pg_temp.dish_doc()) and revoked_at is null;
set local role authenticated;
select ok(not public.is_current_model_projection((current_setting('test.legacy_before_withdrawal')::jsonb#>>'{suggestions,0,projection_id}')::uuid),
 'A withdrawn mapped source immediately invalidates saved advice despite an identical surviving claim');
reset role;
select private.revoke_library_authorization(id,'End synthetic parallel control') from private.library_document_grants
 where household_id='bbd30000-0000-4000-8000-000000000010' and digest=private.library_document_hash(pg_temp.twinned_grant_doc()) and revoked_at is null;
do $$begin perform private.allow_library_document(pg_temp.dish_doc(),'bbd30000-0000-4000-8000-000000000010',array['identity','fact'],
 '{"root":"https://example.invalid/synthetic-dish/root","one":"https://example.invalid/synthetic-dish/one","two":"https://example.invalid/synthetic-dish/two"}'::jsonb,'Restore synthetic permission'); end$$;
set local role authenticated;

reset role;
update public.enrichment_source_policies set status='retired' where id in (
 select e.source_policy_id from public.enrichment_profile_evidence l join public.enrichment_evidence e on e.id=l.evidence_id
 where l.profile_id=(select profile_id from chosen_profile) and l.evidence_role='supports');
set local role authenticated;
select ok(exists(select 1 from jsonb_array_elements(public.get_wine_dish_references('bbd30000-0000-4000-8000-000000000020')) x
 where x->>'id'=current_setting('test.profile_dish_id') and x->>'profile_key' is null),
 'Withdrawing scoring support retains the authorized editorial link without an unavailable scoring key');
reset role;
select * from finish();
rollback;
