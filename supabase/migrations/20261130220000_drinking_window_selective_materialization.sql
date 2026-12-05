begin;

-- Immutable audit links. Sources themselves remain in the existing evidence
-- tables; only newly revised facts and their necessary evidence links are
-- materialized. Unchanged facts remain references to their existing rows.
create table private.drinking_window_revision_group_copies (
  version_id uuid not null references public.drinking_window_reference_versions(id),
  source_group_id uuid not null references public.drinking_window_ageing_groups(id),
  copied_group_id uuid not null references public.drinking_window_ageing_groups(id),
  primary key(version_id,source_group_id), unique(version_id,copied_group_id)
);
create table private.drinking_window_revision_materializations (
  change_id uuid primary key references private.drinking_window_revision_changes(id),
  version_id uuid not null references public.drinking_window_reference_versions(id),
  published_row_id uuid references public.drinking_window_reference_rows(id),
  source_snapshot jsonb not null,
  created_at timestamptz not null default now()
);
revoke all on private.drinking_window_revision_group_copies,private.drinking_window_revision_materializations
from public,anon,authenticated,powersync_role;

create function private.guard_drinking_window_revision_materialization_history()
returns trigger language plpgsql set search_path = '' as $$
begin
  raise exception using errcode='23514', message='Selective publication history is immutable';
end;
$$;
revoke all on function private.guard_drinking_window_revision_materialization_history()
from public,anon,authenticated,powersync_role;
create trigger drinking_window_revision_materialization_history_guard
before update or delete on private.drinking_window_revision_materializations
for each row execute function private.guard_drinking_window_revision_materialization_history();
create trigger drinking_window_revision_group_copy_history_guard
before update or delete on private.drinking_window_revision_group_copies
for each row execute function private.guard_drinking_window_revision_materialization_history();

-- Internal building block only, not an API or a publisher. The future atomic
-- publisher must call it in the same transaction as activation. The explicit
-- transaction flag prevents accidental invocation outside that operation.
create function private.materialize_drinking_window_revision(p_version_id uuid,p_expected_sha256 text)
returns integer language plpgsql security definer set search_path = '' as $$
declare
  v_user uuid := auth.uid(); v_change record; v_row public.drinking_window_reference_rows%rowtype;
  v_group public.drinking_window_ageing_groups%rowtype; v_member public.drinking_window_ageing_group_memberships%rowtype;
  v_group_id uuid; v_member_id uuid; v_row_id uuid; v_snapshot jsonb; v_count integer := 0;
