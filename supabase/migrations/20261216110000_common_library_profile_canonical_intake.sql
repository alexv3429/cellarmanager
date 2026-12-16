begin;

-- Provenance of identities contributed by an explicitly shared profile. This
-- links back to the existing exchange; it is not another identity catalogue.
create table private.common_library_profile_canonical_intake (
  exchange_id uuid not null references private.drinking_window_profile_exchanges(id),
  identity_kind text not null check (identity_kind in ('region','appellation','producer','product','release')),
  profile_key text not null,
  canonical_id uuid not null,
  created_at timestamptz not null default now(),
  primary key(exchange_id,identity_kind,profile_key)
);
revoke all on private.common_library_profile_canonical_intake from public,anon,authenticated,powersync_role,service_role;

-- Do not create a homonym, guess a parent, or turn a near match into a new
-- identity. An exact alias is usable only when it is unique and in scope.
create function private.common_library_intake_place(p_name text,p_kind text,p_country text,p_parent uuid)
returns uuid language plpgsql volatile security definer set search_path='' as $$
declare v_name text:=btrim(coalesce(p_name,'')); v_norm text; v_count integer; v_id uuid; v_near integer;
begin
  if p_kind not in ('region','appellation') or p_country is null or p_country !~ '^[A-Z]{2}$'
    or length(v_name) not between 3 and 150 or v_name ~ '[/;,|]' or
    (p_kind='appellation' and p_parent is null) then return null; end if;
  v_norm:=private.normalize_wine_reference_text(v_name);
  select count(*),min(p.id::text)::uuid into v_count,v_id from public.enrichment_places p
    where p.place_type=p_kind and p.country_code=p_country and
      (p.normalized_name=v_norm or exists(select 1 from public.enrichment_place_aliases a
        where a.place_id=p.id and a.normalized_value=v_norm));
  if v_count>1 then return null; end if;
  if v_count=1 then
    if p_kind='appellation' and not private.drinking_window_place_contains(p_parent,v_id) then return null; end if;
    return v_id;
  end if;
  select count(*) into v_near from public.enrichment_places p
    where p.place_type=p_kind and p.country_code=p_country
      and (private.common_library_identity_name_score(v_name,p.canonical_name,false)>=0.84
        or exists(select 1 from public.enrichment_place_aliases a where a.place_id=p.id
          and private.common_library_identity_name_score(v_name,a.alias_value,false)>=0.84));
  if v_near>0 then return null; end if;
  insert into public.enrichment_places(place_type,canonical_name,country_code,parent_id)
    values(p_kind,v_name,p_country,p_parent) returning id into v_id;
  return v_id;
end;
$$;
revoke all on function private.common_library_intake_place(text,text,text,uuid) from public,anon,authenticated,powersync_role,service_role;

create function private.common_library_intake_profile_identities(p_exchange uuid)
returns void language plpgsql volatile security definer set search_path='' as $$
declare p private.drinking_window_profile_exchanges%rowtype; d jsonb; c jsonb; a jsonb; item jsonb;
  v_name text; v_key text; v_status text; v_country text; v_region uuid; v_place uuid;
  v_producer uuid; v_product uuid; v_release uuid; v_count integer; v_id uuid; v_max real; v_second real;
  v_mapping jsonb; v_norm text;
