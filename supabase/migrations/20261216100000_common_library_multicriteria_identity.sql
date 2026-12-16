begin;

-- Shared identity matching is a read-through of the existing canonical graph.
-- It never creates identities, changes a cellar or turns an inference into a
-- curator decision. Existing explicit household decisions retain precedence.
create function private.common_library_identity_text(p_value text)
returns text language sql immutable parallel safe set search_path = '' as $$
  select btrim(regexp_replace(regexp_replace(
    private.normalize_wine_reference_text(p_value),
    '(^| )(1er cru|1c)( |$)', '\1premier cru\3', 'g'),
    '(^| )gc( |$)', '\1grand cru\2', 'g'));
$$;
revoke all on function private.common_library_identity_text(text)
  from public,anon,authenticated,powersync_role,service_role;

create function private.common_library_identity_name_score(p_source text,p_target text,p_producer boolean)
returns real language plpgsql immutable parallel safe set search_path = '' as $$
declare s text:=private.common_library_identity_text(p_source);
  t text:=private.common_library_identity_text(p_target); st text; tt text;
begin
  if length(s)<3 or length(t)<3 then return 0; end if;
  if s=t then return 1; end if;
  if not p_producer and (
      (s ~ '(^| )premier cru( |$)' and t ~ '(^| )grand cru( |$)')
      or (s ~ '(^| )grand cru( |$)' and t ~ '(^| )premier cru( |$)')) then
    return 0;
  end if;
  if p_producer then
    st:=private.wine_reference_producer_identity_terms(s);
    tt:=private.wine_reference_producer_identity_terms(t);
    if length(st)>=5 and st=tt then return 0.99; end if;
    if length(st)>=6 and length(tt)>=6
       and (position(' '||st||' ' in ' '||tt||' ')>0
         or position(' '||tt||' ' in ' '||st||' ')>0) then return 0.85; end if;
  else
    st:=regexp_replace(s,'^(le|la|les|l|des|du|de) ','');
    tt:=regexp_replace(t,'^(le|la|les|l|des|du|de) ','');
    if length(st)>=5 and st=tt then return 0.97; end if;
  end if;
  if length(st)>=8 and length(tt)>=8 and abs(length(st)-length(tt))<=2
      and least(extensions.word_similarity(st,tt),extensions.word_similarity(tt,st))>=0.80 then
    -- A spelling variant needs independent corroboration before automatic use.
    return 0.86;
  end if;
  if not p_producer and length(s)>=6 and length(t)>=6
       and (position(' '||s||' ' in ' '||t||' ')>0
         or position(' '||t||' ' in ' '||s||' ')>0) then
    return 0.93;
  end if;
  return greatest(extensions.similarity(s,t),extensions.similarity(coalesce(st,''),coalesce(tt,'')));
end;
$$;
revoke all on function private.common_library_identity_name_score(text,text,boolean)
  from public,anon,authenticated,powersync_role,service_role;

create index common_library_producer_identity_trgm_idx on public.wine_reference_producers
  using gin (private.common_library_identity_text(canonical_name) extensions.gin_trgm_ops);
create index common_library_product_identity_trgm_idx on public.wine_reference_products
  using gin (private.common_library_identity_text(canonical_name) extensions.gin_trgm_ops);
create index common_library_alias_identity_trgm_idx on public.wine_reference_aliases
  using gin (normalized_value extensions.gin_trgm_ops);
create index common_library_place_identity_trgm_idx on public.enrichment_places
  using gin (normalized_name extensions.gin_trgm_ops);

-- Scores are combined only after both producer and cuvée have plausible
-- names. A reliable household producer decision restricts the pool rather
-- than being overwritten. Equal or close candidates remain unresolved.
create function private.common_library_product_candidates(
  p_producer text,p_cuvee text,p_vintage integer,p_color text,
  p_region uuid,p_appellation uuid,p_preferred_producer uuid default null
) returns table(producer_id uuid,product_id uuid,release_id uuid,score real,
                producer_score real,cuvee_score real,place_support boolean)
