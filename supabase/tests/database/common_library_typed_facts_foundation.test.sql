begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions, pg_catalog;
select no_plan();

insert into auth.users(id,email) values ('fa730000-0000-4000-8000-000000000001','facts-curator@example.test');
insert into public.wine_reference_entities(id,entity_type) values
 ('fa730000-0000-4000-8000-000000000002','producer'),('fa730000-0000-4000-8000-000000000003','product');
insert into public.wine_reference_producers(id,canonical_name)
 values ('fa730000-0000-4000-8000-000000000002','Synthetic fact producer');
insert into public.wine_reference_products(id,producer_id,canonical_name)
 values ('fa730000-0000-4000-8000-000000000003','fa730000-0000-4000-8000-000000000002','Synthetic fact cuvée');
insert into public.enrichment_places(id,place_type,canonical_name) values
 ('fa730000-0000-4000-8000-000000000004','region','Synthetic fact region'),
 ('fa730000-0000-4000-8000-000000000005','appellation','Synthetic fact appellation');
insert into public.enrichment_sources(id,source_key,source_name,source_kind) values
 ('fa730000-0000-4000-8000-000000000006','synthetic-fact-source','Synthetic Source','producer'),
 ('fa730000-0000-4000-8000-000000000007','synthetic-fact-other','Synthetic Other Source','critic');
insert into public.enrichment_source_policies(id,source_id,policy_version,effective_from) values
 ('fa730000-0000-4000-8000-000000000008','fa730000-0000-4000-8000-000000000006',1,current_date),
 ('fa730000-0000-4000-8000-000000000009','fa730000-0000-4000-8000-000000000007',1,current_date);
insert into public.enrichment_evidence(id,source_id,source_policy_id,source_record_url,content_mode,claim_type,scope_level,producer_id) values
 ('fa730000-0000-4000-8000-000000000010','fa730000-0000-4000-8000-000000000006','fa730000-0000-4000-8000-000000000008',
 'https://example.invalid/a','pointer-only','producer-style','producer','fa730000-0000-4000-8000-000000000002'),
 ('fa730000-0000-4000-8000-000000000011','fa730000-0000-4000-8000-000000000007','fa730000-0000-4000-8000-000000000009',
 'https://example.invalid/b','pointer-only','producer-style','producer','fa730000-0000-4000-8000-000000000002');

select ok(not has_table_privilege('authenticated','public.common_library_fact_revisions','select')
 and not has_table_privilege('anon','public.common_library_narrative_facts','select')
 and not has_table_privilege('authenticated','private.common_library_fact_version_members','insert')
 and not has_table_privilege('service_role','public.common_library_fact_revisions','insert'),
 'Unpublished facts and version membership are not available to app roles');
select throws_ok($test$insert into public.common_library_fact_revisions(subject_kind,wine_entity_id,fact_family,assertion_origin,created_by)
 values ('producer','fa730000-0000-4000-8000-000000000003','narrative','documented_fact','fa730000-0000-4000-8000-000000000001')$test$,
 '23514','Fact subject does not match the canonical wine identity type','Canonical wine identity type is enforced');
select throws_ok($test$insert into public.common_library_fact_revisions(subject_kind,place_id,fact_family,assertion_origin,created_by)
 values ('region','fa730000-0000-4000-8000-000000000005','narrative','documented_fact','fa730000-0000-4000-8000-000000000001')$test$,
 '23514','Fact subject does not match the canonical place type','Appellations cannot be silently treated as regions');
insert into public.common_library_fact_revisions(id,subject_kind,wine_entity_id,fact_family,assertion_origin,created_by) values
 ('fa730000-0000-4000-8000-000000000012','producer','fa730000-0000-4000-8000-000000000002','narrative','producer_statement','fa730000-0000-4000-8000-000000000001'),
 ('fa730000-0000-4000-8000-000000000013','product','fa730000-0000-4000-8000-000000000003','grape','documented_fact','fa730000-0000-4000-8000-000000000001');
