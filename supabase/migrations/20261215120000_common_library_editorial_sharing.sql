begin;

-- Sharing an owned editorial contribution is not a review of its sources.
-- Bind the curator's collective attestation to the exact immutable revision
-- and the imported profile from which it was prepared. Raw documents remain private.
create table private.common_library_owned_editorial_profiles (
  exchange_id uuid primary key references private.drinking_window_profile_exchanges(id),
  document_sha256 text not null check (document_sha256 ~ '^[0-9a-f]{64}$'),
  authorized_by uuid not null references auth.users(id),
  authorized_at timestamptz not null default now()
);
revoke all on private.common_library_owned_editorial_profiles from public,anon,authenticated,powersync_role,service_role;
create table private.common_library_editorial_shares (
  revision_id uuid not null references public.common_library_fact_revisions(id),
  exchange_id uuid not null references private.drinking_window_profile_exchanges(id),
  content_sha256 text not null check (content_sha256 ~ '^[0-9a-f]{64}$'),
  authorized_by uuid not null references auth.users(id),
  authorized_at timestamptz not null default now(),
  primary key(revision_id,exchange_id)
);
revoke all on private.common_library_editorial_shares from public,anon,authenticated,powersync_role,service_role;

-- Bind every shared estimate to the exact existing reference row as well as
-- the imported profile. Editing a draft must not silently change shared advice.
create table private.common_library_editorial_window_shares (
  reference_row_id uuid not null references public.drinking_window_reference_rows(id),
  exchange_id uuid not null references private.drinking_window_profile_exchanges(id),
  content_sha256 text not null check (content_sha256 ~ '^[0-9a-f]{64}$'),
  authorized_by uuid not null references auth.users(id),
  authorized_at timestamptz not null default now(),
  primary key(reference_row_id,exchange_id)
);
revoke all on private.common_library_editorial_window_shares from public,anon,authenticated,powersync_role,service_role;

-- A single unpublished working version lets the existing reference-row and
-- applicability machinery hold collectively authorized estimates. It is not
-- an independently published library and cannot be published as a version.
create table private.common_library_editorial_workspace (
  singleton boolean primary key default true check(singleton),
  version_id uuid not null unique references public.drinking_window_reference_versions(id)
);
revoke all on private.common_library_editorial_workspace from public,anon,authenticated,powersync_role,service_role;

create function private.common_library_editorial_workspace_id()
returns uuid language plpgsql volatile security definer set search_path = '' as $$
declare v_version uuid; v_number integer;
begin
  lock table private.common_library_editorial_workspace,public.drinking_window_reference_versions in share row exclusive mode;
  select version_id into v_version from private.common_library_editorial_workspace where singleton;
  if v_version is null then
    select coalesce(max(version_number),0)+1 into v_number from public.drinking_window_reference_versions;
    insert into public.drinking_window_reference_versions(version_number,status) values(v_number,'draft') returning id into v_version;
    insert into private.common_library_editorial_workspace(singleton,version_id) values(true,v_version);
  elsif not exists(select 1 from public.drinking_window_reference_versions where id=v_version and status='draft') then
    raise exception using errcode='23514', message='The editorial working version is not available';
  end if;
  return v_version;
end;
$$;
revoke all on function private.common_library_editorial_workspace_id() from public,anon,authenticated,powersync_role,service_role;

create function private.guard_common_library_editorial_workspace_publication()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status<>'draft' and exists(select 1 from private.common_library_editorial_workspace where version_id=old.id) then
    raise exception using errcode='23514', message='Editorial working estimates cannot be published as a reference version';
  end if;
  return new;
end;
$$;
revoke all on function private.guard_common_library_editorial_workspace_publication() from public,anon,authenticated,powersync_role,service_role;
create trigger common_library_editorial_workspace_publication_guard before update of status
  on public.drinking_window_reference_versions for each row execute function private.guard_common_library_editorial_workspace_publication();

create function private.common_library_editorial_window_fingerprint(p_row uuid)
returns text language sql stable set search_path = '' as $$
  select pg_catalog.encode(extensions.digest(pg_catalog.convert_to(jsonb_build_object(
    'row',to_jsonb(r),
    'group',(select to_jsonb(g) from public.drinking_window_ageing_groups g
      where g.id=r.ageing_group_id and g.version_id=r.version_id),
    'memberships',coalesce((select jsonb_agg(to_jsonb(m) order by m.id)
      from public.drinking_window_ageing_group_memberships m
      where m.group_id=r.ageing_group_id and m.version_id=r.version_id),'[]'::jsonb))::text,'UTF8'),'sha256'),'hex')
  from public.drinking_window_reference_rows r where r.id=p_row;
$$;
revoke all on function private.common_library_editorial_window_fingerprint(uuid) from public,anon,authenticated,powersync_role,service_role;

