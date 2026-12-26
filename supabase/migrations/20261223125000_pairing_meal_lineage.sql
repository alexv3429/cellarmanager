-- A saved dish match is only current while both its applicable wine profile
-- and its permitted documentary inputs are still current.
begin;
create table private.pairing_meal_inputs (
 projection_id uuid primary key references public.wine_enrichment_projections(id) on delete cascade,
 profile_projection_id uuid references public.wine_enrichment_projections(id) on delete cascade,
 dish_profile_id uuid not null references public.enrichment_profiles(id),
 evidence_generation text not null,
 maturity_version text
);
revoke all on private.pairing_meal_inputs from public,anon,authenticated,powersync_role,service_role;
create function private.pairing_evidence_generation(p_household uuid,p_member uuid) returns text
language sql stable security definer set search_path='' as $$
 select md5(jsonb_build_array(private.library_generation(p_household),
  (select generation from private.common_library_cache_generation where singleton),
  (select generation from private.common_library_household_generation where household_id=p_household),
  (select jsonb_agg(to_jsonb(p) order by p.dish_key) from public.wine_pairing_preferences p
    where p.household_id=p_household and p.user_id=p_member),
  (select jsonb_agg(jsonb_build_array(f.projection_id,f.verdict) order by f.projection_id)
    from public.wine_enrichment_projection_feedback f where f.household_id=p_household and f.reviewed_by=p_member))::text)
$$;
revoke all on function private.pairing_evidence_generation(uuid,uuid) from public,anon,authenticated,powersync_role,service_role;
create function private.pairing_meal_applicable(p_id uuid) returns boolean
language plpgsql stable security definer set search_path='' as $$
declare meal public.wine_enrichment_projections%rowtype; i private.pairing_meal_inputs%rowtype;
begin
 select * into meal from public.wine_enrichment_projections where id=p_id;
 if not found then return false; end if;
 select * into i from private.pairing_meal_inputs where projection_id=p_id;
 if not found or not private.enrichment_profile_usable(i.dish_profile_id) or not exists(
   select 1 from public.enrichment_dish_profiles d where d.profile_id=i.dish_profile_id
    and d.dish_key=meal.recommendation->>'dish_key' and d.knowledge_version_id=meal.knowledge_version_id)
   or i.evidence_generation is distinct from private.pairing_evidence_generation(meal.household_id,auth.uid()) then return false; end if;
 if i.maturity_version is distinct from (private.household_maturity_batch(meal.household_id,array[meal.wine_id])->0->>'decision_version') then return false; end if;
 if i.profile_projection_id is null then
  return not exists(select 1 from public.wine_enrichment_projections p where p.household_id=meal.household_id
   and p.wine_id=meal.wine_id and p.projection_type='pairing' and p.context_key='wine-profile' and p.status='current'
   and private.pairing_profile_applicable(p.id));
 end if;
 return exists(select 1 from public.wine_enrichment_projections p
  where p.id=i.profile_projection_id and p.household_id=meal.household_id and p.wine_id=meal.wine_id
   and private.pairing_profile_applicable(p.id));
