begin;

-- Keep the existing identity rules while hashing only relevant candidate rows.
CREATE OR REPLACE FUNCTION private.common_library_product_candidates(p_producer text, p_cuvee text, p_vintage integer, p_color text, p_region uuid, p_appellation uuid, p_preferred_producer uuid DEFAULT NULL::uuid)
 RETURNS TABLE(producer_id uuid, product_id uuid, release_id uuid, score real, producer_score real, cuvee_score real, place_support boolean)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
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
  ), named_products as materialized (
    select p.id producer_id,pr.id product_id,ps.ps,
      greatest(private.common_library_identity_name_score(p_cuvee,pr.canonical_name,false),
        coalesce((select max(private.common_library_identity_name_score(p_cuvee,a.alias_value,false))
          from public.wine_reference_aliases a where a.entity_id=pr.id and a.entity_type='product'),0)) cs
    from producer_scores ps join public.wine_reference_producers p on p.id=ps.id
    join public.wine_reference_products pr on pr.producer_id=p.id
    where ps.ps>=0.78 and length(private.common_library_identity_text(p_cuvee))>=3
      and not exists(select 1 from public.wine_reference_supersessions x where x.predecessor_entity_id=pr.id)
      and (private.common_library_identity_text(pr.canonical_name) OPERATOR(extensions.%) private.common_library_identity_text(p_cuvee)
        or private.common_library_identity_text(pr.canonical_name) like '%'||private.common_library_identity_text(p_cuvee)||'%'
        or exists(select 1 from public.wine_reference_aliases a where a.entity_id=pr.id and a.entity_type='product'
          and (a.normalized_value OPERATOR(extensions.%) private.normalize_wine_reference_text(p_cuvee)
            or a.normalized_value=private.normalize_wine_reference_text(p_cuvee))))
  ), candidate_products as materialized (
    select * from named_products where cs>=0.80
  ), relevant_rows as materialized (
    select r.id,r.product_id,r.region_id,r.appellation_id,r.wine_color,r.vintage_year,v.status
    from candidate_products c join public.drinking_window_reference_rows r on r.product_id=c.product_id
    join public.drinking_window_reference_versions v on v.id=r.version_id
  ), verified_rows as materialized (
    select r.* from relevant_rows r where r.status='active' or exists(
      select 1 from private.common_library_editorial_window_shares sh where sh.reference_row_id=r.id
        and sh.content_sha256=private.common_library_editorial_window_fingerprint(r.id))
  ), candidates as (
    select c.*,
      exists(select 1 from verified_rows r where r.product_id=c.product_id
        and (p_appellation is not null and r.appellation_id=p_appellation
          or p_region is not null and private.drinking_window_place_contains(p_region,r.region_id))) supported,
      (select min(re.id::text)::uuid from public.wine_reference_releases re
        where re.product_id=c.product_id and re.vintage_year=p_vintage
          and not exists(select 1 from public.wine_reference_supersessions x where x.predecessor_entity_id=re.id)
        having count(*)=1) rid
    from candidate_products c
    where (p_color is null
      or not exists(select 1 from verified_rows r where r.product_id=c.product_id and r.wine_color is not null)
      or exists(select 1 from verified_rows r where r.product_id=c.product_id and r.wine_color=p_color))
      and (p_appellation is null
        or not exists(select 1 from verified_rows r where r.product_id=c.product_id and r.appellation_id is not null
          and (p_vintage is null or r.vintage_year=p_vintage))
        or exists(select 1 from verified_rows r where r.product_id=c.product_id and r.appellation_id=p_appellation
          and (p_vintage is null or r.vintage_year=p_vintage)))
  )
  select c.producer_id,c.product_id,c.rid,
    least(1::real,(0.5*c.ps+0.5*c.cs+case when c.supported then 0.04 else 0 end
      +case when c.rid is not null then 0.02 else 0 end)::real),c.ps,c.cs,c.supported
  from candidates c order by 4 desc,c.product_id;
$function$;

-- Resolve the descendant set once instead of traversing the same place graph
-- for every potential climat. The recursive edges are the exact inverse of
-- drinking_window_place_contains, including the legacy Premier Cru bridge.
alter function private.drinking_window_exact_classified_climat(uuid,uuid)
  rename to drinking_window_exact_climat_before_perf;
