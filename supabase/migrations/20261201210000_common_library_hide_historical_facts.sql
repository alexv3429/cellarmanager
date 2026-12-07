begin;

-- Historical revisions are available through version history, not presented
-- as if they were new drafts. A fact still present in the active reference
-- remains visible even if it also appears in older published versions.
create function private.common_library_fact_visible_in_subject(p_revision_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists(select 1 from public.common_library_fact_revisions r where r.id=p_revision_id and r.review_status<>'rejected')
    and (exists(select 1 from private.common_library_fact_version_members m
      join public.drinking_window_reference_versions v on v.id=m.version_id and v.status='active' where m.revision_id=p_revision_id)
      or not exists(select 1 from private.common_library_fact_version_members m
        join public.drinking_window_reference_versions v on v.id=m.version_id and v.status='superseded' where m.revision_id=p_revision_id))
$$;
revoke all on function private.common_library_fact_visible_in_subject(uuid) from public,anon,authenticated,powersync_role,service_role;

do $migration$
declare v_definition text;
  v_old text := $old$where r.subject_kind=p_kind and coalesce(r.wine_entity_id,r.place_id)=p_subject_id$old$;
  v_new text := $new$where r.subject_kind=p_kind and coalesce(r.wine_entity_id,r.place_id)=p_subject_id
      and private.common_library_fact_visible_in_subject(r.id)$new$;
begin
  select pg_catalog.pg_get_functiondef('public.get_common_library_subject_facts(text,uuid,integer,integer)'::regprocedure) into v_definition;
  if v_definition is null or (length(v_definition)-length(replace(v_definition,v_old,'')))<>2*length(v_old) then
    raise exception 'Fact reader changed; refusing unsafe history filtering'; end if;
  execute replace(v_definition,v_old,v_new);
end;
$migration$;

commit;
