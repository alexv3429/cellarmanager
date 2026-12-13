begin;

-- Private contribution archive, not a second canonical catalogue. Structured
-- profiles continue through the existing exchange and review workflows.
create table private.knowledge_library_documents (
  id uuid primary key default pg_catalog.gen_random_uuid(),
  content_sha256 text not null unique check (content_sha256 ~ '^[0-9a-f]{64}$'),
  document_kind text not null check (document_kind in ('json','markdown','csv','text')),
  content text not null check (pg_catalog.octet_length(content) <= 2000000),
  exchange_id uuid references private.drinking_window_profile_exchanges(id),
  submitted_by uuid not null references public.enrichment_curator_eligibilities(user_id),
  submitted_at timestamptz not null default now()
);
create index knowledge_library_documents_search_idx on private.knowledge_library_documents
  using gin (pg_catalog.to_tsvector('simple'::pg_catalog.regconfig, content));

-- Multiple original locations may point to exactly the same document. A
-- changed document at the same path remains a separate, traceable version.
create table private.knowledge_library_document_locations (
  document_id uuid not null references private.knowledge_library_documents(id),
  location text not null check (length(location) between 1 and 2000),
  first_seen_at timestamptz not null default now(),
  primary key (document_id, location)
);
revoke all on private.knowledge_library_documents, private.knowledge_library_document_locations
  from public, anon, authenticated, powersync_role, service_role;

-- Preview is strictly read-only and discloses no stored text or identity to
-- anyone other than a curator. Batches are bounded to avoid oversized RPCs.
create function public.preview_knowledge_library_documents(p_items jsonb)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_result jsonb;
begin
  perform private.require_enrichment_curator(auth.uid(), 'drinking-window');
  if pg_catalog.jsonb_typeof(p_items) is distinct from 'array'
     or pg_catalog.jsonb_array_length(p_items) not between 1 and 100 then
    raise exception using errcode='22023', message='Choose 1 to 100 document fingerprints';
  end if;
  if exists(select 1 from pg_catalog.jsonb_array_elements(p_items) i
    where pg_catalog.jsonb_typeof(i)<>'object'
      or coalesce(i->>'sha256','') !~ '^[0-9a-f]{64}$'
      or length(coalesce(i->>'location','')) not between 1 and 2000) then
    raise exception using errcode='22023', message='Invalid document fingerprint or location';
  end if;
  select coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
    'sha256',i.value->>'sha256','location',i.value->>'location',
    'document_exists',d.id is not null,
    'location_exists',exists(select 1 from private.knowledge_library_document_locations l
      where l.document_id=d.id and l.location=i.value->>'location')) order by i.ord),'[]'::jsonb)
  into v_result from pg_catalog.jsonb_array_elements(p_items) with ordinality i(value,ord)
    left join private.knowledge_library_documents d on d.content_sha256=i.value->>'sha256';
  return v_result;
end;
$$;

