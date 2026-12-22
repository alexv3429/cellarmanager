-- A maturity projection includes a stock-sensitive worker fingerprint. Record
-- its independently checked wine inputs when produced so later stock changes
-- do not invalidate otherwise applicable opening advice.
begin;
create table private.maturity_projection_inputs (
  projection_id uuid primary key references public.wine_enrichment_projections(id) on delete cascade,
  identity_fingerprint text not null,
  source_place_id uuid,
  place_fingerprint text,
  check ((source_place_id is null)=(place_fingerprint is null))
);
revoke all on private.maturity_projection_inputs from public,anon,authenticated,powersync_role,service_role;

create function private.place_ancestry_fingerprint(p_place uuid) returns text
language sql stable security definer set search_path='' as $$
 with recursive ancestry(id,parent_id,canonical_name,place_type,depth,path) as (
   select p.id,p.parent_id,p.canonical_name,p.place_type,0,array[p.id] from public.enrichment_places p where p.id=p_place
   union all select p.id,p.parent_id,p.canonical_name,p.place_type,a.depth+1,a.path||p.id from ancestry a
     join public.enrichment_places p on p.id=a.parent_id where not p.id=any(a.path)
 )
 select case when count(*)=0 then null else encode(extensions.digest(convert_to(
   jsonb_agg(jsonb_build_array(id,parent_id,canonical_name,place_type) order by depth)::text,'UTF8'),'sha256'),'hex') end from ancestry
$$;
revoke all on function private.place_ancestry_fingerprint(uuid) from public,anon,authenticated,powersync_role,service_role;
create function private.lock_place_ancestry(p_place uuid) returns void
language plpgsql security definer set search_path='' as $$
declare current_place uuid:=p_place; next_place uuid; seen uuid[]:='{}';
begin
 while current_place is not null loop
  if current_place=any(seen) then raise exception 'Place hierarchy cycle'; end if;
  seen:=array_append(seen,current_place);
  select parent_id into next_place from public.enrichment_places where id=current_place for share nowait;
  if not found then raise exception using errcode='40001',message='Place hierarchy changed'; end if;
  current_place:=next_place;
 end loop;
end $$;
revoke all on function private.lock_place_ancestry(uuid) from public,anon,authenticated,powersync_role,service_role;

-- Resolve the same cuvée/place precedence as the installed hierarchical
-- worker, including a confirmed producer's unique cuvée alias. This lets a
-- terminal demand wake when the place it actually depends on changes.
create function private.maturity_resolution_context(w public.wines) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare v_product uuid; v_producer uuid; v_place uuid; v_profile uuid; v_release uuid; v_release_profile uuid;
 v_producer_profile uuid; v_producer_label text;
 v_found boolean:=false; v_count integer:=0; v_color text;
begin
 v_color:=private.canonical_enrichment_wine_color(w.color);
 if w.wine_reference_type='product' then v_product:=w.wine_reference_id;
 elsif w.wine_reference_type='release' then
  v_release:=w.wine_reference_id;
  select product_id into v_product from public.wine_reference_releases where id=w.wine_reference_id;
 elsif w.wine_reference_type='package' then
  select r.id,r.product_id into v_release,v_product from public.wine_reference_packages pkg
   join public.wine_reference_releases r on r.id=pkg.release_id where pkg.id=w.wine_reference_id;
 end if;
 if v_product is not null then
  select producer_id into v_producer from public.wine_reference_products where id=v_product;
  select cp.profile_id,cp.place_id into v_profile,v_place from public.enrichment_cuvee_profiles cp
   join public.enrichment_knowledge_versions k on k.id=cp.knowledge_version_id and k.status='active'
   where cp.product_id=v_product and cp.wine_color=v_color order by cp.profile_id limit 1;
  v_found:=found;
 end if;
 if v_producer is null then
  select producer_id into v_producer from public.wine_reference_household_producer_preferences
   where household_id=w.household_id and source_producer_normalized=private.normalize_wine_reference_text(w.producer);
 end if;
 if v_producer is not null then
  select ep.profile_id,p.canonical_name into v_producer_profile,v_producer_label
   from public.enrichment_producer_era_profiles ep
   join public.enrichment_knowledge_versions k on k.id=ep.knowledge_version_id and k.status='active'
   join public.wine_reference_producers p on p.id=ep.producer_id
   where ep.producer_id=v_producer and w.vintage between ep.first_vintage_year and ep.final_vintage_year
    and ep.wine_color=v_color order by ep.final_vintage_year-ep.first_vintage_year,ep.profile_id limit 1;
 end if;
 if not v_found and v_producer is not null then
  select count(distinct cp.profile_id),min(cp.profile_id::text)::uuid,min(cp.place_id::text)::uuid into v_count,v_profile,v_place
   from public.enrichment_cuvee_profiles cp
   join public.enrichment_knowledge_versions k on k.id=cp.knowledge_version_id and k.status='active'
   join public.wine_reference_products p on p.id=cp.product_id and p.producer_id=v_producer
   join public.wine_reference_aliases a on a.entity_id=p.id and a.entity_type='product'
    and a.normalized_value=private.normalize_wine_reference_text(w.cuvee)
   where cp.wine_color=v_color;
  if v_count<>1 then v_profile:=null; v_place:=null; end if;
 end if;
 if v_profile is not null then
  select r.id into v_release from public.wine_reference_releases r
   join public.enrichment_release_profiles rp on rp.release_id=r.id and rp.wine_color=v_color
   join public.enrichment_knowledge_versions k on k.id=rp.knowledge_version_id and k.status='active'
   join public.enrichment_cuvee_profiles cp on cp.product_id=r.product_id and cp.profile_id=v_profile
   where r.vintage_year=w.vintage order by r.id limit 1;
 end if;
 if v_release is not null then
  select rp.profile_id into v_release_profile from public.enrichment_release_profiles rp
   join public.enrichment_knowledge_versions k on k.id=rp.knowledge_version_id and k.status='active'
   where rp.release_id=v_release and rp.wine_color=v_color order by rp.profile_id limit 1;
 end if;
 if v_place is null then
  select place_id into v_place from public.enrichment_place_aliases
   where normalized_value=private.normalize_wine_reference_text(w.appellation);
 end if;
 return jsonb_build_object('place_id',v_place,'cuvee_profile_id',v_profile,
   'cuvee_candidates',v_count,'producer_id',v_producer,'producer_profile_id',v_producer_profile,
   'producer_label',v_producer_label,'release_id',v_release,'release_profile_id',v_release_profile);
