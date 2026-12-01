begin;

-- Show the exact selected fact changes and the complete unmodified baseline
-- before a curator checks or publishes a fact-only revision.
do $migration$
declare v_definition text;
  v_old text := $old$CREATE OR REPLACE FUNCTION public.preview_common_library_fact_revision($old$;
  v_new text := $new$CREATE OR REPLACE FUNCTION private.preview_common_library_fact_revision_base($new$;
begin
  select pg_catalog.pg_get_functiondef('public.preview_common_library_fact_revision(uuid)'::regprocedure) into v_definition;
  if v_definition is null or (length(v_definition)-length(replace(v_definition,v_old,'')))<>length(v_old) then
    raise exception 'Fact preview changed; refusing unsafe impact replacement'; end if;
  execute replace(v_definition,v_old,v_new);
end;
$migration$;
revoke all on function private.preview_common_library_fact_revision_base(uuid) from public,anon,authenticated,powersync_role,service_role;

create or replace function public.preview_common_library_fact_revision(p_version_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_preview jsonb; v_base uuid; v_summary jsonb; v_windows bigint;
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  v_preview:=private.preview_common_library_fact_revision_base(p_version_id);
  select base_version_id into v_base from private.drinking_window_version_lineage where version_id=p_version_id;
  select pg_catalog.jsonb_build_object(
    'additions',count(*) filter(where action='add'), 'corrections',count(*) filter(where action='modify'),
    'removals',0,'unchanged',(select count(*) from private.common_library_fact_version_members m
      where m.version_id=v_base and not exists(select 1 from private.common_library_fact_revision_changes c
        where c.version_id=p_version_id and c.previous_revision_id=m.revision_id))) into v_summary
    from private.common_library_fact_revision_changes where version_id=p_version_id;
  select count(*) into v_windows from private.drinking_window_version_members where version_id=p_version_id;
  return v_preview||pg_catalog.jsonb_build_object('fact_summary',v_summary,'unchanged_windows',v_windows);
end;
$$;

commit;
