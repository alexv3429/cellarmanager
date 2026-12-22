-- A maturity projection includes a stock-sensitive worker fingerprint. Record
-- its independently checked wine inputs when produced so later stock changes
-- do not invalidate otherwise applicable opening advice.
begin;
create table private.maturity_projection_inputs (
  projection_id uuid primary key references public.wine_enrichment_projections(id) on delete cascade,
  identity_fingerprint text not null
);
revoke all on private.maturity_projection_inputs from public,anon,authenticated,powersync_role,service_role;

-- The ordinary maturity enqueuer compares this fingerprint on every cycle.
-- Include the resolved alias so additions and remappings also wake terminal
-- demands without requiring the member to edit a wine or resubmit evidence.
do $patch$
declare original text; body text;
begin
 original:=pg_get_functiondef('private.maturity_enrichment_input_fingerprint(public.wines)'::regprocedure);
 body:=replace(original,'FUNCTION private.maturity_enrichment_input_fingerprint(',
   'FUNCTION private.maturity_enrichment_base_fingerprint(');
 body:=replace(body,'from public.holdings holding','from private.available_bottles holding');
 if body=original or strpos(body,'from private.available_bottles holding')=0 then
   raise exception 'Unexpected maturity fingerprint'; end if;
 execute body;
end;
$patch$;
revoke all on function private.maturity_enrichment_base_fingerprint(public.wines) from public,anon,authenticated,powersync_role,service_role;
create or replace function private.maturity_enrichment_input_fingerprint(p_wine public.wines) returns text
language sql stable security definer set search_path='' as $$
 select encode(extensions.digest(convert_to(jsonb_build_array(
  private.maturity_enrichment_base_fingerprint(p_wine),
  (select jsonb_build_array(a.place_id,place.place_type) from public.enrichment_place_aliases a
   join public.enrichment_places place on place.id=a.place_id
   where a.normalized_value=private.normalize_wine_reference_text(p_wine.appellation)))::text,'UTF8'),'sha256'),'hex')
$$;

-- An explicitly selected edition is identity, even when the physical label
-- omits its year or colour and the product link itself does not change.
create function private.recommendation_wine_identity(w public.wines) returns text
language sql stable set search_path='' as $$
 select encode(extensions.digest(convert_to(jsonb_build_array(
  private.wine_enrichment_input_fingerprint(w),private.library_wine_variant(w.id))::text,'UTF8'),'sha256'),'hex')
$$;
revoke all on function private.recommendation_wine_identity(public.wines) from public,anon,authenticated,powersync_role,service_role;

create function private.maturity_identity_fingerprint(w public.wines) returns text
language sql stable set search_path='' as $$
 select encode(extensions.digest(convert_to(jsonb_build_array(
   private.recommendation_wine_identity(w),
   (select p.producer_id from public.wine_reference_household_producer_preferences p
     where p.household_id=w.household_id and p.source_producer_normalized=private.normalize_wine_reference_text(w.producer)),
   (select jsonb_agg(jsonb_build_array(a.normalized_value,a.place_id,place.place_type) order by a.normalized_value)
     from public.enrichment_place_aliases a join public.enrichment_places place on place.id=a.place_id
     where a.normalized_value=private.normalize_wine_reference_text(w.appellation)),
   extract(year from current_date)::integer
 )::text,'UTF8'),'sha256'),'hex')
$$;
revoke all on function private.maturity_identity_fingerprint(public.wines) from public,anon,authenticated,powersync_role,service_role;

-- Historical rows did not record the place binding at calculation time.
-- Keep them intact, but do not infer a binding from today's aliases. Queue
-- terminal demands so the ordinary worker can produce proven replacements.
insert into public.enrichment_demands(household_id,wine_id,capability,input_fingerprint)
select distinct w.household_id,w.id,'maturity',private.maturity_enrichment_input_fingerprint(w)
from public.wines w join public.wine_enrichment_projections p on p.household_id=w.household_id and p.wine_id=w.id
where p.projection_type in ('maturity','storage') and p.status='current' and w.merged_into_wine_id is null
on conflict (household_id,wine_id,capability) do update set
 input_fingerprint=excluded.input_fingerprint,demand_status='queued',attempt_count=0,next_attempt_at=null,last_attempted_at=null,
 last_completed_at=null,last_error_code=null,requested_at=now(),updated_at=now()
where public.enrichment_demands.demand_status in ('complete','partial','needs-review','not-found','failed')
 and not exists(select 1 from public.enrichment_jobs j where j.demand_id=public.enrichment_demands.id
  and j.job_status in ('queued','leased','retrying'));

