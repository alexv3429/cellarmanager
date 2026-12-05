begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
insert into auth.users(id,email) values ('fa750000-0000-4000-8000-000000000001','curator@example.test'),
 ('fa750000-0000-4000-8000-000000000099','member@example.test');
insert into public.enrichment_curator_eligibilities(user_id,display_name,profile_scopes,rationale,granted_by)
 values ('fa750000-0000-4000-8000-000000000001','Synthetic curator',array['drinking-window'],'Synthetic test','test');
insert into public.wine_reference_entities(id,entity_type) values ('fa750000-0000-4000-8000-000000000002','producer');
insert into public.wine_reference_producers(id,canonical_name) values ('fa750000-0000-4000-8000-000000000002','Synthetic producer');
insert into public.enrichment_sources(id,source_key,source_name,source_kind)
 values ('fa750000-0000-4000-8000-000000000010','synthetic-structure-extra','Synthetic source','producer');
insert into public.enrichment_source_policies(id,source_id,policy_version,effective_from,status,terms_checked_on,evidence_url,
 display_right,normalized_storage_right,raw_payload_storage_right,offline_sync_right,retention_right,cross_household_reuse_right)
 values ('fa750000-0000-4000-8000-000000000011','fa750000-0000-4000-8000-000000000010',1,current_date,'reviewed',current_date,
 'https://example.invalid/terms','allowed','allowed','prohibited','prohibited','allowed','allowed');
insert into public.enrichment_evidence(id,source_id,source_policy_id,source_record_url,content_mode,claim_type,scope_level,producer_id,
 review_status,reviewed_by,reviewed_at)
 values ('fa750000-0000-4000-8000-000000000012','fa750000-0000-4000-8000-000000000010','fa750000-0000-4000-8000-000000000011',
 'https://example.invalid/producer','pointer-only','producer-style','producer','fa750000-0000-4000-8000-000000000002',
 'reviewed','fa750000-0000-4000-8000-000000000001',now());
set local role authenticated;
set local request.jwt.claim.sub='fa750000-0000-4000-8000-000000000099';
select throws_ok($test$select public.create_common_library_modelled_structure(
 'fa750000-0000-4000-8000-000000000008','producer','fa750000-0000-4000-8000-000000000002',
 2,3,null,null,null,null,null,4,array['fleur'], 'medium','fr',null,null,'red')$test$,
 '42501','An active curator grant for this profile type is required','An ordinary member cannot create a common model');
set local request.jwt.claim.sub='fa750000-0000-4000-8000-000000000001';
select set_config('app.manual',(public.create_common_library_modelled_structure(
 'fa750000-0000-4000-8000-000000000007','producer','fa750000-0000-4000-8000-000000000002',
 2,3,null,null,null,null,null,4,array['fleur'], 'medium','fr',null,null,'red')->>'revision_id'),true);
select is((public.create_common_library_modelled_structure(
 'fa750000-0000-4000-8000-000000000007','producer','fa750000-0000-4000-8000-000000000002',
 2,3,null,null,null,null,null,4,array['fleur'], 'medium','fr',null,null,'red')->>'reused')::boolean,true,
 'Identical manual model creation is idempotent');
select throws_ok($test$select public.create_common_library_modelled_structure(
 'fa750000-0000-4000-8000-000000000007','producer','fa750000-0000-4000-8000-000000000002',
 2,3,null,null,null,null,null,5,array['fleur'], 'medium','fr',null,null,'red')$test$,
 '23514','This request already describes another fact','A reused request cannot overwrite a manual model');
select set_config('app.structure',(public.create_common_library_structure_draft(
 'fa750000-0000-4000-8000-000000000003','producer','fa750000-0000-4000-8000-000000000002',
 'editorial_estimate',3,4)->>'revision_id'),true);
reset role;
select is((select concentration from public.common_library_structure_details where revision_id=current_setting('app.manual')::uuid),
 4::numeric,'A manual model is stored in the same typed relation');
select is((select count(*) from public.common_library_fact_evidence where revision_id=current_setting('app.manual')::uuid),
 0::bigint,'A manually created model has no silently approved source');
select is(private.common_library_fact_review_fingerprint(current_setting('app.structure')::uuid),
 (select pg_catalog.encode(extensions.digest(pg_catalog.convert_to(pg_catalog.jsonb_build_object(
  'fact',pg_catalog.to_jsonb(r)-'review_status'-'reviewed_by'-'reviewed_at'-'review_reason',
  'narrative',null,'grape',null,'structure',pg_catalog.to_jsonb(s),'sources','[]'::jsonb)::text,'UTF8'),'sha256'),'hex')
  from public.common_library_fact_revisions r join public.common_library_structure_facts s on s.revision_id=r.id
  where r.id=current_setting('app.structure')::uuid),
 'A structure without extensions retains its historical fingerprint');
select set_config('app.before',private.common_library_fact_review_fingerprint(current_setting('app.structure')::uuid),true);
insert into public.common_library_structure_details(revision_id,concentration,model_confidence,interpretation,language)
 values(current_setting('app.structure')::uuid,4.5,'medium','modelled_hypothesis','fr');
insert into public.common_library_structure_aromas(revision_id,position,aroma_name) values
 (current_setting('app.structure')::uuid,1,'fruits rouges'),(current_setting('app.structure')::uuid,2,'épices');
