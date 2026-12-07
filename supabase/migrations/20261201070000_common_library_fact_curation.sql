begin;

-- Stable request keys make retries safe without retaining JSON as knowledge.
create table private.common_library_fact_requests (
  request_id uuid primary key,
  requested_by uuid not null references auth.users(id),
  revision_id uuid not null unique references public.common_library_fact_revisions(id),
  request_sha256 text not null check(request_sha256 ~ '^[0-9a-f]{64}$'),
  requested_at timestamptz not null default now()
);
create table private.common_library_fact_review_decisions (
  id uuid primary key default pg_catalog.gen_random_uuid(),
  revision_id uuid not null references public.common_library_fact_revisions(id),
  reviewer_id uuid not null references auth.users(id),
  content_sha256 text not null check(content_sha256 ~ '^[0-9a-f]{64}$'),
  reason text not null check(length(pg_catalog.btrim(reason)) between 10 and 2000),
  reviewed_at timestamptz not null default now()
);
revoke all on private.common_library_fact_requests,private.common_library_fact_review_decisions
 from public,anon,authenticated,powersync_role,service_role;
create trigger common_library_fact_requests_immutable before update or delete on private.common_library_fact_requests
 for each row execute function private.reject_drinking_window_shadow_update();
create trigger common_library_fact_decisions_immutable before update or delete on private.common_library_fact_review_decisions
 for each row execute function private.reject_drinking_window_shadow_update();