-- An old profile fingerprint did not encode an explicitly selected edition.
-- It is only safe to recover when there is no such edition selection.
insert into private.maturity_projection_inputs(projection_id,identity_fingerprint)
select p.id,private.recommendation_wine_identity(w)
from public.wine_enrichment_projections p join public.wines w on w.id=p.wine_id and w.household_id=p.household_id
where p.projection_type='pairing' and p.context_key='wine-profile' and p.status='current'
  and private.library_wine_variant(w.id) is null
  and p.input_fingerprint=private.wine_enrichment_input_fingerprint(w);

-- Check before the projection's foreign-key trigger can wait on a wine row.
-- Propagate lock contention out of the worker transaction so its demand
-- locks are released; the queued job is retried by the next worker cycle.
create function private.lock_maturity_projection_input() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if new.projection_type in ('maturity','storage') or
     (new.projection_type='pairing' and new.context_key='wine-profile') then
    perform 1 from public.wines where id=new.wine_id and household_id=new.household_id for share nowait;
  end if;
  return new;
end $$;
revoke all on function private.lock_maturity_projection_input() from public,anon,authenticated,powersync_role,service_role;
create trigger maturity_projection_input_lock before insert or update of input_fingerprint,wine_id,household_id
on public.wine_enrichment_projections for each row execute function private.lock_maturity_projection_input();

-- Demand transitions can recheck their wine FK before a worker reaches its
-- loop, including expired leases. Fail fast rather than hold the demand while
-- waiting for an editor that already owns the wine row.
create function private.lock_enrichment_demand_wine() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  perform 1 from public.wines where id=new.wine_id and household_id=new.household_id for share nowait;
  return new;
end $$;
revoke all on function private.lock_enrichment_demand_wine() from public,anon,authenticated,powersync_role,service_role;
create trigger enrichment_demand_wine_lock before update on public.enrichment_demands
for each row execute function private.lock_enrichment_demand_wine();

-- Do not run the usual error handler while an editor waits for the worker's
-- demand lock: even its retry UPDATE can wait on the editor's wine FK lock.
-- Aborting this transaction returns the unclaimed job to its previous state.
do $patch$
declare signature text; original text; body text;
begin
 foreach signature in array array['public.process_maturity_enrichment_jobs(text,integer)','public.process_pairing_profile_jobs(text,integer)'] loop
  original:=pg_get_functiondef(signature::regprocedure);
  body:=replace(original, $old$exception
            when others then$old$, $new$exception
            when lock_not_available then raise;
            when others then$new$);
  body:=replace(body, $old$    loop
        v_processed := v_processed + 1;$old$, $new$    loop
        -- This is outside the per-job handler: any busy wine aborts the
        -- transaction, releasing demand locks before the editor can wait.
        perform 1 from public.wines where id=v_claim.wine_id
          and household_id=v_claim.household_id for share nowait;
        v_processed := v_processed + 1;$new$);
  if body=original or strpos(body,'household_id=v_claim.household_id for share nowait')=0
    or strpos(body,'when lock_not_available then raise;')=0 then
   raise exception 'Unexpected worker retry boundary: %',signature;
  end if;
  execute body;
 end loop;
end;
$patch$;

create function private.capture_maturity_projection_inputs() returns trigger
language plpgsql security definer set search_path='' as $$
declare w public.wines%rowtype;
begin
  if new.projection_type not in ('maturity','storage') and not (new.projection_type='pairing' and new.context_key='wine-profile') then return new; end if;
  -- Avoid a lock cycle with an edit that already holds the wine while
  -- waiting for the worker demand. A worker retries when the row is busy.
  select * into w from public.wines where id=new.wine_id and household_id=new.household_id for share nowait;
  delete from private.maturity_projection_inputs where projection_id=new.id;
  if w.id is not null and ((new.projection_type in ('maturity','storage') and new.input_fingerprint=private.maturity_enrichment_input_fingerprint(w))
    or (new.projection_type='pairing' and new.input_fingerprint=private.wine_enrichment_input_fingerprint(w))) then
    insert into private.maturity_projection_inputs values(new.id,case when new.projection_type='pairing' then private.recommendation_wine_identity(w) else private.maturity_identity_fingerprint(w) end);
  end if;
  return new;
end $$;
revoke all on function private.capture_maturity_projection_inputs() from public,anon,authenticated,powersync_role,service_role;
create trigger maturity_projection_inputs after insert or update of input_fingerprint,wine_id,household_id
on public.wine_enrichment_projections for each row execute function private.capture_maturity_projection_inputs();