end $$;
revoke all on function private.pairing_meal_applicable(uuid) from public,anon,authenticated,powersync_role,service_role;
do $patch$
declare original text; body text;
begin
 original:=pg_get_functiondef('public.get_dinner_pairing_suggestions(uuid,text,jsonb,text[],text,uuid[],integer)'::regprocedure);
 body:=replace(original,'  v_context_key text;','  v_context_key text; v_source_generation text;');
 body:=replace(body, '  perform private.require_household_member(p_household_id);',
  '  perform private.require_household_member(p_household_id);'||chr(10)||
  '  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_household_id::text,0));'||chr(10)||
  '  perform private.require_household_member(p_household_id);');
 body:=replace(body, '  perform pg_advisory_xact_lock(hashtextextended(p_household_id::text || v_context_key,0));',
  '  perform pg_advisory_xact_lock(hashtextextended(p_household_id::text || v_context_key,0));'||chr(10)||
  '  perform private.require_household_member(p_household_id);'||chr(10)||
  '  v_source_generation := private.pairing_evidence_generation(p_household_id,v_user_id);');
 body:=replace(body,'v_context_hash,v_candidate.verdict,v_candidate.maturity_state,',
   'v_context_hash,v_source_generation,v_candidate.profile_id,v_candidate.verdict,v_candidate.maturity_state,');
 body:=replace(body, $old$and p.recommendation->>'wine_input_fingerprint' = v_candidate.input_identity
      and p.status = 'current';$old$,
  $new$and p.recommendation->>'wine_input_fingerprint' = v_candidate.input_identity
      and p.status = 'current' and public.is_current_model_projection(p.id);$new$);
 body:=replace(body, $old$      ) returning id into v_projection_id;
      insert into public.wine_enrichment_projection_profiles($old$,
  $new$      ) returning id into v_projection_id;
      insert into private.pairing_meal_inputs values(v_projection_id,v_candidate.profile_id,v_dish_profile_id,v_source_generation,v_candidate.score->>'maturity_version');
      insert into public.wine_enrichment_projection_profiles($new$);
 if body=original or strpos(body,'v_source_generation,v_candidate.profile_id')=0 or strpos(body,'private.pairing_meal_inputs')=0 or strpos(body,'public.is_current_model_projection(p.id)')=0 then
   raise exception 'Unexpected dinner lineage hook'; end if;
 execute body;
 original:=pg_get_functiondef('public.get_pairing_suggestions_v1(uuid,text,jsonb,text[],text,integer)'::regprocedure);
 body:=replace(original,'    v_context_key text;','    v_context_key text; v_source_generation text;');
 body:=replace(body,'    if p_limit not between 1 and 10 then',
  '    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_household_id::text,0));'||chr(10)||
  '    perform private.require_household_member(p_household_id);'||chr(10)||
  '    if p_limit not between 1 and 10 then');
 body:=replace(body,'    v_context_hash :=', '    v_source_generation := private.pairing_evidence_generation(p_household_id,v_user_id);'||chr(10)||'    v_context_hash :=');
 body:=replace(body, $old$and projection.recommendation->>'wine_input_fingerprint' = v_candidate.input_identity
          and projection.status = 'current';$old$,
  $new$and projection.recommendation->>'wine_input_fingerprint' = v_candidate.input_identity
          and projection.status = 'current' and public.is_current_model_projection(projection.id);$new$);
 body:=replace(body, $old$                        v_candidate.profile_fingerprint,
                        v_context_hash,$old$,
  $new$                        v_candidate.profile_fingerprint,
                        coalesce(v_candidate.profile_projection_id::text,'library-only'),
                        v_source_generation,
                        v_context_hash,$new$);
 body:=replace(body, $old$            returning id into v_projection_id;

            insert into public.wine_enrichment_projection_profiles ($old$,
  $new$            returning id into v_projection_id;
            insert into private.pairing_meal_inputs values(v_projection_id,v_candidate.profile_projection_id,v_dish_profile_id,v_source_generation,v_candidate.maturity_decision_version);

            insert into public.wine_enrichment_projection_profiles ($new$);
 if body=original or strpos(body,'v_candidate.profile_projection_id::text')=0 or strpos(body,'private.pairing_meal_inputs')=0 or strpos(body,'public.is_current_model_projection(projection.id)')=0 then
   raise exception 'Unexpected legacy pairing lineage hook'; end if;
 execute body;
 original:=pg_get_functiondef('public.is_current_model_projection(uuid)'::regprocedure);
 body:=replace(original, $old$and p.recommendation->>'wine_input_fingerprint'=private.recommendation_wine_identity(w)$old$,
  $new$and p.recommendation->>'wine_input_fingerprint'=private.recommendation_wine_identity(w)
     and private.pairing_meal_applicable(p.id)$new$);
 if body=original then raise exception 'Unexpected current pairing policy'; end if;
 execute body;
end;
$patch$;
commit;
