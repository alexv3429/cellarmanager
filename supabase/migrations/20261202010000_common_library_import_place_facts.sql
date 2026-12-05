begin;

-- References to the archived exchange preserve its source pointers without
-- turning those pointers into reviewed evidence or duplicating sources.
create table private.common_library_place_fact_imports (
 exchange_id uuid not null references private.drinking_window_profile_exchanges(id),
 item_index integer not null check(item_index>=0),
 revision_id uuid not null references public.common_library_fact_revisions(id),
 imported_by uuid not null references auth.users(id),
 imported_at timestamptz not null default now(),
 primary key(exchange_id,item_index)
);
revoke all on private.common_library_place_fact_imports from public,anon,authenticated,powersync_role,service_role;
create trigger common_library_place_fact_imports_immutable before update or delete
 on private.common_library_place_fact_imports for each row execute function private.reject_drinking_window_shadow_update();

create function public.preview_common_library_place_fact(p_exchange uuid,p_index integer)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
 v_profile private.drinking_window_profile_exchanges%rowtype;
 v_region uuid; v_place uuid; v_count integer; v_country text; v_item jsonb;
 v_language text; v_category text; v_origin text; v_text text; v_sources jsonb;
 v_source jsonb; v_source_key text; v_existing_count integer; v_existing uuid; v_link uuid;
 v_status text:='ready'; v_result jsonb;
