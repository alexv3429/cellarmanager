begin;

-- Composite labels may resolve only to an existing, unique region in the stated country.
create function private.common_library_composite_region(p_name text,p_country text)
returns uuid language sql stable set search_path='' as $$
  select case when count(*)=1 then min(p.id::text)::uuid end
  from public.enrichment_places p
  where p.place_type='region' and p.country_code=p_country
    and length(btrim(split_part(translate(p_name,'–','—'),'—',1))) between 3 and 150
    and (p.normalized_name=private.normalize_wine_reference_text(btrim(split_part(translate(p_name,'–','—'),'—',1)))
      or exists(select 1 from public.enrichment_place_aliases a where a.place_id=p.id
        and a.normalized_value=private.normalize_wine_reference_text(btrim(split_part(translate(p_name,'–','—'),'—',1)))));
$$;
revoke all on function private.common_library_composite_region(text,text)
  from public,anon,authenticated,powersync_role,service_role;

-- A research candidate is not a curator approval, but neither is it a
-- contradiction. Existing source, colour, geography, ambiguity and
-- supersession checks still apply; release identities still need separate
-- evidence for the particular vintage. Preserve the archived status.
do $migration$
declare d text; needle text;
begin
  select pg_get_functiondef('private.common_library_intake_profile_identities(uuid)'::regprocedure) into d;
  needle := $old$v_status !~ '(source_supported|producer_listed|documented_by_producer|documented_via_release|historical_supported|supported_by_named_importer)'
      or v_status ~ '(conflict|attribution|lineage|research_candidate|requires_|_review_required)'$old$;
  if position(needle in d)=0 then raise exception 'Unexpected canonical candidate eligibility'; end if;
  d := replace(d,needle,$new$(v_status not in ('research_candidate_not_reviewed','candidate_documented') and (
        v_status !~ '(source_supported|producer_listed|documented_by_producer|documented_via_release|historical_supported|supported_by_named_importer)'
        or v_status ~ '(research_candidate|candidate_documented)'))
      or v_status ~ '(conflict|attribution|lineage|requires_|_review_required)'$new$);
  needle := $old$on source->>'id'=source_id)
      or coalesce(v_mapping->'conflicting_cuvees','[]'::jsonb) ? v_key then continue; end if;$old$;
  if position(needle in d)=0 then raise exception 'Unexpected candidate source check'; end if;
  d := replace(d,needle,$new$on source->>'id'=source_id)
      or (v_status in ('research_candidate_not_reviewed','candidate_documented') and exists (
        select 1 from jsonb_array_elements_text(case when jsonb_typeof(c->'source_ids')='array'
          then c->'source_ids' else '[]'::jsonb end) source_id
        where (select count(*) from jsonb_array_elements(case when jsonb_typeof(d->'sources')='array'
            then d->'sources' else '[]'::jsonb end) source
          where source->>'id'=source_id and length(btrim(coalesce(source->>'title','')))>=2
            and source->>'url' ~ '^https://[^[:space:]]+$')<>1))
      or coalesce(v_mapping->'conflicting_cuvees','[]'::jsonb) ? v_key then continue; end if;$new$);

  -- A partial inherited/release mapping is not a decision to withhold every
  -- other cuvée. An explicit decision on this profile continues to take
  -- precedence, including deliberately omitted identities.
  needle := $old$if v_product is null and (v_mapping ? 'cuvees' or exists(select 1 from private.common_library_profile_identity_decisions z where z.exchange_id=p.id)) then continue; end if;$old$;
  if position(needle in d)=0 then raise exception 'Unexpected partial identity guard'; end if;
  d := replace(d,needle,$new$if v_product is null and exists(select 1 from private.common_library_profile_identity_decisions z where z.exchange_id=p.id) then continue; end if;$new$);

  -- A hierarchical description such as “Region — subregion” must not become
  -- a new top-level region. The explicitly named first component may identify
  -- an existing region; if it does not, leave the geographic link unresolved.
  needle := $old$v_region:=private.common_library_intake_place(c->>'region','region',v_country,null);$old$;
  if position(needle in d)=0 then raise exception 'Unexpected producer geography intake'; end if;
  d := replace(d,needle,$new$if (c->>'region') ~ '[—–]' then
        v_region:=private.common_library_composite_region(c->>'region',v_country);
      else
        v_region:=private.common_library_intake_place(c->>'region','region',v_country,null);
      end if;$new$);
  execute d;