end $$;
revoke all on function private.maturity_resolution_context(public.wines) from public,anon,authenticated,powersync_role,service_role;
create function private.maturity_resolved_place(w public.wines) returns uuid
language sql stable security definer set search_path='' as $$
 select (private.maturity_resolution_context(w)->>'place_id')::uuid
$$;
revoke all on function private.maturity_resolved_place(public.wines) from public,anon,authenticated,powersync_role,service_role;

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
  resolved.context,
  private.place_ancestry_fingerprint((resolved.context->>'place_id')::uuid),
  (select jsonb_build_array(a.place_id,exists(select 1 from public.enrichment_place_profiles pp
     join public.enrichment_knowledge_versions k on k.id=pp.knowledge_version_id and k.status='active'
     where pp.place_id=a.place_id and pp.wine_color=private.canonical_enrichment_wine_color(p_wine.color)))
   from public.enrichment_place_aliases a where a.normalized_value=private.normalize_wine_reference_text(p_wine.appellation)))::text,'UTF8'),'sha256'),'hex')
 from (select private.maturity_resolution_context(p_wine) as context offset 0) resolved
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
   resolved.context,private.place_ancestry_fingerprint((resolved.context->>'place_id')::uuid),
   extract(year from current_date)::integer
 )::text,'UTF8'),'sha256'),'hex')
 from (select private.maturity_resolution_context(w) as context offset 0) resolved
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

-- An unsupported result is also a decision. A reference can be removed and
-- restored while the worker is looking it up, leaving the same final input
-- hash. Retry the whole transaction if reference metadata changed meanwhile.
do $patch$
declare original text:=pg_get_functiondef('public.process_maturity_enrichment_jobs(text,integer)'::regprocedure); body text;
begin
 body:=replace(original,'    v_retried integer := 0;',
  '    v_retried integer := 0; v_reference_generation bigint; v_household_generation bigint; v_household_generations jsonb;');
 body:=replace(body, $old$    for v_claim in$old$,
  $new$    select generation into v_reference_generation from private.common_library_cache_generation where singleton;
    select coalesce(jsonb_object_agg(household_id,generation),'{}'::jsonb) into v_household_generations
      from private.common_library_household_generation;
    for v_claim in$new$);
 body:=replace(body, $old$            v_result := private.calculate_maturity_projection(v_claim.job_id);
            v_outcome := v_result ->> 'status';$old$,
  $new$            v_household_generation:=coalesce((v_household_generations->>v_claim.household_id::text)::bigint,0);
            if not exists(select 1 from public.wines w where w.id=v_claim.wine_id and w.household_id=v_claim.household_id
              and private.maturity_enrichment_input_fingerprint(w)=v_claim.input_fingerprint) then
              raise exception using errcode='55P03',message='Maturity input changed during claim';
            end if;
            v_result := private.calculate_maturity_projection(v_claim.job_id);
            v_outcome := v_result ->> 'status';
            if v_outcome is distinct from 'complete' and (v_reference_generation is distinct from
              (select generation from private.common_library_cache_generation where singleton)
              or v_household_generation is distinct from coalesce((select generation from private.common_library_household_generation
                where household_id=v_claim.household_id),0)) then
              raise exception using errcode='55P03',message='Reference changed during unresolved maturity calculation';
            end if;$new$);
 if body=original or strpos(body,'v_reference_generation bigint')=0
   or strpos(body,'Reference changed during unresolved maturity calculation')=0 then
   raise exception 'Unexpected maturity worker reference guard'; end if;
 execute body;
