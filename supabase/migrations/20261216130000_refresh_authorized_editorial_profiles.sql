begin;

-- Operational progress only: canonical identities and authorization remain in
-- the existing reference graph and owned-profile table. A run is not an
-- editorial review, a new ownership attestation, or a publication.
create table private.common_library_authorized_refresh_progress (
  exchange_id uuid not null references private.drinking_window_profile_exchanges(id),
  document_sha256 text not null check (document_sha256 ~ '^[0-9a-f]{64}$'),
  authorization_actor uuid not null references auth.users(id),
  processing_generation text not null check (processing_generation ~ '^[0-9a-f]{64}$'),
  execution_mode text not null default 'automatic' check (execution_mode='automatic'),
  outcome text not null check (outcome in ('done','error')),
  attempts integer not null check (attempts between 1 and 3),
  last_error_code text,
  last_result jsonb,
  processed_at timestamptz not null default now(),
  primary key(exchange_id,processing_generation,document_sha256,authorization_actor)
);
revoke all on private.common_library_authorized_refresh_progress
  from public,anon,authenticated,powersync_role,service_role;

-- Automatically notice changes to the existing preparation and identity
-- mechanisms. A changed function definition invalidates only processing
-- progress, never the owner's stored authorization or the underlying data.
create function private.common_library_processing_generation()
returns text language sql stable security definer set search_path='' as $$
  select encode(extensions.digest(convert_to(coalesce(string_agg(
    n.nspname||'.'||p.proname||'('||pg_get_function_identity_arguments(p.oid)||'):'||pg_get_functiondef(p.oid),
    E'\n' order by n.nspname,p.proname,pg_get_function_identity_arguments(p.oid)),''),'UTF8'),'sha256'),'hex')
  from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid=p.pronamespace
  where p.prokind='f' and (
    (n.nspname='private' and p.proname in (
      'common_library_intake_profile_identities','common_library_intake_place',
      'common_library_effective_profile_mappings','common_library_effective_profile_mappings_pre_intake',
      'common_library_best_product','common_library_best_place','common_library_identity_text',
      'common_library_identity_name_score','share_owned_editorial_profiles_before_canonical_intake',
      'reviewed_common_library_place_mapping','drinking_window_profile_identity_plan'))
    or (n.nspname='public' and (p.proname like 'preview_common_library_%'
      or p.proname like 'stage_common_library_%' or p.proname in (
        'get_reviewed_profile_identity_mappings','prepare_knowledge_library_profile_facts',
        'share_owned_editorial_profiles','preview_drinking_window_profile_exchange',
        'preview_drinking_window_place_profile_exchange'))));
$$;
revoke all on function private.common_library_processing_generation()
  from public,anon,authenticated,powersync_role,service_role;

-- Only the database owner / existing scheduler can invoke this server job.
-- Each item must already have an ownership authorization for the unchanged
-- document. The original authorizer is used solely as the existing APIs'
-- authorization context, and the private progress record explicitly denotes
-- the automatic execution. No curator approval or source review is invented.
create function private.refresh_authorized_editorial_profiles(p_limit integer default 1)
returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare v_generation text; v_item record; v_result jsonb; v_done integer:=0; v_errors integer:=0;
  v_old_sub text:=coalesce(current_setting('request.jwt.claim.sub',true),''); v_code text;
begin
  if p_limit is null or p_limit not between 1 and 5 then
    raise exception using errcode='22023',message='Choose a batch size between 1 and 5';
  end if;
  if not pg_try_advisory_xact_lock(927412,3) then
    return jsonb_build_object('busy',true,'processed',0,'errors',0);
  end if;
  v_generation:=private.common_library_processing_generation();
  for v_item in
    select o.exchange_id,o.document_sha256,o.authorized_by,e.document_sha256 as actual_sha
    from private.common_library_owned_editorial_profiles o
    join private.drinking_window_profile_exchanges e on e.id=o.exchange_id
    left join private.common_library_authorized_refresh_progress p on p.exchange_id=o.exchange_id
      and p.processing_generation=v_generation and p.document_sha256=o.document_sha256
      and p.authorization_actor=o.authorized_by
    where p.exchange_id is null or (p.outcome='error' and p.attempts<3)
    order by case e.profile_kind when 'region' then 0 when 'appellation' then 1 else 2 end,o.exchange_id
    limit p_limit for update of o skip locked
  loop
    begin
      if v_item.document_sha256 is distinct from v_item.actual_sha then
        raise exception using errcode='23514',message='Stored authorization does not match the profile';
      end if;
      perform private.require_enrichment_curator(v_item.authorized_by,'drinking-window');
      perform set_config('request.jwt.claim.sub',v_item.authorized_by::text,true);
      v_result:=public.share_owned_editorial_profiles(array[v_item.exchange_id],true);
      insert into private.common_library_authorized_refresh_progress(
        exchange_id,document_sha256,authorization_actor,processing_generation,outcome,attempts,last_result)
      values(v_item.exchange_id,v_item.document_sha256,v_item.authorized_by,v_generation,'done',1,v_result)
      on conflict(exchange_id,processing_generation,document_sha256,authorization_actor) do update set
        outcome='done',attempts=1,last_error_code=null,last_result=excluded.last_result,processed_at=now();
      v_done:=v_done+1;
    exception when others then
      get stacked diagnostics v_code=returned_sqlstate;
      insert into private.common_library_authorized_refresh_progress(
        exchange_id,document_sha256,authorization_actor,processing_generation,outcome,attempts,last_error_code)
      values(v_item.exchange_id,v_item.document_sha256,v_item.authorized_by,v_generation,'error',1,v_code)
      on conflict(exchange_id,processing_generation,document_sha256,authorization_actor) do update set
        attempts=least(3,private.common_library_authorized_refresh_progress.attempts+1),
        outcome='error',last_error_code=excluded.last_error_code,
        last_result=null,processed_at=now();
      v_errors:=v_errors+1;
    end;
    perform set_config('request.jwt.claim.sub',v_old_sub,true);
  end loop;
  return jsonb_build_object('busy',false,'processed',v_done,'errors',v_errors,
    'generation',v_generation,'automatic',true,'reviewed',false,'published',false);
end;
$$;
revoke all on function private.refresh_authorized_editorial_profiles(integer)
  from public,anon,authenticated,powersync_role,service_role;

-- Use the existing PostgreSQL scheduler, with a bounded transaction. If a
-- later deployment changes preparation functions, the generation changes and
-- previously authorized profiles become eligible again without user action.
do $$
begin
  if exists(select 1 from pg_catalog.pg_extension where extname='pg_cron') then
    perform cron.schedule('cellarmanager-library-authorized-refresh','* * * * *',
      'select private.refresh_authorized_editorial_profiles(1)');
  else
    raise exception 'The existing PostgreSQL scheduler is required for automatic library refresh';
  end if;
end;
$$;

commit;
