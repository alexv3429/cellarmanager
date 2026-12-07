begin;

-- Stable lineage for comparing a fact across multiple reviewed revisions.
create function private.common_library_fact_root(p_revision_id uuid)
returns uuid language sql stable security definer set search_path = '' as $$
  with recursive ancestry(id,predecessor_id,path) as (
    select id,predecessor_id,array[id] from public.common_library_fact_revisions where id=p_revision_id
    union all select r.id,r.predecessor_id,a.path||r.id from ancestry a
      join public.common_library_fact_revisions r on r.id=a.predecessor_id where not r.id=any(a.path)
  ) select id from ancestry where predecessor_id is null limit 1
$$;

create function private.common_library_fact_restore_issues(p_version_id uuid)
returns table(issue_code text,revision_id uuid) language plpgsql stable security definer set search_path = '' as $$
declare v_plan private.drinking_window_restore_plans%rowtype; v_base uuid;
begin
  select * into v_plan from private.drinking_window_restore_plans where version_id=p_version_id;
  if not found then raise exception using errcode='22023', message='A restore draft is required'; end if;
  select base_version_id into v_base from private.drinking_window_version_lineage where version_id=p_version_id;
  return query
    select 'window_'||i.issue_code,i.subject_id from private.drinking_window_restore_issues(p_version_id) i
    union all select 'fact_snapshot_changed',m.revision_id from private.common_library_fact_version_members m
      left join private.common_library_fact_member_hashes h on h.version_id=m.version_id and h.revision_id=m.revision_id
      where m.version_id in (v_base,v_plan.target_version_id) and (h.subject_sha256 is null
        or h.subject_sha256 is distinct from private.common_library_fact_review_fingerprint(m.revision_id)
        or pg_catalog.jsonb_build_object('kind',h.profile_kind,'id',h.profile_id) is distinct from private.common_library_fact_profile(m.revision_id))
    union all select 'target_source_unavailable',m.revision_id from private.common_library_fact_version_members m
      where m.version_id=v_plan.target_version_id and not private.common_library_fact_has_reusable_support(m.revision_id)
    union all select 'target_review_unavailable',m.revision_id from private.common_library_fact_version_members m
      join private.common_library_fact_member_hashes h on h.version_id=m.version_id and h.revision_id=m.revision_id
      where m.version_id=v_plan.target_version_id and not exists(select 1 from private.common_library_fact_review_decisions d
        join public.enrichment_curator_eligibilities e on e.user_id=d.reviewer_id and e.eligibility_status='active'
          and 'drinking-window'=any(e.profile_scopes) and d.reviewed_at>=e.granted_at
        where d.revision_id=m.revision_id and d.content_sha256=h.subject_sha256)
    union all select 'fact_lineage_ambiguous',min(m.revision_id::text)::uuid from private.common_library_fact_version_members m
      where m.version_id in (v_base,v_plan.target_version_id)
      group by m.version_id,private.common_library_fact_root(m.revision_id)
      having private.common_library_fact_root(m.revision_id) is null or count(*)>1;
end;
$$;

create function private.common_library_fact_restore_fingerprint(p_version_id uuid)
returns text language sql stable security definer set search_path = '' as $$
  select pg_catalog.encode(extensions.digest(pg_catalog.convert_to(pg_catalog.jsonb_build_object(
    'window_restore',private.drinking_window_restore_fingerprint(p_version_id),
    'facts',coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
      'version_id',m.version_id,'revision_id',m.revision_id,'root_id',private.common_library_fact_root(m.revision_id),
      'stored_hash',h.subject_sha256,'stored_profile_kind',h.profile_kind,'stored_profile_id',h.profile_id,
      'current_hash',private.common_library_fact_review_fingerprint(m.revision_id),'current_profile',private.common_library_fact_profile(m.revision_id),
      'reviews',coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('decision',pg_catalog.to_jsonb(d),
        'eligibility',pg_catalog.to_jsonb(e)) order by d.reviewed_at,d.id) from private.common_library_fact_review_decisions d
        join public.enrichment_curator_eligibilities e on e.user_id=d.reviewer_id where d.revision_id=m.revision_id),'[]'::jsonb))
      order by m.version_id,m.revision_id) from private.drinking_window_restore_plans plan
      join private.drinking_window_version_lineage l on l.version_id=plan.version_id
      join private.common_library_fact_version_members m on m.version_id in (l.base_version_id,plan.target_version_id)
      left join private.common_library_fact_member_hashes h on h.version_id=m.version_id and h.revision_id=m.revision_id
      where plan.version_id=p_version_id),'[]'::jsonb))::text,'UTF8'),'sha256'),'hex')
$$;

create function public.preview_common_library_fact_restore(p_version_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_plan private.drinking_window_restore_plans%rowtype; v_base uuid; v_changes jsonb; v_summary jsonb; v_issues jsonb;
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  select * into v_plan from private.drinking_window_restore_plans where version_id=p_version_id;
  if not found then raise exception using errcode='22023', message='A restore draft is required'; end if;
  select base_version_id into v_base from private.drinking_window_version_lineage where version_id=p_version_id;
  with base as (select revision_id,private.common_library_fact_root(revision_id) root from private.common_library_fact_version_members where version_id=v_base),
  target as (select revision_id,private.common_library_fact_root(revision_id) root from private.common_library_fact_version_members where version_id=v_plan.target_version_id),
  diff as (select coalesce(a.root,b.root) root,a.revision_id previous_id,b.revision_id target_id,
    case when a.revision_id is null then 'add' when b.revision_id is null then 'remove'
      when a.revision_id<>b.revision_id then 'modify' else 'unchanged' end action from base a full join target b using(root))
  select coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('action',action,'previous',private.common_library_fact_preview_detail(previous_id),
    'target',private.common_library_fact_preview_detail(target_id)) order by action,root) filter(where action<>'unchanged'),'[]'::jsonb),
    pg_catalog.jsonb_build_object('additions',count(*) filter(where action='add'),'corrections',count(*) filter(where action='modify'),
      'removals',count(*) filter(where action='remove'),'unchanged',count(*) filter(where action='unchanged'))
  into v_changes,v_summary from diff;
  select coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('code',i.issue_code,'revision_id',i.revision_id)
    order by i.issue_code,i.revision_id),'[]'::jsonb) into v_issues from private.common_library_fact_restore_issues(p_version_id) i;
  return pg_catalog.jsonb_build_object('version_id',p_version_id,'base_version_id',v_base,'target_version_id',v_plan.target_version_id,
    'content_sha256',private.common_library_fact_restore_fingerprint(p_version_id),'window_comparison',private.preview_drinking_window_selective_restore(p_version_id),
    'fact_summary',v_summary,'fact_changes',v_changes,'issues',v_issues,'publication_ready',false);
end;
$$;
revoke all on function private.common_library_fact_root(uuid),private.common_library_fact_restore_issues(uuid),
  private.common_library_fact_restore_fingerprint(uuid) from public,anon,authenticated,powersync_role,service_role;
revoke all on function public.preview_common_library_fact_restore(uuid) from public,anon,authenticated,powersync_role,service_role;
grant execute on function public.preview_common_library_fact_restore(uuid) to authenticated;

commit;
