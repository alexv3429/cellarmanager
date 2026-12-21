begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();

-- These files and the policy are fictitious, independent of production. The
-- policy's allow-list is deliberately not taken from a submitted document.
insert into auth.users(id,email) values
 ('cf210000-0000-4000-8100-000000000001','desk@example.test'),
 ('cf210000-0000-4000-8100-000000000002','guest@example.test'),
 ('cf210000-0000-4000-8100-000000000003','second@example.test');
insert into public.households(id,name) values
 ('cf210000-0000-4000-8100-000000000011','Deck'),('cf210000-0000-4000-8100-000000000012','Lookout');
insert into public.household_members(household_id,user_id,role) values
 ('cf210000-0000-4000-8100-000000000011','cf210000-0000-4000-8100-000000000001','owner'),
 ('cf210000-0000-4000-8100-000000000011','cf210000-0000-4000-8100-000000000002','member'),
 ('cf210000-0000-4000-8100-000000000012','cf210000-0000-4000-8100-000000000003','owner');

create function pg_temp.depot() returns uuid language sql immutable as $$select 'cf210000-0000-4000-8100-000000000011'::uuid$$;
create function pg_temp.remote() returns uuid language sql immutable as $$select 'cf210000-0000-4000-8100-000000000012'::uuid$$;
create function pg_temp.checklist() returns jsonb language sql immutable as $$
 select '{"atlas":"https://example.invalid/estate","writer":"https://example.invalid/press"}'::jsonb
$$;
create function pg_temp.folio() returns jsonb language sql immutable as $$
 select '{
   "format":"cellarmanager.producer_research","schema_version":"1.2.0","dataset_version":"2.3.1",
   "generated_on":"2025-03-04","language":"fr","status":"draft_for_curator_review",
   "scope":"producer_independent_of_any_household",
   "producer":{"id":"branch","name":"Clos Ferrandière","aliases":["Clos de la Ferrandière","Ferrandière"],"country":"France",
       "region":"Haute Chaume","source_ids":["atlas"],
       "name_history":[{"name":"Fief des Fourches","through_vintage":2015,"source_ids":["atlas"]}]},
   "cuvees":[{"id":"north","name":"Le Vent","appellation":"Côtes du Sureau","region":"Haute Chaume",
      "color":"other","grape":"Savagnin et Chenin","identity_status":"research_candidate_not_reviewed",
      "source_ids":["atlas"],"aliases":["Le Vent du nord"],"name_history":[],
      "classification_history":[{"classification":"Premier Cru","from_year":2017,"source_ids":["atlas"]}],
      "vintage_existence_policy":"never_infer_from_vintage_effect_or_name_history",
      "traits":{"color":"orange","sweetness":"sweet","sparkling":true,"fortification":"muted"}}],
   "vintage_effects":[],"editions":[
      {"cuvee_id":"north","status":"produced","vintage":2015,"source_ids":["atlas"]},
      {"cuvee_id":"north","status":"produced","vintage":2016,"source_ids":["atlas"],"traits":{"color":"red"}},
      {"cuvee_id":"north","status":"produced","vintage":2016,"source_ids":["atlas"],"traits":{"color":"white","sweetness":"liquoreux"}},
      {"cuvee_id":"north","status":"not_produced","vintage":2017,"source_ids":["atlas"]},
      {"cuvee_id":"north","status":"unknown","source_ids":["atlas"]},
      {"cuvee_id":"north","status":"non_vintage","source_ids":["atlas"],"traits":{"sparkling":false}}],
   "exact_release_calibrations":[],"external_drinking_observations":[
      {"cuvee_id":"north","vintage":2018,"format_ml":500,"source_id":"writer","source_url":"https://example.invalid/press",
       "original_claim_type":"explicit_optimum","best_start_year":2026,"best_end_year":2031},
      {"cuvee_id":"north","vintage":2018,"format_ml":1500,"source_id":"writer","source_url":"https://example.invalid/press",
       "original_claim_type":"generic_interval","start_year":2030}],
   "pairing_profiles":[{
      "cuvee_id":"north","scope":"cuvee","status":"proposed","source_ids":["atlas"],
      "hypothesis_basis":"structural_inference_not_directly_tasted","confidence":"low",
      "service":{"temperature_c":[10,12]},"cautions":[],"pairings":[
       {"dish_key":"fennel","strength":"medium","rationale":"Anis","source_ids":["atlas"],
        "evidence_basis":"structural_inference_not_directly_tasted"},
       {"dish_key":"pear","strength":"possible","rationale":"Fruit","source_ids":["writer"],
        "evidence_basis":"documented_pairing_source_pending_review"}]}],
   "sources":[
      {"id":"atlas","title":"Catalogue","url":"https://example.invalid/estate","type":"producer","checked_on":"2025-03-03",
       "reuse":{"status":"rights_not_reviewed","store_raw_content":false,"pointer_candidate_only":true,
                "normalized_claim_publication":"requires_curator_and_rights_review"}},
      {"id":"writer","title":"Cahier","url":"https://example.invalid/press","type":"editorial","checked_on":"2025-03-02",
       "reuse":{"status":"rights_not_reviewed","store_raw_content":false,"pointer_candidate_only":true,
                "normalized_claim_publication":"requires_curator_and_rights_review"}}],
   "import_policy":{"canonical_source_of_truth":"cellarmanager_postgresql","review_required":true,
       "no_direct_household_inventory_write":true,"no_direct_production_publication":true,
       "release_existence":"never_generate_releases_by_cartesian_product_of_cuvees_and_vintages",
       "unknown_dates":"omit_dates_entirely_rather_than_synthesize_when_uncorroborated"}
 }'::jsonb