language sql stable set search_path = '' as $$
  with producer_scores as materialized (
    select p.id,
      case when p_preferred_producer=p.id then 1::real else greatest(
        private.common_library_identity_name_score(p_producer,p.canonical_name,true),
        coalesce((select max(private.common_library_identity_name_score(p_producer,a.alias_value,true))
          from public.wine_reference_aliases a where a.entity_id=p.id and a.entity_type='producer'),0)) end ps
    from public.wine_reference_producers p
    where not exists(select 1 from public.wine_reference_supersessions x where x.predecessor_entity_id=p.id)
      and (p.id=p_preferred_producer or (p_preferred_producer is null
      and length(private.common_library_identity_text(p_producer))>=3 and (
        private.common_library_identity_text(p.canonical_name) OPERATOR(extensions.%) private.common_library_identity_text(p_producer)
        or private.common_library_identity_text(p.canonical_name) like '%'||private.common_library_identity_text(p_producer)||'%'
        or exists(select 1 from public.wine_reference_aliases a where a.entity_id=p.id and a.entity_type='producer'
          and (a.normalized_value OPERATOR(extensions.%) private.normalize_wine_reference_text(p_producer)
            or a.normalized_value=private.normalize_wine_reference_text(p_producer))))))
  ), candidates as materialized (
    select p.id producer_id,pr.id product_id,ps.ps,
      greatest(private.common_library_identity_name_score(p_cuvee,pr.canonical_name,false),
        coalesce((select max(private.common_library_identity_name_score(p_cuvee,a.alias_value,false))
          from public.wine_reference_aliases a where a.entity_id=pr.id and a.entity_type='product'),0)) cs,
      exists(select 1 from public.drinking_window_reference_rows r
        join public.drinking_window_reference_versions v on v.id=r.version_id
        where r.product_id=pr.id and (v.status='active' or exists(
          select 1 from private.common_library_editorial_window_shares sh where sh.reference_row_id=r.id
            and sh.content_sha256=private.common_library_editorial_window_fingerprint(r.id)))
        and (p_appellation is not null and r.appellation_id=p_appellation
          or p_region is not null and private.drinking_window_place_contains(p_region,r.region_id))) supported,
      (select min(re.id::text)::uuid from public.wine_reference_releases re
        where re.product_id=pr.id and re.vintage_year=p_vintage
          and not exists(select 1 from public.wine_reference_supersessions x where x.predecessor_entity_id=re.id)
        having count(*)=1) rid
    from producer_scores ps join public.wine_reference_producers p on p.id=ps.id
    join public.wine_reference_products pr on pr.producer_id=p.id
    where ps.ps>=0.78 and length(private.common_library_identity_text(p_cuvee))>=3
      and not exists(select 1 from public.wine_reference_supersessions x where x.predecessor_entity_id=pr.id)
      and (private.common_library_identity_text(pr.canonical_name) OPERATOR(extensions.%) private.common_library_identity_text(p_cuvee)
        or private.common_library_identity_text(pr.canonical_name) like '%'||private.common_library_identity_text(p_cuvee)||'%'
        or exists(select 1 from public.wine_reference_aliases a where a.entity_id=pr.id and a.entity_type='product'
          and (a.normalized_value OPERATOR(extensions.%) private.normalize_wine_reference_text(p_cuvee)
            or a.normalized_value=private.normalize_wine_reference_text(p_cuvee))))
      and (p_color is null
      or not exists(select 1 from public.drinking_window_reference_rows r
        join public.drinking_window_reference_versions v on v.id=r.version_id
        where r.product_id=pr.id and r.wine_color is not null and (v.status='active' or exists(
          select 1 from private.common_library_editorial_window_shares sh where sh.reference_row_id=r.id
            and sh.content_sha256=private.common_library_editorial_window_fingerprint(r.id))))
      or exists(select 1 from public.drinking_window_reference_rows r
        join public.drinking_window_reference_versions v on v.id=r.version_id
        where r.product_id=pr.id and r.wine_color=p_color and (v.status='active' or exists(
          select 1 from private.common_library_editorial_window_shares sh where sh.reference_row_id=r.id
            and sh.content_sha256=private.common_library_editorial_window_fingerprint(r.id)))))
      and (p_appellation is null
        or not exists(select 1 from public.drinking_window_reference_rows r
          join public.drinking_window_reference_versions v on v.id=r.version_id
          where r.product_id=pr.id and r.appellation_id is not null
            and (p_vintage is null or r.vintage_year=p_vintage)
            and (v.status='active' or exists(select 1 from private.common_library_editorial_window_shares sh
              where sh.reference_row_id=r.id and sh.content_sha256=private.common_library_editorial_window_fingerprint(r.id))))
        or exists(select 1 from public.drinking_window_reference_rows r
          join public.drinking_window_reference_versions v on v.id=r.version_id
          where r.product_id=pr.id and r.appellation_id=p_appellation
            and (p_vintage is null or r.vintage_year=p_vintage)
            and (v.status='active' or exists(select 1 from private.common_library_editorial_window_shares sh
              where sh.reference_row_id=r.id and sh.content_sha256=private.common_library_editorial_window_fingerprint(r.id)))))
  )
  select c.producer_id,c.product_id,c.rid,
    least(1::real,(0.5*c.ps+0.5*c.cs+case when c.supported then 0.04 else 0 end
      +case when c.rid is not null then 0.02 else 0 end)::real),c.ps,c.cs,c.supported
  from candidates c where c.cs>=0.80
  order by 4 desc,c.product_id;
$$;
revoke all on function private.common_library_product_candidates(text,text,integer,text,uuid,uuid,uuid)
  from public,anon,authenticated,powersync_role,service_role;

