begin;

-- Recorded impact is scoped to the exact selected profile and fingerprint;
-- it contains no household names, inventory or private preferences.
create table private.drinking_window_selective_impacts (
  id uuid primary key default pg_catalog.gen_random_uuid(),
  version_id uuid not null references public.drinking_window_reference_versions(id),
  curator_id uuid not null references auth.users(id),
  content_sha256 text not null check(content_sha256 ~ '^[0-9a-f]{64}$'),
  summary jsonb not null,
  previewed_at timestamptz not null default now()
);
create table private.drinking_window_selective_publications (
  version_id uuid primary key references public.drinking_window_reference_versions(id),
  curator_id uuid not null references auth.users(id),
  preflight_sha256 text not null check(preflight_sha256 ~ '^[0-9a-f]{64}$'),
  published_sha256 text not null check(published_sha256 ~ '^[0-9a-f]{64}$'),
  impact_id uuid not null references private.drinking_window_selective_impacts(id),
  published_at timestamptz not null default now()
);
revoke all on private.drinking_window_selective_impacts,private.drinking_window_selective_publications
from public,anon,authenticated,powersync_role;
create trigger drinking_window_selective_impact_history_guard
before update or delete on private.drinking_window_selective_impacts
for each row execute function private.guard_drinking_window_revision_materialization_history();
create trigger drinking_window_selective_publication_history_guard
before update or delete on private.drinking_window_selective_publications
for each row execute function private.guard_drinking_window_revision_materialization_history();