create function private.maturity_projection_applicable(p_id uuid,w public.wines) returns boolean
language sql stable security definer set search_path='' as $$
 select exists(select 1 from private.maturity_projection_inputs i
   join public.wine_enrichment_projections p on p.id=i.projection_id
   join public.enrichment_knowledge_versions k on k.id=p.knowledge_version_id and k.status='active'
   where i.projection_id=p_id and p.wine_id=w.id and p.household_id=w.household_id
     and private.projection_profiles_usable(p.id)
     and i.identity_fingerprint=private.maturity_identity_fingerprint(w)
     and (p.projection_type <> 'storage' or p.input_fingerprint=private.maturity_enrichment_input_fingerprint(w))
     and (p.valid_until is null or p.valid_until>statement_timestamp()))
$$;
revoke all on function private.maturity_projection_applicable(uuid,public.wines) from public,anon,authenticated,powersync_role,service_role;

-- A model must not combine traits read under one alias with a fingerprint
-- captured after that alias was reassigned. Avoid waiting while holding a job.
do $patch$
declare original text; body text;
begin
 original:=pg_get_functiondef('private.resolve_hierarchical_maturity(uuid)'::regprocedure);
 body:=replace(original, $old$        order by alias.id limit 1;$old$,
   $new$        order by alias.id limit 1 for share of alias nowait;$new$);
 if body=original then raise exception 'Unexpected hierarchical alias lookup'; end if;
 execute body;
 original:=pg_get_functiondef('private.calculate_flat_maturity_projection(uuid)'::regprocedure);
 body:=replace(original, $old$        typed.profile_id
    limit 1;$old$,
   $new$        typed.profile_id
    limit 1 for share of alias nowait;$new$);
 if body=original then raise exception 'Unexpected flat maturity alias lookup'; end if;
 execute body;
end;
$patch$;

-- A fresh pairing job must never copy the structure or sources of a stale
-- maturity projection merely because that row still says "current".
do $patch$
declare original text:=pg_get_functiondef('private.calculate_pairing_wine_profile(uuid)'::regprocedure); body text;
begin
 body:=replace(original, $old$        where alias.normalized_value =
              private.normalize_wine_reference_text(v_wine.appellation)$old$,
  $new$        where private.enrichment_profile_usable(profile.id) and alias.normalized_value =
              private.normalize_wine_reference_text(v_wine.appellation)$new$);
 body:=replace(body, $old$      and projection.projection_type = 'maturity'
      and projection.context_key = ''
      and projection.status = 'current';$old$,
  $new$      and projection.projection_type = 'maturity'
      and projection.context_key = ''
      and projection.status = 'current'
      and private.maturity_projection_applicable(projection.id,v_wine);$new$);
 if body=original or strpos(body,'private.enrichment_profile_usable(profile.id)')=0 then raise exception 'Unexpected pairing worker maturity lookup'; end if;
 execute body;
end;
$patch$;

-- Both the batch decision and detail's older model payload use the same test.
do $patch$
declare signature text; original text; body text;
begin
 foreach signature in array array['private.household_maturity_legacy_batch(uuid,uuid[])','public.get_wine_maturity_before_references(uuid)'] loop
  original:=pg_get_functiondef(signature::regprocedure);
  body:=replace(original, $old$and maturity.status = 'current'$old$,
    $new$and maturity.status = 'current' and private.maturity_projection_applicable(maturity.id,wine)$new$);
  body:=replace(body, $old$and storage.status = 'current'$old$,
    $new$and storage.status = 'current' and private.maturity_projection_applicable(storage.id,wine)$new$);
  if body=original or strpos(body,'private.maturity_projection_applicable(maturity.id,wine)')=0
    or strpos(body,'private.maturity_projection_applicable(storage.id,wine)')=0 then
   raise exception 'Unexpected maturity reader: %',signature;
  end if;
  execute body;
 end loop;
end;
$patch$;

