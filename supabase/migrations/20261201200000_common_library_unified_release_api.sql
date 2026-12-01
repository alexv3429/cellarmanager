begin;

create function private.common_library_fact_subject_label(p_revision_id uuid)
returns text language sql stable security definer set search_path = '' as $$
  select case r.subject_kind
    when 'producer' then (select p.canonical_name from public.wine_reference_producers p where p.id=r.wine_entity_id)
    when 'product' then (select concat_ws(' · ',producer.canonical_name,p.canonical_name) from public.wine_reference_products p
      join public.wine_reference_producers producer on producer.id=p.producer_id where p.id=r.wine_entity_id)
    when 'release' then (select concat_ws(' · ',producer.canonical_name,p.canonical_name,coalesce(rel.vintage_year::text,rel.release_designator))
      from public.wine_reference_releases rel join public.wine_reference_products p on p.id=rel.product_id
      join public.wine_reference_producers producer on producer.id=p.producer_id where rel.id=r.wine_entity_id)
    when 'package' then (select concat_ws(' · ',producer.canonical_name,p.canonical_name,coalesce(rel.vintage_year::text,rel.release_designator),pkg.volume_ml::text||' ml')
      from public.wine_reference_packages pkg join public.wine_reference_releases rel on rel.id=pkg.release_id
      join public.wine_reference_products p on p.id=rel.product_id join public.wine_reference_producers producer on producer.id=p.producer_id
      where pkg.id=r.wine_entity_id)
    else (select p.canonical_name from public.enrichment_places p where p.id=r.place_id) end
  from public.common_library_fact_revisions r where r.id=p_revision_id
$$;
revoke all on function private.common_library_fact_subject_label(uuid) from public,anon,authenticated,powersync_role,service_role;

-- Enrich the comparison display with the already-existing canonical identity.
do $migration$
declare v_definition text;
  v_old text := $old$'id',r.id,'subject_kind',r.subject_kind,$old$;
  v_new text := $new$'id',r.id,'subject_name',private.common_library_fact_subject_label(r.id),'subject_kind',r.subject_kind,$new$;
begin
  select pg_catalog.pg_get_functiondef('private.common_library_fact_preview_detail(uuid)'::regprocedure) into v_definition;
  if v_definition is null or (length(v_definition)-length(replace(v_definition,v_old,'')))<>length(v_old) then
    raise exception 'Fact comparison changed; refusing unsafe identity label replacement';
  end if;
  execute replace(v_definition,v_old,v_new);
end;
$migration$;

create or replace function public.get_common_library_selective_revisions()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  return pg_catalog.jsonb_build_object('items',coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
    'version_id',v.id,'version_number',v.version_number,'profile_kind',l.profile_kind,'profile_id',l.profile_id,
    'profile_name',case when l.profile_kind='producer' then
      (select p.canonical_name from public.wine_reference_producers p where p.id=l.profile_id)
      else (select p.canonical_name from public.enrichment_places p where p.id=l.profile_id) end,
    'revision_type',case when exists(select 1 from private.common_library_fact_revision_changes f where f.version_id=v.id)
      then case when exists(select 1 from private.drinking_window_revision_changes w where w.version_id=v.id) then 'mixed' else 'fact' end
      else 'window' end,
    'change_count',(select count(*) from private.drinking_window_revision_changes c where c.version_id=v.id)
      +(select count(*) from private.common_library_fact_revision_changes f where f.version_id=v.id)
  ) order by v.version_number desc) from public.drinking_window_reference_versions v
  join private.drinking_window_version_lineage l on l.version_id=v.id
  where v.status='draft' and l.profile_kind in ('producer','appellation','region')),'[]'::jsonb));
end;
$$;

create or replace function public.get_common_library_publication_history()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  return pg_catalog.jsonb_build_object('items',coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
    'version_id',v.id,'version_number',v.version_number,'status',v.status,'published_at',v.published_at,
    'fact_count',(select count(*) from private.common_library_fact_version_members f where f.version_id=v.id),
    'window_count',case when l.version_id is null then
      (select count(*) from public.drinking_window_reference_rows r where r.version_id=v.id)
      else (select count(*) from private.drinking_window_version_members m where m.version_id=v.id) end
  ) order by v.version_number desc) from public.drinking_window_reference_versions v
    left join private.drinking_window_version_lineage l on l.version_id=v.id where v.status in ('active','superseded')),'[]'::jsonb),
    'restores',coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
      'version_id',v.id,'target_number',target.version_number,'rationale',p.rationale
    ) order by v.version_number desc) from private.drinking_window_restore_plans p
    join public.drinking_window_reference_versions v on v.id=p.version_id and v.status='draft'
    join public.drinking_window_reference_versions target on target.id=p.target_version_id),'[]'::jsonb));
end;
$$;

-- Keep the existing enriched window comparison and add fact differences when
-- any fact-bearing historical version exists. A shared version is always
-- restored as one complete state, never as a window-only approximation.
do $migration$
declare v_definition text;
  v_old text := $old$CREATE OR REPLACE FUNCTION public.preview_common_library_restore($old$;
  v_new text := $new$CREATE OR REPLACE FUNCTION private.preview_common_library_window_restore($new$;
begin
  select pg_catalog.pg_get_functiondef('public.preview_common_library_restore(uuid)'::regprocedure) into v_definition;
  if v_definition is null or (length(v_definition)-length(replace(v_definition,v_old,'')))<>length(v_old) then
    raise exception 'Restore preview changed; refusing unsafe combined comparison replacement'; end if;
  execute replace(v_definition,v_old,v_new);
end;
$migration$;
revoke all on function private.preview_common_library_window_restore(uuid) from public,anon,authenticated,powersync_role,service_role;

create function private.common_library_has_published_facts()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists(select 1 from private.common_library_fact_version_members m
    join public.drinking_window_reference_versions v on v.id=m.version_id where v.status in ('active','superseded'))
$$;
revoke all on function private.common_library_has_published_facts() from public,anon,authenticated,powersync_role,service_role;

create or replace function public.preview_common_library_restore(p_version_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_window jsonb; v_fact jsonb; v_issues jsonb;
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  v_window:=private.preview_common_library_window_restore(p_version_id);
  if not private.common_library_has_published_facts() then return v_window||pg_catalog.jsonb_build_object('fact_aware',false); end if;
  v_fact:=public.preview_common_library_fact_restore(p_version_id);
  select coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('issue_code',i.value->>'code',
    'subject_id',i.value->'revision_id') order by i.value->>'code'),'[]'::jsonb) into v_issues
    from pg_catalog.jsonb_array_elements(v_fact->'issues') i(value);
  return v_window||pg_catalog.jsonb_build_object('fact_aware',true,'content_sha256',v_fact->>'content_sha256',
    'issues',v_issues,'fact_summary',v_fact->'fact_summary','fact_changes',v_fact->'fact_changes');
end;
$$;
create or replace function public.check_common_library_restore(p_version_id uuid,p_expected_sha256 text)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  if private.common_library_has_published_facts() then
    return private.check_common_library_fact_release(p_version_id,p_expected_sha256,'restore'); end if;
  return private.check_drinking_window_selective_restore(p_version_id,p_expected_sha256);
end;
$$;
create or replace function public.publish_common_library_restore(p_version_id uuid,p_expected_sha256 text,p_check_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  if private.common_library_has_published_facts() then
    return private.publish_common_library_fact_release(p_version_id,p_expected_sha256,p_check_id,'restore'); end if;
  return private.publish_drinking_window_selective_restore(p_version_id,p_expected_sha256,p_check_id);
end;
$$;

commit;
