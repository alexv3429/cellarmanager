-- "Trouver et relier": apply admitted evidence at read time. There is no copy
-- of a document in a cellar and no job that writes projections over personal data.
begin;

-- Keep the decision date a server value, also across the overview pages.
create function private.library_advice_day() returns date
language sql stable set search_path = '' as $$ select current_date $$;
revoke all on function private.library_advice_day()
  from public, anon, authenticated, powersync_role, service_role;

-- Resolve the admitted set once per batch. A generic drinking range, a duration,
-- an open bound, or an unknown bottle size cannot stand in for an optimum.
create function private.library_window_offers(p_household_id uuid, p_wine_ids uuid[])
returns jsonb language sql stable set search_path = '' as $$
  with claims as materialized (
    select * from private.library_admitted_claims(p_household_id)
    where kind in ('product','window','edition')
  ), windows as materialized (
    select c.product_id, c.vintage, c.format_ml, c.payload->>'color' as color,
      jsonb_build_object(
        'claim_id', c.claim_id, 'version', c.version,
        'sources', c.sources, 'kind', c.payload->>'original_claim_type',
        'vintage', c.vintage, 'format_ml', c.format_ml,
        'first_trial_year', case when c.payload->>'original_claim_type' = 'estimate'
          then c.payload->'first_trial_year' end,
        'best_start_year', c.payload->'best_start_year',
        'best_end_year', c.payload->'best_end_year') as opinion
    from claims c
    where c.kind = 'window' and c.product_id is not null
      and c.vintage is not null and c.format_ml is not null
      and not exists(select from claims e where e.kind='edition' and e.product_id=c.product_id
        and e.vintage=c.vintage and e.payload->>'status'='not_produced')
      and c.payload->>'original_claim_type' in ('estimate','explicit_optimum')
      and (c.payload->>'best_start_year')::integer <= (c.payload->>'best_end_year')::integer
      and (c.payload->>'original_claim_type' = 'explicit_optimum' or
        (c.payload->>'first_trial_year')::integer <= (c.payload->>'best_start_year')::integer)
  ), bottles as materialized (
    -- Use a confirmed missing year or tint only within the linked product.
    -- The physical volume always comes from stock, never from a dossier.
    select w.id, coalesce(w.vintage,(v.choice->>'vintage')::int) as vintage, w.format_ml,
      case when w.color in ('red','white','rose','orange') then w.color else v.choice->>'color' end color,
      private.library_linked_product(w.id) as product_id
    from public.wines w
    cross join lateral (select case when w.wine_reference_type='product'
      then private.library_wine_variant(w.id) end choice offset 0) v
    where w.household_id = p_household_id and w.id = any(p_wine_ids)
      and w.merged_into_wine_id is null
      and (v.choice->>'format_ml' is null or (v.choice->>'format_ml')::int=w.format_ml)
      and (w.wine_reference_id is not null or exists(select from claims where kind='product'))
  ), linked_profiles as (
    -- Coverage is independent of the dates. A linked profile still exists
    -- with no narrative, tasting window or model contribution.
    select b.id, c.kind='product' as product,
      c.kind='edition' and c.payload->>'status'='produced' and c.vintage=b.vintage
        and (c.format_ml is null or c.format_ml=b.format_ml)
        and (c.payload->>'color' is null or c.payload->>'color'=b.color) as edition
    from bottles b join claims c on c.product_id=b.product_id and c.kind in ('product','edition')
    union all
    -- Older shared dossiers also have explicit graph links. Ignore stale
    -- attestations and profiles whose original mapping has since changed.
    select b.id, true, exists(
      select from private.common_library_profile_canonical_intake i
      join public.wine_reference_releases r on r.id=i.canonical_id
      where i.exchange_id=p.exchange_id and i.identity_kind='release'
        and r.product_id=b.product_id and r.vintage_year=b.vintage)
    from bottles b join private.common_library_profile_canonical_intake p
      on p.identity_kind='product' and p.canonical_id=b.product_id
    join private.common_library_owned_editorial_profiles a on a.exchange_id=p.exchange_id
    join private.drinking_window_profile_exchanges e on e.id=p.exchange_id and e.document_sha256=a.document_sha256
    where not exists(select from private.common_library_profile_identity_decisions d where d.exchange_id=p.exchange_id)
  ), documented as (
    select id,bool_or(product) product,bool_or(edition) edition from linked_profiles group by id
  ), colours as (
    -- Independent files may declare the colour on the product, the edition
    -- or the opinion. A colourless optimum is ambiguous with two variants.
    select s.product_id,s.vintage,s.format_ml,count(distinct c.payload->>'color') as choices,
      min(c.payload->>'color') as only_colour
    from (select distinct product_id,vintage,format_ml from windows) s
    left join claims c on c.product_id=s.product_id
      and (c.vintage is null or c.vintage=s.vintage)
      and (coalesce(c.format_ml,(c.payload->>'format_constraint_ml')::int,s.format_ml)=s.format_ml)
      and c.payload->>'color' in ('red','white','rose','orange')
    group by s.product_id,s.vintage,s.format_ml
  ), relevant as (
    select b.id, c.opinion, c.format_ml = b.format_ml as same_volume
    from bottles b join windows c on c.product_id = b.product_id and c.vintage = b.vintage
    join colours t on t.product_id=c.product_id and t.vintage=c.vintage and t.format_ml=c.format_ml
    where (c.color is null and t.choices<=1 and (t.choices=0 or b.color is null or b.color=t.only_colour))
      or c.color=b.color
      or (b.color is null and t.choices=1 and c.color=private.library_wine_traits(b.id)->>'color')
  ), by_wine as (
    select id, jsonb_build_object(
      'opinions', coalesce(jsonb_agg(distinct opinion order by opinion) filter (where same_volume), '[]'::jsonb),
      'other_formats', bool_or(not same_volume)) as offers
    from relevant group by id
  )
  select coalesce(jsonb_object_agg(id, coalesce(offers,'{}'::jsonb) ||
    jsonb_build_object('documented_product',product,'documented_edition',edition)), '{}'::jsonb)
  from by_wine full join documented using (id)
