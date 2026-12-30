begin;

-- A release key is too narrow to prove product identity. Resolve all cuvée
-- keys in the document (including those with no calibration), using the
-- same explicit mapping / unique canonical name fallback as the preview.
-- Apply the guard before hashing the preview, so manual staging, curator
-- diagnostics and automatic sharing see the same exclusions.
create function private.isolate_editorial_window_conflicts(
  document jsonb, mapping jsonb, producer uuid, items jsonb
) returns jsonb language sql stable set search_path='' as $$
  with products as materialized (
    select c->>'id' as source_id,
      coalesce(nullif(mapping#>>array['cuvees',c->>'id'],'')::uuid,
        (select min(p.id::text)::uuid from public.wine_reference_products p
         where p.producer_id=producer and private.normalize_wine_reference_text(p.canonical_name)
           =private.normalize_wine_reference_text(c->>'name') having count(*)=1)) as product
    from jsonb_array_elements(document->'cuvees') c
  ), ambiguous as (
    select product from products where product is not null
    group by product having count(*)>1
  ), candidates as (
    select item, ord,document->'exact_release_calibrations'->(ord::int-1)->>'cuvee_id' as cuvee_id,
      count(*) over (partition by item->>'key') as source_count,
      count(*) filter (where item->>'status' in ('ready','unchanged')) over (
        partition by item->>'release_id',item->>'region_id',item->>'appellation_id',
          item->>'color',case when item->>'status' in ('ready','unchanged') then (item->>'format_ml')::integer end
      ) as target_count
    from jsonb_array_elements(items) with ordinality r(item,ord)
  ), checked as (
    select item,ord,case
      when (select count(*) from products p where p.source_id=cuvee_id)>1
        then 'Duplicate cuvée ID: give every cuvée its own identifier'
      when item->>'status' not in ('ready','unchanged') then null
      when item->>'color' is null then 'Missing cuvée color'
      when source_count>1 then 'Duplicate calibration key: check the cuvée, vintage and bottle format'
      when (item->>'product_id')::uuid in (select product from ambiguous)
        then 'Multiple cuvées resolve to the same product: verify the cuvée mapping across vintages'
      when target_count>1 then 'Conflicting calibrations: verify the target release and format'
    end as reason
    from candidates
  )
  select coalesce(jsonb_agg(case when reason is null then item else
    item||jsonb_build_object('status','quarantined','reason',reason) end order by ord),'[]'::jsonb)
  from checked
$$;
revoke all on function private.isolate_editorial_window_conflicts(jsonb,jsonb,uuid,jsonb)
  from public,anon,authenticated,powersync_role,service_role;

do $migration$
declare d text; needle text:=$old$    return pg_catalog.jsonb_build_object('profile_id',p_id,$old$;
begin
  select pg_get_functiondef('public.preview_drinking_window_profile_exchange(uuid,uuid,jsonb)'::regprocedure) into d;
  if strpos(d,needle)=0 then raise exception 'Unexpected profile preview contract'; end if;
  execute replace(d,needle,$new$    v_results := private.isolate_editorial_window_conflicts(
        v_profile.document,p_identity_map,v_producer_id,v_results);
$new$||needle);
end $migration$;

-- Plan all producer windows of this authorization call before inserting
-- any of them. A different exchange may target the same release, and each
-- workspace row has exactly one source link. Never choose by loop order.
-- A facts-only call has no workspace. STRICT returns no plan rows before
-- overlapping authorized profiles can trigger a preview with a null version.
create function private.owned_producer_window_plan(exchanges uuid[], workspace uuid)
returns table(exchange_id uuid, item jsonb, exclusion text)
language sql stable strict set search_path='' as $$
  with profiles as materialized (
    select e.id,e.document,private.common_library_effective_profile_mappings(e.id) as mapping
    from private.drinking_window_profile_exchanges e
    where e.id=any(exchanges) and e.profile_kind='producer'
      and jsonb_typeof(e.document->'cuvees')='array'
  -- The scheduler retries one exchange at a time. Compare overlapping
  -- authorized contributions too, or singleton retries could elect a winner.
  -- Never treat an unowned archive as evidence or as a competing profile.
  ), targets as materialized (
    select distinct m.value::uuid as product from profiles p
    cross join lateral jsonb_each_text(p.mapping->'cuvees') m
  ), related as materialized (
    select * from profiles
    union all
    select e.id,e.document,private.common_library_effective_profile_mappings(e.id)
    from private.drinking_window_profile_exchanges e
    join private.common_library_owned_editorial_profiles o
      on o.exchange_id=e.id and o.document_sha256=e.document_sha256
    where e.profile_kind='producer' and not (e.id=any(exchanges))
      and jsonb_typeof(e.document->'cuvees')='array'
      and exists(select from targets)
      and (exists(select from private.common_library_profile_canonical_intake i
                   join targets t on t.product=i.canonical_id
                   where i.exchange_id=e.id and i.identity_kind='product')
        or exists(select from private.common_library_profile_identity_decisions d
                   cross join lateral jsonb_each_text(d.identity_map->'cuvees') m
                   join targets t on t.product=m.value::uuid where d.exchange_id=e.id)
        or exists(select from private.drinking_window_profile_identity_batches b
                   cross join lateral jsonb_each_text(b.identity_map->'cuvees') m
                   join targets t on t.product=m.value::uuid where b.exchange_id=e.id))
  ), overlapping as materialized (
    select r.* from related r
    where r.id=any(exchanges) or exists (
      select from jsonb_each_text(r.mapping->'cuvees') m join targets t on t.product=m.value::uuid)
  ), candidates as materialized (
    select p.id, r.row_data as candidate, p.mapping,
      p.document->'exact_release_calibrations'->(r.ord::int-1) as original
    from (select * from overlapping where jsonb_typeof(document->'exact_release_calibrations')='array'
      and document->'exact_release_calibrations'<>'[]'::jsonb) p
    cross join lateral jsonb_array_elements(public.preview_drinking_window_profile_exchange(
      p.id,workspace,private.common_library_profile_window_places(p.id,p.mapping))->'rows')
      with ordinality r(row_data,ord)
  ), checked as materialized (
    select id,candidate,case
      when coalesce((mapping->>'identity_conflict')::boolean,false)
        or coalesce(mapping->'conflicting_cuvees','[]'::jsonb) ? (original->>'cuvee_id')
        then 'Conflicting identity mapping'
      when candidate->>'status' not in ('ready','unchanged') then coalesce(candidate->>'reason','Unresolved calibration')
      -- Manual preview may look up a name. An automatic share must have
      -- a positive mapping, not just the absence of a conflict.
      when mapping->>'producer_id' is distinct from candidate->>'producer_id'
        or mapping#>>array['cuvees',original->>'cuvee_id'] is distinct from candidate->>'product_id'
        then 'Missing confirmed or automatic producer and cuvée mapping'
      when original#>>'{release_existence,status}' is distinct from 'confirmed_by_named_vintage_source'
        then 'Missing named vintage evidence'
      when original#>>'{proposal,date_origin}' is distinct from 'curator_model_estimate_not_source_fact'
        then 'Ineligible date origin'
      when exists(select 1 from public.wine_reference_supersessions s
        where s.predecessor_entity_id in ((candidate->>'product_id')::uuid,(candidate->>'release_id')::uuid,
          (candidate->>'producer_id')::uuid)) then 'Superseded identity'
      when candidate->>'status'='unchanged' and not exists(
        select 1 from private.drinking_window_profile_exchange_links l where l.version_id=workspace
          and l.exchange_id=id and l.reference_row_id=(candidate->>'existing_row_id')::uuid
          and l.source_key=candidate->>'key') then 'Window already attributed to another source'
      when candidate->>'status'='ready' and exists(
        select 1 from private.drinking_window_profile_exchange_links l
        where l.version_id=workspace and l.exchange_id=id and l.source_key=candidate->>'key')
        then 'Existing source link points to a different release'
    end as reason
    from candidates
  ), identities as (
    -- Ineligible vintages cannot settle a product ambiguity. Use mapped
    -- definitions, including siblings with no release or no admissible dates.
    select p.id,p.mapping#>>array['cuvees',c->>'id'] as product,
           private.normalize_wine_reference_text(c->>'name') as label
    from overlapping p cross join lateral jsonb_array_elements(p.document->'cuvees') c
  ), collisions as (
    select product from identities where product is not null
    group by product
    having count(*)>count(distinct id) or count(distinct label)>1
  )
  select planned.id,planned.candidate,planned.issue from (
  select id,candidate,case
    when reason is not null then reason
    when candidate->>'product_id' in (select product from collisions)
      then 'Multiple cuvées resolve to the same product across profiles'
    when count(*) filter(where reason is null) over (partition by candidate->>'release_id',
      candidate->>'region_id',candidate->>'appellation_id',candidate->>'color',
      case when reason is null then (candidate->>'format_ml')::integer end)>1
      then 'Multiple profiles target the same release and format'
  end as issue
  from checked
  ) planned where planned.id=any(exchanges)
$$;
revoke all on function private.owned_producer_window_plan(uuid[],uuid)
  from public,anon,authenticated,powersync_role,service_role;

-- Replace only the producer-window block of the installed sharing routine.
-- Keep its existing privilege boundary, version lock, source checks, typed
-- facts, place windows and final ownership and fingerprint operations.
do $migration$
declare
  d text:=pg_get_functiondef('private.share_owned_editorial_profiles_before_canonical_intake(uuid[],boolean)'::regprocedure);
  first_pos integer:=strpos(d,$start$    if jsonb_typeof(v_profile.document->'exact_release_calibrations')='array'$start$);
  last_pos integer:=strpos(d,'  -- Place profiles retain their explicit ageing-group memberships.');
  block text:=$body$  end loop;
  for v_profile in select * from private.owned_producer_window_plan(p_exchanges,v_workspace) loop
    v_item:=v_profile.item;
    if v_profile.exclusion is not null then
      v_skipped:=v_skipped+1;
      v_exclusions:=jsonb_set(v_exclusions,array[v_profile.exclusion],
        to_jsonb(coalesce((v_exclusions->>v_profile.exclusion)::integer,0)+1));
      continue;
    end if;
    if v_item->>'status'='unchanged' then
      v_accepted:=array_append(v_accepted,(v_item->>'existing_row_id')::uuid);
      continue;
    end if;
    -- Keep row and attribution atomic. A concurrent uniqueness violation
    -- must not erase a sibling, leave an orphan, or count as a success.
    begin
      insert into public.drinking_window_reference_rows(version_id,scope,producer_id,product_id,release_id,
        appellation_id,region_id,wine_color,vintage_year,format_ml,all_at_scope,
        first_trial_year,best_start_year,best_end_year,rationale)
      values(v_workspace,'release',(v_item->>'producer_id')::uuid,(v_item->>'product_id')::uuid,
        (v_item->>'release_id')::uuid,(v_item->>'appellation_id')::uuid,(v_item->>'region_id')::uuid,
        v_item->>'color',(v_item->>'vintage')::integer,(v_item->>'format_ml')::integer,true,
        (v_item->>'first_trial_year')::integer,(v_item->>'best_start_year')::integer,
        (v_item->>'best_end_year')::integer,btrim(v_item->>'rationale')) returning id into v_row;
      insert into private.drinking_window_profile_exchange_links(exchange_id,version_id,reference_row_id,source_key,approved_by)
        values(v_profile.exchange_id,v_workspace,v_row,v_item->>'key',auth.uid());
    exception when unique_violation then
      v_skipped:=v_skipped+1;
      v_exclusions:=jsonb_set(v_exclusions,array['Concurrent window or attribution conflict'],
        to_jsonb(coalesce((v_exclusions->>'Concurrent window or attribution conflict')::integer,0)+1));
      continue;
    end;
    v_accepted:=array_append(v_accepted,v_row);
    v_windows_prepared:=v_windows_prepared+1;
  end loop;
$body$;
begin
  if first_pos=0 or last_pos<=first_pos
    or strpos(d,'v_profile_windows integer;')=0
    or strpos(d,'where l.exchange_id=any(p_exchanges)')=0
    or strpos(d,$old$'prepared_windows',v_windows_prepared,'skipped',v_skipped,$old$)=0 then
    raise exception 'Unexpected editorial window preparation contract';
  end if;
  d:=overlay(d placing block from first_pos for last_pos-first_pos);
  d:=replace(d,'v_profile_windows integer;', $new$v_exclusions jsonb:='{}'; v_accepted uuid[]:='{}';$new$);
  d:=replace(d,'where l.exchange_id=any(p_exchanges)', $new$where l.exchange_id=any(p_exchanges)
      and (l.reference_row_id=any(v_accepted) or exists(select 1 from private.drinking_window_profile_exchanges p
          where p.id=l.exchange_id and p.profile_kind in ('region','appellation')))$new$);
  d:=replace(d,$old$'prepared_windows',v_windows_prepared,'skipped',v_skipped,$old$,
    $new$'prepared_windows',v_windows_prepared,'skipped',v_skipped,'producer_window_exclusions',v_exclusions,$new$);
  execute d;
end $migration$;

-- Keep incremental replay sensitive to changes in the two extracted checks.
do $migration$
declare d text:=pg_get_functiondef('private.common_library_processing_generation()'::regprocedure);
  needle text:=$old$'share_owned_editorial_profiles_before_canonical_intake',$old$;
begin
  if strpos(d,needle)=0 then raise exception 'Unexpected profile processing generation'; end if;
  execute replace(d,needle,needle||$new$
      'isolate_editorial_window_conflicts','owned_producer_window_plan',$new$);
end $migration$;

commit;