end;
$patch$;

create function private.capture_maturity_projection_inputs() returns trigger
language plpgsql security definer set search_path='' as $$
declare w public.wines%rowtype; v_place uuid;
begin
  if new.projection_type not in ('maturity','storage') and not (new.projection_type='pairing' and new.context_key='wine-profile') then return new; end if;
  -- Avoid a lock cycle with an edit that already holds the wine while
  -- waiting for the worker demand. A worker retries when the row is busy.
  select * into w from public.wines where id=new.wine_id and household_id=new.household_id for share nowait;
  delete from private.maturity_projection_inputs where projection_id=new.id;
  if w.id is not null and ((new.projection_type in ('maturity','storage') and new.input_fingerprint=private.maturity_enrichment_input_fingerprint(w))
    or (new.projection_type='pairing' and new.input_fingerprint=private.wine_enrichment_input_fingerprint(w))) then
    if new.projection_type in ('maturity','storage') then
      v_place:=private.maturity_resolved_place(w);
    end if;
    insert into private.maturity_projection_inputs(projection_id,identity_fingerprint,source_place_id,place_fingerprint)
    values(new.id,case when new.projection_type='pairing' then private.recommendation_wine_identity(w) else private.maturity_identity_fingerprint(w) end,
      v_place,private.place_ancestry_fingerprint(v_place));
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
     and i.source_place_id is not null and i.place_fingerprint=private.place_ancestry_fingerprint(i.source_place_id)
     and (p.projection_type <> 'storage' or p.input_fingerprint=private.maturity_enrichment_input_fingerprint(w))
     and (p.valid_until is null or p.valid_until>statement_timestamp()))
$$;
revoke all on function private.maturity_projection_applicable(uuid,public.wines) from public,anon,authenticated,powersync_role,service_role;

-- A cuvée can select a place independently of the bottle's appellation text.
-- Wake only completed demands whose actual recorded ancestry has changed.
create function private.repair_maturity_places(p_limit integer) returns void
language plpgsql security definer set search_path='' as $$
declare r record;
begin
 for r in select d.id
   from public.enrichment_demands d join public.wines w on w.id=d.wine_id and w.household_id=d.household_id
   where d.capability='maturity' and d.demand_status in ('complete','partial')
    and not exists(select 1 from public.enrichment_jobs j where j.demand_id=d.id and j.job_status in ('queued','leased','retrying'))
    and exists(select 1 from public.wine_enrichment_projections p left join private.maturity_projection_inputs i on i.projection_id=p.id
      where p.household_id=d.household_id and p.wine_id=d.wine_id and p.projection_type='maturity' and p.status='current'
       and (i.projection_id is null or i.source_place_id is null
        or i.place_fingerprint is distinct from private.place_ancestry_fingerprint(i.source_place_id)))
   order by d.id for update of d skip locked for share of w skip locked limit p_limit
 loop
  update public.enrichment_demands d set input_fingerprint=private.maturity_enrichment_input_fingerprint(w),
   demand_status='queued',attempt_count=0,next_attempt_at=null,last_attempted_at=null,
   last_completed_at=null,last_error_code=null,requested_at=now(),updated_at=now()
   from public.wines w where d.id=r.id and w.id=d.wine_id and w.household_id=d.household_id;
 end loop;
