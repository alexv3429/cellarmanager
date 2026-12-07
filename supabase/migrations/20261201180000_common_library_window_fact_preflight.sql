begin;

-- Preserve the existing window fingerprint implementation for historical
-- window-only states, while extending new checks when the base has facts.
do $migration$
declare v_definition text;
  v_old text := $old$CREATE OR REPLACE FUNCTION private.drinking_window_revision_fingerprint($old$;
  v_new text := $new$CREATE OR REPLACE FUNCTION private.drinking_window_only_revision_fingerprint($new$;
begin
  select pg_catalog.pg_get_functiondef('private.drinking_window_revision_fingerprint(uuid)'::regprocedure) into v_definition;
  if v_definition is null or (length(v_definition)-length(replace(v_definition,v_old,'')))<>length(v_old) then
    raise exception 'Window fingerprint changed; refusing unsafe fact-aware replacement';
  end if;
  execute replace(v_definition,v_old,v_new);
end;
$migration$;
revoke all on function private.drinking_window_only_revision_fingerprint(uuid)
  from public,anon,authenticated,powersync_role,service_role;

create or replace function private.drinking_window_revision_fingerprint(p_version_id uuid)
returns text language plpgsql stable security definer set search_path = '' as $$
declare v_base uuid; v_window_sha text; v_facts jsonb;
begin
  v_window_sha:=private.drinking_window_only_revision_fingerprint(p_version_id);
  select base_version_id into v_base from private.drinking_window_version_lineage where version_id=p_version_id;
  if not exists(select 1 from private.common_library_fact_version_members where version_id=v_base) then return v_window_sha; end if;
  select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('revision_id',m.revision_id,
    'stored_sha256',h.subject_sha256,'stored_profile_kind',h.profile_kind,'stored_profile_id',h.profile_id,
    'current_sha256',private.common_library_fact_review_fingerprint(m.revision_id),
    'current_profile',private.common_library_fact_profile(m.revision_id),
    'reviews',coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('decision',pg_catalog.to_jsonb(d),
      'eligibility',pg_catalog.to_jsonb(e)) order by d.reviewed_at,d.id)
      from private.common_library_fact_review_decisions d join public.enrichment_curator_eligibilities e on e.user_id=d.reviewer_id
      where d.revision_id=m.revision_id),'[]'::jsonb)) order by m.revision_id)
    into v_facts from private.common_library_fact_version_members m
    left join private.common_library_fact_member_hashes h on h.version_id=m.version_id and h.revision_id=m.revision_id
    where m.version_id=v_base;
  return pg_catalog.encode(extensions.digest(pg_catalog.convert_to(pg_catalog.jsonb_build_object(
    'window_revision',v_window_sha,'base_facts',v_facts)::text,'UTF8'),'sha256'),'hex');
end;
$$;

create function private.common_library_base_fact_issues(p_base_version_id uuid)
returns table(issue_code text,revision_id uuid) language sql stable security definer set search_path = '' as $$
  select 'fact_snapshot_changed'::text,m.revision_id from private.common_library_fact_version_members m
    left join private.common_library_fact_member_hashes h on h.version_id=m.version_id and h.revision_id=m.revision_id
    where m.version_id=p_base_version_id and (h.subject_sha256 is null
      or h.subject_sha256 is distinct from private.common_library_fact_review_fingerprint(m.revision_id)
      or pg_catalog.jsonb_build_object('kind',h.profile_kind,'id',h.profile_id) is distinct from private.common_library_fact_profile(m.revision_id))
  union all select 'fact_source_unavailable',m.revision_id from private.common_library_fact_version_members m
    where m.version_id=p_base_version_id and not private.common_library_fact_has_reusable_support(m.revision_id)
  union all select 'fact_review_unavailable',m.revision_id from private.common_library_fact_version_members m
    join private.common_library_fact_member_hashes h on h.version_id=m.version_id and h.revision_id=m.revision_id
    where m.version_id=p_base_version_id and not exists(select 1 from private.common_library_fact_review_decisions d
      join public.enrichment_curator_eligibilities e on e.user_id=d.reviewer_id and e.eligibility_status='active'
        and 'drinking-window'=any(e.profile_scopes) and d.reviewed_at>=e.granted_at
      where d.revision_id=m.revision_id and d.content_sha256=h.subject_sha256)
$$;
revoke all on function private.common_library_base_fact_issues(uuid) from public,anon,authenticated,powersync_role,service_role;

do $migration$
declare v_definition text;
  v_old text := $old$CREATE OR REPLACE FUNCTION private.drinking_window_snapshot_issues($old$;
  v_new text := $new$CREATE OR REPLACE FUNCTION private.drinking_window_only_snapshot_issues($new$;
begin
  select pg_catalog.pg_get_functiondef('private.drinking_window_snapshot_issues(uuid)'::regprocedure) into v_definition;
  if v_definition is null or (length(v_definition)-length(replace(v_definition,v_old,'')))<>length(v_old) then
    raise exception 'Window snapshot checks changed; refusing unsafe fact-aware replacement';
  end if;
  execute replace(v_definition,v_old,v_new);
end;
$migration$;
revoke all on function private.drinking_window_only_snapshot_issues(uuid) from public,anon,authenticated,powersync_role,service_role;
create or replace function private.drinking_window_snapshot_issues(p_version_id uuid)
returns table(issue_code text,reference_row_id uuid) language sql stable security definer set search_path = '' as $$
  select i.issue_code,i.reference_row_id from private.drinking_window_only_snapshot_issues(p_version_id) i
  union all select f.issue_code,f.revision_id from private.drinking_window_version_lineage l
    cross join lateral private.common_library_base_fact_issues(l.base_version_id) f where l.version_id=p_version_id
$$;

commit;
