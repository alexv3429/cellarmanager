begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select no_plan();
insert into auth.users(id,email) values
 ('fb995500-0000-4000-8000-000000000001','refresh-curator@example.test'),
 ('fb995500-0000-4000-8000-000000000002','refresh-observer@example.test');
insert into public.enrichment_curator_eligibilities(user_id,display_name,profile_scopes,rationale,granted_by)
 values('fb995500-0000-4000-8000-000000000001','Curator',array['drinking-window'],'Synthetic refresh test.','database-test');
set local request.jwt.claim.sub='fb995500-0000-4000-8000-000000000001';
select set_config('test.authorized',(public.import_drinking_window_profile_exchange($json$
 {"format":"cellarmanager.producer_research","schema_version":"1.1.0","dataset_version":"1.0.0",
 "scope":"producer_independent_of_any_household","status":"draft_for_curator_review","language":"fr",
 "import_policy":{"no_direct_production_publication":true,"review_required":true},
 "producer":{"name":"Synthetic Authorized Estate","country":"France","region":"Synthetic Refresh Region",
 "general_style":"A synthetic authorized style.","source_ids":["source"]},"cuvees":[],"exact_release_calibrations":[],
 "sources":[{"id":"source","title":"Synthetic reference","url":"https://example.test/refresh"}]}
 $json$::jsonb)->>'id'),true);
select set_config('test.private',(public.import_drinking_window_profile_exchange($json$
 {"format":"cellarmanager.producer_research","schema_version":"1.1.0","dataset_version":"1.0.0",
 "scope":"producer_independent_of_any_household","status":"draft_for_curator_review","language":"fr",
 "import_policy":{"no_direct_production_publication":true,"review_required":true},
 "producer":{"name":"Synthetic Private Estate","country":"France","region":"Synthetic Refresh Region"},
 "cuvees":[],"exact_release_calibrations":[],
 "sources":[{"id":"source","title":"Synthetic reference","url":"https://example.test/private"}]}
 $json$::jsonb)->>'id'),true);
insert into private.common_library_owned_editorial_profiles(exchange_id,document_sha256,authorized_by)
 select id,document_sha256,'fb995500-0000-4000-8000-000000000001' from private.drinking_window_profile_exchanges
 where id=current_setting('test.authorized')::uuid;
select set_config('test.review_count',(select count(*)::text from public.drinking_window_reference_reviews),true);
select set_config('test.publication_count',(select count(*)::text from private.drinking_window_publications),true);
set local request.jwt.claim.sub='fb995500-0000-4000-8000-000000000002';
select is((private.refresh_authorized_editorial_profiles(1)->>'processed')::integer,1,
 'The server reuses the saved authorization without an interactive curator');
select is(auth.uid(),'fb995500-0000-4000-8000-000000000002'::uuid,'The caller context is restored');
select is((select count(*)::integer from public.wine_reference_producers where canonical_name='Synthetic Authorized Estate'),1,
 'The authorized profile is integrated into the canonical graph');
select is((select count(*)::integer from public.wine_reference_producers where canonical_name='Synthetic Private Estate'),0,
 'A private, unapproved profile is not processed');
select is((select outcome from private.common_library_authorized_refresh_progress where exchange_id=current_setting('test.authorized')::uuid),
 'done','The automatic execution is recorded separately');
select is((select count(*)::integer from private.common_library_profile_identity_decisions where exchange_id=current_setting('test.authorized')::uuid),0,
 'The automatic execution does not fabricate an identity review');
select is((select count(*)::text from public.drinking_window_reference_reviews),current_setting('test.review_count'),
 'The automatic execution creates no review decision');
select is((select count(*)::text from private.drinking_window_publications),current_setting('test.publication_count'),
 'The automatic execution publishes no reference version');
select set_config('test.fact_count',(select count(*)::text from private.common_library_editorial_shares
 where exchange_id=current_setting('test.authorized')::uuid),true);
select is((private.refresh_authorized_editorial_profiles(1)->>'processed')::integer,0,'Re-running the same generation does nothing');
select ok(not has_function_privilege('authenticated','private.refresh_authorized_editorial_profiles(integer)','execute')
 and not has_table_privilege('authenticated','private.common_library_authorized_refresh_progress','select'),
 'Ordinary users cannot invoke the job or read its operational records');
select ok(exists(select 1 from cron.job where jobname='cellarmanager-library-authorized-refresh'
 and schedule='* * * * *' and active),'The existing PostgreSQL scheduler runs the automatic refresh');
select set_config('test.generation',private.common_library_processing_generation(),true);
alter function private.common_library_best_place(text,text,uuid) cost 101;
select isnt(private.common_library_processing_generation(),current_setting('test.generation'),
 'A change to the matching mechanism changes the processing generation');
update public.enrichment_curator_eligibilities set eligibility_status='suspended',revoked_at=now()
 where user_id='fb995500-0000-4000-8000-000000000001';
select is((private.refresh_authorized_editorial_profiles(1)->>'errors')::integer,1,
 'A suspended authorization cannot be used by the automatic job');
update public.enrichment_curator_eligibilities set eligibility_status='active',revoked_at=null
 where user_id='fb995500-0000-4000-8000-000000000001';
select is((private.refresh_authorized_editorial_profiles(1)->>'processed')::integer,1,
 'A mechanism change makes the profile eligible again once its authorization is active');
select is((select count(*)::integer from private.common_library_authorized_refresh_progress
 where exchange_id=current_setting('test.authorized')::uuid),2,
 'Automatic processing retains its earlier generation history');
select is((select count(*)::integer from public.wine_reference_producers where canonical_name='Synthetic Authorized Estate'),1,
 'Automatic refresh does not duplicate canonical identities');
select is((select count(*)::text from private.common_library_editorial_shares
 where exchange_id=current_setting('test.authorized')::uuid),current_setting('test.fact_count'),
 'Automatic refresh does not duplicate previously shared facts');
update private.common_library_owned_editorial_profiles set document_sha256=repeat('a',64)
 where exchange_id=current_setting('test.authorized')::uuid;
select is((private.refresh_authorized_editorial_profiles(1)->>'errors')::integer,1,
 'An authorization whose fingerprint differs is not reused');
select is((select last_error_code from private.common_library_authorized_refresh_progress where exchange_id=current_setting('test.authorized')::uuid
 and processing_generation=private.common_library_processing_generation() and document_sha256=repeat('a',64)),
 '23514','Fingerprint mismatch is recorded without exposing document content');
select is((select count(*)::integer from public.wine_reference_producers where canonical_name='Synthetic Private Estate'),0,
 'The unapproved profile remains private after refresh and retry');
select * from finish();
rollback;
