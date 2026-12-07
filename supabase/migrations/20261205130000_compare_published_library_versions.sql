begin;

-- Read-only inspection: a comparison never creates a restore plan, changes a
-- version, or grants permission to restore. The existing guarded restore flow
-- remains mandatory after the curator decides to proceed.
create function public.compare_common_library_versions(p_target_version_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_base uuid; v_windows jsonb; v_window_summary jsonb; v_facts jsonb; v_fact_summary jsonb;
begin
  perform private.require_enrichment_curator(auth.uid(), 'drinking-window');
  select id into v_base from public.drinking_window_reference_versions where status='active';
  if v_base is null or not exists (
    select 1 from public.drinking_window_reference_versions v
    join private.drinking_window_publications p on p.version_id=v.id
    where v.id=p_target_version_id and v.status='superseded' and p.content_sha256=v.content_sha256
  ) then raise exception using errcode='22023', message='Choose a previously published reference version'; end if;
  if exists (
    select 1 from private.common_library_fact_version_members m
    where m.version_id in (v_base,p_target_version_id)
    group by m.version_id,private.common_library_fact_root(m.revision_id)
    having private.common_library_fact_root(m.revision_id) is null or count(*)>1
  ) then raise exception using errcode='23514', message='The historical information lineage is ambiguous'; end if;

  with versions as (select v_base as id union all select p_target_version_id), rows_by_version as (
    select m.version_id,m.identity_key,private.drinking_window_semantic_hash(m.reference_row_id) as semantic_sha256,m.reference_row_id
    from private.drinking_window_version_members m join versions v on v.id=m.version_id
    where exists (select 1 from private.drinking_window_version_lineage l where l.version_id=m.version_id)
    union all
    select r.version_id,private.drinking_window_row_identity_key(r.id),private.drinking_window_semantic_hash(r.id),r.id
    from public.drinking_window_reference_rows r join versions v on v.id=r.version_id
    where not exists (select 1 from private.drinking_window_version_lineage l where l.version_id=r.version_id)
  ), baseline as (select * from rows_by_version where version_id=v_base),
  target as (select * from rows_by_version where version_id=p_target_version_id), diff as (
    select coalesce(a.identity_key,b.identity_key) identity_key,a.reference_row_id previous_id,b.reference_row_id target_id,
      case when a.identity_key is null then 'add' when b.identity_key is null then 'remove'
        when a.semantic_sha256 is distinct from b.semantic_sha256 then 'modify' else 'unchanged' end action
    from baseline a full join target b using(identity_key)
  )
  select coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('action',d.action,
      'previous',pg_catalog.to_jsonb(old_row),'target',pg_catalog.to_jsonb(target_row),
      'producer_name',producer.canonical_name,'product_name',product.canonical_name,
      'appellation_name',appellation.canonical_name,'region_name',region.canonical_name)
      order by d.action,d.identity_key) filter(where d.action<>'unchanged'),'[]'::jsonb),
    pg_catalog.jsonb_build_object('additions',count(*) filter(where d.action='add'),
      'corrections',count(*) filter(where d.action='modify'),'removals',count(*) filter(where d.action='remove'),
      'unchanged',count(*) filter(where d.action='unchanged'))
  into v_windows,v_window_summary from diff d
  left join public.drinking_window_reference_rows old_row on old_row.id=d.previous_id
  left join public.drinking_window_reference_rows target_row on target_row.id=d.target_id
  left join public.wine_reference_producers producer on producer.id=coalesce(target_row.producer_id,old_row.producer_id)
  left join public.wine_reference_products product on product.id=coalesce(target_row.product_id,old_row.product_id)
  left join public.enrichment_places appellation on appellation.id=coalesce(target_row.appellation_id,old_row.appellation_id)
  left join public.enrichment_places region on region.id=coalesce(target_row.region_id,old_row.region_id);

  with baseline as (select revision_id,private.common_library_fact_root(revision_id) root
      from private.common_library_fact_version_members where version_id=v_base),
  target as (select revision_id,private.common_library_fact_root(revision_id) root
      from private.common_library_fact_version_members where version_id=p_target_version_id), diff as (
    select coalesce(a.root,b.root) root,a.revision_id previous_id,b.revision_id target_id,
      case when a.revision_id is null then 'add' when b.revision_id is null then 'remove'
        when a.revision_id<>b.revision_id then 'modify' else 'unchanged' end action
    from baseline a full join target b using(root)
  )
  select coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('action',action,
      'previous',private.common_library_fact_preview_detail(previous_id),
      'target',private.common_library_fact_preview_detail(target_id)) order by action,root)
      filter(where action<>'unchanged'),'[]'::jsonb),
    pg_catalog.jsonb_build_object('additions',count(*) filter(where action='add'),
      'corrections',count(*) filter(where action='modify'),'removals',count(*) filter(where action='remove'),
      'unchanged',count(*) filter(where action='unchanged'))
  into v_facts,v_fact_summary from diff;
  return pg_catalog.jsonb_build_object('target_version_id',p_target_version_id,'base_version_id',v_base,
    'summary',v_window_summary,'changes',v_windows,'fact_summary',v_fact_summary,'fact_changes',v_facts);
end;
$$;
revoke all on function public.compare_common_library_versions(uuid) from public,anon,authenticated,powersync_role,service_role;
grant execute on function public.compare_common_library_versions(uuid) to authenticated;
commit;