create function private.common_library_best_product(
  p_producer text,p_cuvee text,p_vintage integer,p_color text,
  p_region uuid,p_appellation uuid,p_preferred_producer uuid default null,p_appellation_text text default null
) returns jsonb language sql stable set search_path = '' as $$
  with ranked as materialized (
    select c.*,row_number() over(order by c.score desc,c.product_id) rank,
      lead(c.score) over(order by c.score desc,c.product_id) next_score
    from private.common_library_product_candidates(p_producer,p_cuvee,p_vintage,p_color,
      p_region,p_appellation,p_preferred_producer) c
  ), first as (select * from ranked where rank=1)
  select coalesce((select jsonb_build_object(
    'status',case when score>=0.90 and (next_score is null or score-next_score>=0.10)
      and (producer_score>=0.90 or (producer_score>=0.84 and (place_support or release_id is not null)))
      and (cuvee_score>=0.93 or (cuvee_score>=0.85 and producer_score>=0.95
        and (place_support or release_id is not null)))
      and not (private.common_library_identity_text(coalesce(p_cuvee,'')||' '||coalesce(p_appellation_text,'')) ~ '(^| )premier cru( |$)'
        and private.common_library_identity_text((select canonical_name from public.wine_reference_products where id=product_id)) ~ '(^| )grand cru( |$)')
      and not (private.common_library_identity_text(coalesce(p_cuvee,'')||' '||coalesce(p_appellation_text,'')) ~ '(^| )grand cru( |$)'
        and private.common_library_identity_text((select canonical_name from public.wine_reference_products where id=product_id)) ~ '(^| )premier cru( |$)')
      and (private.common_library_identity_text((select canonical_name from public.wine_reference_products where id=product_id)) !~ '(^| )(premier cru|grand cru)( |$)'
        or private.common_library_identity_text(coalesce(p_cuvee,'')||' '||coalesce(p_appellation_text,'')) ~ '(^| )(premier cru|grand cru)( |$)')
      and (private.common_library_identity_text(coalesce(p_cuvee,'')||' '||coalesce(p_appellation_text,'')) !~ '(^| )(premier cru|grand cru)( |$)'
        or private.common_library_identity_text((select canonical_name from public.wine_reference_products where id=product_id)) ~ '(^| )(premier cru|grand cru)( |$)'
        or place_support)
      then 'automatic' else 'ambiguous' end,
    'producer_id',producer_id,'product_id',product_id,'release_id',release_id,
    'score',score,'runner_up_score',next_score,'place_support',place_support)
    from first),jsonb_build_object('status','unmatched'));
$$;
revoke all on function private.common_library_best_product(text,text,integer,text,uuid,uuid,uuid,text)
  from public,anon,authenticated,powersync_role,service_role;

create function private.common_library_best_place(p_name text,p_kind text,p_region uuid default null)
returns uuid language sql stable set search_path = '' as $$
  with scores as materialized (
    select p.id,greatest(private.common_library_identity_name_score(p_name,p.canonical_name,false),
      coalesce((select max(private.common_library_identity_name_score(p_name,a.alias_value,false))
        from public.enrichment_place_aliases a where a.place_id=p.id),0)) score
    from public.enrichment_places p
    where ((p_kind='region' and p.place_type in ('region','subregion'))
      or (p_kind='appellation' and p.place_type='appellation'))
      and (p_region is null or p_kind<>'appellation' or private.drinking_window_place_contains(p_region,p.id))
      and length(private.common_library_identity_text(p_name))>=5
  ), ranked as (
    select *,lead(score) over(order by score desc,id) runner_up,
      row_number() over(order by score desc,id) rank from scores where score>=0.80
  )
  select id from ranked where rank=1 and score>=0.90 and (runner_up is null or score-runner_up>=0.10);
$$;
revoke all on function private.common_library_best_place(text,text,uuid)
  from public,anon,authenticated,powersync_role,service_role;

alter function private.household_resolved_region(uuid,text) rename to household_resolved_region_before_multicriteria;
revoke all on function private.household_resolved_region_before_multicriteria(uuid,text)
  from public,anon,authenticated,powersync_role,service_role;
create function private.household_resolved_region(p_household_id uuid,p_area text)
returns uuid language sql stable set search_path = '' as $$
  select coalesce(private.household_resolved_region_before_multicriteria(p_household_id,p_area),
    private.common_library_best_place(p_area,'region',null));
$$;
revoke all on function private.household_resolved_region(uuid,text)
  from public,anon,authenticated,powersync_role,service_role;

alter function private.household_resolved_appellation(uuid,text,text) rename to household_resolved_appellation_before_multicriteria;
revoke all on function private.household_resolved_appellation_before_multicriteria(uuid,text,text)
  from public,anon,authenticated,powersync_role,service_role;
create function private.household_resolved_appellation(p_household_id uuid,p_area text,p_appellation text)
returns uuid language plpgsql stable set search_path = '' as $$
declare v_existing uuid; v_region uuid;
begin
  v_existing:=private.household_resolved_appellation_before_multicriteria(p_household_id,p_area,p_appellation);
  if v_existing is not null then return v_existing; end if;
  -- Classification is not a spelling variation: never reduce a Grand Cru or
  -- an unresolved Premier Cru to a similarly named village appellation.
  if private.common_library_identity_text(p_appellation) ~ '(^| )(grand cru|premier cru)( |$)' then
    return null;
  end if;
  v_region:=private.household_resolved_region(p_household_id,p_area);
  if v_region is null then return null; end if;
  return private.common_library_best_place(p_appellation,'appellation',v_region);
