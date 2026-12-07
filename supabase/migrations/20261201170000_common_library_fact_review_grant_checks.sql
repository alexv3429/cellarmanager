begin;

-- A re-granted curator permission does not retroactively validate a review
-- made before the current grant. This matches historical window restoration.
do $migration$
declare v_definition text;
  v_old text := $old$where d.revision_id=c.candidate_revision_id and d.content_sha256=c.candidate_sha256)$old$;
  v_new text := $new$where d.revision_id=c.candidate_revision_id and d.content_sha256=c.candidate_sha256
          and d.reviewed_at>=e.granted_at)$new$;
begin
  select pg_catalog.pg_get_functiondef('private.common_library_fact_revision_issues(uuid)'::regprocedure) into v_definition;
  if v_definition is null or (length(v_definition)-length(replace(v_definition,v_old,'')))<>length(v_old) then
    raise exception 'Fact review checks changed; refusing unsafe curator grant replacement';
  end if;
  execute replace(v_definition,v_old,v_new);
end;
$migration$;

commit;
