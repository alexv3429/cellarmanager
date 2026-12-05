begin;

-- Infrastructure for selective, non-duplicating snapshots. This migration
-- does not change the active reference, existing rows or the existing reader.
-- No browser API is granted until preparation, review and publication have
-- been implemented and tested together.
create table private.drinking_window_version_lineage (
    version_id uuid primary key references public.drinking_window_reference_versions(id),
    base_version_id uuid references public.drinking_window_reference_versions(id),
    profile_kind text not null check (profile_kind in ('producer','appellation','region')),
    profile_id uuid not null,
    created_by uuid not null references auth.users(id),
    created_at timestamptz not null default now(),
    check (version_id is distinct from base_version_id)
);

create table private.drinking_window_version_members (
    version_id uuid not null references public.drinking_window_reference_versions(id),
    reference_row_id uuid not null references public.drinking_window_reference_rows(id),
    identity_key text not null check (identity_key ~ '^[0-9a-f]{64}$'),
    subject_sha256 text not null check (subject_sha256 ~ '^[0-9a-f]{64}$'),
    primary key (version_id, reference_row_id),
    unique (version_id, identity_key)
);

create table private.drinking_window_revision_requests (
    request_id uuid primary key,
    created_by uuid not null references auth.users(id),
    version_id uuid not null unique references public.drinking_window_reference_versions(id),
    created_at timestamptz not null default now()
);

-- Explicit changes point to existing draft and published rows; they do not
-- mutate the research draft or turn an unreviewed candidate into advice.
create table private.drinking_window_revision_changes (
    id uuid primary key default pg_catalog.gen_random_uuid(),
    version_id uuid not null references private.drinking_window_version_lineage(version_id),
    action text not null check (action in ('add','modify','remove')),
    identity_key text not null check (identity_key ~ '^[0-9a-f]{64}$'),
    previous_row_id uuid references public.drinking_window_reference_rows(id),
    previous_sha256 text check (previous_sha256 ~ '^[0-9a-f]{64}$'),
    candidate_row_id uuid references public.drinking_window_reference_rows(id),
    candidate_sha256 text check (candidate_sha256 ~ '^[0-9a-f]{64}$'),
    created_by uuid not null references auth.users(id),
    created_at timestamptz not null default now(),
    unique (version_id, identity_key),
    check ((action='add' and previous_row_id is null and previous_sha256 is null
              and candidate_row_id is not null and candidate_sha256 is not null)
        or (action='modify' and previous_row_id is not null and previous_sha256 is not null
              and candidate_row_id is not null and candidate_sha256 is not null)
        or (action='remove' and previous_row_id is not null and previous_sha256 is not null
              and candidate_row_id is null and candidate_sha256 is null))
);

revoke all on private.drinking_window_version_lineage, private.drinking_window_version_members,
private.drinking_window_revision_requests, private.drinking_window_revision_changes
from public, anon, authenticated, powersync_role;

-- Key an applicability by canonical SQL identities, not names or source
-- documents. Group keys are scoped by the other identity dimensions. A
-- changed format or applicability is represented as a removal plus an add.
create function private.drinking_window_row_identity_key(p_row_id uuid)
returns text language sql stable security definer set search_path = '' as $$
    select pg_catalog.encode(extensions.digest(pg_catalog.convert_to(
      pg_catalog.jsonb_build_object(
        'scope',r.scope,'producer',r.producer_id,'product',r.product_id,
        'release',r.release_id,'appellation',r.appellation_id,'region',r.region_id,
        'color',r.wine_color,'vintage',r.vintage_year,'format',r.format_ml,
        'all_at_scope',r.all_at_scope,'group_key',g.group_key
      )::text,'UTF8'),'sha256'),'hex')
    from public.drinking_window_reference_rows r
    left join public.drinking_window_ageing_groups g on g.id=r.ageing_group_id
    where r.id=p_row_id
