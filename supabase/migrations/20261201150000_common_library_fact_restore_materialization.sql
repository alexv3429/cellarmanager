begin;

-- Draft-only restore building block. The existing publication guard remains
-- in force until the atomic release and restoration flows both include facts.
create function private.materialize_common_library_fact_restore(p_version_id uuid,p_expected_sha256 text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_user uuid:=auth.uid(); v_existing private.common_library_fact_materializations%rowtype;
  v_target uuid; v_preview jsonb; v_count integer;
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
    private.drinking_window_revision_changes,private.drinking_window_revision_materializations,
    private.drinking_window_restore_plans,private.drinking_window_publications,
    private.common_library_fact_review_decisions,private.common_library_fact_version_members,
    private.common_library_fact_member_hashes,private.common_library_fact_materializations in share row exclusive mode;
  perform private.require_enrichment_curator(v_user,'drinking-window');
  select p.target_version_id into v_target from private.drinking_window_restore_plans p
    join public.drinking_window_reference_versions v on v.id=p.version_id and v.status='draft' where p.version_id=p_version_id;
  if not found then raise exception using errcode='22023', message='A restore draft is required'; end if;
  v_preview:=public.preview_common_library_fact_restore(p_version_id);
  if p_expected_sha256 is null or p_expected_sha256 is distinct from v_preview->>'content_sha256' then
    raise exception using errcode='40001', message='The restore comparison changed; review it again';
  end if;
  if pg_catalog.jsonb_array_length(v_preview->'issues')<>0 then
    raise exception using errcode='23514', message='The restore comparison still has blocking issues';
  end if;
  select * into v_existing from private.common_library_fact_materializations where version_id=p_version_id;
  if found then
    if v_existing.content_sha256<>p_expected_sha256 or v_existing.curator_id<>v_user or exists (
      (select revision_id from private.common_library_fact_version_members where version_id=p_version_id
       except select revision_id from private.common_library_fact_version_members where version_id=v_target)
      union all
      (select revision_id from private.common_library_fact_version_members where version_id=v_target
       except select revision_id from private.common_library_fact_version_members where version_id=p_version_id)
    ) then raise exception using errcode='40001', message='The prepared fact manifest changed'; end if;
    return pg_catalog.jsonb_build_object('version_id',p_version_id,'member_count',v_existing.member_count,'reused',true,'published',false);
  end if;
  if exists(select 1 from private.common_library_fact_version_members where version_id=p_version_id) then
    raise exception using errcode='23514', message='The draft already has a fact manifest';
  end if;
  insert into private.common_library_fact_version_members(version_id,revision_id)
    select p_version_id,m.revision_id from private.common_library_fact_version_members m where m.version_id=v_target;
  select count(*) into v_count from private.common_library_fact_version_members where version_id=p_version_id;
  insert into private.common_library_fact_materializations(version_id,content_sha256,curator_id,member_count)
    values(p_version_id,p_expected_sha256,v_user,v_count);
  return pg_catalog.jsonb_build_object('version_id',p_version_id,'member_count',v_count,'reused',false,'published',false);
end;
$$;
revoke all on function private.materialize_common_library_fact_restore(uuid,text)
  from public,anon,authenticated,powersync_role,service_role;

-- The earlier draft builder now also depends on the historical hash table.
do $migration$
declare v_definition text;
  v_old text := $old$    private.common_library_fact_materializations in share row exclusive mode;$old$;
  v_new text := $new$    private.common_library_fact_member_hashes,private.common_library_fact_materializations in share row exclusive mode;$new$;
begin
  select pg_catalog.pg_get_functiondef('private.materialize_common_library_fact_revision(uuid,text)'::regprocedure) into v_definition;
  if v_definition is null or (length(v_definition)-length(replace(v_definition,v_old,'')))<>length(v_old) then
    raise exception 'Fact manifest builder changed; refusing unsafe lock replacement';
  end if;
  execute replace(v_definition,v_old,v_new);
end;
$migration$;

commit;