begin
  select * into p from private.drinking_window_profile_exchanges where id=p_exchange;
  if not found then return; end if;
  d:=p.document;
  if p.profile_kind in ('region','appellation') then
    v_country:=d#>>'{place,country_code}';
    v_name:=case when p.profile_kind='region' then d#>>'{place,name}' else d#>>'{place,region}' end;
    v_mapping:=private.reviewed_common_library_place_mapping(p.id);
    if v_mapping->>'status'='conflict' then return; end if;
    if v_mapping->>'status' in ('confirmed','inherited') then
      v_region:=(v_mapping->>'region_id')::uuid; v_place:=(v_mapping->>'place_id')::uuid;
    else
      v_region:=private.common_library_intake_place(v_name,'region',v_country,null);
      if v_region is null then return; end if;
      v_place:=case when p.profile_kind='region' then v_region else
        private.common_library_intake_place(d#>>'{place,name}','appellation',v_country,v_region) end;
    end if;
    if v_place is null then return; end if;
    insert into private.common_library_profile_canonical_intake(exchange_id,identity_kind,profile_key,canonical_id)
      values(p.id,p.profile_kind,'place',v_place) on conflict do nothing;
    for a in select value from jsonb_array_elements(case when jsonb_typeof(d#>'{place,aliases}')='array'
      then d#>'{place,aliases}' else '[]'::jsonb end) loop
      if jsonb_typeof(a)<>'string' then continue; end if;
      v_name:=btrim(a#>>'{}'); v_norm:=private.normalize_wine_reference_text(v_name);
      if length(v_norm)<3 or exists(select 1 from public.enrichment_places q where q.id<>v_place and q.normalized_name=v_norm)
        or exists(select 1 from public.enrichment_place_aliases q where q.place_id<>v_place and q.normalized_value=v_norm) then continue; end if;
      insert into public.enrichment_place_aliases(place_id,alias_value) values(v_place,v_name) on conflict do nothing;
    end loop;
    return;
  end if;
  if p.profile_kind<>'producer' then return; end if;
  -- Existing review decisions, including explicitly withheld identities, win.
  v_mapping:=public.get_reviewed_profile_identity_mappings(p.id);
  if coalesce((v_mapping->>'identity_conflict')::boolean,false) then return; end if;
  v_name:=btrim(coalesce(d#>>'{producer,name}',''));
  if length(v_name) not between 3 and 150 or nullif(btrim(d#>>'{producer,country}'),'') is null
    or nullif(btrim(d#>>'{producer,region}'),'') is null then return; end if;
  v_country:=case lower(btrim(d#>>'{producer,country}')) when 'france' then 'FR'
    when 'italie' then 'IT' when 'italy' then 'IT' when 'espagne' then 'ES'
    when 'spain' then 'ES' else null end;
  v_producer:=nullif(v_mapping->>'producer_id','')::uuid;
  if v_producer is null then
    if exists(select 1 from private.common_library_profile_identity_decisions z where z.exchange_id=p.id)
      or exists(select 1 from private.drinking_window_profile_identity_batches z where z.exchange_id=p.id) then return; end if;
    with scores as (select q.id,greatest(private.common_library_identity_name_score(v_name,q.canonical_name,true),
      coalesce((select max(private.common_library_identity_name_score(v_name,x.alias_value,true))
        from public.wine_reference_aliases x where x.entity_id=q.id and x.entity_type='producer'),0),
      coalesce((select max(greatest(private.common_library_identity_name_score(a.value#>>'{}',q.canonical_name,true),
        coalesce((select max(private.common_library_identity_name_score(a.value#>>'{}',x.alias_value,true))
          from public.wine_reference_aliases x where x.entity_id=q.id and x.entity_type='producer'),0)))
        from jsonb_array_elements(case when jsonb_typeof(d#>'{producer,aliases}')='array'
          then d#>'{producer,aliases}' else '[]'::jsonb end) a where jsonb_typeof(a.value)='string'
          and length(private.normalize_wine_reference_text(a.value#>>'{}'))>=5),0)) score
      from public.wine_reference_producers q where not exists(select 1 from public.wine_reference_supersessions s where s.predecessor_entity_id=q.id))
    select count(*) filter(where score>=0.90),min(id::text) filter(where score>=0.90)::uuid,max(score),
      (array_agg(score order by score desc,id))[2]
      into v_count,v_producer,v_max,v_second from scores;
    if v_count<>1 or coalesce(v_max-v_second,1)<0.10 then v_producer:=null; end if;
    if v_producer is null and coalesce(v_max,0)>=0.78 then return; end if;
    if v_producer is null then
      v_producer:=gen_random_uuid();
      insert into public.wine_reference_entities(id,entity_type) values(v_producer,'producer');
      insert into public.wine_reference_producers(id,canonical_name) values(v_producer,v_name);
    end if;
  end if;
  insert into private.common_library_profile_canonical_intake(exchange_id,identity_kind,profile_key,canonical_id)
    values(p.id,'producer','producer',v_producer) on conflict do nothing;
  for a in select value from jsonb_array_elements(jsonb_build_array(d#>>'{producer,name}') || case when jsonb_typeof(d#>'{producer,aliases}')='array'
    then d#>'{producer,aliases}' else '[]'::jsonb end) loop
    if jsonb_typeof(a)<>'string' then continue; end if;
    v_name:=btrim(a#>>'{}'); v_norm:=private.normalize_wine_reference_text(v_name);
    if length(v_norm)<4 or exists(select 1 from public.wine_reference_producers q where q.id=v_producer
        and private.normalize_wine_reference_text(q.canonical_name)=v_norm)
      or exists(select 1 from public.wine_reference_producers q where q.id<>v_producer
        and private.normalize_wine_reference_text(q.canonical_name)=v_norm)
      or exists(select 1 from public.wine_reference_aliases q where q.entity_type='producer' and q.normalized_value=v_norm) then continue; end if;
    insert into public.wine_reference_aliases(entity_id,entity_type,alias_value,normalized_value,source_name)
      values(v_producer,'producer',v_name,v_norm,'profile:'||p.id::text) on conflict do nothing;
  end loop;
  for c in select value from jsonb_array_elements(case when jsonb_typeof(d->'cuvees')='array' then d->'cuvees' else '[]'::jsonb end) loop
    v_name:=btrim(coalesce(c->>'name','')); v_key:=c->>'id'; v_status:=coalesce(c->>'identity_status','');
    if length(v_name) not between 3 and 150 or nullif(v_key,'') is null or
      v_status !~ '(source_supported|producer_listed|documented_by_producer|documented_via_release|historical_supported|supported_by_named_importer)'
      or v_status ~ '(conflict|attribution|lineage|research_candidate|requires_|_review_required)' or
      private.canonical_enrichment_wine_color(c->>'color') is null or
      nullif(btrim(c->>'appellation'),'') is null or nullif(btrim(c->>'region'),'') is null
      or not exists(select 1 from jsonb_array_elements_text(case when jsonb_typeof(c->'source_ids')='array'
          then c->'source_ids' else '[]'::jsonb end) source_id
        join jsonb_array_elements(case when jsonb_typeof(d->'sources')='array' then d->'sources' else '[]'::jsonb end) source
          on source->>'id'=source_id)
      or coalesce(v_mapping->'conflicting_cuvees','[]'::jsonb) ? v_key then continue; end if;
    -- The country is explicit in the profile; do not infer it from a cellar.
    -- Missing or ambiguous place identities never justify a guessed parent.
    v_region:=null; v_place:=null;
    if v_country is not null then
      v_region:=private.common_library_intake_place(c->>'region','region',v_country,null);
      if v_region is not null then
        v_place:=private.common_library_intake_place(c->>'appellation','appellation',v_country,v_region);
      end if;
    end if;
    v_product:=nullif(v_mapping#>>array['cuvees',v_key],'')::uuid;
    if v_product is null and (v_mapping ? 'cuvees' or exists(select 1 from private.common_library_profile_identity_decisions z where z.exchange_id=p.id)) then continue; end if;
    if v_product is null then
      select count(*) filter(where score>=0.90),min(id::text) filter(where score>=0.90)::uuid,max(score),
        (array_agg(score order by score desc,id))[2]
        into v_count,v_product,v_max,v_second from (
        select q.id,greatest(private.common_library_identity_name_score(v_name,q.canonical_name,false),
          coalesce((select max(private.common_library_identity_name_score(v_name,x.alias_value,false))
            from public.wine_reference_aliases x where x.entity_id=q.id and x.entity_type='product'),0),
          coalesce((select max(greatest(private.common_library_identity_name_score(a.value#>>'{}',q.canonical_name,false),
            coalesce((select max(private.common_library_identity_name_score(a.value#>>'{}',x.alias_value,false))
              from public.wine_reference_aliases x where x.entity_id=q.id and x.entity_type='product'),0)))
            from jsonb_array_elements(case when jsonb_typeof(c->'aliases')='array' then c->'aliases' else '[]'::jsonb end) a
            where jsonb_typeof(a.value)='string' and length(private.normalize_wine_reference_text(a.value#>>'{}'))>=5
              and not exists(select 1 from jsonb_array_elements(case
              when jsonb_typeof(c->'name_history')='array' then c->'name_history' else '[]'::jsonb end) h
              where private.normalize_wine_reference_text(h->>'name')=private.normalize_wine_reference_text(a.value#>>'{}'))),0)) score
        from public.wine_reference_products q where q.producer_id=v_producer
          and not exists(select 1 from public.wine_reference_supersessions s where s.predecessor_entity_id=q.id)) scores;
      if v_count<>1 or coalesce(v_max-v_second,1)<0.10 then v_product:=null; end if;
      if v_product is null and coalesce(v_max,0)>=0.80 then continue; end if;
      if v_product is not null and (
        (v_place is not null and exists(select 1 from public.drinking_window_reference_rows r
          where r.product_id=v_product and r.appellation_id is not null and not exists(
            select 1 from public.drinking_window_reference_rows same where same.product_id=v_product and same.appellation_id=v_place)))
        or (exists(select 1 from public.drinking_window_reference_rows r where r.product_id=v_product and r.wine_color is not null)
          and not exists(select 1 from public.drinking_window_reference_rows r where r.product_id=v_product
            and r.wine_color=private.canonical_enrichment_wine_color(c->>'color')))) then continue; end if;
      if v_product is null then
        v_product:=gen_random_uuid();
        insert into public.wine_reference_entities(id,entity_type) values(v_product,'product');
        insert into public.wine_reference_products(id,producer_id,canonical_name) values(v_product,v_producer,v_name);
      end if;
    end if;
    insert into private.common_library_profile_canonical_intake(exchange_id,identity_kind,profile_key,canonical_id)
      values(p.id,'product',v_key,v_product) on conflict do nothing;
    for a in select value from jsonb_array_elements(jsonb_build_array(c->>'name') || case when jsonb_typeof(c->'aliases')='array' then c->'aliases' else '[]'::jsonb end) loop
      if jsonb_typeof(a)<>'string' then continue; end if;
      v_name:=btrim(a#>>'{}'); v_norm:=private.normalize_wine_reference_text(v_name);
      -- Dated historical names are not unconditional aliases.
      if length(v_norm)<4 or exists(select 1 from public.wine_reference_products q where q.id=v_product
          and private.normalize_wine_reference_text(q.canonical_name)=v_norm)
        or exists(select 1 from jsonb_array_elements(case when jsonb_typeof(c->'name_history')='array' then c->'name_history' else '[]'::jsonb end) h
          where private.normalize_wine_reference_text(h->>'name')=v_norm)
        or exists(select 1 from public.wine_reference_products q where q.producer_id=v_producer and q.id<>v_product
          and private.normalize_wine_reference_text(q.canonical_name)=v_norm)
        or exists(select 1 from public.wine_reference_aliases q join public.wine_reference_products x on x.id=q.entity_id
          where q.entity_type='product' and x.producer_id=v_producer and q.normalized_value=v_norm) then continue; end if;
      insert into public.wine_reference_aliases(entity_id,entity_type,alias_value,normalized_value,source_name)
        values(v_product,'product',v_name,v_norm,'profile:'||p.id::text) on conflict do nothing;
    end loop;
    for item in select value from jsonb_array_elements(case when jsonb_typeof(d->'exact_release_calibrations')='array'
      then d->'exact_release_calibrations' else '[]'::jsonb end) loop
      if item->>'cuvee_id'<>v_key or item#>>'{release_existence,status}'<>'confirmed_by_named_vintage_source'
        or coalesce(item->>'vintage','') !~ '^(18|19|20|21)[0-9]{2}$'
        or not exists(select 1 from jsonb_array_elements_text(case when jsonb_typeof(item#>'{release_existence,source_ids}')='array'
            then item#>'{release_existence,source_ids}' else '[]'::jsonb end) source_id
          join jsonb_array_elements(case when jsonb_typeof(d->'sources')='array' then d->'sources' else '[]'::jsonb end) source
            on source->>'id'=source_id) then continue; end if;
      select count(*),min(q.id::text)::uuid into v_count,v_release from public.wine_reference_releases q
        where q.product_id=v_product and q.vintage_year=(item->>'vintage')::integer;
      if v_count>1 then continue; end if;
      if v_count=0 then
        v_release:=gen_random_uuid();
        insert into public.wine_reference_entities(id,entity_type) values(v_release,'release');
        insert into public.wine_reference_releases(id,product_id,vintage_year) values(v_release,v_product,(item->>'vintage')::integer);
      end if;
      insert into private.common_library_profile_canonical_intake(exchange_id,identity_kind,profile_key,canonical_id)
        values(p.id,'release',v_key||':'||(item->>'vintage'),v_release) on conflict do nothing;
    end loop;
  end loop;
end;
$$;
revoke all on function private.common_library_intake_profile_identities(uuid) from public,anon,authenticated,powersync_role,service_role;

-- Reuse the canonical associations just established by intake instead of
-- recomputing every fuzzy match for every fact in the same profile. Reviewed
-- mappings, conflicts and supersessions still take precedence.
alter function private.common_library_effective_profile_mappings(uuid)
  rename to common_library_effective_profile_mappings_pre_intake;
create function private.common_library_effective_profile_mappings(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_result jsonb; v_producer uuid; v_cuvees jsonb; v_keys jsonb;
begin
  if exists(select 1 from private.common_library_profile_identity_decisions where exchange_id=p_id)
    or exists(select 1 from private.drinking_window_profile_identity_batches where exchange_id=p_id) then
    return private.common_library_effective_profile_mappings_pre_intake(p_id);
  end if;
  select i.canonical_id into v_producer from private.common_library_profile_canonical_intake i
    join public.wine_reference_producers p on p.id=i.canonical_id
    where i.exchange_id=p_id and i.identity_kind='producer' and i.profile_key='producer'
      and not exists(select 1 from public.wine_reference_supersessions s where s.predecessor_entity_id=p.id);
  if v_producer is null then return private.common_library_effective_profile_mappings_pre_intake(p_id); end if;
  v_result:=public.get_reviewed_profile_identity_mappings(p_id);
  if v_result ? 'producer_id' or v_result ? 'cuvees' or coalesce((v_result->>'identity_conflict')::boolean,false)
    or coalesce(v_result->'conflicting_cuvees','[]'::jsonb)<>'[]'::jsonb then
    return private.common_library_effective_profile_mappings_pre_intake(p_id);
  end if;
  select coalesce(jsonb_object_agg(i.profile_key,i.canonical_id),'{}'::jsonb),
    coalesce(jsonb_agg(i.profile_key),'[]'::jsonb) into v_cuvees,v_keys
  from private.common_library_profile_canonical_intake i join public.wine_reference_products p
    on p.id=i.canonical_id and p.producer_id=v_producer
  where i.exchange_id=p_id and i.identity_kind='product'
    and not exists(select 1 from public.wine_reference_supersessions s where s.predecessor_entity_id=p.id);
  return v_result||jsonb_strip_nulls(jsonb_build_object('producer_id',v_producer,
    'cuvees',nullif(v_cuvees,'{}'::jsonb),'automatic_producer',true,'automatic_cuvees',v_keys));
end;
$$;
revoke all on function private.common_library_effective_profile_mappings(uuid),
  private.common_library_effective_profile_mappings_pre_intake(uuid)
  from public,anon,authenticated,powersync_role,service_role;

-- Owned-profile preparation is the existing authorization boundary for both
-- archived and future contributions. Serialize identity creation so two
-- simultaneous shares cannot create the same canonical entity.
alter function public.share_owned_editorial_profiles(uuid[],boolean) set schema private;
alter function private.share_owned_editorial_profiles(uuid[],boolean) rename to share_owned_editorial_profiles_before_canonical_intake;
revoke all on function private.share_owned_editorial_profiles_before_canonical_intake(uuid[],boolean) from public,anon,authenticated,powersync_role,service_role;
create function public.share_owned_editorial_profiles(p_exchanges uuid[],p_confirmed boolean)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_exchange uuid; v_result jsonb;
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  if p_confirmed is distinct from true or p_exchanges is null or cardinality(p_exchanges) not between 1 and 500
    or array_position(p_exchanges,null) is not null or exists(select 1 from unnest(p_exchanges) x where not exists(
      select 1 from private.drinking_window_profile_exchanges e where e.id=x)) then
    raise exception using errcode='22023',message='Confirm ownership of selected editorial profiles';
  end if;
  perform pg_advisory_xact_lock(927412,3);
  -- Keep the established version-before-facts lock order.
  if exists(select 1 from private.drinking_window_profile_exchanges p where p.id=any(p_exchanges)
    and ((p.profile_kind='producer' and jsonb_typeof(p.document->'exact_release_calibrations')='array'
          and jsonb_array_length(p.document->'exact_release_calibrations')>0)
      or (p.profile_kind in ('region','appellation') and jsonb_typeof(p.document->'ageing_groups')='array'
          and jsonb_array_length(p.document->'ageing_groups')>0))) then
    perform private.common_library_editorial_workspace_id();
  end if;
  -- Region profiles precede appellations, which precede producer profiles.
  for v_exchange in select e.id from private.drinking_window_profile_exchanges e where e.id=any(p_exchanges)
    order by case e.profile_kind when 'region' then 0 when 'appellation' then 1 else 2 end,e.id loop
    perform private.common_library_intake_profile_identities(v_exchange);
    perform public.prepare_knowledge_library_profile_facts(v_exchange);
  end loop;
  return private.share_owned_editorial_profiles_before_canonical_intake(p_exchanges,p_confirmed);
end;
$$;
revoke all on function public.share_owned_editorial_profiles(uuid[],boolean) from public,anon,authenticated,powersync_role;
grant execute on function public.share_owned_editorial_profiles(uuid[],boolean) to authenticated;

-- Producer-style preparation must use the same automatic identity resolution
-- as cuvée facts, without claiming a curator identity review occurred.
do $$
declare v_definition text;
begin
  select pg_get_functiondef('public.preview_common_library_producer_style(uuid,text)'::regprocedure) into v_definition;
  if position('public.get_reviewed_profile_identity_mappings(' in v_definition)=0 then
    raise exception 'Producer style mapping hook missing';
  end if;
  execute replace(v_definition,'public.get_reviewed_profile_identity_mappings(',
    'private.common_library_effective_profile_mappings(');
end;
$$;
commit;
