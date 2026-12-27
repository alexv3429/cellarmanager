-- A cheap change token precedes the expensive per-wine calculation. It covers
-- member preferences and model inputs without re-ranking on every quiet poll.
begin;
do $patch$
declare original text:=pg_get_functiondef('public.library_session(uuid,text)'::regprocedure); body text;
begin
 body:=replace(original,'declare gen text; changes jsonb;','declare gen text; changes jsonb; maturity_versions jsonb; pairing_version text; identity_tokens jsonb;');
 body:=replace(body, $old$  if gen=p_since then return jsonb_build_object('version',gen); end if;$old$, $new$
  select md5(jsonb_build_array(
    (select jsonb_agg(to_jsonb(p) order by p.dish_key) from public.wine_pairing_preferences p
      where p.household_id=p_household_id and p.user_id=auth.uid()),
    (select jsonb_agg(jsonb_build_array(f.projection_id,f.verdict,f.updated_at) order by f.projection_id)
      from public.wine_enrichment_projection_feedback f where f.household_id=p_household_id and f.reviewed_by=auth.uid()),
    (select jsonb_agg(k.id order by k.id) from public.enrichment_knowledge_versions k where k.status='active'),
    (select generation from private.common_library_cache_generation where singleton),
    private.library_advice_day(),
    (select jsonb_agg(jsonb_build_array(p.id,p.status,p.valid_until,
       (p.valid_until is null or p.valid_until>statement_timestamp())) order by p.id)
       from public.wine_enrichment_projections p where p.household_id=p_household_id
         and p.projection_type='pairing' and p.recommendation->>'dinner_member_id'=auth.uid()::text
         and (p.status in ('withdrawn','superseded') or p.valid_until is not null))
  )::text) into pairing_version;
  gen:=md5(gen||jsonb_build_array(private.library_advice_day(),pairing_version,
    (select to_jsonb(c) from private.member_maturity_calibrations c where c.user_id=auth.uid()),
    (select to_jsonb(s) from private.drinking_window_runtime_switch s where s.singleton),
    (select generation from private.common_library_cache_generation where singleton),
    (select generation from private.common_library_household_generation where household_id=p_household_id),
    (select jsonb_agg(jsonb_build_array(w.id,private.wine_edit_token(w.id)) order by w.id)
       from public.wines w where w.household_id=p_household_id and w.merged_into_wine_id is null),
    (select jsonb_agg(to_jsonb(o) order by o.wine_id) from public.wine_maturity_overrides o where o.household_id=p_household_id),
    (select jsonb_agg(to_jsonb(o) order by o.wine_id) from public.wine_serving_overrides o where o.household_id=p_household_id),
    (select jsonb_agg(to_jsonb(i) order by i.wine_id,i.kind) from private.wine_override_identity i where i.household_id=p_household_id),
    (select jsonb_agg(jsonb_build_array(d.wine_id,d.capability,d.demand_status,
       case when d.demand_status in ('not-found','needs-review','failed') then d.last_error_code end) order by d.wine_id,d.capability)
       from public.enrichment_demands d where d.household_id=p_household_id and d.capability in ('maturity','pairing-profile')
       and not exists(select 1 from public.wine_enrichment_projections p
         where p.household_id=d.household_id and p.wine_id=d.wine_id and p.status='current'
           and ((d.capability='maturity' and p.projection_type='maturity') or
                (d.capability='pairing-profile' and p.projection_type='pairing' and p.context_key='wine-profile'))
           and public.is_current_model_projection(p.id))),
    (select jsonb_agg(jsonb_build_array(p.wine_id,p.projection_type,p.knowledge_version_id,p.status,p.recommendation,
       p.confidence,p.specificity,p.valid_until,(p.valid_until is null or p.valid_until>statement_timestamp())) order by p.wine_id,p.projection_type,p.id)
       from public.wine_enrichment_projections p where p.household_id=p_household_id and p.status='current'
       and (p.projection_type='maturity' or (p.projection_type='pairing' and p.context_key='wine-profile'))),
    (select jsonb_agg(jsonb_build_array(i.projection_id,i.identity_fingerprint) order by i.projection_id)
       from private.maturity_projection_inputs i join public.wine_enrichment_projections p on p.id=i.projection_id
       where p.household_id=p_household_id and p.status='current')
  )::text);
  if gen=p_since then return jsonb_build_object('version',gen); end if;
  select coalesce(jsonb_object_agg(w.id,private.wine_edit_token(w.id)), '{}'::jsonb) into identity_tokens
    from public.wines w where w.household_id=p_household_id and w.merged_into_wine_id is null;
  select coalesce(jsonb_object_agg(item->>'wine_id', encode(extensions.digest(convert_to(jsonb_build_array(
    item->'projection_id',item->'offline_allowed',item->'effective_source',item->'state',item->'first_trial_year',item->'best_start_year',item->'best_end_year',
    item->'as_of_date',item->'window_opinions',item->'window_conflict',item->'confidence',item->'personal_year_shift',
    item->'reference_row_id',item->'reference_version_number',item->'producer_rule_id',item->'profile_layers',item->'profile_warnings',
    public.wine_override_applicable((item->>'wine_id')::uuid,'maturity'),
    public.wine_override_applicable((item->>'wine_id')::uuid,'serving'),
    (select jsonb_agg(jsonb_build_array(d.capability,d.demand_status,
       case when d.demand_status in ('not-found','needs-review','failed') then d.last_error_code end) order by d.capability)
       from public.enrichment_demands d where d.household_id=p_household_id and d.wine_id=(item->>'wine_id')::uuid
         and d.capability in ('maturity','pairing-profile')
         and not exists(select 1 from public.wine_enrichment_projections p
           where p.household_id=d.household_id and p.wine_id=d.wine_id and p.status='current'
             and ((d.capability='maturity' and p.projection_type='maturity') or
                  (d.capability='pairing-profile' and p.projection_type='pairing' and p.context_key='wine-profile'))
             and public.is_current_model_projection(p.id))),
    (select jsonb_agg(jsonb_build_array(l.profile_id,l.knowledge_version_id) order by l.profile_id)
      from public.wine_enrichment_projection_profiles l where l.projection_id=(item->>'projection_id')::uuid),
    (select to_jsonb(o) from public.wine_maturity_overrides o where o.household_id=p_household_id
      and o.wine_id=(item->>'wine_id')::uuid),
    (select jsonb_build_array(p.knowledge_version_id,p.recommendation,p.confidence,p.specificity) from public.wine_enrichment_projections p
      where p.wine_id=(item->>'wine_id')::uuid and p.household_id=p_household_id
        and p.projection_type='pairing' and p.context_key='wine-profile' and p.status='current'
        and private.pairing_profile_applicable(p.id)),
    (select to_jsonb(o) from public.wine_serving_overrides o where o.household_id=p_household_id
      and o.wine_id=(item->>'wine_id')::uuid)
  )::text,'UTF8'),'sha256'),'hex')), '{}'::jsonb) into maturity_versions
  from jsonb_array_elements(private.household_maturity_batch(p_household_id,
    array(select id from public.wines where household_id=p_household_id and merged_into_wine_id is null))) item;$new$);
 body:=replace(body, $old$return jsonb_build_object('version',gen,'wines',coalesce(changes,'{}'));$old$,
  $new$return jsonb_build_object('version',gen,'wines',coalesce(changes,'{}'),'maturity_versions',maturity_versions,'pairing_version',pairing_version,'identity_tokens',identity_tokens);$new$);
 if body=original or strpos(body,'pairing_version')=0 or strpos(body,'''maturity_versions'',maturity_versions')=0 then
   raise exception 'Unexpected library session generation'; end if;
 execute body;
end;
$patch$;
-- Every consumer receives the wine snapshot that produced the decision, so
-- a response cannot outrun the local PowerSync row displayed with it.
do $patch$
declare original text:=pg_get_functiondef('private.household_maturity_batch(uuid,uuid[])'::regprocedure); body text;
begin
 body:=replace(original, $old$    rows_out := array_append(rows_out, item);$old$,
   $new$    item := item || (select jsonb_build_object('wine_identity',private.wine_identity_snapshot(w),
      'wine_edit_token',private.wine_edit_token(w.id),
      'offline_allowed',case item->>'effective_source'
        when 'manual' then true when 'cellar_producer' then true when 'unavailable' then false
        when 'model_estimate' then private.projection_profiles_offline_usable((item->>'projection_id')::uuid)
          and coalesce((select p.valid_until from public.wine_enrichment_projections p where p.id=(item->>'projection_id')::uuid),'infinity'::timestamptz)
            >= (((item->>'as_of_date')::date+1)::timestamp at time zone 'UTC')
        else false end) from public.wines w where w.id=(item->>'wine_id')::uuid);
    rows_out := array_append(rows_out, item);$new$);
 if body=original then raise exception 'Unexpected maturity batch decision'; end if;
 execute body;
end;
$patch$;
-- An excluded candidate is still wine-specific advice. Give clients the same
-- current identity proof as an ordinary suggestion before they display it.
do $patch$
declare original text:=pg_get_functiondef('public.get_dinner_pairing_suggestions(uuid,text,jsonb,text[],text,uuid[],integer)'::regprocedure); body text;
begin
 body:=replace(original, $old$'editorial_pairing',private.common_library_editorial_guidance(v_candidate.wine_id,'pairing')$old$,
  $new$'offline_allowed',private.enrichment_profile_offline_usable(v_dish_profile_id)
        and v_candidate.profile_id is not null and private.projection_profiles_offline_usable(v_candidate.profile_id)
        and not (v_candidate.traits ? '_library') and v_candidate.maturity->'offline_allowed'='true'::jsonb
        and exists(select 1 from private.pairing_profile_sources src
          where src.projection_id=v_candidate.profile_id and (src.source_kind='place' or exists(
            select 1 from public.wine_enrichment_projections mp
            where mp.wine_id=v_candidate.wine_id and mp.household_id=p_household_id
              and mp.projection_type='maturity' and mp.context_key='' and mp.status='current'
              and private.maturity_structure_signature(mp.id)=src.source_signature
              and private.projection_profiles_offline_usable(mp.id)
              and coalesce(mp.valid_until,'infinity'::timestamptz)
                >= (((v_candidate.maturity->>'as_of_date')::date+1)::timestamp at time zone 'UTC'))))
        and jsonb_typeof(v_candidate.characteristics->'sources')='object'
        and not exists(select 1 from jsonb_each(case when jsonb_typeof(v_candidate.characteristics->'sources')='object'
          then v_candidate.characteristics->'sources' else '{}'::jsonb end) s
          where s.value->>'scope' is distinct from 'household')
        and jsonb_array_length(private.common_library_editorial_guidance(v_candidate.wine_id,'pairing'))=0
        and coalesce((select p.valid_until from public.wine_enrichment_projections p where p.id=v_candidate.profile_id),'infinity'::timestamptz)
          >= (((v_candidate.maturity->>'as_of_date')::date+1)::timestamp at time zone 'UTC')
        and coalesce((select p.valid_until from public.wine_enrichment_projections p where p.id=v_projection_id),'infinity'::timestamptz)
          >= (((v_candidate.maturity->>'as_of_date')::date+1)::timestamp at time zone 'UTC'),
      'editorial_pairing',private.common_library_editorial_guidance(v_candidate.wine_id,'pairing')$new$);
 body:=replace(body, $old$v_best_rejected := jsonb_build_object('wine_id',v_candidate.wine_id,$old$,
   $new$v_best_rejected := jsonb_build_object('maturity',v_candidate.maturity,'wine_id',v_candidate.wine_id,$new$);
 if body=original or strpos(body,'''offline_allowed'',private.enrichment_profile_offline_usable')=0 then raise exception 'Unexpected rejected candidate payload'; end if;
 execute body;
end;
$patch$;
-- Reaffirming preserved guidance changes applicability without changing the
-- public override row; pages of one snapshot must never mix both states.
do $patch$
declare original text:=pg_get_functiondef('public.get_household_maturity_overview_page(uuid,uuid,integer)'::regprocedure); body text;
begin
 body:=replace(original, $old$'dinner-2', private.library_generation(p_household_id),$old$,
   $new$'dinner-2', private.library_generation(p_household_id),
    (select jsonb_agg(jsonb_build_array(w.id,private.wine_edit_token(w.id),
       public.wine_override_applicable(w.id,'maturity')) order by w.id)
       from public.wines w where w.household_id=p_household_id),$new$);
 if body=original then raise exception 'Unexpected maturity page generation'; end if;
 execute body;
end;
$patch$;
commit;
