-- Catalog metadata only. Never invoke application functions or inspect the queue.
with app_functions as materialized (
  select n.nspname, p.proname,
    p.proname || '(' || oidvectortypes(p.proargtypes) || ')' as signature,
    pg_get_functiondef(p.oid) as definition,
    pg_get_userbyid(p.proowner) as owner,
    pg_catalog.has_function_privilege('authenticated', p.oid, 'execute') as member,
    pg_catalog.has_function_privilege('service_role', p.oid, 'execute') as worker,
    pg_catalog.has_function_privilege('anon', p.oid, 'execute') as anon
  from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid = p.pronamespace
  where n.nspname in ('public', 'private', 'capture_guard') and p.prokind = 'f'
),
-- Include triggers and table shapes. A valid RPC signature alone can't establish
-- whether the installed body still supports legacy receipts or deferred ADDs.
definitions as (
  select jsonb_build_array('function', nspname, proname, owner, member, anon, definition)::text as item
  from app_functions
  union all
  select jsonb_build_array('policy', schemaname, tablename, policyname, permissive, roles, cmd, qual, with_check)::text
  from pg_policies where schemaname in ('public', 'private')
  union all
  select jsonb_build_array('view', schemaname, viewname, definition)::text
  from pg_views where schemaname in ('public', 'private')
  union all
  select jsonb_build_array('trigger', n.nspname, c.relname, t.tgname, t.tgenabled, pg_get_triggerdef(t.oid))::text
  from pg_trigger t join pg_class c on c.oid = t.tgrelid join pg_namespace n on n.oid = c.relnamespace
  where n.nspname in ('public', 'private') and not t.tgisinternal
  union all
  select jsonb_build_array('column', n.nspname, c.relname, a.attname, format_type(a.atttypid, a.atttypmod),
    a.attnotnull, c.relrowsecurity)::text
  from pg_attribute a join pg_class c on c.oid = a.attrelid join pg_namespace n on n.oid = c.relnamespace
  where n.nspname in ('public', 'private') and c.relkind in ('r', 'v', 'm', 'p')
    and a.attnum > 0 and not a.attisdropped
),
dish_definitions as (
  select jsonb_build_array('constraint', c.relname, k.conname, pg_get_constraintdef(k.oid),
    k.convalidated, k.condeferrable, k.condeferred)::text as item
  from pg_constraint k join pg_class c on c.oid=k.conrelid join pg_namespace n on n.oid=c.relnamespace
  where n.nspname='private' and c.relname in ('dish_reference_identities','dish_reference_aliases','dish_reference_mappings','dish_reference_import_versions','dish_reference_import_heads','dish_reference_import_keys','dish_reference_import_entries','dish_reference_import_aliases','dish_reference_import_unresolved','dish_reference_import_profile_links','dish_reference_import_items','dish_reference_import_item_ownership')
  union all
  select jsonb_build_array('index', c.relname, i.relname, pg_get_indexdef(i.oid),
    x.indisvalid, x.indisready, x.indisunique)::text
  from pg_index x join pg_class c on c.oid=x.indrelid join pg_class i on i.oid=x.indexrelid
  join pg_namespace n on n.oid=c.relnamespace
  where n.nspname='private' and c.relname in ('dish_reference_identities','dish_reference_aliases','dish_reference_mappings','dish_reference_import_versions','dish_reference_import_heads','dish_reference_import_keys','dish_reference_import_entries','dish_reference_import_aliases','dish_reference_import_unresolved','dish_reference_import_profile_links','dish_reference_import_items','dish_reference_import_item_ownership')
),
-- Check effective grants, including inherited/PUBLIC and column-only grants.
-- Access to these private tables is reserved for security-definer routines.
dish_acl_roles as (
  select oid, rolname from pg_roles
  where rolname in ('anon','authenticated','service_role','powersync_role')
),
dish_acl_tables as (
  select c.oid, c.relname from pg_class c join pg_namespace n on n.oid=c.relnamespace
  where n.nspname='private' and c.relname in (
    'dish_reference_identities','dish_reference_aliases','dish_reference_mappings',
    'dish_reference_import_versions','dish_reference_import_heads','dish_reference_import_keys',
    'dish_reference_import_entries','dish_reference_import_aliases','dish_reference_import_unresolved','dish_reference_import_profile_links',
    'dish_reference_import_items','dish_reference_import_item_ownership')
    and c.relkind in ('r','p')
),
dish_acl_violations as (
  select r.rolname, t.relname, privilege.kind
  from dish_acl_roles r cross join dish_acl_tables t
  cross join unnest(array['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER']) privilege(kind)
  where pg_catalog.has_table_privilege(r.oid,t.oid,privilege.kind)
     or case when privilege.kind in ('SELECT','INSERT','UPDATE','REFERENCES')
       then pg_catalog.has_any_column_privilege(r.oid,t.oid,privilege.kind) else false end
),
published as (
  select t.tablename, jsonb_agg(a.col order by a.col) as cols
  from pg_publication_tables t join pg_publication p on t.pubname = p.pubname
  join pg_roles r on r.rolname = 'powersync_role'
  join pg_class c on c.oid = pg_catalog.to_regclass(format('public.%I', t.tablename))
  cross join lateral unnest(t.attnames) as a(col)
  where t.pubname = 'powersync' and t.schemaname = 'public' and t.rowfilter is null
    and p.pubinsert and p.pubupdate and p.pubdelete
    -- UPDATE and DELETE require a usable replica identity in the publication.
    and (
      (c.relreplident = 'f' and not exists (
        select 1 from pg_attribute k where k.attrelid = c.oid and k.attnum > 0
          and not k.attisdropped and k.attgenerated = '' and k.attname <> all(t.attnames)
      ))
      or exists (
        select 1 from pg_index i
        where i.indrelid = c.oid and i.indisvalid and i.indisready and i.indislive
          and ((c.relreplident = 'd' and i.indisprimary) or (c.relreplident = 'i' and i.indisreplident))
          and not exists (
            select 1 from unnest(i.indkey) with ordinality as key(num, pos)
            join pg_attribute k on k.attrelid = c.oid and k.attnum = key.num
            where key.pos <= i.indnkeyatts and k.attname <> all(t.attnames)
          )
      )
    )
    and pg_catalog.has_schema_privilege(r.oid, 'public', 'usage')
    and pg_catalog.has_column_privilege(r.oid, format('public.%I', t.tablename), a.col::text, 'select')
  group by t.tablename
)
select
  (select jsonb_agg(version order by version) from supabase_migrations.schema_migrations) as migrations,
  (select jsonb_object_agg(e.extname, n.nspname || '/' || e.extversion)
    from pg_extension e join pg_namespace n on n.oid = e.extnamespace) as extensions,
  (select jsonb_agg(signature order by signature) from app_functions
    where nspname = 'public' and member and not anon
      and pg_catalog.has_schema_privilege('authenticated', 'public', 'usage')) as routines,
  (select jsonb_agg(signature order by signature) from app_functions
    where nspname = 'public' and worker and not anon
      and pg_catalog.has_schema_privilege('service_role', 'public', 'usage')) as "workerRoutines",
  (select encode(sha256(convert_to(string_agg(item, E'\n' order by item collate "C"), 'UTF8')), 'hex')
    from definitions) as "definitionHash",
  (select encode(sha256(convert_to(coalesce(string_agg(item, E'\n' order by item collate "C"),''), 'UTF8')), 'hex')
    from dish_definitions) as "dishDefinitionHash",
  jsonb_build_object(
    'roles', coalesce((select jsonb_agg(rolname order by rolname) from dish_acl_roles), '[]'::jsonb),
    'tables', coalesce((select jsonb_agg(relname order by relname) from dish_acl_tables), '[]'::jsonb),
    'violations', coalesce((select jsonb_agg(jsonb_build_array(rolname,relname,kind)
      order by rolname,relname,kind) from dish_acl_violations), '[]'::jsonb)
  ) as "dishReferenceAcl",
  (select jsonb_object_agg(tablename, cols) from published) as published,
  exists (
    select 1 from pg_replication_slots s join pg_stat_replication a on a.pid = s.active_pid
    join pg_roles r on r.oid = a.usesysid
    where s.database = current_database() and s.plugin = 'pgoutput' and s.active
      and r.rolname = 'powersync_role' and r.rolreplication and r.rolbypassrls and r.rolcanlogin
      and s.wal_status in ('reserved', 'extended')
  ) as "replicationActive";
