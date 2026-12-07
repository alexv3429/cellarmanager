begin;

-- Import provenance is separate from evidence: a file's source references are
-- leads for a curator, never proof that a source or its reuse rights were reviewed.
create table private.common_library_producer_style_imports (
  exchange_id uuid primary key references private.drinking_window_profile_exchanges(id),
  revision_id uuid not null references public.common_library_fact_revisions(id),
  imported_by uuid not null references auth.users(id),
  imported_at timestamptz not null default now()
);
revoke all on private.common_library_producer_style_imports from public,anon,authenticated,powersync_role,service_role;
create trigger common_library_producer_style_imports_immutable before update or delete
 on private.common_library_producer_style_imports for each row execute function private.reject_drinking_window_shadow_update();

-- Preview exactly what can be materialised. We deliberately cover only the
-- producer's general style here: all other information stays in the archive
-- until an explicit, lossless typed mapping exists.
create function public.preview_common_library_producer_style(p_exchange uuid,p_language text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
 v_profile private.drinking_window_profile_exchanges%rowtype;
 v_producer uuid; v_text text; v_sources jsonb; v_source jsonb; v_key text;
 v_source_count integer; v_existing_count integer; v_existing uuid; v_link uuid;
 v_status text:='ready'; v_result jsonb;
begin
 perform private.require_enrichment_curator(auth.uid(),'drinking-window');
 if p_language is null or p_language !~ '^[a-z]{2}(-[A-Z]{2})?$' then
   raise exception using errcode='22023', message='Choose the language of the imported text';
 end if;
 select * into v_profile from private.drinking_window_profile_exchanges where id=p_exchange and profile_kind='producer';
 if not found then raise exception using errcode='22023', message='Choose an imported producer profile'; end if;
 v_text:=pg_catalog.btrim(v_profile.document#>>'{producer,general_style}');
 v_sources:=v_profile.document#>'{producer,source_ids}';
 v_producer:=nullif(public.get_reviewed_profile_identity_mappings(p_exchange)->>'producer_id','')::uuid;
 if v_producer is null or not exists(select 1 from public.wine_reference_producers where id=v_producer) then
   v_status:='missing_identity';
 elsif v_text is null or length(v_text) not between 2 and 2000 then
   v_status:='missing_style';
 elsif pg_catalog.jsonb_typeof(v_sources) is distinct from 'array' then
   v_status:='missing_sources';
 elsif pg_catalog.jsonb_array_length(v_sources) not between 1 and 300 then
   v_status:='missing_sources';
 else
   for v_source in select value from pg_catalog.jsonb_array_elements(v_sources) loop
     v_key:=v_source#>>'{}';
     select count(*) into v_source_count from pg_catalog.jsonb_array_elements(v_profile.document->'sources') s
       where s.value->>'id'=v_key and length(pg_catalog.btrim(coalesce(s.value->>'title','')))>=2
         and s.value->>'url' ~ '^https://[^[:space:]]+$';
     if pg_catalog.jsonb_typeof(v_source)<>'string' or v_source_count<>1 then v_status:='invalid_sources'; exit; end if;
   end loop;
   if v_status='ready' and (select count(distinct value)<>count(*) from pg_catalog.jsonb_array_elements_text(v_sources)) then
     v_status:='invalid_sources';
   end if;
 end if;
 select revision_id into v_link from private.common_library_producer_style_imports where exchange_id=p_exchange;
 if v_status='ready' then
   select count(*),min(r.id::text)::uuid into v_existing_count,v_existing
   from public.common_library_fact_revisions r join public.common_library_narrative_facts n on n.revision_id=r.id
   where r.subject_kind='producer' and r.wine_entity_id=v_producer and r.review_status<>'rejected'
     and n.style_text is not null and r.first_vintage_year is null and r.last_vintage_year is null and r.wine_color is null;
   if v_link is not null then
     if v_existing_count=1 and v_existing=v_link and exists (
       select 1 from public.common_library_narrative_facts where revision_id=v_link and style_text=v_text and language=p_language
     ) then v_status:='already_staged'; else v_status:='conflict'; end if;
   elsif v_existing_count=1 and exists (
     select 1 from public.common_library_fact_revisions r join public.common_library_narrative_facts n on n.revision_id=r.id
       where r.id=v_existing and r.assertion_origin='editorial_estimate' and n.style_text=v_text and n.language=p_language
   ) then v_status:='already_present';
   elsif v_existing_count>0 then v_status:='conflict';
   end if;
 end if;
 v_result:=pg_catalog.jsonb_build_object('exchange_id',p_exchange,'producer_id',v_producer,'language',p_language,
   'text',v_text,'source_ids',coalesce(v_sources,'[]'::jsonb),'status',v_status,
   'existing_revision_id',coalesce(v_link,v_existing),'document_sha256',v_profile.document_sha256,
   'other_information_imported',false,'sources_reviewed',false,'published',false);
 return v_result || pg_catalog.jsonb_build_object('preview_sha256',pg_catalog.encode(extensions.digest(
   pg_catalog.convert_to(v_result::text,'UTF8'),'sha256'),'hex'));
end;
$$;

create function public.stage_common_library_producer_style(p_exchange uuid,p_language text,p_preview_sha256 text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_preview jsonb; v_result jsonb; v_revision uuid;
begin
 perform private.require_enrichment_curator(auth.uid(),'drinking-window');
 -- Serialise competing imports and edits; re-read the confirmed mapping and
 -- candidate under the same transaction before creating any knowledge.
 lock table private.common_library_fact_requests,private.drinking_window_profile_identity_batches,private.common_library_producer_style_imports,
   public.common_library_fact_revisions,public.common_library_narrative_facts in share row exclusive mode;
 v_preview:=public.preview_common_library_producer_style(p_exchange,p_language);
 if p_preview_sha256 is null or p_preview_sha256 is distinct from v_preview->>'preview_sha256' then
   raise exception using errcode='40001', message='The profile or its identity changed; review the preview again';
 end if;
 if v_preview->>'status'='already_staged' then return v_preview; end if;
 if v_preview->>'status'='already_present' then
   v_revision:=(v_preview->>'existing_revision_id')::uuid;
 elsif v_preview->>'status'='ready' then
   v_result:=public.create_common_library_narrative_draft(pg_catalog.gen_random_uuid(),'producer',
     (v_preview->>'producer_id')::uuid,'editorial_estimate','style',v_preview->>'text',p_language);
   v_revision:=(v_result->>'revision_id')::uuid;
 else
   raise exception using errcode='23514', message='This contribution requires review before it can be prepared';
 end if;
 insert into private.common_library_producer_style_imports(exchange_id,revision_id,imported_by)
   values(p_exchange,v_revision,auth.uid());
 return pg_catalog.jsonb_build_object('revision_id',v_revision,'published',false,'sources_reviewed',false);
end;
$$;

revoke all on function public.preview_common_library_producer_style(uuid,text),
 public.stage_common_library_producer_style(uuid,text,text) from public,anon,authenticated,powersync_role;
grant execute on function public.preview_common_library_producer_style(uuid,text),
 public.stage_common_library_producer_style(uuid,text,text) to authenticated;
commit;
