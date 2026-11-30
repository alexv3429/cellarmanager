begin;

-- A restore is a new audited publication of a previously published state,
-- not mutation or reactivation of the historical version.
alter table private.drinking_window_version_lineage
  drop constraint drinking_window_version_lineage_profile_kind_check;
alter table private.drinking_window_version_lineage
  add constraint drinking_window_version_lineage_profile_kind_check
  check(profile_kind in ('producer','appellation','region','restore'));

create or replace function private.guard_drinking_window_version_lineage()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_status text; v_base_status text;
begin
  if tg_op <> 'INSERT' then raise exception using errcode='23514', message='Snapshot lineage is immutable'; end if;
  select status into v_status from public.drinking_window_reference_versions where id=new.version_id for share;
  if v_status is distinct from 'draft' then
    raise exception using errcode='23514', message='Snapshot lineage requires a draft version';
  end if;
  if not coalesce((new.profile_kind='producer' and exists (select 1 from public.wine_reference_producers where id=new.profile_id))
    or (new.profile_kind='appellation' and exists (select 1 from public.enrichment_places where id=new.profile_id and place_type='appellation'))
    or (new.profile_kind='region' and exists (select 1 from public.enrichment_places where id=new.profile_id and place_type in ('region','subregion')))
    or (new.profile_kind='restore' and exists (select 1 from private.drinking_window_publications p
      join public.drinking_window_reference_versions v on v.id=p.version_id
      where p.version_id=new.profile_id and v.status='superseded')),false) then
    raise exception using errcode='23514', message='The selected canonical profile or previous selective version does not exist';
  end if;
  if new.base_version_id is not null then
    select status into v_base_status from public.drinking_window_reference_versions where id=new.base_version_id for share;
    if v_base_status not in ('active','superseded') or v_base_status is null then
      raise exception using errcode='23514', message='Snapshot base must be a published version';
    end if;
  end if;
  return new;
end;
$$;

create table private.drinking_window_restore_plans (
  version_id uuid primary key references private.drinking_window_version_lineage(version_id),
  target_version_id uuid not null references public.drinking_window_reference_versions(id),
  target_sha256 text not null check(target_sha256 ~ '^[0-9a-f]{64}$'),
  requested_by uuid not null references auth.users(id),
  rationale text not null check(length(pg_catalog.btrim(rationale)) between 10 and 1000),
  created_at timestamptz not null default now()
);
create table private.drinking_window_restore_checks (
  id uuid primary key default pg_catalog.gen_random_uuid(),
  version_id uuid not null references private.drinking_window_restore_plans(version_id),
  curator_id uuid not null references auth.users(id),
  content_sha256 text not null check(content_sha256 ~ '^[0-9a-f]{64}$'),
  issue_count integer not null check(issue_count>=0),
  impact jsonb not null,
  checked_at timestamptz not null default now()
);
revoke all on private.drinking_window_restore_plans,private.drinking_window_restore_checks
from public,anon,authenticated,powersync_role;
create trigger drinking_window_restore_plan_history_guard
before update or delete on private.drinking_window_restore_plans
for each row execute function private.guard_drinking_window_revision_materialization_history();
create trigger drinking_window_restore_check_history_guard
before update or delete on private.drinking_window_restore_checks
for each row execute function private.guard_drinking_window_revision_materialization_history();