end $$;
revoke all on function private.repair_maturity_places(integer) from public,anon,authenticated,powersync_role,service_role;
do $patch$
declare original text:=pg_get_functiondef('public.enqueue_maturity_enrichment_jobs(integer)'::regprocedure); body text;
begin
 body:=replace(original, $old$    with candidates as ($old$,
  $new$    perform private.repair_maturity_places(p_limit);
    with candidates as ($new$);
 if body=original then raise exception 'Unexpected maturity enqueuer'; end if;
 execute body;
end;
$patch$;

-- A model must not combine traits read under one alias with a fingerprint
-- captured after that alias was reassigned. Avoid waiting while holding a job.
do $patch$
declare original text; body text;
begin
 original:=pg_get_functiondef('private.resolve_hierarchical_maturity(uuid)'::regprocedure);
 body:=replace(original, $old$        order by alias.id limit 1;$old$,
   $new$        order by alias.id limit 1 for share of alias nowait;$new$);
 body:=replace(body, $old$    if v_cuvee.profile_id is null
       and not exists ($old$,
   $new$    -- Lock each link before following it; a recursive snapshot alone can
    -- miss a parent that was replaced just before the row lock was acquired.
    perform private.lock_place_ancestry(v_leaf_place_id);
    if v_cuvee.profile_id is null
       and not exists ($new$);
 body:=replace(body, $old$        'status', 'projected',
        'confidence', v_confidence,$old$,
   $new$        'status', 'projected',
        'source_place_id', v_leaf_place_id,
        'source_cuvee_profile_id', v_cuvee.profile_id,
        'source_cuvee_candidates', v_cuvee_candidate_count,
        'source_producer_id', v_producer_id,
        'source_producer_profile_id', v_producer.profile_id,
        'source_producer_label', v_producer.producer_name,
        'source_release_id', v_release_id,
        'source_release_profile_id', v_release.profile_id,
        'confidence', v_confidence,$new$);
 if body=original or strpos(body,'source_place_id'', v_leaf_place_id')=0
   or strpos(body,'private.lock_place_ancestry(v_leaf_place_id)')=0 then raise exception 'Unexpected hierarchical alias lookup'; end if;
 execute body;
 original:=pg_get_functiondef('private.calculate_flat_maturity_projection(uuid)'::regprocedure);
 body:=replace(original, $old$        typed.profile_id
    limit 1;$old$,
   $new$        typed.profile_id
    limit 1 for share of alias,place nowait;$new$);
 body:=replace(body, $old$    with recursive ancestors(place_id, depth) as ($old$,
   $new$    perform private.lock_place_ancestry(v_place.place_id);
    with recursive ancestors(place_id, depth) as ($new$);
 if body=original or strpos(body,'private.lock_place_ancestry(v_place.place_id)')=0 then raise exception 'Unexpected flat maturity alias lookup'; end if;
 execute body;
 original:=pg_get_functiondef('private.calculate_maturity_projection(uuid)'::regprocedure);
 body:=replace(original,'    v_profile_ids uuid[];','    v_profile_ids uuid[]; v_source_context jsonb; v_bound_count integer;');
 body:=replace(body, $old$    v_storage_id := (v_flat ->> 'storage_projection_id')::uuid;$old$,
   $new$    v_storage_id := (v_flat ->> 'storage_projection_id')::uuid;
    select src.context,(select count(*) from private.maturity_projection_inputs i
      where i.projection_id in (v_maturity_id,v_storage_id) and i.identity_fingerprint=src.identity_hash)
      into v_source_context,v_bound_count from (
        select private.maturity_resolution_context(w) context,private.maturity_identity_fingerprint(w) identity_hash
        from public.wines w where w.id=v_job.wine_id offset 0) src;
    if v_source_context->>'place_id' is distinct from v_resolved->>'source_place_id'
      or v_source_context->>'cuvee_profile_id' is distinct from v_resolved->>'source_cuvee_profile_id'
      or v_source_context->>'cuvee_candidates' is distinct from v_resolved->>'source_cuvee_candidates'
      or v_source_context->>'producer_id' is distinct from v_resolved->>'source_producer_id'
      or v_source_context->>'producer_profile_id' is distinct from v_resolved->>'source_producer_profile_id'
      or v_source_context->>'producer_label' is distinct from v_resolved->>'source_producer_label'
      or v_source_context->>'release_id' is distinct from v_resolved->>'source_release_id'
      or v_source_context->>'release_profile_id' is distinct from v_resolved->>'source_release_profile_id'
      or v_bound_count is distinct from 2 then
      delete from private.maturity_projection_inputs where projection_id in (v_maturity_id,v_storage_id);
    else
      update private.maturity_projection_inputs set source_place_id=(v_resolved->>'source_place_id')::uuid,
      place_fingerprint=private.place_ancestry_fingerprint((v_resolved->>'source_place_id')::uuid)
      where projection_id in (v_maturity_id,v_storage_id);$new$);
      -- close the conditional in the generated function below
 body:=replace(body, $old$      where projection_id in (v_maturity_id,v_storage_id);
    select coalesce(array_agg(value::uuid)$old$,
   $new$      where projection_id in (v_maturity_id,v_storage_id);
    end if;
    select coalesce(array_agg(value::uuid)$new$);
 if body=original or strpos(body,'v_source_context jsonb')=0
   or strpos(body,'end if;'||chr(10)||'    select coalesce(array_agg(value::uuid)')=0 then
   raise exception 'Unexpected hierarchical maturity publication'; end if;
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
