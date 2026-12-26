-- Personal feedback and derived recommendations belong to their author.
-- Untagged historical dish projections retain their records but have no
-- provable audience and are withheld until a new per-member result exists.
begin;

drop policy dinner_member_projection on public.wine_enrichment_projections;
create policy dinner_member_projection on public.wine_enrichment_projections
  as restrictive for select to authenticated
  using ((not (recommendation ? 'dinner_member_id') or recommendation->>'dinner_member_id' = (select auth.uid())::text)
    and (projection_type <> 'pairing' or context_key = 'wine-profile'
      or recommendation->>'dinner_member_id' = (select auth.uid())::text));

create policy personal_projection_feedback on public.wine_enrichment_projection_feedback
  as restrictive for select to authenticated
  using (reviewed_by = (select auth.uid()));

-- The older scoring RPC has always keyed its context to the caller, but it
-- did not label the persisted output with that caller. Label only new results;
-- never infer ownership of an existing untagged result.
do $patch$
declare
  original text := pg_get_functiondef('public.get_pairing_suggestions_v1(uuid,text,jsonb,text[],text,integer)'::regprocedure);
  body text := original;
begin
  body := replace(body, $old$'kind', 'dish-match',$old$, $new$'kind', 'dish-match', 'dinner_member_id', v_user_id,$new$);
  body := replace(body, $old$and projection.input_fingerprint = v_projection_fingerprint
          and projection.status = 'current';$old$, $new$and projection.input_fingerprint = v_projection_fingerprint
          and projection.recommendation->>'dinner_member_id' = v_user_id::text
          and projection.status = 'current';$new$);
  body := replace(body, $old$and old_projection.context_key <> 'wine-profile'
              and old_projection.recommendation ->> 'dish_key'$old$, $new$and old_projection.context_key <> 'wine-profile'
              and old_projection.recommendation->>'dinner_member_id' = v_user_id::text
              and old_projection.recommendation ->> 'dish_key'$new$);
  if body = original or strpos(body, $check$'dinner_member_id', v_user_id$check$) = 0
    or strpos(body, $check$and projection.recommendation->>'dinner_member_id' = v_user_id::text$check$) = 0
    or strpos(body, $check$old_projection.recommendation->>'dinner_member_id' = v_user_id::text$check$) = 0 then
    raise exception 'Unexpected legacy pairing definition';
  end if;
  execute body;
end;
$patch$;

-- A security-definer reader must not use a historical verdict with ambiguous
-- projection ownership, even if the feedback author is known.
do $patch$
declare
  original text := pg_get_functiondef('public.get_dinner_pairing_suggestions(uuid,text,jsonb,text[],text,uuid[],integer)'::regprocedure);
  body text;
begin
  body := replace(original, $old$and previous.projection_type = 'pairing' and previous.context_key <> 'wine-profile'
          and previous.recommendation->>'dish_key'$old$, $new$and previous.projection_type = 'pairing' and previous.context_key <> 'wine-profile'
          and previous.recommendation->>'dinner_member_id' = v_user_id::text
          and previous.recommendation->>'dish_key'$new$);
  body := replace(body, $old$and p.context_key = v_context_key and p.input_fingerprint = v_projection_fingerprint
      and p.status = 'current';$old$, $new$and p.context_key = v_context_key and p.input_fingerprint = v_projection_fingerprint
      and p.recommendation->>'dinner_member_id' = v_user_id::text
      and p.status = 'current';$new$);
  if body = original or strpos(body, $check$and previous.recommendation->>'dinner_member_id' = v_user_id::text$check$) = 0
    or strpos(body, $check$and p.recommendation->>'dinner_member_id' = v_user_id::text$check$) = 0 then
    raise exception 'Unexpected dinner pairing definition';
  end if;
  execute body;
end;
$patch$;

-- SECURITY DEFINER review endpoints must enforce the same audience as RLS.
do $patch$
declare
  original text;
  body text;
begin
  original := pg_get_functiondef('public.review_wine_pairing_projection(uuid,text,text)'::regprocedure);
  body := replace(original, $old$and (not (projection.recommendation ? 'dinner_member_id')
           or projection.recommendation->>'dinner_member_id' = v_user_id::text)$old$,
    $new$and projection.recommendation->>'dinner_member_id' = v_user_id::text$new$);
  if body = original then raise exception 'Unexpected pairing review definition'; end if;
  execute body;

  original := pg_get_functiondef('public.request_enrichment_profile_review(uuid,uuid,uuid,text,text,text)'::regprocedure);
  body := replace(original, $old$and (not (projection.recommendation ? 'dinner_member_id')
              or projection.recommendation->>'dinner_member_id' = v_user_id::text)$old$,
    $new$and (not (projection.recommendation ? 'dinner_member_id')
              or projection.recommendation->>'dinner_member_id' = v_user_id::text)
         and (projection.projection_type <> 'pairing' or projection.context_key = 'wine-profile'
              or projection.recommendation->>'dinner_member_id' = v_user_id::text)$new$);
  if body = original then raise exception 'Unexpected profile review definition'; end if;
  execute body;
end;
$patch$;
commit;
