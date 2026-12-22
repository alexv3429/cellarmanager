begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
create function pg_temp.r(i int) returns uuid language sql immutable as $$
  select ('cd710000-ab31-4000-8100-'||lpad(i::text,12,'0'))::uuid
$$;
insert into auth.users(id,email) values
 (pg_temp.r(1),'manager@example.test'),(pg_temp.r(2),'member@example.test'),
 (pg_temp.r(3),'neighbour@example.test');
insert into public.households(id,name) values (pg_temp.r(10),'Test'),(pg_temp.r(11),'Adjacent');
insert into public.household_members(household_id,user_id,role) values
 (pg_temp.r(10),pg_temp.r(1),'owner'),(pg_temp.r(10),pg_temp.r(2),'member'),
 (pg_temp.r(11),pg_temp.r(3),'owner');
set local request.jwt.claim.sub='cd710000-ab31-4000-8100-000000000001';
set local search_path=public,extensions,pg_catalog;

create or replace function private.library_advice_day() returns date
language sql stable set search_path='' as $$ select date '2028-09-10' $$;
insert into public.cellars(id,household_id,name) values (pg_temp.r(20),pg_temp.r(10),'Maison');
insert into public.locations(id,household_id,cellar_id,code) values (pg_temp.r(21),pg_temp.r(10),pg_temp.r(20),'A2');
insert into public.wines(id,household_id,producer,cuvee,vintage,color,format_ml) values
 (pg_temp.r(22),pg_temp.r(10),'Clos du Fenouil','Clair du large',2021,'white',750);
insert into public.holdings(id,household_id,wine_id,location_id,quantity,revision)
 values (pg_temp.r(23),pg_temp.r(10),pg_temp.r(22),pg_temp.r(21),2,1);

select ok(not exists(select from pg_roles r cross join pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where r.rolname in ('authenticated','anon','service_role','powersync_role') and n.nspname='private'
  and p.proname in ('register_library_editor_rule','on_library_editor_deposit','revoke_library_editor_rule',
    'apply_library_editor_rule') and has_function_privilege(r.oid,p.oid,'execute'))
  and not has_table_privilege('authenticated','private.library_editor_rules','select'),
  'Depositors, synchronization and service clients cannot see, register, run or withdraw rules');

-- A decision here contains no sheet, file name, vintage, local key or content hash.
create function pg_temp.accredit(review text[],since timestamptz default statement_timestamp()) returns uuid
language sql as $$
  select private.register_library_editor_rule(pg_temp.r(10),pg_temp.r(1),
    '[{"schema":"1.2.0","kind":"producer","name":"Clos du Fenouil","country":"France",
       "region":"Presqu’île des Pins","title":"Registre du Clos du Fenouil","type":"producer",
       "url":"https://example.invalid/registre-fenouil"}]'::jsonb,
    array['identity','traits','fact','window'],review,
    'Isolated delegated issuer 17','Isolated editorial clearance 32',clock_timestamp()+interval '10 days',since)
$$;
create function pg_temp.revoke_rule() returns void language sql as $$
  select private.revoke_library_editor_rule(id,'Synthetic withdrawal')
  from private.library_editor_rules where revoked_at is null
$$;
select throws_ok($$select pg_temp.accredit(array['identity'])$$,'22023',null,
  'No automatic use when the identity requires per-item review');
select lives_ok($$select pg_temp.accredit(array['fact'])$$,'One scoped rule before any files exist');
select is((select count(*) from private.library_document_grants where household_id=pg_temp.r(10)),0::bigint,'No prior content decision for this household');

create function pg_temp.sheet(n int) returns jsonb language sql immutable as $$
  select '{"format":"cellarmanager.producer_research","schema_version":"1.2.0","dataset_version":"1.0.0","generated_on":"2024-06-11","language":"fr",
    "status":"draft_for_curator_review",
    "scope":"producer_independent_of_any_household",
    "producer":{"id":"fenouil","name":"Clos du Fenouil","country":"France","region":"Presqu’île des Pins","aliases":[],
    "source_ids":["edition"]},
    "cuvees":[{"id":"clair","name":"Clair du large","aliases":[],"appellation":"Baie de Lavande","region":"Presqu’île des Pins","color":"white",
    "identity_status":"research_candidate_not_reviewed",
    "name_history":[],
    "source_ids":["edition"],
    "vintage_existence_policy":"never_infer_from_vintage_effect_or_name_history"}],
    "editions":[{"cuvee_id":"clair",
    "status":"produced",
    "vintage":2021,"format_ml":750,
    "source_ids":["edition"],
    "traits":{"color":"white","sparkling":false,"sweetness":"dry","fortification":"none"}}],
    "vintage_effects":[],"exact_release_calibrations":[],
    "sources":[{"id":"edition","title":"Registre du Clos du Fenouil","url":"https://example.invalid/registre-fenouil",
    "type":"producer",
    "checked_on":"2024-06-10",
    "reuse":{"status":"rights_not_reviewed","store_raw_content":false,
    "normalized_claim_publication":"requires_curator_and_rights_review","pointer_candidate_only":true}}],
    "import_policy":{"canonical_source_of_truth":"cellarmanager_postgresql","review_required":true,
    "no_direct_household_inventory_write":true,"no_direct_production_publication":true,
    "release_existence":"never_generate_releases_by_cartesian_product_of_cuvees_and_vintages",
    "unknown_dates":"omit_dates_entirely_rather_than_synthesize_when_uncorroborated"},
    "external_drinking_observations":[{"cuvee_id":"clair","source_id":"edition",
    "source_url":"https://example.invalid/registre-fenouil",
    "vintage":2021,"format_ml":750,
    "original_claim_type":"explicit_optimum","best_start_year":2025,"best_end_year":2037}]}'::jsonb || jsonb_build_object('dataset_version','1.0.'||n)