do $migration$
declare d text; needle text:='private.drinking_window_place_contains(p_appellation_id,p.id)';
begin
  select pg_get_functiondef('private.drinking_window_exact_climat_before_perf(uuid,uuid)'::regprocedure) into d;
  if position('with terms as (' in d)=0 or (length(d)-length(replace(d,needle,'')))/length(needle)<>3 then
    raise exception 'Climat lookup changed; refusing unsafe performance rewrite';
  end if;
  d:=replace(d,'with terms as (',$sql$with recursive descendants(id) as (
    select p.id from public.enrichment_places p where p.id=p_appellation_id
    union
    select next_place.id from descendants d join public.enrichment_places parent on parent.id=d.id
    cross join lateral (
      select child.id from public.enrichment_places child where child.parent_id=parent.id
      union
      select classified.id from public.enrichment_places classified
       where parent.place_type='appellation' and classified.place_type='appellation'
         and classified.parent_id=parent.parent_id and classified.id<>parent.id
         and classified.normalized_name=parent.normalized_name || ' premier cru'
    ) next_place
  ), terms as ($sql$);
  d:=replace(d,needle,'p.id in (select id from descendants)');
  execute d;
end;
$migration$;
create function private.drinking_window_exact_classified_climat(p_wine_id uuid,p_appellation_id uuid)
returns uuid language plpgsql stable security definer set search_path='' as $$
begin
  if p_wine_id is null or p_appellation_id is null
    or not private.drinking_window_wine_requires_cru_classification(p_wine_id) then return null; end if;
  return private.drinking_window_exact_climat_before_perf(p_wine_id,p_appellation_id);
end;
$$;
revoke all on function private.drinking_window_exact_climat_before_perf(uuid,uuid),
  private.drinking_window_exact_classified_climat(uuid,uuid)
  from public,anon,authenticated,powersync_role,service_role;
grant execute on function private.drinking_window_exact_classified_climat(uuid,uuid) to postgres;

-- A climat cannot influence a reference version with no row for this
-- region, colour and vintage. Keep all existing identity validations; only
-- skip the otherwise fruitless climat lookup in that case.
do $migration$
declare d text; needle text:='if p_place_id is null and p_wine_id is not null and p_appellation_id is not null then';
begin
  select pg_get_functiondef('private.drinking_window_preview_draft_match_for_wine(uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,integer,uuid)'::regprocedure) into d;
  if position(needle in d)=0 then raise exception 'Reference matcher changed; refusing unsafe performance rewrite'; end if;
  d:=replace(d,needle,'if p_place_id is null and p_wine_id is not null and p_appellation_id is not null'
    ||' and exists(select 1 from private.drinking_window_version_rows('
    ||'p_version_id,p_region_id,p_wine_color,p_vintage_year)) then');
  needle:='v_wine_place_id := coalesce(p_place_id, p_appellation_id, p_region_id);';
  if position(needle in d)=0 then raise exception 'Reference candidate lookup changed; refusing unsafe performance rewrite'; end if;
  d:=replace(d,needle,'if not exists(select 1 from private.drinking_window_version_rows('
    ||'p_version_id,p_region_id,p_wine_color,p_vintage_year)) then'
    ||' status := ''no_match''; reason := ''no_applicable_draft_row''; return next; return; end if; '
    ||needle);
  execute d;
end;
$migration$;


-- Reuse one resolved wine context throughout the household overview. The
-- cached helpers are private and receive a context calculated in the same
-- statement; no cache survives a transaction or crosses a household boundary.
do $migration$
declare d text;
begin
  select pg_get_functiondef('private.drinking_window_active_match(uuid)'::regprocedure) into d;
  if position('private.drinking_window_active_match(p_wine_id uuid)' in d)=0
     or position('v_context := private.drinking_window_wine_context(p_wine_id);' in d)=0 then
    raise exception 'Active matcher changed; refusing unsafe performance rewrite';
  end if;
  d:=replace(d,'private.drinking_window_active_match(p_wine_id uuid)',
    'private.drinking_window_active_match_with_context(p_wine_id uuid, p_context jsonb)');
  d:=replace(d,'v_context := private.drinking_window_wine_context(p_wine_id);','v_context := p_context;');
  execute d;

  select pg_get_functiondef('private.drinking_window_producer_rule_identity(uuid)'::regprocedure) into d;
  if position('private.drinking_window_producer_rule_identity(p_wine_id uuid)' in d)=0
     or position('v_context jsonb := private.drinking_window_wine_context(p_wine_id);' in d)=0 then
    raise exception 'Producer identity changed; refusing unsafe performance rewrite';
  end if;
  d:=replace(d,'private.drinking_window_producer_rule_identity(p_wine_id uuid)',
    'private.drinking_window_producer_rule_identity_with_context(p_wine_id uuid, p_context jsonb)');
  d:=replace(d,'v_context jsonb := private.drinking_window_wine_context(p_wine_id);','v_context jsonb := p_context;');
  execute d;

  select pg_get_functiondef('private.drinking_window_producer_rules_for_wine(uuid)'::regprocedure) into d;
  if position('private.drinking_window_producer_rules_for_wine(p_wine_id uuid)' in d)=0
     or position('private.drinking_window_producer_rule_identity(p_wine_id)' in d)=0 then
    raise exception 'Producer rules changed; refusing unsafe performance rewrite';
  end if;
  d:=replace(d,'private.drinking_window_producer_rules_for_wine(p_wine_id uuid)',
    'private.drinking_window_producer_rules_with_context(p_wine_id uuid, p_context jsonb)');
  d:=replace(d,'private.drinking_window_producer_rule_identity(p_wine_id)',
    'private.drinking_window_producer_rule_identity_with_context(p_wine_id,p_context)');
  execute d;

  select pg_get_functiondef('private.common_library_editorial_window_for_wine(uuid)'::regprocedure) into d;
  if position('private.common_library_editorial_window_for_wine(p_wine_id uuid)' in d)=0
     or position('v_context:=private.drinking_window_wine_context(p_wine_id);' in d)=0 then
    raise exception 'Editorial matcher changed; refusing unsafe performance rewrite';
  end if;
  d:=replace(d,'private.common_library_editorial_window_for_wine(p_wine_id uuid)',
    'private.common_library_editorial_window_with_context(p_wine_id uuid, p_context jsonb)');
  d:=replace(d,'v_context:=private.drinking_window_wine_context(p_wine_id);','v_context:=p_context;');
  execute d;

  select pg_get_functiondef('public.get_household_maturity_overview_before_editorial_sharing(uuid)'::regprocedure) into d;
  if position('    v_rules jsonb;' in d)=0
     or position('v_match := private.drinking_window_active_match((v_row ->> ''wine_id'')::uuid);' in d)=0
     or position('v_rules := private.drinking_window_producer_rules_for_wine((v_row ->> ''wine_id'')::uuid);' in d)=0 then
    raise exception 'Household maturity reader changed; refusing unsafe performance rewrite';
  end if;
  d:=replace(d,'    v_rules jsonb;','    v_rules jsonb; v_context jsonb;');
  d:=replace(d,'v_match := private.drinking_window_active_match((v_row ->> ''wine_id'')::uuid);',
    'v_context := private.drinking_window_wine_context((v_row ->> ''wine_id'')::uuid);'
    ||' v_row := v_row || jsonb_build_object(''__reference_context'',v_context);'
    ||' v_match := private.drinking_window_active_match_with_context((v_row ->> ''wine_id'')::uuid,v_context);');
  d:=replace(d,'v_rules := private.drinking_window_producer_rules_for_wine((v_row ->> ''wine_id'')::uuid);',
    'v_rules := private.drinking_window_producer_rules_with_context((v_row ->> ''wine_id'')::uuid,v_context);');
  if position('v_result jsonb := ''[]''::jsonb;' in d)=0
     or position('v_result := v_result || jsonb_build_array(' in d)=0 then
    raise exception 'Household maturity accumulation changed; refusing unsafe performance rewrite';
  end if;
  d:=replace(d,'v_result jsonb := ''[]''::jsonb;','v_result jsonb[] := array[]::jsonb[];');
  d:=replace(d,'v_result := v_result || jsonb_build_array(','v_result := array_append(v_result,');
  d:=replace(d,'return v_result;','return coalesce(to_jsonb(v_result),''[]''::jsonb);');
  execute d;

  select pg_get_functiondef('public.get_household_maturity_overview(uuid)'::regprocedure) into d;
  if position('private.common_library_editorial_window_for_wine((v_row->>''wine_id'')::uuid)' in d)=0
     or position('v_result:=v_result || jsonb_build_array(v_row);' in d)=0 then
    raise exception 'Editorial overview changed; refusing unsafe performance rewrite';
  end if;
  d:=replace(d,'private.common_library_editorial_window_for_wine((v_row->>''wine_id'')::uuid)',
    'private.common_library_editorial_window_with_context((v_row->>''wine_id'')::uuid,v_row->''__reference_context'')');
  d:=replace(d,'v_result:=v_result || jsonb_build_array(v_row);',
    'v_result:=v_result || jsonb_build_array(v_row - ''__reference_context'');');
  if position('v_result jsonb:=''[]''::jsonb' in d)=0
     or position('v_result:=v_result || jsonb_build_array(' in d)=0 then
    raise exception 'Editorial accumulation changed; refusing unsafe performance rewrite';
  end if;
  d:=replace(d,'v_result jsonb:=''[]''::jsonb','v_result jsonb[]:=array[]::jsonb[]');
  d:=replace(d,'v_result:=v_result || jsonb_build_array(','v_result:=array_append(v_result,');
  d:=replace(d,'return v_result;','return coalesce(to_jsonb(v_result),''[]''::jsonb);');
  execute d;

  -- The ordinary RPC remains available. A private bounded variant lets the
  -- client retrieve a large cellar without exceeding a single request's limit.
  select pg_get_functiondef('public.get_household_maturity_overview_before_editorial_sharing(uuid)'::regprocedure) into d;
  if position('for v_row in select value from jsonb_array_elements(v_rows) loop' in d)=0 then
    raise exception 'Household maturity loop changed; refusing unsafe batching';
  end if;
  d:=replace(d,'public.get_household_maturity_overview_before_editorial_sharing(p_household_id uuid)',
    'private.household_maturity_before_editorial_batch(p_household_id uuid, p_wine_ids uuid[])');
  d:=replace(d,'for v_row in select value from jsonb_array_elements(v_rows) loop',
    'for v_row in select value from jsonb_array_elements(v_rows) where (value->>''wine_id'')::uuid=any(p_wine_ids) loop');
  execute d;

  select pg_get_functiondef('public.get_household_maturity_overview(uuid)'::regprocedure) into d;
  if position('public.get_household_maturity_overview_before_editorial_sharing(p_household_id)' in d)=0 then
    raise exception 'Editorial overview source changed; refusing unsafe batching';
  end if;
  d:=replace(d,'public.get_household_maturity_overview(p_household_id uuid)',
    'private.household_maturity_batch(p_household_id uuid, p_wine_ids uuid[])');
  d:=replace(d,'public.get_household_maturity_overview_before_editorial_sharing(p_household_id)',
    'private.household_maturity_before_editorial_batch(p_household_id,p_wine_ids)');
  execute d;
end;
$migration$;
revoke all on function private.drinking_window_active_match_with_context(uuid,jsonb),
  private.drinking_window_producer_rule_identity_with_context(uuid,jsonb),
  private.drinking_window_producer_rules_with_context(uuid,jsonb),
  private.common_library_editorial_window_with_context(uuid,jsonb),
  private.household_maturity_before_editorial_batch(uuid,uuid[]),
  private.household_maturity_batch(uuid,uuid[])
  from public,anon,authenticated,powersync_role,service_role;

create function public.get_household_maturity_overview_page(
  p_household_id uuid,p_after uuid default null,p_limit integer default 40
) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_ids uuid[]; v_next uuid;
begin
  perform private.require_household_member(p_household_id);
  if p_limit is null or p_limit not between 1 and 50 then
    raise exception using errcode='22023',message='Choose a page size between 1 and 50';
  end if;
  select coalesce(array_agg(id order by id),'{}'::uuid[]) into v_ids from (
    select id from public.wines where household_id=p_household_id
      and (p_after is null or id>p_after) order by id limit p_limit+1
  ) selected;
  if cardinality(v_ids)>p_limit then
    v_next:=v_ids[p_limit]; v_ids:=v_ids[1:p_limit];
  end if;
  return jsonb_build_object('items',private.household_maturity_batch(p_household_id,v_ids),
    'next_cursor',v_next);
end;
$$;
revoke all on function public.get_household_maturity_overview_page(uuid,uuid,integer)
  from public,anon,authenticated,powersync_role;
grant execute on function public.get_household_maturity_overview_page(uuid,uuid,integer) to authenticated,service_role;

commit;
