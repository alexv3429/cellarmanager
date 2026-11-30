begin;

-- Compose the existing scoped checks. This internal report is not a
-- publication endpoint and does not enable or modify any published state.
create function private.drinking_window_revision_readiness_issues(p_version_id uuid)
returns table(check_name text,issue_code text,subject_kind text,subject_id uuid,related_id uuid)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not exists (select 1 from private.drinking_window_version_lineage l
    join public.drinking_window_reference_versions v on v.id=l.version_id
    where l.version_id=p_version_id and v.status='draft') then
    raise exception using errcode='22023', message='A selective draft is required';
  end if;
  return query
    select 'scope'::text,'no_changes'::text,'version'::text,p_version_id,null::uuid
    where not exists (select 1 from private.drinking_window_revision_changes c where c.version_id=p_version_id)
    union all
    select 'snapshot'::text,i.issue_code,'row'::text,i.reference_row_id,null::uuid
    from private.drinking_window_snapshot_issues(p_version_id) i
    union all
    select i.check_name,i.issue_code,i.subject_kind,i.subject_id,i.related_id
    from private.drinking_window_revision_candidate_issues(p_version_id) i
    union all
    select i.check_name,i.issue_code,i.subject_kind,i.subject_id,i.related_id
    from private.drinking_window_revision_overlap_issues(p_version_id) i;
end;
$$;
revoke all on function private.drinking_window_revision_readiness_issues(uuid)
from public,anon,authenticated,powersync_role;

-- Fingerprint the exact selected changes, their immutable baseline references
-- and relevant review decisions/curator grants. Unrelated draft decisions
-- are excluded, so they cannot invalidate this profile's check.
create function private.drinking_window_revision_fingerprint(p_version_id uuid)
returns text language plpgsql stable security definer set search_path = '' as $$
declare v_snapshot jsonb;
begin
  if not exists (select 1 from private.drinking_window_version_lineage l
    join public.drinking_window_reference_versions v on v.id=l.version_id
    where l.version_id=p_version_id and v.status='draft') then
    raise exception using errcode='22023', message='A selective draft is required';
  end if;
  with candidates as (
    select r.id row_id,r.version_id source_version_id,r.ageing_group_id
    from private.drinking_window_revision_changes c
    join public.drinking_window_reference_rows r on r.id=c.candidate_row_id
    where c.version_id=p_version_id
  ), subjects as (
    select source_version_id,'row'::text kind,row_id id from candidates
    union select source_version_id,'group',ageing_group_id from candidates where ageing_group_id is not null
    union select c.source_version_id,'membership',m.id from candidates c
      join public.drinking_window_ageing_group_memberships m on m.group_id=c.ageing_group_id
        and m.version_id=c.source_version_id
  )
  select pg_catalog.jsonb_build_object(
    'lineage',(select pg_catalog.to_jsonb(l) from private.drinking_window_version_lineage l where l.version_id=p_version_id),
    'members',coalesce((select pg_catalog.jsonb_agg(pg_catalog.to_jsonb(m) order by m.identity_key)
      from private.drinking_window_version_members m where m.version_id=p_version_id),'[]'::jsonb),
    'changes',coalesce((select pg_catalog.jsonb_agg(pg_catalog.to_jsonb(c) order by c.identity_key)
      from private.drinking_window_revision_changes c where c.version_id=p_version_id),'[]'::jsonb),
    'reviews',coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
      'review',pg_catalog.to_jsonb(r),'curator',pg_catalog.to_jsonb(e)) order by r.decision_sequence)
      from public.drinking_window_reference_reviews r
      join public.enrichment_curator_eligibilities e on e.user_id=r.curator_id
      where exists (select 1 from subjects s where s.source_version_id=r.version_id
        and ((s.kind='row' and s.id=r.reference_row_id)
          or (s.kind='group' and s.id=r.ageing_group_id)
          or (s.kind='membership' and s.id=r.membership_id)))),'[]'::jsonb)
  ) into v_snapshot;
  return pg_catalog.encode(extensions.digest(pg_catalog.convert_to(v_snapshot::text,'UTF8'),'sha256'),'hex');
end;
$$;
revoke all on function private.drinking_window_revision_fingerprint(uuid)
from public,anon,authenticated,powersync_role;

-- Report the actual combined blockers, while keeping publication disabled
-- until an atomic publisher, impact review and restoration are completed.
do $migration$
declare
  v_definition text;
  v_old text := $old$'stage','preparation_only','publication_ready',false,$old$;
  v_new text := $new$'stage','preparation_only','publication_ready',false,
      'preflight_sha256',private.drinking_window_revision_fingerprint(p_version_id),
      'readiness_issues',coalesce((select pg_catalog.jsonb_agg(pg_catalog.to_jsonb(i)
        order by i.check_name,i.issue_code,i.subject_id)
        from private.drinking_window_revision_readiness_issues(p_version_id) i),'[]'::jsonb),$new$;
begin
  select pg_catalog.pg_get_functiondef('private.preview_drinking_window_revision(uuid)'::regprocedure) into v_definition;
  if (length(v_definition)-length(replace(v_definition,v_old,'')))<>length(v_old) then
    raise exception 'Revision preview changed; refusing unsafe preflight replacement';
  end if;
  execute replace(v_definition,v_old,v_new);
end;
$migration$;

commit;
