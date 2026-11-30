begin;

-- The prospective state consists of the current baseline, less explicit
-- removals/replacements, plus the explicitly selected draft candidates.
-- This is read-only: none of the source rows is moved or copied here.
create function private.drinking_window_revision_effective_rows(p_version_id uuid)
returns setof public.drinking_window_reference_rows
language sql stable security definer set search_path = '' as $$
  select r.* from private.drinking_window_version_members m
  join public.drinking_window_reference_rows r on r.id=m.reference_row_id
  where m.version_id=p_version_id and not exists (
    select 1 from private.drinking_window_revision_changes c
    where c.version_id=p_version_id and c.previous_row_id=r.id)
  union all
  select r.* from private.drinking_window_revision_changes c
  join public.drinking_window_reference_rows r on r.id=c.candidate_row_id
  where c.version_id=p_version_id and c.action in ('add','modify')
$$;
revoke all on function private.drinking_window_revision_effective_rows(uuid)
from public,anon,authenticated,powersync_role;

-- Reuse the deployed structure and eligibility checks on that prospective
-- state. Exact-once replacement prevents a later change in their definitions
-- from silently dropping rules. The original public functions stay intact.
do $migration$
declare
  v_definition text; v_function regprocedure; v_target text;
  v_row_old text := $old$select * from public.drinking_window_reference_rows r
        where r.version_id = p_version_id$old$;
  v_row_new text := $new$select * from private.drinking_window_revision_effective_rows(p_version_id)$new$;
  v_group_old text := $old$select * from public.drinking_window_ageing_groups g
        where g.version_id = p_version_id$old$;
  v_group_new text := $new$select g.* from public.drinking_window_ageing_groups g
        where g.id in (select ageing_group_id from rows_in_version where ageing_group_id is not null)$new$;
  v_member_old text := $old$select * from public.drinking_window_ageing_group_memberships m
        where m.version_id = p_version_id$old$;
  v_member_new text := $new$select m.* from public.drinking_window_ageing_group_memberships m
        where m.group_id in (select id from groups_in_version)$new$;
  v_links_old text := $old$where l.version_id = p_version_id$old$;
  v_links_new text := $new$where l.reference_row_id in (select id from rows_in_version)
          or l.ageing_group_id in (select id from groups_in_version)
          or l.membership_id in (select id from members_in_version)$new$;
  v_from text; v_to text;
begin
  foreach v_function in array array[
    'public.drinking_window_draft_issues(uuid)'::regprocedure,
    'public.drinking_window_eligibility_issues(uuid)'::regprocedure
  ] loop
    v_definition := pg_catalog.pg_get_functiondef(v_function);
    v_from := case when v_function='public.drinking_window_draft_issues(uuid)'::regprocedure
      then 'CREATE OR REPLACE FUNCTION public.drinking_window_draft_issues('
      else 'CREATE OR REPLACE FUNCTION public.drinking_window_eligibility_issues(' end;
    v_target := case when v_function='public.drinking_window_draft_issues(uuid)'::regprocedure
      then 'private.drinking_window_revision_structure_issues('
      else 'private.drinking_window_revision_eligibility_issues(' end;
    v_to := 'CREATE OR REPLACE FUNCTION ' || v_target;
    if (length(v_definition)-length(replace(v_definition,v_from,'')))<>length(v_from)
       or (length(v_definition)-length(replace(v_definition,v_row_old,'')))<>length(v_row_old)
       or (length(v_definition)-length(replace(v_definition,v_group_old,'')))<>length(v_group_old)
       or (length(v_definition)-length(replace(v_definition,v_member_old,'')))<>length(v_member_old) then
      raise exception 'Reference checks changed; refusing unsafe selective validation replacement';
    end if;
    v_definition := replace(replace(replace(replace(v_definition,v_from,v_to),
      v_row_old,v_row_new),v_group_old,v_group_new),v_member_old,v_member_new);
    if v_function='public.drinking_window_draft_issues(uuid)'::regprocedure then
      if (length(v_definition)-length(replace(v_definition,v_links_old,'')))<>length(v_links_old) then
        raise exception 'Reference evidence check changed; refusing unsafe selective validation replacement';
      end if;
      v_definition := replace(v_definition,v_links_old,v_links_new);
    end if;
    execute v_definition;
  end loop;
end;
$migration$;
revoke all on function private.drinking_window_revision_structure_issues(uuid),
  private.drinking_window_revision_eligibility_issues(uuid)
from public,anon,authenticated,powersync_role;

-- Only overlap reports from the assembled state belong here; candidate-level
-- evidence and review reports are checked separately against their origin.
create function private.drinking_window_revision_overlap_issues(p_version_id uuid)
returns table(check_name text,issue_code text,subject_kind text,subject_id uuid,related_id uuid)
language sql stable security definer set search_path = '' as $$
  select 'structure'::text,i.issue_code,i.subject_kind,i.subject_id,i.related_id
  from private.drinking_window_revision_structure_issues(p_version_id) i
  where i.issue_code in ('all_scope_overlap','membership_group_overlap')
  union all
  select 'eligibility'::text,i.issue_code,i.subject_kind,i.subject_id,i.related_id
  from private.drinking_window_revision_eligibility_issues(p_version_id) i
  where i.issue_code='membership_place_overlap'
$$;
revoke all on function private.drinking_window_revision_overlap_issues(uuid)
from public,anon,authenticated,powersync_role;

-- Make the preparation preview show both the scoped source/review issues and
-- the conflicts in the complete prospective state. It remains explicitly
-- marked not publication-ready until the publisher is implemented.
do $migration$
declare
  v_definition text;
  v_old text := $old$      'changes',coalesce((select pg_catalog.jsonb_agg$old$;
  v_new text := $new$      'candidate_issues',coalesce((select pg_catalog.jsonb_agg(pg_catalog.to_jsonb(i)
        order by i.change_id,i.issue_code,i.subject_id)
        from private.drinking_window_revision_candidate_issues(p_version_id) i),'[]'::jsonb),
      'overlap_issues',coalesce((select pg_catalog.jsonb_agg(pg_catalog.to_jsonb(i)
        order by i.issue_code,i.subject_id,i.related_id)
        from private.drinking_window_revision_overlap_issues(p_version_id) i),'[]'::jsonb),
      'changes',coalesce((select pg_catalog.jsonb_agg$new$;
begin
  select pg_catalog.pg_get_functiondef('private.preview_drinking_window_revision(uuid)'::regprocedure) into v_definition;
  if (length(v_definition)-length(replace(v_definition,v_old,'')))<>length(v_old) then
    raise exception 'Revision preview changed; refusing unsafe validation replacement';
  end if;
  execute replace(v_definition,v_old,v_new);
end;
$migration$;

commit;