insert into public.common_library_fact_revisions(id,subject_kind,place_id,fact_family,assertion_origin,created_by)
 values ('fa730000-0000-4000-8000-000000000014','region','fa730000-0000-4000-8000-000000000004','structure','editorial_estimate','fa730000-0000-4000-8000-000000000001');
insert into public.common_library_narrative_facts(revision_id,language,history_text)
 values ('fa730000-0000-4000-8000-000000000012','fr','Synthetic producer history.');
insert into public.common_library_grape_facts(revision_id,grape_name,percentage)
 values ('fa730000-0000-4000-8000-000000000013','Synthetic grape',null);
insert into public.common_library_structure_facts(revision_id,body,acidity)
 values ('fa730000-0000-4000-8000-000000000014',3,4);
insert into public.common_library_fact_evidence(revision_id,evidence_id,evidence_role) values
 ('fa730000-0000-4000-8000-000000000012','fa730000-0000-4000-8000-000000000010','supports'),
 ('fa730000-0000-4000-8000-000000000012','fa730000-0000-4000-8000-000000000011','contradicts');
select is((select count(*) from public.common_library_fact_evidence where revision_id='fa730000-0000-4000-8000-000000000012'),2::bigint,
 'Independent supporting and contradictory sources coexist without copying sources');
select throws_ok($test$update public.common_library_grape_facts set percentage=101 where revision_id='fa730000-0000-4000-8000-000000000013'$test$,
 '23514',null,'A grape percentage cannot exceed 100');
select throws_ok($test$update public.common_library_structure_facts set acidity=6 where revision_id='fa730000-0000-4000-8000-000000000014'$test$,
 '23514',null,'Structure measurements use a bounded scale');
select throws_ok($test$update public.common_library_narrative_facts set pairing_text='Synthetic pairing' where revision_id='fa730000-0000-4000-8000-000000000012'$test$,
 '23514',null,'One fact has one meaning and separately attributable sources');
select throws_ok($test$insert into public.common_library_grape_facts(revision_id,grape_name)
 values ('fa730000-0000-4000-8000-000000000012','Synthetic grape')$test$,
 '23514','Fact detail type does not match its revision','Typed details cannot be attached to a different fact family');
set constraints all immediate;
set constraints all deferred;
select throws_ok($test$update public.common_library_fact_revisions set review_status='reviewed',reviewed_by='fa730000-0000-4000-8000-000000000001',
 reviewed_at=now(),review_reason='Synthetic review for an isolated test.' where id='fa730000-0000-4000-8000-000000000012'$test$,
 '23514','Reviewed common facts require a reviewed reusable supporting source',
 'A pending source cannot make a common fact reviewed');
update public.enrichment_source_policies set status='reviewed',terms_checked_on=current_date,
 evidence_url='https://example.invalid/terms',display_right='allowed',normalized_storage_right='allowed',
 raw_payload_storage_right='prohibited',offline_sync_right='prohibited',retention_right='allowed',
 cross_household_reuse_right='allowed' where id='fa730000-0000-4000-8000-000000000008';
update public.enrichment_evidence set review_status='reviewed',reviewed_by='fa730000-0000-4000-8000-000000000001',
 reviewed_at=now() where id='fa730000-0000-4000-8000-000000000010';
update public.common_library_fact_revisions set review_status='reviewed',reviewed_by='fa730000-0000-4000-8000-000000000001',
 reviewed_at=now(),review_reason='Synthetic review for an isolated test.' where id='fa730000-0000-4000-8000-000000000012';
select throws_ok($test$update public.common_library_narrative_facts set history_text='Changed' where revision_id='fa730000-0000-4000-8000-000000000012'$test$,
 '23514','Only a draft common fact can be edited','Reviewed fact content cannot be altered in place');
select throws_ok($test$delete from public.common_library_fact_evidence where revision_id='fa730000-0000-4000-8000-000000000012'$test$,
 '23514','Only a draft common fact can be edited','Reviewed fact evidence links cannot be silently removed');
select throws_ok($test$update public.common_library_fact_revisions set assertion_origin='documented_fact' where id='fa730000-0000-4000-8000-000000000012'$test$,
 '23514','Reviewed common facts are immutable','Reviewed attribution and provenance remain immutable');