end;
$$;
revoke all on function private.household_resolved_appellation(uuid,text,text)
  from public,anon,authenticated,powersync_role,service_role;

-- A fuzzy region must agree with an independently known appellation. An
-- explicit household choice or exact existing mapping keeps its old behavior.
create function private.common_library_region_for_wine(p_household_id uuid,p_area text,p_appellation text)
returns uuid language plpgsql stable set search_path = '' as $$
declare v_old uuid; v_candidate uuid; v_appellation uuid;
begin
  v_old:=private.household_resolved_region_before_multicriteria(p_household_id,p_area);
  if v_old is not null then return v_old; end if;
  v_candidate:=private.household_resolved_region(p_household_id,p_area);
  if v_candidate is null then return null; end if;
  v_appellation:=private.household_resolved_appellation_before_multicriteria(p_household_id,p_area,p_appellation);
  if v_appellation is not null and not private.drinking_window_place_contains(v_candidate,v_appellation) then
    return null;
  end if;
  return v_candidate;
end;
$$;
revoke all on function private.common_library_region_for_wine(uuid,text,text)
  from public,anon,authenticated,powersync_role,service_role;

do $$
declare v_definition text; v_old text; v_new text;
begin
  select pg_get_functiondef('private.drinking_window_wine_context(uuid)'::regprocedure) into v_definition;
  v_old:='v_region_id := private.household_resolved_region(v_wine.household_id,v_wine.area);';
  v_new:='v_region_id := private.common_library_region_for_wine(v_wine.household_id,v_wine.area,v_wine.appellation);';
  if position(v_old in v_definition)=0 then raise exception 'Wine context region hook missing'; end if;
  execute replace(v_definition,v_old,v_new);
  select pg_get_functiondef('public.get_wine_editorial_identity(uuid)'::regprocedure) into v_definition;
  v_old:='v_region:=private.household_resolved_region(v_wine.household_id,v_wine.area);';
  v_new:='v_region:=private.common_library_region_for_wine(v_wine.household_id,v_wine.area,v_wine.appellation);';
  if position(v_old in v_definition)=0 then raise exception 'Editorial identity region hook missing'; end if;
  execute replace(v_definition,v_old,v_new);
end;
$$;

alter function private.drinking_window_wine_reference_lineage(public.wines)
  rename to drinking_window_wine_reference_lineage_before_multicriteria;
revoke all on function private.drinking_window_wine_reference_lineage_before_multicriteria(public.wines)
  from public,anon,authenticated,powersync_role,service_role;
create function private.drinking_window_wine_reference_lineage(p_wine public.wines)
returns table(producer_id uuid,product_id uuid,release_id uuid)
language plpgsql stable set search_path = '' as $$
declare v_producer uuid; v_product uuid; v_release uuid; v_region uuid; v_appellation uuid; v_match jsonb;
  v_remembered record;
