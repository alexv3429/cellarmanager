-- Placement advice must not promise a move that the inventory constraints
-- would reject. The check is advisory and never moves or reserves bottles.
begin;
create function private.storage_destination_can_fit(p_wine uuid,p_purpose text,p_quantity integer)
returns boolean language sql stable security definer set search_path='' as $$
 select p_quantity>0 and coalesce(bool_or(l.hard_capacity is null),false)
   or (p_quantity>0 and coalesce(sum(greatest(0,l.hard_capacity-coalesce(used.quantity,0))),0)>=p_quantity)
 from public.wines w
 join public.locations l on l.household_id=w.household_id and l.is_active and l.storage_purpose in (p_purpose,'mixed')
 join public.cellars c on c.id=l.cellar_id and c.household_id=w.household_id and c.is_active
 left join lateral (select coalesce(sum(h.quantity),0) quantity from public.holdings h where h.location_id=l.id) used on true
 where w.id=p_wine and (l.allowed_formats_ml is null or w.format_ml=any(l.allowed_formats_ml))
$$;
revoke all on function private.storage_destination_can_fit(uuid,text,integer)
 from public,anon,authenticated,powersync_role,service_role;

do $patch$
declare original text; revised text;
begin
 original:=pg_get_functiondef('private.library_place_for_decision(uuid,jsonb)'::regprocedure);
 revised:=replace(original,'l.storage_purpose=v_target','l.storage_purpose in (v_target,''mixed'')');
 revised:=replace(revised,'into v_possible;',
  'into v_possible; v_possible:=v_possible and private.storage_destination_can_fit(p_wine,v_target,v_quantity);');
 revised:=replace(revised,$old$when not v_possible then format('Classify or create an active %s location before moving %s bottle%s.',
      v_target,v_quantity,case when v_quantity=1 then '' else 's' end)$old$,
  $new$when not v_possible then 'Check available locations, space and bottle format before moving.'$new$);
 if revised=original or strpos(revised,'l.storage_purpose in (v_target,''mixed'')')=0
   or strpos(revised,'private.storage_destination_can_fit(p_wine,v_target,v_quantity)')=0
   or strpos(revised,'Check available locations, space and bottle format before moving.')=0 then
  raise exception 'Unexpected editorial placement function'; end if;
 execute revised;

 original:=pg_get_functiondef('private.hierarchical_storage_recommendation(uuid,text)'::regprocedure);
 revised:=replace(original,'location.storage_purpose = v_to_purpose','location.storage_purpose in (v_to_purpose,''mixed'')');
 revised:=replace(revised,'location.storage_purpose = ''aging''','location.storage_purpose in (''aging'',''mixed'')');
 revised:=replace(revised,'location.storage_purpose = ''service''','location.storage_purpose in (''service'',''mixed'')');
 revised:=replace(revised,') into v_possible;',
  ') into v_possible; v_possible:=v_possible and private.storage_destination_can_fit(p_wine_id,v_to_purpose,v_quantity);');
 revised:=replace(revised,$old$when not v_possible then format('Classify or create an active %s location before moving %s bottle%s.', v_to_purpose, v_quantity, case when v_quantity = 1 then '' else 's' end)$old$,
  $new$when not v_possible then 'Check available locations, space and bottle format before moving.'$new$);
 if revised=original or strpos(revised,'location.storage_purpose in (v_to_purpose,''mixed'')')=0
   or strpos(revised,'location.storage_purpose in (''aging'',''mixed'')')=0
   or strpos(revised,'location.storage_purpose in (''service'',''mixed'')')=0
   or strpos(revised,'private.storage_destination_can_fit(p_wine_id,v_to_purpose,v_quantity)')=0
   or strpos(revised,'Check available locations, space and bottle format before moving.')=0 then
  raise exception 'Unexpected hierarchical placement function'; end if;
 execute revised;

 original:=pg_get_functiondef('private.calculate_flat_maturity_projection(uuid)'::regprocedure);
 revised:=replace(original,'location.storage_purpose = v_move_to_purpose','location.storage_purpose in (v_move_to_purpose,''mixed'')');
 revised:=replace(revised,'location.storage_purpose = ''aging''','location.storage_purpose in (''aging'',''mixed'')');
 revised:=replace(revised,'location.storage_purpose = ''service''','location.storage_purpose in (''service'',''mixed'')');
 revised:=replace(revised,'v_move_possible := v_has_target_location;',
  'v_move_possible := v_has_target_location and private.storage_destination_can_fit(v_wine.id,v_move_to_purpose,v_move_quantity);');
 revised:=replace(revised,$old$when v_move_to_purpose = 'service' then format($old$,
  $new$when not v_move_possible then 'Check available locations, space and bottle format before moving.'
            when v_move_to_purpose = 'service' then format($new$);
 if revised=original or strpos(revised,'location.storage_purpose in (v_move_to_purpose,''mixed'')')=0
   or strpos(revised,'location.storage_purpose in (''aging'',''mixed'')')=0
   or strpos(revised,'location.storage_purpose in (''service'',''mixed'')')=0
   or strpos(revised,'private.storage_destination_can_fit(v_wine.id,v_move_to_purpose,v_move_quantity)')=0
   or strpos(revised,'Check available locations, space and bottle format before moving.')=0 then
  raise exception 'Unexpected flat placement function'; end if;
 execute revised;
end
$patch$;
-- Stored placement decisions must expire when any possible destination's
-- effective compatible capacity or physical occupancy changes. Extra
-- locations that cannot change feasibility do not invalidate existing advice.
do $fingerprint$
declare original text; copied text;
begin
 original:=pg_get_functiondef('private.maturity_enrichment_input_fingerprint(public.wines)'::regprocedure);
 copied:=replace(original,'FUNCTION private.maturity_enrichment_input_fingerprint(',
  'FUNCTION private.maturity_preplacement_input_fingerprint(');
 if copied=original then raise exception 'Unexpected maturity fingerprint'; end if;
 execute copied;
end
$fingerprint$;
revoke all on function private.maturity_preplacement_input_fingerprint(public.wines)
 from public,anon,authenticated,powersync_role,service_role;
create or replace function private.maturity_enrichment_input_fingerprint(p_wine public.wines)
returns text language sql stable security definer set search_path='' as $$
 select encode(extensions.digest(convert_to(jsonb_build_array(
  private.maturity_preplacement_input_fingerprint(p_wine),
  (select jsonb_agg(jsonb_build_array(kind.purpose,
    (select case when bool_or(l.hard_capacity is null) then to_jsonb('unlimited'::text)
       else to_jsonb(coalesce(sum(greatest(0,l.hard_capacity-coalesce(occupied.quantity,0))),0)) end
     from public.locations l join public.cellars c on c.id=l.cellar_id and c.household_id=l.household_id
     left join lateral (select coalesce(sum(h.quantity),0) quantity from public.holdings h where h.location_id=l.id) occupied on true
     where l.household_id=p_wine.household_id and l.is_active and c.is_active and l.storage_purpose in (kind.purpose,'mixed')
       and (l.allowed_formats_ml is null or p_wine.format_ml=any(l.allowed_formats_ml)))) order by kind.purpose)
   from (values ('aging'::text),('service'::text)) kind(purpose)))::text,'UTF8'),'sha256'),'hex')
$$;
insert into public.enrichment_demands(household_id,wine_id,capability,input_fingerprint)
select distinct w.household_id,w.id,'maturity',private.maturity_enrichment_input_fingerprint(w)
from public.wines w join public.wine_enrichment_projections p on p.household_id=w.household_id and p.wine_id=w.id
where p.projection_type='storage' and p.status='current' and w.merged_into_wine_id is null
on conflict (household_id,wine_id,capability) do update set
 input_fingerprint=excluded.input_fingerprint,demand_status='queued',attempt_count=0,next_attempt_at=null,last_attempted_at=null,
 last_completed_at=null,last_error_code=null,requested_at=now(),updated_at=now()
where public.enrichment_demands.demand_status in ('complete','partial','needs-review','not-found','failed')
 and not exists(select 1 from public.enrichment_jobs j where j.demand_id=public.enrichment_demands.id
  and j.job_status in ('queued','leased','retrying'));
commit;