-- Recompute a historical whole-version fingerprint instead of trusting only
-- its stored hash. If its sources, policies, reviews or curator grants have
-- changed since publication, restoration requires fresh review.
do $migration$
declare
  v_definition text;
  v_name_old text := $old$CREATE OR REPLACE FUNCTION public.drinking_window_draft_fingerprint($old$;
  v_name_new text := $new$CREATE OR REPLACE FUNCTION private.drinking_window_historical_fingerprint($new$;
  v_guard_old text := $old$    select v.content_sha256 into v_published_hash
    from public.drinking_window_reference_versions v
    where v.id = p_version_id and v.status in ('active', 'superseded');
    if found and v_published_hash is not null then
        return v_published_hash;
    end if;
    if not exists (
        select 1 from public.drinking_window_reference_versions v
        where v.id = p_version_id and v.status = 'draft'
    ) then$old$;
  v_guard_new text := $new$    if not exists (
        select 1 from public.drinking_window_reference_versions v
        where v.id = p_version_id and v.status in ('draft', 'active', 'superseded')
    ) then$new$;
begin
  select pg_catalog.pg_get_functiondef('public.drinking_window_draft_fingerprint(uuid)'::regprocedure) into v_definition;
  if (length(v_definition)-length(replace(v_definition,v_name_old,'')))<>length(v_name_old)
     or (length(v_definition)-length(replace(v_definition,v_guard_old,'')))<>length(v_guard_old) then
    raise exception 'Historical fingerprint changed; refusing unsafe restore replacement';
  end if;
  execute replace(replace(v_definition,v_name_old,v_name_new),v_guard_old,v_guard_new);
end;
$migration$;
revoke all on function private.drinking_window_historical_fingerprint(uuid) from public,anon,authenticated,powersync_role;

-- Compare meaning across revisions, not their generated row/link IDs.
-- Source identities and applicability remain part of the comparison.
create function private.drinking_window_semantic_hash(p_row_id uuid)
returns text language sql stable security definer set search_path = '' as $$
  select pg_catalog.encode(extensions.digest(pg_catalog.convert_to(pg_catalog.jsonb_build_object(
    'row',pg_catalog.to_jsonb(r)-'id'-'version_id'-'created_at'-'ageing_group_id',
    'row_evidence',coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
      'evidence_id',l.evidence_id,'part',l.claim_part,'role',l.evidence_role)
      order by l.evidence_id,l.claim_part,l.evidence_role)
      from public.drinking_window_reference_evidence l where l.reference_row_id=r.id),'[]'::jsonb),
    'group',case when g.id is null then null else pg_catalog.to_jsonb(g)-'id'-'version_id'-'created_at' end,
    'group_evidence',coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
      'evidence_id',l.evidence_id,'part',l.claim_part,'role',l.evidence_role)
      order by l.evidence_id,l.claim_part,l.evidence_role)
      from public.drinking_window_reference_evidence l where l.ageing_group_id=g.id),'[]'::jsonb),
    'memberships',coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
      'member',pg_catalog.to_jsonb(m)-'id'-'version_id'-'group_id'-'created_at',
      'evidence',coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'evidence_id',l.evidence_id,'part',l.claim_part,'role',l.evidence_role)
        order by l.evidence_id,l.claim_part,l.evidence_role)
        from public.drinking_window_reference_evidence l where l.membership_id=m.id),'[]'::jsonb))
      order by (pg_catalog.to_jsonb(m)-'id'-'version_id'-'group_id'-'created_at')::text)
      from public.drinking_window_ageing_group_memberships m where m.group_id=g.id),'[]'::jsonb)
  )::text,'UTF8'),'sha256'),'hex')
  from public.drinking_window_reference_rows r
  left join public.drinking_window_ageing_groups g on g.id=r.ageing_group_id where r.id=p_row_id
$$;
revoke all on function private.drinking_window_semantic_hash(uuid) from public,anon,authenticated,powersync_role;

-- A re-import with identical knowledge is not a new revision. This avoids
-- creating duplicate window facts merely because database IDs differ.
do $migration$
declare
  v_definition text;
  v_old text := $old$      if p_action='add' then v_key := private.drinking_window_row_identity_key(v_candidate.id); end if;$old$;
  v_new text := $new$      if p_action='modify' and private.drinking_window_semantic_hash(v_old.id)=private.drinking_window_semantic_hash(v_candidate.id) then
        raise exception using errcode='23514', message='The proposed window is unchanged';
      end if;
      if p_action='add' then v_key := private.drinking_window_row_identity_key(v_candidate.id); end if;$new$;
