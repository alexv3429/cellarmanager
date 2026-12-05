begin;
create table private.common_library_cuvee_structure_imports (
 exchange_id uuid not null references private.drinking_window_profile_exchanges(id),
 item_index integer not null check(item_index>=0),
 revision_id uuid not null references public.common_library_fact_revisions(id),
 imported_by uuid not null references auth.users(id),
 imported_at timestamptz not null default now(),
 primary key(exchange_id,item_index)
);
revoke all on private.common_library_cuvee_structure_imports from public,anon,authenticated,powersync_role,service_role;
create trigger common_library_cuvee_structure_imports_immutable before update or delete
 on private.common_library_cuvee_structure_imports for each row execute function private.reject_drinking_window_shadow_update();

create function public.preview_common_library_cuvee_structure(p_exchange uuid,p_index integer)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
 v_profile private.drinking_window_profile_exchanges%rowtype; v_mapping jsonb; v_entry jsonb; v_traits jsonb;
 v_cuvee jsonb; v_producer uuid; v_product uuid; v_color text; v_language text; v_sources jsonb; v_source jsonb;
 v_key text; v_count integer; v_existing_count integer; v_existing uuid; v_link uuid;
 v_status text:='ready'; v_result jsonb; v_scope text; v_interpretation text; v_aromas jsonb;
