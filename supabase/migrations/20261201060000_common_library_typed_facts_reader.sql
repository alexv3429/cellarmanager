begin;

-- Curators can inspect typed SQL knowledge without coupling it to a cellar or
-- treating an imported JSON document as the reference. This is read-only and
-- intentionally separate from the not-yet-implemented publishing workflow.
create function public.get_common_library_subject_facts(p_kind text,p_subject_id uuid,p_limit integer default 50,p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_items jsonb; v_total bigint; v_exists boolean;
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  if p_kind not in ('producer','product','release','package','appellation','region') or p_subject_id is null
    or p_limit is null or p_limit not between 1 and 100 or p_offset is null or p_offset not between 0 and 100000 then
    raise exception using errcode='22023', message='Choose a common subject and a valid page';
  end if;
  if p_kind in ('producer','product','release','package') then
    select exists(select 1 from public.wine_reference_entities where id=p_subject_id and entity_type=p_kind) into v_exists;
  else
    select exists(select 1 from public.enrichment_places where id=p_subject_id and
      ((p_kind='region' and place_type in ('region','subregion')) or (p_kind='appellation' and place_type='appellation'))) into v_exists;
  end if;
  if not v_exists then raise exception using errcode='22023', message='Choose an existing common subject'; end if;
  select count(*) into v_total from public.common_library_fact_revisions r
    where r.subject_kind=p_kind and coalesce(r.wine_entity_id,r.place_id)=p_subject_id;
  select coalesce(pg_catalog.jsonb_agg(item.payload order by item.created_at desc,item.id),'[]'::jsonb) into v_items
  from (
    select r.id,r.created_at,pg_catalog.jsonb_build_object(
      'id',r.id,'family',r.fact_family,'origin',r.assertion_origin,'status',r.review_status,
      'published',exists(select 1 from private.common_library_fact_version_members member
        join public.drinking_window_reference_versions version on version.id=member.version_id and version.status='active'
        where member.revision_id=r.id),
      'predecessor_id',r.predecessor_id,'first_vintage_year',r.first_vintage_year,'last_vintage_year',r.last_vintage_year,
      'wine_color',r.wine_color,'confidence',r.confidence,'review_reason',r.review_reason,'created_at',r.created_at,
      'narrative',case when narrative.revision_id is not null then pg_catalog.jsonb_build_object(
        'language',narrative.language,'history',narrative.history_text,'terroir',narrative.terroir_text,
        'vinification',narrative.vinification_text,'ageing',narrative.ageing_text,'service',narrative.service_text,
        'pairing',narrative.pairing_text,'style',narrative.style_text) else null end,
      'grape',case when grape.revision_id is not null then pg_catalog.jsonb_build_object('name',grape.grape_name,'percentage',grape.percentage) else null end,
      'structure',case when structure.revision_id is not null then pg_catalog.jsonb_build_object(
        'body',structure.body,'acidity',structure.acidity,'tannin',structure.tannin,'sweetness',structure.sweetness,
        'alcohol',structure.alcohol,'freshness',structure.freshness,'savory',structure.savory) else null end,
      'sources',coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'name',source.source_name,'url',evidence.source_record_url,'role',link.evidence_role,
        'review_status',evidence.review_status,'reuse_right',policy.cross_household_reuse_right)
        order by source.source_name,evidence.id,link.evidence_role)
        from public.common_library_fact_evidence link
        join public.enrichment_evidence evidence on evidence.id=link.evidence_id
        join public.enrichment_sources source on source.id=evidence.source_id
        join public.enrichment_source_policies policy on policy.id=evidence.source_policy_id and policy.source_id=evidence.source_id
        where link.revision_id=r.id),'[]'::jsonb)
    ) payload
    from public.common_library_fact_revisions r
    left join public.common_library_narrative_facts narrative on narrative.revision_id=r.id
    left join public.common_library_grape_facts grape on grape.revision_id=r.id
    left join public.common_library_structure_facts structure on structure.revision_id=r.id
    where r.subject_kind=p_kind and coalesce(r.wine_entity_id,r.place_id)=p_subject_id
    order by r.created_at desc,r.id limit p_limit offset p_offset
  ) item;
  return pg_catalog.jsonb_build_object('items',v_items,'has_more',p_offset+pg_catalog.jsonb_array_length(v_items)<v_total);
end;
$$;
revoke all on function public.get_common_library_subject_facts(text,uuid,integer,integer) from public,anon,authenticated,powersync_role;
grant execute on function public.get_common_library_subject_facts(text,uuid,integer,integer) to authenticated;

commit;
