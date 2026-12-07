begin;

create table private.common_library_fact_release_checks (
  id uuid primary key default pg_catalog.gen_random_uuid(),
  version_id uuid not null references private.drinking_window_version_lineage(version_id),
  operation text not null check(operation in ('publish','restore')),
  curator_id uuid not null references auth.users(id),
  content_sha256 text not null check(content_sha256 ~ '^[0-9a-f]{64}$'),
  issue_count integer not null check(issue_count>=0),
  checked_at timestamptz not null default now()
);
create table private.common_library_fact_publications (
  version_id uuid primary key references private.drinking_window_version_lineage(version_id),
  operation text not null check(operation in ('publish','restore')),
  previous_version_id uuid references public.drinking_window_reference_versions(id),
  curator_id uuid not null references auth.users(id),
  check_id uuid not null references private.common_library_fact_release_checks(id),
  preflight_sha256 text not null check(preflight_sha256 ~ '^[0-9a-f]{64}$'),
  snapshot_sha256 text not null check(snapshot_sha256 ~ '^[0-9a-f]{64}$'),
  published_at timestamptz not null default now()
);
revoke all on private.common_library_fact_release_checks,private.common_library_fact_publications
  from public,anon,authenticated,powersync_role,service_role;
create trigger common_library_fact_release_checks_immutable before update or delete
  on private.common_library_fact_release_checks for each row execute function private.reject_drinking_window_shadow_update();
create trigger common_library_fact_publications_immutable before update or delete
  on private.common_library_fact_publications for each row execute function private.reject_drinking_window_shadow_update();

-- The published signature covers both relational manifests and their saved
-- source/identity hashes, without copying the facts or their source records.
create function private.common_library_version_snapshot_hash(p_version_id uuid)
returns text language sql stable security definer set search_path = '' as $$
  select pg_catalog.encode(extensions.digest(pg_catalog.convert_to(pg_catalog.jsonb_build_object(
    'version_id',p_version_id,
    'windows',coalesce((select pg_catalog.jsonb_agg(pg_catalog.to_jsonb(m) order by m.identity_key)
      from private.drinking_window_version_members m where m.version_id=p_version_id),'[]'::jsonb),
    'facts',coalesce((select pg_catalog.jsonb_agg(pg_catalog.to_jsonb(h) order by h.revision_id)
      from private.common_library_fact_member_hashes h where h.version_id=p_version_id),'[]'::jsonb))::text,'UTF8'),'sha256'),'hex')
$$;
revoke all on function private.common_library_version_snapshot_hash(uuid) from public,anon,authenticated,powersync_role,service_role;