begin
  select l.producer_id,l.product_id,l.release_id into v_producer,v_product,v_release
    from private.drinking_window_wine_reference_lineage_before_multicriteria(p_wine) l;
  -- An explicit reference, including a stale or incompatible one, is never
  -- silently replaced. Existing cellar cuvée decisions always win as well.
  if p_wine.wine_reference_id is not null or v_product is not null then
    if v_producer is not null then return query select v_producer,v_product,v_release; end if;
    return;
  end if;
  -- A deliberate unlink or rejection for this exact source identity must not
  -- be immediately undone by a new automatic inference.
  if exists(select 1 from private.household_wine_identity_decisions d
      where d.household_id=p_wine.household_id and d.wine_id=p_wine.id
        and d.source_fingerprint=private.wine_reference_source_fingerprint(p_wine)
        and d.action='remove')
    or exists(select 1 from public.wine_reference_match_decisions d
      where d.household_id=p_wine.household_id and d.wine_id=p_wine.id
        and d.source_fingerprint=private.wine_reference_source_fingerprint(p_wine)
        and d.decision='rejected') then
    if v_producer is not null then return query select v_producer,null::uuid,null::uuid; end if;
    return;
  end if;
  -- Reuse an explicit household correction only for the same source identity,
  -- vintage and format. The original decision stays private and is not copied
  -- to the new wine. Multiple choices or a producer conflict are ambiguous.
  with remembered as (
    select coalesce(pr.producer_id,rp.producer_id) producer_id,coalesce(pr.id,rp.id) product_id,
      case when sibling.wine_reference_type='release' then r.id end release_id
    from public.wines sibling
    join private.household_wine_identity_decisions d on d.household_id=sibling.household_id
      and d.wine_id=sibling.id and d.action='link' and d.reference_id=sibling.wine_reference_id
      and d.reference_type=sibling.wine_reference_type
      and d.source_fingerprint=private.wine_reference_source_fingerprint(sibling)
    left join public.wine_reference_products pr on sibling.wine_reference_type='product' and pr.id=sibling.wine_reference_id
    left join public.wine_reference_releases r on sibling.wine_reference_type='release' and r.id=sibling.wine_reference_id
    left join public.wine_reference_products rp on rp.id=r.product_id
    where sibling.household_id=p_wine.household_id and sibling.id<>p_wine.id
      and sibling.merged_into_wine_id is null and sibling.wine_reference_id is not null
      and private.normalize_wine_reference_text(sibling.producer)=private.normalize_wine_reference_text(p_wine.producer)
      and private.normalize_wine_reference_text(sibling.cuvee)=private.normalize_wine_reference_text(p_wine.cuvee)
      and private.normalize_wine_reference_text(sibling.appellation)=private.normalize_wine_reference_text(p_wine.appellation)
      and private.normalize_wine_reference_text(sibling.area)=private.normalize_wine_reference_text(p_wine.area)
      and private.canonical_enrichment_wine_color(sibling.color)=private.canonical_enrichment_wine_color(p_wine.color)
      and sibling.vintage is not distinct from p_wine.vintage and sibling.format_ml=p_wine.format_ml
  ) select min(m.producer_id::text)::uuid producer_id,min(m.product_id::text)::uuid product_id,
      case when count(distinct m.release_id)=1 then min(m.release_id::text)::uuid end release_id
    into v_remembered from remembered m where m.product_id is not null having count(distinct m.product_id)=1;
  if found then
    if v_producer is not null and v_producer<>v_remembered.producer_id then
      return query select v_producer,null::uuid,null::uuid;
    else return query select v_remembered.producer_id,v_remembered.product_id,v_remembered.release_id; end if;
    return;
  end if;
  -- Most cellar names have no plausible shared cuvée yet. Use the same
  -- indexed shortlist as the scorer before resolving geography or anchors.
  if length(private.common_library_identity_text(p_wine.cuvee))<3 or
    (not exists(select 1 from public.wine_reference_products p
       where private.common_library_identity_text(p.canonical_name) OPERATOR(extensions.%) private.common_library_identity_text(p_wine.cuvee)
          or private.common_library_identity_text(p.canonical_name) like '%'||private.common_library_identity_text(p_wine.cuvee)||'%')
     and not exists(select 1 from public.wine_reference_aliases a where a.entity_type='product'
       and (a.normalized_value OPERATOR(extensions.%) private.normalize_wine_reference_text(p_wine.cuvee)
         or a.normalized_value=private.normalize_wine_reference_text(p_wine.cuvee)))) then
    if v_producer is not null then return query select v_producer,null::uuid,null::uuid; end if;
    return;
  end if;
  -- Conflicting confirmed sibling wines are evidence of an ambiguity, not a
  -- reason to silently prefer a textually similar canonical product.
  if exists(select 1 from public.wines sibling
      where sibling.household_id=p_wine.household_id and sibling.id<>p_wine.id
        and sibling.merged_into_wine_id is null and sibling.wine_reference_id is not null
        and private.normalize_wine_reference_text(sibling.producer)=private.normalize_wine_reference_text(p_wine.producer)
        and private.normalize_wine_reference_text(sibling.cuvee)=private.normalize_wine_reference_text(p_wine.cuvee)
        and (private.normalize_wine_reference_text(sibling.appellation)<>private.normalize_wine_reference_text(p_wine.appellation)
          or private.canonical_enrichment_wine_color(sibling.color) is distinct from private.canonical_enrichment_wine_color(p_wine.color)))
    or (select count(distinct coalesce(pr.id,r.product_id,rp.product_id))
      from public.wines sibling
      left join public.wine_reference_products pr on sibling.wine_reference_type='product' and pr.id=sibling.wine_reference_id
      left join public.wine_reference_releases r on sibling.wine_reference_type='release' and r.id=sibling.wine_reference_id
      left join public.wine_reference_packages pkg on sibling.wine_reference_type='package' and pkg.id=sibling.wine_reference_id
      left join public.wine_reference_releases rp on rp.id=pkg.release_id
      where sibling.household_id=p_wine.household_id and sibling.id<>p_wine.id
        and sibling.merged_into_wine_id is null and sibling.wine_reference_id is not null
        and private.normalize_wine_reference_text(sibling.producer)=private.normalize_wine_reference_text(p_wine.producer)
        and private.normalize_wine_reference_text(sibling.cuvee)=private.normalize_wine_reference_text(p_wine.cuvee))>1 then
    if v_producer is not null then return query select v_producer,null::uuid,null::uuid; end if;
    return;
  end if;
  v_region:=private.common_library_region_for_wine(p_wine.household_id,p_wine.area,p_wine.appellation);
  v_appellation:=private.household_resolved_appellation(p_wine.household_id,p_wine.area,p_wine.appellation);
  if v_producer is not null and (select count(distinct a.product_id)
      from private.drinking_window_reviewed_release_anchors a where a.producer_id=v_producer
        and exists(select 1 from unnest(a.name_keys) k
          where private.common_library_identity_name_score(p_wine.cuvee,k,false)>=0.90))>1 then
    return query select v_producer,null::uuid,null::uuid;
    return;
  end if;
  -- Existing reviewed release anchors contain essential colour, format,
  -- classification and vintage constraints. A fuzzy match must never bypass
  -- a conflicting or ambiguous anchor for the same local name.
  if v_producer is not null and exists(select 1 from private.drinking_window_reviewed_release_anchors a
      where a.producer_id=v_producer and a.vintage_year=p_wine.vintage
        and private.normalize_wine_reference_text(p_wine.cuvee)=any(a.name_keys)) then
    return query select v_producer,null::uuid,null::uuid;
    return;
  end if;
  v_match:=private.common_library_best_product(p_wine.producer,p_wine.cuvee,p_wine.vintage,
    private.canonical_enrichment_wine_color(p_wine.color),v_region,v_appellation,v_producer,p_wine.appellation);
  if v_match->>'status'='automatic' then
    if (select count(distinct a.product_id) from private.drinking_window_reviewed_release_anchors a
        where a.producer_id=(v_match->>'producer_id')::uuid
          and exists(select 1 from unnest(a.name_keys) k
            where private.common_library_identity_name_score(p_wine.cuvee,k,false)>=0.90))>1 then
      return query select (v_match->>'producer_id')::uuid,null::uuid,null::uuid;
      return;
    end if;
    if exists(select 1 from private.drinking_window_reviewed_release_anchors a
        where a.product_id=(v_match->>'product_id')::uuid and a.vintage_year=p_wine.vintage) then
      return query select (v_match->>'producer_id')::uuid,null::uuid,null::uuid;
      return;
    end if;
    return query select (v_match->>'producer_id')::uuid,(v_match->>'product_id')::uuid,
      nullif(v_match->>'release_id','')::uuid;
  elsif v_producer is not null then return query select v_producer,null::uuid,null::uuid;
  end if;
