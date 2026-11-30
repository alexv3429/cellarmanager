-- Read-only Gate 5 schema/permission/runtime snapshot. This query returns no
-- household identities, wines, profiles, credentials or drinking dates.
-- Run with the linked project only after verifying its identity; repeat it
-- after deployment and compare the two outputs. It never changes the switch.
with required(name, signature, service_only) as (
  values
    ('reader', 'public.get_wine_maturity(uuid)', false),
    ('profile_import', 'public.import_drinking_window_profile_exchange(jsonb)', false),
    ('producer_preview', 'public.preview_drinking_window_profile_exchange(uuid,uuid,jsonb)', false),
    ('place_preview', 'public.preview_drinking_window_place_profile_exchange(uuid,uuid)', false),
    ('producer_stage', 'public.stage_drinking_window_profile_exchange(uuid,uuid,text,text,boolean,jsonb)', false),
    ('place_stage', 'public.stage_drinking_window_place_profile_exchange(uuid,uuid,text,text,boolean)', false),
    ('workspace', 'public.get_drinking_window_release_workspace()', false),
    ('copy_version', 'public.create_drinking_window_working_draft(uuid)', false),
    ('publish', 'public.publish_reviewed_drinking_window_draft(uuid)', false),
    ('emergency_switch', 'public.set_drinking_window_reference_enabled(boolean,uuid,text)', true)
), functions as (
  select required.*, to_regprocedure(signature) as oid from required
), report as (
  select coalesce(jsonb_agg(jsonb_build_object(
    'name', name,
    'exists', oid is not null,
    'security_definer', coalesce((select prosecdef from pg_catalog.pg_proc where pg_proc.oid=functions.oid), false),
    'anon_execute', coalesce(has_function_privilege('anon', oid, 'EXECUTE'), false),
    'authenticated_execute', coalesce(has_function_privilege('authenticated', oid, 'EXECUTE'), false),
    'service_execute', coalesce(has_function_privilege('service_role', oid, 'EXECUTE'), false),
    'service_only_expected', service_only
  ) order by name), '[]'::jsonb) as items from functions
)
select jsonb_build_object(
  'applied_recovery_migration', exists (
    select 1 from supabase_migrations.schema_migrations where version='20261129120000'
  ),
  'workspace_mentions_previous_versions', coalesce((
    select position('superseded' in pg_catalog.pg_get_functiondef(oid)) > 0
    from functions where name='workspace' and oid is not null
  ), false),
  'copy_mentions_previous_versions', coalesce((
    select position('superseded' in pg_catalog.pg_get_functiondef(oid)) > 0
    from functions where name='copy_version' and oid is not null
  ), false),
  'runtime_enabled', (select enabled from private.drinking_window_runtime_switch where singleton),
  'active_version_number', (select version_number from public.drinking_window_reference_versions where status='active'),
  'functions', report.items
) as gate5_preflight from report;