begin
  perform private.require_enrichment_curator(v_user,'drinking-window');
  if pg_catalog.current_setting('app.drinking_window_selective_commit',true) is distinct from 'on' then
    raise exception using errcode='42501', message='Materialization requires the atomic publication transaction';
  end if;
  lock table public.drinking_window_reference_versions in share row exclusive mode;
  lock table public.drinking_window_reference_rows,public.drinking_window_ageing_groups,
    public.drinking_window_ageing_group_memberships,public.drinking_window_reference_evidence,
    public.drinking_window_reference_reviews,public.enrichment_evidence,public.enrichment_sources,
    public.enrichment_source_policies,public.enrichment_curator_eligibilities,
    public.enrichment_places,public.wine_reference_producers,public.wine_reference_products,
    public.wine_reference_releases,private.drinking_window_version_lineage,
    private.drinking_window_version_members,private.drinking_window_revision_changes,
    private.drinking_window_revision_change_notes,private.drinking_window_selective_preflights
    in share row exclusive mode;
  perform private.require_enrichment_curator(v_user,'drinking-window');
  if p_expected_sha256 is null or p_expected_sha256 is distinct from private.drinking_window_revision_fingerprint(p_version_id) then
    raise exception using errcode='40001', message='The revision changed; check it again';
  end if;
  if exists (select 1 from private.drinking_window_revision_readiness_issues(p_version_id)) then
    raise exception using errcode='23514', message='The selective revision still has blocking issues';
  end if;
  if not exists (select 1 from private.drinking_window_selective_preflights p
    where p.version_id=p_version_id and p.curator_id=v_user
      and p.content_sha256=p_expected_sha256 and p.issue_count=0) then
    raise exception using errcode='23514', message='A current successful selective preflight is required';
  end if;
  for v_change in select * from private.drinking_window_revision_changes
    where version_id=p_version_id order by identity_key loop
    if exists (select 1 from private.drinking_window_revision_materializations where change_id=v_change.id) then
      raise exception using errcode='23514', message='The selective revision was already materialized';
    end if;
    -- Preserve the selected facts, source policies, curator decisions and
    -- explanatory notes as an audit snapshot, without copying source records.
    select pg_catalog.jsonb_build_object(
      'change',pg_catalog.to_jsonb(v_change),
      'previous',(select pg_catalog.to_jsonb(r) from public.drinking_window_reference_rows r where r.id=v_change.previous_row_id),
      'candidate',(select pg_catalog.to_jsonb(r) from public.drinking_window_reference_rows r where r.id=v_change.candidate_row_id),
      'group',(select pg_catalog.to_jsonb(g) from public.drinking_window_reference_rows r
        join public.drinking_window_ageing_groups g on g.id=r.ageing_group_id where r.id=v_change.candidate_row_id),
      'members',coalesce((select pg_catalog.jsonb_agg(pg_catalog.to_jsonb(m) order by m.id)
        from public.drinking_window_reference_rows r join public.drinking_window_ageing_group_memberships m
          on m.group_id=r.ageing_group_id and m.version_id=r.version_id where r.id=v_change.candidate_row_id),'[]'::jsonb),
      'approval_subjects',coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'kind',subject.kind,'id',subject.id,'sha256',private.drinking_window_review_subject_hash(subject.version_id,subject.kind,subject.id))
        order by subject.kind,subject.id) from (
          select r.version_id,'row'::text kind,r.id from public.drinking_window_reference_rows r where r.id=v_change.candidate_row_id
          union all
          select r.version_id,'group'::text,r.ageing_group_id from public.drinking_window_reference_rows r
            where r.id=v_change.candidate_row_id and r.ageing_group_id is not null
          union all
          select m.version_id,'membership'::text,m.id from public.drinking_window_reference_rows r
            join public.drinking_window_ageing_group_memberships m on m.group_id=r.ageing_group_id and m.version_id=r.version_id
            where r.id=v_change.candidate_row_id
        ) subject),'[]'::jsonb),
      'evidence',coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'link',pg_catalog.to_jsonb(l),'evidence',pg_catalog.to_jsonb(e),
        'source',pg_catalog.to_jsonb(s),'policy',pg_catalog.to_jsonb(p)) order by l.id)
        from public.drinking_window_reference_rows r join public.drinking_window_reference_evidence l
          on l.version_id=r.version_id and (l.reference_row_id=r.id or l.ageing_group_id=r.ageing_group_id
            or l.membership_id in (select m.id from public.drinking_window_ageing_group_memberships m
              where m.group_id=r.ageing_group_id and m.version_id=r.version_id))
        join public.enrichment_evidence e on e.id=l.evidence_id
        join public.enrichment_sources s on s.id=e.source_id
        join public.enrichment_source_policies p on p.id=e.source_policy_id
        where r.id=v_change.candidate_row_id),'[]'::jsonb),
      'reviews',coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'review',pg_catalog.to_jsonb(review),'curator',pg_catalog.to_jsonb(curator)) order by review.decision_sequence)
        from public.drinking_window_reference_rows r join public.drinking_window_reference_reviews review
          on review.version_id=r.version_id and (review.reference_row_id=r.id or review.ageing_group_id=r.ageing_group_id
            or review.membership_id in (select m.id from public.drinking_window_ageing_group_memberships m
              where m.group_id=r.ageing_group_id and m.version_id=r.version_id))
        join public.enrichment_curator_eligibilities curator on curator.user_id=review.curator_id
        where r.id=v_change.candidate_row_id),'[]'::jsonb),
      'notes',coalesce((select pg_catalog.jsonb_agg(pg_catalog.to_jsonb(n) order by n.id)
        from private.drinking_window_revision_change_notes n where n.change_id=v_change.id),'[]'::jsonb)
    ) into v_snapshot;
    if v_change.previous_row_id is not null then
      delete from private.drinking_window_version_members
        where version_id=p_version_id and reference_row_id=v_change.previous_row_id;
      if not found then raise exception using errcode='40001', message='The baseline changed during materialization'; end if;
    end if;
    v_row_id := null;
    if v_change.candidate_row_id is not null then
      select * into strict v_row from public.drinking_window_reference_rows where id=v_change.candidate_row_id;
      v_group_id := null;
      if v_row.ageing_group_id is not null then
        select copied_group_id into v_group_id from private.drinking_window_revision_group_copies
        where version_id=p_version_id and source_group_id=v_row.ageing_group_id;
        if v_group_id is null then
          select * into strict v_group from public.drinking_window_ageing_groups where id=v_row.ageing_group_id;
          v_group_id := pg_catalog.gen_random_uuid();
          insert into public.drinking_window_ageing_groups(id,version_id,scope,region_id,wine_color,group_key,definition,producer_id,appellation_id)
          values(v_group_id,p_version_id,v_group.scope,v_group.region_id,v_group.wine_color,v_group.group_key,v_group.definition,v_group.producer_id,v_group.appellation_id);
          insert into private.drinking_window_revision_group_copies(version_id,source_group_id,copied_group_id)
          values(p_version_id,v_group.id,v_group_id);
          insert into public.drinking_window_reference_evidence(version_id,ageing_group_id,evidence_id,claim_part,evidence_role)
          select p_version_id,v_group_id,evidence_id,claim_part,evidence_role from public.drinking_window_reference_evidence
          where version_id=v_group.version_id and ageing_group_id=v_group.id;
          for v_member in select * from public.drinking_window_ageing_group_memberships
            where version_id=v_group.version_id and group_id=v_group.id order by id loop
            v_member_id := pg_catalog.gen_random_uuid();
            insert into public.drinking_window_ageing_group_memberships(id,version_id,group_id,member_kind,member_place_id,
              member_product_id,member_release_id,first_vintage_year,last_vintage_year,rationale)
            values(v_member_id,p_version_id,v_group_id,v_member.member_kind,v_member.member_place_id,
              v_member.member_product_id,v_member.member_release_id,v_member.first_vintage_year,v_member.last_vintage_year,v_member.rationale);
            insert into public.drinking_window_reference_evidence(version_id,membership_id,evidence_id,claim_part,evidence_role)
            select p_version_id,v_member_id,evidence_id,claim_part,evidence_role from public.drinking_window_reference_evidence
            where version_id=v_group.version_id and membership_id=v_member.id;
          end loop;
        end if;
      end if;
      v_row_id := pg_catalog.gen_random_uuid();
      insert into public.drinking_window_reference_rows(id,version_id,scope,producer_id,product_id,release_id,appellation_id,
        region_id,wine_color,vintage_year,ageing_group_id,all_at_scope,first_trial_year,best_start_year,best_end_year,rationale,format_ml)
      values(v_row_id,p_version_id,v_row.scope,v_row.producer_id,v_row.product_id,v_row.release_id,v_row.appellation_id,
        v_row.region_id,v_row.wine_color,v_row.vintage_year,v_group_id,v_row.all_at_scope,v_row.first_trial_year,
        v_row.best_start_year,v_row.best_end_year,v_row.rationale,v_row.format_ml);
      insert into public.drinking_window_reference_evidence(version_id,reference_row_id,evidence_id,claim_part,evidence_role)
      select p_version_id,v_row_id,evidence_id,claim_part,evidence_role from public.drinking_window_reference_evidence
      where version_id=v_row.version_id and reference_row_id=v_row.id;
      insert into private.drinking_window_version_members(version_id,reference_row_id,identity_key,subject_sha256)
      values(p_version_id,v_row_id,repeat('0',64),repeat('0',64));
    end if;
    insert into private.drinking_window_revision_materializations(change_id,version_id,published_row_id,source_snapshot)
    values(v_change.id,p_version_id,v_row_id,v_snapshot);
    v_count := v_count+1;
  end loop;
  return v_count;
end;
$$;
revoke all on function private.materialize_drinking_window_revision(uuid,text)
from public,anon,authenticated,powersync_role;

commit;
