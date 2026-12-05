begin;

-- Resolve a fact to its canonical top-level profile using the existing graph.
-- This is recomputed during preview so a product reassigned to another
-- producer cannot be published under a stale profile selection.
create function private.common_library_fact_profile(p_revision_id uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select pg_catalog.jsonb_build_object('kind',case when r.subject_kind in ('region','appellation') then r.subject_kind else 'producer' end,
    'id',case r.subject_kind
      when 'region' then r.place_id when 'appellation' then r.place_id when 'producer' then r.wine_entity_id
      when 'product' then (select p.producer_id from public.wine_reference_products p where p.id=r.wine_entity_id)
      when 'release' then (select p.producer_id from public.wine_reference_releases rel
        join public.wine_reference_products p on p.id=rel.product_id where rel.id=r.wine_entity_id)
      when 'package' then (select p.producer_id from public.wine_reference_packages pkg
        join public.wine_reference_releases rel on rel.id=pkg.release_id
        join public.wine_reference_products p on p.id=rel.product_id where pkg.id=r.wine_entity_id) end)
  from public.common_library_fact_revisions r where r.id=p_revision_id
$$;
revoke all on function private.common_library_fact_profile(uuid) from public,anon,authenticated,powersync_role,service_role;

do $migration$
declare v_definition text;
  v_old_issue text := $old$    union all select 'stale_candidate',c.candidate_revision_id from private.common_library_fact_revision_changes c$old$;
  v_new_issue text := $new$    union all select 'candidate_scope_changed',c.candidate_revision_id from private.common_library_fact_revision_changes c
      where c.version_id=p_version_id and private.common_library_fact_profile(c.candidate_revision_id) is distinct from
        pg_catalog.jsonb_build_object('kind',v_lineage.profile_kind,'id',v_lineage.profile_id)
    union all select 'stale_candidate',c.candidate_revision_id from private.common_library_fact_revision_changes c$new$;
  v_old_candidate text := $old$'candidate',private.common_library_fact_review_fingerprint(c.candidate_revision_id),$old$;
  v_new_candidate text := $new$'candidate',private.common_library_fact_review_fingerprint(c.candidate_revision_id),
      'candidate_profile',private.common_library_fact_profile(c.candidate_revision_id),$new$;
  v_old_base text := $old$'sha256',private.common_library_fact_review_fingerprint(m.revision_id)) order by m.revision_id)$old$;
  v_new_base text := $new$'sha256',private.common_library_fact_review_fingerprint(m.revision_id),
      'profile',private.common_library_fact_profile(m.revision_id)) order by m.revision_id)$new$;
begin
  select pg_catalog.pg_get_functiondef('private.common_library_fact_revision_issues(uuid)'::regprocedure) into v_definition;
  if v_definition is null or (length(v_definition)-length(replace(v_definition,v_old_issue,'')))<>length(v_old_issue) then
    raise exception 'Fact issue checks changed; refusing unsafe scope replacement';
  end if;
  execute replace(v_definition,v_old_issue,v_new_issue);
  select pg_catalog.pg_get_functiondef('private.common_library_fact_revision_fingerprint(uuid)'::regprocedure) into v_definition;
  if v_definition is null or (length(v_definition)-length(replace(v_definition,v_old_candidate,'')))<>length(v_old_candidate)
    or (length(v_definition)-length(replace(v_definition,v_old_base,'')))<>length(v_old_base) then
    raise exception 'Fact fingerprint changed; refusing unsafe scope replacement';
  end if;
  execute replace(replace(v_definition,v_old_candidate,v_new_candidate),v_old_base,v_new_base);
end;
$migration$;

commit;
