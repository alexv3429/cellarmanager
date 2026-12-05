begin;

-- A curator-only, read-only view over the existing common knowledge. It does
-- not infer that a source is valid or grant approval/publication rights.
create function public.get_common_library_work_queue(p_offset integer default 0, p_limit integer default 50)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_items jsonb; v_total bigint; v_without_support bigint;
begin
  perform private.require_enrichment_curator(auth.uid(), 'drinking-window');
  if p_offset is null or p_offset < 0 or p_offset > 100000 or p_limit is null or p_limit not between 1 and 100 then
    raise exception using errcode='22023', message='Choose a valid page';
  end if;
  select count(*), count(*) filter (where not exists (
    select 1 from public.common_library_fact_evidence e where e.revision_id=r.id and e.evidence_role='supports'))
    into v_total,v_without_support from public.common_library_fact_revisions r where r.review_status='draft';
  select coalesce(pg_catalog.jsonb_agg(row_data.payload order by row_data.created_at desc,row_data.id),'[]'::jsonb) into v_items
  from (select r.id,r.created_at,pg_catalog.jsonb_build_object('id',r.id,'kind',r.subject_kind,
      'subject_id',coalesce(r.wine_entity_id,r.place_id),'subject_name',private.common_library_fact_subject_label(r.id),
      'family',r.fact_family,'has_support',exists(select 1 from public.common_library_fact_evidence e
        where e.revision_id=r.id and e.evidence_role='supports')) payload
    from public.common_library_fact_revisions r where r.review_status='draft'
    order by r.created_at desc,r.id limit p_limit offset p_offset) row_data;
  return pg_catalog.jsonb_build_object('items',v_items,'total',v_total,'without_support',v_without_support,
    'has_more',p_offset+pg_catalog.jsonb_array_length(v_items)<v_total);
end;
$$;
revoke all on function public.get_common_library_work_queue(integer,integer) from public,anon,authenticated,powersync_role,service_role;
grant execute on function public.get_common_library_work_queue(integer,integer) to authenticated;
commit;
