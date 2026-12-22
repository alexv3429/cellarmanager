-- A pairing structure can come from the maturity worker or independently from
-- a reviewed place. Preserve that distinction and compare the actual source,
-- not merely the wine label or a transient projection identifier.
begin;
create table private.pairing_profile_sources (
 projection_id uuid primary key references public.wine_enrichment_projections(id) on delete cascade,
 source_kind text not null check(source_kind in ('maturity','place')),
 source_signature text not null
);
revoke all on private.pairing_profile_sources from public,anon,authenticated,powersync_role,service_role;

create function private.maturity_structure_signature(p_id uuid) returns text
language plpgsql stable security definer set search_path='' as $$
declare p public.wine_enrichment_projections%rowtype; w public.wines%rowtype;
begin
 select * into p from public.wine_enrichment_projections where id=p_id;
 if not found or p.projection_type<>'maturity' or p.context_key<>'' or p.status<>'current'
   or jsonb_typeof(p.recommendation->'traits') is distinct from 'object'
   or not exists(select 1 from public.enrichment_knowledge_versions k where k.id=p.knowledge_version_id and k.status='active') then return null; end if;
 select * into w from public.wines where id=p.wine_id and household_id=p.household_id;
 if not found or not private.maturity_projection_applicable(p.id,w) then return null; end if;
 return encode(extensions.digest(convert_to(jsonb_build_array(private.maturity_identity_fingerprint(w),
   p.knowledge_version_id,p.recommendation->'traits',p.confidence,p.specificity,
   (select jsonb_agg(jsonb_build_array(l.knowledge_version_id,l.profile_id,l.contribution_order) order by l.contribution_order,l.profile_id)
    from public.wine_enrichment_projection_profiles l where l.projection_id=p.id),
   (select jsonb_agg(e.evidence_id order by e.evidence_id) from public.wine_enrichment_projection_evidence e where e.projection_id=p.id))::text,
  'UTF8'),'sha256'),'hex');
end $$;
revoke all on function private.maturity_structure_signature(uuid) from public,anon,authenticated,powersync_role,service_role;

create function private.current_maturity_structure(p_household uuid,p_wine uuid) returns text
language sql stable security definer set search_path='' as $$
 select private.maturity_structure_signature(p.id) from public.wine_enrichment_projections p
 join public.enrichment_knowledge_versions k on k.id=p.knowledge_version_id and k.status='active'
 where p.household_id=p_household and p.wine_id=p_wine and p.projection_type='maturity' and p.context_key='' and p.status='current'
 order by p.calculated_at desc,p.id limit 1
$$;
revoke all on function private.current_maturity_structure(uuid,uuid) from public,anon,authenticated,powersync_role,service_role;

-- Bind an independently calculated place profile to the alias, colour and
-- authorized place candidates actually available at calculation time.
create function private.pairing_place_signature(w public.wines) returns text
language sql stable security definer set search_path='' as $$
 select encode(extensions.digest(convert_to(jsonb_build_array(
  private.normalize_wine_reference_text(w.appellation),private.canonical_enrichment_wine_color(w.color),
  (case when not exists(select 1 from public.enrichment_place_aliases a
    where a.normalized_value=private.normalize_wine_reference_text(w.appellation)) then null else
  (select jsonb_agg(candidate.id order by candidate.id) from (
   select p.id from public.enrichment_place_aliases a join public.enrichment_place_profiles pp on pp.place_id=a.place_id
   join public.enrichment_profiles p on p.id=pp.profile_id
   join public.enrichment_knowledge_versions k on k.id=p.knowledge_version_id and k.status='active'
   where a.normalized_value=private.normalize_wine_reference_text(w.appellation)
    and pp.wine_color=private.canonical_enrichment_wine_color(w.color) offset 0
  ) candidate where private.enrichment_profile_usable(candidate.id)) end))::text,'UTF8'),'sha256'),'hex')
$$;
revoke all on function private.pairing_place_signature(public.wines) from public,anon,authenticated,powersync_role,service_role;

