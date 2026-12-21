begin;

-- Read-only member projection. Only a scoped grant or an already authorized
-- exchange can supply a name. The protected curator APIs stay unchanged.
create function private.library_words(v text) returns text
language sql immutable set search_path='' as $$
  select regexp_replace(private.normalize_wine_reference_text(v),
    '\m(1 ?c|1(er|ere)? cru|premier(e)? cru)\M','premier cru','g')
$$;

create function private.library_generation(p_household_id uuid) returns text
language sql stable set search_path='' as $$
  select md5(concat_ws('|',
    (select string_agg(c.version,',' order by c.claim_id) from private.library_admitted_claims(p_household_id) c),
    (select string_agg(document_sha256,',' order by exchange_id) from private.common_library_owned_editorial_profiles),
    (select max(d.id) from private.common_library_profile_identity_decisions d
      join private.common_library_owned_editorial_profiles o on o.exchange_id=d.exchange_id),
    (select max(b.created_at) from private.drinking_window_profile_identity_batches b
      join private.common_library_owned_editorial_profiles o on o.exchange_id=b.exchange_id),
    (select concat(count(*),max(decided_at)) from private.household_wine_identity_decisions where household_id=p_household_id)))
$$;

-- Private, deliberate postponements. Neither this table nor a refusal is a
-- shared alias. The existing decision history records actual links/removals.
create table private.library_deferred_wines (
  wine_id uuid primary key references public.wines(id) on delete cascade,
  actor uuid not null references auth.users(id), created_at timestamptz not null default now()
);
revoke all on private.library_deferred_wines from public, anon, authenticated, powersync_role, service_role;

-- Preserve the actual choice on the existing private decision. Do not edit
-- the household's label or copy derived characteristics into inventory.
alter table private.household_wine_identity_decisions add column library_variant jsonb;

create function private.library_wine_variant(p_wine_id uuid) returns jsonb
language sql stable set search_path='' as $$
  select d.library_variant
  from public.wines w cross join lateral (
    select * from private.household_wine_identity_decisions
    where household_id=w.household_id and wine_id=w.id order by decided_at desc,id desc limit 1
  ) d
  where w.id=p_wine_id and w.wine_reference_type='product' and w.wine_reference_id=d.reference_id
    and d.library_variant is not null and d.source_fingerprint=private.wine_reference_source_fingerprint(w)
$$;