create function public.share_owned_editorial_profiles(p_exchanges uuid[],p_confirmed boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_count integer; v_window_count integer; v_profile record; v_cuvee jsonb; v_field text;
  v_index integer; v_preview jsonb; v_mapping jsonb; v_prepared integer:=0; v_skipped integer:=0;
  v_workspace uuid; v_item jsonb; v_original jsonb; v_original_count integer; v_row uuid; v_windows_prepared integer:=0;
  v_profile_windows integer;
  v_group jsonb; v_member jsonb; v_window jsonb; v_group_id uuid; v_group_rows integer;
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  if p_confirmed is distinct from true or p_exchanges is null or cardinality(p_exchanges) not between 1 and 500
    or array_position(p_exchanges,null) is not null then
    raise exception using errcode='22023', message='Confirm ownership of selected editorial profiles';
  end if;
  if exists(select 1 from unnest(p_exchanges) id where not exists(
    select 1 from private.drinking_window_profile_exchanges p where p.id=id)) then
    raise exception using errcode='22023', message='Unknown editorial profile';
  end if;
  -- Acquire the version lock before fact-staging locks, matching the existing
  -- publication lock order and preventing a cross-workflow deadlock.
  if exists(select 1 from private.drinking_window_profile_exchanges p where p.id=any(p_exchanges)
    and ((p.profile_kind='producer' and jsonb_typeof(p.document->'exact_release_calibrations')='array'
          and jsonb_array_length(p.document->'exact_release_calibrations')>0)
      or (p.profile_kind in ('region','appellation') and jsonb_typeof(p.document->'ageing_groups')='array'
          and jsonb_array_length(p.document->'ageing_groups')>0))) then
    v_workspace:=private.common_library_editorial_workspace_id();
  end if;
  -- Prepare directly usable cuvée facts using the existing canonical mapping,
  -- conflict checks and idempotent staging APIs. Unmatched or conflicting
  -- material stays private; this never creates a review or a source approval.
  for v_profile in select id,document from private.drinking_window_profile_exchanges
      where id=any(p_exchanges) and profile_kind='producer' loop
    begin
      v_mapping:=public.get_reviewed_profile_identity_mappings(v_profile.id);
    exception when data_exception or integrity_constraint_violation or serialization_failure then
      v_mapping:='{}'::jsonb;
    end;
    for v_cuvee in select value from jsonb_array_elements(case
        when jsonb_typeof(v_profile.document->'cuvees')='array' then v_profile.document->'cuvees' else '[]'::jsonb end) loop
      foreach v_field in array array['grape','site_description','style_summary'] loop
        if nullif(btrim(v_cuvee->>v_field),'') is null then continue; end if;
        if v_mapping->>'producer_id' is null or coalesce((v_mapping->>'identity_conflict')::boolean,false)
            or v_mapping#>>array['cuvees',v_cuvee->>'id'] is null then
          v_skipped:=v_skipped+1; continue;
        end if;
        begin
          v_preview:=public.preview_common_library_cuvee_fact(v_profile.id,v_cuvee->>'id',v_field);
          if v_preview->>'status' in ('ready','already_present','already_staged') then
            perform public.stage_common_library_cuvee_fact(v_profile.id,v_cuvee->>'id',v_field,v_preview->>'preview_sha256');
            if v_preview->>'status'='ready' then v_prepared:=v_prepared+1; end if;
          else v_skipped:=v_skipped+1; end if;
        exception when data_exception or integrity_constraint_violation or serialization_failure then
          v_skipped:=v_skipped+1;
        end;
      end loop;
    end loop;
    for v_index in select (ordinality-1)::integer from jsonb_array_elements(case
        when jsonb_typeof(v_profile.document->'structure_profiles')='array' then v_profile.document->'structure_profiles' else '[]'::jsonb end)
        with ordinality loop
      if v_mapping->>'producer_id' is null or coalesce((v_mapping->>'identity_conflict')::boolean,false)
          or v_mapping#>>array['cuvees',v_profile.document->'structure_profiles'->v_index->>'cuvee_id'] is null then
        v_skipped:=v_skipped+1; continue;
      end if;
      begin
        v_preview:=public.preview_common_library_cuvee_structure(v_profile.id,v_index);
        if v_preview->>'status' in ('ready','already_present','already_staged') then
          perform public.stage_common_library_cuvee_structure(v_profile.id,v_index,v_preview->>'preview_sha256');
          if v_preview->>'status'='ready' then v_prepared:=v_prepared+1; end if;
        else v_skipped:=v_skipped+1; end if;
      exception when data_exception or integrity_constraint_violation or serialization_failure then
        v_skipped:=v_skipped+1;
      end;
    end loop;
    if jsonb_typeof(v_profile.document->'exact_release_calibrations')='array'
        and jsonb_array_length(v_profile.document->'exact_release_calibrations')>0
        and not coalesce((v_mapping->>'identity_conflict')::boolean,false) then
      v_profile_windows:=0;
      begin
      v_workspace:=private.common_library_editorial_workspace_id();
      v_preview:=public.preview_drinking_window_profile_exchange(v_profile.id,v_workspace,v_mapping);
      for v_item in select value from jsonb_array_elements(v_preview->'rows') loop
        if v_item->>'status' not in ('ready','unchanged') then v_skipped:=v_skipped+1; continue; end if;
        select count(*),min(value::text)::jsonb into v_original_count,v_original
        from jsonb_array_elements(v_profile.document->'exact_release_calibrations')
        where coalesce(value->>'cuvee_id','?') || ' · ' || coalesce(value->>'vintage','?') || ' · '
          || coalesce(value->>'format_ml','?') || ' ml'=v_item->>'key';
        if v_original_count<>1 or v_original#>>'{proposal,date_origin}' is distinct from 'curator_model_estimate_not_source_fact'
          or v_original#>>'{release_existence,status}' is distinct from 'confirmed_by_named_vintage_source' then
          v_skipped:=v_skipped+1; continue;
        end if;
        if v_item->>'status'='ready' then
          insert into public.drinking_window_reference_rows(version_id,scope,producer_id,product_id,release_id,
            appellation_id,region_id,wine_color,vintage_year,format_ml,all_at_scope,
            first_trial_year,best_start_year,best_end_year,rationale)
          values(v_workspace,'release',(v_item->>'producer_id')::uuid,(v_item->>'product_id')::uuid,
            (v_item->>'release_id')::uuid,(v_item->>'appellation_id')::uuid,(v_item->>'region_id')::uuid,
            v_item->>'color',(v_item->>'vintage')::integer,(v_item->>'format_ml')::integer,true,
            (v_item->>'first_trial_year')::integer,(v_item->>'best_start_year')::integer,
            (v_item->>'best_end_year')::integer,btrim(v_item->>'rationale')) returning id into v_row;
          v_profile_windows:=v_profile_windows+1;
        else v_row:=(v_item->>'existing_row_id')::uuid; end if;
        insert into private.drinking_window_profile_exchange_links(exchange_id,version_id,reference_row_id,source_key,approved_by)
          values(v_profile.id,v_workspace,v_row,v_item->>'key',auth.uid()) on conflict do nothing;
      end loop;
      v_windows_prepared:=v_windows_prepared+v_profile_windows;
      exception when data_exception or integrity_constraint_violation or serialization_failure then
        v_skipped:=v_skipped+1;
      end;
    end if;
  end loop;
  -- Place profiles retain their explicit ageing-group memberships. Never
  -- widen a group to an entire appellation or region, and never manufacture
  -- source reviews or approval decisions while staging their windows.
  for v_profile in select id,document,profile_kind from private.drinking_window_profile_exchanges
      where id=any(p_exchanges) and profile_kind in ('appellation','region') loop
    if jsonb_typeof(v_profile.document->'ageing_groups')<>'array'
       or jsonb_array_length(v_profile.document->'ageing_groups')=0 then continue; end if;
    begin
      v_workspace:=private.common_library_editorial_workspace_id();
      v_preview:=public.preview_drinking_window_place_profile_exchange(v_profile.id,v_workspace);
      for v_group in select value from jsonb_array_elements(v_preview->'groups') loop
        if v_group->>'status'='unchanged' then continue; end if;
        if v_group->>'status'<>'ready' then v_skipped:=v_skipped+1; continue; end if;
        v_group_rows:=0;
        begin
          v_group_id:=public.create_drinking_window_ageing_group(v_workspace,v_profile.profile_kind,
            (v_group->>'region_id')::uuid,(v_group->>'appellation_id')::uuid,null,
            v_group->>'color',v_group->>'name',v_group->>'definition');
          for v_member in select value from jsonb_array_elements(v_group->'members') loop
            perform public.add_drinking_window_group_membership(v_group_id,v_member->>'kind',
              (v_member->>'target_id')::uuid,(v_member->>'place_id')::uuid,
              nullif(v_member->>'first_vintage','')::integer,nullif(v_member->>'last_vintage','')::integer,
              v_member->>'rationale');
          end loop;
          for v_window in select value from jsonb_array_elements(v_group->'windows') loop
            v_row:=public.add_drinking_window_group_year(v_group_id,(v_window->>'vintage')::integer,
              (v_window->>'first_trial_year')::integer,(v_window->>'best_start_year')::integer,
              (v_window->>'best_end_year')::integer,v_window->>'rationale');
            insert into private.drinking_window_profile_exchange_links(exchange_id,version_id,reference_row_id,source_key,approved_by)
              values(v_profile.id,v_workspace,v_row,(v_group->>'key')||':'||(v_window->>'vintage'),auth.uid());
            v_group_rows:=v_group_rows+1;
          end loop;
          insert into private.drinking_window_profile_group_links(exchange_id,version_id,group_id,group_key,approved_by)
            values(v_profile.id,v_workspace,v_group_id,v_group->>'key',auth.uid());
          v_windows_prepared:=v_windows_prepared+v_group_rows;
        exception when data_exception or integrity_constraint_violation or serialization_failure then
          v_skipped:=v_skipped+1;
        end;
      end loop;
    exception when data_exception or integrity_constraint_violation or serialization_failure then
      v_skipped:=v_skipped+1;
    end;
  end loop;
  insert into private.common_library_owned_editorial_profiles(exchange_id,document_sha256,authorized_by)
    select p.id,p.document_sha256,auth.uid() from private.drinking_window_profile_exchanges p
    where p.id=any(p_exchanges) on conflict do nothing;
  with imports as (
    select exchange_id,revision_id from private.common_library_place_fact_imports where exchange_id=any(p_exchanges)
    union select exchange_id,revision_id from private.common_library_producer_style_imports where exchange_id=any(p_exchanges)
    union select exchange_id,revision_id from private.common_library_cuvee_fact_imports where exchange_id=any(p_exchanges)
    union select exchange_id,revision_id from private.common_library_cuvee_structure_imports where exchange_id=any(p_exchanges)
  ), inserted as (
    insert into private.common_library_editorial_shares(revision_id,exchange_id,content_sha256,authorized_by)
    select i.revision_id,i.exchange_id,private.common_library_fact_review_fingerprint(i.revision_id),auth.uid()
    from imports i join public.common_library_fact_revisions r on r.id=i.revision_id
    where r.assertion_origin in ('editorial_estimate','recommendation') and r.review_status<>'rejected'
    on conflict do nothing returning 1
  ) select count(*) into v_count from inserted;
  with inserted as (
    insert into private.common_library_editorial_window_shares(reference_row_id,exchange_id,content_sha256,authorized_by)
    select l.reference_row_id,l.exchange_id,private.common_library_editorial_window_fingerprint(l.reference_row_id),auth.uid()
    from private.drinking_window_profile_exchange_links l
    where l.exchange_id=any(p_exchanges)
    on conflict do nothing returning 1
  ) select count(*) into v_window_count from inserted;
  return jsonb_build_object('shared',v_count,'shared_windows',v_window_count,'prepared',v_prepared,
    'prepared_windows',v_windows_prepared,'skipped',v_skipped,
    'sources_reviewed',false,'documents_exposed',false);
end;
$$;
revoke all on function public.share_owned_editorial_profiles(uuid[],boolean) from public,anon,authenticated,powersync_role;
grant execute on function public.share_owned_editorial_profiles(uuid[],boolean) to authenticated;

-- Batch authorization by immutable archived content hash does not re-import
-- documents or require a per-profile review. The caller attests ownership of
-- the selected contributions, never of third-party source documents.
create function public.preview_owned_editorial_documents(p_hashes text[])
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  if p_hashes is null or cardinality(p_hashes) not between 1 and 500 or array_position(p_hashes,null) is not null
    or exists(select 1 from unnest(p_hashes) h where h !~ '^[0-9a-f]{64}$') then
    raise exception using errcode='22023', message='Choose archived document fingerprints';
  end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('sha256',h,
    'has_profile',exists(select 1 from private.knowledge_library_documents d
      where d.content_sha256=h and d.exchange_id is not null),
    'shared',exists(select 1 from private.knowledge_library_documents d
      join private.common_library_owned_editorial_profiles s on s.exchange_id=d.exchange_id
      where d.content_sha256=h)) order by h),'[]'::jsonb) from (select distinct unnest(p_hashes) h) i);