-- Only the branch that actually consumed maturity inherits its sources.
do $patch$
declare original text:=pg_get_functiondef('private.calculate_pairing_wine_profile(uuid)'::regprocedure); body text;
begin
 body:=replace(original, $old$    else
        -- Structural pairing can use an exact reviewed place$old$,
  $new$    else
        v_maturity := null;
        -- Structural pairing can use an exact reviewed place$new$);
 body:=replace(body, $old$              private.normalize_wine_reference_text(v_wine.appellation)
        limit 1;$old$,
  $new$              private.normalize_wine_reference_text(v_wine.appellation)
        limit 1 for share of alias nowait;$new$);
 body:=replace(body, $old$        if found then
            v_specificity := 'place';$old$,
  $new$        if found then
            -- A source policy may otherwise change between selection and the
            -- lineage signature. Never wait while holding the wine/alias locks.
            perform e.id from public.enrichment_profile_evidence l
              join public.enrichment_evidence e on e.id=l.evidence_id
              join public.enrichment_source_policies r on r.id=e.source_policy_id
              where l.profile_id=v_fallback_profile_id and l.evidence_role='supports'
              for share of e,r nowait;
            if not private.enrichment_profile_usable(v_fallback_profile_id) then
              return jsonb_build_object('status','retry','reason','pairing-source-changed');
            end if;
            v_specificity := 'place';$new$);
 body:=replace(body, $old$    returning id into v_projection_id;

    if v_maturity.id is not null then$old$,
  $new$    returning id into v_projection_id;

    insert into private.pairing_profile_sources(projection_id,source_kind,source_signature)
    values(v_projection_id,case when v_maturity.id is null then 'place' else 'maturity' end,
      case when v_maturity.id is not null then private.maturity_structure_signature(v_maturity.id)
        else private.pairing_place_signature(v_wine) end);
    if v_maturity.id is not null then$new$);
 if body=original or strpos(body,'v_maturity := null;')=0 or strpos(body,'private.pairing_profile_sources')=0
   or strpos(body,'for share of alias nowait')=0 or strpos(body,'for share of e,r nowait')=0 then
   raise exception 'Unexpected pairing source calculation'; end if;
 execute body;
end;
$patch$;

create or replace function private.pairing_profile_applicable(p_id uuid) returns boolean
language plpgsql stable security definer set search_path='' as $$
declare p public.wine_enrichment_projections%rowtype; w public.wines%rowtype; recorded text; source private.pairing_profile_sources%rowtype;
begin
 select * into p from public.wine_enrichment_projections where id=p_id;
 if not found or p.projection_type<>'pairing' or p.context_key<>'wine-profile' or p.status<>'current'
   or (p.valid_until is not null and p.valid_until<=statement_timestamp())
   or not exists(select 1 from public.enrichment_knowledge_versions k where k.id=p.knowledge_version_id and k.status='active') then return false; end if;
 select * into w from public.wines where id=p.wine_id and household_id=p.household_id;
 if not found or p.input_fingerprint is distinct from private.wine_enrichment_input_fingerprint(w) then return false; end if;
 select i.identity_fingerprint into recorded from private.maturity_projection_inputs i where i.projection_id=p.id;
 if recorded is null or recorded<>private.recommendation_wine_identity(w)
   or not private.projection_profiles_usable(p.id) then return false; end if;
 select * into source from private.pairing_profile_sources where projection_id=p.id;
 if not found then return false; end if;
 return coalesce((source.source_kind='place' and source.source_signature=private.pairing_place_signature(w)) or (source.source_kind='maturity' and
   source.source_signature=private.current_maturity_structure(w.household_id,w.id)),false);
end $$;

-- The regular enqueuer repairs missing/changed provenance without blocking a
-- concurrent worker. Remember the desired input to avoid retrying unsupported
-- wines repeatedly. A changed source makes the next cycle eligible again.
create table private.pairing_repair_versions (
 demand_id uuid primary key references public.enrichment_demands(id) on delete cascade,
 desired text not null
);
revoke all on private.pairing_repair_versions from public,anon,authenticated,powersync_role,service_role;
create function private.pairing_desired_source(w public.wines) returns text
language sql stable security definer set search_path='' as $$
 select encode(extensions.digest(convert_to(jsonb_build_array(private.recommendation_wine_identity(w),
   (select id from public.enrichment_knowledge_versions where status='active'),
   private.current_maturity_structure(w.household_id,w.id),
   (case when not exists(select 1 from public.enrichment_place_aliases a
     where a.normalized_value=private.normalize_wine_reference_text(w.appellation)) then null else
   (select jsonb_agg(candidate.id order by candidate.id) from (
    select p.id from public.enrichment_place_aliases a
    join public.enrichment_place_profiles pp on pp.place_id=a.place_id
    join public.enrichment_profiles p on p.id=pp.profile_id
    join public.enrichment_knowledge_versions k on k.id=p.knowledge_version_id and k.status='active'
    where a.normalized_value=private.normalize_wine_reference_text(w.appellation)
      and pp.wine_color=private.canonical_enrichment_wine_color(w.color) offset 0
   ) candidate where private.enrichment_profile_usable(candidate.id)) end))::text,'UTF8'),'sha256'),'hex')
