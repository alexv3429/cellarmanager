begin;

-- Place contributions already resolve against the common canonical places.
-- Extend their existing exact-name resolution to reuse common aliases too.
-- COUNT still sees every candidate, so a canonical-name/alias collision is
-- quarantined rather than silently selecting one place. Appellation matching
-- retains the existing checked parent-region constraint.
do $migration$
declare
  v_definition text;
  v_old_region text := $old$      and p.normalized_name = private.normalize_wine_reference_text(
        case when v_profile.profile_kind = 'region'
          then v_profile.document #>> '{place,name}'
          else v_profile.document #>> '{place,region}' end);$old$;
  v_new_region text := $new$      and (p.normalized_name = private.normalize_wine_reference_text(
        case when v_profile.profile_kind = 'region'
          then v_profile.document #>> '{place,name}'
          else v_profile.document #>> '{place,region}' end)
        or exists (select 1 from public.enrichment_place_aliases alias
          where alias.place_id=p.id and alias.normalized_value=private.normalize_wine_reference_text(
            case when v_profile.profile_kind = 'region'
              then v_profile.document #>> '{place,name}'
              else v_profile.document #>> '{place,region}' end)));$new$;
  v_old_appellation text := $old$          and p.normalized_name = private.normalize_wine_reference_text(
            v_profile.document #>> '{place,name}')
          and private.drinking_window_place_contains(v_region_id,p.id);$old$;
  v_new_appellation text := $new$          and (p.normalized_name = private.normalize_wine_reference_text(
            v_profile.document #>> '{place,name}')
            or exists (select 1 from public.enrichment_place_aliases alias
              where alias.place_id=p.id and alias.normalized_value=private.normalize_wine_reference_text(
                v_profile.document #>> '{place,name}')))
          and private.drinking_window_place_contains(v_region_id,p.id);$new$;
begin
  select pg_catalog.pg_get_functiondef('public.preview_drinking_window_place_profile_exchange(uuid,uuid)'::regprocedure)
    into v_definition;
  if (length(v_definition)-length(replace(v_definition,v_old_region,'')))<>length(v_old_region)
    or (length(v_definition)-length(replace(v_definition,v_old_appellation,'')))<>length(v_old_appellation) then
    raise exception 'Place profile resolution changed; refusing unsafe replacement';
  end if;
  execute replace(replace(v_definition,v_old_region,v_new_region),v_old_appellation,v_new_appellation);
end;
$migration$;

commit;