$$;
create function pg_temp.broken() returns jsonb language sql immutable as $$
  select jsonb_set(pg_temp.folio(),'{cuvees,0,source_ids}','["absent"]')
$$;
create function pg_temp.revision() returns jsonb language sql immutable as $$
  select jsonb_set(jsonb_set(jsonb_set(pg_temp.folio()#-'{cuvees,0,grape}',
   '{external_drinking_observations,0,best_start_year}','2029'),
   '{cuvees,0,site_description}','"Un coteau de schistes."'),'{dataset_version}','"2.3.2"')
$$;
grant execute on function pg_temp.folio(),pg_temp.broken(),pg_temp.revision(),pg_temp.remote(),pg_temp.depot() to authenticated;
select is(private.library_document_error(pg_temp.folio()),null,'Current edition schema is accepted');
select is(private.library_document_error(pg_temp.broken()),'missing_source','Reject missing source without inferring one');
select is(private.library_document_error(jsonb_set(pg_temp.folio(),'{external_drinking_observations,0,source_url}',
  '"https://example.invalid/other"')),'inconsistent_source','URL must match the cited reference');
select is(private.library_document_error(jsonb_set(pg_temp.folio(),'{cuvees,0,classification_history,0,to_year}','2014')),
  'invalid_dates','Periods are checked, including the classification');
select is(private.library_document_error(jsonb_set(pg_temp.folio(),'{producer,name_history,0,from_vintage}','2019')),
  'invalid_dates','A producer cannot have a reversed period');
select is(private.library_document_error(jsonb_set(pg_temp.folio(),'{external_drinking_observations,0,best_end_year}','2023')),
  'invalid_dates','An optimum cannot end before it begins');
select is(private.library_document_error(jsonb_set(pg_temp.folio(),'{cuvees,0,note}','"private"')),
  'invalid_document','Unexpected nested fields cannot reach the archive');
select is(private.library_document_error(jsonb_set(pg_temp.folio(),'{cuvees,0,traits,sweetness}','"stylish"')),
  'invalid_document','A fabricated axis value is not admitted');
select is(private.library_document_error(jsonb_set(pg_temp.folio(),'{sources,1,id}','"atlas"')),
  'invalid_document','Reject reused local source keys');
select is(private.library_document_error(jsonb_set(pg_temp.folio(),'{producer,source_ids}','["atlas","atlas"]')),
  'invalid_document','Repeated pointers do not make a stronger claim');
