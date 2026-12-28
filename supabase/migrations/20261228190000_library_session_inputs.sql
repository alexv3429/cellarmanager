-- Incident 001. Tokens describe changes, never permission to use a model.
-- The advice readers still validate identity, ancestry, current rights and
-- lineage at use time. Never run those readers to find out what changed.
begin;

-- Source policies, places, canonical relations and private identity decisions
-- already advance the common/household generations. Cover the remaining
-- model dependencies, including a change to an already active profile.
do $$
declare relation regclass;
begin
  foreach relation in array array[
    'public.enrichment_profiles'::regclass, 'public.enrichment_profile_evidence'::regclass,
    'public.enrichment_place_profiles'::regclass, 'public.enrichment_cuvee_profiles'::regclass,
    'public.enrichment_release_profiles'::regclass, 'public.enrichment_producer_era_profiles'::regclass,
    'public.enrichment_dish_profiles'::regclass
  ] loop
    execute format('create trigger library_advice_invalidation after insert or update or delete or truncate on %s
      for each statement execute function private.invalidate_common_library_cache()', relation);
  end loop;
end $$;

-- Snapshot the dependencies in sets, in the same statement as the response.
-- Binary record hashes avoid building and re-parsing JSON for every edge.
-- They are opaque invalidation hints scoped to this installation, not stored
-- permissions, evidence or a portable public identity.
create function private.library_advice_versions(h uuid, member_id uuid)
returns jsonb language sql stable set search_path='' as $$
  with shared as materialized (
    select md5(jsonb_build_array(
      h, member_id, private.library_advice_day(), current_date, private.library_generation(h),
      (select generation from private.common_library_cache_generation where singleton),
      (select generation from private.common_library_household_generation where household_id=h),
      (select to_jsonb(s) from private.drinking_window_runtime_switch s where s.singleton),
      (select to_jsonb(c) from private.member_maturity_calibrations c where c.user_id=member_id),
      (select jsonb_agg(to_jsonb(r) order by r.id) from private.household_producer_window_rules r where r.household_id=h),
      (select jsonb_agg(k.id order by k.id) from public.enrichment_knowledge_versions k where k.status='active')
    )::text) as token
  ), projections as materialized (
    select p.id,p.wine_id,md5(record_send(row(p.id,p.projection_type,p.knowledge_version_id,
      p.input_fingerprint,p.recommendation,p.confidence,p.specificity,p.valid_until,
      p.valid_until is null or p.valid_until>statement_timestamp(),i,s))) token
    from public.wine_enrichment_projections p
    left join private.maturity_projection_inputs i on i.projection_id=p.id
    left join private.pairing_profile_sources s on s.projection_id=p.id
    where p.household_id=h and p.status='current'
      and (p.projection_type='maturity' or (p.projection_type='pairing' and p.context_key='wine-profile'))
  ), dependencies as (
    select wine_id,token from projections
    union all
    select p.wine_id,md5(record_send(l)) from projections p
      join public.wine_enrichment_projection_profiles l on l.projection_id=p.id
    union all
    select p.wine_id,md5(record_send(e)) from projections p
      join public.wine_enrichment_projection_evidence e on e.projection_id=p.id
    union all
    select o.wine_id,md5('window'||o::text) from public.wine_maturity_overrides o where o.household_id=h
    union all
    select o.wine_id,md5('service'||o::text) from public.wine_serving_overrides o where o.household_id=h
    union all
    select i.wine_id,md5('binding'||i::text) from private.wine_override_identity i where i.household_id=h
    union all
    select d.wine_id,md5(jsonb_build_array(d.capability,d.demand_status,
      case when d.demand_status in ('not-found','needs-review','failed') then d.last_error_code end)::text)
      from public.enrichment_demands d where d.household_id=h and d.capability in ('maturity','pairing-profile')
  ), by_wine as (
    select wine_id,string_agg(token,'' order by token) tokens from dependencies group by wine_id
  )
  select coalesce(jsonb_object_agg(w.id,md5(record_send(row(shared.token,w.xmin,private.wine_identity_snapshot(w),b.tokens)))),'{}'::jsonb)
  from public.wines w cross join shared left join by_wine b on b.wine_id=w.id
  where w.household_id=h and w.merged_into_wine_id is null
$$;
revoke all on function private.library_advice_versions(uuid,uuid) from public,anon,authenticated,powersync_role,service_role;

-- A comparison must not invalidate itself by saving a meal. Its evidence
-- includes profile projections, never the derived meal projections.
create function private.library_pairing_token(h uuid, member_id uuid, versions jsonb)
returns text language sql stable set search_path='' as $$
  select md5(jsonb_build_array(versions,
    (select jsonb_agg(to_jsonb(p) order by p.dish_key) from public.wine_pairing_preferences p
      where p.household_id=h and p.user_id=member_id),
    (select jsonb_agg(jsonb_build_array(f.projection_id,f.verdict,f.updated_at) order by f.projection_id)
      from public.wine_enrichment_projection_feedback f where f.household_id=h and f.reviewed_by=member_id)
  )::text)
$$;
revoke all on function private.library_pairing_token(uuid,uuid,jsonb) from public,anon,authenticated,powersync_role,service_role;

create or replace function private.pairing_evidence_generation(p_household uuid,p_member uuid) returns text
language sql stable security definer set search_path='' as $$
  select private.library_pairing_token(p_household,p_member,private.library_advice_versions(p_household,p_member))
$$;

-- A cheap necessary condition for a claim match. The existing resolver is
-- still authoritative for variants, explicit decisions and conflicting names.
create function private.library_candidate_wines(h uuid, ids uuid[] default null)
returns setof uuid language sql stable set search_path='' as $$
  with claims as materialized (
    select * from private.library_admitted_claims(h) where kind in ('product','producer')
  ), producers as materialized (
    select distinct private.library_words(name) label from claims c
    cross join lateral jsonb_array_elements_text(jsonb_build_array(c.payload->>'name')||
      coalesce(c.payload->'aliases','[]')||jsonb_path_query_array(c.payload,'$.name_history[*].name')) name
    where c.kind='producer'
  )
  select w.id from public.wines w where w.household_id=h and w.merged_into_wine_id is null
    and (ids is null or w.id=any(ids)) and (w.wine_reference_id is not null or
      private.library_words(w.producer) in (select label from producers))
$$;
revoke all on function private.library_candidate_wines(uuid,uuid[]) from public,anon,authenticated,powersync_role,service_role;

create or replace function public.library_session(p_household_id uuid,p_since text default null)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
  gen text; changes jsonb; versions jsonb; pairing text; tokens jsonb; deadline timestamptz;
  member_id uuid:=auth.uid(); response jsonb;
begin
  perform private.require_household_member(p_household_id);
  versions:=private.library_advice_versions(p_household_id,member_id);
  pairing:=private.library_pairing_token(p_household_id,member_id,versions);
  select md5(jsonb_build_array(pairing,
    case when versions='{}' then private.library_generation(p_household_id) end,
    jsonb_agg(jsonb_build_array(p.id,p.status,p.valid_until,p.valid_until>statement_timestamp()) order by p.id)
      filter(where p.projection_type='pairing' and p.recommendation->>'dinner_member_id'=member_id::text
        and (p.status in ('withdrawn','superseded') or p.valid_until is not null)))::text),
    least(private.dish_authorization_deadline(p_household_id),
      min(p.valid_until) filter(where p.status='current' and p.valid_until>statement_timestamp()))
    into gen,deadline
    from public.wine_enrichment_projections p where p.household_id=p_household_id
    and (p.projection_type='maturity' or (p.projection_type='pairing' and
      (p.context_key='wine-profile' or p.recommendation->>'dinner_member_id'=member_id::text)));
  response:=jsonb_build_object('version',gen,'source_deadline',deadline,'server_time',statement_timestamp());
  if gen=p_since then return response; end if;
  select coalesce(jsonb_object_agg(w.id,private.wine_edit_token(w.id)),'{}') into tokens
    from public.wines w where w.household_id=p_household_id and w.merged_into_wine_id is null;
  with claims as materialized (select * from private.library_admitted_claims(p_household_id)),
  wines as materialized (
    select w.id,coalesce(w.vintage,(v.choice->>'vintage')::int) vintage,w.format_ml,
      case when w.color in ('red','white','rose','orange') then w.color
        else v.choice->>'color' end color,
      private.library_linked_product(w.id) product_id
    from public.wines w
    cross join lateral (select case when w.wine_reference_type='product'
      then private.library_wine_variant(w.id) end choice offset 0) v
    where w.household_id=p_household_id and w.merged_into_wine_id is null
      and exists(select from claims where kind='product')
      and w.id in (select private.library_candidate_wines(p_household_id))
  ), affected as (
    select w.id, w.product_id, md5(jsonb_build_array(w.product_id,w.vintage,w.format_ml,w.color,
      string_agg(c.version,',' order by c.claim_id))::text) version
    from wines w join claims c on w.product_id=c.product_id
    where (c.kind in ('window','traits','edition','product') or
        (c.kind='fact' and c.payload->>'kind' in ('structure','pairing')))
      and (c.vintage is null or c.vintage=w.vintage) and (c.format_ml is null or c.format_ml=w.format_ml)
      -- A different colour at this vintage and volume can invalidate an
      -- unqualified optimum. Only the opaque token covers all scoped colours.
    group by w.id,w.product_id,w.vintage,w.format_ml,w.color
  )
  select jsonb_object_agg(id,jsonb_build_object('version',version,'product_id',product_id,
    'traits',private.library_wine_traits(id))) into changes from affected;
  return response || jsonb_build_object('wines',coalesce(changes,'{}'),'maturity_versions',versions,
    'pairing_version',pairing,'identity_tokens',tokens);
end
$$;

-- Bind pages to the same change inputs. Do not recalculate every edit token
-- and every override's applicability for every forty-row page.
do $patch$
declare original text; body text;
begin
  original:=pg_get_functiondef('public.get_household_maturity_overview_page(uuid,uuid,integer)'::regprocedure);
  body:=replace(original,$old$private.library_generation(p_household_id),
    (select jsonb_agg(jsonb_build_array(w.id,private.wine_edit_token(w.id),
       public.wine_override_applicable(w.id,'maturity')) order by w.id)
       from public.wines w where w.household_id=p_household_id),$old$,
    $new$private.library_advice_versions(p_household_id,member_id),$new$);
  if body=original then raise exception 'Unexpected maturity page manifest'; end if;
  execute body;
  original:=pg_get_functiondef('private.library_window_offers(uuid,uuid[])'::regprocedure);
  body:=replace(original,$old$and (w.wine_reference_id is not null or exists(select from claims where kind='product'))$old$,
    $new$and w.id in (select private.library_candidate_wines(p_household_id,p_wine_ids))$new$);
  if body=original then raise exception 'Unexpected library window candidates'; end if;
  execute body;
end $patch$;

-- These scalar readers are repeatedly called inside security-definer loops.
-- Reuse PostgreSQL's per-connection PL/pgSQL plans for their existing SELECTs
-- rather than replanning each join for each bottle. Preserve the exact bodies,
-- signatures, volatility, search paths, privileges and security modes.
do $patch$
declare reader regprocedure; def text; query text;
begin
  foreach reader in array array[
    'private.library_profile_inventory(uuid,jsonb,jsonb)'::regprocedure,
    'private.library_words(text)'::regprocedure,
    'private.library_scoring_traits(jsonb,jsonb,jsonb)'::regprocedure,
    'private.wine_identity_snapshot(public.wines)'::regprocedure,
    'private.common_library_wine_input(public.wines)'::regprocedure,
    'private.canonical_enrichment_wine_color(text)'::regprocedure,
    'private.library_wine_variant(uuid)'::regprocedure,
    'private.wine_edit_token(uuid)'::regprocedure,
    'private.household_override_scope(public.wines)'::regprocedure,
    'private.recommendation_wine_identity(public.wines)'::regprocedure,
    'private.wine_enrichment_input_fingerprint(public.wines)'::regprocedure,
    'private.wine_enrichment_base_fingerprint(public.wines)'::regprocedure,
    'private.maturity_identity_fingerprint(public.wines)'::regprocedure,
    'private.place_ancestry_fingerprint(uuid)'::regprocedure,
    'private.maturity_projection_applicable(uuid,public.wines)'::regprocedure,
    'private.normalize_wine_reference_text(text)'::regprocedure,
    'private.maturity_enrichment_input_fingerprint(public.wines)'::regprocedure,
    'private.maturity_preplacement_input_fingerprint(public.wines)'::regprocedure,
    'private.maturity_enrichment_base_fingerprint(public.wines)'::regprocedure,
    'private.projection_profiles_usable(uuid)'::regprocedure,
    'private.projection_profiles_offline_usable(uuid)'::regprocedure,
    'private.enrichment_profile_usable(uuid)'::regprocedure,
    'private.enrichment_profile_offline_usable(uuid)'::regprocedure
  ] loop
    select pg_get_functiondef(oid),prosrc into strict def,query from pg_proc
      where oid=reader and prolang=(select oid from pg_language where lanname='sql') and not proretset;
    execute replace(replace(def,'LANGUAGE sql','LANGUAGE plpgsql'),query,
      'begin return ('||rtrim(query,E' \n;')||'); end');
  end loop;
end $patch$;

-- Normalize the two correlated inputs once, not once per candidate alias
-- and place. Keep the original ordered signature and permission check.
create or replace function private.pairing_place_signature(w public.wines) returns text
language plpgsql stable security definer set search_path='' as $$
declare
  v_label text:=private.normalize_wine_reference_text(w.appellation);
  color_key text:=private.canonical_enrichment_wine_color(w.color);
  candidates jsonb;
begin
  select jsonb_agg(candidate.id order by candidate.id) into candidates from (
    select p.id from public.enrichment_place_aliases a join public.enrichment_place_profiles pp on pp.place_id=a.place_id
    join public.enrichment_profiles p on p.id=pp.profile_id
    join public.enrichment_knowledge_versions k on k.id=p.knowledge_version_id and k.status='active'
    where a.normalized_value=v_label and pp.wine_color=color_key offset 0
  ) candidate where private.enrichment_profile_usable(candidate.id);
  return encode(extensions.digest(convert_to(jsonb_build_array(v_label,color_key,candidates)::text,'UTF8'),'sha256'),'hex');
end $$;

-- Keep the household-owned colour and sweetness logic for every bottle;
-- skip only the search for a documentary product when none can match.
do $patch$
declare original text; body text; reader regprocedure;
begin
  original:=pg_get_functiondef('private.library_wine_traits(uuid)'::regprocedure);
  body:=replace(original,'product:=private.library_linked_product(w.id);',
    'if candidate then product:=private.library_linked_product(w.id); end if;');
  if body=original then raise exception 'Unexpected trait reader'; end if;
  execute replace(body,'library_wine_traits(p_wine_id uuid)','library_wine_traits(p_wine_id uuid, candidate boolean)');
  revoke all on function private.library_wine_traits(uuid,boolean) from public,anon,authenticated,powersync_role,service_role;

  -- A nested loop can otherwise repeat provenance validation on the inner
  -- relation for every stock row, especially immediately after a large load.
  -- Scope first, then check each profile once under the same statement snapshot.
  foreach reader in array array[
    'public.get_dinner_pairing_suggestions(uuid,text,jsonb,text[],text,uuid[],integer)'::regprocedure,
    'public.get_dinner_pairing_with_origin(uuid,text,jsonb,text[],text,uuid[],integer,uuid)'::regprocedure
  ] loop
    original:=pg_get_functiondef(reader);
    body:=replace(original,'private.library_wine_traits(w.id) characteristics',
      'private.library_wine_traits(w.id,w.id in (select private.library_candidate_wines(p_household_id))) characteristics');
    body:=replace(body,'), profiles as materialized (',
      $new$), scoped_profiles as materialized (
      select p.id,p.wine_id,p.input_fingerprint,p.specificity,p.confidence,p.recommendation
      from public.wine_enrichment_projections p
      where p.household_id = p_household_id and p.wine_id in (select wine_id from stock)
        and p.knowledge_version_id = v_version_id and p.projection_type = 'pairing'
        and p.context_key = 'wine-profile' and p.status = 'current'
    ), checked_profiles as materialized (
      select * from scoped_profiles p where private.pairing_profile_applicable(p.id)
    ), profiles as materialized ($new$);
    body:=replace(body,$old$left join public.wine_enrichment_projections p on p.household_id = p_household_id and p.wine_id = w.id
        and p.knowledge_version_id = v_version_id and p.projection_type = 'pairing'
        and p.context_key = 'wine-profile' and p.status = 'current' and private.pairing_profile_applicable(p.id)$old$,
      'left join checked_profiles p on p.wine_id = w.id');
    if strpos(body,'left join checked_profiles p')=0 or strpos(body,'checked_profiles as materialized')=0
       or strpos(body,'private.library_candidate_wines(p_household_id)')=0 then
      raise exception 'Unexpected pairing reader: %',reader;
    end if;
    execute body;
  end loop;
end $patch$;
create or replace function private.library_wine_traits(p_wine_id uuid)
returns jsonb language sql stable set search_path='' as $$
  select private.library_wine_traits(p_wine_id,true)
$$;

-- If an eligible location has no capacity limit, occupancy cannot affect
-- the signature for that purpose. Keep the bounded-capacity calculation intact.
create or replace function private.maturity_enrichment_input_fingerprint(p_wine public.wines)
returns text language plpgsql stable security definer set search_path='' as $$
begin return (select encode(extensions.digest(convert_to(jsonb_build_array(
  private.maturity_preplacement_input_fingerprint(p_wine),
  (select jsonb_agg(jsonb_build_array(kind.purpose,
    case when exists(select from public.locations u join public.cellars uc on uc.id=u.cellar_id and uc.household_id=u.household_id
       where u.household_id=p_wine.household_id and u.is_active and uc.is_active and u.storage_purpose in (kind.purpose,'mixed')
       and (u.allowed_formats_ml is null or p_wine.format_ml=any(u.allowed_formats_ml)) and u.hard_capacity is null)
       then to_jsonb('unlimited'::text) else (select to_jsonb(coalesce(sum(greatest(0,l.hard_capacity-coalesce(occupied.quantity,0))),0))
     from public.locations l join public.cellars c on c.id=l.cellar_id and c.household_id=l.household_id
     left join lateral (select coalesce(sum(h.quantity),0) quantity from public.holdings h where h.location_id=l.id) occupied on true
     where l.household_id=p_wine.household_id and l.is_active and c.is_active and l.storage_purpose in (kind.purpose,'mixed')
       and (l.allowed_formats_ml is null or p_wine.format_ml=any(l.allowed_formats_ml))) end) order by kind.purpose)
   from (values ('aging'::text),('service'::text)) kind(purpose)))::text,'UTF8'),'sha256'),'hex')); end
$$;

commit;
