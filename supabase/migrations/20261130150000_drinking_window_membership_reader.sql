begin;

-- Legacy versions own their rows; selective versions reference immutable
-- rows through the membership table. Never combine both representations.
create function private.drinking_window_version_contains(p_version_id uuid,p_row_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select case when exists (select 1 from private.drinking_window_version_lineage l where l.version_id=p_version_id)
    then exists (select 1 from private.drinking_window_version_members m
      where m.version_id=p_version_id and m.reference_row_id=p_row_id)
    else exists (select 1 from public.drinking_window_reference_rows r
      where r.version_id=p_version_id and r.id=p_row_id) end
$$;
revoke all on function private.drinking_window_version_contains(uuid,uuid)
from public,anon,authenticated,powersync_role;
grant execute on function private.drinking_window_version_contains(uuid,uuid) to service_role;

-- Resolve membership once per query and keep the existing vintage/region
-- lookup selective, rather than calling a definer function for every row.
create function private.drinking_window_version_rows(
  p_version_id uuid,p_region_id uuid,p_color text,p_vintage integer
)
returns setof public.drinking_window_reference_rows
language sql stable security definer set search_path = '' as $$
  select r.* from public.drinking_window_reference_rows r
  where r.version_id=p_version_id and r.region_id=p_region_id
    and r.wine_color=p_color and r.vintage_year=p_vintage
    and not exists (select 1 from private.drinking_window_version_lineage l where l.version_id=p_version_id)
  union all
  select r.* from private.drinking_window_version_members m
  join public.drinking_window_reference_rows r on r.id=m.reference_row_id
  where m.version_id=p_version_id and r.region_id=p_region_id
    and r.wine_color=p_color and r.vintage_year=p_vintage
    and exists (select 1 from private.drinking_window_version_lineage l where l.version_id=p_version_id)
$$;
revoke all on function private.drinking_window_version_rows(uuid,uuid,text,integer)
from public,anon,authenticated,powersync_role;
grant execute on function private.drinking_window_version_rows(uuid,uuid,text,integer) to service_role;

-- Preserve all current match ranking and classification rules. The targeted
-- replacements are checked exactly once so a changed selector cannot be
-- silently overwritten by an out-of-date migration.
do $migration$
declare
  v_definition text;
  v_old text := $old$from public.drinking_window_reference_rows r
        where r.version_id = p_version_id
          and r.region_id = p_region_id$old$;
  v_new text := $new$from private.drinking_window_version_rows(p_version_id,p_region_id,p_wine_color,p_vintage_year) r
        where r.region_id = p_region_id$new$;
  v_group_old text := $old$p_wine_id, p_version_id, r.ageing_group_id, exists ($old$;
  v_group_new text := $new$p_wine_id, r.version_id, r.ageing_group_id, exists ($new$;
begin
  select pg_catalog.pg_get_functiondef(
    'private.drinking_window_preview_draft_match_for_wine(uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,integer,uuid)'::regprocedure)
  into v_definition;
  if (length(v_definition)-length(replace(v_definition,v_old,'')))<>length(v_old)
     or (length(v_definition)-length(replace(v_definition,v_group_old,'')))<>length(v_group_old) then
    raise exception 'Wine selector changed; refusing unsafe membership reader replacement';
  end if;
  execute replace(replace(v_definition,v_old,v_new),v_group_old,v_group_new);

  select pg_catalog.pg_get_functiondef(
    'public.drinking_window_preview_draft_match(uuid,uuid,uuid,uuid,uuid,uuid,text,integer,uuid,integer)'::regprocedure)
  into v_definition;
  if (length(v_definition)-length(replace(v_definition,v_old,'')))<>length(v_old) then
    raise exception 'Parameter selector changed; refusing unsafe membership reader replacement';
  end if;
  execute replace(v_definition,v_old,v_new);
end;
$migration$;

-- Fetch the rationale from the row selected through the membership-aware
-- matcher, not by requiring its original version to equal the snapshot.
do $migration$
declare
  v_definition text;
  v_old text := $old$where r.id = v_match.reference_row_id and r.version_id = v_version.id;$old$;
  v_new text := $new$where r.id = v_match.reference_row_id
      and private.drinking_window_version_contains(v_version.id,r.id);$new$;
begin
  select pg_catalog.pg_get_functiondef('private.drinking_window_active_match(uuid)'::regprocedure)
    into v_definition;
  if (length(v_definition)-length(replace(v_definition,v_old,'')))<>length(v_old) then
    raise exception 'Active selector changed; refusing unsafe membership reader replacement';
  end if;
  execute replace(v_definition,v_old,v_new);
end;
$migration$;

commit;