$$;
revoke all on function private.pairing_desired_source(public.wines) from public,anon,authenticated,powersync_role,service_role;
create function private.repair_pairing_demands(p_limit integer) returns void
language plpgsql security definer set search_path='' as $$
declare r record;
begin
 for r in with usable as materialized (
   select p.id from public.enrichment_profiles p join public.enrichment_knowledge_versions k
    on k.id=p.knowledge_version_id and k.status='active'
    where p.profile_type='place' and private.enrichment_profile_usable(p.id)
  ), places as materialized (
   select a.normalized_value,pp.wine_color,jsonb_agg(p.id order by p.id) as ids
   from public.enrichment_place_aliases a join public.enrichment_place_profiles pp on pp.place_id=a.place_id
    join usable p on p.id=pp.profile_id group by a.normalized_value,pp.wine_color
  )
  select d.id
  from public.enrichment_demands d join public.wines w on w.id=d.wine_id and w.household_id=d.household_id
  left join private.pairing_repair_versions v on v.demand_id=d.id
  left join places place on place.normalized_value=private.normalize_wine_reference_text(w.appellation)
    and place.wine_color=private.canonical_enrichment_wine_color(w.color)
  where d.capability='pairing-profile' and d.demand_status in ('complete','partial','needs-review','not-found','failed')
   and w.merged_into_wine_id is null
   and not exists(select 1 from public.enrichment_jobs j where j.demand_id=d.id and j.job_status in ('queued','leased','retrying'))
   and ((d.demand_status in ('complete','partial') and not exists(
      select 1 from public.wine_enrichment_projections p where p.wine_id=w.id and p.household_id=w.household_id
       and p.projection_type='pairing' and p.context_key='wine-profile' and p.status='current'
       and private.pairing_profile_applicable(p.id)))
    or (v.desired is distinct from encode(extensions.digest(convert_to(jsonb_build_array(
      private.recommendation_wine_identity(w),
      (select id from public.enrichment_knowledge_versions where status='active'),
      private.current_maturity_structure(w.household_id,w.id),place.ids)::text,'UTF8'),'sha256'),'hex') and (
      (d.demand_status in ('needs-review','not-found') or (d.demand_status='failed' and v.desired is not null)) or exists(
       select 1 from public.wine_enrichment_projections p join private.pairing_profile_sources src on src.projection_id=p.id
        where p.wine_id=w.id and p.household_id=w.household_id and p.projection_type='pairing'
         and p.context_key='wine-profile' and p.status='current' and src.source_kind='place'
         and private.current_maturity_structure(w.household_id,w.id) is not null))))
  order by d.id for update of d skip locked for share of w skip locked limit p_limit
 loop
  update public.enrichment_demands d set input_fingerprint=private.wine_enrichment_input_fingerprint(w),
   demand_status='queued',attempt_count=0,next_attempt_at=null,last_attempted_at=null,last_completed_at=null,
   last_error_code=null,requested_at=now(),updated_at=now()
   from public.wines w where d.id=r.id and w.id=d.wine_id and w.household_id=d.household_id;
 end loop;
end $$;
revoke all on function private.repair_pairing_demands(integer) from public,anon,authenticated,powersync_role,service_role;
-- Record what the worker actually attempted, never what a prior scanner saw.
-- An unsupported terminal result is revisited only when its input changes.
do $patch$
declare original text:=pg_get_functiondef('public.process_pairing_profile_jobs(text,integer)'::regprocedure); body text;
begin
 body:=replace(original,'    v_reason text;','    v_reason text; v_attempted_source text;');
 body:=replace(body, $old$        begin
            v_result := private.calculate_pairing_wine_profile(v_claim.job_id);$old$,
  $new$        select private.pairing_desired_source(w) into v_attempted_source from public.wines w where w.id=v_claim.wine_id;
        if v_attempted_source is not null then
          insert into private.pairing_repair_versions values(v_claim.demand_id,v_attempted_source)
            on conflict(demand_id) do update set desired=excluded.desired;
        end if;
        begin
            v_result := private.calculate_pairing_wine_profile(v_claim.job_id);$new$);
 if body=original or strpos(body,'into v_attempted_source')=0
   or strpos(body,'private.pairing_repair_versions values')=0 then raise exception 'Unexpected pairing worker'; end if;
 execute body;
end;
$patch$;
do $patch$
declare original text:=pg_get_functiondef('public.enqueue_pairing_profile_jobs(integer)'::regprocedure); body text;
begin
 body:=replace(original, $old$    with candidates as ($old$,
  $new$    perform private.repair_pairing_demands(p_limit);
    with candidates as ($new$);
 if body=original then raise exception 'Unexpected pairing enqueuer'; end if;
 execute body;
end;
$patch$;
do $patch$
declare original text:=pg_get_functiondef('public.get_pairing_suggestions_v1(uuid,text,jsonb,text[],text,integer)'::regprocedure); body text;
begin
 body:=replace(original, $old$and p.context_key='wine-profile' and p.status='current')$old$,
  $new$and p.context_key='wine-profile' and p.status='current' and private.pairing_profile_applicable(p.id))$new$);
 if body=original then raise exception 'Unexpected legacy library-only eligibility'; end if;
 execute body;
end;
$patch$;
commit;