end;
$$;
revoke all on function private.drinking_window_wine_reference_lineage(public.wines)
  from public,anon,authenticated,powersync_role,service_role;

-- Extend the existing household review instead of creating a second review
-- interface. Ambiguous or weaker matches remain suggestions, never writes.
alter function public.preview_household_wine_identity_reconciliation(uuid[])
  rename to preview_wine_identity_reconciliation_before_multicriteria;
revoke all on function public.preview_wine_identity_reconciliation_before_multicriteria(uuid[])
  from public,anon,authenticated,powersync_role,service_role;
create function public.preview_household_wine_identity_reconciliation(p_wine_ids uuid[])
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_old jsonb; v_result jsonb:='[]'::jsonb; v_item jsonb; v_wine public.wines%rowtype;
  v_producer uuid; v_region uuid; v_appellation uuid; v_candidates jsonb; v_count integer; v_automatic boolean;
begin
  -- The original function performs all household, ownership and input checks.
  v_old:=public.preview_wine_identity_reconciliation_before_multicriteria(p_wine_ids);
  for v_item in select value from jsonb_array_elements(v_old) loop
    select * into v_wine from public.wines where id=(v_item->>'wine_id')::uuid;
    select exists(select 1 from private.drinking_window_wine_reference_lineage(v_wine) l
      where l.product_id is not null) into v_automatic;
    v_item:=v_item||jsonb_build_object('automatic',v_automatic);
    if (v_item->>'candidate_count')::integer=0 then
      select l.producer_id into v_producer from private.drinking_window_wine_reference_lineage_before_multicriteria(v_wine) l;
      v_region:=private.common_library_region_for_wine(v_wine.household_id,v_wine.area,v_wine.appellation);
      v_appellation:=private.household_resolved_appellation(v_wine.household_id,v_wine.area,v_wine.appellation);
      with candidates as materialized (
        select c.*,p.canonical_name producer_name,pr.canonical_name product_name,
          re.vintage_year,re.release_designator,
          row_number() over(order by c.score desc,c.product_id) rank
        from private.common_library_product_candidates(v_wine.producer,v_wine.cuvee,v_wine.vintage,
          private.canonical_enrichment_wine_color(v_wine.color),v_region,v_appellation,v_producer) c
        join public.wine_reference_producers p on p.id=c.producer_id
        join public.wine_reference_products pr on pr.id=c.product_id
        left join public.wine_reference_releases re on re.id=c.release_id
        where c.score>=0.80 and (v_wine.vintage is null or c.release_id is not null)
      ) select count(*)::integer,coalesce(jsonb_agg(jsonb_build_object(
        'reference_id',case when v_wine.vintage is null then product_id else release_id end,
        'reference_type',case when v_wine.vintage is null then 'product' else 'release' end,
        'producer_name',producer_name,'product_name',product_name,'vintage_year',vintage_year,
        'release_designator',release_designator,'match_basis','multicriteria') order by rank)
        filter(where rank<=5),'[]'::jsonb) into v_count,v_candidates from candidates;
      if v_count>0 then v_item:=v_item||jsonb_build_object('candidate_count',v_count,'candidates',v_candidates); end if;
    end if;
    v_result:=v_result||jsonb_build_array(v_item);
  end loop;
  return v_result;
