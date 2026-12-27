-- A published model is not a permanent source permission. Pointer-only
-- support is usable when its current policy permits display and reuse; no raw
-- source content is added or copied by this check.
begin;
create function private.enrichment_profile_usable(p_profile uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.enrichment_profiles p
  join public.enrichment_knowledge_versions k on k.id=p.knowledge_version_id and k.status='active'
  join public.enrichment_profile_evidence l on l.profile_id=p.id and l.evidence_role='supports'
  join public.enrichment_evidence e on e.id=l.evidence_id and e.review_status='reviewed'
  join public.enrichment_source_policies r on r.id=e.source_policy_id and r.source_id=e.source_id
  where p.id=p_profile and p.review_status='reviewed' and r.status='reviewed'
   and r.effective_from<=current_date and (r.effective_to is null or r.effective_to>=current_date)
   and r.display_right='allowed' and r.retention_right='allowed' and r.cross_household_reuse_right='allowed'
   and (e.content_mode='pointer-only' or r.normalized_storage_right='allowed'))
$$;
revoke all on function private.enrichment_profile_usable(uuid) from public,anon,authenticated,powersync_role,service_role;
create function private.enrichment_profile_offline_usable(p_profile uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.enrichment_profiles p
  join public.enrichment_knowledge_versions k on k.id=p.knowledge_version_id and k.status='active'
  join public.enrichment_profile_evidence l on l.profile_id=p.id and l.evidence_role='supports'
  join public.enrichment_evidence e on e.id=l.evidence_id and e.review_status='reviewed'
  join public.enrichment_source_policies r on r.id=e.source_policy_id and r.source_id=e.source_id
  where p.id=p_profile and p.review_status='reviewed' and r.status='reviewed'
   and r.effective_from<=current_date and (r.effective_to is null or r.effective_to>=current_date)
   and r.display_right='allowed' and r.retention_right='allowed' and r.cross_household_reuse_right='allowed'
   and r.offline_sync_right='allowed' and (e.content_mode='pointer-only' or r.normalized_storage_right='allowed'))
$$;
revoke all on function private.enrichment_profile_offline_usable(uuid) from public,anon,authenticated,powersync_role,service_role;
create function private.projection_profiles_offline_usable(p_projection uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.wine_enrichment_projection_profiles l where l.projection_id=p_projection)
 and not exists(select 1 from public.wine_enrichment_projection_profiles l where l.projection_id=p_projection
   and not private.enrichment_profile_offline_usable(l.profile_id))
$$;
revoke all on function private.projection_profiles_offline_usable(uuid) from public,anon,authenticated,powersync_role,service_role;
create function private.projection_profiles_usable(p_projection uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.wine_enrichment_projection_profiles l where l.projection_id=p_projection)
 and not exists(select 1 from public.wine_enrichment_projection_profiles l where l.projection_id=p_projection
   and not private.enrichment_profile_usable(l.profile_id))
$$;
revoke all on function private.projection_profiles_usable(uuid) from public,anon,authenticated,powersync_role,service_role;
-- Both selection and scoring use the same live policy, including older reads.
do $patch$
declare signature text; original text; body text;
begin
 foreach signature in array array['public.get_pairing_dish_profiles(uuid)',
  'public.get_dinner_pairing_suggestions(uuid,text,jsonb,text[],text,uuid[],integer)',
  'public.get_pairing_suggestions_v1(uuid,text,jsonb,text[],text,integer)',
  'public.set_pairing_preference(uuid,text,text[],text)'] loop
  original:=pg_get_functiondef(signature::regprocedure);
  if signature='public.get_pairing_dish_profiles(uuid)' then
   body:=replace(original, $old$where dish.knowledge_version_id = v_version_id;$old$,
    $new$where dish.knowledge_version_id = v_version_id and private.enrichment_profile_usable(dish.profile_id);$new$);
   body:=replace(body, $old$'key', dish.dish_key,$old$,
    $new$'offline_allowed',private.enrichment_profile_offline_usable(dish.profile_id), 'key', dish.dish_key,$new$);
  elsif signature like 'public.get_dinner%' then
   body:=replace(original, $old$where d.dish_key = v_dish_key;$old$,
    $new$where d.dish_key = v_dish_key and private.enrichment_profile_usable(d.profile_id);$new$);
  elsif signature like 'public.set_pairing_preference%' then
   body:=replace(original, $old$where dish.dish_key = v_dish_key$old$,
    $new$where dish.dish_key = v_dish_key and private.enrichment_profile_usable(dish.profile_id)$new$);
  else
   body:=replace(original, $old$where dish.knowledge_version_id = v_version_id
      and dish.dish_key = v_dish_key;$old$,
    $new$where dish.knowledge_version_id = v_version_id
      and dish.dish_key = v_dish_key and private.enrichment_profile_usable(dish.profile_id);$new$);
  end if;
  if body=original then raise exception 'Unexpected dish source boundary: %',signature; end if;
  execute body;
 end loop;
end;
$patch$;
commit;
