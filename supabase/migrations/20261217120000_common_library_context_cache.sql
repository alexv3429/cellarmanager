begin;

-- A derived cache, not another reference catalogue. Values remain private to
-- the household and are discarded logically as soon as an input changes.
create table private.common_library_cache_generation (
  singleton boolean primary key default true check (singleton),
  generation bigint not null default 1
);
insert into private.common_library_cache_generation(singleton) values (true);

create table private.common_library_household_generation (
  household_id uuid primary key,
  generation bigint not null default 1
);

create table private.common_library_wine_cache (
  wine_id uuid primary key references public.wines(id) on delete cascade,
  household_id uuid not null,
  common_generation bigint not null,
  household_generation bigint not null,
  schema_generation text not null,
  valid_before date not null,
  wine_input jsonb not null,
  context jsonb not null,
  identity jsonb not null,
  pairing_traits jsonb not null,
  pairing_snapshot text not null check (pairing_snapshot ~ '^[0-9a-f]{64}$'),
  editorial_window jsonb,
  service_guidance jsonb not null,
  pairing_guidance jsonb not null,
  calculated_at timestamptz not null default now()
);
create table private.common_library_cache_failures (
  wine_id uuid primary key references public.wines(id) on delete cascade,
  common_generation bigint not null,
  household_generation bigint not null,
  schema_generation text not null,
  valid_on date not null,
  wine_input jsonb not null,
  attempts integer not null check (attempts between 1 and 3),
  error_code text not null,
  attempted_at timestamptz not null default now()
);
revoke all on private.common_library_cache_generation,
  private.common_library_household_generation,private.common_library_wine_cache,
  private.common_library_cache_failures
  from public,anon,authenticated,powersync_role,service_role;

create function private.invalidate_common_library_cache()
returns trigger language plpgsql security definer set search_path='' as $$
begin
  update private.common_library_cache_generation set generation=generation+1 where singleton;
  return null;
end;
$$;

create function private.invalidate_household_library_cache()
returns trigger language plpgsql security definer set search_path='' as $$
declare v_old uuid; v_new uuid;
begin
  if tg_op in ('UPDATE','DELETE') then v_old:=old.household_id; end if;
  if tg_op in ('UPDATE','INSERT') then v_new:=new.household_id; end if;
  if v_old is not null then
    insert into private.common_library_household_generation(household_id,generation) values(v_old,1)
    on conflict(household_id) do update set generation=private.common_library_household_generation.generation+1;
  end if;
  if v_new is not null and v_new is distinct from v_old then
    insert into private.common_library_household_generation(household_id,generation) values(v_new,1)
    on conflict(household_id) do update set generation=private.common_library_household_generation.generation+1;
  end if;
  return null;
end;
$$;

-- A wine's own identity inputs can be checked directly on read. Only a wine
-- carrying a confirmed personal decision can additionally affect sibling
-- wines, in which case that household's shared snapshot generation changes.
create function private.common_library_wine_input(p_wine public.wines)
returns jsonb language sql immutable set search_path='' as $$
  select jsonb_build_array(p_wine.household_id,p_wine.producer,p_wine.cuvee,p_wine.vintage,p_wine.color,
    p_wine.appellation,p_wine.area,p_wine.format_ml,p_wine.classification,
    p_wine.wine_reference_type,p_wine.wine_reference_id,p_wine.merged_into_wine_id);
$$;
create function private.invalidate_confirmed_sibling_library_cache()
returns trigger language plpgsql security definer set search_path='' as $$
begin
  if private.common_library_wine_input(old) is distinct from private.common_library_wine_input(new)
    and (exists(select 1 from private.household_wine_identity_decisions d where d.wine_id=old.id and d.action='link')
      or exists(select 1 from public.wine_reference_match_decisions d where d.wine_id=old.id and d.decision='confirmed')) then
    insert into private.common_library_household_generation(household_id,generation) values(old.household_id,1)
    on conflict(household_id) do update set generation=private.common_library_household_generation.generation+1;
    if new.household_id is distinct from old.household_id then
      insert into private.common_library_household_generation(household_id,generation) values(new.household_id,1)
      on conflict(household_id) do update set generation=private.common_library_household_generation.generation+1;
    end if;
  end if;
  return null;
