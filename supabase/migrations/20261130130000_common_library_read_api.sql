begin;

-- Curator-only, read-only access to the existing canonical SQL reference.
-- No identity, contribution, version, household or publication is changed.
create or replace function public.search_common_library_subjects(
    p_kind text, p_query text default '', p_parent_id uuid default null,
    p_limit integer default 30, p_offset integer default 0
)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
    v_query text := private.normalize_wine_reference_text(coalesce(p_query, ''));
    v_result jsonb;
begin
    perform private.require_enrichment_curator(auth.uid(), 'drinking-window');
    if p_kind is null or p_kind not in ('all','producer','product','release','package','appellation','region','place')
       or length(coalesce(p_query, '')) > 100 or p_limit is null or p_limit not between 1 and 50
       or p_offset is null or p_offset not between 0 and 10000 then
        raise exception using errcode = '22023', message = 'Invalid common-library search';
    end if;

    with candidates as (
      select 'producer'::text kind, p.id, p.canonical_name name,
        (select string_agg(c.canonical_name,' · ' order by c.canonical_name) from
          (select product.canonical_name from public.wine_reference_products product
            where product.producer_id=p.id order by product.canonical_name limit 2) c) detail,
        null::uuid parent_id
      from public.wine_reference_producers p
      where p_kind in ('all','producer') and p_parent_id is null
        and (v_query = '' or strpos(private.normalize_wine_reference_text(p.canonical_name),v_query) > 0
          or exists (select 1 from public.wine_reference_aliases a where a.entity_id=p.id and strpos(a.normalized_value,v_query)>0))
      union all
      select 'product', p.id, p.canonical_name, producer.canonical_name, p.producer_id
      from public.wine_reference_products p join public.wine_reference_producers producer on producer.id=p.producer_id
      where p_kind in ('all','product') and (p_parent_id is null or p.producer_id=p_parent_id)
        and (v_query = '' or strpos(private.normalize_wine_reference_text(p.canonical_name),v_query)>0
          or strpos(private.normalize_wine_reference_text(producer.canonical_name),v_query)>0
          or exists (select 1 from public.wine_reference_aliases a where a.entity_id=p.id and strpos(a.normalized_value,v_query)>0))
      union all
      select 'release', r.id, coalesce(r.vintage_year::text,r.release_designator,r.base_vintage_year::text,r.lot_code,r.disgorged_on::text),
        producer.canonical_name || ' · ' || p.canonical_name, r.product_id
      from public.wine_reference_releases r join public.wine_reference_products p on p.id=r.product_id
      join public.wine_reference_producers producer on producer.id=p.producer_id
      where p_kind in ('all','release') and (p_parent_id is null or r.product_id=p_parent_id)
        and (v_query = '' or strpos(private.normalize_wine_reference_text(coalesce(r.vintage_year::text,r.release_designator,r.base_vintage_year::text,r.lot_code,r.disgorged_on::text)),v_query)>0
          or strpos(private.normalize_wine_reference_text(producer.canonical_name || ' ' || p.canonical_name),v_query)>0
          or exists (select 1 from public.wine_reference_aliases a where a.entity_id=r.id and strpos(a.normalized_value,v_query)>0))
      union all
      select 'package', k.id, k.volume_ml::text || ' ml · ' || k.unit_count::text,
        producer.canonical_name || ' · ' || p.canonical_name || ' · ' || coalesce(r.vintage_year::text,r.release_designator,r.base_vintage_year::text,r.lot_code,r.disgorged_on::text), k.release_id
      from public.wine_reference_packages k join public.wine_reference_releases r on r.id=k.release_id
      join public.wine_reference_products p on p.id=r.product_id
      join public.wine_reference_producers producer on producer.id=p.producer_id
      where p_kind in ('all','package') and (p_parent_id is null or k.release_id=p_parent_id)
        and (v_query = '' or strpos(private.normalize_wine_reference_text(k.volume_ml::text),v_query)>0
          or strpos(private.normalize_wine_reference_text(producer.canonical_name || ' ' || p.canonical_name),v_query)>0
          or exists (select 1 from public.wine_reference_aliases a where a.entity_id=k.id and strpos(a.normalized_value,v_query)>0))
      union all
      select case when p.place_type='appellation' then 'appellation' else 'region' end,
        p.id, p.canonical_name, parent.canonical_name, p.parent_id
      from public.enrichment_places p left join public.enrichment_places parent on parent.id=p.parent_id
      where ((p_kind in ('all','appellation','place') and p.place_type='appellation')
          or (p_kind in ('all','region','place') and p.place_type in ('region','subregion')))
        and (p_parent_id is null or p.parent_id=p_parent_id)
        and (v_query='' or strpos(p.normalized_name,v_query)>0
          or exists (select 1 from public.enrichment_place_aliases a where a.place_id=p.id and strpos(a.normalized_value,v_query)>0))
    ), numbered as (
      select c.*, row_number() over (order by case c.kind when 'producer' then 1 when 'product' then 2
        when 'release' then 3 when 'package' then 4 when 'appellation' then 5 else 6 end,lower(c.name),c.id) n
      from candidates c
    ), page as (
      select * from numbered where n > p_offset and n <= p_offset + p_limit + 1
    )
    select pg_catalog.jsonb_build_object(
      'items', coalesce(jsonb_agg(jsonb_build_object('kind',kind,'id',id,'name',name,
        'detail',detail,'parent_id',parent_id) order by n) filter (where n <= p_offset+p_limit),'[]'::jsonb),
      'has_more', coalesce(bool_or(n > p_offset+p_limit),false)
    ) into v_result from page;
    return v_result;