end;
$$;
revoke all on function public.preview_household_wine_identity_reconciliation(uuid[])
  from public,anon,authenticated,powersync_role;
grant execute on function public.preview_household_wine_identity_reconciliation(uuid[]) to authenticated;

-- Spreadsheet rows use the same matcher as existing wines. Only a confident
-- shared product, the same vintage, colour and bottle format can nominate an
-- existing cellar wine; multiple existing wines remain an explicit ambiguity.
create function public.preview_common_library_import_matches(p_household_id uuid,p_rows jsonb)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_result jsonb;
begin
  perform private.require_household_member(p_household_id);
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) not between 1 and 100
     or octet_length(p_rows::text)>200000 then
    raise exception using errcode='22023',message='Choose 1 to 100 import rows';
  end if;
  if exists(select 1 from jsonb_to_recordset(p_rows) as r(record_number integer,producer text,cuvee text,
      vintage integer,color text,format_ml integer,area text,appellation text)
    where r.record_number is null or r.record_number<1 or length(coalesce(r.producer,'')) not between 1 and 200
      or length(coalesce(r.cuvee,'')) not between 1 and 200 or length(coalesce(r.color,'')) not between 1 and 80
      or r.format_ml is null or r.format_ml not between 1 and 30000
      or (r.vintage is not null and r.vintage not between 1800 and 2200)
      or length(coalesce(r.area,''))>200 or length(coalesce(r.appellation,''))>200)
    or (select count(*)<>count(distinct record_number) from jsonb_to_recordset(p_rows) as r(record_number integer)) then
    raise exception using errcode='22023',message='Invalid or duplicate import identity';
  end if;
  with source as materialized (
    select * from jsonb_to_recordset(p_rows) as r(record_number integer,producer text,cuvee text,
      vintage integer,color text,format_ml integer,area text,appellation text)
  ), cellar as materialized (
    select w.id,w.vintage,private.canonical_enrichment_wine_color(w.color) color,w.format_ml,
      nullif(public.get_wine_editorial_identity(w.id)->>'product_id','')::uuid product_id
    from public.wines w where w.household_id=p_household_id and w.merged_into_wine_id is null
      and exists(select 1 from source s where s.vintage is not distinct from w.vintage
        and s.format_ml=w.format_ml
        and private.canonical_enrichment_wine_color(s.color)=private.canonical_enrichment_wine_color(w.color))
  ), candidate as materialized (
    select r.*,private.canonical_enrichment_wine_color(r.color) normalized_color,
      private.common_library_best_product(r.producer,r.cuvee,r.vintage,
        private.canonical_enrichment_wine_color(r.color),
        private.common_library_region_for_wine(p_household_id,r.area,r.appellation),
        private.household_resolved_appellation(p_household_id,r.area,r.appellation),
        (select p.producer_id from public.wine_reference_household_producer_preferences p
          where p.household_id=p_household_id
            and p.source_producer_normalized=private.normalize_wine_reference_text(r.producer)),r.appellation) match
    from source r
  )
  select coalesce(jsonb_agg(jsonb_build_object('record_number',c.record_number,
    'candidate_wine_ids',case when c.match->>'status'='automatic' and c.normalized_color is not null
      then coalesce((select jsonb_agg(w.id order by w.id) from cellar w
        where w.product_id=(c.match->>'product_id')::uuid and w.vintage is not distinct from c.vintage
          and w.color=c.normalized_color and w.format_ml=c.format_ml),'[]'::jsonb) else '[]'::jsonb end)
    order by c.record_number),'[]'::jsonb) into v_result from candidate c;
  return v_result;
end;
$$;
revoke all on function public.preview_common_library_import_matches(uuid,jsonb)
  from public,anon,authenticated,powersync_role;
grant execute on function public.preview_common_library_import_matches(uuid,jsonb) to authenticated;

