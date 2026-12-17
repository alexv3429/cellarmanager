begin;

-- Index the existing confirmed wines by their household and local cuvée. This
-- is an index over personal data, not a second shared identity catalogue.
create index wines_confirmed_contextual_cuvee_idx on public.wines (
  household_id, private.normalize_wine_reference_text(cuvee),
  private.canonical_enrichment_wine_color(color)
) where merged_into_wine_id is null and wine_reference_id is not null;
create index household_cuvee_identity_context_idx on private.household_cuvee_identity_links
  (household_id,producer_id,source_cuvee,source_color);

-- Preserve context on the existing curator-confirmed producer / cuvée / place
-- anchors. An explicitly dated name history (or an unresolvable profile key)
-- prevents reuse across vintages; no new identity or evidence is invented.
alter table private.drinking_window_reviewed_release_anchors
  add column context_no_recorded_name_history boolean not null default false,
  add column context_classification text check (context_classification in ('none','premier','grand')),
  add column context_cuvee_key text;

create function private.drinking_window_anchor_context_trigger()
returns trigger language plpgsql security definer set search_path='' as $$
declare v_count integer; v_name text; v_history jsonb; v_key text;
begin
  select count(*),min(private.common_library_identity_text(coalesce(c->>'name','')||' '||coalesce(c->>'appellation','')||' '
    ||case when jsonb_typeof(c->'classification')='string' then c->>'classification' else '' end)),
    (array_agg(c->'name_history'))[1],min(c->>'id')
  into v_count,v_name,v_history,v_key
  from private.drinking_window_profile_identity_batches b
  join private.drinking_window_profile_exchanges e on e.id=b.exchange_id and e.document_sha256=b.document_sha256
  cross join lateral jsonb_array_elements(case when jsonb_typeof(e.document->'cuvees')='array'
    then e.document->'cuvees' else '[]'::jsonb end) c
  where b.id=new.batch_id and b.identity_map#>>array['cuvees',c->>'id']=new.product_id::text;
  new.context_cuvee_key:=case when v_count=1 then nullif(v_key,'') end;
  new.context_no_recorded_name_history:=new.context_cuvee_key is not null and case when v_history is null then true
    when jsonb_typeof(v_history)='array' then jsonb_array_length(v_history)=0 else false end;
  new.context_classification:=case when v_count<>1 then null
    when v_name ~ '(^| )grand cru( |$)' and v_name ~ '(^| )premier cru( |$)' then null
    when v_name ~ '(^| )grand cru( |$)' then 'grand'
    when v_name ~ '(^| )premier cru( |$)' then 'premier' else 'none' end;
  return new;
end;
$$;
revoke all on function private.drinking_window_anchor_context_trigger()
  from public,anon,authenticated,powersync_role,service_role;
create trigger drinking_window_anchor_context
  before insert or update of batch_id,product_id on private.drinking_window_reviewed_release_anchors
  for each row execute function private.drinking_window_anchor_context_trigger();
update private.drinking_window_reviewed_release_anchors set product_id=product_id;
-- A correction may clear a mapping without inserting a new anchor. The
-- derived cache must still stop serving the old global context immediately.
create trigger common_library_cache_invalidation
  after insert or update or delete or truncate on private.drinking_window_profile_identity_batches
  for each statement execute function private.invalidate_common_library_cache();
create trigger common_library_cache_invalidation
  after insert or update or delete or truncate on private.common_library_profile_identity_decisions
  for each statement execute function private.invalidate_common_library_cache();