end;
$$;

revoke all on function public.search_common_library_subjects(text,text,uuid,integer,integer) from public, anon, authenticated;
grant execute on function public.search_common_library_subjects(text,text,uuid,integer,integer) to authenticated;

-- The subject is the canonical SQL entity, not an import or household wine.
-- Window state is reported per row; a draft is never labelled as published.
create or replace function public.get_common_library_subject(
    p_kind text, p_id uuid, p_window_limit integer default 50, p_window_offset integer default 0
)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
    v_subject jsonb;
    v_aliases jsonb;
    v_windows jsonb;
    v_children jsonb;
    v_child_kind text;
    v_release_id uuid;
    v_volume integer;
begin
    perform private.require_enrichment_curator(auth.uid(), 'drinking-window');
    if p_id is null or p_kind is null or p_kind not in ('producer','product','release','package','appellation','region')
       or p_window_limit is null or p_window_limit not between 1 and 50
       or p_window_offset is null or p_window_offset not between 0 and 10000 then
        raise exception using errcode='22023', message='Invalid common-library subject';
    end if;
    if p_kind='producer' then
      select jsonb_build_object('id',p.id,'kind',p_kind,'name',p.canonical_name,'parent_id',null,'parent_name',null)
      into v_subject from public.wine_reference_producers p where p.id=p_id;
      v_child_kind := 'product';
    elsif p_kind='product' then
      select jsonb_build_object('id',p.id,'kind',p_kind,'name',p.canonical_name,'parent_id',parent.id,'parent_name',parent.canonical_name)
      into v_subject from public.wine_reference_products p join public.wine_reference_producers parent on parent.id=p.producer_id where p.id=p_id;
      v_child_kind := 'release';
    elsif p_kind='release' then
      select jsonb_build_object('id',r.id,'kind',p_kind,'name',coalesce(r.vintage_year::text,r.release_designator,r.base_vintage_year::text,r.lot_code,r.disgorged_on::text),
        'parent_id',p.id,'parent_name',p.canonical_name,'vintage_year',r.vintage_year)
      into v_subject from public.wine_reference_releases r join public.wine_reference_products p on p.id=r.product_id where r.id=p_id;
      v_child_kind := 'package';
    elsif p_kind='package' then
      select jsonb_build_object('id',k.id,'kind',p_kind,'name',k.volume_ml::text || ' ml',
        'parent_id',r.id,'parent_name',coalesce(r.vintage_year::text,r.release_designator,r.base_vintage_year::text,r.lot_code,r.disgorged_on::text),
        'volume_ml',k.volume_ml,'unit_count',k.unit_count,'container_type',k.container_type),r.id,k.volume_ml
      into v_subject,v_release_id,v_volume from public.wine_reference_packages k join public.wine_reference_releases r on r.id=k.release_id where k.id=p_id;
    else
      select jsonb_build_object('id',p.id,'kind',p_kind,'name',p.canonical_name,
        'parent_id',parent.id,'parent_name',parent.canonical_name,'place_type',p.place_type)
      into v_subject from public.enrichment_places p left join public.enrichment_places parent on parent.id=p.parent_id
      where p.id=p_id and ((p_kind='region' and p.place_type in ('region','subregion')) or (p_kind='appellation' and p.place_type='appellation'));
      if p_kind='region' then v_child_kind := 'place'; end if;
    end if;
    if v_subject is null then raise exception using errcode='22023', message='Common-library subject not found'; end if;

    if p_kind in ('region','appellation') then
      select coalesce(jsonb_agg(a.alias_value order by a.alias_value),'[]'::jsonb) into v_aliases
      from public.enrichment_place_aliases a where a.place_id=p_id;
    else
      select coalesce(jsonb_agg(a.alias_value order by a.alias_value),'[]'::jsonb) into v_aliases
      from public.wine_reference_aliases a where a.entity_id=p_id;
    end if;
    if v_child_kind is not null then
      v_children := public.search_common_library_subjects(v_child_kind,'',p_id,30,0);
    else
      v_children := jsonb_build_object('items','[]'::jsonb,'has_more',false);
    end if;

    with matches as (
      select r.*, v.status version_status, v.version_number
      from public.drinking_window_reference_rows r join public.drinking_window_reference_versions v on v.id=r.version_id
      where v.status in ('draft','active') and (
        (p_kind='producer' and r.producer_id=p_id)
        or (p_kind='product' and r.product_id=p_id)
        or (p_kind='release' and r.release_id=p_id)
        or (p_kind='package' and r.release_id=v_release_id and (r.format_ml is null or r.format_ml=v_volume))
        or (p_kind='appellation' and r.scope='appellation' and r.appellation_id=p_id)
        or (p_kind='region' and r.scope='region' and r.region_id=p_id)
      )
    ), numbered as (
      select m.*, row_number() over (order by m.version_number desc,m.vintage_year desc,m.id) n from matches m
    ), page as (
      select * from numbered where n>p_window_offset and n<=p_window_offset+p_window_limit+1
    )
    select jsonb_build_object(
      'items',coalesce(jsonb_agg(jsonb_build_object(
        'id',r.id,'version_id',r.version_id,'version_number',r.version_number,'version_status',r.version_status,
        'scope',r.scope,'vintage_year',r.vintage_year,'wine_color',r.wine_color,'format_ml',r.format_ml,
        'producer_id',r.producer_id,'product_id',r.product_id,'release_id',r.release_id,
        'appellation_id',r.appellation_id,'region_id',r.region_id,'ageing_group_id',r.ageing_group_id,
        'producer_name',(select p.canonical_name from public.wine_reference_producers p where p.id=r.producer_id),
        'product_name',(select p.canonical_name from public.wine_reference_products p where p.id=r.product_id),
        'appellation_name',(select p.canonical_name from public.enrichment_places p where p.id=r.appellation_id),
        'region_name',(select p.canonical_name from public.enrichment_places p where p.id=r.region_id),
        'first_trial_year',r.first_trial_year,'best_start_year',r.best_start_year,'best_end_year',r.best_end_year,
        'subject_hash',case when r.version_status='draft'
          then private.drinking_window_review_subject_hash(r.version_id,'row',r.id) else null end,
        'rationale',r.rationale,'sources',coalesce((select jsonb_agg(jsonb_build_object(
          'name',s.source_name,'url',e.source_record_url,'part',link.claim_part,'role',link.evidence_role,
          'review_status',e.review_status,'reuse_right',policy.cross_household_reuse_right) order by s.source_name,link.id)
          from public.drinking_window_reference_evidence link
          join public.enrichment_evidence e on e.id=link.evidence_id
          join public.enrichment_sources s on s.id=e.source_id
          join public.enrichment_source_policies policy on policy.id=e.source_policy_id
          where link.reference_row_id=r.id and link.version_id=r.version_id),'[]'::jsonb)
      ) order by r.n) filter (where r.n<=p_window_offset+p_window_limit),'[]'::jsonb),
      'has_more',coalesce(bool_or(r.n>p_window_offset+p_window_limit),false),
      'published_count',(select count(*) from matches where version_status='active'),
      'draft_count',(select count(*) from matches where version_status='draft')
    ) into v_windows from page r;
    return jsonb_build_object('subject',v_subject,'aliases',v_aliases,'children',v_children,'windows',v_windows);
end;
$$;

revoke all on function public.get_common_library_subject(text,uuid,integer,integer) from public, anon, authenticated;
grant execute on function public.get_common_library_subject(text,uuid,integer,integer) to authenticated;

commit;
