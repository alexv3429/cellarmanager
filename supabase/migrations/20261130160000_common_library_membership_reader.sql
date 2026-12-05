begin;

-- The curator library displays the currently published snapshot, even when
-- its facts originate in older immutable versions. Pending contributions
-- still come from their own drafts and do not become published by selection.
do $migration$
declare
  v_definition text;
  v_old text := $old$select r.*, v.status version_status, v.version_number
      from public.drinking_window_reference_rows r join public.drinking_window_reference_versions v on v.id=r.version_id
      where v.status in ('draft','active') and ($old$;
  v_new text := $new$select r.*, v.status version_status, v.version_number, v.id display_version_id
      from public.drinking_window_reference_rows r join public.drinking_window_reference_versions v on (
        (v.id=r.version_id and not exists (select 1 from private.drinking_window_version_lineage l where l.version_id=v.id))
        or (v.status='active' and exists (select 1 from private.drinking_window_version_members m
          where m.version_id=v.id and m.reference_row_id=r.id))
      )
      where v.status in ('draft','active') and ($new$;
  v_id_old text := $old$'id',r.id,'version_id',r.version_id,'version_number',r.version_number$old$;
  v_id_new text := $new$'id',r.id,'version_id',r.display_version_id,'version_number',r.version_number$new$;
begin
  select pg_catalog.pg_get_functiondef('public.get_common_library_subject(text,uuid,integer,integer)'::regprocedure)
    into v_definition;
  if (length(v_definition)-length(replace(v_definition,v_old,'')))<>length(v_old)
     or (length(v_definition)-length(replace(v_definition,v_id_old,'')))<>length(v_id_old) then
    raise exception 'Common library reader changed; refusing unsafe membership replacement';
  end if;
  execute replace(replace(v_definition,v_old,v_new),v_id_old,v_id_new);
end;
$migration$;

commit;