end;
$$;
revoke all on function private.invalidate_common_library_cache(),private.invalidate_household_library_cache()
  from public,anon,authenticated,powersync_role,service_role;
revoke all on function private.common_library_wine_input(public.wines),private.invalidate_confirmed_sibling_library_cache()
  from public,anon,authenticated,powersync_role,service_role;

-- Invalidation includes identity relationships, published and shared material,
-- and the sources/rights on which reuse depends. Source policies may also
-- change merely because the date changes, hence the cache's validity boundary.
do $$
declare v_table text;
begin
  foreach v_table in array array[
    'public.enrichment_places','public.enrichment_place_aliases',
    'public.wine_reference_entities','public.wine_reference_producers','public.wine_reference_products',
    'public.wine_reference_releases','public.wine_reference_packages','public.wine_reference_aliases',
    'public.wine_reference_supersessions','private.drinking_window_reviewed_release_anchors',
    'public.drinking_window_reference_versions','public.drinking_window_reference_rows',
    'public.drinking_window_ageing_groups','public.drinking_window_ageing_group_memberships',
    'private.drinking_window_version_members','private.drinking_window_version_lineage',
    'private.common_library_editorial_shares','private.common_library_editorial_window_shares',
    'private.common_library_editorial_workspace',
    'private.drinking_window_profile_exchanges','public.common_library_fact_revisions',
    'public.common_library_structure_facts','public.common_library_structure_details',
    'public.common_library_structure_aromas','public.common_library_grape_facts',
    'public.common_library_narrative_facts','public.common_library_fact_evidence',
    'private.common_library_fact_version_members','private.common_library_fact_member_hashes',
    'private.common_library_fact_source_assessments',
    'public.enrichment_evidence','public.enrichment_sources','public.enrichment_source_policies'
  ] loop
    if to_regclass(v_table) is null then raise exception 'Missing cache dependency: %',v_table; end if;
    execute format('create trigger common_library_cache_invalidation after insert or update or delete or truncate on %s for each statement execute function private.invalidate_common_library_cache()',v_table);
  end loop;
  foreach v_table in array array[
    'public.wine_reference_household_producer_preferences',
    'public.wine_reference_match_decisions','private.household_region_identity_links',
    'private.household_appellation_identity_links','private.household_place_identity_decisions',
    'private.household_cuvee_identity_links','private.household_cuvee_identity_decisions',
    'private.household_wine_identity_decisions','private.household_wine_ageing_choices'
  ] loop
    if to_regclass(v_table) is null then raise exception 'Missing household cache dependency: %',v_table; end if;
    execute format('create trigger common_library_household_cache_invalidation after insert or update or delete on %s for each row execute function private.invalidate_household_library_cache()',v_table);
    execute format('create trigger common_library_cache_truncate after truncate on %s for each statement execute function private.invalidate_common_library_cache()',v_table);
  end loop;
  create trigger common_library_wine_identity_invalidation after update on public.wines
    for each row execute function private.invalidate_confirmed_sibling_library_cache();
  create trigger common_library_cache_truncate after truncate on public.wines
    for each statement execute function private.invalidate_common_library_cache();
end;
$$;

create function private.common_library_cached_wine(p_wine uuid)
returns setof private.common_library_wine_cache
language sql stable security definer set search_path='' as $$
  select c.* from private.common_library_wine_cache c
  join public.wines w on w.id=c.wine_id
  join private.common_library_cache_generation g on g.singleton and g.generation=c.common_generation
  left join private.common_library_household_generation h on h.household_id=c.household_id
  where c.wine_id=p_wine and c.wine_input=private.common_library_wine_input(w)
    and c.household_generation=coalesce(h.generation,0) and current_date<c.valid_before
    and c.schema_generation=coalesce((select max(version) from supabase_migrations.schema_migrations),'');
