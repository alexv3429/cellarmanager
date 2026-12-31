begin;

-- Keep the editorial intake planner and the existing candidate shortlist.
-- Compare complete labels before scores: a containment match cannot compete
-- with a named site, and a missing suffix is not evidence for the base wine.
create function private.wine_product_label_matches(
  target text, label text, place text, color text
) returns boolean language sql immutable set search_path='' as $$
  with raw as (
    select target as name
    union all
    select regexp_replace(target,' [^ ]+$','')
    where color in ('red','white','rose') and
      private.canonical_enrichment_wine_color(substring(target from '[^ ]+$'))=color
    union all
    select regexp_replace(target,' (premier|grand) cru$','')
    where target ~ ' (premier|grand) cru$' and
          substring(target from '(premier cru|grand cru)$')=substring(place from '(premier cru|grand cru)$')
  ), names as (
    select name from raw
    union all
    select substr(name,length(place)+2) from raw where starts_with(name,place||' ')
  )
  select exists(select from names where private.editorial_product_label(name)=label
    or (starts_with(name,'aux ') and substr(name,5)=label)
    or (color in ('red','white','rose')
        and private.canonical_enrichment_wine_color(split_part(name,' ',1))=color
        and private.editorial_product_label(substr(name,strpos(name,' ')+1))=label))
$$;
revoke all on function private.wine_product_label_matches(text,text,text,text)
  from public,anon,authenticated,powersync_role,service_role;
-- Dated names need not be aliases. Index only documents declaring a
-- transition; never promote the predecessor to an unrestricted synonym.
create function private.wine_product_rename_labels(doc jsonb)
returns text[] language sql immutable set search_path='' as $$
  select array(select distinct private.editorial_product_label(n->>'name')
    from jsonb_path_query(doc,'$.cuvees[*] ? (exists(@.name_history[0].name))') c
    cross join lateral jsonb_array_elements(jsonb_build_array(c) || (c->'name_history')) n
    order by 1)
$$;
revoke all on function private.wine_product_rename_labels(jsonb)
  from public,anon,authenticated,powersync_role,service_role;

create index wine_product_rename_documents on private.drinking_window_profile_exchanges
  using gin(private.wine_product_rename_labels(document))
  where document @? '$.cuvees[*].name_history[0].name';

create function private.wine_product_history(w public.wines, preferred uuid)
returns table(product_id uuid, canonical_name text)
language sql stable set search_path='' as $$
  with documents as materialized (
    select e.id,e.document from private.drinking_window_profile_exchanges e
    join private.common_library_owned_editorial_profiles a
      on a.exchange_id=e.id and a.document_sha256=e.document_sha256
    where e.document @? '$.cuvees[*].name_history[0].name'
      and private.wine_product_rename_labels(e.document) @> array[private.editorial_product_label(w.cuvee)]
  )
  select distinct p.id,p.canonical_name
  from documents d
  join private.common_library_profile_canonical_intake k
    on k.exchange_id=d.id and k.identity_kind='product'
  join public.wine_reference_products p on p.id=k.canonical_id
  join public.wine_reference_producers u on u.id=p.producer_id
  cross join lateral jsonb_array_elements(d.document->'cuvees') j(c)
  where (u.id=preferred or (preferred is null and
         private.common_library_identity_name_score(w.producer,u.canonical_name,true)>=0.99))
    and j.c->>'id'=k.profile_key and j.c ? 'name_history'
    and (private.editorial_product_label(j.c->>'name')=private.editorial_product_label(w.cuvee)
      or exists(select from jsonb_array_elements(case when jsonb_typeof(j.c->'name_history')='array'
        then j.c->'name_history' else '[]' end) h
        where private.editorial_product_label(h->>'name')=private.editorial_product_label(w.cuvee)))
$$;
revoke all on function private.wine_product_history(public.wines,uuid)
  from public,anon,authenticated,powersync_role,service_role;
-- One direct edge only. Distinguish an unknown spelling from an ambiguous
-- one, including an alias that shadows another canonical name.
create function private.wine_product_place_ids(label text, kind text)
returns uuid[] language sql stable set search_path='' as $$
  with keys as (
    select private.normalize_wine_reference_text(label) k
    union select private.common_library_identity_text(label)
  )
  select array(
    select p.id from keys join public.enrichment_places p on p.normalized_name=k
    where p.place_type=kind or (kind='region' and p.place_type='subregion')
    union
    select p.id from keys join public.enrichment_place_aliases z on z.normalized_value=k
    join public.enrichment_places p on p.id=z.place_id
    where p.place_type=kind or (kind='region' and p.place_type='subregion')
  )
$$;
revoke all on function private.wine_product_place_ids(text,text)
  from public,anon,authenticated,powersync_role,service_role;