select isnt(private.common_library_fact_review_fingerprint(current_setting('app.structure')::uuid),current_setting('app.before'),
 'Adding the structured details invalidates an earlier review');
select is(private.common_library_fact_preview_detail(current_setting('app.structure')::uuid)->'structure'->'aromas',
 '["fruits rouges","épices"]'::jsonb,'The exact ordered aromas are shown in the publication comparison');
select is((private.common_library_fact_preview_detail(current_setting('app.structure')::uuid)->'structure'->>'concentration')::numeric,
 4.5::numeric,'The publication comparison includes concentration');
select throws_ok($test$update public.common_library_structure_details set concentration=6
 where revision_id=current_setting('app.structure')::uuid$test$,'23514',null,'Out of range concentration is rejected');
select ok(not has_table_privilege('authenticated','public.common_library_structure_details','select'),
 'Direct structure-detail access is denied');
select ok(not has_function_privilege('authenticated','private.guard_common_library_structure_extension()','execute'),
 'The internal extension guard is not directly executable');
select ok(not has_function_privilege('anon','public.create_common_library_modelled_structure(uuid,text,uuid,numeric,numeric,numeric,numeric,numeric,numeric,numeric,numeric,text[],text,text,integer,integer,text)','execute'),
 'Anonymous users cannot create a modelled structure');
set local role authenticated;
select is((select item->'structure'->>'interpretation' from jsonb_array_elements(
 public.get_common_library_subject_facts('producer','fa750000-0000-4000-8000-000000000002')->'items') item
 where item->>'id'=current_setting('app.structure')),'modelled_hypothesis','The curator reader identifies a modelled hypothesis');
select public.attach_common_library_fact_evidence(current_setting('app.structure')::uuid,'fa750000-0000-4000-8000-000000000012','supports');
select set_config('app.hash',public.get_common_library_fact_review(current_setting('app.structure')::uuid)->>'content_sha256',true);
select is((public.review_common_library_fact(current_setting('app.structure')::uuid,current_setting('app.hash'),
 'Synthetic reviewed model and source.')->>'published')::boolean,false,'Review does not publish the structure');
select throws_ok($test$select public.create_common_library_structure_draft(
 'fa750000-0000-4000-8000-000000000004','producer','fa750000-0000-4000-8000-000000000002',
 'editorial_estimate',3,4,null,null,null,null,null,null,null,null,null,current_setting('app.structure')::uuid)$test$,
 '23514','Use the complete sensory correction editor','The old editor cannot silently omit extended details');
select set_config('app.correction',(public.correct_common_library_modelled_structure(
 'fa750000-0000-4000-8000-000000000005',current_setting('app.structure')::uuid,4,4,null,null,null,null,null,4.2,
 array['fruits noirs','épices'])->>'revision_id'),true);
select is((public.correct_common_library_modelled_structure('fa750000-0000-4000-8000-000000000005',
 current_setting('app.structure')::uuid,4,4,null,null,null,null,null,4.2,array['fruits noirs','épices'])->>'reused')::boolean,
 true,'An identical complete correction is idempotent');
select throws_ok($test$select public.correct_common_library_modelled_structure('fa750000-0000-4000-8000-000000000005',
 current_setting('app.structure')::uuid,4,4,null,null,null,null,null,4.3,array['fruits noirs','épices'])$test$,
 '23514','This request already describes another fact','A reused request cannot overwrite a correction');
select set_config('app.version',(public.prepare_common_library_fact_revision('fa750000-0000-4000-8000-000000000006',
 current_setting('app.structure')::uuid,current_setting('app.hash'),'Publish a synthetic modelled sensory profile.')->>'version_id'),true);
select is(public.preview_common_library_fact_revision(current_setting('app.version')::uuid)->'changes'->0->'candidate'->'structure'->'aromas',
 '["fruits rouges","épices"]'::jsonb,'The exact modelled aromas are visible before publication');
select set_config('app.version_hash',public.preview_common_library_fact_revision(current_setting('app.version')::uuid)->>'content_sha256',true);
select set_config('app.check',(public.check_common_library_fact_revision(current_setting('app.version')::uuid,current_setting('app.version_hash'))->>'check_id'),true);
select public.publish_common_library_fact_revision(current_setting('app.version')::uuid,current_setting('app.version_hash'),current_setting('app.check')::uuid);
select is(public.get_published_common_library_facts('producer','fa750000-0000-4000-8000-000000000002')->'items'->0->'structure'->'aromas',
 '["fruits rouges","épices"]'::jsonb,'The published reader retains the complete modelled structure');
reset role;
select is((select model_confidence from public.common_library_structure_details where revision_id=current_setting('app.correction')::uuid),
 'medium','A correction preserves the model confidence');
select is((select array_agg(aroma_name order by position) from public.common_library_structure_aromas where revision_id=current_setting('app.correction')::uuid),
 array['fruits noirs','épices'],'A correction stores its complete revised aroma list');
select throws_ok($test$delete from public.common_library_structure_aromas where revision_id=current_setting('app.structure')::uuid$test$,
 '23514','Only a draft structure fact can be edited','Reviewed aromas cannot be changed in place');
select throws_ok($test$update public.common_library_structure_details set concentration=3 where revision_id=current_setting('app.structure')::uuid$test$,
 '23514','Only a draft structure fact can be edited','Reviewed concentration cannot be changed in place');
select * from finish();
rollback;