create function public.import_knowledge_library_document(p_location text, p_kind text, p_content text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_sha text; v_document uuid; v_exchange uuid; v_value jsonb; v_result jsonb;
  v_inserted boolean; v_location_inserted boolean; v_issue text;
begin
  perform private.require_enrichment_curator(auth.uid(), 'drinking-window');
  if p_location is null or length(p_location) not between 1 and 2000
     or p_kind not in ('json','markdown','csv','text') or p_content is null
     or pg_catalog.octet_length(p_content)>2000000 then
    raise exception using errcode='22023', message='Invalid document, location or size';
  end if;
  v_sha:=pg_catalog.encode(extensions.digest(pg_catalog.convert_to(p_content,'UTF8'),'sha256'),'hex');
  if p_kind='json' then
    begin
      v_value:=pg_catalog.ltrim(p_content,pg_catalog.chr(65279))::jsonb;
      if v_value->>'format' in ('cellarmanager.place_profile','cellarmanager.producer_research') then
        v_result:=public.import_drinking_window_profile_exchange(v_value);
        v_exchange:=(v_result->>'id')::uuid;
      else
        v_issue:='unsupported_json';
      end if;
    exception when data_exception or check_violation then
      v_issue:='invalid_or_unsupported_profile';
    end;
  end if;
  insert into private.knowledge_library_documents(content_sha256,document_kind,content,exchange_id,submitted_by)
    values(v_sha,p_kind,p_content,v_exchange,auth.uid())
    on conflict(content_sha256) do nothing returning id into v_document;
  v_inserted:=found;
  if not v_inserted then
    select id,exchange_id into v_document,v_exchange from private.knowledge_library_documents where content_sha256=v_sha;
    -- The same bytes may first arrive as a text attachment and later as a
    -- recognised JSON profile. Preserve the existing document and link it.
    if v_exchange is null and v_result is not null then
      update private.knowledge_library_documents set exchange_id=(v_result->>'id')::uuid
        where id=v_document and exchange_id is null;
      select exchange_id into v_exchange from private.knowledge_library_documents where id=v_document;
    end if;
  end if;
  insert into private.knowledge_library_document_locations(document_id,location)
    values(v_document,p_location) on conflict do nothing;
  v_location_inserted:=found;
  return pg_catalog.jsonb_build_object('document_id',v_document,'sha256',v_sha,
    'exchange_id',v_exchange,'inserted',v_inserted,'location_added',v_location_inserted,
    'issue',v_issue,'reviewed',false,'published',false);
end;
$$;

-- Prepare only facts that the existing canonical-identity and source checks
-- accept. A prepared fact remains unreviewed and has no publication rights.
create function public.prepare_knowledge_library_profile_facts(p_exchange uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_profile private.drinking_window_profile_exchanges%rowtype;
  v_preview jsonb; v_result jsonb; v_items jsonb:='[]'::jsonb;
  v_index integer; v_status text;
begin
  perform private.require_enrichment_curator(auth.uid(), 'drinking-window');
  select * into v_profile from private.drinking_window_profile_exchanges where id=p_exchange;
  if not found then raise exception using errcode='22023', message='Unknown profile'; end if;
  if v_profile.profile_kind='producer' then
    begin
      v_preview:=public.preview_common_library_producer_style(p_exchange,v_profile.document->>'language');
      v_status:=v_preview->>'status';
      if v_status in ('ready','already_present','already_staged') then
        v_result:=public.stage_common_library_producer_style(p_exchange,
          v_profile.document->>'language',v_preview->>'preview_sha256');
      end if;
      v_items:=pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object('field','producer_style',
        'status',v_status,'revision_id',coalesce(v_result->>'revision_id',v_result->>'existing_revision_id')));
    exception when data_exception or integrity_constraint_violation or serialization_failure then
      v_items:=pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
        'field','producer_style','status','error','sqlstate',sqlstate));
    end;
    return pg_catalog.jsonb_build_object('items',v_items,'reviewed',false,'published',false);
  end if;
  if pg_catalog.jsonb_typeof(v_profile.document->'facts') is distinct from 'array' then
    return pg_catalog.jsonb_build_object('items',v_items,'issue','missing_facts',
      'reviewed',false,'published',false);
  end if;
  for v_index in 0..pg_catalog.jsonb_array_length(v_profile.document->'facts')-1 loop
    begin
      v_preview:=public.preview_common_library_place_fact(p_exchange,v_index);
      v_status:=v_preview->>'status';
      if v_status in ('ready','already_present','already_staged') then
        v_result:=public.stage_common_library_place_fact(p_exchange,v_index,v_preview->>'preview_sha256');
      else
        v_result:=null;
      end if;
      v_items:=v_items || pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
        'index',v_index,'status',v_status,'revision_id',coalesce(v_result->>'revision_id',v_result->>'existing_revision_id')));
    exception when data_exception or integrity_constraint_violation or serialization_failure then
      v_items:=v_items || pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
        'index',v_index,'status','error','sqlstate',sqlstate));
    end;
  end loop;
  return pg_catalog.jsonb_build_object('items',v_items,'reviewed',false,'published',false);
end;
$$;

create function public.search_knowledge_library_documents(p_query text, p_limit integer default 25)
returns table(document_id uuid, document_kind text, excerpt text, exchange_id uuid,
              locations text[], content_sha256 text)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_enrichment_curator(auth.uid(), 'drinking-window');
  if p_query is null or length(pg_catalog.btrim(p_query)) not between 2 and 200
     or p_limit is null or p_limit not between 1 and 100 then
    raise exception using errcode='22023', message='Enter a search of 2 to 200 characters';
  end if;
  return query
    select d.id,d.document_kind,pg_catalog.ts_headline('simple'::pg_catalog.regconfig,d.content,
      pg_catalog.plainto_tsquery('simple'::pg_catalog.regconfig,p_query)),d.exchange_id,
      array(select l.location from private.knowledge_library_document_locations l
            where l.document_id=d.id order by l.location),d.content_sha256
    from private.knowledge_library_documents d
    where pg_catalog.to_tsvector('simple'::pg_catalog.regconfig,d.content) @@
      pg_catalog.plainto_tsquery('simple'::pg_catalog.regconfig,p_query)
    order by d.submitted_at desc,d.id limit p_limit;
end;
$$;
revoke all on function public.import_knowledge_library_document(text,text,text),
  public.preview_knowledge_library_documents(jsonb),
  public.search_knowledge_library_documents(text,integer),
  public.prepare_knowledge_library_profile_facts(uuid) from public,anon,authenticated,powersync_role;
grant execute on function public.import_knowledge_library_document(text,text,text),
  public.preview_knowledge_library_documents(jsonb),
  public.search_knowledge_library_documents(text,integer),
  public.prepare_knowledge_library_profile_facts(uuid) to authenticated;
commit;
