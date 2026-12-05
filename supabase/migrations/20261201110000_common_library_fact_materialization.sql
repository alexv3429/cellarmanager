begin;

-- Audit only the identity and fingerprint of the prepared manifest. Facts,
-- their evidence and identities remain in their existing normalized tables.
create table private.common_library_fact_materializations (
  version_id uuid primary key references private.drinking_window_version_lineage(version_id),
  content_sha256 text not null check(content_sha256 ~ '^[0-9a-f]{64}$'),
  curator_id uuid not null references auth.users(id),
  member_count integer not null check(member_count>=0),
  created_at timestamptz not null default now()
);
revoke all on private.common_library_fact_materializations from public,anon,authenticated,powersync_role,service_role;
create trigger common_library_fact_materializations_immutable before update or delete
  on private.common_library_fact_materializations for each row execute function private.reject_drinking_window_shadow_update();

-- Internal draft-only building block. A future guarded publisher must call it
-- in the SAME transaction as activation after reviewing impact and restore.
-- No public function grants access, and the publication guard remains intact.
create function private.materialize_common_library_fact_revision(p_version_id uuid,p_expected_sha256 text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_user uuid:=auth.uid(); v_existing private.common_library_fact_materializations%rowtype;
  v_base uuid; v_count integer; v_hash text;
begin
  perform private.require_enrichment_curator(v_user,'drinking-window');
  if pg_catalog.current_setting('app.common_library_fact_materialization',true) is distinct from 'on' then
    raise exception using errcode='42501', message='Fact materialization requires the atomic publication transaction';
  end if;
  lock table public.drinking_window_reference_versions in share row exclusive mode;
  lock table public.drinking_window_reference_rows,public.drinking_window_ageing_groups,
    public.drinking_window_ageing_group_memberships,public.drinking_window_reference_evidence,
    public.drinking_window_reference_reviews,public.enrichment_evidence,public.enrichment_sources,
    public.enrichment_source_policies,public.enrichment_curator_eligibilities,public.enrichment_places,
    public.wine_reference_entities,public.wine_reference_producers,public.wine_reference_products,
    public.wine_reference_releases,public.wine_reference_packages,public.common_library_fact_revisions,
    public.common_library_narrative_facts,public.common_library_grape_facts,public.common_library_structure_facts,
    public.common_library_fact_evidence,private.drinking_window_version_lineage,private.drinking_window_version_members,
    private.drinking_window_revision_changes,private.common_library_fact_revision_changes,
    private.common_library_fact_review_decisions,private.common_library_fact_version_members,
    private.common_library_fact_materializations in share row exclusive mode;
  perform private.require_enrichment_curator(v_user,'drinking-window');
  select l.base_version_id into v_base from private.drinking_window_version_lineage l
    join public.drinking_window_reference_versions v on v.id=l.version_id and v.status='draft' where l.version_id=p_version_id;
  if not found then raise exception using errcode='22023', message='A selective draft is required'; end if;
  v_hash:=private.common_library_fact_revision_fingerprint(p_version_id);
  if p_expected_sha256 is null or p_expected_sha256 is distinct from v_hash then
    raise exception using errcode='40001', message='The fact comparison changed; review it again';
  end if;
  if exists(select 1 from private.common_library_fact_revision_issues(p_version_id)) then
    raise exception using errcode='23514', message='The fact comparison still has blocking issues';
  end if;
  select * into v_existing from private.common_library_fact_materializations where version_id=p_version_id;
  if found then
    if v_existing.content_sha256<>v_hash or v_existing.curator_id<>v_user or exists (
      (select m.revision_id from private.common_library_fact_version_members m where m.version_id=p_version_id
       except (select m.revision_id from private.common_library_fact_version_members m where m.version_id=v_base
         and not exists(select 1 from private.common_library_fact_revision_changes c
           where c.version_id=p_version_id and c.previous_revision_id=m.revision_id)
         union select c.candidate_revision_id from private.common_library_fact_revision_changes c where c.version_id=p_version_id))
      union all
      ((select m.revision_id from private.common_library_fact_version_members m where m.version_id=v_base
         and not exists(select 1 from private.common_library_fact_revision_changes c
           where c.version_id=p_version_id and c.previous_revision_id=m.revision_id)
         union select c.candidate_revision_id from private.common_library_fact_revision_changes c where c.version_id=p_version_id)
       except select m.revision_id from private.common_library_fact_version_members m where m.version_id=p_version_id)
    ) then raise exception using errcode='40001', message='The prepared fact manifest changed'; end if;
    return pg_catalog.jsonb_build_object('version_id',p_version_id,'member_count',v_existing.member_count,'reused',true,'published',false);
  end if;
  if exists(select 1 from private.common_library_fact_version_members where version_id=p_version_id) then
    raise exception using errcode='23514', message='The draft already has a fact manifest';
  end if;
  insert into private.common_library_fact_version_members(version_id,revision_id)
    select p_version_id,m.revision_id from private.common_library_fact_version_members m
    where m.version_id=v_base and not exists(select 1 from private.common_library_fact_revision_changes c
      where c.version_id=p_version_id and c.previous_revision_id=m.revision_id)
    union select p_version_id,c.candidate_revision_id from private.common_library_fact_revision_changes c where c.version_id=p_version_id;
  select count(*) into v_count from private.common_library_fact_version_members where version_id=p_version_id;
  insert into private.common_library_fact_materializations(version_id,content_sha256,curator_id,member_count)
    values(p_version_id,v_hash,v_user,v_count);
  return pg_catalog.jsonb_build_object('version_id',p_version_id,'member_count',v_count,'reused',false,'published',false);
end;
$$;
revoke all on function private.materialize_common_library_fact_revision(uuid,text)
  from public,anon,authenticated,powersync_role,service_role;

commit;
