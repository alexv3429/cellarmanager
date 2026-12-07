begin;

-- Fact changes refer to existing reviewed revisions and the existing shared
-- version graph. They are proposals only; no fact, identity, source or cellar
-- is copied or published by staging.
create table private.common_library_fact_revision_changes (
  id uuid primary key default pg_catalog.gen_random_uuid(),
  version_id uuid not null references private.drinking_window_version_lineage(version_id),
  action text not null check(action in ('add','modify')),
  previous_revision_id uuid references public.common_library_fact_revisions(id),
  previous_sha256 text check(previous_sha256 ~ '^[0-9a-f]{64}$'),
  candidate_revision_id uuid not null references public.common_library_fact_revisions(id),
  candidate_sha256 text not null check(candidate_sha256 ~ '^[0-9a-f]{64}$'),
  curator_id uuid not null references auth.users(id),
  rationale text not null check(length(pg_catalog.btrim(rationale)) between 10 and 2000),
  created_at timestamptz not null default now(),
  unique(version_id,candidate_revision_id),
  check((action='add' and previous_revision_id is null and previous_sha256 is null)
     or (action='modify' and previous_revision_id is not null and previous_sha256 is not null))
);
create unique index common_library_fact_revision_previous_idx
  on private.common_library_fact_revision_changes(version_id,previous_revision_id) where previous_revision_id is not null;
revoke all on private.common_library_fact_revision_changes from public,anon,authenticated,powersync_role,service_role;
create trigger common_library_fact_revision_change_immutable before update or delete
  on private.common_library_fact_revision_changes for each row execute function private.reject_drinking_window_shadow_update();

-- Until fact-aware publication AND restoration are implemented, even a mixed
-- window/fact proposal is blocked. A legacy publisher must not silently omit
-- the staged facts or erase those in an existing published reference.
create or replace function private.block_unintegrated_common_fact_publication()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status='active' and old.status is distinct from 'active' and (
    exists(select 1 from private.common_library_fact_revision_changes where version_id=new.id)
    or exists(select 1 from private.common_library_fact_version_members where version_id=new.id)
    or exists(select 1 from private.common_library_fact_version_members m
      join public.drinking_window_reference_versions v on v.id=m.version_id where v.status in ('active','superseded'))
  ) then raise exception using errcode='23514', message='Common fact publication requires the integrated reference workflow'; end if;
  return new;
end;
$$;

