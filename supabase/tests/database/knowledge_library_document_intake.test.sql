begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
insert into auth.users(id,email) values
 ('fa991100-0000-4000-8000-000000000001','knowledge-curator-test@example.test'),
 ('fa991100-0000-4000-8000-000000000002','knowledge-member-test@example.test');
insert into public.enrichment_curator_eligibilities(user_id,display_name,profile_scopes,rationale,granted_by)
 values('fa991100-0000-4000-8000-000000000001','Test curator',array['drinking-window'],
 'Isolated knowledge intake test.','database-test');
insert into public.enrichment_places(id,place_type,canonical_name,country_code)
 values('fa991100-0000-4000-8000-000000000010','region','Knowledge synthetic region','FR');
set local request.jwt.claim.sub='fa991100-0000-4000-8000-000000000001';
set local role authenticated;
select set_config('test.profile',$json${"format":"cellarmanager.place_profile","schema_version":"1.0.0",
 "dataset_version":"1.0.0","language":"fr","status":"draft_for_curator_review","profile_kind":"region",
 "place":{"name":"Knowledge synthetic region","country_code":"FR"},"ageing_groups":[],
 "facts":[{"kind":"history","text":"Synthetic local history.","source_ids":["source"]}],
 "sources":[{"id":"source","title":"Synthetic reference","url":"https://example.test/region"}]}$json$,true);
select set_config('test.import',public.import_knowledge_library_document('region/profile.json','json',
  current_setting('test.profile'))::text,true);
select ok((current_setting('test.import')::jsonb->>'inserted')::boolean,'New document is stored');
select is(public.preview_knowledge_library_documents(jsonb_build_array(jsonb_build_object(
 'sha256',current_setting('test.import')::jsonb->>'sha256','location','region/profile.json')))
 #>>'{0,document_exists}','true','Preview recognises a stored document');
select is(public.preview_knowledge_library_documents(jsonb_build_array(jsonb_build_object(
 'sha256',current_setting('test.import')::jsonb->>'sha256','location','new/path.json')))
 #>>'{0,location_exists}','false','Preview distinguishes new locations without writing');
select throws_ok($q$select public.preview_knowledge_library_documents('[]'::jsonb)$q$,
 '22023','Choose 1 to 100 document fingerprints','Preview rejects an empty batch');
select ok(current_setting('test.import')::jsonb->>'exchange_id' is not null,'Profile uses existing exchange intake');
select is((public.import_knowledge_library_document('bundle.zip!/profile.json','json',
 current_setting('test.profile'))->>'inserted')::boolean,false,'Identical bytes do not create another document');
select ok(public.import_knowledge_library_document('bom.json','json',chr(65279)||current_setting('test.profile'))
  ->>'exchange_id' is not null,'A UTF-8 BOM is retained without preventing profile recognition');
select is((select cardinality(locations) from public.search_knowledge_library_documents('Knowledge synthetic region',25)
 where document_id=(current_setting('test.import')::jsonb->>'document_id')::uuid),2,
 'Search retains both original locations');
select set_config('test.exchange',current_setting('test.import')::jsonb->>'exchange_id',true);
select is(public.prepare_knowledge_library_profile_facts(current_setting('test.exchange')::uuid)
  #>>'{items,0,status}','ready','A resolved place fact is prepared');
select is(public.prepare_knowledge_library_profile_facts(current_setting('test.exchange')::uuid)
  #>>'{items,0,status}','already_staged','Preparing again reuses the fact');
select ok(public.prepare_knowledge_library_profile_facts(current_setting('test.exchange')::uuid)
  #>>'{items,0,revision_id}' is not null,'Repeated preparation reports the existing revision');
select set_config('test.no_facts_exchange',(public.import_knowledge_library_document('missing-facts.json','json',
 (current_setting('test.profile')::jsonb-'facts')::text)->>'exchange_id'),true);
select is(public.prepare_knowledge_library_profile_facts(current_setting('test.no_facts_exchange')::uuid)->>'issue',
 'missing_facts','A profile without facts is reported without stopping the import');
select is(public.prepare_knowledge_library_profile_facts(current_setting('test.no_facts_exchange')::uuid)->>'published',
 'false','A profile without facts is not published');
select ok(not (public.import_knowledge_library_document('notes.md','markdown','Synthèse éditoriale locale.')
  ->>'published')::boolean,'An imported synthesis is not published as independent evidence');
set local request.jwt.claim.sub='fa991100-0000-4000-8000-000000000002';
select throws_ok($q$select public.search_knowledge_library_documents('synthetic',25)$q$,
 '42501','An active curator grant for this profile type is required','Non-curator cannot search private documents');
select throws_ok($q$select public.import_knowledge_library_document('x.txt','text','text')$q$,
 '42501','An active curator grant for this profile type is required','Non-curator cannot import documents');
select throws_ok($q$select public.preview_knowledge_library_documents(
  '[{"sha256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","location":"x.txt"}]'::jsonb)$q$,
 '42501','An active curator grant for this profile type is required','Non-curator cannot preview private documents');
reset role;
select is((select count(*) from private.knowledge_library_documents where content=current_setting('test.profile')),
 1::bigint,'Duplicate profile is stored once');
select is((select count(*) from public.common_library_fact_revisions r
 join public.common_library_narrative_facts n on n.revision_id=r.id
 where n.history_text='Synthetic local history.' and r.review_status='draft'),1::bigint,
 'Prepared knowledge is structured and remains a draft');
select is((select count(*) from public.common_library_fact_evidence e
 join public.common_library_narrative_facts n on n.revision_id=e.revision_id
 where n.history_text='Synthetic local history.'),0::bigint,'Import does not invent reviewed evidence');
select ok(not has_table_privilege('authenticated','private.knowledge_library_documents','select'),
 'Private archive is not directly readable by ordinary users');
select * from finish();
rollback;
