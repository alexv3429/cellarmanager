begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
create function pg_temp.reference_manifest(ref text,ver integer, linked text default null, include_entry boolean default true, include_unresolved boolean default false) returns jsonb
language sql immutable as $$
 select jsonb_build_object('format','cellarmanager.dish_reference','schema_version',1,'reference',ref,'version',ver,
 'entries',case when include_entry then jsonb_build_array(jsonb_build_object('key','synthetic-greens','identity_ref',linked,
  'profile_key',null,'names',jsonb_build_object('en','Baked greens','fr','Légumes au four'),
  'reviewed_by','a1111111-1111-4111-8111-111111111111','review_basis','Specific reviewed preparation',
  'rights_basis','Shared display and reuse authorized',
  'aliases',jsonb_build_array(jsonb_build_object('language','en','text','Flînt, pear parcels',
   'reviewed_by','a1111111-1111-4111-8111-111111111111','review_basis','Explicit preparation equivalence',
   'rights_basis','Shared display and reuse authorized','valid_until',null)))) else '[]'::jsonb end,
 'unresolved',case when include_unresolved then jsonb_build_array(jsonb_build_object('language','en','text','uncertain roots',
  'reviewed_by','a1111111-1111-4111-8111-111111111111','review_basis','Preparation is explicitly uncertain',
  'rights_basis','Shared display and reuse authorized','valid_until',null)) else '[]'::jsonb end)
$$;
select ok(not has_function_privilege('authenticated','public.import_reviewed_dish_reference(jsonb)','execute'),
 'Ordinary members cannot change the shared reference');
select ok(has_function_privilege('service_role','public.import_reviewed_dish_reference(jsonb)','execute'),
 'The reviewed operator can import without direct table access');
select isnt(private.dish_identity_for_item('document','first',0,0,'flint_pear_parcels','en'),
 private.dish_identity_for_item('document','second',0,0,'flint_pear_parcels','en'),
 'Independent documentary labels do not imply identity before review');
set local role service_role;
select is(public.import_reviewed_dish_reference(pg_temp.reference_manifest('synthetic-a',1,null,true,true))->>'status','imported',
 'A reviewed bilingual reference is imported through the operator RPC');
select is(public.import_reviewed_dish_reference(pg_temp.reference_manifest('synthetic-a',1,null,true,true))->>'status','already_imported',
 'An identical retry is idempotent');
reset role;
insert into auth.users(id,email) values ('a1120000-0000-4000-8000-000000000001','standalone-reference@example.test');
insert into public.households(id,name) values ('a1120000-0000-4000-8000-000000000010','Standalone reference household');
insert into public.household_members(household_id,user_id,role) values
 ('a1120000-0000-4000-8000-000000000010','a1120000-0000-4000-8000-000000000001','owner');