-- Resolve the projection first. Joining the computed identity against all wines
-- invites a hash plan that recomputes every wine for every ranked candidate.
create function private.pairing_profile_applicable(p_id uuid) returns boolean
language plpgsql stable security definer set search_path='' as $$
declare p public.wine_enrichment_projections%rowtype; w public.wines%rowtype; recorded text;
begin
 select * into p from public.wine_enrichment_projections where id=p_id;
 if not found or p.projection_type<>'pairing' or p.context_key<>'wine-profile'
   or (p.valid_until is not null and p.valid_until<=statement_timestamp())
   or not exists(select 1 from public.enrichment_knowledge_versions k where k.id=p.knowledge_version_id and k.status='active') then
  return false;
 end if;
 select * into w from public.wines where id=p.wine_id and household_id=p.household_id;
 if not found or p.input_fingerprint is distinct from private.wine_enrichment_input_fingerprint(w) then return false; end if;
 select i.identity_fingerprint into recorded from private.maturity_projection_inputs i where i.projection_id=p.id;
 return recorded is not null and recorded=private.recommendation_wine_identity(w);
end $$;
revoke all on function private.pairing_profile_applicable(uuid) from public,anon,authenticated,powersync_role,service_role;

do $patch$
declare original text; body text;
begin
 original:=pg_get_functiondef('public.get_dinner_pairing_suggestions(uuid,text,jsonb,text[],text,uuid[],integer)'::regprocedure);
 body:=replace(original, $old$and p.context_key = 'wine-profile' and p.status = 'current'$old$,
   $new$and p.context_key = 'wine-profile' and p.status = 'current' and private.pairing_profile_applicable(p.id)$new$);
 if body=original then raise exception 'Unexpected dinner profile lookup'; end if;
 execute body;
 original:=pg_get_functiondef('public.get_pairing_suggestions_v1(uuid,text,jsonb,text[],text,integer)'::regprocedure);
 body:=replace(original, $old$and profile.status = 'current'$old$,
   $new$and profile.status = 'current' and private.pairing_profile_applicable(profile.id)$new$);
 body:=replace(body, $old$and maturity.status = 'current'$old$,
   $new$and maturity.status = 'current' and private.maturity_projection_applicable(maturity.id,wine)$new$);
 -- Older clients must use the same member-specific effective decision as
 -- dinner, not the uncalibrated raw model state.
 body:=replace(body, $old$join public.wines wine on wine.id = stock.wine_id$old$,
   $new$join public.wines wine on wine.id = stock.wine_id
        left join lateral (select private.household_maturity_batch(p_household_id,array[wine.id])->0 as maturity) decision on true$new$);
 body:=replace(body, $old$maturity.recommendation ->> 'state'$old$, $new$decision.maturity ->> 'state'$new$);
 body:=replace(body, $old$maturity.confidence as maturity_confidence,$old$,
   $new$(decision.maturity->>'confidence')::numeric as maturity_confidence,
            decision.maturity->>'decision_version' as maturity_decision_version,$new$);
 body:=replace(body, $old$coalesce(v_candidate.maturity_projection_id::text, 'no-maturity')$old$,
   $new$coalesce(v_candidate.maturity_decision_version, 'no-maturity')$new$);
 if body=original or strpos(body,'decision.maturity ->> ''state''')=0
   or strpos(body,'v_candidate.maturity_decision_version')=0
   or strpos(body,'private.pairing_profile_applicable(profile.id)')=0
   or strpos(body,'private.maturity_projection_applicable(maturity.id,wine)')=0 then
   raise exception 'Unexpected legacy profile lookup';
 end if;
 execute body;
 original:=pg_get_functiondef('public.get_wine_personal_guidance_before_editorial_sharing(uuid)'::regprocedure);
 body:=replace(original, $old$and projection.context_key = 'wine-profile'
      and projection.status = 'current'$old$,
   $new$and projection.context_key = 'wine-profile'
      and projection.status = 'current' and private.pairing_profile_applicable(projection.id)$new$);
 if body=original then raise exception 'Unexpected serving profile lookup'; end if;
 execute body;
end;
$patch$;
-- Direct reads by supported older clients must obey the same validity check.
-- The security-definer wrapper also verifies the caller's household before
-- exposing a yes/no result for a guessed projection ID.
create function public.is_current_model_projection(p_id uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select coalesce((select private.is_household_member(p.household_id) and case
   when p.projection_type in ('maturity','storage') then private.maturity_projection_applicable(p.id,w)
   when p.projection_type='pairing' and p.context_key='wine-profile' then private.pairing_profile_applicable(p.id)
   else true end
 from public.wine_enrichment_projections p
 join public.wines w on w.id=p.wine_id and w.household_id=p.household_id where p.id=p_id),false)
$$;
revoke all on function public.is_current_model_projection(uuid) from public,anon,powersync_role,service_role;
grant execute on function public.is_current_model_projection(uuid) to authenticated;
create policy current_model_projection on public.wine_enrichment_projections
  as restrictive for select to authenticated using (public.is_current_model_projection(id));

commit;