$$;
revoke all on function private.drinking_window_row_identity_key(uuid)
from public, anon, authenticated, powersync_role;

-- A grouped regional/appellation recommendation also depends on its group,
-- membership and their evidence. A change to any of them invalidates the
-- selected window even when the row's three dates are unchanged.
create function private.drinking_window_selective_subject_hash(p_row_id uuid)
returns text language sql stable security definer set search_path = '' as $$
    select pg_catalog.encode(extensions.digest(pg_catalog.convert_to(
      pg_catalog.jsonb_build_object(
        'row',private.drinking_window_review_subject_hash(r.version_id,'row',r.id),
        'group',case when r.ageing_group_id is null then null
          else private.drinking_window_review_subject_hash(r.version_id,'group',r.ageing_group_id) end,
        'memberships',coalesce((select pg_catalog.jsonb_agg(
          private.drinking_window_review_subject_hash(m.version_id,'membership',m.id) order by m.id)
          from public.drinking_window_ageing_group_memberships m
          where m.group_id=r.ageing_group_id and m.version_id=r.version_id),'[]'::jsonb)
      )::text,'UTF8'),'sha256'),'hex')
    from public.drinking_window_reference_rows r where r.id=p_row_id
$$;
revoke all on function private.drinking_window_selective_subject_hash(uuid)
from public, anon, authenticated, powersync_role;

create function private.guard_drinking_window_version_member()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_destination_status text; v_origin_status text; v_origin_version uuid;
begin
    if tg_op <> 'INSERT' then
      select status into v_destination_status from public.drinking_window_reference_versions
      where id=old.version_id for share;
      if v_destination_status is distinct from 'draft' then
        raise exception using errcode='23514', message='Published snapshot membership is immutable';
      end if;
    end if;
    if tg_op <> 'DELETE' then
      select status into v_destination_status from public.drinking_window_reference_versions
      where id=new.version_id for share;
      if v_destination_status is distinct from 'draft' then
        raise exception using errcode='23514', message='Snapshot membership requires a draft version';
      end if;
      select r.version_id,v.status into v_origin_version,v_origin_status
      from public.drinking_window_reference_rows r
      join public.drinking_window_reference_versions v on v.id=r.version_id
      where r.id=new.reference_row_id for share of r,v;
      if not found then raise exception using errcode='23503', message='Reference row does not exist'; end if;
      if v_origin_version <> new.version_id and v_origin_status not in ('active','superseded') then
        raise exception using errcode='23514', message='A snapshot cannot reference another mutable draft';
      end if;
      new.identity_key := private.drinking_window_row_identity_key(new.reference_row_id);
      new.subject_sha256 := private.drinking_window_selective_subject_hash(new.reference_row_id);
    end if;
    if tg_op='DELETE' then return old; end if;
    return new;
end;
$$;
revoke all on function private.guard_drinking_window_version_member()
from public, anon, authenticated, powersync_role;
create trigger drinking_window_version_members_guard
before insert or update or delete on private.drinking_window_version_members
for each row execute function private.guard_drinking_window_version_member();

-- Lineage is append-only even while the proposal is in preparation. A new
-- attempt gets a new version, so an old review cannot be silently rebased.
create function private.guard_drinking_window_version_lineage()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_status text; v_base_status text;
begin
    if tg_op <> 'INSERT' then
      raise exception using errcode='23514', message='Snapshot lineage is immutable';
    end if;
    select status into v_status from public.drinking_window_reference_versions
    where id=new.version_id for share;
    if v_status is distinct from 'draft' then
      raise exception using errcode='23514', message='Snapshot lineage requires a draft version';
    end if;
    if not ((new.profile_kind='producer' and exists (select 1 from public.wine_reference_producers where id=new.profile_id))
       or (new.profile_kind='appellation' and exists (select 1 from public.enrichment_places where id=new.profile_id and place_type='appellation'))
       or (new.profile_kind='region' and exists (select 1 from public.enrichment_places where id=new.profile_id and place_type in ('region','subregion')))) then
      raise exception using errcode='23514', message='The selected canonical profile does not exist';
    end if;
    if new.base_version_id is not null then
      select status into v_base_status from public.drinking_window_reference_versions
      where id=new.base_version_id for share;
      if v_base_status not in ('active','superseded') or v_base_status is null then
        raise exception using errcode='23514', message='Snapshot base must be a published version';
      end if;
    end if;
    return new;
