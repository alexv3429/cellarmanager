begin;
-- Decisions link a contribution to existing canonical places; they never
-- create a second place catalogue, change a cellar or approve knowledge.
create table private.common_library_place_identity_decisions (
 id bigint generated always as identity primary key,
 exchange_id uuid not null references private.drinking_window_profile_exchanges(id),
 region_id uuid not null references public.enrichment_places(id),
 place_id uuid not null references public.enrichment_places(id),
 reason text not null check(length(pg_catalog.btrim(reason)) between 20 and 1000),
 reviewed_by uuid not null references public.enrichment_curator_eligibilities(user_id),
 reviewed_at timestamptz not null default now()
);
create index common_library_place_identity_decisions_exchange_idx on private.common_library_place_identity_decisions(exchange_id,id desc);
revoke all on private.common_library_place_identity_decisions from public,anon,authenticated,powersync_role,service_role;
create trigger common_library_place_identity_decisions_immutable before update or delete
 on private.common_library_place_identity_decisions for each row execute function private.reject_drinking_window_shadow_update();

-- Only versions with exactly the same profile descriptors may inherit a
-- decision. Contradictory decisions or changed canonical relationships block
-- reuse; no fuzzy match or household data enters this process.
create function private.reviewed_common_library_place_mapping(p_exchange uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_profile private.drinking_window_profile_exchanges%rowtype; v_direct private.common_library_place_identity_decisions%rowtype;
 v_region uuid; v_place uuid; v_count integer; v_country text; v_name text; v_auto uuid;
begin
 select * into v_profile from private.drinking_window_profile_exchanges where id=p_exchange and profile_kind in ('region','appellation');
 if not found then raise exception using errcode='22023', message='Choose an imported place profile'; end if;
 v_country:=v_profile.document#>>'{place,country_code}';
 select * into v_direct from private.common_library_place_identity_decisions where exchange_id=p_exchange order by id desc limit 1;
 if v_direct.id is not null then v_region:=v_direct.region_id; v_place:=v_direct.place_id;
 elsif coalesce(v_profile.document#>>'{place,name}','')<>'' and coalesce(v_country,'')<>''
   and (v_profile.profile_kind='region' or coalesce(v_profile.document#>>'{place,region}','')<>'') then
  with latest as (
   select distinct on (d.exchange_id) d.region_id,d.place_id from private.common_library_place_identity_decisions d
   join private.drinking_window_profile_exchanges e on e.id=d.exchange_id
   where e.id<>p_exchange and e.profile_kind=v_profile.profile_kind
    and e.document#>>'{place,name}'=v_profile.document#>>'{place,name}'
    and e.document#>>'{place,country_code}'=v_country
    and e.document#>>'{place,region}' is not distinct from v_profile.document#>>'{place,region}'
   order by d.exchange_id,d.id desc
  ) select count(distinct (region_id,place_id)),min(region_id::text)::uuid,min(place_id::text)::uuid
   into v_count,v_region,v_place from latest;
  if v_count>1 then return pg_catalog.jsonb_build_object('status','conflict'); end if;
  if v_count=0 then return pg_catalog.jsonb_build_object('status','none'); end if;
 else return pg_catalog.jsonb_build_object('status','none'); end if;
 if not exists(select 1 from public.enrichment_places p where p.id=v_region and p.place_type in ('region','subregion') and p.country_code=v_country)
  or not exists(select 1 from public.enrichment_places p where p.id=v_place and p.country_code=v_country
    and ((v_profile.profile_kind='region' and p.id=v_region and p.place_type in ('region','subregion'))
      or (v_profile.profile_kind='appellation' and p.place_type='appellation' and private.drinking_window_place_contains(v_region,p.id)))) then
  return pg_catalog.jsonb_build_object('status','conflict');
 end if;
 v_name:=case when v_profile.profile_kind='region' then v_profile.document#>>'{place,name}' else v_profile.document#>>'{place,region}' end;
 select count(*),min(p.id::text)::uuid into v_count,v_auto from public.enrichment_places p
  where p.place_type in ('region','subregion') and p.country_code=v_country
   and (p.normalized_name=private.normalize_wine_reference_text(v_name) or exists(select 1 from public.enrichment_place_aliases a
    where a.place_id=p.id and a.normalized_value=private.normalize_wine_reference_text(v_name)));
 if v_count=1 and v_auto<>v_region then return pg_catalog.jsonb_build_object('status','conflict'); end if;
 if v_profile.profile_kind='appellation' then
  select count(*),min(p.id::text)::uuid into v_count,v_auto from public.enrichment_places p
   where p.place_type='appellation' and p.country_code=v_country and private.drinking_window_place_contains(v_region,p.id)
    and (p.normalized_name=private.normalize_wine_reference_text(v_profile.document#>>'{place,name}')
     or exists(select 1 from public.enrichment_place_aliases a where a.place_id=p.id
      and a.normalized_value=private.normalize_wine_reference_text(v_profile.document#>>'{place,name}')));
  if v_count=1 and v_auto<>v_place then return pg_catalog.jsonb_build_object('status','conflict'); end if;
 end if;
 return pg_catalog.jsonb_build_object('status',case when v_direct.id is null then 'inherited' else 'confirmed' end,
  'region_id',v_region,'place_id',v_place);
end;
$$;
revoke all on function private.reviewed_common_library_place_mapping(uuid) from public,anon,authenticated,powersync_role,service_role;

create function public.get_reviewed_common_library_place_mapping(p_exchange uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_mapping jsonb;
begin
 perform private.require_enrichment_curator(auth.uid(),'drinking-window');
 v_mapping:=private.reviewed_common_library_place_mapping(p_exchange);
 return v_mapping || pg_catalog.jsonb_build_object(
  'region_name',(select canonical_name from public.enrichment_places where id=(v_mapping->>'region_id')::uuid),
  'place_name',(select canonical_name from public.enrichment_places where id=(v_mapping->>'place_id')::uuid));
end;
$$;
revoke all on function public.get_reviewed_common_library_place_mapping(uuid) from public,anon,authenticated,powersync_role,service_role;
grant execute on function public.get_reviewed_common_library_place_mapping(uuid) to authenticated;

create function public.preview_common_library_place_identity(p_exchange uuid,p_region uuid,p_place uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_profile private.drinking_window_profile_exchanges%rowtype; v_existing jsonb; v_status text:='ready'; v_result jsonb;
 v_count integer; v_auto uuid; v_name text;
begin
 perform private.require_enrichment_curator(auth.uid(),'drinking-window');
 select * into v_profile from private.drinking_window_profile_exchanges where id=p_exchange and profile_kind in ('region','appellation');
 if not found then raise exception using errcode='22023', message='Choose an imported place profile'; end if;
 v_existing:=private.reviewed_common_library_place_mapping(p_exchange);
 if p_region is null or p_place is null or not exists(select 1 from public.enrichment_places p
   where p.id=p_region and p.place_type in ('region','subregion') and p.country_code=v_profile.document#>>'{place,country_code}')
  or not exists(select 1 from public.enrichment_places p where p.id=p_place and p.country_code=v_profile.document#>>'{place,country_code}'
   and ((v_profile.profile_kind='region' and p.id=p_region and p.place_type in ('region','subregion'))
    or (v_profile.profile_kind='appellation' and p.place_type='appellation' and private.drinking_window_place_contains(p_region,p.id)))) then
  v_status:='conflict';
 elsif v_existing->>'status'='conflict' or (v_existing->>'status' in ('confirmed','inherited')
   and ((v_existing->>'region_id')::uuid<>p_region or (v_existing->>'place_id')::uuid<>p_place)) then v_status:='replacement';
 end if;
 if v_status in ('ready','replacement') then
  v_name:=case when v_profile.profile_kind='region' then v_profile.document#>>'{place,name}' else v_profile.document#>>'{place,region}' end;
  select count(*),min(p.id::text)::uuid into v_count,v_auto from public.enrichment_places p
   where p.place_type in ('region','subregion') and p.country_code=v_profile.document#>>'{place,country_code}'
    and (p.normalized_name=private.normalize_wine_reference_text(v_name) or exists(select 1 from public.enrichment_place_aliases a
     where a.place_id=p.id and a.normalized_value=private.normalize_wine_reference_text(v_name)));
  if v_count=1 and v_auto<>p_region then v_status:='conflict'; end if;
  if v_status in ('ready','replacement') and v_profile.profile_kind='appellation' then
   select count(*),min(p.id::text)::uuid into v_count,v_auto from public.enrichment_places p
    where p.place_type='appellation' and p.country_code=v_profile.document#>>'{place,country_code}'
     and private.drinking_window_place_contains(p_region,p.id)
     and (p.normalized_name=private.normalize_wine_reference_text(v_profile.document#>>'{place,name}')
      or exists(select 1 from public.enrichment_place_aliases a where a.place_id=p.id
       and a.normalized_value=private.normalize_wine_reference_text(v_profile.document#>>'{place,name}')));
   if v_count=1 and v_auto<>p_place then v_status:='conflict'; end if;
  end if;
 end if;
 v_result:=pg_catalog.jsonb_build_object('exchange_id',p_exchange,'region_id',p_region,'place_id',p_place,'existing',v_existing,
  'profile_kind',v_profile.profile_kind,'profile_name',v_profile.document#>>'{place,name}',
  'shared_region',(select canonical_name from public.enrichment_places where id=p_region),
  'shared_place',(select canonical_name from public.enrichment_places where id=p_place),
  'previous_region',(select canonical_name from public.enrichment_places where id=(v_existing->>'region_id')::uuid),
  'previous_place',(select canonical_name from public.enrichment_places where id=(v_existing->>'place_id')::uuid),
  'status',v_status,'document_sha256',v_profile.document_sha256,'published',false,'cellars_changed',false);
 return v_result || pg_catalog.jsonb_build_object('preview_sha256',pg_catalog.encode(extensions.digest(
  pg_catalog.convert_to(v_result::text,'UTF8'),'sha256'),'hex'));
end;
$$;
create function public.confirm_common_library_place_identity(p_exchange uuid,p_region uuid,p_place uuid,p_preview_sha256 text,p_reason text,p_confirmed boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_preview jsonb; v_prior private.common_library_place_identity_decisions%rowtype;
begin
 perform private.require_enrichment_curator(auth.uid(),'drinking-window');
 if p_confirmed is distinct from true or length(pg_catalog.btrim(coalesce(p_reason,''))) not between 20 and 1000 then
  raise exception using errcode='22023', message='Confirm the identity and explain the decision'; end if;
 lock table private.common_library_place_identity_decisions,public.enrichment_places,public.enrichment_place_aliases in share row exclusive mode;
 v_preview:=public.preview_common_library_place_identity(p_exchange,p_region,p_place);
 if p_preview_sha256 is null or p_preview_sha256 is distinct from v_preview->>'preview_sha256' then
  raise exception using errcode='40001', message='The identity changed; review the preview again'; end if;
 if v_preview->>'status' not in ('ready','replacement') then raise exception using errcode='23514', message='Resolve conflicting identities first'; end if;
 select * into v_prior from private.common_library_place_identity_decisions where exchange_id=p_exchange order by id desc limit 1;
 if v_prior.id is not null and v_prior.region_id=p_region and v_prior.place_id=p_place then
  return pg_catalog.jsonb_build_object('reused',true,'published',false); end if;
 insert into private.common_library_place_identity_decisions(exchange_id,region_id,place_id,reason,reviewed_by)
  values(p_exchange,p_region,p_place,pg_catalog.btrim(p_reason),auth.uid());
 return pg_catalog.jsonb_build_object('reused',false,'published',false,'cellars_changed',false);
end;
$$;
revoke all on function public.preview_common_library_place_identity(uuid,uuid,uuid),public.confirm_common_library_place_identity(uuid,uuid,uuid,text,text,boolean)
 from public,anon,authenticated,powersync_role,service_role;
grant execute on function public.preview_common_library_place_identity(uuid,uuid,uuid),public.confirm_common_library_place_identity(uuid,uuid,uuid,text,text,boolean) to authenticated;

-- Both place-fact and drinking-window imports consult the same reviewed
-- mapping. A disagreement with an independently unique automatic match is
-- blocked, never silently overwritten.
do $$
declare v_definition text; v_old text; v_new text;
begin
 v_definition:=pg_catalog.pg_get_functiondef('public.preview_common_library_place_fact(uuid,integer)'::regprocedure);
 v_old:=$old$ v_status text:='ready'; v_result jsonb;$old$;
 v_new:=$new$ v_status text:='ready'; v_result jsonb; v_mapping jsonb;$new$;
 if pg_catalog.strpos(v_definition,v_old)=0 then raise exception 'Unexpected place-fact preview declarations'; end if;
 v_definition:=pg_catalog.replace(v_definition,v_old,v_new);
 v_old:=$old$ if v_place is null then v_status:='missing_identity';$old$;
 v_new:=$new$ v_mapping:=private.reviewed_common_library_place_mapping(p_exchange);
 if v_mapping->>'status'='conflict' then v_place:=null;
 elsif v_mapping->>'status' in ('confirmed','inherited') then
  if (v_region is not null and v_region<>(v_mapping->>'region_id')::uuid)
    or (v_place is not null and v_place<>(v_mapping->>'place_id')::uuid) then v_place:=null;
  else v_region:=(v_mapping->>'region_id')::uuid; v_place:=(v_mapping->>'place_id')::uuid; end if;
 end if;
 if v_place is null then v_status:='missing_identity';$new$;
 if pg_catalog.strpos(v_definition,v_old)=0 then raise exception 'Unexpected place-fact identity check'; end if;
 execute pg_catalog.replace(v_definition,v_old,v_new);

 v_definition:=pg_catalog.pg_get_functiondef('public.preview_drinking_window_place_profile_exchange(uuid,uuid)'::regprocedure);
 v_old:=$old$    v_year integer;$old$; v_new:=$new$    v_year integer; v_mapping jsonb;$new$;
 if pg_catalog.strpos(v_definition,v_old)=0 then raise exception 'Unexpected place-window preview declarations'; end if;
 v_definition:=pg_catalog.replace(v_definition,v_old,v_new);
 v_old:=$old$    v_place_id := coalesce(v_appellation_id,v_region_id);$old$;
 v_new:=$new$    v_mapping:=private.reviewed_common_library_place_mapping(p_id);
    if v_mapping->>'status'='conflict' then v_region_id:=null; v_appellation_id:=null;
    elsif v_mapping->>'status' in ('confirmed','inherited') then
      if (v_region_id is not null and v_region_id<>(v_mapping->>'region_id')::uuid)
        or (v_profile.profile_kind='appellation' and v_appellation_id is not null
          and v_appellation_id<>(v_mapping->>'place_id')::uuid) then v_region_id:=null; v_appellation_id:=null;
      else v_region_id:=(v_mapping->>'region_id')::uuid;
        if v_profile.profile_kind='appellation' then v_appellation_id:=(v_mapping->>'place_id')::uuid; end if;
      end if;
    end if;
    v_place_id := coalesce(v_appellation_id,v_region_id);$new$;
 if pg_catalog.strpos(v_definition,v_old)=0 then raise exception 'Unexpected place-window identity check'; end if;
 execute pg_catalog.replace(v_definition,v_old,v_new);

 v_definition:=pg_catalog.pg_get_functiondef('public.stage_common_library_place_fact(uuid,integer,text)'::regprocedure);
 v_old:=$old$lock table private.common_library_fact_requests,public.enrichment_places,public.enrichment_place_aliases,$old$;
 v_new:=$new$lock table private.common_library_fact_requests,private.common_library_place_identity_decisions,public.enrichment_places,public.enrichment_place_aliases,$new$;
 if pg_catalog.strpos(v_definition,v_old)=0 then raise exception 'Unexpected place-fact lock list'; end if;
 execute pg_catalog.replace(v_definition,v_old,v_new);

 v_definition:=pg_catalog.pg_get_functiondef('public.stage_drinking_window_place_profile_exchange(uuid,uuid,text,text,boolean)'::regprocedure);
 v_old:=$old$    perform 1 from public.drinking_window_reference_versions
    where id = p_version_id and status = 'draft' for update;$old$;
 v_new:=$new$    lock table private.common_library_place_identity_decisions in share mode;
    perform 1 from public.drinking_window_reference_versions
    where id = p_version_id and status = 'draft' for update;$new$;
 if pg_catalog.strpos(v_definition,v_old)=0 then raise exception 'Unexpected place-window staging lock'; end if;
 v_definition:=pg_catalog.replace(v_definition,v_old,v_new);
 v_old:=$old$    select * into v_profile from private.drinking_window_profile_exchanges where id = p_id;
    v_preview := public.preview_drinking_window_place_profile_exchange(p_id,p_version_id);$old$;
 v_new:=$new$    lock table public.enrichment_places,public.enrichment_place_aliases in share mode;
    select * into v_profile from private.drinking_window_profile_exchanges where id = p_id;
    v_preview := public.preview_drinking_window_place_profile_exchange(p_id,p_version_id);$new$;
 if pg_catalog.strpos(v_definition,v_old)=0 then raise exception 'Unexpected place-window staging preview'; end if;
 execute pg_catalog.replace(v_definition,v_old,v_new);
end;
$$;
commit;
