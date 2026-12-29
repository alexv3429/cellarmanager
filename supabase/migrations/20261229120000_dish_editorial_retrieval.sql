begin;

-- Keep a single resolution policy for both directions of the relationship.
-- The caller has already checked membership and excluded merged wines.
create function private.dish_reference_product(w public.wines, candidate boolean, targets uuid[])
returns uuid language plpgsql stable set search_path='' as $$
declare product uuid; legacy_product uuid;
begin
 if candidate then product:=private.library_linked_product(w.id); end if;
 -- An older identity reader may help recover archived shares only if the
 -- current library has not deliberately rejected, deferred or contradicted
 -- the wine. Never bypass a refused explicit link or variant.
 if product is null and w.wine_reference_id is null
   and not exists(select 1 from private.library_deferred_wines d where d.wine_id=w.id)
   and not exists(select 1 from private.household_wine_identity_decisions d where d.wine_id=w.id and d.action='remove')
   and not exists(select 1 from public.wine_reference_match_decisions d where d.wine_id=w.id and d.decision='rejected'
     and d.source_fingerprint=private.wine_reference_source_fingerprint(w)) then
  legacy_product:=nullif(public.get_wine_editorial_identity(w.id)->>'product_id','')::uuid;
  if legacy_product is not null and (targets is null or legacy_product=any(targets))
    and private.library_variant_matches(w,legacy_product)
    and not exists(select 1 from public.wine_reference_supersessions s where s.predecessor_entity_id=legacy_product)
    and not exists(select 1 from public.wine_reference_products p where p.id=legacy_product
      and p.canonical_name='restricted:'||p.id and not exists(select 1 from private.library_admitted_claims(w.household_id) c
        where c.kind='product' and c.product_id=legacy_product))
    and not exists(select 1 from private.library_admitted_claims(w.household_id) c where c.kind='product' and c.product_id=legacy_product
      having count(*)>0 and not bool_or(private.library_compatible(w,c.payload||jsonb_build_object('area',c.payload->'region','status','produced')))) then
   product:=legacy_product;
  end if;
 end if;
 return product;
end $$;
revoke all on function private.dish_reference_product(public.wines,boolean,uuid[])
 from public,anon,authenticated,powersync_role,service_role;