create function private.record_drinking_window_selective_impact(p_version_id uuid,p_expected_sha256 text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_user uuid := auth.uid(); v_hash text; v_summary jsonb; v_id uuid;
begin
  perform private.require_enrichment_curator(v_user,'drinking-window');
  lock table public.drinking_window_reference_versions in share row exclusive mode;
  lock table public.drinking_window_reference_rows,public.drinking_window_ageing_groups,
    public.drinking_window_ageing_group_memberships,public.drinking_window_reference_evidence,
    public.drinking_window_reference_reviews,public.enrichment_evidence,public.enrichment_sources,
    public.enrichment_source_policies,public.enrichment_curator_eligibilities,
    public.enrichment_places,public.wine_reference_producers,public.wine_reference_products,
    public.wine_reference_releases,private.drinking_window_version_lineage,
    private.drinking_window_version_members,private.drinking_window_revision_changes,
    private.drinking_window_revision_change_notes,private.drinking_window_selective_preflights in share mode;
  perform private.require_enrichment_curator(v_user,'drinking-window');
  v_hash := private.drinking_window_revision_fingerprint(p_version_id);
  if p_expected_sha256 is null or p_expected_sha256 is distinct from v_hash then
    raise exception using errcode='40001', message='The revision changed; refresh before reviewing impact';
  end if;
  if exists (select 1 from private.drinking_window_revision_readiness_issues(p_version_id))
    or not exists (select 1 from private.drinking_window_selective_preflights p
      where p.version_id=p_version_id and p.curator_id=v_user and p.content_sha256=v_hash and p.issue_count=0) then
    raise exception using errcode='23514', message='A current successful selective preflight is required';
  end if;
  select pg_catalog.jsonb_build_object(
    'profile_kind',l.profile_kind,'profile_id',l.profile_id,'base_version_id',l.base_version_id,
    'additions',(select count(*) from private.drinking_window_revision_changes c where c.version_id=l.version_id and c.action='add'),
    'corrections',(select count(*) from private.drinking_window_revision_changes c where c.version_id=l.version_id and c.action='modify'),
    'removals',(select count(*) from private.drinking_window_revision_changes c where c.version_id=l.version_id and c.action='remove'),
    'unchanged',(select count(*) from private.drinking_window_version_members m where m.version_id=l.version_id
      and not exists (select 1 from private.drinking_window_revision_changes c where c.version_id=l.version_id and c.previous_row_id=m.reference_row_id))
  ) into v_summary from private.drinking_window_version_lineage l where l.version_id=p_version_id;
  insert into private.drinking_window_selective_impacts(version_id,curator_id,content_sha256,summary)
  values(p_version_id,v_user,v_hash,v_summary) returning id into v_id;
  return pg_catalog.jsonb_build_object('impact_id',v_id,'content_sha256',v_hash,'summary',v_summary);
end;
$$;
revoke all on function private.record_drinking_window_selective_impact(uuid,text)
from public,anon,authenticated,powersync_role;

-- Only this internal, guarded transaction can activate a selective state.
-- There is deliberately no public RPC yet; the UI and restore workflow must
-- be completed and tested before this becomes available in the application.
create or replace function private.block_incomplete_selective_publication()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status='active' and old.status is distinct from 'active'
    and exists (select 1 from private.drinking_window_version_lineage l where l.version_id=new.id)
    and pg_catalog.current_setting('app.drinking_window_selective_commit',true) is distinct from 'on' then
    raise exception using errcode='23514', message='Selective reference publication requires its guarded transaction';
  end if;
  return new;
end;
$$;

-- The old whole-version publisher is never a valid selective path, even if
-- a caller can set a custom transaction variable. Keep the existing global
-- workflow intact for historical versions while rejecting selective ones.
do $migration$
declare
  v_definition text;
  v_old text := $old$    -- Check the signed-in identity even for direct calls.$old$;
  v_new text := $new$    if exists (select 1 from private.drinking_window_version_lineage l where l.version_id=p_version_id) then
        raise exception using errcode='23514', message='A selective revision cannot use the legacy publisher';
    end if;
    -- Check the signed-in identity even for direct calls.$new$;
begin
  select pg_catalog.pg_get_functiondef('public.publish_drinking_window_reference(uuid)'::regprocedure) into v_definition;
  if (length(v_definition)-length(replace(v_definition,v_old,'')))<>length(v_old) then
    raise exception 'Legacy publisher changed; refusing unsafe selective guard replacement';
  end if;
  execute replace(v_definition,v_old,v_new);
end;
$migration$;

create function private.publish_drinking_window_selective_revision(p_version_id uuid,p_expected_sha256 text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_user uuid := auth.uid(); v_prior private.drinking_window_selective_publications%rowtype;
  v_previous uuid; v_impact uuid; v_published_sha text; v_count integer;
begin
  perform private.require_enrichment_curator(v_user,'drinking-window');
  lock table public.drinking_window_reference_versions in share row exclusive mode;
  lock table public.drinking_window_reference_rows,public.drinking_window_ageing_groups,
    public.drinking_window_ageing_group_memberships,public.drinking_window_reference_evidence,
    public.drinking_window_reference_reviews,public.enrichment_evidence,public.enrichment_sources,
    public.enrichment_source_policies,public.enrichment_curator_eligibilities,
    public.enrichment_places,public.wine_reference_producers,public.wine_reference_products,
    public.wine_reference_releases,private.drinking_window_version_lineage,
    private.drinking_window_version_members,private.drinking_window_revision_changes,
    private.drinking_window_revision_change_notes,private.drinking_window_selective_preflights,
    private.drinking_window_selective_impacts in share row exclusive mode;
  perform private.require_enrichment_curator(v_user,'drinking-window');
  select * into v_prior from private.drinking_window_selective_publications where version_id=p_version_id;
  if found then
    if v_prior.preflight_sha256 is distinct from p_expected_sha256
      or not exists (select 1 from public.drinking_window_reference_versions where id=p_version_id and status='active') then
      raise exception using errcode='23514', message='This revision is no longer the current publication';
    end if;
    return pg_catalog.jsonb_build_object('version_id',p_version_id,'content_sha256',v_prior.published_sha256,'reused',true);
  end if;
  if p_expected_sha256 is null or p_expected_sha256 is distinct from private.drinking_window_revision_fingerprint(p_version_id) then
    raise exception using errcode='40001', message='The revision changed; check it again';
  end if;
  if exists (select 1 from private.drinking_window_revision_readiness_issues(p_version_id)) then
    raise exception using errcode='23514', message='The selective revision still has blocking issues';
  end if;
  select i.id into v_impact from private.drinking_window_selective_impacts i
  where i.version_id=p_version_id and i.curator_id=v_user and i.content_sha256=p_expected_sha256
    and i.previewed_at>=now()-interval '30 minutes' order by i.previewed_at desc limit 1;
  if v_impact is null then
    raise exception using errcode='23514', message='Review the current selective impact before publication';
  end if;
  select id into v_previous from public.drinking_window_reference_versions where status='active';
  perform pg_catalog.set_config('app.drinking_window_selective_commit','on',true);
  v_count := private.materialize_drinking_window_revision(p_version_id,p_expected_sha256);
  v_published_sha := private.drinking_window_revision_fingerprint(p_version_id);
  perform pg_catalog.set_config('app.drinking_window_publication','on',true);
  if v_previous is not null then
    update public.drinking_window_reference_versions set status='superseded' where id=v_previous;
  end if;
  update public.drinking_window_reference_versions set status='active',published_at=now(),content_sha256=v_published_sha
  where id=p_version_id and status='draft';
  if not found then raise exception using errcode='40001', message='The selective draft changed during publication'; end if;
  insert into private.drinking_window_publications(version_id,replaced_version_id,content_sha256,reviewed_household_count)
  values(p_version_id,v_previous,v_published_sha,0);
  insert into private.drinking_window_selective_publications(version_id,curator_id,preflight_sha256,published_sha256,impact_id)
  values(p_version_id,v_user,p_expected_sha256,v_published_sha,v_impact);
  update private.drinking_window_runtime_switch set enabled=true,version_id=p_version_id,changed_at=now() where singleton;
  insert into private.drinking_window_runtime_events(version_id,enabled,reason)
  values(p_version_id,true,'Curator published a checked selective reference revision');
  perform pg_catalog.set_config('app.drinking_window_publication','off',true);
  perform pg_catalog.set_config('app.drinking_window_selective_commit','off',true);
  return pg_catalog.jsonb_build_object('version_id',p_version_id,'content_sha256',v_published_sha,
    'replaced_version_id',v_previous,'change_count',v_count,'reused',false);
end;
$$;
revoke all on function private.publish_drinking_window_selective_revision(uuid,text)
from public,anon,authenticated,powersync_role;

commit;