select is(private.library_document_error(jsonb_set(pg_temp.folio(),'{editions,3,vintage}','2016')),
  'invalid_document','The same file cannot assert both production and non-production for one year');
select is(private.library_document_error(jsonb_set(pg_temp.folio(),'{editions,3,vintage}','2018')),
  'invalid_document','A non-production in the same file also precludes an exact-size external observation');
select ok(not has_table_privilege('authenticated','private.library_documents','select')
  and not has_table_privilege('powersync_role','private.library_claims','select')
  and not has_function_privilege('authenticated','private.allow_library_document(jsonb,uuid,text[],jsonb,text)','execute')
  and not has_function_privilege('authenticated','private.withdraw_library_claim(uuid,text)','execute')
  and not has_function_privilege('anon','public.deposit_library_document(uuid,text,jsonb)','execute'),
  'Depositing never grants access to drafts, permission changes or withdrawals');

set local role authenticated;
set local request.jwt.claim.sub='cf210000-0000-4000-8100-000000000002';
select throws_ok($$ select public.library_deposit_receipts(pg_temp.remote()) $$,'42501',null,'No other household receipts');
select throws_ok($$ select public.deposit_library_document(pg_temp.remote(),'x',pg_temp.folio()) $$,'42501',null,'No writes to another household');
select is(public.deposit_library_document(pg_temp.depot(),'bad.json',null)->>'status','invalid','Unreadable file isolated');
select is(public.deposit_library_document(pg_temp.depot(),'stock.json','{"quantity":1,"price":90}') ->> 'status',
  'invalid','Inventory sent to the library is isolated');
select is(public.deposit_library_document(pg_temp.depot(),'pretend.json',pg_temp.folio()||'{"publish":true}') ->> 'status',
  'invalid','Self-authorization is rejected');
select is(public.deposit_library_document(pg_temp.depot(),'folio.json',pg_temp.broken())#>>'{issue,subject}',
  'Le Vent','A missing source names the affected product');
select is(public.deposit_library_document(pg_temp.depot(),'renamed.json',pg_temp.broken())#>>'{issue,open}',
  'true','An invalid replay keeps the same issue');
