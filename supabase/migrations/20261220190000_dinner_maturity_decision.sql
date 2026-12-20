-- A decision is private to the signed-in member and evaluated on the SQL
-- calendar. Keep the existing identity checks, exclusions and priority rules.
-- Do not update stored projections when reading a member's effective window.
begin;

create or replace function private.household_maturity_batch(p_household_id uuid, p_wine_ids uuid[])
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  item jsonb;
  rows_out jsonb[] := '{}';
  editorial jsonb;
  storage jsonb;
  explicit_purpose text;
  year_shift integer;
  as_of_year integer := extract(year from current_date)::integer;
  first_year integer;
  start_year integer;
  end_year integer;
  gap integer;
  state text;
begin
  -- Performs membership check. Manual dates > household producer rule >
  -- reviewed reference. An identity conflict must also block editorial fallback.
  for item in select value from jsonb_array_elements(
      private.household_maturity_before_editorial_batch(p_household_id, p_wine_ids))
  loop
    if item->>'effective_source' = 'model_estimate' or (
      item->>'effective_source' = 'unavailable' and
      case when jsonb_typeof(item->'profile_warnings') = 'array'
        then jsonb_array_length(item->'profile_warnings') = 0 else true end
    ) then
      editorial := private.common_library_editorial_window_with_context(
        (item->>'wine_id')::uuid, item->'__reference_context');
      if editorial is not null then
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
          'is_personalized', year_shift <> 0, 'large_model_difference', coalesce(gap >= 5,false));
      end if;
    end if;

    -- Three annual milestones only. A fourth, historical date is retained
    -- as metadata, never allowed to change the badge or the dinner score.
    first_year := (item->>'first_trial_year')::integer;
    start_year := (item->>'best_start_year')::integer;
    end_year := (item->>'best_end_year')::integer;
    state := private.maturity_state_from_window(as_of_year, first_year, start_year, end_year, null);
    storage := null;
    explicit_purpose := null;
    if item->>'effective_source' = 'manual' then
      select o.storage_purpose into explicit_purpose from public.wine_maturity_overrides o
      where o.household_id = p_household_id and o.wine_id = (item->>'wine_id')::uuid;
    end if;
    if state is not null and explicit_purpose is null then
      -- Recompute from the *current* holdings even for model estimates. A
      -- mixed position satisfies either purpose. No stale movement hints.
      storage := private.common_library_editorial_storage(
        (item->>'wine_id')::uuid, first_year, start_year, end_year);
    end if;

    item := (item - '__reference_context') || jsonb_build_object(
      'as_of_date', current_date, 'as_of_year', as_of_year,
      'state', state,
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
    rows_out := array_append(rows_out, item);
  end loop;
  return to_jsonb(rows_out);
end;
$$;

create or replace function public.get_household_maturity_overview(p_household_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare ids uuid[];
begin
  perform private.require_household_member(p_household_id);
  select coalesce(array_agg(id order by id), '{}'::uuid[]) into ids
    from public.wines where household_id = p_household_id;
  return private.household_maturity_batch(p_household_id, ids);
end;
$$;

-- Bind every page to the same set of keys, date, member and input revisions.
-- Reuse the common-library invalidation generations. No personal data or
-- internal transaction identifiers are returned in the opaque change token.
create or replace function public.get_household_maturity_overview_page(
  p_household_id uuid, p_after uuid default null, p_limit integer default 40
) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  ids uuid[];
  next_id uuid;
  cursors jsonb;
  total integer;
  snapshot_version text;
  member_id uuid := auth.uid();
begin
  perform private.require_household_member(p_household_id);
  if p_limit is null or p_limit not between 1 and 50 then
    raise exception using errcode = '22023', message = 'Choose a page size between 1 and 50';
  end if;
  select count(*)::integer,
    case when p_after is null then coalesce(jsonb_agg(id order by id)
      filter (where rn % p_limit = 0 and rn < n), '[]'::jsonb) end
    into total, cursors
  from (
    select id,row_number() over(order by id) rn,count(*) over() n
    from public.wines where household_id = p_household_id
  ) ranked;

  select coalesce(array_agg(id order by id), '{}'::uuid[]) into ids from (
    select id from public.wines where household_id = p_household_id
      and (p_after is null or id > p_after) order by id limit p_limit + 1
  ) selected;
  if cardinality(ids) > p_limit then
    next_id := ids[p_limit];
    ids := ids[1:p_limit];
  end if;

  select encode(extensions.digest(convert_to(jsonb_build_array(
    'dinner-1', current_date, p_household_id, member_id,
    (select role from public.household_members where household_id = p_household_id and user_id = member_id),
    (select year_shift from private.member_maturity_calibrations where user_id = member_id),
    (select generation from private.common_library_cache_generation where singleton),
    (select generation from private.common_library_household_generation where household_id = p_household_id),
    (select row(enabled,version_id) from private.drinking_window_runtime_switch where singleton),
    (select array_agg(row(id,xmin) order by id) from public.wines where household_id = p_household_id),
    (select array_agg(row(id,revision,quantity,location_id) order by id) from public.holdings where household_id = p_household_id),
    (select array_agg(row(id,is_active) order by id) from public.cellars where household_id = p_household_id),
    (select array_agg(row(id,cellar_id,is_active,storage_purpose) order by id) from public.locations where household_id = p_household_id),
    (select array_agg(row(wine_id,first_trial_year,best_start_year,best_end_year,drink_by_year,storage_purpose)
      order by wine_id) from public.wine_maturity_overrides where household_id = p_household_id),
    (select array_agg(row(id,first_trial_year,best_start_year,best_end_year,updated_at) order by id)
      from private.household_producer_window_rules where household_id = p_household_id),
    (select array_agg(row(p.id,p.xmin,f.verdict) order by p.id)
      from public.wine_enrichment_projections p
      left join public.wine_enrichment_projection_feedback f on f.projection_id = p.id and f.reviewed_by = member_id
      where p.household_id = p_household_id and p.projection_type = 'maturity' and p.status = 'current'),
    (select array_agg(row(id,demand_status,last_error_code) order by id) from public.enrichment_demands
      where household_id = p_household_id and capability = 'maturity')
  )::text,'UTF8'),'sha256'),'hex') into snapshot_version;

  return jsonb_build_object('items', private.household_maturity_batch(p_household_id, ids),
    'next_cursor', next_id, 'page_cursors', cursors, 'expected_wine_ids', ids,
    'total_count', total, 'snapshot_version', snapshot_version, 'as_of_date', current_date);
end;
$$;

create or replace function public.get_wine_maturity(p_wine_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  details jsonb;
  decision jsonb;
  estimate jsonb;
  household uuid;
begin
  -- Keep the original authorisation error and supporting sources. The
  -- additional documents in this response never decide the selected dates.
  details := public.get_wine_maturity_before_editorial_sharing(p_wine_id);
  select household_id into strict household from public.wines where id = p_wine_id;
  decision := private.household_maturity_batch(household,array[p_wine_id])->0;
  if decision->>'effective_source' = 'editorial_estimate' then
    estimate := private.common_library_editorial_window_for_wine(p_wine_id);
    details := details || jsonb_build_object('editorial_reference', estimate || jsonb_build_object(
      'personal_year_shift',decision->'personal_year_shift',
      'effective_first_trial_year',decision->'first_trial_year',
      'effective_best_start_year',decision->'best_start_year',
      'effective_best_end_year',decision->'best_end_year',
      'large_model_difference',decision->'large_model_difference'));
  end if;
  if decision->>'effective_storage' is not null then
    details := details || jsonb_build_object('effective_storage',decision->'effective_storage');
  end if;
  return details || jsonb_build_object('effective_source',decision->'effective_source',
                                        'effective_maturity',decision);
end;
$$;

-- Reuse the same input for model aeration. Manual serving overrides and
-- the author/household visibility of observations remain independent.
create or replace function public.get_wine_personal_guidance_before_editorial_sharing(p_wine_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    v_user_id uuid := (select auth.uid());
    v_household_id uuid;
    v_pairing public.wine_enrichment_projections%rowtype;
    v_maturity_state text;
    v_demand_status text;
    v_assessment_reason text;
    v_model jsonb;
    v_override jsonb;
    v_observations jsonb;
begin
    v_household_id := private.require_wine_member(p_wine_id);

    select demand.demand_status, demand.last_error_code
    into v_demand_status, v_assessment_reason
    from public.enrichment_demands demand
    where demand.household_id = v_household_id
      and demand.wine_id = p_wine_id
      and demand.capability = 'pairing-profile';

    select projection.*
    into v_pairing
    from public.wine_enrichment_projections projection
    where projection.household_id = v_household_id
      and projection.wine_id = p_wine_id
      and projection.projection_type = 'pairing'
      and projection.context_key = 'wine-profile'
      and projection.status = 'current'
    order by projection.calculated_at desc
    limit 1;

    v_maturity_state := private.household_maturity_batch(v_household_id,array[p_wine_id])#>>'{0,state}';

    if v_pairing.id is not null then
        v_model := private.calculate_wine_serving_guidance(
            v_pairing.recommendation ->> 'wine_color',
            v_pairing.recommendation -> 'traits',
            v_maturity_state,
            v_pairing.confidence,
            v_pairing.specificity,
            v_pairing.calculated_at
        );
    end if;

    select jsonb_build_object(
        'temperature_min_c', serving.temperature_min_c,
        'temperature_max_c', serving.temperature_max_c,
        'aeration_min_minutes', serving.aeration_min_minutes,
        'aeration_max_minutes', serving.aeration_max_minutes,
        'method', serving.method,
        'note', serving.note,
        'updated_at', serving.updated_at
    )
    into v_override
    from public.wine_serving_overrides serving
    where serving.household_id = v_household_id
      and serving.wine_id = p_wine_id;

    select coalesce(
        jsonb_agg(
            jsonb_build_object(
                'id', observation.id,
                'visibility', observation.visibility,
                'observation_type', observation.observation_type,
                'observed_on', observation.observed_on,
                'maturity_assessment', observation.maturity_assessment,
                'pairing_dish', observation.pairing_dish,
                'pairing_verdict', observation.pairing_verdict,
                'ratings', jsonb_build_object(
                    'body', observation.body_rating,
                    'acidity', observation.acidity_rating,
                    'tannin', observation.tannin_rating,
                    'freshness', observation.freshness_rating
                ),
                'note', observation.note,
                'is_author', observation.recorded_by = v_user_id,
                'created_at', observation.created_at,
                'updated_at', observation.updated_at
            )
            order by observation.observed_on desc, observation.updated_at desc
        ),
        '[]'::jsonb
    )
    into v_observations
    from public.household_wine_observations observation
    where observation.household_id = v_household_id
      and observation.wine_id = p_wine_id
      and (
          observation.visibility = 'household'
          or observation.recorded_by = v_user_id
      );

    return jsonb_build_object(
        'wine_id', p_wine_id,
        'serving', jsonb_build_object(
            'demand_status', v_demand_status,
            'assessment_reason', v_assessment_reason,
            'model', v_model,
            'maturity_state', v_maturity_state,
            'override', v_override
        ),
        'observations', v_observations
    );
end;
$$;

commit;