insert into public.drinking_window_reference_versions(id,version_number)
 values ('fa730000-0000-4000-8000-000000000017',(select coalesce(max(version_number),0)+1 from public.drinking_window_reference_versions));
select throws_ok($test$insert into private.common_library_fact_version_members(version_id,revision_id)
 values ('fa730000-0000-4000-8000-000000000017','fa730000-0000-4000-8000-000000000013')$test$,
 '23514','A fact snapshot requires a reviewed fact and currently reusable source',
 'Unreviewed facts cannot enter a publication snapshot');
select lives_ok($test$insert into private.common_library_fact_version_members(version_id,revision_id)
 values ('fa730000-0000-4000-8000-000000000017','fa730000-0000-4000-8000-000000000012')$test$,
 'A reviewed and reusable fact can be referenced without duplicating it');
select set_config('app.drinking_window_publication','on',true);
update public.drinking_window_reference_versions set status='superseded' where status='active';
update public.drinking_window_reference_versions set status='active',published_at=now(),content_sha256=repeat('a',64)
 where id='fa730000-0000-4000-8000-000000000017';
select set_config('app.drinking_window_publication','off',true);
select throws_ok($test$delete from private.common_library_fact_version_members
 where version_id='fa730000-0000-4000-8000-000000000017'$test$,
 '23514','Published fact snapshot membership is immutable','A published snapshot cannot be silently changed');
insert into public.common_library_fact_revisions(id,predecessor_id,subject_kind,wine_entity_id,fact_family,assertion_origin,created_by)
 values ('fa730000-0000-4000-8000-000000000015','fa730000-0000-4000-8000-000000000012','producer','fa730000-0000-4000-8000-000000000002','narrative','recommendation','fa730000-0000-4000-8000-000000000001');
insert into public.common_library_narrative_facts(revision_id,language,history_text)
 values ('fa730000-0000-4000-8000-000000000015','fr','Revised synthetic history.');
select throws_ok($test$insert into public.common_library_fact_revisions(predecessor_id,subject_kind,wine_entity_id,fact_family,assertion_origin,created_by)
 values ('fa730000-0000-4000-8000-000000000012','product','fa730000-0000-4000-8000-000000000003','narrative','recommendation','fa730000-0000-4000-8000-000000000001')$test$,
 '23514','The predecessor must be a reviewed fact for the same subject and family','Revisions cannot silently move facts to another subject');
select is((select count(*) from public.common_library_fact_revisions where wine_entity_id='fa730000-0000-4000-8000-000000000002'),2::bigint,
 'The prior reviewed fact and new draft remain independently queryable');
select throws_ok($test$insert into public.common_library_fact_revisions(subject_kind,place_id,fact_family,assertion_origin,first_vintage_year,last_vintage_year,created_by)
 values ('region','fa730000-0000-4000-8000-000000000004','grape','documented_fact',2023,2021,'fa730000-0000-4000-8000-000000000001')$test$,
 '23514',null,'A fact cannot have an inverted vintage interval');
insert into public.common_library_fact_revisions(id,predecessor_id,subject_kind,wine_entity_id,fact_family,assertion_origin,created_by)
 values ('fa730000-0000-4000-8000-000000000016','fa730000-0000-4000-8000-000000000012','producer','fa730000-0000-4000-8000-000000000002','narrative','recommendation','fa730000-0000-4000-8000-000000000001');
insert into public.common_library_narrative_facts(revision_id,language,pairing_text)
 values ('fa730000-0000-4000-8000-000000000016','fr','Synthetic pairing.');
select throws_ok($test$set constraints all immediate$test$,'23514','A narrative revision must retain the same kind of fact',
 'A history fact cannot silently turn into pairing advice');
delete from public.common_library_narrative_facts where revision_id='fa730000-0000-4000-8000-000000000016';
delete from public.common_library_fact_revisions where id='fa730000-0000-4000-8000-000000000016';
set constraints all immediate;
select * from finish();
rollback;