$$;
create function pg_temp.submit(d jsonb, h int default 10) returns text language sql as $$
  select public.submit_library_attempt(pg_temp.r(h),'file.json',d,gen_random_uuid(),null)->>'status'
$$;
create function pg_temp.advice() returns jsonb language sql as $$
  select public.get_wine_maturity(pg_temp.r(22))->'effective_maturity'
$$;
set local role authenticated;
set local request.jwt.claim.sub='cd710000-ab31-4000-8100-000000000003';
select is(pg_temp.submit(pg_temp.sheet(1),11),'private','The other household receives no permission');
set local request.jwt.claim.sub='cd710000-ab31-4000-8100-000000000002';
select is(pg_temp.submit(pg_temp.sheet(2)),'private','The same pointers from a different issuer prove nothing');
select is(pg_temp.advice()->>'state',null,'No prior window');
set local request.jwt.claim.sub='cd710000-ab31-4000-8100-000000000001';
select is(pg_temp.submit(pg_temp.sheet(1)),'shared','The accredited deposit in the right household qualifies');
select is(pg_temp.submit(jsonb_set(pg_temp.sheet(3),'{cuvees,0,name}','"Feu du port"')),'shared',
  'A new cuvée qualifies without a new decision by an operator');
select is(pg_temp.submit(jsonb_set(pg_temp.sheet(4),'{sources,0,title}','"Other pointer"')),'private',
  'Each revision checks the accredited tuple again');
select is(pg_temp.submit(jsonb_set(pg_temp.sheet(5),'{producer,region}','"Other region"')),'private',
  'Matching URLs do not accredit another subject');
select is(pg_temp.submit(jsonb_set(pg_temp.sheet(6),'{sources,0,reuse,status}','"restricted"')),'private',
  'A restriction prevents routine sharing');
select is(pg_temp.submit(jsonb_set(pg_temp.sheet(7),'{sources,0,reuse,normalized_claim_publication}',
  '"individual_review"')),'private','Nonstandard review terms are blocked');
select is(pg_temp.submit(jsonb_set(pg_temp.sheet(8),'{producer,general_style}','"Confidential text"')),
  'partial','Review obligations are subtracted before projection');
select is(pg_temp.submit(jsonb_set(pg_temp.sheet(9),'{producer,aliases}','["Clos voisin"]')),'partial',
  'Unaccredited producer names are excluded from matching and projection');
select is(pg_temp.submit(jsonb_set(pg_temp.sheet(10),'{sources,0,url}','"https://example.invalid/other"')),
  'invalid','Invalid cross references are rejected before the rule');