begin
  select pg_catalog.pg_get_functiondef('private.stage_drinking_window_revision_change(uuid,text,uuid,text,uuid,text)'::regprocedure)
    into v_definition;
  if (length(v_definition)-length(replace(v_definition,v_old,'')))<>length(v_old) then
    raise exception 'Selective staging changed; refusing unsafe duplicate guard replacement';
  end if;
  execute replace(v_definition,v_old,v_new);
end;
$migration$;

-- Internal only: legacy and selective published snapshots both reuse their
-- original immutable facts; no source draft or cellar is changed.
create function private.prepare_drinking_window_selective_restore(p_request_id uuid,p_target_version_id uuid,p_rationale text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_user uuid := auth.uid(); v_existing private.drinking_window_revision_requests%rowtype;
  v_active uuid; v_target public.drinking_window_reference_versions%rowtype;
  v_new uuid := pg_catalog.gen_random_uuid(); v_number integer;
begin
  perform private.require_enrichment_curator(v_user,'drinking-window');
  if p_request_id is null or p_rationale is null or length(pg_catalog.btrim(p_rationale)) not between 10 and 1000 then
    raise exception using errcode='22023', message='A restore request and explanation are required';
  end if;
  lock table public.drinking_window_reference_versions in share row exclusive mode;
  lock table public.drinking_window_reference_rows,public.drinking_window_ageing_groups,
    public.drinking_window_ageing_group_memberships,public.drinking_window_reference_evidence,
    public.enrichment_evidence,public.enrichment_sources,public.enrichment_source_policies,
    public.enrichment_curator_eligibilities,private.drinking_window_version_members,
    private.drinking_window_version_lineage,private.drinking_window_publications,
    public.drinking_window_reference_reviews in share mode;
  perform private.require_enrichment_curator(v_user,'drinking-window');
  select * into v_existing from private.drinking_window_revision_requests where request_id=p_request_id;
  if found then
    if v_existing.created_by<>v_user or not exists (select 1 from private.drinking_window_restore_plans p
      where p.version_id=v_existing.version_id and p.target_version_id=p_target_version_id
        and p.rationale=pg_catalog.btrim(p_rationale)) then
      raise exception using errcode='23514', message='Restore request already refers to another operation';
    end if;
    return pg_catalog.jsonb_build_object('version_id',v_existing.version_id,'reused',true);
  end if;
  select id into v_active from public.drinking_window_reference_versions where status='active';
  select v.* into v_target from public.drinking_window_reference_versions v
    join private.drinking_window_publications p on p.version_id=v.id
    where v.id=p_target_version_id and v.status='superseded' and p.content_sha256=v.content_sha256;
  if not found or v_active is null then
    raise exception using errcode='23514', message='Choose a previously published reference version';
  end if;
  if not exists (select 1 from private.drinking_window_version_lineage l where l.version_id=v_target.id)
     and private.drinking_window_historical_fingerprint(v_target.id) is distinct from v_target.content_sha256 then
    raise exception using errcode='23514', message='The previous version or its sources changed; review them before restoration';
  end if;
  if exists (select 1 from private.drinking_window_version_members m
    where m.version_id=v_target.id and (m.identity_key is distinct from private.drinking_window_row_identity_key(m.reference_row_id)
      or m.subject_sha256 is distinct from private.drinking_window_selective_subject_hash(m.reference_row_id))) then
    raise exception using errcode='23514', message='The previous version or its sources changed; review them before restoration';
  end if;
  select coalesce(max(version_number),0)+1 into v_number from public.drinking_window_reference_versions;
  insert into public.drinking_window_reference_versions(id,version_number) values(v_new,v_number);
  insert into private.drinking_window_version_lineage(version_id,base_version_id,profile_kind,profile_id,created_by)
  values(v_new,v_active,'restore',v_target.id,v_user);
  insert into private.drinking_window_restore_plans(version_id,target_version_id,target_sha256,requested_by,rationale)
  values(v_new,v_target.id,v_target.content_sha256,v_user,pg_catalog.btrim(p_rationale));
  if exists (select 1 from private.drinking_window_version_lineage l where l.version_id=v_target.id) then
    insert into private.drinking_window_version_members(version_id,reference_row_id,identity_key,subject_sha256)
    select v_new,m.reference_row_id,m.identity_key,m.subject_sha256
    from private.drinking_window_version_members m where m.version_id=v_target.id;
  else
    insert into private.drinking_window_version_members(version_id,reference_row_id,identity_key,subject_sha256)
    select v_new,r.id,repeat('0',64),repeat('0',64)
    from public.drinking_window_reference_rows r where r.version_id=v_target.id;
  end if;
  insert into private.drinking_window_revision_requests(request_id,created_by,version_id) values(p_request_id,v_user,v_new);
  return pg_catalog.jsonb_build_object('version_id',v_new,'base_version_id',v_active,
    'target_version_id',v_target.id,'reused',false);
end;
$$;
revoke all on function private.prepare_drinking_window_selective_restore(uuid,uuid,text)
from public,anon,authenticated,powersync_role;

create function private.drinking_window_restore_issues(p_version_id uuid)
returns table(check_name text,issue_code text,subject_kind text,subject_id uuid,related_id uuid)
language plpgsql stable security definer set search_path = '' as $$
declare v_plan private.drinking_window_restore_plans%rowtype;
begin
  select * into v_plan from private.drinking_window_restore_plans where version_id=p_version_id;
  if not found then raise exception using errcode='22023', message='A restore draft is required'; end if;
  return query
    select 'snapshot'::text,i.issue_code,'row'::text,i.reference_row_id,null::uuid
      from private.drinking_window_snapshot_issues(p_version_id) i
    union all
    select 'target'::text,'target_changed'::text,'version'::text,v_plan.target_version_id,null::uuid
      where not exists (select 1 from public.drinking_window_reference_versions v
        join private.drinking_window_publications p on p.version_id=v.id
        where v.id=v_plan.target_version_id and v.status='superseded'
          and v.content_sha256=v_plan.target_sha256 and p.content_sha256=v.content_sha256)
    union all
    select 'target'::text,'historical_source_changed'::text,'version'::text,v_plan.target_version_id,null::uuid
      where not exists (select 1 from private.drinking_window_version_lineage l where l.version_id=v_plan.target_version_id)
        and private.drinking_window_historical_fingerprint(v_plan.target_version_id) is distinct from v_plan.target_sha256
    union all
    select 'review'::text,'review_provenance_missing'::text,'row'::text,m.reference_row_id,null::uuid
      from private.drinking_window_version_members m
      left join private.drinking_window_revision_materializations materialized on materialized.published_row_id=m.reference_row_id
      where m.version_id=p_version_id and (materialized.change_id is null
        or pg_catalog.jsonb_typeof(materialized.source_snapshot->'approval_subjects') is distinct from 'array'
        or pg_catalog.jsonb_array_length(materialized.source_snapshot->'approval_subjects')=0)
        and not exists (select 1 from public.drinking_window_reference_rows legacy
          join public.drinking_window_reference_versions origin on origin.id=legacy.version_id
          join private.drinking_window_publications publication on publication.version_id=origin.id
          where legacy.id=m.reference_row_id and origin.status in ('active','superseded')
            and publication.content_sha256=origin.content_sha256
            and not exists (select 1 from private.drinking_window_version_lineage l where l.version_id=origin.id)
            and private.drinking_window_historical_fingerprint(origin.id)=origin.content_sha256)
    union all
    select 'review'::text,'historical_approval_no_longer_valid'::text,subject.value->>'kind',
      (subject.value->>'id')::uuid,m.reference_row_id
      from private.drinking_window_version_members m
      join private.drinking_window_revision_materializations materialized on materialized.published_row_id=m.reference_row_id
      cross join lateral pg_catalog.jsonb_array_elements(materialized.source_snapshot->'approval_subjects') subject(value)
      where m.version_id=p_version_id and not exists (
        select 1 from pg_catalog.jsonb_array_elements(materialized.source_snapshot->'reviews') decision(value)
        join public.enrichment_curator_eligibilities curator
          on curator.user_id=(decision.value->'review'->>'curator_id')::uuid
        where decision.value->'review'->>'subject_sha256'=subject.value->>'sha256'
          and decision.value->'review'->>'verdict'='approve'
          and case subject.value->>'kind'
            when 'row' then decision.value->'review'->>'reference_row_id'=subject.value->>'id'
            when 'group' then decision.value->'review'->>'ageing_group_id'=subject.value->>'id'
            when 'membership' then decision.value->'review'->>'membership_id'=subject.value->>'id'
            else false end
          and curator.eligibility_status='active' and 'drinking-window'=any(curator.profile_scopes)
          and (decision.value->'review'->>'decided_at')::timestamptz>=curator.granted_at
          and not exists (select 1 from pg_catalog.jsonb_array_elements(materialized.source_snapshot->'reviews') later(value)
            where later.value->'review'->>'curator_id'=decision.value->'review'->>'curator_id'
              and later.value->'review'->>'subject_sha256'=subject.value->>'sha256'
              and (later.value->'review'->>'decision_sequence')::bigint>
                (decision.value->'review'->>'decision_sequence')::bigint)
      )
    union all
    select 'structure'::text,i.issue_code,i.subject_kind,i.subject_id,i.related_id
      from private.drinking_window_revision_structure_issues(p_version_id) i where i.issue_code<>'empty_version'
    union all
    select 'eligibility'::text,i.issue_code,i.subject_kind,i.subject_id,i.related_id
      from private.drinking_window_revision_eligibility_issues(p_version_id) i;
end;
$$;
revoke all on function private.drinking_window_restore_issues(uuid) from public,anon,authenticated,powersync_role;

create function private.drinking_window_restore_fingerprint(p_version_id uuid)
returns text language sql stable security definer set search_path = '' as $$
  select pg_catalog.encode(extensions.digest(pg_catalog.convert_to(pg_catalog.jsonb_build_object(
    'revision',private.drinking_window_revision_fingerprint(p_version_id),'plan',pg_catalog.to_jsonb(p)
  )::text,'UTF8'),'sha256'),'hex') from private.drinking_window_restore_plans p where p.version_id=p_version_id
$$;
revoke all on function private.drinking_window_restore_fingerprint(uuid) from public,anon,authenticated,powersync_role;

create function private.preview_drinking_window_selective_restore(p_version_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_plan private.drinking_window_restore_plans%rowtype; v_base uuid; v_changes jsonb; v_summary jsonb;
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  select * into v_plan from private.drinking_window_restore_plans where version_id=p_version_id;
  if not found then raise exception using errcode='22023', message='A restore draft is required'; end if;
  select base_version_id into v_base from private.drinking_window_version_lineage where version_id=p_version_id;
  with baseline as (
    select m.identity_key,private.drinking_window_semantic_hash(m.reference_row_id) semantic_sha256,m.reference_row_id from private.drinking_window_version_members m
    where m.version_id=v_base and exists (select 1 from private.drinking_window_version_lineage where version_id=v_base)
    union all
    select private.drinking_window_row_identity_key(r.id),private.drinking_window_semantic_hash(r.id),r.id
    from public.drinking_window_reference_rows r where r.version_id=v_base
      and not exists (select 1 from private.drinking_window_version_lineage where version_id=v_base)
  ), target as (
    select identity_key,private.drinking_window_semantic_hash(reference_row_id) semantic_sha256,reference_row_id
    from private.drinking_window_version_members where version_id=p_version_id
  ), diff as (
    select coalesce(a.identity_key,b.identity_key) identity_key,a.reference_row_id previous_row_id,b.reference_row_id target_row_id,
      case when a.identity_key is null then 'add' when b.identity_key is null then 'remove'
        when a.semantic_sha256 is distinct from b.semantic_sha256 then 'modify' else 'unchanged' end action
    from baseline a full join target b using(identity_key)
  )
  select coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('action',d.action,'identity_key',d.identity_key,
    'previous',pg_catalog.to_jsonb(old_row),'target',pg_catalog.to_jsonb(target_row)) order by d.action,d.identity_key)
      filter(where d.action<>'unchanged'),'[]'::jsonb),
    pg_catalog.jsonb_build_object('additions',count(*) filter(where d.action='add'),
      'corrections',count(*) filter(where d.action='modify'),'removals',count(*) filter(where d.action='remove'),
      'unchanged',count(*) filter(where d.action='unchanged'))
  into v_changes,v_summary from diff d
  left join public.drinking_window_reference_rows old_row on old_row.id=d.previous_row_id
  left join public.drinking_window_reference_rows target_row on target_row.id=d.target_row_id;
  return pg_catalog.jsonb_build_object('version_id',p_version_id,'base_version_id',v_base,
    'target_version_id',v_plan.target_version_id,'rationale',v_plan.rationale,'summary',v_summary,'changes',v_changes,
    'content_sha256',private.drinking_window_restore_fingerprint(p_version_id),
    'issues',coalesce((select pg_catalog.jsonb_agg(pg_catalog.to_jsonb(i) order by i.check_name,i.issue_code,i.subject_id)
      from private.drinking_window_restore_issues(p_version_id) i),'[]'::jsonb));
