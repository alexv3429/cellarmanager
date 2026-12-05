begin;

-- Source validity is re-evaluated at preview time; an earlier approval does
-- not extend expired rights or make a different subject's source applicable.
create function private.common_library_fact_has_reusable_support(p_revision_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists(select 1 from public.common_library_fact_revisions r
    join public.common_library_fact_evidence l on l.revision_id=r.id and l.evidence_role='supports'
    join public.enrichment_evidence e on e.id=l.evidence_id and e.review_status='reviewed'
    join public.enrichment_source_policies p on p.id=e.source_policy_id and p.source_id=e.source_id
    where r.id=p_revision_id and r.review_status='reviewed' and p.status='reviewed'
      and p.normalized_storage_right='allowed' and p.cross_household_reuse_right='allowed' and p.display_right='allowed'
      and p.effective_from<=current_date and (p.effective_to is null or p.effective_to>=current_date)
      and (e.wine_color is null or e.wine_color=r.wine_color)
      and ((r.subject_kind='producer' and e.scope_level='producer' and e.producer_id=r.wine_entity_id)
        or (r.subject_kind='product' and e.scope_level='product' and e.product_id=r.wine_entity_id)
        or (r.subject_kind='release' and e.scope_level='release' and e.release_id=r.wine_entity_id)
        or (r.subject_kind='package' and e.scope_level='package' and e.package_id=r.wine_entity_id)
        or (r.subject_kind in ('region','appellation') and e.scope_level in ('place','vintage')
          and e.place_id=r.place_id and (e.vintage_year is null
            or (r.first_vintage_year=e.vintage_year and r.last_vintage_year=e.vintage_year)))))
$$;

-- This covers only the preparation checks; it is deliberately not a publish
-- permission. The existing fail-closed publication guard remains in force.
create function private.common_library_fact_revision_issues(p_version_id uuid)
returns table(issue_code text,revision_id uuid) language plpgsql stable security definer set search_path = '' as $$
declare v_lineage private.drinking_window_version_lineage%rowtype;
begin
  select l.* into v_lineage from private.drinking_window_version_lineage l
    join public.drinking_window_reference_versions v on v.id=l.version_id and v.status='draft' where l.version_id=p_version_id;
  if not found then raise exception using errcode='22023', message='A selective draft is required'; end if;
  return query
    select 'stale_base'::text,null::uuid where v_lineage.base_version_id is distinct from
      (select id from public.drinking_window_reference_versions where status='active')
    union all select 'no_fact_changes',null::uuid where not exists
      (select 1 from private.common_library_fact_revision_changes c where c.version_id=p_version_id)
    union all select 'mixed_changes_not_supported',null::uuid where exists
      (select 1 from private.drinking_window_revision_changes c where c.version_id=p_version_id)
    union all select 'window_'||i.issue_code,i.reference_row_id from private.drinking_window_snapshot_issues(p_version_id) i
    union all select 'stale_candidate',c.candidate_revision_id from private.common_library_fact_revision_changes c
      where c.version_id=p_version_id and c.candidate_sha256 is distinct from private.common_library_fact_review_fingerprint(c.candidate_revision_id)
    union all select 'missing_current_review',c.candidate_revision_id from private.common_library_fact_revision_changes c
      where c.version_id=p_version_id and not exists (select 1 from private.common_library_fact_review_decisions d
        join public.enrichment_curator_eligibilities e on e.user_id=d.reviewer_id and e.eligibility_status='active'
          and 'drinking-window'=any(e.profile_scopes)
        where d.revision_id=c.candidate_revision_id and d.content_sha256=c.candidate_sha256)
    union all select 'candidate_source_unavailable',c.candidate_revision_id from private.common_library_fact_revision_changes c
      where c.version_id=p_version_id and not private.common_library_fact_has_reusable_support(c.candidate_revision_id)
    union all select 'stale_previous',c.previous_revision_id from private.common_library_fact_revision_changes c
      where c.version_id=p_version_id and c.previous_revision_id is not null and
        (not exists (select 1 from private.common_library_fact_version_members m
            where m.version_id=v_lineage.base_version_id and m.revision_id=c.previous_revision_id)
          or c.previous_sha256 is distinct from private.common_library_fact_review_fingerprint(c.previous_revision_id))
    union all select 'unchanged_source_unavailable',m.revision_id from private.common_library_fact_version_members m
      where m.version_id=v_lineage.base_version_id and not exists (select 1 from private.common_library_fact_revision_changes c
        where c.version_id=p_version_id and c.previous_revision_id=m.revision_id)
        and not private.common_library_fact_has_reusable_support(m.revision_id);
end;
$$;

create function private.common_library_fact_revision_fingerprint(p_version_id uuid)
returns text language sql stable security definer set search_path = '' as $$
  select pg_catalog.encode(extensions.digest(pg_catalog.convert_to(pg_catalog.jsonb_build_object(
    'window_revision',private.drinking_window_revision_fingerprint(p_version_id),
    'fact_changes',coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('change',pg_catalog.to_jsonb(c),
      'candidate',private.common_library_fact_review_fingerprint(c.candidate_revision_id),
      'reviewers',coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('decision',pg_catalog.to_jsonb(d),
        'eligibility',pg_catalog.to_jsonb(e)) order by d.reviewed_at,d.id)
        from private.common_library_fact_review_decisions d join public.enrichment_curator_eligibilities e on e.user_id=d.reviewer_id
        where d.revision_id=c.candidate_revision_id),'[]'::jsonb)) order by c.id)
      from private.common_library_fact_revision_changes c where c.version_id=p_version_id),'[]'::jsonb),
    'baseline_facts',coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id',m.revision_id,
      'sha256',private.common_library_fact_review_fingerprint(m.revision_id)) order by m.revision_id)
      from private.drinking_window_version_lineage l join private.common_library_fact_version_members m on m.version_id=l.base_version_id
      where l.version_id=p_version_id),'[]'::jsonb))::text,'UTF8'),'sha256'),'hex')