begin
 perform private.require_enrichment_curator(auth.uid(),'drinking-window');
 select * into v_profile from private.drinking_window_profile_exchanges where id=p_exchange and profile_kind='producer';
 if not found or p_index is null or p_index<0 or pg_catalog.jsonb_typeof(v_profile.document->'structure_profiles') is distinct from 'array'
   or p_index>=pg_catalog.jsonb_array_length(v_profile.document->'structure_profiles') then
  raise exception using errcode='22023', message='Choose a structure in an imported producer profile';
 end if;
 v_entry:=v_profile.document->'structure_profiles'->p_index;
 v_traits:=v_entry->'traits_0_to_5'; v_sources:=v_entry->'source_ids'; v_aromas:=v_entry->'aroma_families';
 v_scope:=v_entry->>'scope'; v_interpretation:=v_entry->>'values_are';
 v_color:=v_entry->>'color'; v_language:=v_profile.document->>'language';
 select count(*),min(value::text)::jsonb into v_count,v_cuvee from pg_catalog.jsonb_array_elements(v_profile.document->'cuvees')
  where value->>'id'=v_entry->>'cuvee_id';
 if v_count<>1 then v_status:='missing_identity'; end if;
 v_mapping:=public.get_reviewed_profile_identity_mappings(p_exchange);
 v_producer:=nullif(v_mapping->>'producer_id','')::uuid;
 v_product:=nullif(v_mapping#>>array['cuvees',v_entry->>'cuvee_id'],'')::uuid;
 if v_producer is null or v_product is null or not exists(select 1 from public.wine_reference_products
  where id=v_product and producer_id=v_producer) then v_status:='missing_identity';
 elsif v_color is null or v_color not in ('red','white','rose','sparkling','sweet','fortified','other')
  or v_color is distinct from v_cuvee->>'color' then v_status:='invalid_color';
 elsif v_language is null or v_language !~ '^[a-z]{2}(-[A-Z]{2})?$' then v_status:='invalid_language';
 -- Only an explicitly general, modelled cuvée hypothesis may be applied
 -- without a vintage; other scopes stay untouched in the contribution.
 elsif v_scope is distinct from 'grape_and_appellation_based_editorial_template_not_vintage_tasting'
   or v_interpretation is distinct from 'editorial_hypotheses_not_observed_measurements'
   or coalesce(v_entry->>'confidence','') not in ('low','medium','high') then v_status:='unsupported';
 elsif pg_catalog.jsonb_typeof(v_traits) is distinct from 'object'
   or pg_catalog.jsonb_typeof(v_aromas) is distinct from 'array' then v_status:='invalid_structure';
 else
  foreach v_key in array array['body','acidity','tannin','sweetness','alcohol','freshness','savoury','concentration'] loop
   if pg_catalog.jsonb_typeof(v_traits->v_key) is distinct from 'number' then v_status:='invalid_structure'; exit;
   elsif (v_traits->>v_key)::numeric not between 0 and 5
     or (v_traits->>v_key)::numeric<>round((v_traits->>v_key)::numeric,2) then v_status:='invalid_structure'; exit; end if;
  end loop;
  if pg_catalog.jsonb_array_length(v_aromas)>100 or exists(select 1 from pg_catalog.jsonb_array_elements(v_aromas) a
    where pg_catalog.jsonb_typeof(a.value)<>'string' or length(pg_catalog.btrim(a.value#>>'{}')) not between 1 and 150)
    then v_status:='invalid_structure'; end if;
  if pg_catalog.jsonb_typeof(v_sources) is distinct from 'array' then v_status:='missing_sources';
  elsif pg_catalog.jsonb_array_length(v_sources) not between 1 and 300 then v_status:='missing_sources';
  else
   for v_source in select value from pg_catalog.jsonb_array_elements(v_sources) loop
    select count(*) into v_count from pg_catalog.jsonb_array_elements(v_profile.document->'sources') s
     where s.value->>'id'=v_source#>>'{}' and length(pg_catalog.btrim(coalesce(s.value->>'title','')))>=2
      and s.value->>'url' ~ '^https://[^[:space:]]+$';
    if pg_catalog.jsonb_typeof(v_source)<>'string' or v_count<>1 then v_status:='invalid_sources'; exit; end if;
   end loop;
   if (select count(distinct value)<>count(*) from pg_catalog.jsonb_array_elements_text(v_sources)) then v_status:='invalid_sources'; end if;
  end if;
 end if;
 select revision_id into v_link from private.common_library_cuvee_structure_imports where exchange_id=p_exchange and item_index=p_index;
 if v_status='ready' then
  select count(*),min(r.id::text)::uuid into v_existing_count,v_existing
   from public.common_library_fact_revisions r where r.subject_kind='product' and r.wine_entity_id=v_product
    and r.fact_family='structure' and r.review_status<>'rejected' and r.first_vintage_year is null and r.last_vintage_year is null
    and (r.wine_color is null or r.wine_color=v_color);
  if v_existing_count=1 and exists(select 1 from public.common_library_fact_revisions r
   join public.common_library_structure_facts s on s.revision_id=r.id
   join public.common_library_structure_details d on d.revision_id=r.id
   where r.id=v_existing and r.assertion_origin='editorial_estimate' and r.wine_color=v_color
    and s.body=(v_traits->>'body')::numeric and s.acidity=(v_traits->>'acidity')::numeric
    and s.tannin=(v_traits->>'tannin')::numeric and s.sweetness=(v_traits->>'sweetness')::numeric
    and s.alcohol=(v_traits->>'alcohol')::numeric and s.freshness=(v_traits->>'freshness')::numeric
    and s.savory=(v_traits->>'savoury')::numeric and d.concentration=(v_traits->>'concentration')::numeric
    and d.model_confidence=v_entry->>'confidence' and d.language=v_language and d.source_scope=v_scope
    and d.source_interpretation=v_interpretation and private.common_library_structure_extras(r.id)->'aromas'=v_aromas)
   then v_status:=case when v_link=v_existing then 'already_staged' else 'already_present' end;
  elsif v_existing_count>0 or v_link is not null then v_status:='conflict'; end if;
  if v_link is not null and v_link is distinct from v_existing then v_status:='conflict'; end if;
 end if;
 v_result:=pg_catalog.jsonb_build_object('exchange_id',p_exchange,'item_index',p_index,'cuvee_id',v_entry->>'cuvee_id',
  'producer_id',v_producer,'product_id',v_product,'color',v_color,'language',v_language,'scope',v_scope,
  'interpretation',v_interpretation,'confidence',v_entry->>'confidence','traits',v_traits,'aromas',v_aromas,
  'source_ids',coalesce(v_sources,'[]'::jsonb),'status',v_status,'existing_revision_id',coalesce(v_link,v_existing),
  'document_sha256',v_profile.document_sha256,'sources_reviewed',false,'published',false);
 return v_result || pg_catalog.jsonb_build_object('preview_sha256',pg_catalog.encode(extensions.digest(
  pg_catalog.convert_to(v_result::text,'UTF8'),'sha256'),'hex'));
end;
$$;

create function public.stage_common_library_cuvee_structure(p_exchange uuid,p_index integer,p_preview_sha256 text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_preview jsonb; v_result jsonb; v_revision uuid; v_traits jsonb; v_aroma record;
begin
 perform private.require_enrichment_curator(auth.uid(),'drinking-window');
 lock table private.common_library_fact_requests,private.drinking_window_profile_identity_batches,
  private.common_library_profile_identity_decisions,private.common_library_cuvee_structure_imports,
  public.wine_reference_products,public.common_library_fact_revisions,public.common_library_structure_facts,
  public.common_library_structure_details,public.common_library_structure_aromas in share row exclusive mode;
 v_preview:=public.preview_common_library_cuvee_structure(p_exchange,p_index);
 if p_preview_sha256 is null or p_preview_sha256 is distinct from v_preview->>'preview_sha256' then
  raise exception using errcode='40001', message='The profile or its identity changed; review the preview again';
 end if;
 if v_preview->>'status'='already_staged' then return v_preview; end if;
 if v_preview->>'status'='already_present' then v_revision:=(v_preview->>'existing_revision_id')::uuid;
 elsif v_preview->>'status'='ready' then
  v_traits:=v_preview->'traits';
  v_result:=public.create_common_library_structure_draft(pg_catalog.gen_random_uuid(),'product',
   (v_preview->>'product_id')::uuid,'editorial_estimate',(v_traits->>'body')::numeric,(v_traits->>'acidity')::numeric,
   (v_traits->>'tannin')::numeric,(v_traits->>'sweetness')::numeric,(v_traits->>'alcohol')::numeric,
   (v_traits->>'freshness')::numeric,(v_traits->>'savoury')::numeric,null,null,v_preview->>'color');
  v_revision:=(v_result->>'revision_id')::uuid;
  insert into public.common_library_structure_details(revision_id,concentration,model_confidence,interpretation,language,source_scope,source_interpretation)
   values(v_revision,(v_traits->>'concentration')::numeric,v_preview->>'confidence','modelled_hypothesis',v_preview->>'language',
    v_preview->>'scope',v_preview->>'interpretation');
  for v_aroma in select value,ordinality from pg_catalog.jsonb_array_elements_text(v_preview->'aromas') with ordinality loop
   insert into public.common_library_structure_aromas(revision_id,position,aroma_name) values(v_revision,v_aroma.ordinality,v_aroma.value);
  end loop;
 else raise exception using errcode='23514', message='This structure requires review before it can be prepared';
 end if;
 insert into private.common_library_cuvee_structure_imports(exchange_id,item_index,revision_id,imported_by)
  values(p_exchange,p_index,v_revision,auth.uid());
 return pg_catalog.jsonb_build_object('revision_id',v_revision,'published',false,'sources_reviewed',false);
end;
$$;

do $$
declare v_def text; v_old text:=$old$ ), leads as ($old$; v_new text:=$new$
   union all
   select e.document,e.document->'structure_profiles'->l.item_index->'source_ids'
   from private.common_library_cuvee_structure_imports l join private.drinking_window_profile_exchanges e on e.id=l.exchange_id
   where l.revision_id=p_revision_id
 ), leads as ($new$;
begin
 v_def:=pg_catalog.pg_get_functiondef('public.get_common_library_fact_source_leads(uuid)'::regprocedure);
 if pg_catalog.strpos(v_def,v_old)=0 then raise exception 'Unexpected source lead reader'; end if;
 execute pg_catalog.replace(v_def,v_old,v_new);
end;
$$;
revoke all on function public.preview_common_library_cuvee_structure(uuid,integer),
 public.stage_common_library_cuvee_structure(uuid,integer,text) from public,anon,authenticated,powersync_role,service_role;
grant execute on function public.preview_common_library_cuvee_structure(uuid,integer),
 public.stage_common_library_cuvee_structure(uuid,integer,text) to authenticated;
commit;
