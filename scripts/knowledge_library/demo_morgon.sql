-- LOCAL DEMONSTRATION ONLY. Run as the local test administrator, after the
-- real Morgon profile has been imported. All simulated reviews are rolled
-- back; they do not represent verified rights or permission to publish.
begin;
set local request.jwt.claim.sub='fa999999-0000-4000-8000-000000000001';
insert into public.drinking_window_reference_versions(id,version_number)
 values('fa999999-0000-4000-8000-000000000090',999999);
select set_config('knowledge.demo.exchange',(select id::text from private.drinking_window_profile_exchanges
 where profile_name='Morgon' and profile_kind='appellation' order by submitted_at desc limit 1),true);
select length(set_config('knowledge.demo.preview',public.preview_selectable_drinking_window_place_profile(
 current_setting('knowledge.demo.exchange')::uuid,'fa999999-0000-4000-8000-000000000090')::text,true)) as preview_bytes;
select public.stage_selected_drinking_window_place_profile(current_setting('knowledge.demo.exchange')::uuid,
 'fa999999-0000-4000-8000-000000000090',current_setting('knowledge.demo.preview')::jsonb->>'preview_sha256',
 'Local demonstration only: simulated review; no source rights have been assessed.',true,
 array['morgon-generique:2022']);
select public.drinking_window_preview_draft_match('fa999999-0000-4000-8000-000000000090',
 null::uuid,null::uuid,null::uuid,
 (select id from public.enrichment_places where canonical_name='Morgon' and place_type='appellation' limit 1),
 (select id from public.enrichment_places where canonical_name='Beaujolais' and place_type='region' limit 1),
 'red',2022,null::uuid,750) as simulated_recommendation;
do $$
declare v_result record;
begin
  select * into v_result from public.drinking_window_preview_draft_match(
    'fa999999-0000-4000-8000-000000000090',null::uuid,null::uuid,null::uuid,
    (select id from public.enrichment_places where canonical_name='Morgon' and place_type='appellation' limit 1),
    (select id from public.enrichment_places where canonical_name='Beaujolais' and place_type='region' limit 1),
    'red',2022,null::uuid,750);
  if v_result.status<>'draft_match' or v_result.matched_scope<>'appellation'
     or v_result.first_trial_year<>2024 or v_result.best_start_year<>2026 or v_result.best_end_year<>2035 then
    raise exception 'Unexpected local recommendation: %',v_result;
  end if;
end;
$$;
rollback;
