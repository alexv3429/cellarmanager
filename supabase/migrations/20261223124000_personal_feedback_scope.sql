-- A member's verdict applies to the bottle identity that was actually scored.
-- Historical records without that binding remain stored but are not reused.
begin;
do $patch$
declare original text; body text;
begin
 original:=pg_get_functiondef('public.get_dinner_pairing_suggestions(uuid,text,jsonb,text[],text,uuid[],integer)'::regprocedure);
 body:=replace(original, $old$w.format_ml,w.wine_reference_id,w.wine_reference_type,s.quantity,s.locations,$old$,
  $new$w.format_ml,w.wine_reference_id,w.wine_reference_type,private.recommendation_wine_identity(w) input_identity,s.quantity,s.locations,$new$);
 body:=replace(body, $old$and previous.recommendation->>'dinner_member_id' = v_user_id::text$old$,
  $new$and previous.recommendation->>'dinner_member_id' = v_user_id::text
          and previous.recommendation->>'wine_input_fingerprint' = e.input_identity$new$);
 body:=replace(body, $old$and p.recommendation->>'dinner_member_id' = v_user_id::text$old$,
  $new$and p.recommendation->>'dinner_member_id' = v_user_id::text
      and p.recommendation->>'wine_input_fingerprint' = v_candidate.input_identity$new$);
 body:=replace(body, $old$'scorer_version',v_scorer,'dinner_member_id',v_user_id,$old$,
  $new$'scorer_version',v_scorer,'dinner_member_id',v_user_id,'wine_input_fingerprint',v_candidate.input_identity,$new$);
 if body=original or strpos(body,'e.input_identity')=0 or strpos(body,'''wine_input_fingerprint'',v_candidate.input_identity')=0 then
  raise exception 'Unexpected scoped dinner definition'; end if;
 execute body;
 original:=pg_get_functiondef('public.get_pairing_suggestions_v1(uuid,text,jsonb,text[],text,integer)'::regprocedure);
 body:=replace(original, $old$wine.id as wine_id,$old$, $new$wine.id as wine_id, private.recommendation_wine_identity(wine) as input_identity,$new$);
 body:=replace(body, $old$and old_projection.recommendation->>'dinner_member_id' = v_user_id::text$old$,
  $new$and old_projection.recommendation->>'dinner_member_id' = v_user_id::text
              and old_projection.recommendation->>'wine_input_fingerprint' = private.recommendation_wine_identity(wine)
              and old_projection.recommendation->'dish_attributes' = v_attributes$new$);
 body:=replace(body, $old$and projection.recommendation->>'dinner_member_id' = v_user_id::text$old$,
  $new$and projection.recommendation->>'dinner_member_id' = v_user_id::text
          and projection.recommendation->>'wine_input_fingerprint' = v_candidate.input_identity$new$);
 body:=replace(body, $old$'kind', 'dish-match', 'dinner_member_id', v_user_id,$old$,
  $new$'kind', 'dish-match', 'dinner_member_id', v_user_id, 'wine_input_fingerprint', v_candidate.input_identity,$new$);
 body:=replace(body, $old$order by feedback.updated_at desc
            limit 1$old$, $new$order by feedback.updated_at desc,feedback.projection_id
            limit 1$new$);
 body:=replace(body, $old$'feedback_verdict', v_feedback$old$,
  $new$'feedback_verdict', coalesce(v_feedback,v_candidate.previous_verdict)$new$);
 if body=original or strpos(body,'coalesce(v_feedback,v_candidate.previous_verdict)')=0 or strpos(body,'v_candidate.input_identity')=0
   or strpos(body,'old_projection.recommendation->>''wine_input_fingerprint''')=0 then
  raise exception 'Unexpected scoped legacy pairing definition'; end if;
 execute body;
end;
$patch$;

create or replace function public.is_current_model_projection(p_id uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select coalesce((select private.is_household_member(p.household_id)
   and p.status='current' and (p.valid_until is null or p.valid_until>statement_timestamp())
   and exists(select 1 from public.enrichment_knowledge_versions k where k.id=p.knowledge_version_id and k.status='active')
   and (not (p.recommendation ? 'dinner_member_id') or p.recommendation->>'dinner_member_id'=(select auth.uid())::text) and case
   when p.projection_type in ('maturity','storage') then private.maturity_projection_applicable(p.id,w)
   when p.projection_type='pairing' and p.context_key='wine-profile' then private.pairing_profile_applicable(p.id)
   when p.projection_type='pairing' then p.recommendation->>'dinner_member_id'=(select auth.uid())::text
     and p.recommendation->>'wine_input_fingerprint'=private.recommendation_wine_identity(w)
   else true end
 from public.wine_enrichment_projections p
 join public.wines w on w.id=p.wine_id and w.household_id=p.household_id where p.id=p_id),false)
$$;

-- Feedback is a historical record: the author retains access even after a
-- result is superseded. Ambiguous untagged dish results remain restricted.
create function public.may_read_personal_feedback(p_projection_id uuid,p_author uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select coalesce((select p_author=(select auth.uid()) and private.is_household_member(p.household_id)
   and (p.projection_type <> 'pairing' or p.context_key='wine-profile'
     or p.recommendation->>'dinner_member_id'=(select auth.uid())::text)
 from public.wine_enrichment_projections p where p.id=p_projection_id),false)
$$;
revoke all on function public.may_read_personal_feedback(uuid,uuid) from public,anon,powersync_role,service_role;
grant execute on function public.may_read_personal_feedback(uuid,uuid) to authenticated;
drop policy dinner_member_feedback on public.wine_enrichment_projection_feedback;
create policy dinner_member_feedback on public.wine_enrichment_projection_feedback
  as restrictive for select to authenticated
  using (public.may_read_personal_feedback(projection_id,reviewed_by));

do $patch$
declare signature text; original text; body text;
begin
 foreach signature in array array['public.review_wine_pairing_projection(uuid,text,text)',
  'public.review_wine_maturity_projection(uuid,text,text)',
  'public.get_wine_profile_review_targets(uuid)',
  'public.request_enrichment_profile_review(uuid,uuid,uuid,text,text,text)'] loop
  original:=pg_get_functiondef(signature::regprocedure);
  body:=replace(original, $old$and projection.status = 'current'$old$,
   $new$and projection.status = 'current' and public.is_current_model_projection(projection.id)$new$);
  if body=original then raise exception 'Unexpected review validity guard: %',signature; end if;
  execute body;
 end loop;
 original:=pg_get_functiondef('public.get_pairing_suggestions_before_editorial_sharing(uuid,text,jsonb,text[],text,integer)'::regprocedure);
 body:=replace(original, $old$and projection.recommendation ->> 'scorer_version' is null;$old$,
   $new$and projection.recommendation ->> 'scorer_version' is null
      and projection.recommendation->>'dinner_member_id' = auth.uid()::text
      and projection.id in (select (item->>'projection_id')::uuid
        from jsonb_array_elements(coalesce(v_result->'suggestions','[]'::jsonb)) item);$new$);
 if body=original then raise exception 'Unexpected legacy pairing wrapper'; end if;
 execute body;
end;
$patch$;
commit;