create function public.prepare_common_library_fact_revision(
  p_request_id uuid,p_candidate_id uuid,p_candidate_sha256 text,p_rationale text
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_user uuid:=auth.uid(); v_fact public.common_library_fact_revisions%rowtype;
  v_kind text; v_profile uuid; v_previous_hash text; v_previous uuid; v_created jsonb; v_version uuid;
  v_change private.common_library_fact_revision_changes%rowtype; v_id uuid;
begin
  perform private.require_enrichment_curator(v_user,'drinking-window');
  if p_request_id is null or p_rationale is null or length(pg_catalog.btrim(p_rationale)) not between 10 and 2000 then
    raise exception using errcode='22023', message='Provide a request and explain the proposed change';
  end if;
  lock table public.drinking_window_reference_versions in share row exclusive mode;
  lock table public.common_library_fact_revisions,public.common_library_narrative_facts,
    public.common_library_grape_facts,public.common_library_structure_facts,public.common_library_fact_evidence,
    public.enrichment_evidence,public.enrichment_sources,public.enrichment_source_policies,
    public.enrichment_curator_eligibilities in share mode;
  perform private.require_enrichment_curator(v_user,'drinking-window');
  select * into v_fact from public.common_library_fact_revisions where id=p_candidate_id;
  if not found or v_fact.review_status<>'reviewed' then
    raise exception using errcode='23514', message='Choose a reviewed common fact';
  end if;
  if p_candidate_sha256 is null or p_candidate_sha256 is distinct from private.common_library_fact_review_fingerprint(v_fact.id) then
    raise exception using errcode='40001', message='The fact or its sources changed; review again';
  end if;
  if not exists(select 1 from private.common_library_fact_review_decisions d where d.revision_id=v_fact.id
      and d.content_sha256=p_candidate_sha256) then
    raise exception using errcode='23514', message='A current fact review is required';
  end if;
  if v_fact.subject_kind in ('region','appellation') then
    v_kind:=v_fact.subject_kind; v_profile:=v_fact.place_id;
  else
    v_kind:='producer';
    if v_fact.subject_kind='producer' then v_profile:=v_fact.wine_entity_id;
    elsif v_fact.subject_kind='product' then
      select producer_id into v_profile from public.wine_reference_products where id=v_fact.wine_entity_id;
    elsif v_fact.subject_kind='release' then
      select p.producer_id into v_profile from public.wine_reference_releases r
        join public.wine_reference_products p on p.id=r.product_id where r.id=v_fact.wine_entity_id;
    elsif v_fact.subject_kind='package' then
      select p.producer_id into v_profile from public.wine_reference_packages pkg
        join public.wine_reference_releases r on r.id=pkg.release_id
        join public.wine_reference_products p on p.id=r.product_id where pkg.id=v_fact.wine_entity_id;
    end if;
  end if;
  if v_profile is null then raise exception using errcode='23514', message='The common profile identity is incomplete'; end if;
  v_previous:=v_fact.predecessor_id;
  if v_previous is not null then
    if not exists(select 1 from private.common_library_fact_version_members m
      join public.drinking_window_reference_versions v on v.id=m.version_id and v.status='active'
      where m.revision_id=v_previous) then
      raise exception using errcode='23514', message='The previous fact is not in the current published reference';
    end if;
    v_previous_hash:=private.common_library_fact_review_fingerprint(v_previous);
  elsif exists(select 1 from private.common_library_fact_version_members m
    join public.drinking_window_reference_versions v on v.id=m.version_id and v.status='active'
    where m.revision_id=v_fact.id) then
    raise exception using errcode='23514', message='This fact is already published';
  end if;
  v_created:=private.prepare_drinking_window_revision(p_request_id,v_kind,v_profile);
  v_version:=(v_created->>'version_id')::uuid;
  if (v_created->>'reused')::boolean then
    if exists(select 1 from private.drinking_window_version_lineage l where l.version_id=v_version
      and l.base_version_id is distinct from (select id from public.drinking_window_reference_versions where status='active')) then
      raise exception using errcode='40001', message='The published baseline changed; prepare a fresh revision';
    end if;
    select * into v_change from private.common_library_fact_revision_changes where version_id=v_version;
    if not found or v_change.curator_id<>v_user or v_change.candidate_revision_id<>v_fact.id
      or v_change.candidate_sha256<>p_candidate_sha256 or v_change.previous_revision_id is distinct from v_previous
      or v_change.previous_sha256 is distinct from v_previous_hash or v_change.rationale<>pg_catalog.btrim(p_rationale) then
      raise exception using errcode='23514', message='This request already describes another revision';
    end if;
    return pg_catalog.jsonb_build_object('version_id',v_version,'change_id',v_change.id,'published',false,'reused',true);
  end if;
  insert into private.common_library_fact_revision_changes(version_id,action,previous_revision_id,previous_sha256,
    candidate_revision_id,candidate_sha256,curator_id,rationale)
  values(v_version,case when v_previous is null then 'add' else 'modify' end,v_previous,v_previous_hash,
    v_fact.id,p_candidate_sha256,v_user,pg_catalog.btrim(p_rationale)) returning id into v_id;
  return pg_catalog.jsonb_build_object('version_id',v_version,'change_id',v_id,'published',false,'reused',false);
end;
$$;
revoke all on function public.prepare_common_library_fact_revision(uuid,uuid,text,text)
  from public,anon,authenticated,powersync_role,service_role;
grant execute on function public.prepare_common_library_fact_revision(uuid,uuid,text,text) to authenticated;

commit;