-- This helper runs only inside typed wrappers. A retry can reuse a request
-- only for the same curator and exact parameters; it never creates duplicates.
create function private.prepare_common_library_fact_root(
 p_request_id uuid,p_request_hash text,p_subject_kind text,p_subject_id uuid,p_family text,p_origin text,
 p_first integer,p_last integer,p_color text,p_confidence numeric,p_predecessor_id uuid
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_user uuid:=auth.uid(); v_request private.common_library_fact_requests%rowtype; v_id uuid;
begin
  perform private.require_enrichment_curator(v_user,'drinking-window');
  if p_request_id is null or p_request_hash is null or p_request_hash !~ '^[0-9a-f]{64}$' then
    raise exception using errcode='22023', message='A fact request and valid fingerprint are required';
  end if;
  lock table private.common_library_fact_requests in share row exclusive mode;
  select * into v_request from private.common_library_fact_requests where request_id=p_request_id;
  if found then
    if v_request.requested_by<>v_user or v_request.request_sha256<>p_request_hash then
      raise exception using errcode='23514', message='This request already describes another fact';
    end if;
    return pg_catalog.jsonb_build_object('revision_id',v_request.revision_id,'reused',true);
  end if;
  insert into public.common_library_fact_revisions(subject_kind,wine_entity_id,place_id,fact_family,
    assertion_origin,first_vintage_year,last_vintage_year,wine_color,confidence,predecessor_id,created_by)
  values(p_subject_kind,case when p_subject_kind in ('producer','product','release','package') then p_subject_id else null end,
    case when p_subject_kind in ('region','appellation') then p_subject_id else null end,
    p_family,p_origin,p_first,p_last,p_color,p_confidence,p_predecessor_id,v_user) returning id into v_id;
  insert into private.common_library_fact_requests(request_id,requested_by,revision_id,request_sha256)
    values(p_request_id,v_user,v_id,p_request_hash);
  return pg_catalog.jsonb_build_object('revision_id',v_id,'reused',false);
end;
$$;

create function public.create_common_library_narrative_draft(
 p_request_id uuid,p_subject_kind text,p_subject_id uuid,p_origin text,p_category text,p_text text,p_language text,
 p_first integer default null,p_last integer default null,p_color text default null,p_confidence numeric default null,p_predecessor_id uuid default null
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_result jsonb; v_hash text; v_text text:=pg_catalog.btrim(p_text);
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  if p_category not in ('history','terroir','vinification','ageing','service','pairing','style')
    or p_category is null or v_text is null or length(v_text) not between 2 and 2000 then
    raise exception using errcode='22023', message='Choose a narrative type and enter its content';
  end if;
  v_hash:=pg_catalog.encode(extensions.digest(pg_catalog.convert_to(pg_catalog.jsonb_build_object(
    'family','narrative','subject_kind',p_subject_kind,'subject_id',p_subject_id,'origin',p_origin,
    'category',p_category,'text',v_text,'language',p_language,'first',p_first,'last',p_last,
    'color',p_color,'confidence',p_confidence,'predecessor',p_predecessor_id)::text,'UTF8'),'sha256'),'hex');
  v_result:=private.prepare_common_library_fact_root(p_request_id,v_hash,p_subject_kind,p_subject_id,'narrative',p_origin,
    p_first,p_last,p_color,p_confidence,p_predecessor_id);
  if not (v_result->>'reused')::boolean then
    insert into public.common_library_narrative_facts(revision_id,language,history_text,terroir_text,vinification_text,
      ageing_text,service_text,pairing_text,style_text)
    values((v_result->>'revision_id')::uuid,p_language,case when p_category='history' then v_text end,
      case when p_category='terroir' then v_text end,case when p_category='vinification' then v_text end,
      case when p_category='ageing' then v_text end,case when p_category='service' then v_text end,
      case when p_category='pairing' then v_text end,case when p_category='style' then v_text end);
  end if;
  return v_result || pg_catalog.jsonb_build_object('published',false);
end;
$$;

create function public.create_common_library_grape_draft(
 p_request_id uuid,p_subject_kind text,p_subject_id uuid,p_origin text,p_grape_name text,p_percentage numeric default null,
 p_first integer default null,p_last integer default null,p_color text default null,p_confidence numeric default null,p_predecessor_id uuid default null
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_result jsonb; v_hash text; v_name text:=pg_catalog.btrim(p_grape_name);
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  if v_name is null or length(v_name) not between 2 and 150 then raise exception using errcode='22023', message='Enter a grape name'; end if;
  v_hash:=pg_catalog.encode(extensions.digest(pg_catalog.convert_to(pg_catalog.jsonb_build_object(
    'family','grape','subject_kind',p_subject_kind,'subject_id',p_subject_id,'origin',p_origin,'name',v_name,
    'percentage',p_percentage,'first',p_first,'last',p_last,'color',p_color,'confidence',p_confidence,
    'predecessor',p_predecessor_id)::text,'UTF8'),'sha256'),'hex');
  v_result:=private.prepare_common_library_fact_root(p_request_id,v_hash,p_subject_kind,p_subject_id,'grape',p_origin,
    p_first,p_last,p_color,p_confidence,p_predecessor_id);
  if not (v_result->>'reused')::boolean then
    insert into public.common_library_grape_facts(revision_id,grape_name,percentage)
      values((v_result->>'revision_id')::uuid,v_name,p_percentage);
  end if;
  return v_result || pg_catalog.jsonb_build_object('published',false);
end;
$$;

create function public.create_common_library_structure_draft(
 p_request_id uuid,p_subject_kind text,p_subject_id uuid,p_origin text,
 p_body numeric default null,p_acidity numeric default null,p_tannin numeric default null,p_sweetness numeric default null,
 p_alcohol numeric default null,p_freshness numeric default null,p_savory numeric default null,
 p_first integer default null,p_last integer default null,p_color text default null,p_confidence numeric default null,p_predecessor_id uuid default null
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_result jsonb; v_hash text;
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  v_hash:=pg_catalog.encode(extensions.digest(pg_catalog.convert_to(pg_catalog.jsonb_build_object(
    'family','structure','subject_kind',p_subject_kind,'subject_id',p_subject_id,'origin',p_origin,
    'body',p_body,'acidity',p_acidity,'tannin',p_tannin,'sweetness',p_sweetness,'alcohol',p_alcohol,
    'freshness',p_freshness,'savory',p_savory,'first',p_first,'last',p_last,'color',p_color,
    'confidence',p_confidence,'predecessor',p_predecessor_id)::text,'UTF8'),'sha256'),'hex');
  v_result:=private.prepare_common_library_fact_root(p_request_id,v_hash,p_subject_kind,p_subject_id,'structure',p_origin,
    p_first,p_last,p_color,p_confidence,p_predecessor_id);
  if not (v_result->>'reused')::boolean then
    insert into public.common_library_structure_facts(revision_id,body,acidity,tannin,sweetness,alcohol,freshness,savory)
      values((v_result->>'revision_id')::uuid,p_body,p_acidity,p_tannin,p_sweetness,p_alcohol,p_freshness,p_savory);
  end if;
  return v_result || pg_catalog.jsonb_build_object('published',false);
end;
$$;

create function public.attach_common_library_fact_evidence(p_revision_id uuid,p_evidence_id uuid,p_role text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_status text; v_count integer;
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  if p_role is null or p_role not in ('supports','contradicts','context') then
    raise exception using errcode='22023', message='Choose a source role';
  end if;
  select review_status into v_status from public.common_library_fact_revisions where id=p_revision_id for update;
  if v_status is distinct from 'draft' then raise exception using errcode='23514', message='Choose an editable fact draft'; end if;
  if not exists(select 1 from public.enrichment_evidence where id=p_evidence_id) then
    raise exception using errcode='22023', message='Choose an existing evidence record';
  end if;
  insert into public.common_library_fact_evidence(revision_id,evidence_id,evidence_role)
    values(p_revision_id,p_evidence_id,p_role) on conflict do nothing;
  get diagnostics v_count = row_count;
  return pg_catalog.jsonb_build_object('revision_id',p_revision_id,'reused',v_count=0,'published',false);
end;
$$;

create function public.remove_common_library_fact_evidence(p_revision_id uuid,p_evidence_id uuid,p_role text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_status text; v_count integer;
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  if p_role is null or p_role not in ('supports','contradicts','context') then
    raise exception using errcode='22023', message='Choose a source role';
  end if;
  select review_status into v_status from public.common_library_fact_revisions where id=p_revision_id for update;
  if v_status is distinct from 'draft' then raise exception using errcode='23514', message='Choose an editable fact draft'; end if;
  delete from public.common_library_fact_evidence where revision_id=p_revision_id and evidence_id=p_evidence_id and evidence_role=p_role;
  get diagnostics v_count = row_count;
  return pg_catalog.jsonb_build_object('revision_id',p_revision_id,'removed',v_count=1,'published',false);
end;
$$;

-- Show only already reviewed, reusable pointers scoped to this canonical
-- subject. The API does not expose household research or fetch web content.
create function public.list_common_library_fact_sources(p_revision_id uuid,p_query text default '',p_limit integer default 30,p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_fact public.common_library_fact_revisions%rowtype; v_items jsonb; v_total bigint; v_query text;
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  if p_limit is null or p_limit not between 1 and 100 or p_offset is null or p_offset not between 0 and 100000
    or length(coalesce(p_query,''))>100 then raise exception using errcode='22023', message='Choose a valid source search'; end if;
  select * into v_fact from public.common_library_fact_revisions where id=p_revision_id;
  if not found then raise exception using errcode='22023', message='Choose an existing common fact'; end if;
  v_query:=private.normalize_wine_reference_text(coalesce(p_query,''));
  with candidates as materialized (
    select e.id,e.source_record_url,src.source_name from public.enrichment_evidence e
    join public.enrichment_sources src on src.id=e.source_id
    join public.enrichment_source_policies policy on policy.id=e.source_policy_id and policy.source_id=e.source_id
    where e.review_status='reviewed' and policy.status='reviewed' and policy.normalized_storage_right='allowed'
      and policy.cross_household_reuse_right='allowed' and policy.display_right='allowed'
      and policy.effective_from<=current_date and (policy.effective_to is null or policy.effective_to>=current_date)
      and (e.wine_color is null or e.wine_color=v_fact.wine_color)
      and ((v_fact.subject_kind='producer' and e.scope_level='producer' and e.producer_id=v_fact.wine_entity_id)
        or (v_fact.subject_kind='product' and e.scope_level='product' and e.product_id=v_fact.wine_entity_id)
        or (v_fact.subject_kind='release' and e.scope_level='release' and e.release_id=v_fact.wine_entity_id)
        or (v_fact.subject_kind='package' and e.scope_level='package' and e.package_id=v_fact.wine_entity_id)
        or (v_fact.subject_kind in ('region','appellation') and e.scope_level in ('place','vintage')
          and e.place_id=v_fact.place_id and (e.vintage_year is null
            or (v_fact.first_vintage_year=e.vintage_year and v_fact.last_vintage_year=e.vintage_year))))
      and (v_query='' or strpos(private.normalize_wine_reference_text(src.source_name),v_query)>0)
  ), page as (select * from candidates order by source_name,id limit p_limit offset p_offset)
  select (select count(*) from candidates),coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
    'id',id,'name',source_name,'url',source_record_url) order by source_name,id) from page),'[]'::jsonb) into v_total,v_items;
  return pg_catalog.jsonb_build_object('items',v_items,'has_more',p_offset+pg_catalog.jsonb_array_length(v_items)<v_total);
end;
$$;

-- The fingerprint includes the typed content, source links, source policies
-- and metadata. No decision survives a source, rights or content change.
create function private.common_library_fact_review_fingerprint(p_revision_id uuid)
returns text language sql stable security definer set search_path = '' as $$
 select pg_catalog.encode(extensions.digest(pg_catalog.convert_to(pg_catalog.jsonb_build_object(
  'fact',pg_catalog.to_jsonb(r)-'review_status'-'reviewed_by'-'reviewed_at'-'review_reason',
  'narrative',pg_catalog.to_jsonb(n),'grape',pg_catalog.to_jsonb(g),'structure',pg_catalog.to_jsonb(s),
  'sources',coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
    'link',pg_catalog.to_jsonb(l),'evidence',pg_catalog.to_jsonb(e),'source',pg_catalog.to_jsonb(src),'policy',pg_catalog.to_jsonb(p))
    order by l.evidence_id,l.evidence_role) from public.common_library_fact_evidence l
    join public.enrichment_evidence e on e.id=l.evidence_id
    join public.enrichment_sources src on src.id=e.source_id
    join public.enrichment_source_policies p on p.id=e.source_policy_id and p.source_id=e.source_id
    where l.revision_id=r.id),'[]'::jsonb))::text,'UTF8'),'sha256'),'hex')
 from public.common_library_fact_revisions r
 left join public.common_library_narrative_facts n on n.revision_id=r.id
 left join public.common_library_grape_facts g on g.revision_id=r.id
 left join public.common_library_structure_facts s on s.revision_id=r.id
 where r.id=p_revision_id
