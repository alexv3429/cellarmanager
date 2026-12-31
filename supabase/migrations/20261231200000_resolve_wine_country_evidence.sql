-- Only country equivalence changes. The caller still requires independent
-- evidence of the product, its place, grade, color, format and vintage.
create or replace function private.wine_product_same_place(
  wine_ids uuid[], resolved uuid, region uuid, wine_place text,
  source_place text, source_region text, country text, full_designation boolean,
  reviewed_component boolean default false
) returns boolean language plpgsql stable set search_path='' as $$
declare
  places uuid[] := private.wine_product_place_ids(source_place,'appellation');
  regions uuid[];
  target uuid;
  profile_place text := private.common_library_identity_text(source_place);
  code text;
  countries uuid[];
  registered_code text;
begin
  -- A reviewed short name plus a direct source alias can corroborate an
  -- annotated designation, never a choice between competing appellations.
  if reviewed_component and cardinality(places)=0 and strpos(source_place,' — ')>0 then
    places:=private.wine_product_place_ids(split_part(source_place,' — ',1),'appellation');
    if cardinality(places)<>1 or exists (
      select from regexp_split_to_table(source_place,' — | / ') with ordinality part(value,n)
      where n>1 and not (private.wine_product_place_ids(value,'appellation') <@ places)
    ) then return false; end if;
  end if;
  target:=coalesce(wine_ids[1],places[1]);
  if cardinality(wine_ids)>1 or cardinality(places)>1
    or (resolved is not null and wine_ids[1]<>resolved) then return false; end if;
  -- Compare countries as codes, never as appellation evidence. Preserve
  -- explicit ISO codes and recognize common language forms even when the
  -- catalogue has no country row yet. No prefix, parent or fuzzy lookup.
  code:=case lower(btrim(country))
    when 'france' then 'FR'
    when 'italie' then 'IT' when 'italy' then 'IT' when 'italia' then 'IT'
    when 'espagne' then 'ES' when 'spain' then 'ES' when 'españa' then 'ES'
    when 'allemagne' then 'DE' when 'germany' then 'DE' when 'deutschland' then 'DE'
    else case when btrim(country) ~ '^[A-Za-z]{2}$' then upper(btrim(country)) end end;
  countries:=private.wine_product_place_ids(country,'country');
  if cardinality(countries)>1 then return false; end if;
  if cardinality(countries)=1 then
    select p.country_code into registered_code from public.enrichment_places p where p.id=countries[1];
    if registered_code is null or (code is not null and registered_code<>code) then return false; end if;
    code:=registered_code;
  end if;
  -- An unknown spelling must not turn a country contradiction into NULL.
  code:=coalesce(code,upper(nullif(btrim(country),'')));
  regions:=private.wine_product_place_ids(split_part(translate(source_region,'–','—'),'—',1),'region');
  if cardinality(regions)>1 or exists(select from public.enrichment_places p
      where p.id in (target,region,regions[1]) and p.country_code<>code) then return false; end if;
  if target is not null then
    if (region is not null and not private.drinking_window_place_contains(region,target))
       or (regions[1] is not null and not private.drinking_window_place_contains(regions[1],target))
       then return false; end if;
  elsif region is not null and regions[1] is not null and region<>regions[1]
    and not private.drinking_window_place_contains(region,regions[1])
    and not private.drinking_window_place_contains(regions[1],region) then return false;
  end if;
  -- An inferred ID can contradict a textual fallback, never establish it.
  if wine_ids[1]=places[1] then return true; end if;
  -- The household resolver can return the base instead of a separately
  -- indexed classified sibling (abbreviated vs spelled-out grade). Require
  -- the identical classified name, exact base and same geographic parent.
  if wine_ids[1] is null and wine_place=profile_place and wine_place ~ ' (premier|grand) cru$'
    and exists(select from public.enrichment_places base
      join public.enrichment_places ranked on ranked.parent_id=base.parent_id
      where base.id=resolved and ranked.id=places[1]
        and base.normalized_name=regexp_replace(wine_place,' (premier|grand) cru$','')
        and private.common_library_identity_text(ranked.canonical_name)=wine_place)
    then return true; end if;
  if coalesce(wine_ids[1],resolved)<>places[1]
    and not private.drinking_window_place_contains(coalesce(wine_ids[1],resolved),places[1])
    and not private.drinking_window_place_contains(places[1],coalesce(wine_ids[1],resolved))
    then return false; end if;
  -- Before a place is indexed, retain literal and classified designations.
  -- A compound field must repeat the complete corroborated vineyard label.
  return nullif(wine_place,'') is not null and (
    regexp_replace(wine_place,' (premier|grand) cru$','') =
      regexp_replace(profile_place,' (premier|grand) cru$','')
    or (full_designation and starts_with(profile_place,wine_place||' ')));
end;
$$;