-- Geography corroborates a designation; a fuzzy resolver hit or a shared
-- ancestor cannot prove two appellations equivalent. Grade and dated name
-- eligibility are checked separately, even when both IDs agree.
create function private.wine_product_same_place(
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
  -- Use the same country names as canonical profile intake. Composite
  -- regions can carry a narrower description after the dash.
  code:=case lower(btrim(country)) when 'france' then 'FR'
    when 'italie' then 'IT' when 'italy' then 'IT' when 'espagne' then 'ES'
    when 'spain' then 'ES' else upper(nullif(btrim(country),'')) end;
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
revoke all on function private.wine_product_same_place(uuid[],uuid,uuid,text,text,text,text,boolean,boolean)
  from public,anon,authenticated,powersync_role,service_role;

-- Only the wine path has format, vineyard and classification. Keep the
-- separate eight-argument intake path unchanged. Nothing learned here
-- writes a product, household link, public alias or profile mapping.
create function private.common_library_best_product(
  w public.wines, region_id uuid, appellation_id uuid, preferred uuid
) returns jsonb language sql stable set search_path='' as $$
  with input as materialized (
    select private.editorial_product_label(w.cuvee) label,
      private.common_library_identity_text(w.appellation) place,
      case when exists(select from private.household_appellation_identity_links h
        where h.household_id=w.household_id and h.appellation_id=$3
          and h.source_area=private.normalize_wine_reference_text(w.area)
          and h.source_appellation=private.normalize_wine_reference_text(w.appellation))
        then array[$3] else private.wine_product_place_ids(w.appellation,'appellation') end place_ids,
      private.canonical_enrichment_wine_color(w.color) hue,
      nullif(private.editorial_product_label(w.vineyard),'') site,
      substring(private.common_library_identity_text(concat_ws(' ',w.classification,w.appellation,w.cuvee))
        from '\m(premier cru|grand cru)\M') grade
  ), shortlist as materialized (
    select c.* from input i cross join lateral private.common_library_product_candidates(
      w.producer,w.cuvee,w.vintage,i.hue,region_id,appellation_id,preferred) c
  ), candidates as materialized (
    select c.*,private.editorial_product_label(p.canonical_name) name,
      -- An explicitly reviewed short name can corroborate a component
      -- of the canonical designation. Never reuse the anchor's release.
      exists(select from private.drinking_window_reviewed_release_anchors a
        where a.product_id=c.product_id and a.producer_id=c.producer_id
          and a.appellation_id=$3 and a.wine_color=private.canonical_enrichment_wine_color(w.color)
          and a.format_ml=w.format_ml and private.normalize_wine_reference_text(w.cuvee)=any(a.name_keys)
          and position(' '||private.editorial_product_label(w.cuvee)||' ' in
            ' '||private.editorial_product_label(p.canonical_name)||' ')>0) reviewed_component,
      private.common_library_identity_name_score(w.cuvee,p.canonical_name,false) name_score
    from (
      select * from shortlist
      union all
      -- Run alternate labels through the same color, place and release
      -- safeguards. Discovery alone cannot prove a dated association.
      select c.* from private.wine_product_history(w,preferred) h
      cross join input i cross join lateral private.common_library_product_candidates(
        w.producer,h.canonical_name,w.vintage,i.hue,region_id,appellation_id,preferred) c
      where c.product_id=h.product_id and not exists(
        select from shortlist s where s.product_id=c.product_id)
    ) c
    join public.wine_reference_products p on p.id=c.product_id
  ), documents as materialized (
    -- Restrict the graph before expanding JSON. Otherwise a generic plan
    -- can expand every authorized document for each individual wine.
    select p.product_id,p.name,p.reviewed_component,k.exchange_id,k.profile_key,e.document
    from candidates p
    join private.common_library_profile_canonical_intake k
      on k.identity_kind='product' and k.canonical_id=p.product_id
    join private.drinking_window_profile_exchanges e on e.id=k.exchange_id
    join private.common_library_owned_editorial_profiles a
      on a.exchange_id=e.id and a.document_sha256=e.document_sha256
  ), definitions as materialized (
    select e.product_id,e.name,e.reviewed_component,e.exchange_id,e.profile_key,j.c,e.document#>>'{producer,country}' country,
      private.editorial_product_label(j.c->>'name') label,
      private.canonical_enrichment_wine_color(j.c->>'color') hue,
      private.common_library_identity_text(j.c->>'appellation') place,
      coalesce(nullif(private.common_library_identity_text(j.c->>'classification'),''),
         substring(private.common_library_identity_text(concat_ws(' ',j.c->>'appellation',j.c->>'name'))
          from '\m(premier cru|grand cru)\M')) grade,
      case when j.c @? '$.name_history[0].name' or j.c @? '$.classification_history[0].classification' then
        (select t.periods from private.editorial_product_terms(j.c,e.document) t) end periods,
      -- The appellation and grade may be printed as part of a directly
      -- documented alias. Match the complete declaration, not a substring.
      exists(select from public.wine_reference_aliases al
        join lateral jsonb_array_elements_text(case when jsonb_typeof(j.c->'aliases')='array'
          then j.c->'aliases' else '[]' end) t on
          private.editorial_product_label(t.value)=private.editorial_product_label(al.alias_value)
        where al.entity_id=e.product_id and al.entity_type='product'
          and al.source_name='profile:'||e.exchange_id::text
          and private.editorial_product_label(t.value)=any(names.keys))
        and not exists(select from jsonb_array_elements(e.document->'cuvees') s
          where s->>'id'<>e.profile_key and
            (private.editorial_product_label(s->>'name')=any(names.keys)
             or exists(select from jsonb_array_elements_text(case when jsonb_typeof(s->'aliases')='array'
               then s->'aliases' else '[]' end) al
               where private.editorial_product_label(al.value)=any(names.keys))))
        and not exists(select from jsonb_array_elements(case when jsonb_typeof(j.c->'name_history')='array'
          then j.c->'name_history' else '[]' end) h
          where private.editorial_product_label(h->>'name')=any(names.keys)) unique_alias
    from documents e cross join input i
    cross join lateral (select array[i.label,i.place||' '||i.label,
      case when i.place like '% '||i.grade then i.label||' '||i.grade end] as keys) names
    cross join lateral jsonb_array_elements(e.document->'cuvees') j(c)
    where j.c->>'id'=e.profile_key and exists(
      select from jsonb_array_elements(e.document->'sources') s
      where j.c->'source_ids' ? (s->>'id'))
  ), anchors as materialized (
    -- An intake row attached to the wrong product is not an alias.
    select d.* from definitions d where d.name=d.label or exists(
      select from jsonb_array_elements(d.periods) h
      where h->>'kind'='name' and h->>'term'=d.name)
  ), evidence as materialized (
    select a.product_id, a.label, a.name, a.place,
      (a.hue=i.hue or a.hue='other' or i.hue='other') and
      (nullif(a.c->>'format_constraint_ml','') is null or
       a.c->>'format_constraint_ml'=w.format_ml::text) and
      (case when h.old_grade then h.dated_grade
        when a.grade in ('grand cru','premier cru') then a.grade=i.grade
        else i.grade is null or a.grade=i.grade or (a.grade is null and
           (i.place=a.place or exists(select from candidates c
             where c.product_id=a.product_id and c.place_support))) end) and
      (case when h.old_name or h.known_name then h.dated_name else true end) as compatible,
      private.wine_product_same_place(i.place_ids,appellation_id,region_id,i.place,
        a.c->>'appellation',a.c->>'region',a.country,
        a.place=a.label and i.label<>i.place and
          (private.wine_product_label_matches(a.label,i.label,i.place,i.hue) or a.unique_alias),
        a.reviewed_component and a.unique_alias) as same_place,
      h.dated_name,
      a.unique_alias and a.label=a.name as direct_alias
    from anchors a cross join input i
    cross join lateral (
      select bool_or(p->>'kind'='name' and p->>'term'=i.label) known_name,
        bool_or(p->>'kind'='name' and in_period) old_name,
        bool_or(p->>'kind'='grade' and in_period) old_grade,
        bool_or(p->>'kind'='name' and p->>'term'=i.label and in_period) dated_name,
        bool_or(p->>'kind'='grade' and p->>'term'=i.grade and in_period) dated_grade
      from jsonb_array_elements(a.periods) p
      cross join lateral (select private.editorial_period_covers(a.periods,p->>'kind',p->>'term',
        array[w.vintage]) in_period) b
    ) h
    -- A dated successor constrains the earlier row in either intake order.
    where not exists(select from anchors n cross join lateral jsonb_array_elements(n.periods) p
      where n.product_id=a.product_id and n.label<>a.label
        and p->>'kind'='name' and p->>'term'=a.label)
  ), assessed as materialized (
    select c.*,i.label,i.place,i.grade,v.named_alias,
      coalesce(v.proven,c.reviewed_component or private.wine_product_label_matches(c.name,i.label,i.place,i.hue)
        or exists(select from public.wine_reference_producers u where u.id=c.producer_id
          and starts_with(c.name,private.editorial_product_label(u.canonical_name)||' ')
          and private.wine_product_label_matches(
            substr(c.name,length(private.editorial_product_label(u.canonical_name))+2),
            i.label,i.place,i.hue))) as proven,
      coalesce(v.compatible,
        (i.grade is null and g.grade is null) or g.grade=i.grade
        or (g.grade is null and c.place_support),false)
        and (i.site is null or i.site=i.place or position(' '||i.site||' ' in ' '||c.name||' ')>0)
        and not (i.grade is not null and g.grade is not null and i.grade<>g.grade)
        as compatible
    from candidates c cross join input i
    cross join lateral (select substring(c.name from '\m(premier cru|grand cru)\M') grade) g
    cross join lateral (
      select bool_or(e.same_place and (e.direct_alias or e.dated_name)) named_alias,
        bool_and(coalesce(e.compatible,false)) and bool_or(coalesce(e.same_place,false)) compatible,
        bool_or(coalesce(e.same_place and (e.direct_alias or e.dated_name or
          private.wine_product_label_matches(e.label,i.label,i.place,i.hue)
          or (starts_with(e.label,e.place||' ') and
              private.editorial_product_label(substr(e.label,length(e.place)+2))=i.label)),false)) proven
      from evidence e where e.product_id=c.product_id
    ) v
  ), plausible as materialized (
    select c.*, proven and compatible and (producer_score>=0.90 or
      (producer_score>=0.84 and (place_support or release_id is not null))) as direct
    from assessed c
  ), ranked as (
    select p.*,row_number() over(order by direct desc,score desc,product_id) pos,
      count(*) filter(where direct) over() proofs,
      lead(score) over(order by direct desc,score desc,product_id) runner
    from plausible p
  )
  select coalesce((select jsonb_build_object(
    'status',case when r.compatible and (
      (r.direct and r.proofs=1 and not exists(
        select from plausible other where other.product_id<>r.product_id
          and (r.label=r.place or (other.compatible and (
            other.producer_id<>r.producer_id or
            -- Compare the supplied designation too. A redundant color or
            -- place in just one canonical label is not a distinguishing term.
            string_to_array(other.name,' ') @> string_to_array(r.label,' ')))))
        -- A longer sibling can fall below the trigram shortlist. The absence
        -- of a qualifier is not evidence against it, even for an exact name.
        and not exists(select from public.wine_reference_products s
          where s.producer_id=r.producer_id and s.id<>r.product_id
            and string_to_array(private.editorial_product_label(s.canonical_name),' ')
                @> string_to_array(case when r.named_alias then r.label else r.name end,' ')
            and not exists(select from public.wine_reference_supersessions x where x.predecessor_entity_id=s.id)
            and not exists(select from plausible o where o.product_id=s.id and not o.compatible
              and (r.grade is not null or o.name !~ '\m(premier cru|grand cru)\M'))))
      -- Keep independent spelling evidence, not an alias-only score.
      or (r.proofs=0 and r.score>=0.90 and (r.runner is null or r.score-r.runner>=0.10)
        and (r.producer_score>=0.90 or (r.producer_score>=0.84 and (r.place_support or r.release_id is not null)))
        and r.label<>r.place
        and r.name_score>=0.85 and r.producer_score>=0.95
        and (r.place_support or r.release_id is not null)
        and not exists(select from evidence e where e.product_id=r.product_id and e.label<>e.name)
        and not (string_to_array(r.label,' ') @> string_to_array(r.name,' '))
        and not (string_to_array(r.name,' ') @> string_to_array(r.label,' '))))
      then 'automatic' else 'ambiguous' end,
    'producer_id',r.producer_id,'product_id',r.product_id,'release_id',r.release_id,
    'score',r.score,'runner_up_score',r.runner) from ranked r where r.pos=1),
    jsonb_build_object('status','unmatched'))
$$;
revoke all on function private.common_library_best_product(public.wines,uuid,uuid,uuid)
  from public,anon,authenticated,powersync_role,service_role;
-- Replace only the final inference. Keep deliberate rejections, confirmed
-- links, household decisions and reviewed release vetoes on both sides.
do $migration$
declare
  body text:=pg_get_functiondef('private.drinking_window_wine_reference_lineage(public.wines)'::regprocedure);
  old_call text:=$old$private.common_library_best_product(p_wine.producer,p_wine.cuvee,p_wine.vintage,
    private.canonical_enrichment_wine_color(p_wine.color),v_region,v_appellation,v_producer,p_wine.appellation)$old$;
begin
  if (length(body)-length(replace(body,old_call,'')))/length(old_call)<>1 then
    raise exception 'Unexpected wine lineage resolver';
  end if;
  if strpos(body,'and not exists(select 1 from private.drinking_window_reviewed_release_anchors anchor')=0 then
    raise exception 'Unexpected wine lineage shortlist';
  end if;
  body:=replace(body,'and not exists(select 1 from private.drinking_window_reviewed_release_anchors anchor',
    'and not exists(select from private.wine_product_history(p_wine,v_producer))
     and not exists(select 1 from private.drinking_window_reviewed_release_anchors anchor');
  execute replace(body,old_call,'private.common_library_best_product(p_wine,v_region,v_appellation,v_producer)');
end $migration$;

commit;