$$;
revoke all on function private.common_library_cached_wine(uuid)
  from public,anon,authenticated,powersync_role,service_role;

-- Store one compact digest instead of duplicating the full list of approved
-- structure revisions for every wine. The input lists are generated and
-- validated by the existing server-side scorer, never by a client.
create function private.common_library_pairing_snapshot(p_shared text[],p_published text[])
returns text language sql immutable set search_path='' as $$
  select encode(extensions.digest(convert_to(jsonb_build_array(p_shared,p_published)::text,'UTF8'),'sha256'),'hex');
$$;
revoke all on function private.common_library_pairing_snapshot(text[],text[])
  from public,anon,authenticated,powersync_role,service_role;

-- Keep the existing evaluators as the fallback and use their exact output to
-- populate the cache; an absent or stale cache never changes the answer.
do $$
declare d text; needle text;
begin
  select pg_get_functiondef('private.drinking_window_wine_context(uuid)'::regprocedure) into d;
  needle:='private.drinking_window_wine_context(p_wine_id uuid)';
  if position(needle in d)=0 then raise exception 'Unexpected context signature'; end if;
  execute replace(d,needle,'private.drinking_window_wine_context_uncached(p_wine_id uuid)');

  select pg_get_functiondef('public.get_wine_editorial_identity(uuid)'::regprocedure) into d;
  needle:='public.get_wine_editorial_identity(p_wine_id uuid)';
  if position(needle in d)=0 then raise exception 'Unexpected identity signature'; end if;
  execute replace(d,needle,'private.get_wine_editorial_identity_uncached(p_wine_id uuid)');
  needle:='  perform private.require_household_member(v_wine.household_id);';
  if position(needle in d)=0 then raise exception 'Unexpected identity authorization'; end if;
  execute replace(d,needle,needle||$add$
  select c.identity into v_context from private.common_library_cached_wine(p_wine_id) c;
  if found then return v_context; end if;$add$);

  select pg_get_functiondef('private.common_library_pairing_traits_prevalidated(uuid,jsonb,text[],text[],jsonb,boolean,text[])'::regprocedure) into d;
  needle:='  perform private.require_household_member(v_wine.household_id);';
  if position(needle in d)=0 then raise exception 'Unexpected pairing authorization'; end if;
  execute replace(d,needle,needle||$add$
  select c.pairing_traits into v_result from private.common_library_cached_wine(p_wine) c
    where c.pairing_snapshot=private.common_library_pairing_snapshot(p_shared,p_published);
  if found then return p_legacy || v_result; end if;$add$);

  select pg_get_functiondef('private.common_library_effective_pairing_traits(uuid,jsonb)'::regprocedure) into d;
  needle:='  perform private.require_household_member(v_wine.household_id);';
  if position(needle in d)=0 then raise exception 'Unexpected pairing reader authorization'; end if;
  execute replace(d,needle,needle||$add$
  select c.pairing_traits into v_result from private.common_library_cached_wine(p_wine) c;
  if found then return p_legacy || v_result; end if;$add$);

  -- Stable ordering makes the validated request snapshot comparable to the
  -- worker snapshot without accepting client-supplied evidence.
  select pg_get_functiondef('public.get_pairing_suggestions_v1(uuid,text,jsonb,text[],text,integer)'::regprocedure) into d;
  needle:=$old$array_agg(s.revision_id::text||':'||s.exchange_id::text)$old$;
  if position(needle in d)=0 then raise exception 'Unexpected shared pairing snapshot'; end if;
  d:=replace(d,needle,$new$array_agg(s.revision_id::text||':'||s.exchange_id::text order by s.revision_id,s.exchange_id)$new$);
  needle:=$old$array_agg(m.revision_id::text||':'||m.version_id::text)$old$;
  if position(needle in d)=0 then raise exception 'Unexpected published pairing snapshot'; end if;
  execute replace(d,needle,$new$array_agg(m.revision_id::text||':'||m.version_id::text order by m.revision_id,m.version_id)$new$);

  select pg_get_functiondef('private.common_library_editorial_guidance(uuid,text)'::regprocedure) into d;
  needle:='private.common_library_editorial_guidance(p_wine uuid, p_category text)';
  if position(needle in d)=0 then raise exception 'Unexpected guidance signature'; end if;
  execute replace(d,needle,'private.common_library_editorial_guidance_uncached(p_wine uuid, p_category text)');
  needle:='  perform private.require_household_member(v_wine.household_id);';
  if position(needle in d)=0 then raise exception 'Unexpected guidance authorization'; end if;
  execute replace(d,needle,needle||$add$
  select case when p_category='service' then c.service_guidance else c.pairing_guidance end
    into v_result from private.common_library_cached_wine(p_wine) c;
  if found then return v_result; end if;$add$);

  select pg_get_functiondef('private.common_library_editorial_window_with_context(uuid,jsonb)'::regprocedure) into d;
  needle:='  v_context:=p_context;';
  if position(needle in d)=0 then raise exception 'Unexpected editorial window context'; end if;
  execute replace(d,needle,needle||$add$
  select c.editorial_window into v_result from private.common_library_cached_wine(p_wine_id) c
    where c.context=p_context;
  if found then return v_result; end if;$add$);

  select pg_get_functiondef('private.common_library_editorial_window_for_wine(uuid)'::regprocedure) into d;
  needle:='  v_context:=private.drinking_window_wine_context(p_wine_id);';
  if position(needle in d)=0 then raise exception 'Unexpected wine editorial window'; end if;
  execute replace(d,needle,needle||$add$
  select c.editorial_window into v_result from private.common_library_cached_wine(p_wine_id) c
    where c.context=v_context;
  if found then return v_result; end if;$add$);