select set_config('test.standalone_id',(select dish_id::text from private.dish_reference_import_keys where reference='synthetic-a' and key='synthetic-greens'),true);
set local request.jwt.claim.sub='a1120000-0000-4000-8000-000000000001'; set local role authenticated;
select is((select count(*) from jsonb_array_elements(public.get_pairing_dish_references('a1120000-0000-4000-8000-000000000010')) x
 where x->>'id'=current_setting('test.standalone_id') and x->>'has_reference'='true' and x->>'has_editorial'='false'
  and x->'profile'='null'::jsonb and x#>>'{names,en}'='Baked greens' and x#>>'{names,fr}'='Légumes au four'),1::bigint,
 'A reviewed bilingual preparation is discoverable before any document or scoring profile exists');
select is(public.get_dish_editorial_suggestions('a1120000-0000-4000-8000-000000000010',current_setting('test.standalone_id')::uuid,
 null,null,null,3)->>'total_count','0','A standalone reference produces an honest empty recommendation');
select is(public.get_dish_editorial_suggestions('a1120000-0000-4000-8000-000000000010',current_setting('test.standalone_id')::uuid,
 null,null,null,3)->'score','null'::jsonb,'A standalone reference never invents a score');
reset role;
select is(private.dish_identity_for_item('document','first',0,0,'flint_pear_parcels','en'),
 private.dish_identity_for_item('archive','second',0,0,'FLINT-PEAR-PARCELS','en'),
 'Document and historical items converge through the verified alias');
select is(private.dish_identity_for_item('document','first',0,0,'uncertain_roots','en'),null::uuid,
 'An explicitly unresolved preparation is retained without guessing an identity');
select isnt(private.dish_identity_for_item('document','first',0,0,'flint/pear parcels','en'),
 private.dish_identity_for_item('document','second',0,0,'flint_pear_parcels','en'),
 'Meaningful slash punctuation is never normalized into an equivalence');
select is(private.dish_alias_key(' Flînt,  Pear Parcels! '),'flint pear parcels','Accents, punctuation and spacing normalize for reviewed aliases');
select is((select count(*) from private.dish_reference_identities i join private.dish_reference_import_keys k on k.dish_id=i.id
 where k.reference='synthetic-a' and i.profile_key is null),1::bigint,'An unscored preparation does not gain an invented scoring profile');
set local role service_role;
select is(public.import_reviewed_dish_reference(pg_temp.reference_manifest('synthetic-collision',1))->>'status','imported',
 'Another independently reviewed identity may use the same normalized term');
reset role;
select is(private.dish_identity_for_item('document','first',0,0,'flint_pear_parcels','en'),null::uuid,
 'A collision of verified aliases remains unresolved instead of guessing');
set local role service_role;
select is(public.import_reviewed_dish_reference(pg_temp.reference_manifest('synthetic-collision',2,null,false))->>'status','imported',
 'Withdrawing the conflicting reference restores unambiguous resolution');
select is(public.import_reviewed_dish_reference(pg_temp.reference_manifest('synthetic-b',1,'synthetic-a/synthetic-greens'))->>'status','imported',
 'An independent reference can explicitly verify the same identity');
select is(public.import_reviewed_dish_reference(pg_temp.reference_manifest('synthetic-a',2,null,false))->>'status','imported',
 'A later version withdraws the first independent reference');
reset role;
select is(private.dish_identity_for_item('document','first',0,0,'flint_pear_parcels','en'),
 private.dish_identity_for_item('document','second',0,0,'FLINT-PEAR-PARCELS','en'),
 'The independent second authorization keeps the verified alias active');
select is((select count(*) from private.dish_reference_import_aliases a join private.dish_reference_import_heads h on h.reference=a.reference and h.version=a.version where a.reference in ('synthetic-a','synthetic-b')),1::bigint,
 'Only the current independent alias authorization remains active');
set local role service_role;
select is(public.import_reviewed_dish_reference(pg_temp.reference_manifest('synthetic-b',2,null,false))->>'status','imported',
 'The remaining reference can be withdrawn independently');
reset role;
select isnt(private.dish_identity_for_item('document','first',0,0,'flint_pear_parcels','en'),
 private.dish_identity_for_item('document','second',0,0,'FLINT-PEAR-PARCELS','en'),
 'When all reviewed mappings are withdrawn, independent source identity is restored');
select ok(not exists(select 1 from private.dish_reference_identities i join private.dish_reference_import_keys k on k.dish_id=i.id where k.reference='synthetic-a' and i.names<>'{}'::jsonb),
 'Withdrawn reviewed names stop being displayed');
select isnt(private.dish_identity_for_item('document','first',0,0,'uncertain_roots','en'),null::uuid,
 'A withdrawn unresolved rule does not permanently hide a contribution');
set local role authenticated;
select ok(not exists(select 1 from jsonb_array_elements(public.get_pairing_dish_references('a1120000-0000-4000-8000-000000000010')) x
 where x->>'id'=current_setting('test.standalone_id')),'A standalone preparation disappears after its last reference is withdrawn');
reset role;
set local role service_role;
select throws_ok($$select public.import_reviewed_dish_reference(pg_temp.reference_manifest('synthetic-a',1,null,true,false))$$,
 'P0001','Reference version already exists with different contents','A version cannot be silently rewritten');
select throws_ok($$select public.import_reviewed_dish_reference(pg_temp.reference_manifest('synthetic-c',1,'missing/key'))$$,
 'P0001','Unknown reviewed identity reference missing/key','A cross-reference must identify an established reviewed identity');
reset role;
-- Exercise the existing knowledge installers rather than fabricating traits or
-- inserting a private identity. All policy changes are rolled back with the test.
do $$begin perform public.install_pairing_knowledge(); perform public.install_expanded_pairing_knowledge(); perform public.install_refined_pairing_knowledge(); end$$;
create temp table chosen_profile as
 select d.dish_key,d.profile_id,e.source_policy_id from public.enrichment_dish_profiles d
 join public.enrichment_profiles p on p.id=d.profile_id and p.review_status='reviewed'
 join public.enrichment_knowledge_versions k on k.id=p.knowledge_version_id and k.status='active'
 join public.enrichment_profile_evidence l on l.profile_id=p.id and l.evidence_role='supports'
 join public.enrichment_evidence e on e.id=l.evidence_id and e.review_status='reviewed'
 where d.dish_key ~ '^[a-z0-9][a-z0-9_-]{0,79}$' order by d.dish_key limit 1;
select is((select count(*) from chosen_profile),1::bigint,'An existing active reviewed scoring profile is available for transition testing');
set local role service_role;
select is(public.import_reviewed_dish_reference(pg_temp.reference_manifest('synthetic-profile',1))->>'status','imported',
 'A reviewed preparation can exist before a scoring profile is authorized');
reset role;
select set_config('test.existing_dish',(select dish_id::text from private.dish_reference_import_keys where reference='synthetic-profile' and key='synthetic-greens'),true);
update public.enrichment_source_policies set status='reviewed',effective_to=current_date,terms_checked_on=current_date,
 evidence_url='https://example.invalid/synthetic-dish-support', display_right='allowed',normalized_storage_right='allowed',
 retention_right='allowed',cross_household_reuse_right='allowed' where id=(select source_policy_id from chosen_profile);
select ok(private.enrichment_profile_usable((select profile_id from chosen_profile)),'The profile becomes applicable only after its supporting policy permits use');
select set_config('test.profile_key',(select dish_key from chosen_profile),true);
select is((select id from private.dish_reference_identities where profile_key=current_setting('test.profile_key') and status='active'),
 private.enrichment_seed_uuid('dish-profile:'||current_setting('test.profile_key')),
 'An activated profile bootstraps the same stable identity previously returned by discovery');
set local role service_role;
select is(public.import_reviewed_dish_reference(jsonb_set(pg_temp.reference_manifest('synthetic-profile',2),
 '{entries,0,profile_key}',to_jsonb(current_setting('test.profile_key'))))->>'status','imported',
 'A reviewed reference can attach an activated profile to its existing preparation');
reset role;
update public.enrichment_source_policies set cross_household_reuse_right='prohibited' where id=(select source_policy_id from chosen_profile);
select ok(not private.enrichment_profile_usable((select profile_id from chosen_profile)), 'A withdrawn scoring authorization makes the profile unusable');
select is((select dish_id from private.dish_reference_import_keys where reference='synthetic-profile' and key='synthetic-greens'),
 current_setting('test.existing_dish')::uuid,
 'Withdrawing scoring authorization preserves the reviewed preparation identity');
update public.enrichment_source_policies set cross_household_reuse_right='allowed' where id=(select source_policy_id from chosen_profile);
select is((select id from private.dish_reference_identities where profile_key=current_setting('test.profile_key') and status='active'),
 current_setting('test.existing_dish')::uuid,
 'Restoring scoring authorization keeps the same preparation identity');
select ok(exists(select 1 from private.dish_reference_identities where id=private.enrichment_seed_uuid('dish-profile:'||current_setting('test.profile_key'))
 and status='withdrawn'), 'The original exposed profile identity remains stored during the reviewed link');
select is(private.dish_reference_resolved_id(private.enrichment_seed_uuid('dish-profile:'||current_setting('test.profile_key'))),
 current_setting('test.existing_dish')::uuid,'The original profile ID resolves to the reviewed preparation while the link is current');
set local role service_role;
select is(public.import_reviewed_dish_reference(pg_temp.reference_manifest('synthetic-base',1,'synthetic-profile/synthetic-greens'))->>'status','imported',
 'Another reference independently authorizes the preparation without claiming a profile link');
select is(public.import_reviewed_dish_reference(jsonb_set(pg_temp.reference_manifest('synthetic-profile-other',1,'synthetic-profile/synthetic-greens'),
 '{entries,0,profile_key}',to_jsonb(current_setting('test.profile_key'))))->>'status','imported',
 'A second independent reference authorizes the same profile link');
select is(public.import_reviewed_dish_reference(jsonb_set(pg_temp.reference_manifest('synthetic-profile-auto',1),
 '{entries,0,profile_key}',to_jsonb(current_setting('test.profile_key'))))->>'status','imported',
 'An independently reviewed exact profile assertion reuses the established identity without an explicit cross-reference');
reset role;
select is((select dish_id from private.dish_reference_import_keys where reference='synthetic-profile-auto'),
 current_setting('test.existing_dish')::uuid,'Exact reviewed profile reuse keeps the same preparation ID');
set local role service_role;
select is(public.import_reviewed_dish_reference(pg_temp.reference_manifest('synthetic-profile',3,null,false))->>'status','imported',
 'The first reference withdraws its profile link');
reset role;
select is((select profile_key from private.dish_reference_identities where id=current_setting('test.existing_dish')::uuid),
 current_setting('test.profile_key'),'The independent second authorization keeps the link applicable');
set local role service_role;
select is(public.import_reviewed_dish_reference(pg_temp.reference_manifest('synthetic-profile-other',2,null,false))->>'status','imported',
 'The explicitly cross-referenced authorization can be withdrawn independently');
reset role;
select is((select profile_key from private.dish_reference_identities where id=current_setting('test.existing_dish')::uuid),
 current_setting('test.profile_key'),'Automatic exact-profile reuse remains independently authorized');
set local role service_role;
select is(public.import_reviewed_dish_reference(pg_temp.reference_manifest('synthetic-profile-auto',2,null,false))->>'status','imported',
 'The final automatically reused profile assertion can be withdrawn independently');
reset role;
select is((select profile_key from private.dish_reference_identities where id=current_setting('test.existing_dish')::uuid),null::text,
 'The preparation stops inheriting the withdrawn scoring profile');
select is((select id from private.dish_reference_identities where profile_key=current_setting('test.profile_key') and status='active'),
 private.enrichment_seed_uuid('dish-profile:'||current_setting('test.profile_key')),
 'The original profile identity is active again after the link is withdrawn');
select is(private.dish_reference_resolved_id(private.enrichment_seed_uuid('dish-profile:'||current_setting('test.profile_key'))),
 private.enrichment_seed_uuid('dish-profile:'||current_setting('test.profile_key')),
 'The old profile ID no longer redirects to the independently supported preparation');
select is(private.dish_identity_for_item('document','third',0,0,'flint_pear_parcels','en'),current_setting('test.existing_dish')::uuid,
 'Independent documentary alias authorization and the preparation identity survive the split');
-- An initially profile-linked import is also reversible when another source
-- independently preserves the preparation without endorsing its profile.
set local role service_role;
select is(public.import_reviewed_dish_reference(jsonb_set(jsonb_set(pg_temp.reference_manifest('synthetic-direct',1),
 '{entries,0,profile_key}',to_jsonb(current_setting('test.profile_key'))),'{entries,0,aliases,0,text}','"sparrow parcel"'))->>'status','imported',
 'A direct scored reference creates a separately reversible preparation identity');
select is(public.import_reviewed_dish_reference(jsonb_set(pg_temp.reference_manifest('synthetic-direct-base',1,'synthetic-direct/synthetic-greens'),
 '{entries,0,aliases,0,text}','"sparrow parcel"'))->>'status','imported',
 'Another reference supports the preparation independently of the profile assertion');
reset role;
select set_config('test.direct_dish',(select dish_id::text from private.dish_reference_import_keys where reference='synthetic-direct'),true);
select isnt(current_setting('test.direct_dish')::uuid,private.enrichment_seed_uuid('dish-profile:'||current_setting('test.profile_key')),
 'The reviewed preparation and the existing scoring profile retain separate persistent IDs');
set local role service_role;
select is(public.import_reviewed_dish_reference(pg_temp.reference_manifest('synthetic-direct',2,null,false))->>'status','imported',
 'The original direct profile assertion is withdrawn');
reset role;
select is((select profile_key from private.dish_reference_identities where id=current_setting('test.direct_dish')::uuid),null::text,
 'Withdrawing a direct link does not attach an independently supported dish to the profile');
select is(private.dish_identity_for_item('document','direct-test',0,0,'sparrow parcel','en'),current_setting('test.direct_dish')::uuid,
 'The independently authorized preparation and its evidence survive direct-link withdrawal');
select is((select id from private.dish_reference_identities where profile_key=current_setting('test.profile_key') and status='active'),
 private.enrichment_seed_uuid('dish-profile:'||current_setting('test.profile_key')),
 'The previous scoring profile ID is restored after direct-link withdrawal');
select * from finish();
rollback;