select is(public.set_library_deposit_aside(pg_temp.depot(),
    (select (r->>'id')::uuid from jsonb_array_elements(public.library_deposit_receipts(pg_temp.depot())) r
      where r#>>'{issue,code}'='missing_source'),true)#>>'{issue,open}','false','Set aside suppresses the reminder');
select is(public.set_library_deposit_aside(pg_temp.depot(),
    (select (r->>'id')::uuid from jsonb_array_elements(public.library_deposit_receipts(pg_temp.depot())) r
      where r#>>'{issue,code}'='missing_source'),false)#>>'{issue,open}','true','Set aside is reversible');
select is(public.deposit_library_document(pg_temp.depot(),'updated.json',pg_temp.folio())->>'status',
  'private','A valid correction closes the issue even without publication rights');
select is(public.deposit_library_document(pg_temp.depot(),'old.json',pg_temp.broken())#>>'{issue,open}',
  'false','Replaying the old file does not resurrect an issue');
select is(jsonb_array_length(public.library_deposit_receipts(pg_temp.depot())),5,'One durable receipt per content');
set local request.jwt.claim.sub='cf210000-0000-4000-8100-000000000001';
select is(public.library_deposit_receipts(pg_temp.depot()),'[]'::jsonb,'Another member cannot inspect the drafts');
reset role;

select is((select count(*)::int from private.library_admitted_claims(pg_temp.depot())),0,'No grant, no reader projection');
select is((select count(*)::int from private.library_documents where document=pg_temp.folio()),1,'Valid private revision archived once');
select throws_ok($$select private.allow_library_document(pg_temp.folio(),pg_temp.depot(),array['identity'],
  '{"atlas":"https://example.invalid/forged"}','Simulated external attestation')$$,'22023',null,
  'An independent check of a different pointer is not sufficient');
do $$begin
  perform private.allow_library_document(pg_temp.folio(),pg_temp.depot(),array['identity'],pg_temp.checklist(),'Simulated identity authorization');
end$$;
select is((select count(*)::int from private.library_admitted_claims(pg_temp.depot()) where kind='product'),1,
  'Identity-only admission projects one product from the archived file');
select ok(not exists(select 1 from private.library_admitted_claims(pg_temp.depot()) where kind in ('window','fact','traits')),
  'Identity-only authorization excludes unrelated evidence');
select ok(not exists(select 1 from public.wine_reference_producers where canonical_name='Clos Ferrandière'),
  'Restricted names do not appear in unrestricted graph readers');
select is(private.library_identity('producer',jsonb_set(pg_temp.folio()->'producer','{name}','"Clos de la Ferrandière"')),
  (select producer_id from private.library_admitted_claims(pg_temp.depot()) where kind='producer'),
  'A complete alternate name can recover a producer in the same context');
select isnt(private.library_identity('producer',(pg_temp.folio()->'producer')||
  '{"name":"Maison Ferrandière","aliases":["Ferrandière"]}'::jsonb),
  (select producer_id from private.library_admitted_claims(pg_temp.depot()) where kind='producer'),
  'A surname alias common to two producers in the same region cannot merge them');
select is((select count(*)::int from private.library_admitted_claims(pg_temp.remote())),0,
  'There is no implicit cross-household publication');

do $$
begin
  perform private.allow_library_document(pg_temp.folio(),pg_temp.depot(),
    array['window','identity','traits','fact'],pg_temp.checklist(),'Simulated full source authorization');
  perform private.allow_library_document(pg_temp.folio(),pg_temp.remote(),
    array['identity','window','fact'],pg_temp.checklist()-'writer','Synthetic permission limited to the catalogue');
end $$;
select is((select product_id from private.library_admitted_claims(pg_temp.depot()) where kind='product'),
          (select product_id from private.library_admitted_claims(pg_temp.remote()) where kind='product'),
          'One canonical product for both explicitly authorized recipients');
select is((select count(*)::int from private.library_admitted_claims(pg_temp.remote()) where kind='window'),0,
  'An independently unchecked source never contributes a window');
select ok((select jsonb_array_length(payload->'pairings')=1 and payload#>>'{pairings,0,dish_key}'='fennel'
   and payload#>'{service,temperature_c}'='[10,12]'::jsonb and jsonb_array_length(sources)=1
   from private.library_admitted_claims(pg_temp.remote()) where payload->>'kind'='pairing'),
  'An unauthorized dish is omitted while the independently authorized dish and service remain');
select ok((select jsonb_array_length(payload->'pairings')=2 and jsonb_array_length(sources)=2
   from private.library_admitted_claims(pg_temp.depot()) where payload->>'kind'='pairing'),
  'The fully authorized recipient gets both dishes and both sources');
select is((select count(*)::int from private.library_admitted_claims(pg_temp.depot())
    where kind='edition' and vintage=2015 and format_ml is null and release_id is not null),1,
  'A sourced edition exists without any window or assumed size');
select is((select count(distinct payload->>'color')::int from private.library_admitted_claims(pg_temp.depot())
    where kind='edition' and vintage=2016),2,'Two distinct colours for one vintage');
select is((select count(*)::int from private.library_admitted_claims(pg_temp.depot())
    where kind='edition' and release_id is null and payload->>'status' in ('non_vintage','unknown','not_produced')),3,
  'NV, unknown and non-production stay distinct and never create dated releases');
select ok(not exists(select 1 from private.library_admitted_claims(pg_temp.depot())
  where kind='edition' and vintage=2014),'A producer history is never mistaken for a release');
select is((select payload from private.library_admitted_claims(pg_temp.depot())
    where kind='traits' and vintage is null),
    '{"color":"orange","sweetness":"sweet","sparkling":true,"fortification":"muted"}'::jsonb,
    'Independent axes combine without turning generic sweet into liquoreux');
select is((select sources#>>'{0,url}' from private.library_admitted_claims(pg_temp.depot()) where kind='traits'
  and payload->>'sweetness'='liquoreux'),'https://example.invalid/estate','Specific sweetness has its own source');
select ok(not exists(select 1 from private.library_admitted_claims(pg_temp.depot())
  where kind='window' and format_ml=500 and payload ? 'first_trial_year'),'Two optimum dates do not fix the first trial');
select is((select payload->>'start_year' from private.library_admitted_claims(pg_temp.depot())
  where kind='window' and format_ml=1500 and not payload ?| array['best_start_year','best_end_year','end_year']),
  '2030','Open generic interval preserved without manufacturing an optimum');

set local role authenticated;
set local request.jwt.claim.sub='cf210000-0000-4000-8100-000000000002';
select is(public.deposit_library_document(pg_temp.depot(),'revised.json',pg_temp.revision())->>'status',
  'private','New revision needs its own independent authorization');
reset role;
do $$
begin
  perform private.allow_library_document(pg_temp.revision(),pg_temp.depot(),
    array['window','identity','traits','fact'],pg_temp.checklist(),'Second independent opinion');
end $$;
select is((select count(*)::int from private.library_admitted_claims(pg_temp.depot()) where kind='product'),1,
  'Same target is not duplicated by another file');
select is((select count(*)::int from private.library_admitted_claims(pg_temp.depot())
  where kind='fact' and payload->>'kind' in ('grape','site_description')),2,
  'Added facts and previously omitted facts both survive');
select is((select count(*)::int from private.library_admitted_claims(pg_temp.depot())
  where kind='window' and format_ml=500),2,'Both competing optima remain independently attributable');
select is((select count(*)::int from private.library_admitted_claims(pg_temp.depot())
  where kind='window' and format_ml=1500),1,'A repeated generic claim has one active version');
set local role authenticated;
select is(public.deposit_library_document(pg_temp.depot(),'retry.json',pg_temp.revision())#>>'{conflicts,0,format_ml}',
  '500','The receipt isolates the disagreement to one size');
select is(jsonb_array_length(public.deposit_library_document(pg_temp.depot(),'retry.json',pg_temp.revision())
  #>'{conflicts,0,opinions}'),2,'Both sourced opinions are disclosed without creating a member task');
reset role;

do $$
declare chosen uuid;
begin
  select claim_id into strict chosen from private.library_admitted_claims(pg_temp.depot()) where kind='window'
    and format_ml=500 and payload->>'best_start_year'='2029';
  perform private.withdraw_library_claim(chosen,'Erratum checked against the source in the isolated test');
  perform private.withdraw_library_claim(chosen,'Replayed request');
end $$;
set local role authenticated;
select is(public.deposit_library_document(pg_temp.depot(),'retry.json',pg_temp.revision())->'conflicts','[]'::jsonb,
  'Replaying a corrected file cannot revive a withdrawn opinion');
reset role;
select is((select payload->>'best_start_year' from private.library_admitted_claims(pg_temp.depot())
  where kind='window' and format_ml=500),'2026','The remaining opinion is applicable again');
select is((select count(*)::int from private.library_claims where reason like 'Erratum checked%'),1,
  'Idempotent withdrawal kept the first reason');
do $$begin
  perform private.revoke_library_authorization(id,'Rights ended') from private.library_document_grants
    where household_id=pg_temp.remote();
end $$;
select is((select count(*)::int from private.library_admitted_claims(pg_temp.remote())),0,
  'Revocation removes claims from that recipient immediately');
select is((select count(*)::int from private.library_admitted_claims(pg_temp.depot())
  where kind='window' and format_ml=1500),1,'Revoking a different recipient does not affect the magnum');
select ok(not exists(select 1 from public.wines where household_id=pg_temp.depot())
  and not exists(select 1 from public.inventory_operations where household_id=pg_temp.depot()),
  'No import, re-projection, correction or withdrawal creates a bottle or an operation');
delete from public.household_members where household_id=pg_temp.depot() and user_id=auth.uid();
set local role authenticated;
select throws_ok($$ select public.library_deposit_receipts(pg_temp.depot()) $$,'42501',null,
  'Removal from the household also blocks access to old receipts');
set local request.jwt.claim.sub='cf210000-0000-4000-8100-000000000001';
select is(public.deposit_library_document(pg_temp.depot(),'prior.json',pg_temp.folio())->>'status',
  'shared','The second member deposits an independent copy of the earlier valid revision');
select is(public.deposit_library_document(pg_temp.depot(),'broken.json',pg_temp.broken())#>>'{issue,open}',
  'true','An incoming error with the same version and date as the previous file requires clarification');
select is(public.deposit_library_document(pg_temp.depot(),'previous.json',pg_temp.folio())->>'status',
  'shared','The previous valid receipt is still readable');
select is(public.deposit_library_document(pg_temp.depot(),'old.json',pg_temp.folio()||'{"dataset_version":"2.2.9"}')->>'status',
  'private','An older version is also archived');
select is(public.deposit_library_document(pg_temp.depot(),'other.json',jsonb_set(pg_temp.revision(),
  '{sources,0,url}','"https://example.invalid/unrelated"'))->>'status','private','Independent source with identical names');
select is(public.deposit_library_document(pg_temp.depot(),'broken.json',pg_temp.broken())#>>'{issue,open}',
  'true','Neither a replay, an older document nor a homonym with unrelated provenance resolves this issue');
select is(public.deposit_library_document(pg_temp.depot(),'update.json',pg_temp.revision())->>'status',
  'shared','A verified later revision covers the same subject');
select is(public.deposit_library_document(pg_temp.depot(),'broken.json',pg_temp.broken())#>>'{issue,open}',
  'false','The later revision resolved the active reminder');
select is(public.deposit_library_document(pg_temp.depot(),'late.json',
   pg_temp.broken()||'{"dataset_version":"2.3.0"}')#>>'{issue,open}','false',
  'The correction can arrive before an obsolete, previously unseen revision');
select is(public.deposit_library_document(pg_temp.depot(),'edition.json',
  jsonb_set(pg_temp.folio()||'{"dataset_version":"2.4.0"}','{editions,0,source_ids}','["absent"]'))#>>'{issue,subject}',
  'Le Vent','An edition error names its product, not the producer');
select is(public.deposit_library_document(pg_temp.depot(),'partial.json',
  (pg_temp.folio()#-'{editions,0}')||'{"dataset_version":"2.4.1"}')->>'status',
  'private','A subsequent update can omit the edition');
select is(public.deposit_library_document(pg_temp.depot(),'edition.json',
  jsonb_set(pg_temp.folio()||'{"dataset_version":"2.4.0"}','{editions,0,source_ids}','["absent"]'))#>>'{issue,open}',
  'true','Retaining the product while omitting the affected edition is not a correction');
select is(public.deposit_library_document(pg_temp.depot(),'final.json',
  pg_temp.folio()||'{"dataset_version":"2.4.2"}')->>'status','private','Corrected edition without sharing rights');
select is((select count(*)::int from jsonb_array_elements(public.library_deposit_receipts(pg_temp.depot())) r
  where r#>>'{issue,open}'='true'),0,'All and only corrected subjects are closed');
reset role;

-- A correction may itself be unreadable. The exact receipt travels with
-- that gesture. The browser sends no file content for an unreadable upload.
create function pg_temp.attempt(n int,d jsonb,previous uuid default null,filename text default 'same.json')
returns jsonb language sql as $$
  select public.submit_library_attempt(pg_temp.remote(),filename,d,
    ('cf210000-0000-4000-8101-'||lpad(n::text,12,'0'))::uuid,previous)
$$;
create function pg_temp.reminders() returns int language sql stable as $$
  select count(*)::int from jsonb_array_elements(public.library_deposit_receipts(pg_temp.remote())) r
    where r#>>'{issue,open}'='true'
$$;
select ok(not has_function_privilege('anon','public.submit_library_attempt(uuid,text,jsonb,uuid,uuid)','execute'),
  'Anonymous sessions cannot submit an attempt');
set local role authenticated;
set local request.jwt.claim.sub='cf210000-0000-4000-8100-000000000003';
create temporary table attempts(n int primary key,id uuid,receipt jsonb);
insert into attempts select 1,(r->>'id')::uuid,r from pg_temp.attempt(1,pg_temp.broken()) r;
select is(pg_temp.reminders(),1,'One source issue in the household without sharing rights');
insert into attempts select 2,(r->>'id')::uuid,r from pg_temp.attempt(2,null,(select id from attempts where n=1)) r;
select is(pg_temp.reminders(),1,'A truncated correction updates one reminder');
select ok((select receipt#>>'{issue,subject}'='Le Vent' and receipt#>>'{issue,code}'='invalid_document'
  and (receipt->>'correction_of')::uuid=(select id from attempts where n=1) from attempts where n=2),
  'The replacement keeps its target and explains the latest error');
select is((select r#>>'{issue,replaced}' from jsonb_array_elements(public.library_deposit_receipts(pg_temp.remote())) r
  where r->>'id'=(select id::text from attempts where n=1)),'true','The original receipt is superseded, not yet resolved');
select is(pg_temp.attempt(2,null,(select id from attempts where n=1),'retry.json')->>'id',
  (select id::text from attempts where n=2),'Losing a response does not produce a duplicate unreadable receipt');
select is(pg_temp.attempt(3,pg_temp.folio(),(select id from attempts where n=2),'fixed.json')->>'status',
  'private','Corrected content is archived without any publication permission');
select is(pg_temp.reminders(),0,'The initial and replacement receipts close together');
select is(jsonb_array_length(public.library_deposit_receipts(pg_temp.remote())),3,'All three receipts stay accessible');
select is(pg_temp.attempt(4,null,(select id from attempts where n=1))#>>'{issue,open}',
  'false','An out-of-order unreadable retry cannot reopen a resolved issue');
insert into attempts select 5,(r->>'id')::uuid,r from pg_temp.attempt(5,null) r;
insert into attempts select 6,(r->>'id')::uuid,r from pg_temp.attempt(6,null) r;
select is(pg_temp.reminders(),2,'Unrelated unreadable attempts with identical filenames stay separate');
select is(pg_temp.attempt(7,pg_temp.folio(),(select id from attempts where n=5),'renamed.json')->>'status',
  'private','Explicitly correct an initially unreadable file even when the valid content is already known');
select is(pg_temp.reminders(),1,'Only the chosen receipt was resolved');
select is(pg_temp.attempt(8,pg_temp.revision())->>'status','private','Identical filenames never establish identity');
select is(pg_temp.reminders(),1,'A general upload cannot clear an unidentified receipt');
select is(pg_temp.attempt(9,pg_temp.broken()||'{"dataset_version":"2.5.0"}',(select id from attempts where n=6))
  #>>'{issue,subject}','Le Vent','An unreadable receipt can acquire a documented subject in the next attempt');
select is(pg_temp.reminders(),1,'The newly identified problem remains a single actionable point');
select is(pg_temp.attempt(10,null,(select id from attempts where n=6),'still-broken.json')#>>'{issue,open}',
  'true','A further failed retry stays on the same target');
select is(public.deposit_library_document(pg_temp.remote(),'general.json',pg_temp.folio()||'{"dataset_version":"2.5.1"}')
  ->>'status','private','A matching general upload still uses the original three-argument RPC');
select is(pg_temp.reminders(),0,'General matching closes the complete chain automatically');
reset role;
insert into public.household_members(household_id,user_id,role)
  values(pg_temp.remote(),'cf210000-0000-4000-8100-000000000001','member');
set local role authenticated;
set local request.jwt.claim.sub='cf210000-0000-4000-8100-000000000001';
select throws_ok($$ select pg_temp.attempt(11,null,(select id from attempts where n=1)) $$,
  '42501',null,'Another member cannot target the depositor’s receipt');
select is(public.library_deposit_receipts(pg_temp.remote()),'[]'::jsonb,'No private receipt leaked to the member');
reset role;
select ok(not exists(select 1 from private.library_admitted_claims(pg_temp.remote()))
  and not exists(select 1 from public.inventory_operations where household_id=pg_temp.remote()),
  'No admission or inventory gesture follows a private correction');
select * from finish();
rollback;
