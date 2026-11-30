begin;

-- Review each selected candidate and its group/members against the existing
-- evidence, rights and curator-review rules. Other proposals in the same
-- research draft are not themselves part of this selective change.
-- Cross-version overlaps and atomic publication remain separate work, so this
-- function is not a complete preflight and grants no publication authority.
create function private.drinking_window_revision_candidate_issues(p_version_id uuid)
returns table(change_id uuid,check_name text,issue_code text,subject_kind text,subject_id uuid,related_id uuid)
language plpgsql stable security definer set search_path = '' as $$
begin
    if not exists (select 1 from private.drinking_window_version_lineage l where l.version_id=p_version_id) then
      raise exception using errcode='22023', message='A selective revision is required';
    end if;
    return query
    with candidates as (
      select c.id change_id,r.id row_id,r.version_id source_version_id,r.ageing_group_id
      from private.drinking_window_revision_changes c
      join public.drinking_window_reference_rows r on r.id=c.candidate_row_id
      where c.version_id=p_version_id
    ), subjects as (
      select c.change_id,c.source_version_id,'row'::text kind,c.row_id id from candidates c
      union all
      select c.change_id,c.source_version_id,'group',c.ageing_group_id from candidates c where c.ageing_group_id is not null
      union all
      select c.change_id,c.source_version_id,'membership',m.id from candidates c
      join public.drinking_window_ageing_group_memberships m
        on m.group_id=c.ageing_group_id and m.version_id=c.source_version_id
    ), source_versions as (
      select distinct source_version_id from candidates
    ), issues as (
      select v.source_version_id,i.check_name,i.issue_code,i.subject_kind,i.subject_id,i.related_id
      from source_versions v
      cross join lateral public.drinking_window_publication_issues(v.source_version_id) i
      -- These compare other rows in the source draft; the final prospective
      -- snapshot needs its own overlap check, not an unrelated draft's rows.
      where i.issue_code not in ('all_scope_overlap','membership_group_overlap','membership_place_overlap')
    )
    select distinct s.change_id,i.check_name,i.issue_code,i.subject_kind,i.subject_id,i.related_id
    from subjects s join issues i on i.source_version_id=s.source_version_id
      and i.subject_kind=s.kind and i.subject_id=s.id;
end;
$$;
revoke all on function private.drinking_window_revision_candidate_issues(uuid)
from public,anon,authenticated,powersync_role;

commit;