$$;

revoke all on function private.library_window_offers(uuid,uuid[])
  from public, anon, authenticated, powersync_role, service_role;

-- The contribution summary is descriptive. Only actual, accessible links
-- establish coverage. An absent projection is not a request for more data.
create function private.library_profile_inventory(p_household_id uuid,p_row jsonb,p_offer jsonb)
returns jsonb language sql stable set search_path = '' as $$
  with linked as (
    select e.profile_type
    from public.wine_enrichment_projections p
    join public.wine_enrichment_projection_profiles l on l.projection_id=p.id
    join public.enrichment_profiles e on e.id=l.profile_id and e.review_status='reviewed'
    where p.household_id=p_household_id and p.wine_id=(p_row->>'wine_id')::uuid
      and p.id=(p_row->>'projection_id')::uuid and p.status='current' and p.projection_type='maturity'
  ), checked as (
    select exists(select from linked) and p_row->>'effective_source'='model_estimate'
      and coalesce(p_row->>'demand_status','complete')='complete' as complete,
      (p_offer->>'documented_product')::boolean as product,
      (p_offer->>'documented_edition')::boolean as edition
  )
  select jsonb_build_object(
    'producer',case when product or exists(select from linked where profile_type='producer-era')
      then 'known' when complete then 'absent' else 'unknown' end,
    'cuvee',case when product or exists(select from linked where profile_type='cuvee')
      then 'known' when complete then 'absent' else 'unknown' end,
    'vintage',case when edition or exists(select from linked where profile_type in ('vintage','release'))
      then 'known' when complete then 'absent' else 'unknown' end)
  from checked
$$;
revoke all on function private.library_profile_inventory(uuid,jsonb,jsonb)
  from public, anon, authenticated, powersync_role, service_role;