-- The confirmed anchors are global. Reuse an unambiguous product, not an
-- invented bottle format, for another vintage only if every matching anchor
-- has a compatible classification and no documented renaming history.
create function private.drinking_window_contextual_reviewed_product(
  p_wine public.wines,p_producer uuid,p_region uuid,p_appellation uuid,p_color text
) returns table(conflicting boolean,review_veto boolean,product_id uuid,release_id uuid)
language sql stable set search_path='' as $$
  with classification as (
    select private.common_library_identity_text(coalesce(p_wine.appellation,'')||' '
      ||coalesce(p_wine.cuvee,'')||' '||coalesce(p_wine.classification,'')) name
  ), matches as materialized (
    select a.product_id,a.context_no_recorded_name_history,a.context_classification,
      a.context_cuvee_key is not null and (not coalesce(latest.identity_map->>'producer_id'=a.producer_id::text
        and latest.identity_map#>>array['cuvees',a.context_cuvee_key]=a.product_id::text,false)
      or (direct.identity_map is not null and not coalesce(direct.identity_map->>'producer_id'=a.producer_id::text
        and direct.identity_map#>>array['cuvees',a.context_cuvee_key]=a.product_id::text,false))) review_veto
    from private.drinking_window_reviewed_release_anchors a
    join private.drinking_window_profile_identity_batches original on original.id=a.batch_id
    left join lateral (
      select newer.identity_map from private.drinking_window_profile_identity_batches newer
      cross join lateral unnest(newer.selected_release_keys) release_key
      where newer.exchange_id=original.exchange_id
        and split_part(release_key,'|',1)=a.context_cuvee_key
      order by newer.sequence_no desc limit 1
    ) latest on true
    left join lateral (
      select d.identity_map from private.common_library_profile_identity_decisions d
      where d.exchange_id=original.exchange_id order by d.id desc limit 1
    ) direct on true
    where a.producer_id=p_producer and a.appellation_id=p_appellation
      and private.drinking_window_place_contains(p_region,a.region_id)
      and a.wine_color=p_color and private.normalize_wine_reference_text(p_wine.cuvee)=any(a.name_keys)
      and not exists(select 1 from public.wine_reference_supersessions x where x.predecessor_entity_id=a.product_id)
      and not exists(select 1 from private.drinking_window_reviewed_release_anchors different
        where different.product_id=a.product_id and (different.region_id<>a.region_id
          or different.appellation_id<>a.appellation_id or different.wine_color<>a.wine_color))
  ), group_result as (
    select count(distinct m.product_id)>1 or not bool_and(m.context_no_recorded_name_history)
      or not bool_and(coalesce(m.context_classification=case
        when c.name ~ '(^| )grand cru( |$)' and c.name ~ '(^| )premier cru( |$)' then 'invalid'
        when c.name ~ '(^| )grand cru( |$)' then 'grand'
        when c.name ~ '(^| )premier cru( |$)' then 'premier' else 'none' end,false)) conflicting,
      bool_or(m.review_veto) review_veto,
      min(m.product_id::text)::uuid product_id
    from matches m cross join classification c group by c.name having count(*)>0
  )
  select g.conflicting,g.review_veto,case when not g.conflicting and not g.review_veto then g.product_id end,
    case when not g.conflicting and not g.review_veto then r.id end
  from group_result g left join lateral (
    select min(re.id::text)::uuid id from public.wine_reference_releases re
    where re.product_id=g.product_id and re.vintage_year=p_wine.vintage
      and not exists(select 1 from public.wine_reference_supersessions x where x.predecessor_entity_id=re.id)
    having count(*)=1
  ) r on true;
$$;
revoke all on function private.drinking_window_contextual_reviewed_product(public.wines,uuid,uuid,uuid,text)
  from public,anon,authenticated,powersync_role,service_role;

-- Reuse an explicitly bounded household cuvée mapping across producer and
-- appellation spellings already known to identify the same canonical nodes.
create function private.drinking_window_contextual_household_cuvee(p_wine public.wines,p_producer uuid)
returns table(conflicting boolean,producer_id uuid,product_id uuid,release_id uuid)
language sql stable set search_path='' as $$
  with target as materialized (
    select private.household_resolved_region(p_wine.household_id,p_wine.area) region_id,
      private.household_resolved_appellation(p_wine.household_id,p_wine.area,p_wine.appellation) appellation_id
  ), matches as materialized (
    select distinct link.product_id,link.producer_id from private.household_cuvee_identity_links link
    join public.wine_reference_household_producer_preferences preference
      on preference.household_id=link.household_id and preference.source_producer_normalized=link.source_producer
      and preference.producer_id=link.producer_id
    cross join target t
    where link.household_id=p_wine.household_id and link.producer_id=p_producer
      and link.source_cuvee=private.normalize_wine_reference_text(p_wine.cuvee)
      and link.source_color=private.canonical_enrichment_wine_color(p_wine.color)
      and p_wine.vintage between link.first_vintage and link.last_vintage
      and not exists(select 1 from public.wine_reference_supersessions x where x.predecessor_entity_id=link.product_id)
      and (link.source_appellation=private.normalize_wine_reference_text(p_wine.appellation)
        or (t.appellation_id is not null and t.region_id is not null and exists(
          select 1 from private.household_appellation_identity_links place_link
          where place_link.household_id=link.household_id and place_link.source_appellation=link.source_appellation
            and place_link.appellation_id=t.appellation_id
            and private.household_resolved_region(place_link.household_id,place_link.source_area)=t.region_id)))
      and (private.common_library_identity_text(link.source_appellation||' '||link.source_cuvee) ~ '(^| )premier cru( |$)')
        =(private.common_library_identity_text(coalesce(p_wine.appellation,'')||' '||coalesce(p_wine.cuvee,'')||' '||coalesce(p_wine.classification,'')) ~ '(^| )premier cru( |$)')
      and (private.common_library_identity_text(link.source_appellation||' '||link.source_cuvee) ~ '(^| )grand cru( |$)')
        =(private.common_library_identity_text(coalesce(p_wine.appellation,'')||' '||coalesce(p_wine.cuvee,'')||' '||coalesce(p_wine.classification,'')) ~ '(^| )grand cru( |$)')
  ), unique_product as (
    select count(distinct product_id)>1 conflicting,min(producer_id::text)::uuid producer_id,
      case when count(distinct product_id)=1 then min(product_id::text)::uuid end product_id
    from matches having count(*)>0
  )
  select u.conflicting,u.producer_id,u.product_id,r.id
  from unique_product u left join lateral (
    select min(re.id::text)::uuid id from public.wine_reference_releases re
    where re.product_id=u.product_id and re.vintage_year=p_wine.vintage
      and not exists(select 1 from public.wine_reference_supersessions x where x.predecessor_entity_id=re.id)
    having count(*)=1
  ) r on true;
$$;
revoke all on function private.drinking_window_contextual_household_cuvee(public.wines,uuid)
  from public,anon,authenticated,powersync_role,service_role;

-- Reuse an existing household decision when producer and place spellings
-- converge on the same canonical identities. Require an unchanged source,
-- equal cuvée and colour, consistent region and classification, and a single
-- product. The output is read-through only and stays inside this household.
create function private.drinking_window_contextual_confirmed_sibling(
  p_wine public.wines, p_producer uuid
) returns table(conflicting boolean,producer_id uuid,product_id uuid,release_id uuid)
language sql stable set search_path='' as $$
  with sibling_products as materialized (
    select distinct product.producer_id,product.id product_id
    from public.wines sibling
    join public.wine_reference_household_producer_preferences preference
      on preference.household_id=sibling.household_id
      and preference.source_producer_normalized=private.normalize_wine_reference_text(sibling.producer)
      and preference.producer_id=p_producer
    join lateral (
      select p.id,p.producer_id from public.wine_reference_products p
        where sibling.wine_reference_type='product' and p.id=sibling.wine_reference_id
      union all
      select p.id,p.producer_id from public.wine_reference_releases r
        join public.wine_reference_products p on p.id=r.product_id
        where sibling.wine_reference_type='release' and r.id=sibling.wine_reference_id
          and r.vintage_year=sibling.vintage
      union all
      select p.id,p.producer_id from public.wine_reference_packages pkg
        join public.wine_reference_releases r on r.id=pkg.release_id
        join public.wine_reference_products p on p.id=r.product_id
        where sibling.wine_reference_type='package' and pkg.id=sibling.wine_reference_id
          and pkg.volume_ml=sibling.format_ml and r.vintage_year=sibling.vintage
    ) product on product.producer_id=p_producer
    where sibling.household_id=p_wine.household_id and (p_wine.id is null or sibling.id<>p_wine.id)
      and sibling.merged_into_wine_id is null and sibling.wine_reference_id is not null
      and private.normalize_wine_reference_text(sibling.cuvee)=private.normalize_wine_reference_text(p_wine.cuvee)
      and private.normalize_wine_reference_text(p_wine.cuvee)<>''
      and private.canonical_enrichment_wine_color(sibling.color)=private.canonical_enrichment_wine_color(p_wine.color)
      and (exists(select 1 from public.wine_reference_match_decisions d
        where d.household_id=sibling.household_id and d.wine_id=sibling.id and d.decision='confirmed'
          and d.reference_id=sibling.wine_reference_id and d.reference_type=sibling.wine_reference_type
          and d.source_fingerprint=private.wine_reference_source_fingerprint(sibling))
        or exists(select 1 from private.household_wine_identity_decisions d
        where d.household_id=sibling.household_id and d.wine_id=sibling.id and d.action='link'
          and d.reference_id=sibling.wine_reference_id and d.reference_type=sibling.wine_reference_type
          and d.source_fingerprint=private.wine_reference_source_fingerprint(sibling)))
      and not exists(select 1 from public.wine_reference_supersessions x where x.predecessor_entity_id=product.id)
      and private.normalize_wine_reference_text(p_wine.area)<>''
      and (private.normalize_wine_reference_text(sibling.area)=private.normalize_wine_reference_text(p_wine.area)
        or (private.household_resolved_region(p_wine.household_id,p_wine.area) is not null
          and private.household_resolved_region(sibling.household_id,sibling.area)
            =private.household_resolved_region(p_wine.household_id,p_wine.area)))
      and private.normalize_wine_reference_text(p_wine.appellation)<>''
      and (private.normalize_wine_reference_text(sibling.appellation)=private.normalize_wine_reference_text(p_wine.appellation)
        or (private.household_resolved_appellation(p_wine.household_id,p_wine.area,p_wine.appellation) is not null
          and private.household_resolved_appellation(sibling.household_id,sibling.area,sibling.appellation)
            =private.household_resolved_appellation(p_wine.household_id,p_wine.area,p_wine.appellation)))
      -- Mapping an abbreviated classified appellation to its base must not
      -- erase a Premier Cru / Grand Cru or classified / unclassified conflict.
      and (private.common_library_identity_text(coalesce(sibling.appellation,'')||' '||coalesce(sibling.cuvee,'')||' '||coalesce(sibling.classification,'')) ~ '(^| )premier cru( |$)')
        =(private.common_library_identity_text(coalesce(p_wine.appellation,'')||' '||coalesce(p_wine.cuvee,'')||' '||coalesce(p_wine.classification,'')) ~ '(^| )premier cru( |$)')
      and (private.common_library_identity_text(coalesce(sibling.appellation,'')||' '||coalesce(sibling.cuvee,'')||' '||coalesce(sibling.classification,'')) ~ '(^| )grand cru( |$)')
        =(private.common_library_identity_text(coalesce(p_wine.appellation,'')||' '||coalesce(p_wine.cuvee,'')||' '||coalesce(p_wine.classification,'')) ~ '(^| )grand cru( |$)')
      -- Explicit vintage-bounded household mappings must not be widened by
      -- a decision attached to another vintage.
      and (not exists(select 1 from private.household_cuvee_identity_links b
        join public.wine_reference_household_producer_preferences bp on bp.household_id=b.household_id
          and bp.source_producer_normalized=b.source_producer and bp.producer_id=b.producer_id
        where b.household_id=p_wine.household_id and b.producer_id=p_producer and b.product_id=product.id
          and b.source_cuvee=private.normalize_wine_reference_text(p_wine.cuvee)
          and b.source_color=private.canonical_enrichment_wine_color(p_wine.color))
        or exists(select 1 from private.household_cuvee_identity_links b
        join public.wine_reference_household_producer_preferences bp on bp.household_id=b.household_id
          and bp.source_producer_normalized=b.source_producer and bp.producer_id=b.producer_id
        where b.household_id=p_wine.household_id and b.producer_id=p_producer and b.product_id=product.id
          and b.source_cuvee=private.normalize_wine_reference_text(p_wine.cuvee)
          and b.source_color=private.canonical_enrichment_wine_color(p_wine.color)
          and p_wine.vintage between b.first_vintage and b.last_vintage))
  ), unique_product as (
    select count(distinct s.product_id)>1 conflicting,
      min(s.producer_id::text)::uuid producer_id,
      case when count(distinct s.product_id)=1 then min(s.product_id::text)::uuid end product_id
    from sibling_products s having count(*)>0
  )
  select u.conflicting,u.producer_id,u.product_id,r.id
  from unique_product u left join lateral (
    select min(re.id::text)::uuid id from public.wine_reference_releases re
    where re.product_id=u.product_id and re.vintage_year=p_wine.vintage
      and not exists(select 1 from public.wine_reference_supersessions x where x.predecessor_entity_id=re.id)
    having count(*)=1
  ) r on true;
$$;
revoke all on function private.drinking_window_contextual_confirmed_sibling(public.wines,uuid)
  from public,anon,authenticated,powersync_role,service_role;

-- Reuse the existing private decisions only after the current wine's own
-- rejection/removal guards and before fuzzy matching. Never write an alias or
-- change a wine; the PR #242 household cache keeps the resolved result.
do $migration$
declare d text; needle text;
begin
  select pg_get_functiondef('private.drinking_window_wine_reference_lineage(public.wines)'::regprocedure) into d;
  needle:='  -- An explicit reference, including a stale or incompatible one, is never';
  if (length(d)-length(replace(d,needle,'')))/length(needle)<>1 then
    raise exception 'Wine lineage precedence changed; refusing unsafe rewrite';
  end if;
  if position('  v_remembered record;' in d)=0 then
    raise exception 'Wine lineage state changed; refusing unsafe rewrite';
  end if;
  d:=replace(d,'  v_remembered record;','  v_remembered record; v_global record;');
  d:=replace(d,needle,$guard$
  -- An explicit rejection applies before inferred household siblings too.
  if p_wine.wine_reference_id is null and (exists(
      select 1 from private.household_wine_identity_decisions d where d.household_id=p_wine.household_id
        and d.wine_id=p_wine.id and d.source_fingerprint=private.wine_reference_source_fingerprint(p_wine)
        and d.action='remove') or exists(
      select 1 from public.wine_reference_match_decisions d where d.household_id=p_wine.household_id
        and d.wine_id=p_wine.id and d.source_fingerprint=private.wine_reference_source_fingerprint(p_wine)
        and d.decision='rejected')) then
    if v_producer is not null then return query select v_producer,null::uuid,null::uuid; end if;
    return;
  end if;
  -- A directly applicable household mapping retains priority. When only
  -- another spelling is stored, reuse its bounded cuvée choice before any
  -- inferred sibling or common match.
  if p_wine.wine_reference_id is null and v_producer is not null and not exists (
    select 1 from private.household_cuvee_identity_links exact_link
    where exact_link.household_id=p_wine.household_id and exact_link.producer_id=v_producer
      and exact_link.source_producer=private.normalize_wine_reference_text(p_wine.producer)
      and exact_link.source_cuvee=private.normalize_wine_reference_text(p_wine.cuvee)
      and exact_link.source_appellation=private.normalize_wine_reference_text(p_wine.appellation)
      and exact_link.source_color=private.canonical_enrichment_wine_color(p_wine.color)
      and p_wine.vintage between exact_link.first_vintage and exact_link.last_vintage
  ) and exists (
    select 1 from private.household_cuvee_identity_links link
    where link.household_id=p_wine.household_id and link.producer_id=v_producer
      and link.source_cuvee=private.normalize_wine_reference_text(p_wine.cuvee)
      and link.source_color=private.canonical_enrichment_wine_color(p_wine.color)
      and p_wine.vintage between link.first_vintage and link.last_vintage
  ) then
    select c.conflicting,c.producer_id,c.product_id,c.release_id into v_remembered
      from private.drinking_window_contextual_household_cuvee(p_wine,v_producer) c;
    if found then
      if v_remembered.conflicting then return query select v_producer,null::uuid,null::uuid; return; end if;
      return query select v_remembered.producer_id,v_remembered.product_id,v_remembered.release_id; return;
    end if;
  end if;
$guard$||needle);
  needle:='  if p_wine.wine_reference_id is not null or v_product is not null then';
  if (length(d)-length(replace(d,needle,'')))/length(needle)<>1 then
    raise exception 'Wine lineage return path changed; refusing unsafe rewrite';
  end if;
  d:=replace(d,needle,$guard$
  -- A direct wine or bounded cuvée choice wins. Otherwise an exact-name
  -- sibling inference must also respect conflicting confirmed variants.
  if p_wine.wine_reference_id is null and v_product is not null and not exists (
    select 1 from private.household_cuvee_identity_links link
    join public.wine_reference_household_producer_preferences preference
      on preference.household_id=link.household_id and preference.source_producer_normalized=link.source_producer
      and preference.producer_id=link.producer_id
    where link.household_id=p_wine.household_id and link.product_id=v_product
      and link.source_producer=private.normalize_wine_reference_text(p_wine.producer)
      and link.source_cuvee=private.normalize_wine_reference_text(p_wine.cuvee)
      and link.source_appellation=private.normalize_wine_reference_text(p_wine.appellation)
      and link.source_color=private.canonical_enrichment_wine_color(p_wine.color)
      and p_wine.vintage between link.first_vintage and link.last_vintage
  ) and exists (
    select 1 from public.wines sibling where sibling.household_id=p_wine.household_id
      and (p_wine.id is null or sibling.id<>p_wine.id) and sibling.merged_into_wine_id is null and sibling.wine_reference_id is not null
      and private.normalize_wine_reference_text(sibling.cuvee)=private.normalize_wine_reference_text(p_wine.cuvee)
      and private.canonical_enrichment_wine_color(sibling.color)=private.canonical_enrichment_wine_color(p_wine.color)
      and (p_wine.id is null or private.normalize_wine_reference_text(sibling.producer)<>private.normalize_wine_reference_text(p_wine.producer)
        or private.normalize_wine_reference_text(sibling.appellation)<>private.normalize_wine_reference_text(p_wine.appellation))
  ) then
    select c.conflicting,c.producer_id,c.product_id,c.release_id into v_remembered
      from private.drinking_window_contextual_confirmed_sibling(p_wine,v_producer) c;
    if found and (v_remembered.conflicting or v_remembered.product_id<>v_product) then
      return query select v_producer,null::uuid,null::uuid; return;
    end if;
  end if;
$guard$||needle);
  needle:='or a.normalized_value=private.normalize_wine_reference_text(p_wine.cuvee)))) then';
  if (length(d)-length(replace(d,needle,'')))/length(needle)<>1 then
    raise exception 'Wine candidate shortlist changed; refusing unsafe rewrite';
  end if;
  d:=replace(d,needle,$shortlist$or a.normalized_value=private.normalize_wine_reference_text(p_wine.cuvee)))
     and not exists(select 1 from private.drinking_window_reviewed_release_anchors anchor
       where anchor.producer_id=v_producer
         and private.normalize_wine_reference_text(p_wine.cuvee)=any(anchor.name_keys))) then$shortlist$);
  needle:='  -- Reuse an explicit household correction only for the same source identity,';
  if (length(d)-length(replace(d,needle,'')))/length(needle)<>1 then
    raise exception 'Wine lineage resolver changed; refusing unsafe rewrite';
  end if;
  d:=replace(d,needle,$insert$
  if v_producer is not null and exists (
    select 1 from public.wines sibling where sibling.household_id=p_wine.household_id
      and (p_wine.id is null or sibling.id<>p_wine.id) and sibling.merged_into_wine_id is null and sibling.wine_reference_id is not null
      and private.normalize_wine_reference_text(sibling.cuvee)=private.normalize_wine_reference_text(p_wine.cuvee)
      and private.canonical_enrichment_wine_color(sibling.color)=private.canonical_enrichment_wine_color(p_wine.color)
      and (p_wine.id is null or private.normalize_wine_reference_text(sibling.producer)<>private.normalize_wine_reference_text(p_wine.producer)
        or private.normalize_wine_reference_text(sibling.appellation)<>private.normalize_wine_reference_text(p_wine.appellation))
  ) then
    select c.conflicting,c.producer_id,c.product_id,c.release_id into v_remembered
      from private.drinking_window_contextual_confirmed_sibling(p_wine,v_producer) c;
    if found then
      if v_remembered.conflicting then return query select v_producer,null::uuid,null::uuid; return; end if;
      return query select v_remembered.producer_id,v_remembered.product_id,v_remembered.release_id;
      return;
    end if;
  end if;
$insert$||needle);
  needle:='  -- Conflicting confirmed sibling wines are evidence of an ambiguity, not a';
  if (length(d)-length(replace(d,needle,'')))/length(needle)<>1 then
    raise exception 'Wine sibling conflict guard changed; refusing unsafe rewrite';
  end if;
  d:=replace(d,needle,$insert$
  -- Distinct appellations or colours of the same producer/cuvée do not by
  -- themselves conflict: use an exact reviewed global context when present.
  -- Do not bypass a same-vintage format/name guard or a household's explicit
  -- bounded choice, and do not override a different personal choice in the
  -- *same* resolved context.
  if v_producer is not null and exists (
    select 1 from private.drinking_window_reviewed_release_anchors anchor
    where anchor.producer_id=v_producer
      and private.normalize_wine_reference_text(p_wine.cuvee)=any(anchor.name_keys)
  ) and not exists (
    select 1 from private.drinking_window_reviewed_release_anchors anchor
    where anchor.producer_id=v_producer and anchor.vintage_year=p_wine.vintage
      and private.normalize_wine_reference_text(p_wine.cuvee)=any(anchor.name_keys)
  ) and not exists (
    select 1 from private.household_cuvee_identity_links link
    join public.wine_reference_household_producer_preferences preference
      on preference.household_id=link.household_id and preference.source_producer_normalized=link.source_producer
      and preference.producer_id=link.producer_id
    where link.household_id=p_wine.household_id
      and link.producer_id=v_producer
      and link.source_cuvee=private.normalize_wine_reference_text(p_wine.cuvee)
      and link.source_color=private.canonical_enrichment_wine_color(p_wine.color)
  ) then
    v_region:=private.common_library_region_for_wine(p_wine.household_id,p_wine.area,p_wine.appellation);
    v_appellation:=private.household_resolved_appellation(p_wine.household_id,p_wine.area,p_wine.appellation);
    if v_region is not null and v_appellation is not null then
      select c.conflicting,c.review_veto,c.product_id,c.release_id into v_global
        from private.drinking_window_contextual_reviewed_product(p_wine,v_producer,v_region,v_appellation,
          private.canonical_enrichment_wine_color(p_wine.color)) c;
      if found and v_global.review_veto then return query select v_producer,null::uuid,null::uuid; return; end if;
      if found and not v_global.conflicting and not exists (
        select 1 from public.wines sibling
        left join public.wine_reference_products product on sibling.wine_reference_type='product' and product.id=sibling.wine_reference_id
        left join public.wine_reference_releases release on sibling.wine_reference_type='release' and release.id=sibling.wine_reference_id
        left join public.wine_reference_packages pkg on sibling.wine_reference_type='package' and pkg.id=sibling.wine_reference_id
        left join public.wine_reference_releases pkg_release on pkg_release.id=pkg.release_id
        where sibling.household_id=p_wine.household_id and (p_wine.id is null or sibling.id<>p_wine.id)
          and sibling.merged_into_wine_id is null and sibling.wine_reference_id is not null
          and (private.normalize_wine_reference_text(sibling.producer)=private.normalize_wine_reference_text(p_wine.producer)
            or exists(select 1 from public.wine_reference_household_producer_preferences pref
              where pref.household_id=sibling.household_id and pref.source_producer_normalized=private.normalize_wine_reference_text(sibling.producer)
                and pref.producer_id=v_producer))
          and private.normalize_wine_reference_text(sibling.cuvee)=private.normalize_wine_reference_text(p_wine.cuvee)
          and private.canonical_enrichment_wine_color(sibling.color)=private.canonical_enrichment_wine_color(p_wine.color)
          and private.household_resolved_appellation(sibling.household_id,sibling.area,sibling.appellation)=v_appellation
          and (private.common_library_identity_text(coalesce(sibling.appellation,'')||' '||coalesce(sibling.cuvee,'')||' '||coalesce(sibling.classification,'')) ~ '(^| )premier cru( |$)')
            =(private.common_library_identity_text(coalesce(p_wine.appellation,'')||' '||coalesce(p_wine.cuvee,'')||' '||coalesce(p_wine.classification,'')) ~ '(^| )premier cru( |$)')
          and (private.common_library_identity_text(coalesce(sibling.appellation,'')||' '||coalesce(sibling.cuvee,'')||' '||coalesce(sibling.classification,'')) ~ '(^| )grand cru( |$)')
            =(private.common_library_identity_text(coalesce(p_wine.appellation,'')||' '||coalesce(p_wine.cuvee,'')||' '||coalesce(p_wine.classification,'')) ~ '(^| )grand cru( |$)')
          and (coalesce(product.id,release.product_id,pkg_release.product_id) is distinct from v_global.product_id
            or (release.id is not null and release.vintage_year is distinct from sibling.vintage)
            or (pkg.id is not null and (pkg.volume_ml is distinct from sibling.format_ml
              or pkg_release.vintage_year is distinct from sibling.vintage)))
      ) then
        return query select v_producer,v_global.product_id,v_global.release_id; return;
      end if;
    end if;
  end if;
$insert$||needle);
  execute d;
end;
$migration$;

-- CSV/Excel preview uses the same private household and global graph as an
-- existing or newly added wine. The input record is transient and no matching
-- decision, cellar wine or global alias is written by the preview.
create function private.common_library_import_context_match(
  p_household uuid,p_producer text,p_cuvee text,p_vintage integer,p_color text,
  p_format integer,p_region text,p_appellation text
) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_wine public.wines%rowtype; v_product uuid;
begin
  v_wine.household_id:=p_household; v_wine.producer:=p_producer; v_wine.cuvee:=p_cuvee;
  v_wine.vintage:=p_vintage; v_wine.color:=p_color; v_wine.format_ml:=p_format;
  v_wine.area:=p_region; v_wine.appellation:=p_appellation;
  select l.product_id into v_product from private.drinking_window_wine_reference_lineage(v_wine) l;
  return case when v_product is not null then jsonb_build_object('status','automatic','product_id',v_product)
    else jsonb_build_object('status','unmatched') end;
end;
$$;
revoke all on function private.common_library_import_context_match(uuid,text,text,integer,text,integer,text,text)
  from public,anon,authenticated,powersync_role,service_role;
do $migration$
declare d text; needle text:=$old$private.common_library_best_product(r.producer,r.cuvee,r.vintage,
        private.canonical_enrichment_wine_color(r.color),
        private.common_library_region_for_wine(p_household_id,r.area,r.appellation),
        private.household_resolved_appellation(p_household_id,r.area,r.appellation),
        (select p.producer_id from public.wine_reference_household_producer_preferences p
          where p.household_id=p_household_id
            and p.source_producer_normalized=private.normalize_wine_reference_text(r.producer)),r.appellation)$old$;
begin
  select pg_get_functiondef('public.preview_common_library_import_matches(uuid,jsonb)'::regprocedure) into d;
  if (length(d)-length(replace(d,needle,'')))/length(needle)<>1 then
    raise exception 'Import matcher changed; refusing unsafe rewrite';
  end if;
  execute replace(d,needle,'private.common_library_import_context_match(p_household_id,r.producer,r.cuvee,'
    ||'r.vintage,r.color,r.format_ml,r.area,r.appellation)');
end;
$migration$;

commit;