-- Reuse explicit curator mappings first. Missing profile mappings can use the
-- same canonical matcher as wines; they remain labelled as automatic and do
-- not create a reviewed decision or change any other profile.
create function private.common_library_effective_profile_mappings(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_result jsonb; v_document jsonb; v_producer uuid; v_cuvees jsonb;
  v_candidates record; v_match jsonb; v_cuvee jsonb; v_key text; v_region uuid;
  v_appellation uuid; v_auto_producer boolean:=false; v_auto_cuvees jsonb:='[]'::jsonb;
begin
  v_result:=public.get_reviewed_profile_identity_mappings(p_id);
  if coalesce((v_result->>'identity_conflict')::boolean,false) then return v_result; end if;
  -- Existing review history, including deliberately cleared or conflicting
  -- choices, must not be reconstructed from a similar name.
  if v_result ? 'producer_id' or v_result ? 'cuvees'
    or coalesce(v_result->'conflicting_cuvees','[]'::jsonb)<>'[]'::jsonb
    or exists(select 1 from private.common_library_profile_identity_decisions d where d.exchange_id=p_id)
    or exists(select 1 from private.drinking_window_profile_identity_batches b where b.exchange_id=p_id)
  then return v_result; end if;
  select document into v_document from private.drinking_window_profile_exchanges where id=p_id;
  v_producer:=nullif(v_result->>'producer_id','')::uuid;
  v_cuvees:=coalesce(v_result->'cuvees','{}'::jsonb);
  if v_producer is null then
    with scores as materialized (
      select p.id,greatest(private.common_library_identity_name_score(v_document#>>'{producer,name}',p.canonical_name,true),
        coalesce((select max(private.common_library_identity_name_score(v_document#>>'{producer,name}',a.alias_value,true))
          from public.wine_reference_aliases a where a.entity_id=p.id and a.entity_type='producer'),0)) score
      from public.wine_reference_producers p
      where not exists(select 1 from public.wine_reference_supersessions x where x.predecessor_entity_id=p.id)
    ), ranked as (
      select *,row_number() over(order by score desc,id) rank,lead(score) over(order by score desc,id) next_score
      from scores where score>=0.78
    ) select * into v_candidates from ranked where rank=1;
    if v_candidates.id is not null and v_candidates.score>=0.90
        and (v_candidates.next_score is null or v_candidates.score-v_candidates.next_score>=0.10) then
      v_producer:=v_candidates.id; v_auto_producer:=true;
    end if;
  end if;
  if v_producer is null then return v_result; end if;
  for v_cuvee in select value from jsonb_array_elements(case
      when jsonb_typeof(v_document->'cuvees')='array' then v_document->'cuvees' else '[]'::jsonb end) loop
    v_key:=v_cuvee->>'id';
    if nullif(v_key,'') is null or v_cuvees ? v_key
       or coalesce(v_result->'conflicting_cuvees','[]'::jsonb) ? v_key then continue; end if;
    v_region:=private.common_library_best_place(v_cuvee->>'region','region',null);
    v_appellation:=private.common_library_best_place(v_cuvee->>'appellation','appellation',v_region);
    v_match:=private.common_library_best_product(v_document#>>'{producer,name}',v_cuvee->>'name',null,
      private.canonical_enrichment_wine_color(v_cuvee->>'color'),v_region,v_appellation,v_producer,v_cuvee->>'appellation');
    if v_match->>'status'='automatic' and not exists(select 1 from jsonb_each_text(v_cuvees) c
        where c.value=v_match->>'product_id') then
      v_cuvees:=v_cuvees||jsonb_build_object(v_key,v_match->>'product_id');
      v_auto_cuvees:=v_auto_cuvees||to_jsonb(v_key);
    end if;
  end loop;
  return v_result||jsonb_strip_nulls(jsonb_build_object('producer_id',v_producer,'cuvees',nullif(v_cuvees,'{}'::jsonb),
    'automatic_producer',v_auto_producer,'automatic_cuvees',v_auto_cuvees));
end;
$$;
revoke all on function private.common_library_effective_profile_mappings(uuid)
  from public,anon,authenticated,powersync_role,service_role;

-- Only preparation of explicitly owned editorial material uses inferred
-- mappings. The public reviewed-mapping API and its historical contract stay
-- unchanged, so automatic suggestions cannot masquerade as curator reviews.
do $$
declare v_definition text; v_name text; v_key text;
begin
  foreach v_name in array array[
    'public.share_owned_editorial_profiles(uuid[],boolean)',
    'public.preview_common_library_cuvee_fact(uuid,text,text)',
    'public.preview_common_library_cuvee_structure(uuid,integer)'
  ] loop
    select pg_get_functiondef(v_name::regprocedure) into v_definition;
    if position('public.get_reviewed_profile_identity_mappings(' in v_definition)=0 then
      raise exception 'Profile mapping hook missing for %',v_name;
    end if;
    v_definition:=replace(v_definition,'public.get_reviewed_profile_identity_mappings(',
      'private.common_library_effective_profile_mappings(');
    if v_name like 'public.preview_common_library_cuvee_%' then
      v_key:=case when v_name like '%_fact(%' then 'p_cuvee' else 'v_entry->>''cuvee_id''' end;
      if position('''producer_id'',v_producer,''product_id'',v_product,' in v_definition)=0 then
        raise exception 'Profile provenance hook missing for %',v_name;
      end if;
      v_definition:=replace(v_definition,'''producer_id'',v_producer,''product_id'',v_product,',
        '''identity_basis'',case when coalesce((v_mapping->>''automatic_producer'')::boolean,false)'
        ||' or coalesce(v_mapping->''automatic_cuvees'',''[]''::jsonb) ? ('||v_key||')'
        ||' then ''automatic'' else ''reviewed'' end,''producer_id'',v_producer,''product_id'',v_product,');
    end if;
    execute v_definition;
  end loop;
end;
$$;

commit;
