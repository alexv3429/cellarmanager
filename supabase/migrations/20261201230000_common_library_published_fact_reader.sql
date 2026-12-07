begin;

-- Household-independent read API for published common knowledge. It does not
-- expose private cellar data, unreviewed drafts, expired source rights or raw
-- source documents. Named, typed columns remain the operational SQL store.
create function public.get_published_common_library_facts(p_kind text,p_subject_id uuid,p_limit integer default 50,p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_exists boolean; v_total bigint; v_unavailable bigint; v_items jsonb;
begin
  if auth.uid() is null then raise exception using errcode='42501', message='Sign in to read the common library'; end if;
  if p_kind not in ('producer','product','release','package','appellation','region') or p_subject_id is null
    or p_limit is null or p_limit not between 1 and 100 or p_offset is null or p_offset not between 0 and 100000 then
    raise exception using errcode='22023', message='Choose a valid common subject'; end if;
  if p_kind in ('producer','product','release','package') then
    select exists(select 1 from public.wine_reference_entities where id=p_subject_id and entity_type=p_kind) into v_exists;
  else
    select exists(select 1 from public.enrichment_places where id=p_subject_id and
      ((p_kind='region' and place_type in ('region','subregion')) or (p_kind='appellation' and place_type='appellation'))) into v_exists;
  end if;
  if not v_exists then raise exception using errcode='22023', message='Choose an existing common subject'; end if;
  with members as materialized (
    select r.*,h.subject_sha256,h.profile_kind,h.profile_id,
      (h.subject_sha256 is not null and h.subject_sha256=private.common_library_fact_review_fingerprint(r.id)
        and pg_catalog.jsonb_build_object('kind',h.profile_kind,'id',h.profile_id)=private.common_library_fact_profile(r.id)
        and private.common_library_fact_has_reusable_support(r.id)) available
    from public.common_library_fact_revisions r
    join private.common_library_fact_version_members m on m.revision_id=r.id
    join public.drinking_window_reference_versions v on v.id=m.version_id and v.status='active'
    left join private.common_library_fact_member_hashes h on h.version_id=m.version_id and h.revision_id=m.revision_id
    where r.subject_kind=p_kind and coalesce(r.wine_entity_id,r.place_id)=p_subject_id
  ), page as (
    select m.* from members m where m.available order by m.created_at desc,m.id limit p_limit offset p_offset
  )
  select (select count(*) from members where available),(select count(*) from members where not coalesce(available,false)),
    coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
      'id',m.id,'family',m.fact_family,'origin',m.assertion_origin,'first_vintage_year',m.first_vintage_year,
      'last_vintage_year',m.last_vintage_year,'wine_color',m.wine_color,'confidence',m.confidence,
      'narrative',case when n.revision_id is not null then pg_catalog.jsonb_build_object('language',n.language,
        'history',n.history_text,'terroir',n.terroir_text,'vinification',n.vinification_text,'ageing',n.ageing_text,
        'service',n.service_text,'pairing',n.pairing_text,'style',n.style_text) else null end,
      'grape',case when g.revision_id is not null then pg_catalog.jsonb_build_object('name',g.grape_name,'percentage',g.percentage) else null end,
      'structure',case when s.revision_id is not null then pg_catalog.jsonb_build_object('body',s.body,'acidity',s.acidity,
        'tannin',s.tannin,'sweetness',s.sweetness,'alcohol',s.alcohol,'freshness',s.freshness,'savory',s.savory) else null end,
      'sources',coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('name',src.source_name,'url',e.source_record_url,
        'role',l.evidence_role) order by src.source_name,e.id,l.evidence_role) from public.common_library_fact_evidence l
        join public.enrichment_evidence e on e.id=l.evidence_id and e.review_status='reviewed'
        join public.enrichment_sources src on src.id=e.source_id
        join public.enrichment_source_policies policy on policy.id=e.source_policy_id and policy.source_id=e.source_id
          and policy.status='reviewed' and policy.display_right='allowed' and policy.cross_household_reuse_right='allowed'
          and policy.normalized_storage_right='allowed'
          and policy.effective_from<=current_date and (policy.effective_to is null or policy.effective_to>=current_date)
        where l.revision_id=m.id),'[]'::jsonb)) order by m.created_at desc,m.id)
      from page m left join public.common_library_narrative_facts n on n.revision_id=m.id
        left join public.common_library_grape_facts g on g.revision_id=m.id
        left join public.common_library_structure_facts s on s.revision_id=m.id),'[]'::jsonb)
    into v_total,v_unavailable,v_items;
  return pg_catalog.jsonb_build_object('items',v_items,'has_more',p_offset+pg_catalog.jsonb_array_length(v_items)<v_total,
    'unavailable_count',v_unavailable);
end;
$$;
revoke all on function public.get_published_common_library_facts(text,uuid,integer,integer)
  from public,anon,authenticated,powersync_role,service_role;
grant execute on function public.get_published_common_library_facts(text,uuid,integer,integer) to authenticated;

commit;
