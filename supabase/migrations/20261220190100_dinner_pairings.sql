-- The legacy RPC and stored 1.2 projections remain valid for older apps.
-- The dinner RPC narrows the stock before grouping, scoring or limiting.
begin;

-- A saved dinner score includes a member's timing and preferences. The
-- existing household policy still applies, plus this member boundary for
-- the new projections. Neither the old RPC nor the wine profiles change.
create policy dinner_member_projection on public.wine_enrichment_projections
  as restrictive for select to authenticated
  using (not (recommendation ? 'dinner_member_id')
         or recommendation->>'dinner_member_id' = (select auth.uid())::text);

-- A direct table read must respect the same boundary, including notes on
-- superseded projections. Ordinary household projections remain shared.
create policy dinner_member_feedback on public.wine_enrichment_projection_feedback
  as restrictive for select to authenticated
  using (exists (
    select 1 from public.wine_enrichment_projections p
    where p.id = wine_enrichment_projection_feedback.projection_id
  ));

-- Keep a single copy of the culinary coefficients and sweetness safeguards.
-- Expose their intermediate, unrounded values to the new caller only. The
-- legacy caller still uses score, base_score and suitable as before. Fail
-- migration if the expected internal scorer has changed.
do $patch$
declare
  body text;
  original text;
begin
  original := pg_get_functiondef('private.score_wine_pairing_v1(jsonb,jsonb,text,text,text)'::regprocedure);
  body := replace(original, 'v_score numeric := 82;', 'v_score numeric := 82; v_food numeric;');
  body := replace(body, 'v_score := v_score + case p_maturity_state',
    'v_food := v_score;
    v_score := v_score + case p_maturity_state');
  body := replace(body, $old$'score', v_rounded,$old$,
    $new$'score', v_rounded,
        'culinary_score', v_food,
        'culinary_safe', v_dish_sweetness < 3 or v_sweetness_deficit <= 0.75,
        'personal_score', v_score,$new$);
  if strpos(body,'v_food numeric;') = 0 or strpos(body,'v_food := v_score;') = 0
    or strpos(body,'''culinary_safe''') = 0 then
    raise exception 'Unexpected pairing coefficients function';
  end if;
  execute body;

  original := pg_get_functiondef('private.score_wine_pairing(jsonb,jsonb,text,text,text)'::regprocedure);
  body := replace(original, 'return v_result;', $new$
    return v_result || jsonb_build_object(
      'culinary_score', (v_result->>'culinary_score')::numeric - v_penalty,
      'personal_score', (v_result->>'personal_score')::numeric - v_penalty,
      'culinary_suitable', (v_result->>'culinary_safe')::boolean and not v_unsafe_excess
         and (v_result->>'culinary_score')::numeric - v_penalty >= 55
    );$new$);
  if body = original then raise exception 'Unexpected sweetness guard'; end if;
  execute body;
end;
$patch$;

-- A report can only target a profile visible to the requesting member.
-- The legacy SECURITY DEFINER lookup also considers pairing profiles.
do $patch$
declare
  original text := pg_get_functiondef(
    'public.request_enrichment_profile_review(uuid,uuid,uuid,text,text,text)'::regprocedure);
  body text;
begin
  body := replace(original, $old$and projection.status = 'current'$old$,
    $new$and projection.status = 'current'
         and (not (projection.recommendation ? 'dinner_member_id')
              or projection.recommendation->>'dinner_member_id' = v_user_id::text)$new$);
  if body = original then raise exception 'Unexpected profile review lookup'; end if;
  execute body;
end;
$patch$;

create function public.get_dinner_pairing_suggestions(
  p_household_id uuid,
  p_dish_key text,
  p_dish_attributes jsonb,
  p_preferred_colors text[],
  p_preferred_style text,
  p_cellar_ids uuid[],
  p_limit integer default 3
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_user_id uuid := auth.uid();
  v_version_id uuid;
  v_dish_profile_id uuid;
  v_dish_name text;
  v_dish_confidence numeric;
  v_dish_key text := lower(trim(p_dish_key));
  v_attributes jsonb;
  v_colors text[];
  v_style text := nullif(lower(trim(p_preferred_style)), '');
  v_context_hash text;
  v_context_key text;
  v_candidate record;
  v_projection_id uuid;
  v_projection_fingerprint text;
  v_suggestions jsonb[] := '{}';
  v_best_rejected jsonb;
  v_profile_count integer := 0;
  v_candidate_count integer := 0;
  v_stock_count integer := 0;
  v_pending_count integer := 0;
  v_total integer := 0;
  v_confidence numeric;
  v_confidence_label text;
  v_score_label text;
  v_shared text[];
  v_published text[];
  v_candidates jsonb;
  v_broad boolean;
  v_linked_names text[];
  v_scorer constant text := 'dinner-1.0.0';
begin
  perform private.require_household_member(p_household_id);

  -- NULL is the explicit all-cellars choice. An empty set stays empty.
  -- Unknown, foreign and retired cellars have the same denial.
  if exists (
    select 1 from unnest(p_cellar_ids) selected(id)
    where not exists (select 1 from public.cellars c where c.id = selected.id
                        and c.household_id = p_household_id and c.is_active)
  ) then
    raise exception using errcode = '22023', message = 'Invalid cellar selection';
  end if;
  if p_limit <= 0 then
    raise exception using errcode = '22023', message = 'Choose a positive suggestion limit';
  end if;

  select d.knowledge_version_id, d.profile_id, d.dish_name, profile.confidence,
    jsonb_build_object('intensity',d.intensity,'fat',d.fat,'acidity',d.acidity,
      'sweetness',d.sweetness,'salt',d.salt,'umami',d.umami,
      'spice',d.spice,'protein',d.protein,'fish',d.fish)
  into v_version_id,v_dish_profile_id,v_dish_name,v_dish_confidence,v_attributes
  from public.enrichment_dish_profiles d
  join public.enrichment_profiles profile on profile.id = d.profile_id
  join public.enrichment_knowledge_versions k on k.id = d.knowledge_version_id and k.status = 'active'
  where d.dish_key = v_dish_key;
  if not found then
    raise exception using errcode = '22023', message = 'Unknown pairing dish profile';
  end if;
  if p_dish_attributes is not null then
    if jsonb_typeof(p_dish_attributes) <> 'object' or exists (
      select 1 from jsonb_object_keys(v_attributes) a(k)
      where case when jsonb_typeof(p_dish_attributes->k) = 'number'
        then (p_dish_attributes->>k)::numeric not between 0 and 5 else true end
    ) or (select count(*) from jsonb_object_keys(p_dish_attributes)) <> 9 then
      raise exception using errcode = '22023', message = 'Dish attributes must contain nine values between 0 and 5';
    end if;
    v_attributes := p_dish_attributes;
  end if;
  select coalesce(array_agg(distinct lower(trim(color)) order by lower(trim(color))), '{}')
    into v_colors from unnest(p_preferred_colors) item(color) where trim(color) <> '';
  if not v_colors <@ array['red','white','rose','sparkling','sweet','fortified','other'] then
    raise exception using errcode = '22023', message = 'Unsupported wine color preference';
  end if;
  if v_style not in ('fresh','light','rich','savory','mature') then
    raise exception using errcode = '22023', message = 'Unsupported pairing style preference';
  end if;

  -- A cellar change affects availability only. The saved pairing contains
  -- neither a location nor a quantity and keeps the existing feedback links.
  v_context_hash := encode(extensions.digest(convert_to(jsonb_build_array(
    v_scorer, v_user_id, v_dish_profile_id, v_attributes, v_colors, v_style)::text,'UTF8'),'sha256'),'hex');
  v_context_key := 'dish:' || v_dish_key || ':' || left(v_context_hash,32);
  perform pg_advisory_xact_lock(hashtextextended(p_household_id::text || v_context_key,0));

  -- Prepare the existing common-library trust boundary once per request.
  -- Only validated structural facts can contribute to the numeric score.
  select coalesce(array_agg(s.revision_id::text||':'||s.exchange_id::text order by s.revision_id,s.exchange_id),'{}'::text[]) into v_shared
  from private.common_library_editorial_shares s join public.common_library_fact_revisions r on r.id=s.revision_id
  where r.fact_family='structure' and s.content_sha256=private.common_library_fact_review_fingerprint(r.id);
  select coalesce(array_agg(m.revision_id::text||':'||m.version_id::text order by m.revision_id,m.version_id),'{}'::text[]) into v_published
  from private.common_library_fact_version_members m
  join public.drinking_window_reference_versions v on v.id=m.version_id and v.status='active'
  join public.common_library_fact_revisions r on r.id=m.revision_id and r.fact_family='structure'
  join private.common_library_fact_member_hashes h on h.version_id=m.version_id and h.revision_id=m.revision_id
  where h.subject_sha256=private.common_library_fact_review_fingerprint(r.id)
    and jsonb_build_object('kind',h.profile_kind,'id',h.profile_id)=private.common_library_fact_profile(r.id)
    and private.common_library_fact_has_reusable_support(r.id);
  with eligible as materialized (
    select r.* from public.common_library_fact_revisions r where r.fact_family='structure'
      and (exists(select 1 from private.common_library_editorial_shares s where s.revision_id=r.id)
        or exists(select 1 from private.common_library_fact_version_members m
          join public.drinking_window_reference_versions v on v.id=m.version_id and v.status='active'
          where m.revision_id=r.id))
  ), products as materialized (
    select distinct case when r.subject_kind='product' then r.wine_entity_id else release.product_id end id
    from eligible r left join public.wine_reference_releases release
      on r.subject_kind='release' and release.id=r.wine_entity_id where r.subject_kind in ('product','release')
  )
  select exists(select 1 from eligible where subject_kind not in ('product','release')),
    coalesce((select jsonb_agg(jsonb_build_object('producer_id',producer.id,
      'producer',private.common_library_identity_text(producer.canonical_name),
      'product',private.common_library_identity_text(product.canonical_name),
      'producer_aliases',coalesce((select jsonb_agg(a.normalized_value) from public.wine_reference_aliases a
        where a.entity_id=producer.id and a.entity_type='producer'),'[]'::jsonb),
      'product_aliases',coalesce((select jsonb_agg(a.normalized_value) from public.wine_reference_aliases a
        where a.entity_id=product.id and a.entity_type='product'),'[]'::jsonb),
      'anchors',coalesce((select jsonb_agg(k) from private.drinking_window_reviewed_release_anchors a
        cross join lateral unnest(a.name_keys) k where a.product_id=product.id),'[]'::jsonb)))
     from products e join public.wine_reference_products product on product.id=e.id
     join public.wine_reference_producers producer on producer.id=product.producer_id),'[]'::jsonb)
  into v_broad,v_candidates;
  select coalesce(array_agg(distinct private.normalize_wine_reference_text(w.producer)||'|'||private.normalize_wine_reference_text(w.cuvee)),'{}'::text[])
    into v_linked_names from public.wines w join private.household_wine_identity_decisions d
      on d.wine_id=w.id and d.household_id=w.household_id and d.action='link'
    where w.household_id=p_household_id and w.merged_into_wine_id is null and w.wine_reference_id is not null;

  for v_candidate in
    with available as materialized (
      select h.wine_id,h.location_id,h.quantity,h.revision,
        l.code,l.display_order,c.id as cellar_id,c.name as cellar
      from public.holdings h
      join public.locations l on l.household_id = p_household_id and l.id = h.location_id and l.is_active
      join public.cellars c on c.household_id = p_household_id and c.id = l.cellar_id and c.is_active
      where h.household_id = p_household_id and h.quantity > 0
        and (p_cellar_ids is null or c.id = any(p_cellar_ids))
    ), stock as materialized (
      select wine_id, sum(quantity)::integer quantity,
        jsonb_agg(jsonb_build_object('cellar',cellar,'cellar_id',cellar_id,
          'location',code,'location_id',location_id,'quantity',quantity,'revision',revision)
          order by cellar,display_order,code,location_id) locations
      from available group by wine_id
    ), elsewhere as materialized (
      -- Snapshot the informative count in this same statement. It cannot
      -- supply candidates, influence the ranking or disclose another place.
      select h.wine_id,sum(h.quantity)::integer quantity
      from stock s join public.holdings h using (wine_id)
      join public.locations l on l.household_id = p_household_id and l.id = h.location_id and l.is_active
      join public.cellars c on c.household_id = p_household_id and c.id = l.cellar_id and c.is_active
      where h.household_id = p_household_id and h.quantity > 0 and not (c.id = any(p_cellar_ids))
      group by h.wine_id
    ), profiles as materialized (
      select w.id wine_id,w.producer,w.cuvee,w.vintage,w.color,w.appellation,w.area,
        w.format_ml,w.wine_reference_id,w.wine_reference_type,s.quantity,s.locations,
        coalesce(other.quantity,0) quantity_elsewhere,
        p.id profile_id,p.input_fingerprint,p.specificity,p.confidence profile_confidence,
        p.recommendation->'warnings' profile_warnings,
        coalesce(p.recommendation->>'wine_color',private.canonical_enrichment_wine_color(w.color)) wine_color,
        private.common_library_pairing_traits_prevalidated(w.id,coalesce(p.recommendation->'traits','{}'),
          v_shared,v_published,v_candidates,v_broad,v_linked_names) traits,
        exists (select 1 from public.enrichment_demands d where d.household_id = p_household_id
          and d.wine_id = w.id and d.capability = 'pairing-profile'
          and d.demand_status in ('queued','matching','retrying')) pending
      from stock s
      left join elsewhere other using (wine_id)
      join public.wines w on w.id = s.wine_id and w.household_id = p_household_id and w.merged_into_wine_id is null
      left join public.wine_enrichment_projections p on p.household_id = p_household_id and p.wine_id = w.id
        and p.knowledge_version_id = v_version_id and p.projection_type = 'pairing'
        and p.context_key = 'wine-profile' and p.status = 'current'
    ), complete as materialized (
      select * from profiles where private.common_library_pairing_traits_complete(traits)
    ), eligible as materialized (
      select * from complete where cardinality(v_colors) = 0 or wine_color = any(v_colors)
    ), windows as materialized (
      select (value->>'wine_id')::uuid wine_id, value as maturity
      from jsonb_array_elements(private.household_maturity_batch(p_household_id,
        array(select wine_id from eligible)))
    ), scored as materialized (
      select e.*,m.maturity,m.maturity->>'state' as maturity_state,
        previous.verdict, private.score_wine_pairing(e.traits,v_attributes,
          m.maturity->>'state',v_style,previous.verdict) score
      from eligible e
      join windows m using (wine_id)
      left join lateral (
        select f.verdict from public.wine_enrichment_projections previous
        join public.wine_enrichment_projection_feedback f on f.projection_id = previous.id
        where previous.household_id = p_household_id and previous.wine_id = e.wine_id
          and previous.projection_type = 'pairing' and previous.context_key <> 'wine-profile'
          and previous.recommendation->>'dish_key' = v_dish_key
          and previous.recommendation->'dish_attributes' = v_attributes and f.reviewed_by = v_user_id
        order by f.updated_at desc, f.projection_id limit 1
      ) previous on true
    ), ranked as (
      select s.*, (s.score->>'culinary_suitable')::boolean suitable,
        (s.score->>'culinary_score')::numeric compatibility,
        (s.score->>'personal_score')::numeric personal_score,
        case s.maturity_state when 'ready' then 0 when 'assess' then 1
          when 'hold' then 2 when 'assess-now' then 3 else 4 end readiness_order
      from scored s
    ), varied as (
      -- For an exact tie prefer one example of each style, then repeat.
      select r.*, row_number() over (
        partition by suitable,readiness_order,personal_score,compatibility,wine_color
        order by producer,cuvee,vintage,format_ml,locations#>>'{0,cellar}',locations#>>'{0,location}',wine_id
      ) style_round
      from ranked r
    ), totals as (
      select (select count(*) from profiles) stock_count,
             (select count(*) from complete) profile_count,
             (select count(*) from eligible) candidate_count,
             (select count(*) from profiles where pending) pending_count,
             (select count(*) from varied where suitable) result_count
    )
    select t.*, v.* from totals t left join varied v on true
    order by suitable desc, case when suitable then readiness_order end,
      case when suitable then personal_score end desc, compatibility desc, style_round,
      producer, cuvee, vintage, format_ml, locations#>>'{0,cellar}', locations#>>'{0,location}', wine_id
  loop
    v_stock_count := v_candidate.stock_count;
    v_profile_count := v_candidate.profile_count;
    v_candidate_count := v_candidate.candidate_count;
    v_pending_count := v_candidate.pending_count;
    v_total := v_candidate.result_count;
    if v_candidate.wine_id is null then exit; end if;
    if not v_candidate.suitable then
      v_best_rejected := jsonb_build_object('wine_id',v_candidate.wine_id,
        'producer',v_candidate.producer,'cuvee',v_candidate.cuvee,
        'vintage',v_candidate.vintage,'color',v_candidate.color,
        'score_label',case when v_candidate.compatibility >= 45 then 'Close, but not recommended'
                           else 'Poor structural match' end,
        'reasons',v_candidate.score->'reasons','cautions',v_candidate.score->'cautions');
      exit;
    end if;
    if cardinality(v_suggestions) >= p_limit then continue; end if;

    v_confidence := case when v_candidate.traits#>>'{_library,status}' = 'editorial_estimate'
      then least(coalesce(v_candidate.profile_confidence,0.5),0.5)
      else coalesce(v_candidate.profile_confidence,0.6) end;
    v_confidence := least(v_confidence,v_dish_confidence,
      coalesce((v_candidate.maturity->>'confidence')::numeric,v_confidence * 0.8));
    v_confidence_label := case when v_confidence >= 0.75 then 'high'
      when v_confidence >= 0.5 then 'medium' else 'low' end;
    v_score_label := case when v_candidate.compatibility >= 80 then 'Excellent match'
      when v_candidate.compatibility >= 68 then 'Strong match' else 'Possible match' end;
    v_projection_fingerprint := encode(extensions.digest(convert_to(jsonb_build_array(
      private.common_library_pairing_fingerprint(coalesce(v_candidate.input_fingerprint,'library-only'),v_candidate.traits),
      v_context_hash,v_candidate.verdict,v_candidate.maturity_state,v_candidate.maturity->'effective_source',
      v_candidate.maturity->'first_trial_year',v_candidate.maturity->'best_start_year',
      v_candidate.maturity->'best_end_year',v_candidate.maturity->'reference_row_id',
      v_candidate.maturity->'producer_rule_id',v_candidate.maturity->'projection_id',v_confidence
    )::text,'UTF8'),'sha256'),'hex');

    select p.id into v_projection_id from public.wine_enrichment_projections p
    where p.household_id = p_household_id and p.wine_id = v_candidate.wine_id
      and p.knowledge_version_id = v_version_id and p.projection_type = 'pairing'
      and p.context_key = v_context_key and p.input_fingerprint = v_projection_fingerprint
      and p.status = 'current';
    if not found then
      update public.wine_enrichment_projections p set status = 'superseded'
      where p.household_id = p_household_id and p.wine_id = v_candidate.wine_id
        and p.projection_type = 'pairing' and p.context_key = v_context_key and p.status = 'current';

      insert into public.wine_enrichment_projections (
        household_id,wine_id,reference_id,reference_type,knowledge_version_id,
        projection_type,context_key,method,specificity,confidence,input_fingerprint,recommendation
      ) values (
        p_household_id,v_candidate.wine_id,v_candidate.wine_reference_id,v_candidate.wine_reference_type,
        v_version_id,'pairing',v_context_key,'curated-inference',
        coalesce(v_candidate.specificity,case v_candidate.traits#>>'{_library,scope}'
          when 'release' then 'release' when 'product' then 'cuvee' when 'producer' then 'producer-era'
          when 'appellation' then 'place' else 'region' end),
        v_confidence,v_projection_fingerprint,jsonb_build_object(
          'schema_version',1,'kind','dish-match','scorer_version',v_scorer,'dinner_member_id',v_user_id,
          'dish_key',v_dish_key,'dish_name',v_dish_name,'dish_attributes',v_attributes,
          'preferred_colors',v_colors,'preferred_style',v_style,
          'score',v_candidate.score->'score','score_label',v_score_label,
          'base_score',v_candidate.score->'base_score','culinary_score',v_candidate.compatibility,
          'style_adjustment',v_candidate.score->'style_adjustment',
          'personal_adjustment',v_candidate.score->'personal_adjustment',
          'maturity_state',v_candidate.maturity_state,'confidence_label',v_confidence_label,
          'reasons',v_candidate.score->'reasons','cautions',v_candidate.score->'cautions',
          'profile_warnings',coalesce(v_candidate.profile_warnings,'[]'),
          'library_structure',v_candidate.traits->'_library')
      ) returning id into v_projection_id;
      insert into public.wine_enrichment_projection_profiles(
        projection_id,knowledge_version_id,profile_id,contribution_order)
      select v_projection_id,knowledge_version_id,profile_id,contribution_order
      from public.wine_enrichment_projection_profiles where projection_id = v_candidate.profile_id;
      insert into public.wine_enrichment_projection_profiles(
        projection_id,knowledge_version_id,profile_id,contribution_order)
      select v_projection_id,v_version_id,v_dish_profile_id,coalesce(max(contribution_order),0)+1
      from public.wine_enrichment_projection_profiles where projection_id = v_projection_id;
      insert into public.wine_enrichment_projection_evidence(projection_id,evidence_id)
      select v_projection_id,evidence_id from public.wine_enrichment_projection_evidence
      where projection_id = v_candidate.profile_id
      union
      select v_projection_id,evidence_id from public.enrichment_profile_evidence
      where profile_id = v_dish_profile_id;
    end if;

    v_suggestions := array_append(v_suggestions, jsonb_build_object(
      'projection_id',v_projection_id,'wine_id',v_candidate.wine_id,'producer',v_candidate.producer,
      'cuvee',v_candidate.cuvee,'vintage',v_candidate.vintage,'color',v_candidate.color,
      'appellation',v_candidate.appellation,'area',v_candidate.area,'format_ml',v_candidate.format_ml,
      'quantity',v_candidate.quantity,'locations',v_candidate.locations,
      'quantity_elsewhere',v_candidate.quantity_elsewhere,
      'score_label',v_score_label,'confidence_label',v_confidence_label,
      'maturity_state',v_candidate.maturity_state,'maturity',v_candidate.maturity,
      'readiness',case v_candidate.maturity_state when 'hold' then 'young' when 'assess' then 'trial'
        when 'ready' then 'ready' when 'assess-now' then 'past' else 'unknown' end,
      'reasons',v_candidate.score->'reasons','cautions',v_candidate.score->'cautions',
      'feedback_verdict',v_candidate.verdict,
      'library_structure',v_candidate.traits->'_library',
      'editorial_pairing',private.common_library_editorial_guidance(v_candidate.wine_id,'pairing')
    ));
  end loop;

  return jsonb_build_object(
    'status',case when v_total > 0 then 'suggestions'
      when v_profile_count = 0 and v_pending_count > 0 then 'preparing'
      when v_profile_count = 0 then 'not-assessed' else 'no-suitable-wine' end,
    'dish',jsonb_build_object('key',v_dish_key,'name',v_dish_name,'attributes',v_attributes),
    'preferred_colors',v_colors,'preferred_style',v_style,'stock_wines',v_stock_count,
    'assessed_candidates',v_candidate_count,'unavailable_profiles',v_stock_count - v_profile_count,
    'suggestions',to_jsonb(v_suggestions),'total_count',v_total,
    'best_rejected',v_best_rejected,'scorer_version',v_scorer);
end;
$$;

revoke all on function public.get_dinner_pairing_suggestions(uuid,text,jsonb,text[],text,uuid[],integer)
  from public,anon,authenticated,powersync_role,service_role;
grant execute on function public.get_dinner_pairing_suggestions(uuid,text,jsonb,text[],text,uuid[],integer)
  to authenticated,service_role;

-- The review RPC is SECURITY DEFINER and must apply the same check even
-- if a member happens to know a different member's projection UUID.
create or replace function public.review_wine_pairing_projection(
    p_projection_id uuid,
    p_verdict text,
    p_note text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_user_id uuid := (select auth.uid());
    v_projection public.wine_enrichment_projections%rowtype;
    v_note text := nullif(trim(p_note), '');
begin
    if v_user_id is null then
        raise exception using
            errcode = '28000',
            message = 'Authentication is required';
    end if;

    if p_verdict not in ('useful', 'questionable', 'wrong') then
        raise exception using
            errcode = '22023',
            message = 'Unsupported pairing verdict';
    end if;

    select projection.* into v_projection
    from public.wine_enrichment_projections projection
    where projection.id = p_projection_id
      and projection.projection_type = 'pairing'
      and projection.context_key <> 'wine-profile'
      and projection.status = 'current'
      and (not (projection.recommendation ? 'dinner_member_id')
           or projection.recommendation->>'dinner_member_id' = v_user_id::text);

    if not found or not exists (
        select 1
        from public.household_members member
        where member.household_id = v_projection.household_id
          and member.user_id = v_user_id
    ) then
        raise exception using
            errcode = '42501',
            message = 'Current household pairing projection is required';
    end if;

    insert into public.wine_enrichment_projection_feedback (
        projection_id,
        household_id,
        wine_id,
        reviewed_by,
        verdict,
        note
    )
    values (
        v_projection.id,
        v_projection.household_id,
        v_projection.wine_id,
        v_user_id,
        p_verdict,
        v_note
    )
    on conflict (projection_id, reviewed_by)
    do update set
        verdict = excluded.verdict,
        note = excluded.note,
        updated_at = now();

    return jsonb_build_object(
        'projection_id', v_projection.id,
        'verdict', p_verdict,
        'note', v_note,
        'saved', true
    );
end;
$$;

commit;