-- Expose only the exact existing intake, and only while each later
-- curator decision still supports that producer and product together.
create function private.library_intake_current(exchange uuid, local_id text, producer uuid, product uuid)
returns boolean language sql stable set search_path='' as $$
  with direct as (
    select identity_map from private.common_library_profile_identity_decisions
    where exchange_id=exchange order by id desc limit 1
  ), batch as (
    select identity_map from private.drinking_window_profile_identity_batches b
    where exchange_id=exchange and exists(select from unnest(b.selected_release_keys) k
      where split_part(k,'|',1)=local_id) order by b.sequence_no desc limit 1
  )
  select not exists(select from (select * from direct union all select * from batch) d
    where d.identity_map->>'producer_id' is distinct from producer::text
      or d.identity_map#>>array['cuvees',local_id] is distinct from product::text)
$$;

create function private.library_products(h uuid, target uuid default null)
returns table(product_id uuid, producer_id uuid, producer jsonb, product jsonb, version text)
language sql stable set search_path='' as $$
  with claims as materialized (
    select * from private.library_admitted_claims(h)
    where kind in ('producer','product','edition','traits') and (target is null or product_id=target or kind='producer')
  ), labels as (
    select p.product_id,p.producer_id,r.payload producer,p.payload product,
      p.version||r.version sign
    from claims p join claims r on r.kind='producer' and r.producer_id=p.producer_id
    where p.kind='product'
    union all
    select w.id,w.producer_id,jsonb_build_object('name',v.canonical_name,
      'aliases',coalesce(e.document#>'{producer,aliases}','[]'::jsonb)),
      jsonb_build_object('name',w.canonical_name,'aliases',c->'aliases',
        'appellation',c->'appellation','region',c->'region','color',c->'color'),
      o.document_sha256
    from private.common_library_owned_editorial_profiles o
    join private.drinking_window_profile_exchanges e on e.id=o.exchange_id and e.document_sha256=o.document_sha256
    join private.common_library_profile_canonical_intake i on i.exchange_id=e.id and i.identity_kind='product'
    join public.wine_reference_products w on w.id=i.canonical_id
    join public.wine_reference_producers v on v.id=w.producer_id
    cross join lateral jsonb_array_elements(e.document->'cuvees') c
    where c->>'id'=i.profile_key and (target is null or w.id=target)
      and w.canonical_name not like 'restricted:%' and v.canonical_name not like 'restricted:%'
      and private.library_intake_current(e.id,i.profile_key,v.id,w.id)
  ), producer_aliases as (
    select producer_id,jsonb_agg(distinct a) aliases from labels
      cross join lateral jsonb_array_elements_text(producer->'aliases') a group by producer_id
  ), product_aliases as (
    select product_id,jsonb_agg(distinct a) aliases from labels
      cross join lateral jsonb_array_elements_text(product->'aliases') a group by product_id
  ), history as (
    -- Partial updates may carry only one of these histories. Keep their
    -- independently sourced periods even when a longer file omits them.
    select product_id,
      jsonb_agg(distinct entry) filter(where kind='producer') producers,
      jsonb_agg(distinct entry) filter(where kind='product') products,
      jsonb_agg(distinct entry) filter(where kind='classification') classes
    from labels cross join lateral (values
      ('producer',producer->'name_history'),('product',product->'name_history'),
      ('classification',product->'classification_history')
    ) v(kind,periods) cross join lateral jsonb_array_elements(v.periods) entry
    group by product_id
  ), versions as (
    select product_id,string_agg(version,',' order by claim_id) sign from claims
      where kind in ('edition','traits') group by product_id
  ), grouped as (
    select l.product_id,l.producer_id,
      (array_agg(l.producer order by l.sign))[1] producer,
      (array_agg(l.product order by l.sign))[1] product,
      case when count(distinct nullif(l.product->>'color','other'))=1
        then min(nullif(l.product->>'color','other')) end color,
      string_agg(distinct l.sign,',' order by l.sign) sign
    from labels l where not exists (select from public.wine_reference_supersessions s
        where s.predecessor_entity_id in (l.product_id,l.producer_id))
    group by l.product_id,l.producer_id
  )
  select g.product_id,g.producer_id,
    g.producer||jsonb_build_object('aliases',coalesce(a.aliases,'[]'),'name_history',coalesce(p.producers,'[]')),
    g.product||jsonb_build_object('aliases',coalesce(b.aliases,'[]'),'name_history',coalesce(p.products,'[]'),
      'classification_history',coalesce(p.classes,'[]'),'color',g.color),
    md5(g.sign||coalesce(v.sign,''))
  from grouped g
    left join producer_aliases a on a.producer_id=g.producer_id
    left join product_aliases b on b.product_id=g.product_id
    left join versions v on v.product_id=g.product_id
    left join history p on p.product_id=g.product_id
$$;

-- A missing field is not a contrary statement. At the most specific scope,
-- different values are left unresolved rather than ordered by arrival.
create function private.library_traits_for(h uuid, target uuid, y integer, volume integer,
  tint text default null, non_vintage boolean default false)
returns jsonb language sql stable set search_path='' as $$
  with applicable as materialized (
    select c.*,case when c.kind='edition' then c.payload->'traits' else c.payload end traits
    from private.library_admitted_claims(h) c
    where c.product_id=target and (c.kind<>'product' or c.payload->>'format_constraint_ml' is null
      or (c.payload->>'format_constraint_ml')::int=volume)
      and (c.kind in ('product','traits')
      or (non_vintage and y is null and c.kind='edition' and c.payload->>'status'='non_vintage'))
      and (c.vintage is null or c.vintage=y) and (c.format_ml is null or c.format_ml=volume)
  ), candidates as (
    select c.claim_id,c.sources,v.key,v.value,
      dense_rank() over(partition by v.key order by (c.vintage is not null or c.kind='edition') desc,
        (c.format_ml is not null) desc,(c.kind='traits') desc) priority
    from applicable c
    cross join lateral jsonb_each(case when c.kind in ('traits','edition') then c.traits
      when c.kind='product' and c.payload->>'color' in ('red','white','rose','orange')
        then jsonb_build_object('color',c.payload->'color') else '{}'::jsonb end) v
    where (c.traits->>'color' is null or c.traits->>'color'=tint
      or (tint is null and not exists(select from applicable x where x.traits->>'color' in ('red','white','rose','orange')
        and x.traits->>'color'<>c.traits->>'color'
        and (x.vintage is not null or x.kind='edition')=(c.vintage is not null or c.kind='edition'))))
      and v.key in ('color','sparkling','sweetness','fortification') and v.value<>'null'
  ), chosen as (
    select key,(array_agg(value))[1] val,jsonb_build_object('claim_id',min(claim_id::text),
      'sources',(array_agg(sources order by claim_id))[1]) provenance
    from candidates where priority=1 group by key having count(distinct value)=1
  )
  select coalesce(jsonb_object_agg(key,val),'{}')||jsonb_build_object('sources',coalesce(jsonb_object_agg(key,provenance),'{}'))
  from chosen
$$;

create function private.library_period_name(v jsonb,y integer) returns text
language sql immutable set search_path='' as $$
  select coalesce((select case when count(distinct a->>'name')=1 then min(a->>'name') end
    from jsonb_array_elements(v->'name_history') a
    where y between coalesce((a->>'from_vintage')::int,1800) and coalesce((a->>'through_vintage')::int,2200)),v->>'name')
$$;

create function private.library_rows(h uuid, target uuid, y integer, q text default null,
  page_start int default 0, page_size int default null)
returns table(item jsonb, priority integer)
language sql stable set search_path='' as $$
  with edition_names as (
    select product_id, array_agg(distinct v.label) labels
    from private.library_admitted_claims(h) c
    cross join lateral (values(c.payload->>'name'),(c.payload->>'classification')) v(label)
    where c.kind='edition' and (target is null or c.product_id=target) and v.label is not null
    group by product_id
  ), matches as materialized (
    select p.*,case when q is null or q=any(names.keys) then 0
       when exists(select from unnest(names.keys) k where k like q||'%') then 1 else 2 end score
    from private.library_products(h,target) p
    left join edition_names e on e.product_id=p.product_id
    cross join lateral (
      select array_agg(distinct private.library_words(k)) keys
      from (
        select unnest(array[p.producer->>'name',p.product->>'name',p.product->>'region',p.product->>'appellation',
          p.product->>'classification',concat_ws(' ',p.producer->>'name',p.product->>'name')]) k
        union all select unnest(e.labels)
        union all select jsonb_array_elements_text(p.producer->'aliases')
        union all select jsonb_array_elements_text(p.product->'aliases')
        union all select v->>'name' from jsonb_array_elements(p.producer->'name_history') v
        union all select v->>'name' from jsonb_array_elements(p.product->'name_history') v
        union all select v->>'classification' from jsonb_array_elements(p.product->'classification_history') v
      ) terms
    ) names
    where q is null or not exists(select from unnest(string_to_array(q,' ')) tok
      where not exists(select from unnest(names.keys) k where strpos(k,tok)>0))
  ), evidence as materialized (
    select distinct c.product_id,c.vintage,c.format_ml,coalesce(c.payload->>'status','produced') status,
      c.payload->>'name' title,c.payload->>'classification' designation, c.payload->>'color' variant
    from private.library_admitted_claims(h) c where c.kind='edition' and (y is null or c.vintage=y)
    union
    select r.product_id,r.vintage_year,null,'produced',null,null,null
    from public.wine_reference_releases r
    join private.common_library_profile_canonical_intake i on i.identity_kind='release' and i.canonical_id=r.id
    join private.common_library_owned_editorial_profiles o on o.exchange_id=i.exchange_id
    join private.drinking_window_profile_exchanges e on e.id=o.exchange_id and e.document_sha256=o.document_sha256
    join public.wine_reference_products product on product.id=r.product_id
    join private.common_library_profile_canonical_intake p on p.exchange_id=e.id and p.identity_kind='product'
      and p.canonical_id=r.product_id and i.profile_key=p.profile_key||':'||r.vintage_year::text
    where r.vintage_year is not null and (y is null or r.vintage_year=y)
      and private.library_intake_current(e.id,p.profile_key,product.producer_id,r.product_id)
      and not exists(select from public.wine_reference_supersessions x where x.predecessor_entity_id=r.id)
  ), releases as (
    -- An observation can attest the edition without naming a colour.
    -- It must not add another selectable, colourless copy of that edition.
    select r.* from evidence r where r.variant is not null or not exists(
      select from evidence other where other.product_id=r.product_id
        and other.vintage is not distinct from r.vintage and other.format_ml is not distinct from r.format_ml
        and other.status=r.status and other.variant is not null)
  ), page as materialized (
    select m.*,r.vintage,r.format_ml,r.variant,r.status,r.designation,r.title
    from matches m left join releases r on r.product_id=m.product_id
    order by m.score,m.producer->>'name',m.product->>'name',m.product_id,
      r.vintage desc nulls last,r.format_ml,r.variant,r.status,r.title,r.designation
    limit page_size offset page_start
  )
  select base.item || jsonb_build_object('base',base.item,'product_id',m.product_id,'producer_id',m.producer_id,
    'cuvee',coalesce(m.title,base.item->>'cuvee'),
    'appellation',m.product->>'appellation','area',m.product->>'region',
    'version',m.version,'vintage',m.vintage,'format_ml',coalesce(m.format_ml,(m.product->>'format_constraint_ml')::int),
    'format_constraint_ml',m.product->'format_constraint_ml',
    'color',coalesce(m.variant,t.v->>'color',nullif(m.product->>'color','other')),
    'status',coalesce(m.status,'unknown'),'traits',t.v,
    'classification',coalesce(m.designation,base.item->>'classification')),m.score
  from page m
  cross join lateral (select private.library_traits_for(h,m.product_id,coalesce(m.vintage,y),m.format_ml,
    m.variant,m.status='non_vintage') v offset 0) t
  cross join lateral (select private.library_traits_for(h,m.product_id,coalesce(m.vintage,y),null) v offset 0) generic
  cross join lateral (select jsonb_build_object(
    'producer',private.library_period_name(m.producer,coalesce(m.vintage,y)),
    'cuvee',private.library_period_name(m.product,coalesce(m.vintage,y)),
    'status','unknown','format_ml',null,'traits',generic.v,
    'color',coalesce(generic.v->>'color',case when m.product->>'format_constraint_ml' is null
      then nullif(m.product->>'color','other') end),
    'classification',coalesce(
      (select case when count(distinct a->>'classification')=1 then min(a->>'classification') end
       from jsonb_array_elements(m.product->'classification_history') a
       where coalesce(m.vintage,y) between (a->>'from_year')::int and coalesce((a->>'to_year')::int,2200)),
      case when jsonb_array_length(m.product->'classification_history')=0
        then m.product->>'classification' end)) item offset 0) base
$$;

create function public.search_library_directory(p_household_id uuid, p_query text, p_vintage int default null,
  p_offset int default 0,p_version text default null)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare q text:=private.library_words(p_query); ver text; results jsonb; places jsonb;
begin
  perform private.require_household_member(p_household_id);
  if q is null or length(q) not between 2 and 120 or p_offset is null or p_offset<0 or p_vintage not between 1800 and 2200 then
    raise exception using errcode='22023',message='Invalid library search';
  end if;
  ver:=md5(concat_ws('|',private.library_generation(p_household_id),q,p_vintage));
  if p_offset>0 and ver is distinct from p_version then
    raise exception using errcode='40001',message='Library changed during search';
  end if;
  select coalesce(jsonb_agg(item),'[]') into results from (
    select item from private.library_rows(p_household_id,null,p_vintage,q,p_offset,31)
  ) pages;
  select coalesce(jsonb_agg(distinct jsonb_build_object('kind',f.payload->>'kind','text',f.payload->>'text','sources',f.sources)),'[]')
    into places from private.library_admitted_claims(p_household_id) f
    where f.kind='fact' and f.place_id is not null and exists(select from private.library_admitted_claims(p_household_id) p
      where p.kind='place' and p.place_id=f.place_id and strpos(private.library_words(p.payload->>'name'),q)>0);
  return jsonb_build_object('items',results-30,'places',places,'version',ver,'complete',jsonb_array_length(results)<=30);
end;
$$;

-- Unambiguous, private read-time resolution. Never turn a cellar label into a
-- canonical identity. Stock entered for later identification is deliberately
-- excluded, as are rejected matches and explicitly detached wines.
create function private.library_compatible(w public.wines, item jsonb)
returns boolean language sql immutable set search_path='' as $$
  select (item->>'status') is distinct from 'not_produced'
    and (w.vintage is null or item->>'status'<>'non_vintage')
    and (w.format_ml is null or (item->>'format_constraint_ml')::int is null
      or (item->>'format_constraint_ml')::int=w.format_ml)
    and (nullif(item->>'color','other') is null or w.color='other'
      or (w.color in ('sweet','sparkling','fortified') and item->>'color' in ('red','white','rose','orange'))
      or private.library_words(w.color)=private.library_words(item->>'color'))
    and (nullif(private.library_words(w.appellation),'') is null or nullif(item->>'appellation','') is null
      or private.library_words(w.appellation)=private.library_words(item->>'appellation'))
    and (nullif(private.library_words(w.area),'') is null or nullif(item->>'area','') is null
      or private.library_words(w.area)=private.library_words(item->>'area'))
$$;

-- An explicit non-production or incompatible variant also blocks a
-- pre-existing FK. Keep the decision for recovery when evidence changes.
create function private.library_variant_matches(w public.wines, target uuid)
returns boolean language sql stable set search_path='' as $$
  with editions as materialized (
    select c.payload from private.library_admitted_claims(w.household_id) c
    where c.product_id=target and c.kind='edition' and c.vintage=w.vintage
      and (c.format_ml is null or c.format_ml=w.format_ml)
  )
  select not exists(select from editions where payload->>'status'='not_produced')
    and (w.color not in ('red','white','rose','orange')
      or not exists(select from editions where payload->>'color' is not null)
      or exists(select from editions where payload->>'color'=w.color))
$$;

create function private.library_variant(item jsonb) returns jsonb
language sql immutable set search_path='' as $$
  select jsonb_build_object('vintage',item->'vintage','color',item->'color',
    'format_ml',item->'format_ml','status',item->'status')
$$;

-- A specific format is never the fallback for a different bottle.
create function private.library_bottle_row(item jsonb, volume int) returns jsonb
language sql immutable set search_path='' as $$
  select case when (item->>'format_ml')::int<>volume then item||(item->'base')
    else item end
$$;

create function private.library_linked_product(p_wine_id uuid) returns uuid
language plpgsql stable set search_path='' as $$
declare w public.wines%rowtype; picked uuid; selection jsonb;
begin
  select * into w from public.wines where id=p_wine_id and merged_into_wine_id is null;
  if not found or exists(select from private.library_deferred_wines where wine_id=p_wine_id) then return null; end if;
  if w.wine_reference_type='product' then picked:=w.wine_reference_id;
  elsif w.wine_reference_type='release' then
    select product_id into picked from public.wine_reference_releases where id=w.wine_reference_id
      and vintage_year is not distinct from w.vintage;
  elsif w.wine_reference_type='package' then
    select r.product_id into picked from public.wine_reference_packages k join public.wine_reference_releases r
      on r.id=k.release_id where k.id=w.wine_reference_id and r.vintage_year is not distinct from w.vintage;
  end if;
  if picked is not null then
    if exists(select from public.wine_reference_supersessions s where s.predecessor_entity_id=picked) then return null; end if;
    if exists(select from public.wine_reference_products p where p.id=picked and p.canonical_name='restricted:'||p.id)
      and not exists(select from private.library_admitted_claims(w.household_id) c where c.kind='product' and c.product_id=picked)
      then return null; end if;
    selection:=private.library_wine_variant(w.id);
    if selection is not null then
      w.vintage:=coalesce(w.vintage,(selection->>'vintage')::int);
      if w.color not in ('red','white','rose','orange') then w.color:=coalesce(selection->>'color',w.color); end if;
      if not exists(select from private.library_rows(w.household_id,picked,w.vintage)
        where private.library_variant(item)=selection) then return null; end if;
    end if;
    if not private.library_variant_matches(w,picked) then return null; end if;
    -- One parallel colour cannot veto another compatible product claim.
    if exists(select from private.library_admitted_claims(w.household_id) c
      where c.kind='product' and c.product_id=picked
      having count(*)>0 and not bool_or(private.library_compatible(w,
        c.payload||jsonb_build_object('area',c.payload->'region','status','produced'))))
      then return null; end if;
    return picked;
  end if;
  if w.wine_reference_id is not null or not exists(select from private.library_admitted_claims(w.household_id) c where c.kind='product')
    or exists(select from private.household_wine_identity_decisions d where d.wine_id=w.id and d.action='remove')
    or exists(select from public.wine_reference_match_decisions d where d.wine_id=w.id and d.decision='rejected'
      and d.source_fingerprint=private.wine_reference_source_fingerprint(w))
    then return null; end if;
  -- An exact pair (including established aliases) can resolve a previously
  -- stocked wine. One weak name, one place or a file-local id cannot.
  with c as materialized (select * from private.library_admitted_claims(w.household_id)
    where kind in ('producer','product','edition'))
  select case when count(distinct t.product_id)=1 then min(t.product_id::text)::uuid end into picked
    from c t join c r on r.kind='producer' and r.producer_id=t.producer_id
    where t.kind='product' and private.library_compatible(w,t.payload||jsonb_build_object('area',t.payload->'region','status','produced'))
      and exists(select from jsonb_array_elements_text(jsonb_build_array(private.library_period_name(r.payload,w.vintage))||coalesce(r.payload->'aliases','[]')) a
        where private.library_words(a)=private.library_words(w.producer))
      and exists(select from jsonb_array_elements_text(jsonb_build_array(private.library_period_name(t.payload,w.vintage))||coalesce(t.payload->'aliases','[]')) a
        where private.library_words(a)=private.library_words(w.cuvee))
      and not exists(select from c v where v.product_id=t.product_id and v.kind='edition' and v.vintage=w.vintage
        and v.payload->>'status'='not_produced')
      and not exists(select from public.wine_reference_supersessions s where s.predecessor_entity_id in (r.producer_id,t.product_id));
  if picked is not null and private.library_variant_matches(w,picked) then return picked; end if;
  return null;
end
$$;

create function private.library_wine_traits(p_wine_id uuid) returns jsonb
language plpgsql stable set search_path='' as $$
declare w public.wines%rowtype; product uuid; result jsonb:='{"sources":{}}'; local_values jsonb; k text; selection jsonb;
begin
  select * into w from public.wines where id=p_wine_id and merged_into_wine_id is null;
  if not found then return null; end if;
  product:=private.library_linked_product(w.id);
  if product is not null then
    selection:=private.library_wine_variant(w.id);
    result:=private.library_traits_for(w.household_id,product,coalesce(w.vintage,(selection->>'vintage')::int),w.format_ml,
      case when w.color in ('red','white','rose','orange') then w.color else selection->>'color' end,
      selection->>'status'='non_vintage');
    if w.vintage is null and selection->>'status'='non_vintage' then
      result:=result||'{"non_vintage":true}'::jsonb;
    elsif w.vintage is null and selection->>'vintage' is not null then
      result:=result||jsonb_build_object('vintage',selection->'vintage');
    end if;
  end if;
  local_values:=jsonb_strip_nulls(jsonb_build_object(
    'color',case when w.color in ('red','white','rose','orange') then w.color end,
    'sparkling',case when w.color='sparkling' then true end,
    'sweetness',coalesce(w.sweetness_category,case when w.color='sweet' then 'sweet' end),
    'fortification',case when w.color='fortified' then 'fortified' end));
  for k in select jsonb_object_keys(local_values) loop
    -- A broad local class cannot prove or disprove a more precise documented value.
    if (k='sweetness' and local_values->>k='sweet' and result->>k='liquoreux')
       or (k='fortification' and result->>k='muted') then continue; end if;
    if result->k is distinct from local_values->k then
      result:=jsonb_set(result||jsonb_build_object(k,local_values->k),array['sources',k],'{"scope":"household"}');
    end if;
  end loop;
  return result;
end
$$;

create function private.library_wine_token(w public.wines) returns text
language sql stable set search_path='' as $$
  select md5(jsonb_build_array(private.common_library_wine_input(w),w.sweetness_category,w.country,
    w.vineyard,w.grape_composition,w.alcohol_percent,
    (select d.id from private.household_wine_identity_decisions d where d.wine_id=w.id order by d.decided_at desc,d.id desc limit 1),
    (select d.created_at from private.library_deferred_wines d where d.wine_id=w.id))::text)
$$;

create function public.get_library_link(p_wine_id uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare h uuid:=private.require_wine_member(p_wine_id); w public.wines%rowtype;
  picked uuid; details jsonb; facts jsonb; state text; selection jsonb; traits jsonb; token text;
begin
  select * into strict w from public.wines where id=p_wine_id and household_id=h and merged_into_wine_id is null;
  picked:=private.library_linked_product(w.id);
  token:=private.library_wine_token(w);
  traits:=private.library_wine_traits(w.id);
  if picked is not null then
    selection:=private.library_wine_variant(w.id);
    w.vintage:=coalesce(w.vintage,(selection->>'vintage')::int);
    with options as (
      select private.library_bottle_row(item,w.format_ml) row_data
      from private.library_rows(h,picked,w.vintage)
      where selection is null or private.library_variant(item)=selection
    ), matching as (
      select row_data from options where private.library_compatible(w,row_data)
        and (traits->>'color' is null or row_data->>'color' is null or row_data->>'color'=traits->>'color')
    )
    select case when count(distinct private.library_variant(row_data))>1
              or (w.vintage is null and selection is null) then
                (jsonb_agg(row_data)->0) || jsonb_build_object(
                  'producer',p.producer->>'name','cuvee',p.product->>'name','classification',null,'status','unknown')
              else jsonb_agg(row_data)->0 end
    into details from matching cross join private.library_products(h,picked) p group by p.producer,p.product;
    if details is not null then
      details:=(details-'base')||jsonb_build_object('vintage',w.vintage,'format_ml',w.format_ml,
        'color',traits->'color','traits',traits);
    end if;
    if details is null then
      select jsonb_build_object('product_id',p.id,'producer_id',a.id,'producer',a.canonical_name,'cuvee',p.canonical_name)
        into details from public.wine_reference_products p join public.wine_reference_producers a on a.id=p.producer_id
        where p.id=picked and p.canonical_name not like 'restricted:%' and a.canonical_name not like 'restricted:%'
          and w.wine_reference_id is not null;
    end if;
    select jsonb_agg(distinct jsonb_build_object('kind',c.payload->>'kind','text',c.payload->>'text','sources',c.sources))
      into facts from private.library_admitted_claims(h) c
      where c.kind='fact' and c.payload->>'text' is not null and (c.product_id=picked or (c.product_id is null and c.producer_id=(details->>'producer_id')::uuid))
        and (c.vintage is null or c.vintage=w.vintage) and (c.format_ml is null or c.format_ml=w.format_ml);
  end if;
  state:=case when details is not null then 'linked'
    when w.wine_reference_id is not null or picked is not null then 'unavailable'
    when exists(select from private.library_deferred_wines where wine_id=w.id) then 'deferred'
    else 'absent' end;
  return jsonb_build_object('status',state,'product',details,'token',token,
    'traits',traits,'facts',coalesce(facts,'[]'));
end
$$;

-- Reusing the existing FK and decision journal keeps acquisitions, personal
-- guidance, attachments and every physical position on the original wine.
create function public.set_library_link(p_wine_id uuid,p_product_id uuid,p_version text default null,
  p_action text default 'link',p_expected text default null,p_non_vintage boolean default false,
  p_variant jsonb default null) returns jsonb
language plpgsql security definer set search_path='' as $$
declare w public.wines%rowtype; h uuid:=private.require_wine_member(p_wine_id); chosen jsonb; new_ref uuid;
  selected_wine public.wines%rowtype;
begin
  if private.require_household_member(h)<>'owner' then raise exception using errcode='42501',message='Owner required'; end if;
  select * into strict w from public.wines where id=p_wine_id and household_id=h and merged_into_wine_id is null for update;
  if private.library_wine_token(w) is distinct from p_expected then
    raise exception using errcode='40001',message='The private wine changed';
  end if;
  if p_action='link' and p_product_id is not null then
    if w.wine_reference_id is not null and private.library_linked_product(w.id) is distinct from p_product_id then
      raise exception using errcode='22023',message='Detach the current identity first';
    end if;
    if p_variant is not null and (jsonb_typeof(p_variant)<>'object'
       or (p_variant->>'status'='non_vintage') is distinct from p_non_vintage
       or (w.vintage is not null and p_variant->>'vintage' is not null and w.vintage::text<>p_variant->>'vintage')
       or (p_variant->>'format_ml' is not null and p_variant->>'format_ml'<>w.format_ml::text)) then
      raise exception using errcode='22023',message='Incompatible or unavailable reference';
    end if;
    select item into chosen from private.library_rows(h,p_product_id,w.vintage)
      where item->>'version'=p_version and private.library_variant_matches(w,p_product_id)
        and (case when p_variant is not null then private.library_variant(item)=p_variant and private.library_compatible(w,item)
          else private.library_compatible(w,private.library_bottle_row(item,w.format_ml)) end)
        and (not p_non_vintage or (w.vintage is null and item->>'status'='non_vintage'
          and (item->>'format_ml' is null or (item->>'format_ml')::int=w.format_ml)))
      limit 1;
    if chosen is null then raise exception using errcode='22023',message='Incompatible or unavailable reference'; end if;
    if p_variant is not null then
      selected_wine:=w;
      selected_wine.vintage:=coalesce(w.vintage,(p_variant->>'vintage')::int);
      if w.color not in ('red','white','rose','orange') then
        selected_wine.color:=coalesce(p_variant->>'color',w.color);
      end if;
      if not private.library_variant_matches(selected_wine,p_product_id) then
        raise exception using errcode='22023',message='Incompatible or unavailable reference';
      end if;
    end if;
    new_ref:=p_product_id;
    -- Older callers select a product only. Do not silently adopt a row
    -- selected by LIMIT, even if a single colour is documented today.
    if p_variant is null and p_non_vintage then
      select case when count(distinct private.library_variant(item))=1
        then jsonb_agg(private.library_variant(item))->0 end into p_variant
        from private.library_rows(h,p_product_id,null)
        where item->>'status'='non_vintage' and private.library_compatible(w,item)
          and (item->>'format_ml' is null or (item->>'format_ml')::int=w.format_ml);
      if p_variant is null then raise exception using errcode='22023',message='Ambiguous non-vintage edition'; end if;
    end if;
    delete from private.library_deferred_wines where wine_id=w.id;
  elsif p_action='detach' and p_product_id is null then
    if w.wine_reference_id is null and private.library_linked_product(w.id) is null then
      raise exception using errcode='22023',message='No link to remove';
    end if;
    insert into private.library_deferred_wines(wine_id,actor) values(w.id,auth.uid()) on conflict do nothing;
  else
    raise exception using errcode='22023',message='Invalid link decision';
  end if;
  update public.wines set wine_reference_id=new_ref, wine_reference_type=case when new_ref is not null then 'product' end
    where id=w.id;
  insert into private.household_wine_identity_decisions(household_id,wine_id,source_fingerprint,source_snapshot,
    previous_reference_id,previous_reference_type,reference_id,reference_type,action,decided_by,decided_at,library_variant)
  values(h,w.id,private.wine_reference_source_fingerprint(w),private.wine_reference_source_snapshot(w),
    w.wine_reference_id,w.wine_reference_type,new_ref,case when new_ref is not null then 'product' end,
    case when new_ref is null then 'remove' else 'link' end,auth.uid(),clock_timestamp(),
    case when new_ref is not null then p_variant end);
  return public.get_library_link(w.id);
end
$$;

-- Called after acceptance of an inventory intent. An offline selection that
-- no longer matches is kept private. Never displace a confirmed decision.
create function private.link_library_add(p_wine_id uuid,p_selection jsonb)
returns boolean language plpgsql set search_path='' as $$
declare w public.wines%rowtype; selected uuid;
begin
  select * into strict w from public.wines where id=p_wine_id for update;
  if private.require_household_member(w.household_id)<>'owner' then raise exception using errcode='42501',message='Owner required'; end if;
  if w.wine_reference_id is not null or exists(select from private.household_wine_identity_decisions where wine_id=w.id)
    or exists(select from private.library_deferred_wines where wine_id=w.id) then return false; end if;
  if p_selection->>'product_id' ~* '^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$' then
    selected:=(p_selection->>'product_id')::uuid;
    if exists(select from private.library_rows(w.household_id,selected,w.vintage) o
      cross join lateral (select private.library_bottle_row(o.item,w.format_ml) item) r
      where r.item->>'version'=p_selection->>'version' and private.library_compatible(w,r.item)
        and private.library_words(r.item->>'producer')=private.library_words(w.producer)
        and private.library_words(r.item->>'cuvee')=private.library_words(w.cuvee)
        and private.library_variant_matches(w,selected)
        and (w.vintage is not null or r.item->>'vintage' is null)
        and (not (p_selection ? 'non_vintage') or (r.item->>'status'='non_vintage'
          and (r.item->>'format_ml' is null or (r.item->>'format_ml')::int=w.format_ml))))
      and not exists(select from public.wine_reference_match_decisions d where d.wine_id=w.id and d.decision='rejected') then
        perform public.set_library_link(w.id,selected,p_selection->>'version','link',private.library_wine_token(w),
          p_selection ? 'non_vintage');
        return true;
    end if;
  end if;
  insert into private.library_deferred_wines(wine_id,actor) values(w.id,auth.uid()) on conflict do nothing;
  return false;
end
$$;

-- A conditional, household-scoped refresh. No files or member preferences
-- are copied. The client can retain unrelated decisions across a withdrawal.
create function public.library_session(p_household_id uuid,p_since text default null)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare gen text; changes jsonb;
begin
  perform private.require_household_member(p_household_id);
  gen:=md5(private.library_generation(p_household_id)||coalesce((select string_agg(
    md5(private.common_library_wine_input(w)::text||coalesce(w.sweetness_category,'')||w.id::text),'' order by w.id)
    from public.wines w where w.household_id=p_household_id and w.merged_into_wine_id is null),''));
  if gen=p_since then return jsonb_build_object('version',gen); end if;
  with claims as materialized (select * from private.library_admitted_claims(p_household_id)),
  wines as materialized (
    select w.id,coalesce(w.vintage,(v.choice->>'vintage')::int) vintage,w.format_ml,
      case when w.color in ('red','white','rose','orange') then w.color
        else v.choice->>'color' end color,
      private.library_linked_product(w.id) product_id
    from public.wines w
    cross join lateral (select case when w.wine_reference_type='product'
      then private.library_wine_variant(w.id) end choice offset 0) v
    where w.household_id=p_household_id and w.merged_into_wine_id is null
      and exists(select from claims where kind='product')
  ), affected as (
    select w.id, w.product_id, md5(jsonb_build_array(w.product_id,w.vintage,w.format_ml,w.color,
      string_agg(c.version,',' order by c.claim_id))::text) version
    from wines w join claims c on w.product_id=c.product_id
    where (c.kind in ('window','traits','edition','product') or
        (c.kind='fact' and c.payload->>'kind' in ('structure','pairing')))
      and (c.vintage is null or c.vintage=w.vintage) and (c.format_ml is null or c.format_ml=w.format_ml)
      -- A different colour at this vintage and volume can invalidate an
      -- unqualified optimum. Only the opaque token covers all scoped colours.
    group by w.id,w.product_id,w.vintage,w.format_ml,w.color
  )
  select jsonb_object_agg(id,jsonb_build_object('version',version,'product_id',product_id,
    'traits',private.library_wine_traits(id))) into changes from affected;
  return jsonb_build_object('version',gen,'wines',coalesce(changes,'{}'));
end
$$;

revoke all on function private.library_words(text),private.library_generation(uuid),private.library_products(uuid,uuid),
  private.library_intake_current(uuid,text,uuid,uuid),private.library_variant(jsonb),
  private.library_bottle_row(jsonb,integer),private.library_wine_variant(uuid),
  private.library_traits_for(uuid,uuid,integer,integer,text,boolean),private.library_variant_matches(public.wines,uuid),private.library_period_name(jsonb,integer),
  private.library_rows(uuid,uuid,integer,text,integer,integer),private.library_compatible(public.wines,jsonb),
  private.library_linked_product(uuid),private.library_wine_traits(uuid),private.library_wine_token(public.wines),
  private.link_library_add(uuid,jsonb)
  from public, anon, authenticated, powersync_role, service_role;
revoke all on function public.search_library_directory(uuid,text,integer,integer,text),
  public.get_library_link(uuid),public.set_library_link(uuid,uuid,text,text,text,boolean,jsonb),public.library_session(uuid,text)
  from public, anon, authenticated, powersync_role, service_role;
grant execute on function public.search_library_directory(uuid,text,integer,integer,text),
  public.get_library_link(uuid),public.set_library_link(uuid,uuid,text,text,text,boolean,jsonb),public.library_session(uuid,text)
  to authenticated;
commit;