create or replace function public.get_wine_dish_references(p_wine uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare w public.wines%rowtype; product uuid; color text; effective_year integer; result jsonb; profile_keys text[];
begin
 select * into w from public.wines where id=p_wine and merged_into_wine_id is null;
 if not found or auth.uid() is null or not exists(select 1 from public.household_members m
   where m.household_id=w.household_id and m.user_id=auth.uid()) then
  raise exception using errcode='42501',message='Wine is not accessible';
 end if;
 product:=private.dish_reference_product(w,true,null);
 select coalesce(array_agg(value->>'key'),'{}'::text[]) into profile_keys
  from jsonb_array_elements(public.get_pairing_dish_profiles(w.household_id));
 color:=case when w.color in ('red','white','rose','orange') then w.color else private.library_wine_traits(w.id)->>'color' end;
 effective_year:=coalesce(w.vintage,case when private.library_wine_traits(w.id)->>'vintage' ~ '^[0-9]{4}$'
  then (private.library_wine_traits(w.id)->>'vintage')::integer end);
 with matches as materialized (
  select distinct x.dish_id,x.raw_key,x.language,x.strength,x.rationale,x.sources,x.source_kind,x.source_ref,x.profile_index,x.item_index,
   x.format_ml,x.wine_color,x.first_vintage,x.last_vintage from private.current_dish_items(w.household_id) x
  where x.product_id=product and x.wine_color is not null and x.wine_color=color
   and (x.format_ml is null or x.format_ml=w.format_ml)
   and (x.first_vintage is null or effective_year>=x.first_vintage)
   and (x.last_vintage is null or effective_year<=x.last_vintage)
 ), grouped as (
  select dish_id,case when dish_id is null then raw_key end unresolved_key,
   bool_or(strength='avoid') avoids,bool_or(strength<>'avoid') supports,
   jsonb_agg(distinct jsonb_build_object('strength',strength,'reason',rationale,'language',language,'sources',sources,
     'scope',jsonb_build_object('kind',source_kind,'subject',case when source_kind='archive' then 'product' else 'cuvee' end,
       'format_ml',format_ml,'wine_color',wine_color,
       'first_vintage',first_vintage,'last_vintage',last_vintage))) evidence,
   jsonb_agg(distinct jsonb_build_object('language',language,'text',replace(raw_key,'_',' '))) source_names
  from matches group by dish_id,case when dish_id is null then raw_key end
 )
 select coalesce(jsonb_agg(jsonb_build_object('id',g.dish_id,'names',coalesce(i.names,'{}'::jsonb),
   'source_names',g.source_names,'wine_identity',private.wine_identity_snapshot(w),'wine_edit_token',private.wine_edit_token(w.id),
   'offline_labels',coalesce((select jsonb_agg(jsonb_build_object('text',r.offline_grant->>'text','language',r.offline_grant->>'language',
     'user_id',auth.uid(),'household_id',w.household_id,'wine_id',w.id,'wine_identity',private.wine_identity_snapshot(w),
     'wine_edit_token',private.wine_edit_token(w.id),'server_time',statement_timestamp(),
     'expires_at',least((r.offline_grant->>'valid_until')::timestamptz,private.dish_authorization_deadline(w.household_id),statement_timestamp()+interval '1 hour')) order by r.offline_grant->>'language',r.reference)
    from matches m join private.dish_reference_import_items r on r.source_kind=m.source_kind and r.source_ref=m.source_ref
      and r.profile_index=m.profile_index and r.item_index=m.item_index and r.dish_id=g.dish_id
    join private.dish_reference_import_heads h on h.reference=r.reference and h.version=r.version
    where m.dish_id=g.dish_id and r.offline_grant is not null
      and (r.offline_grant#>>'{audience,scope}'='all-authorized-households'
       or (r.offline_grant#>>'{audience,scope}'='household' and (r.offline_grant#>>'{audience,household_id}')::uuid=w.household_id))
      and (r.offline_grant->>'valid_until')::timestamptz>statement_timestamp()
    ),'[]'::jsonb),
   'profile_key',case when i.profile_key=any(profile_keys) then i.profile_key end,
   'polarity',case when g.dish_id is null then 'unresolved' when avoids and supports then 'conflict' when avoids then 'avoid' else 'positive' end,
   'evidence',g.evidence) order by g.dish_id),'[]'::jsonb) into result
 from grouped g left join private.dish_reference_identities i on i.id=g.dish_id and i.status='active';
 return result;
end $$;
create or replace function public.get_dish_editorial_suggestions(p_household_id uuid,p_dish_id uuid,
 p_cellar_ids uuid[] default null,p_colors text[] default null,p_origin_wine uuid default null,p_limit integer default 3)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb; warnings jsonb; total integer; origin_reason text; origin_polarity text; origin public.wines%rowtype; profile_key text;
 origin_local integer; origin_elsewhere integer; source_generation text; documented boolean;
begin
 perform private.require_household_member(p_household_id);
 p_dish_id:=private.dish_reference_resolved_id(p_dish_id);
 source_generation:=private.pairing_response_generation(p_household_id,auth.uid());
 if p_dish_id is null or p_limit is null or p_limit<1 or
   (p_cellar_ids is not null and (array_position(p_cellar_ids,null) is not null or exists(
     select 1 from unnest(p_cellar_ids) selected(id) where not exists(select 1 from public.cellars c
      where c.id=selected.id and c.household_id=p_household_id and c.is_active)))) or
   (p_colors is not null and (array_position(p_colors,null) is not null or exists(
     select 1 from unnest(p_colors) color where color not in ('red','white','rose','sparkling','sweet','fortified','other')))) then
  raise exception using errcode='22023',message='Choose valid pairing filters';
 end if;
 -- A scoring profile must go through the ordinary comparison engine; an
 -- editorial mention never adds points or substitutes for missing attributes.
 select i.profile_key into profile_key from private.dish_reference_identities i
  where i.id=p_dish_id and i.status='active' and exists(
   select 1 from jsonb_array_elements(public.get_pairing_dish_profiles(p_household_id)) x where x->>'key'=i.profile_key);

 -- Validate the caller's source rights once in this statement, never cache
 -- them across requests. Keep the requested origin even when out of stock.
 with items as materialized (
  select * from private.current_dish_items(p_household_id) i where i.dish_id=p_dish_id
 ), scoped as materialized (
  select b.wine_id,sum(b.quantity)::integer quantity from private.available_bottles b
   join public.locations l on l.household_id=b.household_id and l.id=b.location_id
   where b.household_id=p_household_id and (p_cellar_ids is null or l.cellar_id=any(p_cellar_ids))
   group by b.wine_id
 ), linked as materialized (
  select w.id, w.format_ml, w.vintage, w.color, s.quantity,
   private.dish_reference_product(w,w.id in (select private.library_candidate_wines(p_household_id)),
     array(select distinct product_id from items)) product_id
  from public.wines w left join scoped s on s.wine_id=w.id
  where w.household_id=p_household_id and w.merged_into_wine_id is null
   and (s.wine_id is not null or w.id=p_origin_wine) and exists(select from items)
 ), scoped_items as materialized (
  select w.id,w.quantity,
   case when w.color in ('red','white','rose','orange') then w.color
     else private.library_wine_traits(w.id)->>'color' end as color,
   coalesce(w.vintage,case when private.library_wine_traits(w.id)->>'vintage' ~ '^[0-9]{4}$'
     then (private.library_wine_traits(w.id)->>'vintage')::integer end) as effective_year, i.*
  from linked w join items i on i.product_id=w.product_id
  where i.wine_color is not null and (i.format_ml is null or i.format_ml=w.format_ml)
 ), matched as materialized (
  select id,quantity,
   case when bool_or(strength='avoid') then
     case when bool_or(strength<>'avoid') then 'conflict' else 'avoid' end
     else 'positive' end polarity,
   jsonb_agg(distinct jsonb_build_object('strength',strength,'reason',rationale,'language',language,'sources',sources,
     'scope',jsonb_build_object('kind',source_kind,'subject',case when source_kind='archive' then 'product' else 'cuvee' end,
       'format_ml',format_ml,'wine_color',wine_color,
       'first_vintage',first_vintage,'last_vintage',last_vintage))) evidence
  from scoped_items
  where wine_color=color and (first_vintage is null or effective_year>=first_vintage)
    and (last_vintage is null or effective_year<=last_vintage)
  group by id,quantity
 ), stocked as materialized (
  -- Do not let the planner push profile validation below the evidence join.
  select w as wine,m.quantity,m.polarity,m.evidence from matched m join public.wines w on w.id=m.id
  where m.quantity is not null and w.household_id=p_household_id
 ), eligible as materialized (
  select (s.wine).*,s.quantity,s.polarity,s.evidence from stocked s
  where private.dish_wine_matches_colors(s.wine,p_colors)
    and (profile_key is null or not private.dish_wine_profile_complete(s.wine))
 ), rows as (
  select e.*,row_number() over(order by lower(e.producer),lower(e.cuvee),e.vintage nulls last,e.id) position from eligible e where polarity='positive'
 )
 select (select count(*)::integer from rows),coalesce((select jsonb_agg(jsonb_build_object(
  'wine_id',r.id,'producer',r.producer,'cuvee',r.cuvee,'vintage',r.vintage,'color',r.color,'format_ml',r.format_ml,
  'appellation',r.appellation,'area',r.area,
  'quantity',r.quantity,'score',null,'evidence',r.evidence,
  'maturity',public.get_wine_maturity(r.id)->'effective_maturity',
  'locations',(select coalesce(jsonb_agg(jsonb_build_object('location_id',l.id,'location',l.code,'cellar_id',c.id,
    'cellar',c.name,'quantity',b.quantity,'revision',b.revision) order by c.name,l.code,l.id),'[]'::jsonb)
    from private.available_bottles b join public.locations l on l.id=b.location_id and l.household_id=b.household_id
    join public.cellars c on c.id=l.cellar_id and c.household_id=l.household_id
    where b.household_id=p_household_id and b.wine_id=r.id and
     (p_cellar_ids is null or l.cellar_id=any(p_cellar_ids))),
  'quantity_elsewhere',(select coalesce(sum(b.quantity),0)::integer from private.available_bottles b
    join public.locations l on l.id=b.location_id and l.household_id=b.household_id
    where b.household_id=p_household_id and b.wine_id=r.id and p_cellar_ids is not null
      and not (l.cellar_id=any(p_cellar_ids)))) order by r.position)
  from rows r where r.position<=p_limit),'[]'::jsonb),
  (select coalesce(jsonb_agg(jsonb_build_object('wine_id',w.id,'producer',w.producer,'cuvee',w.cuvee,
    'vintage',w.vintage,'polarity',w.polarity,'evidence',w.evidence,
    'maturity',public.get_wine_maturity(w.id)->'effective_maturity')
    order by lower(w.producer),lower(w.cuvee),w.id),'[]'::jsonb)
   from eligible w where w.polarity in ('avoid','conflict')),
  (select m.polarity from matched m where m.id=p_origin_wine),
  exists(select from items)
 into total,result,warnings,origin_polarity,documented;
 if not documented and not exists(select 1 from private.dish_reference_import_entries e
    join private.dish_reference_import_heads h on h.reference=e.reference and h.version=e.version where e.dish_id=p_dish_id) then
  raise exception using errcode='22023',message='Unknown pairing preparation';
 end if;
 if p_origin_wine is not null then
  select * into origin from public.wines w where w.id=p_origin_wine and w.household_id=p_household_id and w.merged_into_wine_id is null;
  if origin_polarity is not null then
   select coalesce(sum(b.quantity) filter(where p_cellar_ids is null or l.cellar_id=any(p_cellar_ids)),0)::integer,
     coalesce(sum(b.quantity) filter(where p_cellar_ids is not null and not (l.cellar_id=any(p_cellar_ids))),0)::integer
    into origin_local,origin_elsewhere from private.available_bottles b join public.locations l on l.id=b.location_id and l.household_id=b.household_id
    where b.household_id=p_household_id and b.wine_id=origin.id;
   origin_reason:=case
    when origin_polarity='avoid' then 'discouraged'
    when origin_polarity='conflict' then 'conflicting-evidence'
    when not coalesce(private.dish_wine_matches_colors(origin,p_colors),false) then 'color-filter'
    when exists(select 1 from private.available_bottles b join public.locations l on l.id=b.location_id and l.household_id=b.household_id
      where b.household_id=p_household_id and b.wine_id=origin.id and (p_cellar_ids is null or l.cellar_id=any(p_cellar_ids)))
      and profile_key is not null and not private.dish_wine_profile_complete(origin) then 'profile-incomplete'
    when exists(select 1 from private.available_bottles b join public.locations l on l.id=b.location_id and l.household_id=b.household_id
      where b.household_id=p_household_id and b.wine_id=origin.id and (p_cellar_ids is null or l.cellar_id=any(p_cellar_ids))) then 'available'
    when exists(select 1 from public.holdings h join public.locations l on l.id=h.location_id and l.household_id=h.household_id and l.is_active
      join public.cellars c on c.id=l.cellar_id and c.household_id=l.household_id and c.is_active
      where h.household_id=p_household_id and h.wine_id=origin.id and h.held_quantity>0
       and (p_cellar_ids is null or l.cellar_id=any(p_cellar_ids))) then 'held'
    when exists(select 1 from public.bottle_allocations a join public.locations l on l.id=a.source_location_id and l.household_id=a.household_id and l.is_active
      join public.cellars c on c.id=l.cellar_id and c.household_id=l.household_id and c.is_active
      where a.household_id=p_household_id and a.wine_id=origin.id and a.kind='TAKE_OUT' and a.quantity>0
       and (p_cellar_ids is null or l.cellar_id=any(p_cellar_ids))) then 'out'
    when exists(select 1 from public.bottle_allocations a join public.locations l on l.id=a.source_location_id and l.household_id=a.household_id and l.is_active
      join public.cellars c on c.id=l.cellar_id and c.household_id=l.household_id and c.is_active
      where a.household_id=p_household_id and a.wine_id=origin.id and a.kind='DEPART' and a.quantity>0
       and (p_cellar_ids is null or l.cellar_id=any(p_cellar_ids))) then 'in-transit'
    when exists(select 1 from private.available_bottles b where b.household_id=p_household_id and b.wine_id=origin.id) then 'outside-selection'
    else 'unavailable' end;
  end if;
 end if;
 if source_generation is distinct from private.pairing_response_generation(p_household_id,auth.uid()) then
  raise exception using errcode='40001',message='Pairing inputs changed; retry the comparison'; end if;
 return jsonb_build_object('status',case when profile_key is null then 'unscored' else 'scored' end,'score',null,'suggestions',result,'total_count',total,
   'has_more',total>p_limit,'warnings',warnings,'origin_reason',origin_reason,'origin_local',origin_local,'origin_elsewhere',origin_elsewhere,
   'origin_wine_identity',case when origin_polarity is not null then private.wine_identity_snapshot(origin) end,
   'origin_wine_edit_token',case when origin_polarity is not null then private.wine_edit_token(origin.id) end,
   'advice_generation',source_generation);
end $$;

commit;