end;
$$;
revoke all on function private.preview_drinking_window_selective_restore(uuid) from public,anon,authenticated,powersync_role;

create function private.check_drinking_window_selective_restore(p_version_id uuid,p_expected_sha256 text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_user uuid := auth.uid(); v_preview jsonb; v_id uuid; v_count integer;
begin
  perform private.require_enrichment_curator(v_user,'drinking-window');
  lock table public.drinking_window_reference_versions in share row exclusive mode;
  lock table public.drinking_window_reference_rows,public.drinking_window_ageing_groups,
    public.drinking_window_ageing_group_memberships,public.drinking_window_reference_evidence,
    public.enrichment_evidence,public.enrichment_sources,public.enrichment_source_policies,
    public.enrichment_curator_eligibilities,public.enrichment_places,
    public.wine_reference_producers,public.wine_reference_products,public.wine_reference_releases,
    private.drinking_window_version_lineage,private.drinking_window_version_members,
    private.drinking_window_restore_plans in share mode;
  perform private.require_enrichment_curator(v_user,'drinking-window');
  v_preview := private.preview_drinking_window_selective_restore(p_version_id);
  if p_expected_sha256 is null or p_expected_sha256 is distinct from v_preview->>'content_sha256' then
    raise exception using errcode='40001', message='The restore comparison changed; refresh it';
  end if;
  v_count := pg_catalog.jsonb_array_length(v_preview->'issues');
  insert into private.drinking_window_restore_checks(version_id,curator_id,content_sha256,issue_count,impact)
  values(p_version_id,v_user,p_expected_sha256,v_count,v_preview) returning id into v_id;
  return pg_catalog.jsonb_build_object('check_id',v_id,'issue_count',v_count,'impact',v_preview);
end;
$$;
revoke all on function private.check_drinking_window_selective_restore(uuid,text) from public,anon,authenticated,powersync_role;

create function private.publish_drinking_window_selective_restore(p_version_id uuid,p_expected_sha256 text,p_check_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_user uuid := auth.uid(); v_prior private.drinking_window_selective_publications%rowtype;
  v_preview jsonb; v_previous uuid; v_impact uuid; v_published_sha text;
begin
  perform private.require_enrichment_curator(v_user,'drinking-window');
  lock table public.drinking_window_reference_versions in share row exclusive mode;
  lock table public.drinking_window_reference_rows,public.drinking_window_ageing_groups,
    public.drinking_window_ageing_group_memberships,public.drinking_window_reference_evidence,
    public.enrichment_evidence,public.enrichment_sources,public.enrichment_source_policies,
    public.enrichment_curator_eligibilities,public.enrichment_places,
    public.wine_reference_producers,public.wine_reference_products,public.wine_reference_releases,
    private.drinking_window_version_lineage,private.drinking_window_version_members,
    private.drinking_window_restore_plans,private.drinking_window_restore_checks in share row exclusive mode;
  perform private.require_enrichment_curator(v_user,'drinking-window');
  select * into v_prior from private.drinking_window_selective_publications where version_id=p_version_id;
  if found then
    if v_prior.preflight_sha256 is distinct from p_expected_sha256
      or not exists(select 1 from public.drinking_window_reference_versions where id=p_version_id and status='active') then
      raise exception using errcode='23514', message='This restoration is no longer current';
    end if;
    return pg_catalog.jsonb_build_object('version_id',p_version_id,'content_sha256',v_prior.published_sha256,'reused',true);
  end if;
  v_preview := private.preview_drinking_window_selective_restore(p_version_id);
  if p_expected_sha256 is null or p_expected_sha256 is distinct from v_preview->>'content_sha256' then
    raise exception using errcode='40001', message='The restore comparison changed; refresh it';
  end if;
  if pg_catalog.jsonb_array_length(v_preview->'issues')<>0 or not exists(
    select 1 from private.drinking_window_restore_checks c where c.id=p_check_id and c.version_id=p_version_id
      and c.curator_id=v_user and c.content_sha256=p_expected_sha256 and c.issue_count=0
      and c.checked_at>=now()-interval '30 minutes') then
    raise exception using errcode='23514', message='A current successful restore comparison is required';
  end if;
  select id into v_previous from public.drinking_window_reference_versions where status='active';
  v_published_sha := private.drinking_window_revision_fingerprint(p_version_id);
  insert into private.drinking_window_selective_impacts(version_id,curator_id,content_sha256,summary)
  values(p_version_id,v_user,p_expected_sha256,v_preview->'summary') returning id into v_impact;
  perform pg_catalog.set_config('app.drinking_window_selective_commit','on',true);
  perform pg_catalog.set_config('app.drinking_window_publication','on',true);
  update public.drinking_window_reference_versions set status='superseded' where id=v_previous;
  update public.drinking_window_reference_versions set status='active',published_at=now(),content_sha256=v_published_sha
    where id=p_version_id and status='draft';
  if not found then raise exception using errcode='40001', message='The restore draft changed during publication'; end if;
  insert into private.drinking_window_publications(version_id,replaced_version_id,content_sha256,reviewed_household_count)
  values(p_version_id,v_previous,v_published_sha,0);
  insert into private.drinking_window_selective_publications(version_id,curator_id,preflight_sha256,published_sha256,impact_id)
  values(p_version_id,v_user,p_expected_sha256,v_published_sha,v_impact);
  update private.drinking_window_runtime_switch set enabled=true,version_id=p_version_id,changed_at=now() where singleton;
  insert into private.drinking_window_runtime_events(version_id,enabled,reason)
  values(p_version_id,true,'Curator restored a checked previous selective reference version');
  perform pg_catalog.set_config('app.drinking_window_publication','off',true);
  perform pg_catalog.set_config('app.drinking_window_selective_commit','off',true);
  return pg_catalog.jsonb_build_object('version_id',p_version_id,'content_sha256',v_published_sha,
    'replaced_version_id',v_previous,'reused',false);
end;
$$;
revoke all on function private.publish_drinking_window_selective_restore(uuid,text,uuid)
from public,anon,authenticated,powersync_role;

commit;