$$;

-- Snapshot details are returned for display only, not persisted as JSON.
create function private.common_library_fact_preview_detail(p_revision_id uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select pg_catalog.jsonb_build_object('id',r.id,'subject_kind',r.subject_kind,
    'subject_id',coalesce(r.wine_entity_id,r.place_id),'family',r.fact_family,'origin',r.assertion_origin,
    'first_vintage',r.first_vintage_year,'last_vintage',r.last_vintage_year,'color',r.wine_color,'confidence',r.confidence,
    'narrative',pg_catalog.to_jsonb(n)-'revision_id','grape',pg_catalog.to_jsonb(g)-'revision_id',
    'structure',pg_catalog.to_jsonb(s)-'revision_id',
    'sources',coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('name',src.source_name,
      'url',e.source_record_url,'role',l.evidence_role,'status',e.review_status,'reuse_right',p.cross_household_reuse_right)
      order by src.source_name,e.id,l.evidence_role) from public.common_library_fact_evidence l
      join public.enrichment_evidence e on e.id=l.evidence_id join public.enrichment_sources src on src.id=e.source_id
      join public.enrichment_source_policies p on p.id=e.source_policy_id and p.source_id=e.source_id
      where l.revision_id=r.id),'[]'::jsonb))
  from public.common_library_fact_revisions r
  left join public.common_library_narrative_facts n on n.revision_id=r.id
  left join public.common_library_grape_facts g on g.revision_id=r.id
  left join public.common_library_structure_facts s on s.revision_id=r.id where r.id=p_revision_id
$$;

create function public.preview_common_library_fact_revision(p_version_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_lineage private.drinking_window_version_lineage%rowtype; v_issues jsonb; v_changes jsonb;
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  select l.* into v_lineage from private.drinking_window_version_lineage l
    join public.drinking_window_reference_versions v on v.id=l.version_id and v.status='draft' where l.version_id=p_version_id;
  if not found then raise exception using errcode='22023', message='A selective draft is required'; end if;
  select coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('code',i.issue_code,'revision_id',i.revision_id)
    order by i.issue_code,i.revision_id),'[]'::jsonb) into v_issues from private.common_library_fact_revision_issues(p_version_id) i;
  select coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('action',c.action,'reason',c.rationale,
    'previous',private.common_library_fact_preview_detail(c.previous_revision_id),
    'candidate',private.common_library_fact_preview_detail(c.candidate_revision_id)) order by c.id),'[]'::jsonb)
    into v_changes from private.common_library_fact_revision_changes c where c.version_id=p_version_id;
  return pg_catalog.jsonb_build_object('version_id',p_version_id,'profile_kind',v_lineage.profile_kind,
    'profile_id',v_lineage.profile_id,'base_version_id',v_lineage.base_version_id,
    'content_sha256',private.common_library_fact_revision_fingerprint(p_version_id),
    'issues',v_issues,'changes',v_changes,'published',false,'publication_ready',false);
end;
$$;
revoke all on function private.common_library_fact_has_reusable_support(uuid),private.common_library_fact_revision_issues(uuid),
  private.common_library_fact_revision_fingerprint(uuid),private.common_library_fact_preview_detail(uuid)
  from public,anon,authenticated,powersync_role,service_role;
revoke all on function public.preview_common_library_fact_revision(uuid) from public,anon,authenticated,powersync_role,service_role;
grant execute on function public.preview_common_library_fact_revision(uuid) to authenticated;

commit;