create function private.check_common_library_fact_release(p_version_id uuid,p_expected_sha256 text,p_operation text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_user uuid:=auth.uid(); v_preview jsonb; v_id uuid; v_count integer;
begin
  perform private.require_enrichment_curator(v_user,'drinking-window');
  if p_operation='publish' then v_preview:=public.preview_common_library_fact_revision(p_version_id);
  elsif p_operation='restore' then v_preview:=public.preview_common_library_fact_restore(p_version_id);
  else raise exception using errcode='22023', message='Choose a supported reference operation'; end if;
  if p_expected_sha256 is null or p_expected_sha256 is distinct from v_preview->>'content_sha256' then
    raise exception using errcode='40001', message='The comparison changed; review it again';
  end if;
  v_count:=pg_catalog.jsonb_array_length(v_preview->'issues');
  insert into private.common_library_fact_release_checks(version_id,operation,curator_id,content_sha256,issue_count)
    values(p_version_id,p_operation,v_user,p_expected_sha256,v_count) returning id into v_id;
  return pg_catalog.jsonb_build_object('check_id',v_id,'content_sha256',p_expected_sha256,'issue_count',v_count,'published',false);
end;
$$;
revoke all on function private.check_common_library_fact_release(uuid,text,text) from public,anon,authenticated,powersync_role,service_role;
create function public.check_common_library_fact_revision(p_version_id uuid,p_expected_sha256 text)
returns jsonb language sql security definer set search_path = '' as $$
  select private.check_common_library_fact_release(p_version_id,p_expected_sha256,'publish')
$$;
create function public.check_common_library_fact_restore(p_version_id uuid,p_expected_sha256 text)
returns jsonb language sql security definer set search_path = '' as $$
  select private.check_common_library_fact_release(p_version_id,p_expected_sha256,'restore')
$$;
revoke all on function public.check_common_library_fact_revision(uuid,text),public.check_common_library_fact_restore(uuid,text)
  from public,anon,authenticated,powersync_role,service_role;
grant execute on function public.check_common_library_fact_revision(uuid,text),public.check_common_library_fact_restore(uuid,text) to authenticated;

-- Only an exact, freshly checked combined manifest can pass the fact guard.
-- Old window-only publishers and restores remain unable to drop fact members.
create or replace function private.block_unintegrated_common_fact_publication()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status='active' and old.status is distinct from 'active' and (
    exists(select 1 from private.common_library_fact_revision_changes where version_id=new.id)
    or exists(select 1 from private.common_library_fact_version_members where version_id=new.id)
    or exists(select 1 from private.common_library_fact_version_members m
      join public.drinking_window_reference_versions v on v.id=m.version_id where v.status in ('active','superseded'))
  ) and not (pg_catalog.current_setting('app.common_library_fact_publication',true) is not distinct from 'on'
    and exists(select 1 from private.common_library_fact_publications p where p.version_id=new.id
      and p.snapshot_sha256=new.content_sha256 and p.snapshot_sha256=private.common_library_version_snapshot_hash(new.id))) then
    raise exception using errcode='23514', message='Common fact publication requires the integrated reference workflow';
  end if;
  return new;
end;
$$;

create function private.publish_common_library_fact_release(p_version_id uuid,p_expected_sha256 text,p_check_id uuid,p_operation text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_user uuid:=auth.uid(); v_prior private.common_library_fact_publications%rowtype;
  v_preview jsonb; v_previous uuid; v_snapshot text; v_enabled boolean; v_switch_version uuid;
begin
  perform private.require_enrichment_curator(v_user,'drinking-window');
  if p_operation not in ('publish','restore') or p_operation is null then
    raise exception using errcode='22023', message='Choose a supported reference operation'; end if;
  lock table public.drinking_window_reference_versions in share row exclusive mode;
  lock table public.drinking_window_reference_rows,public.drinking_window_ageing_groups,
    public.drinking_window_ageing_group_memberships,public.drinking_window_reference_evidence,
    public.drinking_window_reference_reviews,public.enrichment_evidence,public.enrichment_sources,
    public.enrichment_source_policies,public.enrichment_curator_eligibilities,public.enrichment_places,
    public.wine_reference_entities,public.wine_reference_producers,public.wine_reference_products,
    public.wine_reference_releases,public.wine_reference_packages,public.common_library_fact_revisions,
    public.common_library_narrative_facts,public.common_library_grape_facts,public.common_library_structure_facts,
    public.common_library_fact_evidence,private.drinking_window_version_lineage,private.drinking_window_version_members,
    private.drinking_window_revision_changes,private.drinking_window_revision_materializations,
    private.drinking_window_restore_plans,private.drinking_window_publications,private.drinking_window_runtime_switch,
    private.common_library_fact_revision_changes,private.common_library_fact_review_decisions,
    private.common_library_fact_version_members,private.common_library_fact_member_hashes,
    private.common_library_fact_materializations,private.common_library_fact_release_checks,
    private.common_library_fact_publications in share row exclusive mode;
  perform private.require_enrichment_curator(v_user,'drinking-window');
  select * into v_prior from private.common_library_fact_publications where version_id=p_version_id;
  if found then
    if v_prior.operation<>p_operation or v_prior.curator_id<>v_user or v_prior.check_id is distinct from p_check_id
      or v_prior.preflight_sha256 is distinct from p_expected_sha256
      or not exists(select 1 from public.drinking_window_reference_versions where id=p_version_id and status='active') then
      raise exception using errcode='23514', message='This reference release is no longer current';
    end if;
    return pg_catalog.jsonb_build_object('version_id',p_version_id,'snapshot_sha256',v_prior.snapshot_sha256,'reused',true);
  end if;
  if p_operation='publish' then v_preview:=public.preview_common_library_fact_revision(p_version_id);
  else v_preview:=public.preview_common_library_fact_restore(p_version_id); end if;
  if p_expected_sha256 is null or p_expected_sha256 is distinct from v_preview->>'content_sha256' then
    raise exception using errcode='40001', message='The comparison changed; review it again'; end if;
  if pg_catalog.jsonb_array_length(v_preview->'issues')<>0 or not exists(
    select 1 from private.common_library_fact_release_checks c where c.id=p_check_id and c.version_id=p_version_id
      and c.operation=p_operation and c.curator_id=v_user and c.content_sha256=p_expected_sha256
      and c.issue_count=0 and c.checked_at>=now()-interval '30 minutes') then
    raise exception using errcode='23514', message='A current successful reference check is required';
  end if;
  select id into v_previous from public.drinking_window_reference_versions where status='active';
  select enabled,version_id into v_enabled,v_switch_version from private.drinking_window_runtime_switch where singleton;
  if v_enabled and v_switch_version is distinct from v_previous then
    raise exception using errcode='23514', message='The current reference switch is inconsistent'; end if;
  perform pg_catalog.set_config('app.common_library_fact_materialization','on',true);
  if p_operation='publish' then perform private.materialize_common_library_fact_revision(p_version_id,p_expected_sha256);
  else perform private.materialize_common_library_fact_restore(p_version_id,p_expected_sha256); end if;
  v_snapshot:=private.common_library_version_snapshot_hash(p_version_id);
  insert into private.common_library_fact_publications(version_id,operation,previous_version_id,curator_id,check_id,preflight_sha256,snapshot_sha256)
    values(p_version_id,p_operation,v_previous,v_user,p_check_id,p_expected_sha256,v_snapshot);
  perform pg_catalog.set_config('app.common_library_fact_publication','on',true);
  perform pg_catalog.set_config('app.drinking_window_selective_commit','on',true);
  perform pg_catalog.set_config('app.drinking_window_publication','on',true);
  if v_previous is not null then update public.drinking_window_reference_versions set status='superseded' where id=v_previous; end if;
  update public.drinking_window_reference_versions set status='active',published_at=now(),content_sha256=v_snapshot
    where id=p_version_id and status='draft';
  if not found then raise exception using errcode='40001', message='The reference draft changed during publication'; end if;
  insert into private.drinking_window_publications(version_id,replaced_version_id,content_sha256,reviewed_household_count)
    values(p_version_id,v_previous,v_snapshot,0);
  if v_enabled then
    update private.drinking_window_runtime_switch set version_id=p_version_id,changed_at=now() where singleton;
    insert into private.drinking_window_runtime_events(version_id,enabled,reason)
      values(p_version_id,true,'Curator released a checked combined common reference');
  end if;
  perform pg_catalog.set_config('app.common_library_fact_materialization','off',true);
  perform pg_catalog.set_config('app.common_library_fact_publication','off',true);
  perform pg_catalog.set_config('app.drinking_window_publication','off',true);
  perform pg_catalog.set_config('app.drinking_window_selective_commit','off',true);
  return pg_catalog.jsonb_build_object('version_id',p_version_id,'previous_version_id',v_previous,
    'snapshot_sha256',v_snapshot,'reused',false);
end;
$$;
revoke all on function private.publish_common_library_fact_release(uuid,text,uuid,text) from public,anon,authenticated,powersync_role,service_role;
create function public.publish_common_library_fact_revision(p_version_id uuid,p_expected_sha256 text,p_check_id uuid)
returns jsonb language sql security definer set search_path = '' as $$
  select private.publish_common_library_fact_release(p_version_id,p_expected_sha256,p_check_id,'publish')
$$;
create function public.publish_common_library_fact_restore(p_version_id uuid,p_expected_sha256 text,p_check_id uuid)
returns jsonb language sql security definer set search_path = '' as $$
  select private.publish_common_library_fact_release(p_version_id,p_expected_sha256,p_check_id,'restore')
$$;
revoke all on function public.publish_common_library_fact_revision(uuid,text,uuid),public.publish_common_library_fact_restore(uuid,text,uuid)
  from public,anon,authenticated,powersync_role,service_role;
grant execute on function public.publish_common_library_fact_revision(uuid,text,uuid),public.publish_common_library_fact_restore(uuid,text,uuid) to authenticated;

commit;