select is(pg_temp.submit(jsonb_set(pg_temp.sheet(11),'{sources}',(pg_temp.sheet(11)->'sources')||
  jsonb_set(pg_temp.sheet(11)#>'{sources,0}','{id}','"extra"')||'[]'::jsonb)
  #- '{sources,1,type}'),'invalid','Malformed secondary pointers cannot qualify');
select is(pg_temp.submit(jsonb_set(pg_temp.sheet(12),'{sources}',(pg_temp.sheet(12)->'sources')||
  jsonb_set(jsonb_set(pg_temp.sheet(12)#>'{sources,0}','{id}','"extra"'),'{url}','"https://example.invalid/other"'))),
  'private','One unapproved source blocks the mixed document');
set local request.jwt.claim.sub='cd710000-ab31-4000-8100-000000000002';
select is(jsonb_array_length(public.library_deposit_receipts(pg_temp.r(10))),1,'Only own receipt visible');
select ok(pg_temp.advice() @> '{"effective_source":"editorial_estimate","state":"ready",
  "best_start_year":2025,"best_end_year":2037,"first_trial_year":null}',
  'The other member sees an actual editorial optimum for existing stock');
select is(jsonb_array_length(public.search_library_directory(pg_temp.r(10),'voisin')->'items'),0,
  'An alias cannot extend an issuer mandate');
reset role;
select is((select count(*) from private.library_document_grants where rule_id is not null),4::bigint,
  'Four independent grants including two partial projections');
select is((select count(*) from private.library_admitted_claims(pg_temp.r(10)) where kind='fact'),0::bigint,
  'No category requiring individual review was published');
select is((select count(*) from private.library_admitted_claims(pg_temp.r(11))),0::bigint,
  'The other household cannot see a single claim from its identical copy');
select is((select count(*) from private.library_documents where document->>'status'<>'draft_for_curator_review'),
  0::bigint,'No draft was promoted');

select pg_temp.revoke_rule();
select is(pg_temp.advice()->>'state',null,'Withdrawal removes the advice from existing bottles');
select lives_ok($$select pg_temp.accredit(array['window','fact'])$$,'New rule limited to future deposits');
select is((select count(*) from private.library_effective_grants(pg_temp.r(10))),0::bigint,'No implicit replay');
set local request.jwt.claim.sub='cd710000-ab31-4000-8100-000000000001';
select is(pg_temp.submit(pg_temp.sheet(13)),'partial','Individual window review is required');
select is(pg_temp.advice()->>'state',null,'An excluded category has no influence');
select pg_temp.revoke_rule();
select lives_ok($$select pg_temp.accredit(array['fact'],now()-interval '1 day')$$,
  'Explicit scope change re-evaluates receipts without further uploads');
select is(pg_temp.advice()->>'state','ready','Re-evaluation restores authorized advice');
select is((select count(*) from private.library_effective_grants(pg_temp.r(10))),5::bigint,
  'Replay excluded the other member, malformed and out-of-scope files');
select private.withdraw_library_claim(claim_id,'Synthetic correction')
 from private.library_admitted_claims(pg_temp.r(10)) where kind='window';
select is(pg_temp.advice()->>'state',null,'Individual withdrawal removes the opinion');
select is(pg_temp.submit(replace(pg_temp.sheet(14)::text,'"edition"','"index"')::jsonb),'partial',
  'A fresh decision handles renamed source IDs');
select is(pg_temp.advice()->>'state',null,'Renumbering a pointer cannot resurrect a withdrawn observation');
select private.revoke_library_authorization(id,'Individual refusal') from private.library_effective_grants(pg_temp.r(10))
  where digest=private.library_document_hash(pg_temp.sheet(13));
select pg_temp.revoke_rule();
select lives_ok($$select pg_temp.accredit(array['fact'],now()-interval '1 day')$$,'Explicit replay after one refusal');
select is(pg_temp.submit(pg_temp.sheet(13)),'private','An individual refusal survives rule replacement');
delete from public.household_members where user_id=pg_temp.r(1);
select is((select count(*) from private.library_effective_grants(pg_temp.r(10))),0::bigint,'Departure ends the mandate');
insert into public.household_members(household_id,user_id,role) values(pg_temp.r(10),pg_temp.r(1),'owner');
select lives_ok($$select pg_temp.accredit(array['fact'],now()-interval '1 day')$$,'New membership, new authority');
select is((select count(*) from private.library_effective_grants(pg_temp.r(10))),0::bigint,'No replay across memberships');
select is(pg_temp.submit(pg_temp.sheet(15)),'partial','New mandate applies to new contributions');
select lives_ok($$select private.allow_library_document(pg_temp.sheet(15),pg_temp.r(10),array['identity'],
  '{"edition":"https://example.invalid/registre-fenouil"}','Individual review of identity only')$$,
  'An individual decision can narrow an existing rule grant');
select is((select kinds from private.library_effective_grants(pg_temp.r(10))),array['identity'],
  'Only the individual categories remain active');
select private.revoke_library_authorization(id,'Individual refusal') from private.library_effective_grants(pg_temp.r(10));
select is((select count(*) from private.library_effective_grants(pg_temp.r(10))),0::bigint,
  'Removing the individual decision does not restore the former grant');
select is(pg_temp.submit(pg_temp.sheet(16)),'partial','Other revisions retain their own decisions');
update private.library_editor_rules set valid_until=statement_timestamp()
  where membership_id=(select id from public.household_members where user_id=pg_temp.r(1));
select is((select count(*) from private.library_effective_grants(pg_temp.r(10))),0::bigint,
  'Expiry is checked on each read even in this transaction');
select lives_ok($$select pg_temp.accredit(array['fact'])$$,'An expired mandate can be replaced explicitly');
select is(pg_temp.submit(pg_temp.sheet(16)),'private','A retry cannot renew expired terms');
select ok((select quantity=2 and revision=1 and location_id=pg_temp.r(21) from public.holdings where id=pg_temp.r(23))
 and not exists(select from public.inventory_operations where household_id=pg_temp.r(10)),
 'Admission, withdrawal and replay preserve stock, location and history');
select * from finish();
rollback;