end;
$$;
revoke all on function public.preview_owned_editorial_documents(text[]) from public,anon,authenticated,powersync_role;
grant execute on function public.preview_owned_editorial_documents(text[]) to authenticated;

create function public.share_owned_editorial_documents(p_hashes text[],p_confirmed boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_exchanges uuid[];
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  if p_confirmed is distinct from true or p_hashes is null or cardinality(p_hashes) not between 1 and 500
    or array_position(p_hashes,null) is not null
    or exists(select 1 from unnest(p_hashes) h where h !~ '^[0-9a-f]{64}$') then
    raise exception using errcode='22023', message='Confirm ownership of selected editorial documents';
  end if;
  if exists(select 1 from unnest(p_hashes) h where not exists(
    select 1 from private.knowledge_library_documents d where d.content_sha256=h and d.exchange_id is not null)) then
    raise exception using errcode='22023', message='An archived editorial profile was not found';
  end if;
  select array_agg(distinct d.exchange_id order by d.exchange_id) into v_exchanges
  from private.knowledge_library_documents d where d.content_sha256=any(p_hashes) and d.exchange_id is not null;
  return public.share_owned_editorial_profiles(v_exchanges,true);
end;
$$;
revoke all on function public.share_owned_editorial_documents(text[],boolean) from public,anon,authenticated,powersync_role;
grant execute on function public.share_owned_editorial_documents(text[],boolean) to authenticated;

create function public.get_shared_editorial_facts(p_kind text,p_subject_id uuid,p_limit integer default 50,p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_items jsonb; v_total bigint;
begin
  if auth.uid() is null then raise exception using errcode='42501', message='Sign in to read the common library'; end if;
  if p_kind is null or p_kind not in ('producer','product','release','package','appellation','region') or p_subject_id is null
    or p_limit is null or p_limit not between 1 and 100 or p_offset is null or p_offset not between 0 and 100000 then
    raise exception using errcode='22023', message='Choose a valid common subject'; end if;
  with eligible as materialized (
    select distinct r.* from public.common_library_fact_revisions r
    join private.common_library_editorial_shares s on s.revision_id=r.id
      and s.content_sha256=private.common_library_fact_review_fingerprint(r.id)
    where r.subject_kind=p_kind and coalesce(r.wine_entity_id,r.place_id)=p_subject_id
      and r.review_status<>'rejected' and r.assertion_origin in ('editorial_estimate','recommendation')
      and not exists(select 1 from public.common_library_fact_revisions newer
        join private.common_library_editorial_shares newer_share on newer_share.revision_id=newer.id
          and newer_share.content_sha256=private.common_library_fact_review_fingerprint(newer.id)
        where newer.predecessor_id=r.id and newer.review_status<>'rejected')
  ), page as (select * from eligible order by created_at desc,id limit p_limit offset p_offset)
  select (select count(*) from eligible),coalesce((select jsonb_agg(jsonb_build_object(
    'id',r.id,'family',r.fact_family,'origin',r.assertion_origin,'status','editorial',
    'published',false,'predecessor_id',r.predecessor_id,'first_vintage_year',r.first_vintage_year,
    'last_vintage_year',r.last_vintage_year,'wine_color',r.wine_color,'confidence',r.confidence,
    'narrative',case when n.revision_id is not null then jsonb_build_object('language',n.language,
      'history',n.history_text,'terroir',n.terroir_text,'vinification',n.vinification_text,'ageing',n.ageing_text,
      'service',n.service_text,'pairing',n.pairing_text,'style',n.style_text) else null end,
    'grape',case when g.revision_id is not null then jsonb_build_object('name',g.grape_name,'percentage',g.percentage) else null end,
    'structure',case when s.revision_id is not null then jsonb_build_object('body',s.body,'acidity',s.acidity,
      'tannin',s.tannin,'sweetness',s.sweetness,'alcohol',s.alcohol,'freshness',s.freshness,'savory',s.savory,
      'concentration',sd.concentration,'interpretation',sd.interpretation,'model_confidence',sd.model_confidence,
      'aromas',coalesce((select jsonb_agg(a.aroma_name order by a.position) from public.common_library_structure_aromas a
        where a.revision_id=s.revision_id),'[]'::jsonb)) else null end,
    'sources',coalesce((select jsonb_agg(jsonb_build_object(
      'name','Profil éditorial : '||p.profile_name||' · '||left(p.document_sha256,12),
      'url',null,'role','context','review_status','unreviewed','reuse_right','owned_editorial') order by p.id)
      from private.common_library_editorial_shares share
      join private.drinking_window_profile_exchanges p on p.id=share.exchange_id
      where share.revision_id=r.id and share.content_sha256=private.common_library_fact_review_fingerprint(r.id)),'[]'::jsonb)) order by r.created_at desc,r.id) from page r
    left join public.common_library_narrative_facts n on n.revision_id=r.id
    left join public.common_library_grape_facts g on g.revision_id=r.id
    left join public.common_library_structure_facts s on s.revision_id=r.id
    left join public.common_library_structure_details sd on sd.revision_id=r.id),'[]'::jsonb) into v_total,v_items;
  return jsonb_build_object('items',v_items,'has_more',p_offset+jsonb_array_length(v_items)<v_total);
end;
$$;
revoke all on function public.get_shared_editorial_facts(text,uuid,integer,integer) from public,anon,authenticated,powersync_role;
grant execute on function public.get_shared_editorial_facts(text,uuid,integer,integer) to authenticated;

-- Reuse the canonical name/alias registry for all wine inputs, including
-- existing cellar rows and future imports. A confirmed link always wins;
-- an explicit but inconsistent reference is never silently replaced.
alter function private.drinking_window_wine_reference_lineage(public.wines)
  rename to drinking_window_wine_reference_lineage_before_editorial_sharing;
revoke all on function private.drinking_window_wine_reference_lineage_before_editorial_sharing(public.wines)
  from public,anon,authenticated,powersync_role,service_role;
create function private.drinking_window_wine_reference_lineage(p_wine public.wines)
returns table(producer_id uuid,product_id uuid,release_id uuid)
language plpgsql stable security definer set search_path = '' as $$
begin
  return query select l.producer_id,l.product_id,l.release_id
    from private.drinking_window_wine_reference_lineage_before_editorial_sharing(p_wine) l;
  if found or p_wine.wine_reference_id is not null or nullif(btrim(p_wine.producer),'') is null then return; end if;
  return query select case when count(distinct p.id)=1 then min(p.id::text)::uuid end,null::uuid,null::uuid
    from public.wine_reference_producers p
    where private.normalize_wine_reference_text(p.canonical_name)=private.normalize_wine_reference_text(p_wine.producer)
       or exists(select 1 from public.wine_reference_aliases a where a.entity_id=p.id and a.entity_type='producer'
         and a.normalized_value=private.normalize_wine_reference_text(p_wine.producer))
    having count(distinct p.id)=1;
end;
$$;
revoke all on function private.drinking_window_wine_reference_lineage(public.wines)
  from public,anon,authenticated,powersync_role,service_role;

-- Resolve only the caller's own wine using the existing canonical/household
-- identity logic; no document text or other household data is returned.
create function public.get_wine_editorial_identity(p_wine_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_wine public.wines%rowtype; v_context jsonb;
  v_region uuid; v_appellation uuid; v_producer uuid; v_product uuid; v_release uuid;
begin
  select * into v_wine from public.wines where id=p_wine_id and merged_into_wine_id is null;
  if not found then raise exception using errcode='22023', message='Wine was not found'; end if;
  perform private.require_household_member(v_wine.household_id);
  v_context:=private.drinking_window_wine_context(p_wine_id);
  -- The maturity resolver deliberately requires a vintage and region. Those
  -- prerequisites are not necessary for independently identified facts.
  -- Reuse the same confirmed household mappings and canonical lineage rather
  -- than guessing, and do not write an identity back to the cellar.
  if v_context ? 'wine_id' then
    -- The complete context has already performed these potentially expensive
    -- identity lookups. Reuse it instead of resolving every candidate twice.
    v_region:=(v_context->>'region_id')::uuid;
    v_appellation:=(v_context->>'appellation_id')::uuid;
    v_producer:=(v_context->>'producer_id')::uuid;
    v_product:=(v_context->>'product_id')::uuid;
    v_release:=(v_context->>'release_id')::uuid;
  else
    v_region:=private.household_resolved_region(v_wine.household_id,v_wine.area);
    if v_region is not null and nullif(btrim(v_wine.appellation),'') is not null then
      v_appellation:=private.household_resolved_appellation(v_wine.household_id,v_wine.area,v_wine.appellation);
      if v_appellation is not null and not private.drinking_window_place_contains(v_region,v_appellation) then
        v_appellation:=null;
      end if;
    end if;
    -- The shared lineage helper only infers an exact, unique canonical name
    -- or alias and never replaces an explicit or household-confirmed link.
    select producer_id,product_id,release_id into v_producer,v_product,v_release
      from private.drinking_window_wine_reference_lineage(v_wine);
  end if;
  return jsonb_build_object('status',v_context->>'status',
    'producer_id',v_producer,'product_id',v_product,'release_id',v_release,
    'region_id',v_region,'appellation_id',v_appellation,
    'producer_name',(select canonical_name from public.wine_reference_producers where id=v_producer),
    'product_name',(select canonical_name from public.wine_reference_products where id=v_product),
    'region_name',(select canonical_name from public.enrichment_places where id=v_region),
    'appellation_name',(select canonical_name from public.enrichment_places where id=v_appellation));
end;
$$;
revoke all on function public.get_wine_editorial_identity(uuid) from public,anon,authenticated,powersync_role;
grant execute on function public.get_wine_editorial_identity(uuid) to authenticated;

-- Reuse the established applicability and classification matcher. A draft row
-- only becomes eligible after the profile owner's collective rights attestation
-- and while its exact contents remain unchanged. Published references and
-- private cellar rules are handled before this fallback by the calling engine.
create function private.common_library_editorial_window_for_wine(p_wine_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_context jsonb; v_result jsonb;
begin
  v_context:=private.drinking_window_wine_context(p_wine_id);
  if v_context->>'status' not in ('ready','wine_reference_unlinked') then return null; end if;
  with versions as (
    select distinct r.version_id from private.common_library_editorial_window_shares s
    join public.drinking_window_reference_rows r on r.id=s.reference_row_id
    join public.drinking_window_reference_versions v on v.id=r.version_id
      and v.status in ('draft','active','superseded')
    where r.region_id=(v_context->>'region_id')::uuid and r.wine_color=v_context->>'wine_color'
      and r.vintage_year=(v_context->>'vintage_year')::integer
      and s.content_sha256=private.common_library_editorial_window_fingerprint(r.id)
  ), matches as (
    select m.*,case m.matched_scope when 'release' then 1 when 'producer_appellation' then 2
      when 'producer_region' then 3 when 'appellation' then 4 else 5 end priority
    from versions v cross join lateral private.drinking_window_preview_draft_match_for_wine(
      p_wine_id,v.version_id,(v_context->>'producer_id')::uuid,(v_context->>'product_id')::uuid,
      (v_context->>'release_id')::uuid,(v_context->>'appellation_id')::uuid,(v_context->>'region_id')::uuid,
      v_context->>'wine_color',(v_context->>'vintage_year')::integer) m
    where m.status='draft_match' and exists (
      select 1 from private.common_library_editorial_window_shares s
      where s.reference_row_id=m.reference_row_id
        and s.content_sha256=private.common_library_editorial_window_fingerprint(s.reference_row_id))
  ), best as (select * from matches where priority=(select min(priority) from matches))
  select case when count(distinct (first_trial_year,best_start_year,best_end_year))=1 then
    jsonb_build_object('status','editorial_estimate','matched_scope',min(matched_scope),
      'first_trial_year',min(first_trial_year),'best_start_year',min(best_start_year),
      'best_end_year',min(best_end_year),'reference_row_id',min(reference_row_id::text),
      'source','owned_editorial_profile',
      'source_profiles',(select coalesce(jsonb_agg(distinct jsonb_build_object(
        'name',p.profile_name,'document_sha256_prefix',left(p.document_sha256,12))),'[]'::jsonb)
        from best b join private.common_library_editorial_window_shares s on s.reference_row_id=b.reference_row_id
        join private.drinking_window_profile_exchanges p on p.id=s.exchange_id
        where s.content_sha256=private.common_library_editorial_window_fingerprint(b.reference_row_id))) end into v_result from best;
  return v_result;
end;
$$;
revoke all on function private.common_library_editorial_window_for_wine(uuid) from public,anon,authenticated,powersync_role,service_role;

-- Apply the existing placement policy to the selected editorial years without
-- changing holdings or the persisted legacy projection.
create function private.common_library_editorial_storage(p_wine uuid,p_first integer,p_start integer,p_end integer)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_household uuid; v_state text; v_total integer; v_aging integer; v_service integer;
  v_purpose text; v_target text; v_quantity integer:=0; v_possible boolean:=false; v_message text;
begin
  select household_id into v_household from public.wines where id=p_wine;
  v_state:=private.maturity_state_from_window(extract(year from current_date)::integer,p_first,p_start,p_end,null);
  select coalesce(sum(h.quantity),0)::integer,
    coalesce(sum(h.quantity) filter(where l.storage_purpose='aging'),0)::integer,
    coalesce(sum(h.quantity) filter(where l.storage_purpose='service'),0)::integer
  into v_total,v_aging,v_service from public.holdings h join public.locations l on l.id=h.location_id
  where h.household_id=v_household and h.wine_id=p_wine and h.quantity>0;
  if v_state='hold' then
    v_purpose:='aging'; v_target:='aging'; v_quantity:=greatest(0,v_total-v_aging);
  elsif v_state in ('assess','ready') and v_total>1 then
    v_purpose:='split-service-and-aging';
    if v_service=0 then v_target:='service'; v_quantity:=1;
    elsif v_aging=0 and v_service>1 then v_target:='aging'; v_quantity:=v_service-1; end if;
  elsif v_state in ('assess','ready') then
    v_purpose:='service'; v_target:='service'; v_quantity:=greatest(0,v_total-v_service);
  else
    v_purpose:='service-priority'; v_target:='service'; v_quantity:=greatest(0,v_total-v_service);
  end if;
  if v_quantity>0 then
    select exists(select 1 from public.locations l join public.cellars c on c.id=l.cellar_id
      where l.household_id=v_household and l.is_active and c.is_active and l.storage_purpose=v_target) into v_possible;
    v_message:=case when not v_possible then format('Classify or create an active %s location before moving %s bottle%s.',
      v_target,v_quantity,case when v_quantity=1 then '' else 's' end)
      when v_target='service' then format('Move %s bottle%s to service storage.',v_quantity,case when v_quantity=1 then '' else 's' end)
      else format('Move %s bottle%s to aging storage.',v_quantity,case when v_quantity=1 then '' else 's' end) end;
  elsif v_total=0 then v_message:='No bottles are currently in stock.';
  elsif v_purpose='aging' then v_message:='The current aging placement matches this estimate.';
  elsif v_purpose='split-service-and-aging' then v_message:='Keep one assessment bottle in service and the remaining bottles in aging storage.';
  else v_message:='The current service placement matches this estimate.'; end if;
  return jsonb_build_object('purpose',v_purpose,'message',v_message,
    'current',jsonb_build_object('total_bottles',v_total,'aging_bottles',v_aging,'service_bottles',v_service),
    'move',jsonb_build_object('needed',v_quantity>0,'possible',v_possible,'quantity',v_quantity,
      'to_purpose',v_target,'message',v_message));
end;
$$;
revoke all on function private.common_library_editorial_storage(uuid,integer,integer,integer) from public,anon,authenticated,powersync_role,service_role;

-- Serving and pairing narratives remain contextual estimates: they do not
-- fabricate a dish match, a measured trait, or a verified source. Choose the
-- most specific applicable level and preserve all statements at that level.
create function private.common_library_editorial_guidance(p_wine uuid,p_category text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_wine public.wines%rowtype; v_identity jsonb; v_result jsonb;
begin
  if p_category not in ('service','pairing') then raise exception using errcode='22023', message='Invalid guidance category'; end if;
  select * into v_wine from public.wines where id=p_wine and merged_into_wine_id is null;
  if not found then return '[]'::jsonb; end if;
  perform private.require_household_member(v_wine.household_id);
  v_identity:=public.get_wine_editorial_identity(p_wine);
  with subjects(kind,id,priority) as (values
    ('release',nullif(v_identity->>'release_id','')::uuid,1),('product',nullif(v_identity->>'product_id','')::uuid,2),
    ('producer',nullif(v_identity->>'producer_id','')::uuid,3),('appellation',nullif(v_identity->>'appellation_id','')::uuid,4),
    ('region',nullif(v_identity->>'region_id','')::uuid,5)
  ), facts as (
    select s.kind,s.priority,f.value,f.source_priority from subjects s
      cross join lateral (
        select value,0 as source_priority from jsonb_array_elements(case when s.id is null then '[]'::jsonb
          else public.get_published_common_library_facts(s.kind,s.id,100,0)->'items' end)
        union all
        select value,1 as source_priority from jsonb_array_elements(case when s.id is null then '[]'::jsonb
          else public.get_shared_editorial_facts(s.kind,s.id,100,0)->'items' end)
      ) f
    where nullif(btrim(f.value#>>array['narrative',p_category]),'') is not null
      and (f.value->>'wine_color' is null or f.value->>'wine_color'=private.canonical_enrichment_wine_color(v_wine.color))
      and (f.value->>'first_vintage_year' is null or v_wine.vintage >= (f.value->>'first_vintage_year')::integer)
      and (f.value->>'last_vintage_year' is null or v_wine.vintage <= (f.value->>'last_vintage_year')::integer)
  )
  select coalesce(jsonb_agg(jsonb_build_object('scope',kind,'text',value#>>array['narrative',p_category],
    'language',value#>>'{narrative,language}','sources',value->'sources',
    'status',case when source_priority=0 then 'published' else 'editorial_estimate' end)),'[]'::jsonb)
  into v_result from facts where source_priority=(select min(source_priority) from facts)
    and priority=(select min(priority) from facts where source_priority=(select min(source_priority) from facts));
  return v_result;
end;
$$;
revoke all on function private.common_library_editorial_guidance(uuid,text) from public,anon,authenticated,powersync_role,service_role;

-- Overlay only applicable, authorized typed structure fields on the existing
-- pairing inputs. Missing fields retain the previous model; conflicting facts
-- at the same specificity do not silently select a winner. Metadata remains
-- attached to the computed projection and participates in its fingerprint.
create function private.common_library_effective_pairing_traits(p_wine uuid,p_legacy jsonb)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_wine public.wines%rowtype; v_identity jsonb; v_result jsonb;
begin
  if jsonb_typeof(p_legacy)<>'object' then return p_legacy; end if;
  if not exists(select 1 from private.common_library_editorial_shares s
      join public.common_library_fact_revisions r on r.id=s.revision_id where r.fact_family='structure')
    and not exists(select 1 from private.common_library_fact_version_members m
      join public.drinking_window_reference_versions v on v.id=m.version_id and v.status='active'
      join public.common_library_fact_revisions r on r.id=m.revision_id where r.fact_family='structure') then
    return p_legacy;
  end if;
  select * into v_wine from public.wines where id=p_wine and merged_into_wine_id is null;
  if not found then return p_legacy; end if;
  perform private.require_household_member(v_wine.household_id);
  v_identity:=public.get_wine_editorial_identity(p_wine);
  with subjects(kind,id,priority) as (values
    ('release',nullif(v_identity->>'release_id','')::uuid,1),('product',nullif(v_identity->>'product_id','')::uuid,2),
    ('producer',nullif(v_identity->>'producer_id','')::uuid,3),('appellation',nullif(v_identity->>'appellation_id','')::uuid,4),
    ('region',nullif(v_identity->>'region_id','')::uuid,5)
  ), eligible as materialized (
    select r.id,s.kind,s.priority,
      jsonb_strip_nulls(jsonb_build_object('body',t.body,'acidity',t.acidity,'tannin',t.tannin,
        'sweetness',t.sweetness,'alcohol',t.alcohol,'freshness',t.freshness,'savory',t.savory,
        'concentration',d.concentration)) traits,
      case when exists(select 1 from private.common_library_fact_version_members m
        join public.drinking_window_reference_versions v on v.id=m.version_id and v.status='active'
        join private.common_library_fact_member_hashes h on h.version_id=m.version_id and h.revision_id=m.revision_id
        where m.revision_id=r.id and h.subject_sha256=private.common_library_fact_review_fingerprint(r.id)
          and jsonb_build_object('kind',h.profile_kind,'id',h.profile_id)=private.common_library_fact_profile(r.id)
          and private.common_library_fact_has_reusable_support(r.id)) then 0 else 1 end source_priority
    from subjects s join public.common_library_fact_revisions r on r.subject_kind=s.kind
      and coalesce(r.wine_entity_id,r.place_id)=s.id and r.fact_family='structure' and r.review_status<>'rejected'
    join public.common_library_structure_facts t on t.revision_id=r.id
    left join public.common_library_structure_details d on d.revision_id=r.id
    where (r.wine_color is null or r.wine_color=private.canonical_enrichment_wine_color(v_wine.color))
      and (r.first_vintage_year is null or v_wine.vintage>=r.first_vintage_year)
      and (r.last_vintage_year is null or v_wine.vintage<=r.last_vintage_year)
      and (exists(select 1 from private.common_library_editorial_shares sh where sh.revision_id=r.id
          and sh.content_sha256=private.common_library_fact_review_fingerprint(r.id)
          and not exists(select 1 from public.common_library_fact_revisions newer
            join private.common_library_editorial_shares ns on ns.revision_id=newer.id
              and ns.content_sha256=private.common_library_fact_review_fingerprint(newer.id)
            where newer.predecessor_id=r.id and newer.review_status<>'rejected'))
        or exists(select 1 from private.common_library_fact_version_members m
          join public.drinking_window_reference_versions v on v.id=m.version_id and v.status='active'
          join private.common_library_fact_member_hashes h on h.version_id=m.version_id and h.revision_id=m.revision_id
          where m.revision_id=r.id and h.subject_sha256=private.common_library_fact_review_fingerprint(r.id)
            and jsonb_build_object('kind',h.profile_kind,'id',h.profile_id)=private.common_library_fact_profile(r.id)
            and private.common_library_fact_has_reusable_support(r.id)))
  ), fields as (
    select e.*,f.key,f.value from eligible e cross join lateral jsonb_each(e.traits) f
  ), by_rank as (
    select key,source_priority,priority,count(distinct value) variants,min(value::text)::jsonb value
    from fields group by key,source_priority,priority
  ), winners as (
    select distinct on (key) key,source_priority,priority,value from by_rank where variants=1
    order by key,source_priority,priority
  ), relevant_conflicts as (
    select b.key,b.source_priority,b.priority from by_rank b left join winners w on w.key=b.key
    where b.variants>1 and (w.key is null or (b.source_priority,b.priority)<(w.source_priority,w.priority))
  ), contributors as (
    select distinct f.id,f.kind,f.source_priority,f.priority from fields f join winners w
      on w.key=f.key and w.source_priority=f.source_priority and w.priority=f.priority and w.value=f.value
    union
    select distinct f.id,f.kind,f.source_priority,f.priority from fields f join relevant_conflicts c
      on c.key=f.key and c.source_priority=f.source_priority and c.priority=f.priority
  )
  select case when exists(select 1 from winners) or exists(select 1 from relevant_conflicts) then
    coalesce((select jsonb_object_agg(key,value) from winners),'{}'::jsonb) || jsonb_build_object('_library',jsonb_build_object(
      'scope',(select kind from contributors order by source_priority,priority,kind limit 1),
      'status',case when exists(select 1 from contributors where source_priority=1) then 'editorial_estimate' else 'published' end,
      'revision_ids',(select jsonb_agg(distinct id order by id) from contributors),
      'conflicting_fields',coalesce((select jsonb_agg(distinct key order by key) from relevant_conflicts),'[]'::jsonb),
      'source_profiles',coalesce((select jsonb_agg(distinct p.profile_name order by p.profile_name) from contributors c
        join private.common_library_editorial_shares sh on sh.revision_id=c.id
          and sh.content_sha256=private.common_library_fact_review_fingerprint(c.id)
        join private.drinking_window_profile_exchanges p on p.id=sh.exchange_id),'[]'::jsonb))) end into v_result;
  return case when v_result is null then p_legacy else p_legacy || v_result end;
end;
$$;
revoke all on function private.common_library_effective_pairing_traits(uuid,jsonb) from public,anon,authenticated,powersync_role,service_role;

create function private.common_library_pairing_fingerprint(p_original text,p_traits jsonb)
returns text language plpgsql stable security definer set search_path = '' as $$
begin
  if not (p_traits ? '_library') then return p_original; end if;
  return encode(extensions.digest(convert_to(coalesce(p_original,'')||':'||p_traits::text,'UTF8'),'sha256'),'hex');
end;
$$;
revoke all on function private.common_library_pairing_fingerprint(text,jsonb) from public,anon,authenticated,powersync_role,service_role;

create function private.common_library_pairing_traits_complete(p_traits jsonb)
returns boolean language sql immutable set search_path = '' as $$
  select jsonb_typeof(p_traits)='object' and not exists(
    select 1 from unnest(array['body','acidity','tannin','sweetness','alcohol','freshness','savory','concentration']) k
    where jsonb_typeof(p_traits->k) is distinct from 'number');
$$;
revoke all on function private.common_library_pairing_traits_complete(jsonb) from public,anon,authenticated,powersync_role,service_role;

-- Keep the existing scoring algorithm, eligibility checks and personal
-- feedback. Substitute its input traits before *both* scoring and sorting,
-- and include the exact shared revision in the projection cache key.
do $$
declare v_definition text; v_old text; v_new text;
begin
  select pg_get_functiondef('public.get_pairing_suggestions_v1(uuid,text,jsonb,text[],text,integer)'::regprocedure) into v_definition;
  v_old:='profile.recommendation -> ''traits''';
  if (length(v_definition)-length(replace(v_definition,v_old,'')))/length(v_old)<>3 then
    raise exception 'Unexpected pairing scorer definition; refusing unsafe substitution';
  end if;
  v_definition:=replace(v_definition,v_old,'library.traits');
  v_old:='profile.input_fingerprint as profile_fingerprint';
  if position(v_old in v_definition)=0 then raise exception 'Pairing projection fingerprint hook is missing'; end if;
  v_definition:=replace(v_definition,v_old,
    'private.common_library_pairing_fingerprint(coalesce(profile.input_fingerprint, ''library-only''), library.traits) as profile_fingerprint');
  v_old:='profile.confidence as profile_confidence';
  if position(v_old in v_definition)=0 then raise exception 'Pairing confidence hook is missing'; end if;
  v_definition:=replace(v_definition,v_old,
    'case when library.traits #>> ''{_library,status}'' = ''editorial_estimate'' then least(coalesce(profile.confidence, 0.5), 0.5) else coalesce(profile.confidence, 0.6) end as profile_confidence');
  v_old:='profile.specificity,';
  if position(v_old in v_definition)=0 then raise exception 'Pairing specificity hook is missing'; end if;
  v_definition:=replace(v_definition,v_old,
    'coalesce(profile.specificity,case library.traits #>> ''{_library,scope}'' when ''release'' then ''release'' when ''product'' then ''cuvee'' when ''producer'' then ''producer-era'' when ''appellation'' then ''place'' else ''region'' end) as specificity,');
  v_old:='join public.wine_enrichment_projections profile
          on profile.household_id = p_household_id';
  if position(v_old in v_definition)=0 then raise exception 'Pairing candidate join hook is missing'; end if;
  v_definition:=replace(v_definition,v_old,'left '||v_old);
  v_old:='where cardinality(v_colors) = 0
           or profile.recommendation ->> ''wine_color'' = any(v_colors)';
  if position(v_old in v_definition)=0 then raise exception 'Pairing candidate filter hook is missing'; end if;
  v_definition:=replace(v_definition,v_old,
    'where (profile.id is not null or private.common_library_pairing_traits_complete(library.traits))
          and (cardinality(v_colors) = 0 or coalesce(profile.recommendation ->> ''wine_color'',private.canonical_enrichment_wine_color(wine.color)) = any(v_colors))');
  v_old:=') previous on true';
  if position(v_old in v_definition)=0 then raise exception 'Pairing input join hook is missing'; end if;
  v_definition:=replace(v_definition,v_old, v_old || '
        left join lateral (
          select private.common_library_effective_pairing_traits(wine.id, coalesce(profile.recommendation -> ''traits'',''{}''::jsonb)) as traits
          offset 0
        ) library on true');
  v_old:='    select count(distinct demand.wine_id)::integer into v_pending_count';
  if position(v_old in v_definition)=0 then raise exception 'Pairing candidate counts hook is missing'; end if;
  v_new:='    -- Include complete common-library profiles even without a legacy projection.
    if exists(select 1 from private.common_library_editorial_shares s join public.common_library_fact_revisions r
        on r.id=s.revision_id where r.fact_family=''structure'')
      or exists(select 1 from private.common_library_fact_version_members m
        join public.drinking_window_reference_versions v on v.id=m.version_id and v.status=''active''
        join public.common_library_fact_revisions r on r.id=m.revision_id where r.fact_family=''structure'') then
      select v_profile_count+count(*)::integer,
        v_candidate_count+count(*) filter(where cardinality(v_colors)=0 or private.canonical_enrichment_wine_color(w.color)=any(v_colors))::integer
        into v_profile_count,v_candidate_count
      from public.wines w cross join lateral (
        select private.common_library_effective_pairing_traits(w.id,''{}''::jsonb) traits offset 0
      ) library_only
      where w.household_id=p_household_id and w.merged_into_wine_id is null
        and exists(select 1 from public.holdings h where h.household_id=p_household_id and h.wine_id=w.id and h.quantity>0)
        and not exists(select 1 from public.wine_enrichment_projections p where p.household_id=p_household_id
          and p.wine_id=w.id and p.knowledge_version_id=v_version_id and p.projection_type=''pairing''
          and p.context_key=''wine-profile'' and p.status=''current'')
        and private.common_library_pairing_traits_complete(library_only.traits);
    end if;
'||v_old;
  v_definition:=replace(v_definition,v_old,v_new);
  v_old:='''profile_warnings'', coalesce(v_candidate.profile_warnings, ''[]''::jsonb)';
  if position(v_old in v_definition)=0 then raise exception 'Pairing projection provenance hook is missing'; end if;
  v_new:=v_old||', ''library_structure'', v_candidate.traits -> ''_library''';
  v_definition:=replace(v_definition,v_old,v_new);
  execute v_definition;
end;
$$;

alter function public.get_wine_maturity(uuid) rename to get_wine_maturity_before_editorial_sharing;
revoke all on function public.get_wine_maturity_before_editorial_sharing(uuid) from public,anon,authenticated,powersync_role,service_role;
create function public.get_wine_maturity(p_wine_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_result jsonb; v_editorial jsonb; v_shift integer; v_gap integer; v_window jsonb;
begin
  -- The existing reader checks household access and applies all private and
  -- approved-reference priorities before an editorial fallback is considered.
  v_result:=public.get_wine_maturity_before_editorial_sharing(p_wine_id);
  if v_result->>'effective_source' in ('manual','cellar_producer','reviewed_reference') then
    v_window:=case v_result->>'effective_source'
      when 'manual' then v_result->'override'
      when 'cellar_producer' then v_result#>'{producer_rules,selected}'
      else v_result->'reference' end;
    if v_result->>'effective_source'<>'manual' or v_result#>>'{override,storage_purpose}' is null then
      return v_result || jsonb_build_object('effective_storage',private.common_library_editorial_storage(p_wine_id,
        coalesce((v_window->>'effective_first_trial_year')::integer,(v_window->>'first_trial_year')::integer),
        coalesce((v_window->>'effective_best_start_year')::integer,(v_window->>'best_start_year')::integer),
        coalesce((v_window->>'effective_best_end_year')::integer,(v_window->>'best_end_year')::integer)));
    end if;
    return v_result;
  end if;
  if v_result->>'effective_source' not in ('model_estimate','unavailable')
      or coalesce(v_result->'reference_status','null'::jsonb)<>'null'::jsonb then return v_result; end if;
  v_editorial:=private.common_library_editorial_window_for_wine(p_wine_id);
  if v_editorial is null then return v_result; end if;
  v_shift:=coalesce((v_result#>>'{calibration,year_shift}')::integer,0);
  v_gap:=greatest(
    abs((v_editorial->>'first_trial_year')::integer-(v_result#>>'{projection,maturity,first_trial_year}')::integer),
    abs((v_editorial->>'best_start_year')::integer-(v_result#>>'{projection,maturity,best_start_year}')::integer),
    abs((v_editorial->>'best_end_year')::integer-(v_result#>>'{projection,maturity,best_end_year}')::integer));
  v_editorial:=v_editorial || jsonb_build_object('personal_year_shift',v_shift,
    'effective_first_trial_year',(v_editorial->>'first_trial_year')::integer+v_shift,
    'effective_best_start_year',(v_editorial->>'best_start_year')::integer+v_shift,
    'effective_best_end_year',(v_editorial->>'best_end_year')::integer+v_shift,
    'large_model_difference',coalesce(v_gap>=5,false));
  return v_result || jsonb_build_object('editorial_reference',v_editorial,'effective_source','editorial_estimate',
    'effective_storage',private.common_library_editorial_storage(p_wine_id,
      (v_editorial->>'effective_first_trial_year')::integer,(v_editorial->>'effective_best_start_year')::integer,
      (v_editorial->>'effective_best_end_year')::integer));
end;
$$;
revoke all on function public.get_wine_maturity(uuid) from public,anon,authenticated,powersync_role;
grant execute on function public.get_wine_maturity(uuid) to authenticated,service_role;

alter function public.get_household_maturity_overview(uuid) rename to get_household_maturity_overview_before_editorial_sharing;
revoke all on function public.get_household_maturity_overview_before_editorial_sharing(uuid) from public,anon,authenticated,powersync_role,service_role;
create function public.get_household_maturity_overview(p_household_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_rows jsonb; v_row jsonb; v_result jsonb:='[]'::jsonb; v_editorial jsonb; v_storage jsonb;
  v_shift integer; v_first integer; v_start integer; v_end integer; v_state text; v_gap integer;
begin
  v_rows:=public.get_household_maturity_overview_before_editorial_sharing(p_household_id);
  for v_row in select value from jsonb_array_elements(v_rows) loop
    if v_row->>'effective_source'='model_estimate'
       or (v_row->>'effective_source'='unavailable'
           and case when jsonb_typeof(v_row->'profile_warnings')='array'
             then jsonb_array_length(v_row->'profile_warnings')=0 else true end) then
      v_editorial:=private.common_library_editorial_window_for_wine((v_row->>'wine_id')::uuid);
      if v_editorial is not null then
        v_shift:=coalesce((v_row->>'personal_year_shift')::integer,0);
        v_first:=(v_editorial->>'first_trial_year')::integer+v_shift;
        v_start:=(v_editorial->>'best_start_year')::integer+v_shift;
        v_end:=(v_editorial->>'best_end_year')::integer+v_shift;
        v_gap:=greatest(abs(v_first-(v_row->>'first_trial_year')::integer),
          abs(v_start-(v_row->>'best_start_year')::integer),abs(v_end-(v_row->>'best_end_year')::integer));
        v_state:=private.maturity_state_from_window(extract(year from current_date)::integer,v_first,v_start,v_end,null);
        v_storage:=private.common_library_editorial_storage((v_row->>'wine_id')::uuid,v_first,v_start,v_end);
        v_row:=v_row || jsonb_build_object('effective_source','editorial_estimate',
          'first_trial_year',v_first,'best_start_year',v_start,'best_end_year',v_end,'drink_by_year',null,
          'state',v_state,'state_label',private.maturity_state_label(v_state),'urgency',private.maturity_urgency(v_state),
          'urgency_score',private.maturity_urgency_score(v_state),'headline','Shared editorial estimate',
          'is_personalized',v_shift<>0,'large_model_difference',coalesce(v_gap>=5,false),
          'storage_purpose',v_storage->>'purpose','move_needed',(v_storage#>>'{move,needed}')::boolean,
          'move_message',v_storage#>>'{move,message}');
      end if;
    end if;
    if v_row->>'effective_source' in ('manual','cellar_producer','reviewed_reference')
      and v_row->>'first_trial_year' is not null and v_row->>'best_start_year' is not null and v_row->>'best_end_year' is not null
      and (v_row->>'effective_source'<>'manual' or not exists(select 1 from public.wine_maturity_overrides o
        where o.household_id=p_household_id and o.wine_id=(v_row->>'wine_id')::uuid and o.storage_purpose is not null)) then
      v_storage:=private.common_library_editorial_storage((v_row->>'wine_id')::uuid,
        (v_row->>'first_trial_year')::integer,(v_row->>'best_start_year')::integer,(v_row->>'best_end_year')::integer);
      v_row:=v_row || jsonb_build_object('storage_purpose',v_storage->>'purpose',
        'move_needed',(v_storage#>>'{move,needed}')::boolean,'move_message',v_storage#>>'{move,message}');
    end if;
    v_result:=v_result || jsonb_build_array(v_row);
  end loop;
  return v_result;
end;
$$;
revoke all on function public.get_household_maturity_overview(uuid) from public,anon,authenticated,powersync_role;
grant execute on function public.get_household_maturity_overview(uuid) to authenticated,service_role;

alter function public.get_wine_personal_guidance(uuid) rename to get_wine_personal_guidance_before_editorial_sharing;
revoke all on function public.get_wine_personal_guidance_before_editorial_sharing(uuid) from public,anon,authenticated,powersync_role,service_role;
create function public.get_wine_personal_guidance(p_wine_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_result jsonb;
begin
  v_result:=public.get_wine_personal_guidance_before_editorial_sharing(p_wine_id);
  return v_result || jsonb_build_object('editorial_guidance',jsonb_build_object(
    'service',private.common_library_editorial_guidance(p_wine_id,'service'),
    'pairing',private.common_library_editorial_guidance(p_wine_id,'pairing')));
end;
$$;
revoke all on function public.get_wine_personal_guidance(uuid) from public,anon,authenticated,powersync_role;
grant execute on function public.get_wine_personal_guidance(uuid) to authenticated,service_role;

alter function public.get_pairing_suggestions(uuid,text,jsonb,text[],text,integer)
  rename to get_pairing_suggestions_before_editorial_sharing;
revoke all on function public.get_pairing_suggestions_before_editorial_sharing(uuid,text,jsonb,text[],text,integer)
  from public,anon,authenticated,powersync_role,service_role;
create function public.get_pairing_suggestions(p_household_id uuid,p_dish_key text,p_dish_attributes jsonb,
  p_preferred_colors text[],p_preferred_style text,p_limit integer)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_result jsonb; v_item jsonb; v_items jsonb:='[]'::jsonb; v_structure jsonb;
begin
  -- The existing scorer remains responsible for eligibility, personal
  -- preferences and ordering. Generic editorial notes are context, not a
  -- fabricated claim that they match the dish being scored.
  v_result:=public.get_pairing_suggestions_before_editorial_sharing(
    p_household_id,p_dish_key,p_dish_attributes,p_preferred_colors,p_preferred_style,p_limit);
  for v_item in select value from jsonb_array_elements(coalesce(v_result->'suggestions','[]'::jsonb)) loop
    select p.recommendation->'library_structure' into v_structure from public.wine_enrichment_projections p
      where p.id=(v_item->>'projection_id')::uuid and p.household_id=p_household_id;
    v_item:=v_item || jsonb_build_object('editorial_pairing',
      private.common_library_editorial_guidance((v_item->>'wine_id')::uuid,'pairing'),
      'library_structure',v_structure);
    v_items:=v_items || jsonb_build_array(v_item);
  end loop;
  return jsonb_set(v_result,'{suggestions}',v_items);
end;
$$;
revoke all on function public.get_pairing_suggestions(uuid,text,jsonb,text[],text,integer)
  from public,anon,authenticated,powersync_role;
grant execute on function public.get_pairing_suggestions(uuid,text,jsonb,text[],text,integer) to authenticated,service_role;
commit;
