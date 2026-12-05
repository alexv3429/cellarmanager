begin;

create table private.common_library_cuvee_fact_imports (
 exchange_id uuid not null references private.drinking_window_profile_exchanges(id),
 cuvee_id text not null,
 field text not null check(field in ('grape','site_description','style_summary')),
 revision_id uuid not null references public.common_library_fact_revisions(id),
 imported_by uuid not null references auth.users(id),
 imported_at timestamptz not null default now(),
 primary key(exchange_id,cuvee_id,field)
);
revoke all on private.common_library_cuvee_fact_imports from public,anon,authenticated,powersync_role,service_role;
create trigger common_library_cuvee_fact_imports_immutable before update or delete
 on private.common_library_cuvee_fact_imports for each row execute function private.reject_drinking_window_shadow_update();

create function public.preview_common_library_cuvee_fact(p_exchange uuid,p_cuvee text,p_field text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
 v_profile private.drinking_window_profile_exchanges%rowtype; v_mapping jsonb; v_cuvee jsonb;
 v_producer uuid; v_product uuid; v_count integer; v_color text; v_text text; v_language text;
 v_sources jsonb; v_source jsonb; v_source_key text; v_family text; v_category text;
 v_existing_count integer; v_existing uuid; v_link uuid; v_status text:='ready'; v_result jsonb;
begin
 perform private.require_enrichment_curator(auth.uid(),'drinking-window');
 if p_field is null or p_field not in ('grape','site_description','style_summary') or length(coalesce(p_cuvee,'')) not between 1 and 200 then
   raise exception using errcode='22023', message='Choose a supported cuvée information';
 end if;
 select * into v_profile from private.drinking_window_profile_exchanges where id=p_exchange and profile_kind='producer';
 if not found then raise exception using errcode='22023', message='Choose an imported producer profile'; end if;
 select count(*),min(value::text)::jsonb into v_count,v_cuvee from pg_catalog.jsonb_array_elements(v_profile.document->'cuvees')
   where value->>'id'=p_cuvee;
 if v_count<>1 then raise exception using errcode='22023', message='Choose one unambiguous cuvée from this profile'; end if;
 v_mapping:=public.get_reviewed_profile_identity_mappings(p_exchange);
 v_producer:=nullif(v_mapping->>'producer_id','')::uuid;
 v_product:=nullif(v_mapping#>>array['cuvees',p_cuvee],'')::uuid;
 v_text:=pg_catalog.btrim(v_cuvee->>p_field);
 v_sources:=v_cuvee->'source_ids';
 v_language:=v_profile.document->>'language';
 v_color:=v_cuvee->>'color';
 v_family:=case when p_field='grape' then 'grape' else 'narrative' end;
 v_category:=case p_field when 'site_description' then 'terroir' when 'style_summary' then 'style' end;
 if v_producer is null or v_product is null or not exists(select 1 from public.wine_reference_products
   where id=v_product and producer_id=v_producer) then v_status:='missing_identity';
 elsif v_color is null or v_color not in ('red','white','rose','sparkling','sweet','fortified','other') then v_status:='invalid_color';
 elsif v_language is null or v_language !~ '^[a-z]{2}(-[A-Z]{2})?$' then v_status:='invalid_language';
 elsif v_text is null or length(v_text) not between 2 and (case when p_field='grape' then 150 else 2000 end) then v_status:='missing_text';
 -- A free-text blend must not be stored as though it named one grape.
 elsif p_field='grape' and (v_text ~ '[,;/+&%0-9]' or v_text ~* '\m(and|et|ou|or)\M') then v_status:='unsupported';
 elsif pg_catalog.jsonb_typeof(v_sources) is distinct from 'array' then v_status:='missing_sources';
 elsif pg_catalog.jsonb_array_length(v_sources) not between 1 and 300 then v_status:='missing_sources';
 else
   for v_source in select value from pg_catalog.jsonb_array_elements(v_sources) loop
     v_source_key:=v_source#>>'{}';
     select count(*) into v_count from pg_catalog.jsonb_array_elements(v_profile.document->'sources') s
       where s.value->>'id'=v_source_key and length(pg_catalog.btrim(coalesce(s.value->>'title','')))>=2
         and s.value->>'url' ~ '^https://[^[:space:]]+$';
     if pg_catalog.jsonb_typeof(v_source)<>'string' or v_count<>1 then v_status:='invalid_sources'; exit; end if;
   end loop;
   if v_status='ready' and (select count(distinct value)<>count(*) from pg_catalog.jsonb_array_elements_text(v_sources)) then
     v_status:='invalid_sources';
   end if;
 end if;
 select revision_id into v_link from private.common_library_cuvee_fact_imports
   where exchange_id=p_exchange and cuvee_id=p_cuvee and field=p_field;
 if v_status='ready' then
   select count(*),min(r.id::text)::uuid into v_existing_count,v_existing
   from public.common_library_fact_revisions r
   left join public.common_library_narrative_facts n on n.revision_id=r.id
   left join public.common_library_grape_facts g on g.revision_id=r.id
   where r.subject_kind='product' and r.wine_entity_id=v_product and r.fact_family=v_family
     and r.review_status<>'rejected' and r.first_vintage_year is null and r.last_vintage_year is null
     and (r.wine_color is null or r.wine_color=v_color)
     and case p_field when 'grape' then private.normalize_wine_reference_text(g.grape_name)=private.normalize_wine_reference_text(v_text)
       when 'site_description' then n.terroir_text is not null when 'style_summary' then n.style_text is not null end;
   if v_link is not null then
     if v_existing_count=1 and v_existing=v_link and exists (
       select 1 from public.common_library_fact_revisions r left join public.common_library_narrative_facts n on n.revision_id=r.id
         left join public.common_library_grape_facts g on g.revision_id=r.id
       where r.id=v_link and r.assertion_origin='editorial_estimate' and r.wine_color=v_color and
        (case p_field when 'grape' then g.grape_name=v_text and g.percentage is null
          when 'site_description' then n.terroir_text=v_text and n.language=v_language
          when 'style_summary' then n.style_text=v_text and n.language=v_language end)
     ) then v_status:='already_staged'; else v_status:='conflict'; end if;
   elsif v_existing_count=1 and exists (
       select 1 from public.common_library_fact_revisions r left join public.common_library_narrative_facts n on n.revision_id=r.id
         left join public.common_library_grape_facts g on g.revision_id=r.id
       where r.id=v_existing and r.assertion_origin='editorial_estimate' and r.wine_color=v_color and
        (case p_field when 'grape' then g.grape_name=v_text and g.percentage is null
          when 'site_description' then n.terroir_text=v_text and n.language=v_language
          when 'style_summary' then n.style_text=v_text and n.language=v_language end)
   ) then v_status:='already_present';
   elsif v_existing_count>0 then v_status:='conflict'; end if;
 end if;
 v_result:=pg_catalog.jsonb_build_object('exchange_id',p_exchange,'cuvee_id',p_cuvee,'field',p_field,
   'producer_id',v_producer,'product_id',v_product,'family',v_family,'category',v_category,'color',v_color,
   'language',v_language,'text',v_text,'source_ids',coalesce(v_sources,'[]'::jsonb),'status',v_status,
   'existing_revision_id',coalesce(v_link,v_existing),'document_sha256',v_profile.document_sha256,
   'sources_reviewed',false,'published',false);
 return v_result || pg_catalog.jsonb_build_object('preview_sha256',pg_catalog.encode(extensions.digest(
   pg_catalog.convert_to(v_result::text,'UTF8'),'sha256'),'hex'));
end;
$$;

create function public.stage_common_library_cuvee_fact(p_exchange uuid,p_cuvee text,p_field text,p_preview_sha256 text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_preview jsonb; v_result jsonb; v_revision uuid;
begin
 perform private.require_enrichment_curator(auth.uid(),'drinking-window');
 lock table private.common_library_fact_requests,private.drinking_window_profile_identity_batches,
   private.common_library_cuvee_fact_imports,public.wine_reference_products,public.common_library_fact_revisions,
   public.common_library_narrative_facts,public.common_library_grape_facts in share row exclusive mode;
 v_preview:=public.preview_common_library_cuvee_fact(p_exchange,p_cuvee,p_field);
 if p_preview_sha256 is null or p_preview_sha256 is distinct from v_preview->>'preview_sha256' then
   raise exception using errcode='40001', message='The profile or its identity changed; review the preview again';
 end if;
 if v_preview->>'status'='already_staged' then return v_preview; end if;
 if v_preview->>'status'='already_present' then v_revision:=(v_preview->>'existing_revision_id')::uuid;
 elsif v_preview->>'status'='ready' and p_field='grape' then
   v_result:=public.create_common_library_grape_draft(pg_catalog.gen_random_uuid(),'product',
     (v_preview->>'product_id')::uuid,'editorial_estimate',v_preview->>'text',null,null,null,v_preview->>'color');
   v_revision:=(v_result->>'revision_id')::uuid;
 elsif v_preview->>'status'='ready' then
   v_result:=public.create_common_library_narrative_draft(pg_catalog.gen_random_uuid(),'product',
     (v_preview->>'product_id')::uuid,'editorial_estimate',v_preview->>'category',v_preview->>'text',
     v_preview->>'language',null,null,v_preview->>'color');
   v_revision:=(v_result->>'revision_id')::uuid;
 else raise exception using errcode='23514', message='This contribution requires review before it can be prepared';
 end if;
 insert into private.common_library_cuvee_fact_imports(exchange_id,cuvee_id,field,revision_id,imported_by)
   values(p_exchange,p_cuvee,p_field,v_revision,auth.uid());
 return pg_catalog.jsonb_build_object('revision_id',v_revision,'published',false,'sources_reviewed',false);
end;
$$;

-- Include archived cuvée source pointers in the existing curator-only source
-- lead reader, leaving all source and evidence identities untouched.
create or replace function public.get_common_library_fact_source_leads(p_revision_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_items jsonb;
begin
 perform private.require_enrichment_curator(auth.uid(),'drinking-window');
 if not exists(select 1 from public.common_library_fact_revisions where id=p_revision_id) then
   raise exception using errcode='22023', message='Choose an existing common fact';
 end if;
 with contributions as (
   select e.document,e.document#>'{producer,source_ids}' refs
   from private.common_library_producer_style_imports l join private.drinking_window_profile_exchanges e on e.id=l.exchange_id
   where l.revision_id=p_revision_id
   union all
   select e.document,e.document->'facts'->l.item_index->'source_ids'
   from private.common_library_place_fact_imports l join private.drinking_window_profile_exchanges e on e.id=l.exchange_id
   where l.revision_id=p_revision_id
   union all
   select e.document,c.value->'source_ids' from private.common_library_cuvee_fact_imports l
   join private.drinking_window_profile_exchanges e on e.id=l.exchange_id
   cross join lateral pg_catalog.jsonb_array_elements(e.document->'cuvees') c
   where l.revision_id=p_revision_id and c.value->>'id'=l.cuvee_id
 ), leads as (
   select distinct s.value->>'title' name,s.value->>'url' url
   from contributions c cross join lateral pg_catalog.jsonb_array_elements_text(c.refs) ref
     cross join lateral pg_catalog.jsonb_array_elements(c.document->'sources') s
   where s.value->>'id'=ref.value and length(pg_catalog.btrim(coalesce(s.value->>'title','')))>=2
     and s.value->>'url' ~ '^https://[^[:space:]]+$' order by 1,2 limit 100
 )
 select coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('name',name,'url',url) order by name,url),'[]'::jsonb)
   into v_items from leads;
 return pg_catalog.jsonb_build_object('items',v_items,'reviewed',false);
end;
$$;
revoke all on function public.preview_common_library_cuvee_fact(uuid,text,text),
 public.stage_common_library_cuvee_fact(uuid,text,text,text) from public,anon,authenticated,powersync_role;
grant execute on function public.preview_common_library_cuvee_fact(uuid,text,text),
 public.stage_common_library_cuvee_fact(uuid,text,text,text) to authenticated;
commit;
