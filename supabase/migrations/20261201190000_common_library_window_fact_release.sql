begin;

create table private.common_library_window_publications (
  version_id uuid primary key references private.drinking_window_version_lineage(version_id),
  curator_id uuid not null references auth.users(id),
  impact_id uuid not null references private.drinking_window_selective_impacts(id),
  preflight_sha256 text not null check(preflight_sha256 ~ '^[0-9a-f]{64}$'),
  snapshot_sha256 text not null check(snapshot_sha256 ~ '^[0-9a-f]{64}$'),
  published_at timestamptz not null default now()
);
revoke all on private.common_library_window_publications from public,anon,authenticated,powersync_role,service_role;
create trigger common_library_window_publications_immutable before update or delete
  on private.common_library_window_publications for each row execute function private.reject_drinking_window_shadow_update();

create or replace function private.block_unintegrated_common_fact_publication()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status='active' and old.status is distinct from 'active' and (
    exists(select 1 from private.common_library_fact_revision_changes where version_id=new.id)
    or exists(select 1 from private.common_library_fact_version_members where version_id=new.id)
    or exists(select 1 from private.common_library_fact_version_members m
      join public.drinking_window_reference_versions v on v.id=m.version_id where v.status in ('active','superseded'))
  ) and not (pg_catalog.current_setting('app.common_library_fact_publication',true) is not distinct from 'on'
    and (exists(select 1 from private.common_library_fact_publications p where p.version_id=new.id
      and p.snapshot_sha256=new.content_sha256 and p.snapshot_sha256=private.common_library_version_snapshot_hash(new.id))
    or exists(select 1 from private.common_library_window_publications p where p.version_id=new.id
      and p.snapshot_sha256=new.content_sha256 and p.snapshot_sha256=private.common_library_version_snapshot_hash(new.id)))) then
    raise exception using errcode='23514', message='Common fact publication requires the integrated reference workflow';
  end if;
  return new;
end;
$$;