end;
$$;

create or replace function private.drinking_window_wine_context(p_wine_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_context jsonb;
begin
  select c.context into v_context from private.common_library_cached_wine(p_wine_id) c;
  if found then return v_context; end if;
  return private.drinking_window_wine_context_uncached(p_wine_id);
end;
$$;
revoke all on function private.drinking_window_wine_context_uncached(uuid),
  private.get_wine_editorial_identity_uncached(uuid),private.common_library_editorial_guidance_uncached(uuid,text)
  from public,anon,authenticated,powersync_role,service_role;

-- Purely geographic memberships can overlap within a regional window. The
-- deeper place is more specific, just as it already is for appellations.
-- Mixed/non-place groups and equal-depth contradictory windows stay ambiguous.
do $$
declare d text; needle text;
begin
  select pg_get_functiondef('private.common_library_authorized_window_match(uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,integer,uuid)'::regprocedure) into d;
  needle:=$old$r.scope in ('appellation','producer_appellation') and r.ageing_group_id is not null$old$;
  if position(needle in d)=0 then raise exception 'Unexpected geographic window ranking'; end if;
  execute replace(d,needle,$new$r.scope in ('appellation','producer_appellation','region','producer_region') and r.ageing_group_id is not null$new$);
end;
$$;

-- A confirmed cuvée mapping may apply across vintages and formats; only reuse
-- a specific release when those fields also agree. Contradictory remembered
-- products continue to prevent an automatic link.
do $$
declare d text; needle text;
begin
  select pg_get_functiondef('private.drinking_window_wine_reference_lineage(public.wines)'::regprocedure) into d;
  needle:=$old$case when sibling.wine_reference_type='release' then r.id end release_id$old$;
  if position(needle in d)=0 then raise exception 'Unexpected remembered release'; end if;
  d:=replace(d,needle,$new$case when sibling.wine_reference_type='release'
      and (sibling.vintage is not distinct from p_wine.vintage) and (sibling.format_ml=p_wine.format_ml)
      then r.id end release_id$new$);
  needle:=$old$      and sibling.vintage is not distinct from p_wine.vintage and sibling.format_ml=p_wine.format_ml$old$;
  if position(needle in d)=0 then raise exception 'Unexpected remembered wine constraints'; end if;
  execute replace(d,needle,'');
end;
$$;

-- Compute only for an existing household member, without granting cache or
-- worker access to clients. A bounded job leaves stale entries unused until
-- refreshed; calculations, private preferences and published rows are intact.
create function private.refresh_common_library_wine_cache(p_limit integer default 20)
returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare v_item record; v_context jsonb; v_identity jsonb;
  v_traits jsonb; v_window jsonb; v_service jsonb; v_pairing jsonb; v_count integer:=0;
  v_errors integer:=0; v_code text;
  v_shared text[]; v_published text[]; v_pairing_snapshot text;
  v_valid_before date;
  v_schema_generation text;
  v_old_sub text:=coalesce(current_setting('request.jwt.claim.sub',true),'');
  v_started timestamptz:=clock_timestamp();
begin
  if p_limit is null or p_limit not between 1 and 100 then
    raise exception using errcode='22023',message='Choose a batch size between 1 and 100';
  end if;
  if not pg_try_advisory_xact_lock(927412,4) then return jsonb_build_object('busy',true,'processed',0); end if;
  select coalesce(max(version),'') into v_schema_generation from supabase_migrations.schema_migrations;
  -- Source rights may start or expire without a row update. Reuse a snapshot
  -- until the next such boundary, rather than recalculating it every day.
  select least(
    coalesce(min(effective_from) filter(where effective_from>current_date),'infinity'::date),
    coalesce(min(effective_to+1) filter(where effective_to>=current_date),'infinity'::date))
    into v_valid_before from public.enrichment_source_policies;
  -- The scorer validates these exact immutable revisions once per request.
  -- Cache entries are only usable with the same validated inputs.
  select coalesce(array_agg(s.revision_id::text||':'||s.exchange_id::text order by s.revision_id,s.exchange_id),'{}'::text[]) into v_shared
    from private.common_library_editorial_shares s join public.common_library_fact_revisions r on r.id=s.revision_id
    where r.fact_family='structure' and s.content_sha256=private.common_library_fact_review_fingerprint(r.id);
  select coalesce(array_agg(m.revision_id::text||':'||m.version_id::text order by m.revision_id,m.version_id),'{}'::text[]) into v_published
    from private.common_library_fact_version_members m
    join public.drinking_window_reference_versions v on v.id=m.version_id and v.status='active'
    join public.common_library_fact_revisions r on r.id=m.revision_id and r.fact_family='structure'
    join private.common_library_fact_member_hashes h on h.version_id=m.version_id and h.revision_id=m.revision_id
    where h.subject_sha256=private.common_library_fact_review_fingerprint(r.id)
      and jsonb_build_object('kind',h.profile_kind,'id',h.profile_id)=private.common_library_fact_profile(r.id)
      and private.common_library_fact_has_reusable_support(r.id);
  v_pairing_snapshot:=private.common_library_pairing_snapshot(v_shared,v_published);
  for v_item in
    select w.id,w.household_id,private.common_library_wine_input(w) wine_input,member.user_id,g.generation common_generation,
      coalesce(h.generation,0) household_generation
    from public.wines w cross join private.common_library_cache_generation g
    left join private.common_library_household_generation h on h.household_id=w.household_id
    left join private.common_library_wine_cache c on c.wine_id=w.id
    cross join lateral (select hm.user_id from public.household_members hm where hm.household_id=w.household_id
      order by (hm.role='owner') desc,hm.created_at,hm.id limit 1) member
    where g.singleton and w.merged_into_wine_id is null and
      (c.wine_id is null or c.household_id<>w.household_id or c.common_generation<>g.generation
       or c.household_generation<>coalesce(h.generation,0) or c.valid_before<=current_date
       or c.schema_generation<>v_schema_generation or c.wine_input is distinct from private.common_library_wine_input(w))
      and not exists(select 1 from private.common_library_cache_failures f where f.wine_id=w.id
        and f.common_generation=g.generation and f.household_generation=coalesce(h.generation,0)
        and f.schema_generation=v_schema_generation and f.valid_on=current_date
        and f.wine_input=private.common_library_wine_input(w) and f.attempts>=3)
    order by c.calculated_at nulls first,w.id limit p_limit
  loop
    begin
    perform set_config('request.jwt.claim.sub',v_item.user_id::text,true);
    v_context:=private.drinking_window_wine_context_uncached(v_item.id);
    v_identity:=private.get_wine_editorial_identity_uncached(v_item.id);
    v_traits:=private.common_library_pairing_traits_prevalidated(v_item.id,'{}'::jsonb,
      v_shared,v_published,'[]'::jsonb,true,'{}'::text[]);
    v_window:=private.common_library_editorial_window_with_context(v_item.id,v_context);
    v_service:=private.common_library_editorial_guidance_uncached(v_item.id,'service');
    v_pairing:=private.common_library_editorial_guidance_uncached(v_item.id,'pairing');
    insert into private.common_library_wine_cache(wine_id,household_id,common_generation,household_generation,schema_generation,
      valid_before,wine_input,context,identity,pairing_traits,pairing_snapshot,
      editorial_window,service_guidance,pairing_guidance)
    values(v_item.id,v_item.household_id,v_item.common_generation,v_item.household_generation,v_schema_generation,
      v_valid_before,v_item.wine_input,v_context,v_identity,v_traits,v_pairing_snapshot,v_window,v_service,v_pairing)
    on conflict(wine_id) do update set household_id=excluded.household_id,
      common_generation=excluded.common_generation,household_generation=excluded.household_generation,
      schema_generation=excluded.schema_generation,valid_before=excluded.valid_before,
      wine_input=excluded.wine_input,context=excluded.context,identity=excluded.identity,
      pairing_traits=excluded.pairing_traits,pairing_snapshot=excluded.pairing_snapshot,
      editorial_window=excluded.editorial_window,
      service_guidance=excluded.service_guidance,pairing_guidance=excluded.pairing_guidance,calculated_at=now();
    delete from private.common_library_cache_failures where wine_id=v_item.id;
    v_count:=v_count+1;
    exception when others then
      get stacked diagnostics v_code=returned_sqlstate;
      insert into private.common_library_cache_failures(wine_id,common_generation,household_generation,schema_generation,valid_on,wine_input,attempts,error_code)
      values(v_item.id,v_item.common_generation,v_item.household_generation,v_schema_generation,current_date,v_item.wine_input,1,v_code)
      on conflict(wine_id) do update set common_generation=excluded.common_generation,
        household_generation=excluded.household_generation,schema_generation=excluded.schema_generation,
        valid_on=excluded.valid_on,wine_input=excluded.wine_input,
        attempts=case when private.common_library_cache_failures.common_generation=excluded.common_generation
          and private.common_library_cache_failures.household_generation=excluded.household_generation
          and private.common_library_cache_failures.schema_generation=excluded.schema_generation
          and private.common_library_cache_failures.valid_on=excluded.valid_on
          and private.common_library_cache_failures.wine_input=excluded.wine_input
          then least(3,private.common_library_cache_failures.attempts+1) else 1 end,
        error_code=excluded.error_code,attempted_at=now();
      v_errors:=v_errors+1;
    end;
    perform set_config('request.jwt.claim.sub',v_old_sub,true);
    exit when clock_timestamp()-v_started>interval '20 seconds';
  end loop;
  perform set_config('request.jwt.claim.sub',v_old_sub,true);
  return jsonb_build_object('busy',false,'processed',v_count,'errors',v_errors);
exception when others then
  perform set_config('request.jwt.claim.sub',v_old_sub,true);
  raise;
end;
$$;
revoke all on function private.refresh_common_library_wine_cache(integer)
  from public,anon,authenticated,powersync_role,service_role;

do $$
begin
  if to_regprocedure('cron.schedule(text,text,text)') is null then
    raise exception 'The existing PostgreSQL scheduler is required';
  end if;
  perform cron.schedule('cellarmanager-library-wine-cache','* * * * *',
    'select private.refresh_common_library_wine_cache(100)');
end;
$$;

commit;