begin
 perform private.require_enrichment_curator(auth.uid(),'drinking-window');
 select * into v_profile from private.drinking_window_profile_exchanges where id=p_exchange
   and profile_kind in ('region','appellation');
 if not found then raise exception using errcode='22023', message='Choose an imported place profile'; end if;
 if p_index is null or p_index<0 or pg_catalog.jsonb_typeof(v_profile.document->'facts') is distinct from 'array' then
   raise exception using errcode='22023', message='Choose a fact in this place profile';
 end if;
 v_item:=v_profile.document->'facts'->p_index;
 if v_item is null or pg_catalog.jsonb_typeof(v_item) is distinct from 'object' then
   raise exception using errcode='22023', message='Choose a fact in this place profile';
 end if;
 v_country:=v_profile.document#>>'{place,country_code}';
 v_language:=v_profile.document->>'language';
 v_text:=pg_catalog.btrim(v_item->>'text');
 v_sources:=v_item->'source_ids';
 v_category:=case v_item->>'kind' when 'history' then 'history' when 'style' then 'style'
   when 'serving' then 'service' when 'pairing' then 'pairing' else null end;
 v_origin:=case when v_category in ('service','pairing') then 'recommendation' else 'editorial_estimate' end;
 -- Canonical name or alias must be unique in the stated country. An
 -- appellation additionally needs the uniquely resolved parent region.
 select count(*),min(p.id::text)::uuid into v_count,v_region from public.enrichment_places p
 where p.place_type in ('region','subregion') and p.country_code=v_country
   and (p.normalized_name=private.normalize_wine_reference_text(case when v_profile.profile_kind='region'
     then v_profile.document#>>'{place,name}' else v_profile.document#>>'{place,region}' end)
     or exists(select 1 from public.enrichment_place_aliases a where a.place_id=p.id
       and a.normalized_value=private.normalize_wine_reference_text(case when v_profile.profile_kind='region'
         then v_profile.document#>>'{place,name}' else v_profile.document#>>'{place,region}' end)));
 if v_count<>1 then v_region:=null; end if;
 if v_profile.profile_kind='appellation' and v_region is not null then
   select count(*),min(p.id::text)::uuid into v_count,v_place from public.enrichment_places p
   where p.place_type='appellation' and p.country_code=v_country
     and private.drinking_window_place_contains(v_region,p.id)
     and (p.normalized_name=private.normalize_wine_reference_text(v_profile.document#>>'{place,name}')
       or exists(select 1 from public.enrichment_place_aliases a where a.place_id=p.id
         and a.normalized_value=private.normalize_wine_reference_text(v_profile.document#>>'{place,name}')));
   if v_count<>1 then v_place:=null; end if;
 elsif v_profile.profile_kind='region' then v_place:=v_region;
 end if;
 if v_place is null then v_status:='missing_identity';
 elsif v_category is null then v_status:='unsupported';
 elsif v_language is null or v_language !~ '^[a-z]{2}(-[A-Z]{2})?$' then v_status:='invalid_language';
 elsif v_text is null or length(v_text) not between 2 and 2000 then v_status:='missing_text';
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
 select revision_id into v_link from private.common_library_place_fact_imports where exchange_id=p_exchange and item_index=p_index;
 if v_status='ready' then
   select count(*),min(r.id::text)::uuid into v_existing_count,v_existing
   from public.common_library_fact_revisions r join public.common_library_narrative_facts n on n.revision_id=r.id
   where r.subject_kind=v_profile.profile_kind and r.place_id=v_place and r.review_status<>'rejected'
     and r.first_vintage_year is null and r.last_vintage_year is null and r.wine_color is null
     and case v_category when 'history' then n.history_text when 'style' then n.style_text
       when 'service' then n.service_text when 'pairing' then n.pairing_text end is not null;
   if v_link is not null then
     if v_existing_count=1 and v_existing=v_link and exists (
       select 1 from public.common_library_fact_revisions r join public.common_library_narrative_facts n on n.revision_id=r.id
       where r.id=v_link and r.assertion_origin=v_origin and n.language=v_language
         and case v_category when 'history' then n.history_text when 'style' then n.style_text
           when 'service' then n.service_text when 'pairing' then n.pairing_text end=v_text
     ) then v_status:='already_staged'; else v_status:='conflict'; end if;
   elsif v_existing_count=1 and exists (
     select 1 from public.common_library_fact_revisions r join public.common_library_narrative_facts n on n.revision_id=r.id
     where r.id=v_existing and r.assertion_origin=v_origin and n.language=v_language
       and case v_category when 'history' then n.history_text when 'style' then n.style_text
         when 'service' then n.service_text when 'pairing' then n.pairing_text end=v_text
   ) then v_status:='already_present';
   elsif v_existing_count>0 then v_status:='conflict'; end if;
 end if;
 v_result:=pg_catalog.jsonb_build_object('exchange_id',p_exchange,'item_index',p_index,'place_id',v_place,
   'subject_kind',v_profile.profile_kind,'category',v_category,'origin',v_origin,'language',v_language,
   'text',v_text,'source_ids',coalesce(v_sources,'[]'::jsonb),'status',v_status,
   'existing_revision_id',coalesce(v_link,v_existing),'document_sha256',v_profile.document_sha256,
   'sources_reviewed',false,'published',false);
 return v_result || pg_catalog.jsonb_build_object('preview_sha256',pg_catalog.encode(extensions.digest(
   pg_catalog.convert_to(v_result::text,'UTF8'),'sha256'),'hex'));
end;
$$;

create function public.stage_common_library_place_fact(p_exchange uuid,p_index integer,p_preview_sha256 text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_preview jsonb; v_result jsonb; v_revision uuid;
begin
 perform private.require_enrichment_curator(auth.uid(),'drinking-window');
 lock table private.common_library_fact_requests,public.enrichment_places,public.enrichment_place_aliases,
   private.common_library_place_fact_imports,public.common_library_fact_revisions,public.common_library_narrative_facts
   in share row exclusive mode;
 v_preview:=public.preview_common_library_place_fact(p_exchange,p_index);
 if p_preview_sha256 is null or p_preview_sha256 is distinct from v_preview->>'preview_sha256' then
   raise exception using errcode='40001', message='The profile or its identity changed; review the preview again';
 end if;
 if v_preview->>'status'='already_staged' then return v_preview; end if;
 if v_preview->>'status'='already_present' then v_revision:=(v_preview->>'existing_revision_id')::uuid;
 elsif v_preview->>'status'='ready' then
   v_result:=public.create_common_library_narrative_draft(pg_catalog.gen_random_uuid(),v_preview->>'subject_kind',
     (v_preview->>'place_id')::uuid,v_preview->>'origin',v_preview->>'category',v_preview->>'text',v_preview->>'language');
   v_revision:=(v_result->>'revision_id')::uuid;
 else raise exception using errcode='23514', message='This contribution requires review before it can be prepared';
 end if;
 insert into private.common_library_place_fact_imports(exchange_id,item_index,revision_id,imported_by)
   values(p_exchange,p_index,v_revision,auth.uid());
 return pg_catalog.jsonb_build_object('revision_id',v_revision,'published',false,'sources_reviewed',false);
end;
$$;
revoke all on function public.preview_common_library_place_fact(uuid,integer),
 public.stage_common_library_place_fact(uuid,integer,text) from public,anon,authenticated,powersync_role;
grant execute on function public.preview_common_library_place_fact(uuid,integer),
 public.stage_common_library_place_fact(uuid,integer,text) to authenticated;
commit;