-- A partial optimum can corroborate an identical full estimate. It does not
-- create a first-tasting year. Contradictions never select a "latest" winner.
create function private.library_window_consensus(p_opinions jsonb)
returns jsonb language sql immutable set search_path = '' as $$
  select case when count(*) = 0 then null
    when count(distinct (value->'best_start_year', value->'best_end_year')) > 1
      or count(distinct value->>'first_trial_year') > 1 then jsonb_build_object('conflict',true)
    else jsonb_build_object(
      'first_trial_year', min((value->>'first_trial_year')::integer),
      'best_start_year', min((value->>'best_start_year')::integer),
      'best_end_year', min((value->>'best_end_year')::integer)) end
  from jsonb_array_elements(p_opinions)
$$;
revoke all on function private.library_window_consensus(jsonb)
  from public, anon, authenticated, powersync_role, service_role;

-- Make the existing placement policy consume the actual selected state. Its
-- legacy signature still computes a state from three dates for old callers.
do $patch$
declare
  body text := pg_get_functiondef('private.common_library_editorial_storage(uuid,integer,integer,integer)'::regprocedure);
begin
  body := regexp_replace(body, 'private.common_library_editorial_storage\([^)]*\)',
    'private.library_place_for_decision(p_wine uuid, p_decision jsonb)');
  body := replace(body,
    'v_state:=private.maturity_state_from_window(extract(year from current_date)::integer,p_first,p_start,p_end,null);',
    $new$v_state:=p_decision->>'state';
    if v_state is null then return null; end if;$new$);
  body := replace(body,$old$return jsonb_build_object('purpose',v_purpose$old$,
    $new$return jsonb_build_object('decision',p_decision,'purpose',v_purpose$new$);
  if strpos(body,'private.library_place_for_decision')=0 or strpos(body,'p_decision->>')=0
     or strpos(body,'''decision'',p_decision')=0 then
    raise exception 'Unexpected placement policy';
  end if;
  execute body;
end;
$patch$;
revoke all on function private.library_place_for_decision(uuid,jsonb)
  from public, anon, authenticated, powersync_role, service_role;
create or replace function private.common_library_editorial_storage(
  p_wine uuid,p_first integer,p_start integer,p_end integer
) returns jsonb language sql stable security definer set search_path = '' as $$
  select private.library_place_for_decision(p_wine,jsonb_build_object('state',
    private.maturity_state_from_window(extract(year from current_date)::integer,p_first,p_start,p_end,null)
  )) - 'decision'
$$;

create or replace function private.household_maturity_batch(p_household_id uuid, p_wine_ids uuid[])
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  item jsonb;
  rows_out jsonb[] := '{}';
  offers jsonb;
  opinions jsonb;
  selection jsonb;
  editorial jsonb;
  storage jsonb;
  explicit_purpose text;
  year_shift integer;
  as_of_date date := private.library_advice_day();
  as_of_year integer := extract(year from as_of_date)::integer;
  first_year integer;
  start_year integer;
  end_year integer;
  gap integer;
  state text;
  decision jsonb;
begin
  perform private.require_household_member(p_household_id);
  offers := private.library_window_offers(p_household_id,p_wine_ids);
  for item in select value from jsonb_array_elements(
      private.household_maturity_before_editorial_batch(p_household_id, p_wine_ids))
  loop
    -- The prior chain still owns manual dates, household rules, reviewed
    -- references, and safety checks on identity. Never override those here.
    opinions := offers->(item->>'wine_id')->'opinions';
    selection := null;
    if item->>'effective_source' = 'model_estimate' or (
      item->>'effective_source' = 'unavailable' and
      case when jsonb_typeof(item->'profile_warnings') = 'array'
        then jsonb_array_length(item->'profile_warnings') = 0 else true end
    ) then
      editorial := private.common_library_editorial_window_with_context(
        (item->>'wine_id')::uuid, item->'__reference_context');
      if jsonb_array_length(opinions) > 0 then
        -- A previously shared, equally precise release is still evidence.
        if editorial->>'matched_scope' = 'release' then
          opinions := opinions || jsonb_build_object(
            'claim_id',editorial->>'reference_row_id','version',editorial->>'reference_row_id',
            'sources',editorial->'source_profiles','kind','estimate',
            'vintage',opinions#>'{0,vintage}','format_ml',opinions#>'{0,format_ml}',
            'first_trial_year',editorial->'first_trial_year','best_start_year',editorial->'best_start_year',
            'best_end_year',editorial->'best_end_year');
        end if;
        selection := private.library_window_consensus(opinions);
        item := item || jsonb_build_object('window_opinions',opinions);
        editorial := selection;
      end if;
      if selection->'conflict' = 'true'::jsonb then
        item := item || jsonb_build_object(
          'window_conflict',true,'effective_source','unavailable','headline','Diverging opinions',
          'first_trial_year',null,'best_start_year',null,'best_end_year',null,'drink_by_year',null,
          'is_personalized',false,'large_model_difference',false);
      elsif editorial is not null then
        year_shift := coalesce((item->>'personal_year_shift')::integer, 0);
        first_year := (editorial->>'first_trial_year')::integer + year_shift;
        start_year := (editorial->>'best_start_year')::integer + year_shift;
        end_year := (editorial->>'best_end_year')::integer + year_shift;
        gap := greatest(abs(first_year - (item->>'first_trial_year')::integer),
                        abs(start_year - (item->>'best_start_year')::integer),
                        abs(end_year - (item->>'best_end_year')::integer));
        item := item || jsonb_build_object(
          'effective_source', 'editorial_estimate', 'headline', 'Shared editorial estimate',
          'first_trial_year', first_year, 'best_start_year', start_year,
          'best_end_year', end_year, 'drink_by_year', null,
          'is_personalized', year_shift <> 0, 'large_model_difference', coalesce(gap >= 5,false),
          'optimum_only',first_year is null);
      end if;
    end if;

    first_year := (item->>'first_trial_year')::integer;
    start_year := (item->>'best_start_year')::integer;
    end_year := (item->>'best_end_year')::integer;
    state := case when item->'optimum_only' = 'true'::jsonb then
      case when as_of_year > end_year then 'assess-now' when as_of_year >= start_year then 'ready' end
      else private.maturity_state_from_window(as_of_year, first_year, start_year, end_year, null) end;
    decision := jsonb_build_object('wine_id',item->'wine_id','as_of_date',as_of_date,
      'as_of_year',as_of_year,'effective_source',item->'effective_source','state',state,
      'first_trial_year',first_year,'best_start_year',start_year,'best_end_year',end_year,
      'claim_ids',coalesce(jsonb_path_query_array(item,'$.window_opinions[*].claim_id'),'[]'::jsonb));
    -- Only applicable changes can change this token. In particular neither a
    -- different format nor a new historical note invalidates the decision.
    decision := decision || jsonb_build_object('decision_version', encode(extensions.digest(convert_to(
      jsonb_build_array('dinner-2',decision,item->'window_opinions',
        item->'reference_row_id',item->'producer_rule_id',
        case when item->>'effective_source'='model_estimate' then item->'projection_id' end,
        item->'is_personalized',item->'personal_year_shift')::text,'UTF8'),'sha256'),'hex'));

    storage := null;
    explicit_purpose := null;
    if item->>'effective_source' = 'manual' then
      select o.storage_purpose into explicit_purpose from public.wine_maturity_overrides o
      where o.household_id = p_household_id and o.wine_id = (item->>'wine_id')::uuid;
    end if;
    if state is not null and explicit_purpose is null then
      storage := private.library_place_for_decision((item->>'wine_id')::uuid,decision);
    end if;

    item := (item - '__reference_context') || decision || jsonb_build_object(
      'profile_inventory',private.library_profile_inventory(p_household_id,item,offers->(item->>'wine_id')),
      'state_label', case when state is not null then private.maturity_state_label(state) end,
      'urgency', case when state is not null then private.maturity_urgency(state) end,
      'urgency_score', case when state is not null then private.maturity_urgency_score(state) else 0 end,
      'effective_storage', storage,
      'storage_purpose', coalesce(explicit_purpose, storage->>'purpose'),
      'move_needed', coalesce((storage#>>'{move,needed}')::boolean, false),
      'move_message', storage#>>'{move,message}');
    if item->>'effective_source' = 'model_estimate' then
      item := item || jsonb_build_object('headline', private.maturity_state_label(state));
    end if;
    if offers#>>array[item->>'wine_id','other_formats'] = 'true' then
      item := item || jsonb_build_object('other_formats',true);
    end if;
    rows_out := array_append(rows_out, item);
  end loop;
  return to_jsonb(rows_out);
end;
$$;

-- Carry the exact shared decision into score calculation, including the case
-- of a conflict (unknown readiness, never an "at its best" bonus).
create function private.library_score_pairing(
  p_traits jsonb,p_attributes jsonb,p_decision jsonb,p_style text,p_verdict text
) returns jsonb language sql stable set search_path = '' as $$
  select private.score_wine_pairing(p_traits,p_attributes,p_decision->>'state',p_style,p_verdict)
    || jsonb_build_object('maturity_version',p_decision->'decision_version')
$$;
revoke all on function private.library_score_pairing(jsonb,jsonb,jsonb,text,text)
  from public, anon, authenticated, powersync_role, service_role;

-- Only an explicitly general, typed cuvée hypothesis can influence the
-- structural model. A recommendation in prose never becomes a score.
create function private.library_structures(p_household_id uuid)
returns jsonb language sql stable set search_path = '' as $$
  with eligible as materialized (
    select c.product_id,c.format_ml,c.payload->>'color' as color,
      ((c.payload->'traits_0_to_5') - 'savoury') ||
      jsonb_build_object('savory',c.payload#>'{traits_0_to_5,savoury}') as traits,
      c.claim_id,c.sources
    from private.library_admitted_claims(p_household_id) c
    where c.kind='fact' and c.payload->>'kind'='structure' and c.product_id is not null
      and c.vintage is null and c.payload->>'color' is not null
      and c.payload->>'scope' in (
        'grape_and_appellation_based_editorial_template_not_vintage_tasting',
        'cuvee_general_not_exact_release','cuvee_general_non_vintage_specific',
        'style_de_cuvee_non_millesime_specifique','cuvee_typical_style_not_vintage_specific',
        'style_de_cuvee_non_millesime','general_cuvee_not_release',
        'style de cuvée, hors millésime et lot; format non spécifique',
        'style de cuvée, hors millésime et format','cuvee_style_not_vintage_specific')
      and lower(c.payload->>'values_are') ~ '(editorial|éditorial|estim|hypoth|inference|model|modél)'
  ), scoped as (
    select concat_ws('/',product_id,color,format_ml) as subject,
      case when count(distinct traits)=1 then min(traits::text)::jsonb ||
        jsonb_build_object('_library',jsonb_build_object(
          'scope','product','status','editorial_estimate','origin','document',
          'revision_ids',jsonb_agg(distinct claim_id order by claim_id),
          'source_profiles',jsonb_agg(distinct s->>'title' order by s->>'title')))
        else '{}'::jsonb end as profile
    from eligible cross join lateral jsonb_array_elements(sources) s
    where private.common_library_pairing_traits_complete(traits)
    group by product_id,color,format_ml
  )
  select coalesce(jsonb_object_agg(subject,profile),'{}'::jsonb) from scoped
$$;

create function private.library_structure_for(p_wine uuid, p_profiles jsonb, p_characteristics jsonb)
returns jsonb language plpgsql stable set search_path = '' as $$
declare product uuid; subject text; ml integer;
begin
  if p_profiles = '{}'::jsonb then return null; end if;
  product := private.library_linked_product(p_wine);
  if product is null then return null; end if;
  select product::text||'/'||coalesce(p_characteristics->>'color',color),format_ml
    into subject,ml from public.wines where id=p_wine;
  return coalesce(p_profiles->(subject||'/'||ml::text),p_profiles->subject);
end;
$$;

-- A published or more specific structure keeps precedence. The scorer uses
-- six ordered levels. A numeric score never creates a category in return.
create function private.library_scoring_traits(p_traits jsonb,p_characteristics jsonb,p_structure jsonb)
returns jsonb language sql immutable set search_path = '' as $$
  select case when p_traits#>>'{_library,status}'='published'
    or p_traits#>>'{_library,scope}' in ('release','product')
    or (p_traits#>'{_library,conflicting_fields}') ? 'sweetness'
    then p_traits else p_traits || coalesce(p_structure,'{}') || jsonb_strip_nulls(jsonb_build_object('sweetness',
      case p_characteristics->>'sweetness'
        when 'bone-dry' then 0 when 'dry' then 1 when 'off-dry' then 2
        when 'medium-sweet' then 3 when 'sweet' then 4 when 'liquoreux' then 5 end))
    end
$$;

create function private.library_serving_style(p_color text,p_characteristics jsonb)
returns text language sql immutable set search_path = '' as $$
  select case when p_characteristics->'sparkling'='true'::jsonb then 'sparkling'
    when p_characteristics->>'fortification' in ('fortified','muted') then 'fortified'
    else coalesce(p_characteristics->>'color',p_color) end
$$;
revoke all on function private.library_scoring_traits(jsonb,jsonb,jsonb),private.library_serving_style(text,jsonb),
  private.library_structures(uuid),private.library_structure_for(uuid,jsonb,jsonb)
  from public, anon, authenticated, powersync_role, service_role;

-- Update only the interfaces to the existing engines. Keep every visibility,
-- eligibility and cellar check, including the filters ahead of the ranking.
do $patch$
declare
  body text;
begin
  body := pg_get_functiondef('public.get_household_maturity_overview_page(uuid,uuid,integer)'::regprocedure);
  body := replace(body, 'current_date', 'private.library_advice_day()');
  body := replace(body, '''dinner-1'',', '''dinner-2'', private.library_generation(p_household_id),');
  if strpos(body,'private.library_generation')=0 or strpos(body,'private.library_advice_day()')=0 then
    raise exception 'Unexpected overview paging policy';
  end if;
  execute body;

  body := pg_get_functiondef('public.get_wine_maturity(uuid)'::regprocedure);
  body := replace(body,$old$if decision->>'effective_source' = 'editorial_estimate' then$old$,
    $new$if decision->>'effective_source' = 'editorial_estimate' and not (decision ? 'window_opinions') then$new$);
  if strpos(body,'''window_opinions''')=0 then raise exception 'Unexpected editorial detail'; end if;
  execute body;

  body := pg_get_functiondef('public.get_wine_personal_guidance_before_editorial_sharing(uuid)'::regprocedure);
  body := replace(body,'v_maturity_state text;', 'v_maturity_state text; v_characteristics jsonb; v_traits jsonb;');
  body := replace(body,$old$if v_pairing.id is not null then
        v_model := private.calculate_wine_serving_guidance(
            v_pairing.recommendation ->> 'wine_color',
            v_pairing.recommendation -> 'traits',
            v_maturity_state,
            v_pairing.confidence,
            v_pairing.specificity,
            v_pairing.calculated_at
        );$old$,
    $new$v_characteristics := private.library_wine_traits(p_wine_id);
    v_traits := private.library_scoring_traits(coalesce(v_pairing.recommendation->'traits','{}'),
      v_characteristics,private.library_structure_for(p_wine_id,private.library_structures(v_household_id),v_characteristics));
    if v_pairing.id is not null or private.common_library_pairing_traits_complete(v_traits) then
        v_model := private.calculate_wine_serving_guidance(
          private.library_serving_style(v_pairing.recommendation->>'wine_color',v_characteristics),
          v_traits,v_maturity_state,
          case when v_traits ? '_library' then 0.5 else v_pairing.confidence end,
          case when v_traits ? '_library' then 'cuvee' else v_pairing.specificity end,
          case when v_traits ? '_library' then statement_timestamp() else v_pairing.calculated_at end
        );$new$);
  body := replace(body,$old$'model', v_model,$old$,
     $new$'model', v_model,'characteristics',v_characteristics,'library_structure',v_traits->'_library',$new$);
  if strpos(body,'private.library_wine_traits')=0 or strpos(body,'private.library_scoring_traits')=0
     or strpos(body,'private.library_serving_style')=0 or strpos(body,'''characteristics''')=0 then
    raise exception 'Unexpected serving engine';
  end if;
  execute body;

  body := pg_get_functiondef('public.get_dinner_pairing_suggestions(uuid,text,jsonb,text[],text,uuid[],integer)'::regprocedure);
  body := replace(body, $old$'dinner-1.0.0'$old$, $new$'dinner-2.0.0'$new$);
  body := replace(body,'v_candidates jsonb;', 'v_candidates jsonb; v_structures jsonb;');
  body := replace(body,'for v_candidate in', 'v_structures := private.library_structures(p_household_id);
  for v_candidate in');
  body := replace(body,'p.recommendation->''warnings'' profile_warnings,',
    'p.recommendation->''warnings'' profile_warnings,private.library_wine_traits(w.id) characteristics,');
  body := replace(body,'v_shared,v_published,v_candidates,v_broad,v_linked_names) traits,',
    'v_shared,v_published,v_candidates,v_broad,v_linked_names) base_traits,');
  body := replace(body,'select * from profiles where private.common_library_pairing_traits_complete(traits)',
    'select * from (select profiles.*,private.library_scoring_traits(base_traits,characteristics,
      private.library_structure_for(wine_id,v_structures,characteristics)) traits from profiles) q
       where private.common_library_pairing_traits_complete(traits)');
  body := replace(body,'select * from complete where cardinality(v_colors) = 0 or wine_color = any(v_colors)',
    $new$select * from complete where cardinality(v_colors) = 0
      or coalesce(characteristics->>'color',wine_color) = any(v_colors)
      or ('sparkling' = any(v_colors) and characteristics->'sparkling'='true'::jsonb)
      or ('fortified' = any(v_colors) and characteristics->>'fortification' in ('fortified','muted'))
      or ('sweet' = any(v_colors) and characteristics->>'sweetness' in ('medium-sweet','sweet','liquoreux'))$new$);
  body := replace(body,$old$private.score_wine_pairing(e.traits,v_attributes,
          m.maturity->>'state',v_style,previous.verdict)$old$,
    $new$private.library_score_pairing(e.traits,v_attributes,m.maturity,v_style,previous.verdict)$new$);
  body := replace(body,'v_context_hash,v_candidate.verdict,v_candidate.maturity_state,',
    $new$v_context_hash,v_candidate.verdict,v_candidate.maturity_state,
      v_candidate.score->'maturity_version',v_candidate.characteristics,$new$);
  body := replace(body,$old$'maturity_state',v_candidate.maturity_state,$old$,
    $new$'maturity_state',v_candidate.maturity_state,'maturity_version',v_candidate.score->'maturity_version',$new$);
  body := replace(body,$old$'maturity',v_candidate.maturity,$old$,
    $new$'maturity',v_candidate.maturity,'characteristics',v_candidate.characteristics,$new$);
  -- The projection survives a rights withdrawal. Keep source labels only in
  -- the current, permission-checked RPC result, never in the saved projection.
  body := replace(body,$old$'library_structure',v_candidate.traits->'_library')$old$,
    $new$'library_structure',case when v_candidate.traits#>>'{_library,origin}'='document' then null
      else v_candidate.traits->'_library' end)$new$);
  if strpos(body,'private.library_wine_traits')=0 or strpos(body,'private.library_scoring_traits')=0
     or strpos(body,'private.library_score_pairing')=0 or strpos(body,'base_traits,')=0
     or strpos(body,'''maturity_version'',v_candidate.score')=0
     or strpos(body,'''characteristics'',v_candidate.characteristics')=0
     or strpos(body,'characteristics->>''fortification''')=0
     or strpos(body,'v_structures :=')=0 or strpos(body,'''{_library,origin}''')=0 then
    raise exception 'Unexpected dinner engine';
  end if;
  execute body;
end;
$patch$;

commit;