-- Publish selected window changes while carrying every currently published
-- fact by reference. Existing window review, checks and impact remain
-- mandatory; the fingerprint also covers the fact baseline (migration 1800).
create function private.publish_common_library_window_revision(p_version_id uuid,p_expected_sha256 text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_user uuid:=auth.uid(); v_prior private.drinking_window_selective_publications%rowtype;
  v_previous uuid; v_base uuid; v_impact uuid; v_count integer; v_snapshot text;
begin
  perform private.require_enrichment_curator(v_user,'drinking-window');
  lock table public.drinking_window_reference_versions in share row exclusive mode;
  lock table public.drinking_window_reference_rows,public.drinking_window_ageing_groups,
    public.drinking_window_ageing_group_memberships,public.drinking_window_reference_evidence,
    public.drinking_window_reference_reviews,public.enrichment_evidence,public.enrichment_sources,
    public.enrichment_source_policies,public.enrichment_curator_eligibilities,public.enrichment_places,
    public.wine_reference_entities,public.wine_reference_producers,public.wine_reference_products,
    public.wine_reference_releases,public.wine_reference_packages,public.common_library_fact_revisions,
    public.common_library_narrative_facts,public.common_library_grape_facts,public.common_library_structure_facts,
    public.common_library_fact_evidence,private.drinking_window_version_lineage,private.drinking_window_version_members,
    private.drinking_window_revision_changes,private.drinking_window_revision_change_notes,
    private.drinking_window_selective_preflights,private.drinking_window_selective_impacts,
    private.common_library_fact_revision_changes,private.common_library_fact_review_decisions,
    private.common_library_fact_version_members,private.common_library_fact_member_hashes,
    private.common_library_window_publications in share row exclusive mode;
  perform private.require_enrichment_curator(v_user,'drinking-window');
  select * into v_prior from private.drinking_window_selective_publications where version_id=p_version_id;
  if found then
    if v_prior.preflight_sha256 is distinct from p_expected_sha256
      or not exists(select 1 from public.drinking_window_reference_versions where id=p_version_id and status='active') then
      raise exception using errcode='23514', message='This revision is no longer the current publication'; end if;
    return pg_catalog.jsonb_build_object('version_id',p_version_id,'content_sha256',v_prior.published_sha256,'reused',true);
  end if;
  if exists(select 1 from private.common_library_fact_revision_changes where version_id=p_version_id) then
    raise exception using errcode='23514', message='Mixed fact and window changes need a combined comparison'; end if;
  if p_expected_sha256 is null or p_expected_sha256 is distinct from private.drinking_window_revision_fingerprint(p_version_id) then
    raise exception using errcode='40001', message='The revision changed; check it again'; end if;
  if exists(select 1 from private.drinking_window_revision_readiness_issues(p_version_id)) then
    raise exception using errcode='23514', message='The selective revision still has blocking issues'; end if;
  select i.id into v_impact from private.drinking_window_selective_impacts i
    where i.version_id=p_version_id and i.curator_id=v_user and i.content_sha256=p_expected_sha256
      and i.previewed_at>=now()-interval '30 minutes' order by i.previewed_at desc limit 1;
  if v_impact is null then raise exception using errcode='23514', message='Review the current selective impact before publication'; end if;
  select base_version_id into v_base from private.drinking_window_version_lineage where version_id=p_version_id;
  select id into v_previous from public.drinking_window_reference_versions where status='active';
  if exists(select 1 from private.common_library_fact_version_members where version_id=p_version_id) then
    raise exception using errcode='23514', message='The draft already has a fact manifest'; end if;
  perform pg_catalog.set_config('app.drinking_window_selective_commit','on',true);
  v_count:=private.materialize_drinking_window_revision(p_version_id,p_expected_sha256);
  insert into private.common_library_fact_version_members(version_id,revision_id)
    select p_version_id,m.revision_id from private.common_library_fact_version_members m where m.version_id=v_base;
  v_snapshot:=private.common_library_version_snapshot_hash(p_version_id);
  insert into private.common_library_window_publications(version_id,curator_id,impact_id,preflight_sha256,snapshot_sha256)
    values(p_version_id,v_user,v_impact,p_expected_sha256,v_snapshot);
  perform pg_catalog.set_config('app.common_library_fact_publication','on',true);
  perform pg_catalog.set_config('app.drinking_window_publication','on',true);
  if v_previous is not null then update public.drinking_window_reference_versions set status='superseded' where id=v_previous; end if;
  update public.drinking_window_reference_versions set status='active',published_at=now(),content_sha256=v_snapshot
    where id=p_version_id and status='draft';
  if not found then raise exception using errcode='40001', message='The selective draft changed during publication'; end if;
  insert into private.drinking_window_publications(version_id,replaced_version_id,content_sha256,reviewed_household_count)
    values(p_version_id,v_previous,v_snapshot,0);
  insert into private.drinking_window_selective_publications(version_id,curator_id,preflight_sha256,published_sha256,impact_id)
    values(p_version_id,v_user,p_expected_sha256,v_snapshot,v_impact);
  update private.drinking_window_runtime_switch set enabled=true,version_id=p_version_id,changed_at=now() where singleton;
  insert into private.drinking_window_runtime_events(version_id,enabled,reason)
    values(p_version_id,true,'Curator published checked windows and retained common facts');
  perform pg_catalog.set_config('app.common_library_fact_publication','off',true);
  perform pg_catalog.set_config('app.drinking_window_publication','off',true);
  perform pg_catalog.set_config('app.drinking_window_selective_commit','off',true);
  return pg_catalog.jsonb_build_object('version_id',p_version_id,'content_sha256',v_snapshot,
    'replaced_version_id',v_previous,'change_count',v_count,'reused',false);
end;
$$;
revoke all on function private.publish_common_library_window_revision(uuid,text) from public,anon,authenticated,powersync_role,service_role;

create or replace function public.publish_common_library_revision(p_version_id uuid,p_expected_sha256 text)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  if exists(select 1 from private.common_library_fact_version_members m
    join public.drinking_window_reference_versions v on v.id=m.version_id where v.status in ('active','superseded')) then
    return private.publish_common_library_window_revision(p_version_id,p_expected_sha256);
  end if;
  return private.publish_drinking_window_selective_revision(p_version_id,p_expected_sha256);
end;
$$;

commit;