end;
$$;
revoke all on function private.guard_drinking_window_version_lineage()
from public, anon, authenticated, powersync_role;
create trigger drinking_window_version_lineage_guard
before insert or update or delete on private.drinking_window_version_lineage
for each row execute function private.guard_drinking_window_version_lineage();

-- The legacy publisher only reads rows physically owned by a version. Until
-- the member-aware publisher and reader are both ready, it must never be
-- allowed to publish a selective snapshot as an accidentally empty version.
create function private.block_incomplete_selective_publication()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
    if new.status='active' and old.status is distinct from 'active'
       and exists (select 1 from private.drinking_window_version_lineage l where l.version_id=new.id) then
      raise exception using errcode='23514', message='Selective reference publication is not available yet';
    end if;
    return new;
end;
$$;
revoke all on function private.block_incomplete_selective_publication()
from public, anon, authenticated, powersync_role;
create trigger drinking_window_block_incomplete_selective_publication
before update of status on public.drinking_window_reference_versions
for each row execute function private.block_incomplete_selective_publication();

-- Internal only: establish a baseline without copying facts. A later user
-- workflow must add scoped changes and complete the publication checks.
create function private.prepare_drinking_window_revision(p_request_id uuid,p_profile_kind text,p_profile_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
    v_user uuid := auth.uid(); v_existing private.drinking_window_revision_requests%rowtype;
    v_active uuid; v_new uuid := pg_catalog.gen_random_uuid(); v_number integer;
begin
    perform private.require_enrichment_curator(v_user,'drinking-window');
    if p_request_id is null then
      raise exception using errcode='22023', message='A revision request identifier is required';
    end if;
    lock table public.drinking_window_reference_versions in share row exclusive mode;
    select * into v_existing from private.drinking_window_revision_requests where request_id=p_request_id;
    if found then
      if v_existing.created_by <> v_user then
        raise exception using errcode='42501', message='Revision request belongs to another curator';
      end if;
      if not exists (select 1 from private.drinking_window_version_lineage l
        where l.version_id=v_existing.version_id and l.profile_kind=p_profile_kind and l.profile_id=p_profile_id) then
        raise exception using errcode='23514', message='Revision request already belongs to another profile';
      end if;
      return pg_catalog.jsonb_build_object('version_id',v_existing.version_id,'reused',true);
    end if;
    select id into v_active from public.drinking_window_reference_versions where status='active';
    select coalesce(max(version_number),0)+1 into v_number from public.drinking_window_reference_versions;
    insert into public.drinking_window_reference_versions(id,version_number) values(v_new,v_number);
    insert into private.drinking_window_version_lineage(version_id,base_version_id,profile_kind,profile_id,created_by)
    values(v_new,v_active,p_profile_kind,p_profile_id,v_user);
    if v_active is not null then
      if exists (select 1 from private.drinking_window_version_lineage where version_id=v_active) then
        if exists (
          select 1 from private.drinking_window_version_members m
          join public.drinking_window_reference_rows r on r.id=m.reference_row_id
          where m.version_id=v_active and (
            m.identity_key is distinct from private.drinking_window_row_identity_key(r.id)
            or m.subject_sha256 is distinct from private.drinking_window_selective_subject_hash(r.id)
          )
        ) then
          raise exception using errcode='23514', message='The published baseline has changed and needs review';
        end if;
        insert into private.drinking_window_version_members(version_id,reference_row_id,identity_key,subject_sha256)
        select v_new,reference_row_id,identity_key,subject_sha256
        from private.drinking_window_version_members where version_id=v_active;
      else
        insert into private.drinking_window_version_members(version_id,reference_row_id,identity_key,subject_sha256)
        select v_new,r.id,repeat('0',64),repeat('0',64)
        from public.drinking_window_reference_rows r where r.version_id=v_active;
      end if;
    end if;
    insert into private.drinking_window_revision_requests(request_id,created_by,version_id)
    values(p_request_id,v_user,v_new);
    return pg_catalog.jsonb_build_object('version_id',v_new,'base_version_id',v_active,
      'version_number',v_number,'reused',false);
end;
$$;
revoke all on function private.prepare_drinking_window_revision(uuid,text,uuid)
from public, anon, authenticated, powersync_role;

-- Stage an explicit, optimistic before/after change. Review and publication
-- remain separate; no fact, source, cellar or active switch is modified.
create function private.stage_drinking_window_revision_change(
    p_version_id uuid, p_action text, p_previous_row_id uuid, p_previous_sha256 text,
    p_candidate_row_id uuid, p_candidate_sha256 text
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
    v_user uuid := auth.uid(); v_status text; v_candidate public.drinking_window_reference_rows%rowtype;
    v_old public.drinking_window_reference_rows%rowtype; v_old_member private.drinking_window_version_members%rowtype;
    v_key text; v_existing private.drinking_window_revision_changes%rowtype; v_id uuid;
    v_lineage private.drinking_window_version_lineage%rowtype;
begin
    perform private.require_enrichment_curator(v_user,'drinking-window');
    if p_action is null or p_action not in ('add','modify','remove')
      or (p_action='add' and (p_previous_row_id is not null or p_previous_sha256 is not null or p_candidate_row_id is null))
      or (p_action='modify' and (p_previous_row_id is null or p_candidate_row_id is null))
      or (p_action='remove' and (p_previous_row_id is null or p_candidate_row_id is not null or p_candidate_sha256 is not null)) then
      raise exception using errcode='22023', message='Invalid revision change';
    end if;
    select v.status into v_status from public.drinking_window_reference_versions v
    join private.drinking_window_version_lineage l on l.version_id=v.id
    where v.id=p_version_id for update of v;
    if v_status is distinct from 'draft' then
      raise exception using errcode='23514', message='A selective draft is required';
    end if;
    select * into v_lineage from private.drinking_window_version_lineage where version_id=p_version_id;
    if exists (select 1 from private.drinking_window_version_lineage l where l.version_id=p_version_id
      and l.base_version_id is distinct from (select id from public.drinking_window_reference_versions where status='active')) then
      raise exception using errcode='23514', message='The published baseline changed; prepare a fresh revision';
    end if;
    if p_previous_row_id is not null then
      select * into v_old_member from private.drinking_window_version_members m
      where m.version_id=p_version_id and m.reference_row_id=p_previous_row_id for share;
      if not found then raise exception using errcode='23514', message='The previous window is not in the baseline'; end if;
      select * into v_old from public.drinking_window_reference_rows where id=p_previous_row_id for share;
      if not coalesce(((v_lineage.profile_kind='producer' and v_old.producer_id=v_lineage.profile_id)
          or (v_lineage.profile_kind='appellation' and v_old.scope='appellation' and v_old.appellation_id=v_lineage.profile_id)
          or (v_lineage.profile_kind='region' and v_old.scope='region' and v_old.region_id=v_lineage.profile_id)),false) then
        raise exception using errcode='23514', message='The previous window is outside the selected profile';
      end if;
      if p_previous_sha256 is distinct from v_old_member.subject_sha256
         or p_previous_sha256 is distinct from private.drinking_window_selective_subject_hash(v_old.id)
         or v_old_member.identity_key is distinct from private.drinking_window_row_identity_key(v_old.id) then
        raise exception using errcode='23514', message='The previous window changed; refresh the comparison';
      end if;
      v_key := v_old_member.identity_key;
    end if;
    if p_candidate_row_id is not null then
      select r.* into v_candidate from public.drinking_window_reference_rows r
      join public.drinking_window_reference_versions v on v.id=r.version_id
      where r.id=p_candidate_row_id and v.status='draft' for share of r,v;
      if not found then raise exception using errcode='23514', message='The proposed window must be in a draft'; end if;
      if not coalesce(((v_lineage.profile_kind='producer' and v_candidate.producer_id=v_lineage.profile_id)
          or (v_lineage.profile_kind='appellation' and v_candidate.scope='appellation' and v_candidate.appellation_id=v_lineage.profile_id)
          or (v_lineage.profile_kind='region' and v_candidate.scope='region' and v_candidate.region_id=v_lineage.profile_id)),false) then
        raise exception using errcode='23514', message='The proposed window is outside the selected profile';
      end if;
      if p_candidate_sha256 is distinct from private.drinking_window_selective_subject_hash(v_candidate.id) then
        raise exception using errcode='23514', message='The proposed window changed; refresh the comparison';
      end if;
      if p_action='modify' and v_key is distinct from private.drinking_window_row_identity_key(v_candidate.id) then
        raise exception using errcode='23514', message='A correction must retain the same canonical applicability';
      end if;
      if p_action='add' then v_key := private.drinking_window_row_identity_key(v_candidate.id); end if;
    end if;
    if p_action='add' and exists (select 1 from private.drinking_window_version_members m
      where m.version_id=p_version_id and m.identity_key=v_key) then
      raise exception using errcode='23514', message='This window already exists in the baseline';
    end if;
    select * into v_existing from private.drinking_window_revision_changes
    where version_id=p_version_id and identity_key=v_key;
    if found then
      if v_existing.action=p_action and v_existing.previous_row_id is not distinct from p_previous_row_id
         and v_existing.previous_sha256 is not distinct from p_previous_sha256
         and v_existing.candidate_row_id is not distinct from p_candidate_row_id
         and v_existing.candidate_sha256 is not distinct from p_candidate_sha256 then
        return pg_catalog.jsonb_build_object('change_id',v_existing.id,'reused',true);
      end if;
      raise exception using errcode='23514', message='Another change already targets this window';
    end if;
    insert into private.drinking_window_revision_changes(version_id,action,identity_key,
      previous_row_id,previous_sha256,candidate_row_id,candidate_sha256,created_by)
    values(p_version_id,p_action,v_key,p_previous_row_id,p_previous_sha256,p_candidate_row_id,p_candidate_sha256,v_user)
    returning id into v_id;
    return pg_catalog.jsonb_build_object('change_id',v_id,'reused',false);
end;
$$;
revoke all on function private.stage_drinking_window_revision_change(uuid,text,uuid,text,uuid,text)
from public, anon, authenticated, powersync_role;

-- A later publication transaction must call this while holding its locks.
-- It is intentionally not an authorization to publish or a public endpoint.
create function private.drinking_window_snapshot_issues(p_version_id uuid)
returns table (issue_code text, reference_row_id uuid)
language plpgsql stable security definer set search_path = '' as $$
declare v_lineage private.drinking_window_version_lineage%rowtype; v_active uuid;
begin
    select * into v_lineage from private.drinking_window_version_lineage where version_id=p_version_id;
    if not found then
      return query select 'missing_lineage'::text,null::uuid;
      return;
    end if;
    select id into v_active from public.drinking_window_reference_versions where status='active';
    if v_lineage.base_version_id is distinct from v_active then
      return query select 'stale_base'::text,null::uuid;
    end if;
    return query
      select 'stale_subject'::text,m.reference_row_id
      from private.drinking_window_version_members m
      join public.drinking_window_reference_rows r on r.id=m.reference_row_id
      where m.version_id=p_version_id and m.subject_sha256 is distinct from
        private.drinking_window_selective_subject_hash(r.id)
      union all
      select 'stale_identity'::text,m.reference_row_id
      from private.drinking_window_version_members m
      where m.version_id=p_version_id and m.identity_key is distinct from
        private.drinking_window_row_identity_key(m.reference_row_id)
      union all
      select 'stale_candidate'::text,c.candidate_row_id
      from private.drinking_window_revision_changes c
      join public.drinking_window_reference_rows r on r.id=c.candidate_row_id
      join public.drinking_window_reference_versions v on v.id=r.version_id
      where c.version_id=p_version_id and (v.status <> 'draft'
        or c.candidate_sha256 is distinct from private.drinking_window_selective_subject_hash(r.id)
        or c.identity_key is distinct from private.drinking_window_row_identity_key(r.id))
      union all
      select 'stale_previous'::text,c.previous_row_id
      from private.drinking_window_revision_changes c
      join public.drinking_window_reference_rows r on r.id=c.previous_row_id
      left join private.drinking_window_version_members m
        on m.version_id=c.version_id and m.reference_row_id=c.previous_row_id
      where c.version_id=p_version_id and (m.reference_row_id is null
        or c.previous_sha256 is distinct from m.subject_sha256
        or c.previous_sha256 is distinct from private.drinking_window_selective_subject_hash(r.id));
end;
$$;
revoke all on function private.drinking_window_snapshot_issues(uuid)
from public, anon, authenticated, powersync_role;

-- Structured, exact before/after scope for the future curator UI. This is a
-- preparation preview, not an evidence approval or permission to publish.
create function private.preview_drinking_window_revision(p_version_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_lineage private.drinking_window_version_lineage%rowtype;
begin
    perform private.require_enrichment_curator(auth.uid(),'drinking-window');
    select * into v_lineage from private.drinking_window_version_lineage where version_id=p_version_id;
    if not found then raise exception using errcode='22023', message='A selective revision is required'; end if;
    return pg_catalog.jsonb_build_object(
      'version_id',p_version_id,'base_version_id',v_lineage.base_version_id,
      'profile_kind',v_lineage.profile_kind,'profile_id',v_lineage.profile_id,
      'stage','preparation_only','publication_ready',false,
      'issues',coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'code',i.issue_code,'reference_row_id',i.reference_row_id)
        order by i.issue_code,i.reference_row_id)
        from private.drinking_window_snapshot_issues(p_version_id) i),'[]'::jsonb),
      'changes',coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'change_id',c.id,'action',c.action,'identity_key',c.identity_key,
        'previous',case when old_row.id is null then null else pg_catalog.to_jsonb(old_row) end,
        'candidate',case when proposed.id is null then null else pg_catalog.to_jsonb(proposed) end,
        'previous_sha256',c.previous_sha256,'candidate_sha256',c.candidate_sha256,
        'previous_evidence',coalesce((select pg_catalog.jsonb_agg(e.evidence_id order by e.evidence_id)
          from public.drinking_window_reference_evidence e where e.reference_row_id=old_row.id),'[]'::jsonb),
        'candidate_evidence',coalesce((select pg_catalog.jsonb_agg(e.evidence_id order by e.evidence_id)
          from public.drinking_window_reference_evidence e where e.reference_row_id=proposed.id),'[]'::jsonb)
      ) order by c.created_at,c.id)
      from private.drinking_window_revision_changes c
      left join public.drinking_window_reference_rows old_row on old_row.id=c.previous_row_id
      left join public.drinking_window_reference_rows proposed on proposed.id=c.candidate_row_id
      where c.version_id=p_version_id),'[]'::jsonb)
    );
end;
$$;
revoke all on function private.preview_drinking_window_revision(uuid)
from public, anon, authenticated, powersync_role;

commit;
