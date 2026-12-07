begin;

-- A preflight is auditable but cannot activate any data. It records exactly
-- the proposed single-profile state and its blockers at the time of checking.
create table private.drinking_window_selective_preflights (
  id uuid primary key default pg_catalog.gen_random_uuid(),
  version_id uuid not null references public.drinking_window_reference_versions(id),
  curator_id uuid not null references auth.users(id),
  content_sha256 text not null check (content_sha256 ~ '^[0-9a-f]{64}$'),
  issues jsonb not null check (pg_catalog.jsonb_typeof(issues)='array'),
  issue_count integer not null check (issue_count>=0),
  checked_at timestamptz not null default now()
);
create index drinking_window_selective_preflights_version_idx
on private.drinking_window_selective_preflights(version_id,checked_at desc);
revoke all on private.drinking_window_selective_preflights from public,anon,authenticated,powersync_role;

create function private.guard_drinking_window_selective_preflight()
returns trigger language plpgsql set search_path = '' as $$
begin
  raise exception using errcode='23514', message='Selective preflight history is immutable';
end;
$$;
revoke all on function private.guard_drinking_window_selective_preflight() from public,anon,authenticated,powersync_role;
create trigger drinking_window_selective_preflight_guard
before update or delete on private.drinking_window_selective_preflights
for each row execute function private.guard_drinking_window_selective_preflight();

create function private.record_drinking_window_selective_preflight(p_version_id uuid,p_expected_sha256 text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_user uuid := auth.uid(); v_current text; v_issues jsonb; v_count integer; v_id uuid;
begin
  perform private.require_enrichment_curator(v_user,'drinking-window');
  if p_expected_sha256 is null or p_expected_sha256 !~ '^[0-9a-f]{64}$' then
    raise exception using errcode='22023', message='A current revision fingerprint is required';
  end if;
  -- Match the existing publication lock order; sources, applicability and
  -- curator grants cannot change halfway through the check.
  lock table public.drinking_window_reference_versions in share row exclusive mode;
  lock table public.drinking_window_reference_rows, public.drinking_window_ageing_groups,
    public.drinking_window_ageing_group_memberships, public.drinking_window_reference_evidence,
    public.drinking_window_reference_reviews, public.enrichment_evidence,
    public.enrichment_sources, public.enrichment_source_policies,
    public.enrichment_curator_eligibilities, public.enrichment_places,
    public.wine_reference_producers, public.wine_reference_products, public.wine_reference_releases,
    private.drinking_window_version_lineage, private.drinking_window_version_members,
    private.drinking_window_revision_changes, private.drinking_window_revision_change_notes
    in share mode;
  perform private.require_enrichment_curator(v_user,'drinking-window');
  v_current := private.drinking_window_revision_fingerprint(p_version_id);
  if v_current <> p_expected_sha256 then
    raise exception using errcode='40001', message='The revision changed; refresh before checking';
  end if;
  select coalesce(pg_catalog.jsonb_agg(pg_catalog.to_jsonb(i) order by i.check_name,i.issue_code,i.subject_id),'[]'::jsonb),
    count(*)::integer into v_issues,v_count from private.drinking_window_revision_readiness_issues(p_version_id) i;
  insert into private.drinking_window_selective_preflights(version_id,curator_id,content_sha256,issues,issue_count)
  values(p_version_id,v_user,v_current,v_issues,v_count) returning id into v_id;
  return pg_catalog.jsonb_build_object('preflight_id',v_id,'version_id',p_version_id,
    'content_sha256',v_current,'issue_count',v_count,'issues',v_issues,'publication_enabled',false);
end;
$$;
revoke all on function private.record_drinking_window_selective_preflight(uuid,text)
from public,anon,authenticated,powersync_role;

commit;