$$;

create function public.get_common_library_fact_review(p_revision_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_status text; v_hash text;
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  select review_status into v_status from public.common_library_fact_revisions where id=p_revision_id;
  if not found then raise exception using errcode='22023', message='Choose an existing common fact'; end if;
  v_hash:=private.common_library_fact_review_fingerprint(p_revision_id);
  return pg_catalog.jsonb_build_object('revision_id',p_revision_id,'status',v_status,'content_sha256',v_hash);
end;
$$;

create function public.review_common_library_fact(p_revision_id uuid,p_expected_sha256 text,p_reason text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_user uuid:=auth.uid(); v_status text; v_current text; v_decision private.common_library_fact_review_decisions%rowtype;
begin
  perform private.require_enrichment_curator(v_user,'drinking-window');
  if p_reason is null or length(pg_catalog.btrim(p_reason)) not between 10 and 2000 then
    raise exception using errcode='22023', message='Explain the review decision';
  end if;
  lock table public.common_library_fact_revisions,public.common_library_narrative_facts,public.common_library_grape_facts,
    public.common_library_structure_facts,public.common_library_fact_evidence,public.enrichment_evidence,
    public.enrichment_sources,public.enrichment_source_policies,public.enrichment_curator_eligibilities in share row exclusive mode;
  perform private.require_enrichment_curator(v_user,'drinking-window');
  select review_status into v_status from public.common_library_fact_revisions where id=p_revision_id for update;
  if not found then raise exception using errcode='22023', message='Choose an existing common fact'; end if;
  v_current:=private.common_library_fact_review_fingerprint(p_revision_id);
  if p_expected_sha256 is null or p_expected_sha256 is distinct from v_current then
    raise exception using errcode='40001', message='The fact or its sources changed; review again';
  end if;
  if v_status='reviewed' then
    select * into v_decision from private.common_library_fact_review_decisions where revision_id=p_revision_id
      and reviewer_id=v_user and content_sha256=v_current and reason=pg_catalog.btrim(p_reason) order by reviewed_at desc limit 1;
    if not found then raise exception using errcode='23514', message='This fact was already reviewed'; end if;
    return pg_catalog.jsonb_build_object('revision_id',p_revision_id,'reviewed',true,'published',false,'reused',true);
  end if;
  if v_status<>'draft' then raise exception using errcode='23514', message='Choose an editable fact draft'; end if;
  update public.common_library_fact_revisions set review_status='reviewed',reviewed_by=v_user,reviewed_at=now(),
    review_reason=pg_catalog.btrim(p_reason) where id=p_revision_id;
  insert into private.common_library_fact_review_decisions(revision_id,reviewer_id,content_sha256,reason)
    values(p_revision_id,v_user,v_current,pg_catalog.btrim(p_reason));
  return pg_catalog.jsonb_build_object('revision_id',p_revision_id,'reviewed',true,'published',false,'reused',false);
end;
$$;

revoke all on function private.prepare_common_library_fact_root(uuid,text,text,uuid,text,text,integer,integer,text,numeric,uuid)
 from public,anon,authenticated,powersync_role,service_role;
revoke all on function private.common_library_fact_review_fingerprint(uuid) from public,anon,authenticated,powersync_role,service_role;
revoke all on function public.create_common_library_narrative_draft(uuid,text,uuid,text,text,text,text,integer,integer,text,numeric,uuid),
 public.create_common_library_grape_draft(uuid,text,uuid,text,text,numeric,integer,integer,text,numeric,uuid),
 public.create_common_library_structure_draft(uuid,text,uuid,text,numeric,numeric,numeric,numeric,numeric,numeric,numeric,integer,integer,text,numeric,uuid),
 public.attach_common_library_fact_evidence(uuid,uuid,text),public.remove_common_library_fact_evidence(uuid,uuid,text),
 public.list_common_library_fact_sources(uuid,text,integer,integer),public.get_common_library_fact_review(uuid),
 public.review_common_library_fact(uuid,text,text) from public,anon,authenticated,powersync_role,service_role;
grant execute on function public.create_common_library_narrative_draft(uuid,text,uuid,text,text,text,text,integer,integer,text,numeric,uuid),
 public.create_common_library_grape_draft(uuid,text,uuid,text,text,numeric,integer,integer,text,numeric,uuid),
 public.create_common_library_structure_draft(uuid,text,uuid,text,numeric,numeric,numeric,numeric,numeric,numeric,numeric,integer,integer,text,numeric,uuid),
 public.attach_common_library_fact_evidence(uuid,uuid,text),public.remove_common_library_fact_evidence(uuid,uuid,text),
 public.list_common_library_fact_sources(uuid,text,integer,integer),public.get_common_library_fact_review(uuid),
 public.review_common_library_fact(uuid,text,text)
 to authenticated;

commit;