end;
$migration$;

-- Combine canonical intake with compatible reviewed/release mappings, rather
-- than discarding either. Explicit profile decisions and batches keep their
-- original all-or-nothing precedence; conflicts are never automatically used.
create or replace function private.common_library_effective_profile_mappings(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_result jsonb; v_producer uuid; v_cuvees jsonb; v_keys jsonb;
begin
  if exists(select 1 from private.common_library_profile_identity_decisions where exchange_id=p_id)
    or exists(select 1 from private.drinking_window_profile_identity_batches where exchange_id=p_id) then
    return private.common_library_effective_profile_mappings_pre_intake(p_id);
  end if;
  v_result:=public.get_reviewed_profile_identity_mappings(p_id);
  if coalesce((v_result->>'identity_conflict')::boolean,false) then return v_result; end if;
  select i.canonical_id into v_producer from private.common_library_profile_canonical_intake i
    join public.wine_reference_producers p on p.id=i.canonical_id
    where i.exchange_id=p_id and i.identity_kind='producer' and i.profile_key='producer'
      and not exists(select 1 from public.wine_reference_supersessions s where s.predecessor_entity_id=p.id);
  if v_producer is null then return private.common_library_effective_profile_mappings_pre_intake(p_id); end if;
  if v_result ? 'producer_id' and v_result->>'producer_id'<>v_producer::text then
    return (v_result-'producer_id'-'cuvees')||jsonb_build_object('identity_conflict',true);
  end if;
  select coalesce(jsonb_object_agg(i.profile_key,i.canonical_id),'{}'::jsonb),
    coalesce(jsonb_agg(i.profile_key),'[]'::jsonb) into v_cuvees,v_keys
  from private.common_library_profile_canonical_intake i join public.wine_reference_products p
    on p.id=i.canonical_id and p.producer_id=v_producer
  where i.exchange_id=p_id and i.identity_kind='product'
    and not (coalesce(v_result->'conflicting_cuvees','[]'::jsonb) ? i.profile_key)
    and not (coalesce(v_result->'cuvees','{}'::jsonb) ? i.profile_key)
    and not exists(select 1 from public.wine_reference_supersessions s where s.predecessor_entity_id=p.id);
  v_cuvees:=v_cuvees||coalesce(v_result->'cuvees','{}'::jsonb);
  return v_result||jsonb_strip_nulls(jsonb_build_object('producer_id',v_producer,
    'cuvees',nullif(v_cuvees,'{}'::jsonb),'automatic_producer',not (v_result ? 'producer_id'),
    'automatic_cuvees',v_keys));
end;
$$;

-- Resolve geography once per profile window batch, not once for every fact.
create function private.common_library_profile_window_places(p_id uuid,p_mapping jsonb)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_document jsonb; v_country text; v_cuvee jsonb; v_region_text text; v_appellation_text text;
  v_regions jsonb:='{}'::jsonb; v_appellations jsonb:='{}'::jsonb;
  v_region uuid; v_place uuid; v_count integer; v_ambiguous_appellations text[]:='{}'::text[];
begin
  select document into v_document from private.drinking_window_profile_exchanges where id=p_id;
  v_country:=case lower(btrim(v_document#>>'{producer,country}')) when 'france' then 'FR'
    when 'italie' then 'IT' when 'italy' then 'IT' when 'espagne' then 'ES' when 'spain' then 'ES' end;
  -- Only exact canonical place names or unique aliases in the stated country
  -- are used. A composite region can name its existing parent, but a
  -- classification or a similar appellation is never silently discarded.
  if v_country is not null then
    for v_cuvee in select value from jsonb_array_elements(case when jsonb_typeof(v_document->'cuvees')='array'
      then v_document->'cuvees' else '[]'::jsonb end) loop
      v_region_text:=nullif(btrim(v_cuvee->>'region'),'');
      v_appellation_text:=nullif(btrim(v_cuvee->>'appellation'),'');
      if v_region_text is null then continue; end if;
      select count(*),min(p.id::text)::uuid into v_count,v_region from public.enrichment_places p
        where p.place_type in ('region','subregion') and p.country_code=v_country
          and (p.normalized_name=private.normalize_wine_reference_text(v_region_text)
            or exists(select 1 from public.enrichment_place_aliases a where a.place_id=p.id
              and a.normalized_value=private.normalize_wine_reference_text(v_region_text)));
      if v_count=0 and v_region_text ~ '[—–]' then
        select count(*),min(p.id::text)::uuid into v_count,v_region from public.enrichment_places p
          where p.place_type='region' and p.country_code=v_country
            and p.normalized_name=private.normalize_wine_reference_text(btrim(split_part(translate(v_region_text,'–','—'),'—',1)));
      end if;
      if v_count<>1 then continue; end if;
      v_regions:=v_regions||jsonb_build_object(v_region_text,v_region);
      if v_appellation_text is null or v_appellation_text=any(v_ambiguous_appellations) then continue; end if;
      select count(*),min(p.id::text)::uuid into v_count,v_place from public.enrichment_places p
        where p.place_type='appellation' and p.country_code=v_country
          and private.drinking_window_place_contains(v_region,p.id)
          and (p.normalized_name=private.normalize_wine_reference_text(v_appellation_text)
            or exists(select 1 from public.enrichment_place_aliases a where a.place_id=p.id
              and a.normalized_value=private.normalize_wine_reference_text(v_appellation_text)));
      if v_count=1 and (not (v_appellations ? v_appellation_text)
          or v_appellations->>v_appellation_text=v_place::text) then
        v_appellations:=v_appellations||jsonb_build_object(v_appellation_text,v_place);
      else
        v_appellations:=v_appellations-v_appellation_text;
        v_ambiguous_appellations:=array_append(v_ambiguous_appellations,v_appellation_text);
      end if;
    end loop;
  end if;
  return p_mapping||jsonb_build_object(
    'regions',v_regions||coalesce(p_mapping->'regions','{}'::jsonb),
    'appellations',v_appellations||coalesce(p_mapping->'appellations','{}'::jsonb));
end;
$$;
revoke all on function private.common_library_profile_window_places(uuid,jsonb)
  from public,anon,authenticated,powersync_role,service_role;

-- Show the status of the archived claims separately from the canonical graph.
-- Only existing curator access may inspect these private contributions.
create function public.get_common_library_producer_contribution_status(p_exchange uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare d jsonb; c jsonb; w jsonb; item jsonb; mapping jsonb; preview jsonb; workspace uuid;
  product uuid; key text; is_shared boolean; why text; cuvees jsonb:='[]'::jsonb; windows jsonb:='[]'::jsonb;
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  select document into d from private.drinking_window_profile_exchanges where id=p_exchange and profile_kind='producer';
  if d is null then raise exception using errcode='22023',message='Choose an archived producer profile'; end if;
  mapping:=private.common_library_effective_profile_mappings(p_exchange);
  select version_id into workspace from private.common_library_editorial_workspace where singleton;
  if workspace is not null then
    begin
      preview:=public.preview_drinking_window_profile_exchange(p_exchange,workspace,
        private.common_library_profile_window_places(p_exchange,mapping));
    exception when data_exception or integrity_constraint_violation or serialization_failure then
      preview:=null;
    end;
  end if;
  for c in select value from jsonb_array_elements(case when jsonb_typeof(d->'cuvees')='array'
    then d->'cuvees' else '[]'::jsonb end) loop
    product:=case when coalesce((mapping->>'identity_conflict')::boolean,false)
      or coalesce(mapping->'conflicting_cuvees','[]'::jsonb) ? (c->>'id') then null
      else nullif(mapping#>>array['cuvees',c->>'id'],'')::uuid end;
    if product is not null and exists(select 1 from public.wine_reference_supersessions s
      where s.predecessor_entity_id=product) then product:=null; end if;
    why:=case when product is null then 'Identity unresolved, conflicting or insufficiently documented' else null end;
    cuvees:=cuvees||jsonb_build_array(jsonb_build_object('id',c->>'id','status',
      case when product is null then 'not_integrated' else 'integrated' end,'reason',why,'canonical_id',product));
  end loop;
  for w in select value from jsonb_array_elements(case when jsonb_typeof(d->'exact_release_calibrations')='array'
    then d->'exact_release_calibrations' else '[]'::jsonb end) loop
    key:=coalesce(w->>'cuvee_id','?')||' · '||coalesce(w->>'vintage','?')||' · '||coalesce(w->>'format_ml','?')||' ml';
    select exists(select 1 from private.drinking_window_profile_exchange_links l
      join private.common_library_editorial_window_shares s on s.reference_row_id=l.reference_row_id and s.exchange_id=l.exchange_id
      where l.exchange_id=p_exchange and l.source_key=key
        and s.content_sha256=private.common_library_editorial_window_fingerprint(l.reference_row_id)) into is_shared;
    select value into item from jsonb_array_elements(coalesce(preview->'rows','[]'::jsonb)) where value->>'key'=key limit 1;
    why:=case when is_shared then null
      when item->>'reason' is not null then item->>'reason'
      when w#>>'{release_existence,status}' is distinct from 'confirmed_by_named_vintage_source'
        then 'Vintage existence is not documented by a named vintage source'
      when w#>>'{proposal,date_origin}' is distinct from 'curator_model_estimate_not_source_fact'
        then 'Date proposal is not an eligible editorial estimate'
      else 'Not integrated: identity, source or release requires verification' end;
    windows:=windows||jsonb_build_array(jsonb_build_object('key',key,'status',case when is_shared then 'shared_estimate' else 'not_integrated' end,'reason',why));
  end loop;
  return jsonb_build_object('cuvees',cuvees,'windows',windows);
end;
$$;
revoke all on function public.get_common_library_producer_contribution_status(uuid) from public,anon,authenticated,powersync_role,service_role;
grant execute on function public.get_common_library_producer_contribution_status(uuid) to authenticated;

-- Keep the source contribution linked to existing typed narrative revisions.
-- This is provenance for the existing fact model, not another wine catalogue.
create table private.common_library_cuvee_guidance_imports (
  exchange_id uuid not null references private.drinking_window_profile_exchanges(id),
  item_index integer not null check(item_index>=0),
  category text not null check(category in ('service','pairing')),
  revision_id uuid not null references public.common_library_fact_revisions(id),
  imported_by uuid not null references auth.users(id),
  imported_at timestamptz not null default now(),
  primary key(exchange_id,item_index,category)
);
create index common_library_cuvee_guidance_imports_revision_idx on private.common_library_cuvee_guidance_imports(revision_id);
create trigger common_library_cuvee_guidance_imports_immutable before update or delete
  on private.common_library_cuvee_guidance_imports for each row execute function private.reject_drinking_window_shadow_update();
revoke all on private.common_library_cuvee_guidance_imports from public,anon,authenticated,powersync_role,service_role;

create function private.common_library_prepare_cuvee_guidance(p_exchange uuid)
returns void language plpgsql volatile security definer set search_path='' as $$
declare d jsonb; mapping jsonb; item jsonb; cuvee jsonb; service jsonb;
  product uuid; producer uuid; color text; v_language text; scope text; v_category text;
  idx integer; service_text text; pairing_text text; text_value text; revision uuid; existing_count integer;
  result jsonb; low_temp numeric; high_temp numeric; low_air numeric; high_air numeric;
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  select document into d from private.drinking_window_profile_exchanges where id=p_exchange and profile_kind='producer';
  if d is null or jsonb_typeof(d->'pairing_profiles') is distinct from 'array'
    or jsonb_typeof(d->'cuvees') is distinct from 'array'
    or jsonb_typeof(d->'sources') is distinct from 'array' then return; end if;
  mapping:=private.common_library_effective_profile_mappings(p_exchange);
  if coalesce((mapping->>'identity_conflict')::boolean,false) then return; end if;
  producer:=nullif(mapping->>'producer_id','')::uuid;
  v_language:=d->>'language';
  if producer is null or v_language is null or v_language not in ('fr','en') then return; end if;
  for item,idx in select value,(ordinality-1)::integer from jsonb_array_elements(d->'pairing_profiles') with ordinality loop
    begin
    scope:=item->>'scope';
    if scope is null or scope not in ('cuvee_general_not_exact_release','style_de_cuvee','cuvee_typical_style_not_vintage_specific',
      'style_de_cuvee_non_millesime','general_cuvee_not_release','style général; accords éditoriaux',
      'style de cuvée','cuvee_style_not_vintage_specific')
      or item->>'hypothesis_basis' is distinct from 'structural_inference_not_directly_tasted'
      or coalesce(item->>'confidence','') not in ('low','medium','high') then continue; end if;
    product:=nullif(mapping#>>array['cuvees',item->>'cuvee_id'],'')::uuid;
    if product is null or not exists(select 1 from public.wine_reference_products p where p.id=product and p.producer_id=producer)
      or (select count(*) from jsonb_array_elements(d->'cuvees') c where c->>'id'=item->>'cuvee_id')<>1 then continue; end if;
    select value into cuvee from jsonb_array_elements(d->'cuvees') where value->>'id'=item->>'cuvee_id';
    color:=private.canonical_enrichment_wine_color(cuvee->>'color');
    if color is null or jsonb_typeof(item->'source_ids') is distinct from 'array'
      or jsonb_array_length(item->'source_ids') not between 1 and 100 then continue; end if;
    if exists(select 1 from jsonb_array_elements(item->'source_ids') ref where jsonb_typeof(ref)<>'string'
      or (select count(*) from jsonb_array_elements(d->'sources') s
        where s->>'id'=ref#>>'{}' and length(btrim(coalesce(s->>'title','')))>=2
          and s->>'url' ~ '^https://[^[:space:]]+$')<>1) then continue; end if;
    service:=item->'service'; service_text:=null; pairing_text:=null;
    if jsonb_typeof(service)='object' and jsonb_typeof(service->'temperature_c')='array'
      and jsonb_array_length(service->'temperature_c')=2
      and jsonb_typeof(service->'temperature_c'->0)='number' and jsonb_typeof(service->'temperature_c'->1)='number' then
      low_temp:=(service->'temperature_c'->>0)::numeric; high_temp:=(service->'temperature_c'->>1)::numeric;
      if low_temp between 0 and 30 and high_temp between low_temp and 30 then
        service_text:=case v_language when 'fr' then 'Température de service indicative : ' else 'Indicative serving temperature: ' end
          ||low_temp::text||'–'||high_temp::text||' °C.';
      end if;
    end if;
    if service_text is not null and jsonb_typeof(service->'young_aeration_minutes')='array'
      and jsonb_array_length(service->'young_aeration_minutes')=2
      and jsonb_typeof(service->'young_aeration_minutes'->0)='number' and jsonb_typeof(service->'young_aeration_minutes'->1)='number' then
      low_air:=(service->'young_aeration_minutes'->>0)::numeric; high_air:=(service->'young_aeration_minutes'->>1)::numeric;
      if low_air between 0 and 1440 and high_air between low_air and 1440 then
        service_text:=service_text||case v_language when 'fr' then ' Aération indicative pour un vin jeune : '
          else ' Indicative aeration for a young wine: ' end||low_air::text||'–'||high_air::text||' min.';
      end if;
    end if;
    if jsonb_typeof(item->'pairings')='array' and jsonb_array_length(item->'pairings') between 1 and 30
      and not exists(select 1 from jsonb_array_elements(item->'pairings') x where
        jsonb_typeof(x->'source_ids') is distinct from 'array' or jsonb_array_length(x->'source_ids')=0
        or exists(select 1 from jsonb_array_elements_text(x->'source_ids') s where not (item->'source_ids' ? s))) then
      select string_agg(replace(btrim(x.value->>'dish_key'),'_',' ')||case when nullif(btrim(x.value->>'rationale'),'') is null
          then '' else ' : '||btrim(x.value->>'rationale') end,' ; ' order by ordinality)
        into pairing_text from jsonb_array_elements(item->'pairings') with ordinality x(value,ordinality)
        where length(btrim(coalesce(x.value->>'dish_key',''))) between 2 and 100
          and length(coalesce(x.value->>'rationale',''))<=500;
    end if;
    foreach v_category in array array['service','pairing'] loop
      text_value:=case v_category when 'service' then service_text else pairing_text end;
      if text_value is null or length(text_value) not between 2 and 2000
        or exists(select 1 from private.common_library_cuvee_guidance_imports l
          where l.exchange_id=p_exchange and l.item_index=idx and l.category=v_category) then continue; end if;
      select count(*),min(r.id::text)::uuid into existing_count,revision
        from public.common_library_fact_revisions r join public.common_library_narrative_facts n on n.revision_id=r.id
        where r.subject_kind='product' and r.wine_entity_id=product and r.fact_family='narrative'
          and r.assertion_origin='editorial_estimate' and r.review_status<>'rejected'
          and r.first_vintage_year is null and r.last_vintage_year is null and r.wine_color=color and n.language=v_language
          and case v_category when 'service' then n.service_text=text_value else n.pairing_text=text_value end;
      if existing_count>1 then continue; end if;
      if existing_count=0 then
        result:=public.create_common_library_narrative_draft(gen_random_uuid(),'product',product,'editorial_estimate',
          v_category,text_value,v_language,null,null,color);
        revision:=(result->>'revision_id')::uuid;
      end if;
      insert into private.common_library_cuvee_guidance_imports(exchange_id,item_index,category,revision_id,imported_by)
        values(p_exchange,idx,v_category,revision,auth.uid()) on conflict do nothing;
    end loop;
    exception when data_exception or integrity_constraint_violation or serialization_failure then
      continue;
    end;
  end loop;
end;
$$;
revoke all on function private.common_library_prepare_cuvee_guidance(uuid)
  from public,anon,authenticated,powersync_role,service_role;

-- Preserve the actual source pointers for curator inspection, without
-- claiming that those pointers have been reviewed or may be redistributed.
do $migration$
declare d text; needle text:=$old$ ), leads as ($old$;
begin
  select pg_get_functiondef('public.get_common_library_fact_source_leads(uuid)'::regprocedure) into d;
  if position(needle in d)=0 then raise exception 'Unexpected source lead reader'; end if;
  d:=replace(d,needle,$new$
   union all
   select e.document,e.document->'pairing_profiles'->l.item_index->'source_ids'
   from private.common_library_cuvee_guidance_imports l join private.drinking_window_profile_exchanges e on e.id=l.exchange_id
   where l.revision_id=p_revision_id
 ), leads as ($new$);
  execute d;
end;
$migration$;

do $migration$
declare d text; needle text;
begin
  select pg_get_functiondef('private.share_owned_editorial_profiles_before_canonical_intake(uuid[],boolean)'::regprocedure) into d;
  needle:='public.preview_drinking_window_profile_exchange(v_profile.id,v_workspace,v_mapping)';
  if position(needle in d)=0 then raise exception 'Unexpected profile window preparation'; end if;
  d:=replace(d,needle,'public.preview_drinking_window_profile_exchange(v_profile.id,v_workspace,private.common_library_profile_window_places(v_profile.id,v_mapping))');
  needle:='  insert into private.common_library_owned_editorial_profiles(exchange_id,document_sha256,authorized_by)';
  if position(needle in d)=0 then raise exception 'Unexpected owned profile preparation'; end if;
  d:=replace(d,needle,$new$  for v_profile in select id from private.drinking_window_profile_exchanges
      where id=any(p_exchanges) and profile_kind='producer' loop
    perform private.common_library_prepare_cuvee_guidance(v_profile.id);
  end loop;
  insert into private.common_library_owned_editorial_profiles(exchange_id,document_sha256,authorized_by)$new$);
  needle:='    union select exchange_id,revision_id from private.common_library_cuvee_structure_imports where exchange_id=any(p_exchanges)';
  if position(needle in d)=0 then raise exception 'Unexpected editorial fact sharing'; end if;
  d:=replace(d,needle,needle||chr(10)||'    union select exchange_id,revision_id from private.common_library_cuvee_guidance_imports where exchange_id=any(p_exchanges)');
  execute d;
end;
$migration$;

-- Changes to the per-profile guidance and geography adapters must also make
-- already-authorized immutable profiles eligible for the existing refresh.
do $migration$
declare d text; needle text;
begin
  select pg_get_functiondef('private.common_library_processing_generation()'::regprocedure) into d;
  needle:=$old$'common_library_intake_profile_identities','common_library_intake_place',$old$;
  if position(needle in d)=0 then raise exception 'Unexpected profile processing generation'; end if;
  d:=replace(d,needle,needle||$new$
      'common_library_profile_window_places','common_library_prepare_cuvee_guidance','common_library_composite_region',$new$);
  execute d;
end;
$migration$;

commit;
