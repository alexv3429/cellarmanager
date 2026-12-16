begin;

-- Imported producer profiles use several explicit names for a cuvee-wide,
-- non-vintage-specific editorial hypothesis. Accept those actual exchange
-- formats, while continuing to reject a particular dosage / release and
-- preserving all identity, colour, source and numeric checks.
do $migration$
declare d text; needle text;
begin
  select pg_get_functiondef('public.preview_common_library_cuvee_structure(uuid,integer)'::regprocedure) into d;
  needle := $old$v_scope is distinct from 'grape_and_appellation_based_editorial_template_not_vintage_tasting'
   or v_interpretation is distinct from 'editorial_hypotheses_not_observed_measurements'$old$;
  if position(needle in d)=0 then raise exception 'Unexpected structure scope validation'; end if;
  d := replace(d,needle,$new$(v_scope is null or v_scope not in (
     'grape_and_appellation_based_editorial_template_not_vintage_tasting',
     'cuvee_general_not_exact_release','cuvee_general_non_vintage_specific',
     'style_de_cuvee_non_millesime_specifique','cuvee_typical_style_not_vintage_specific',
     'style_de_cuvee_non_millesime','general_cuvee_not_release',
     'style de cuvée, hors millésime et lot; format non spécifique',
     'style de cuvée, hors millésime et format','cuvee_style_not_vintage_specific'))
   or v_interpretation is null
   or lower(v_interpretation) !~ '(editorial|éditorial|estim|hypoth|inference|model|modél)'$new$);
  execute d;
end;
$migration$;

-- Before resolving a full multi-criteria identity for every bottle in an
-- agreement ranking, conservatively rule out product-only structures whose
-- names, aliases, confirmed links and reviewed anchors cannot match. A broad
-- producer/geographic structure disables this shortcut, preserving inheritance.
create or replace function private.common_library_pairing_may_apply(p_wine public.wines)
returns boolean language plpgsql stable security definer set search_path='' as $$
declare v_candidate boolean; v_preferred uuid; v_name text:=private.common_library_identity_text(p_wine.cuvee);
  v_producer_name text:=private.common_library_identity_text(p_wine.producer);
begin
  if exists(select 1 from public.common_library_fact_revisions r
      where r.fact_family='structure' and r.subject_kind not in ('product','release')
        and (exists(select 1 from private.common_library_editorial_shares s where s.revision_id=r.id)
          or exists(select 1 from private.common_library_fact_version_members m
            join public.drinking_window_reference_versions v on v.id=m.version_id and v.status='active'
            where m.revision_id=r.id))) then return true; end if;

  if p_wine.wine_reference_id is not null then return true; end if;
  if exists(select 1 from public.wines sibling
      join private.household_wine_identity_decisions d on d.wine_id=sibling.id
        and d.household_id=sibling.household_id and d.action='link'
      where sibling.household_id=p_wine.household_id and sibling.id<>p_wine.id
        and sibling.merged_into_wine_id is null and sibling.wine_reference_id is not null
        and private.normalize_wine_reference_text(sibling.producer)=private.normalize_wine_reference_text(p_wine.producer)
        and private.normalize_wine_reference_text(sibling.cuvee)=private.normalize_wine_reference_text(p_wine.cuvee))
    then return true; end if;

  select p.producer_id into v_preferred from public.wine_reference_household_producer_preferences p
    where p.household_id=p_wine.household_id
      and p.source_producer_normalized=private.normalize_wine_reference_text(p_wine.producer);

  with eligible as materialized (
    select case when r.subject_kind='product' then r.wine_entity_id else release.product_id end product_id
    from public.common_library_fact_revisions r
    left join public.wine_reference_releases release on r.subject_kind='release' and release.id=r.wine_entity_id
    where r.fact_family='structure' and r.subject_kind in ('product','release')
      and (exists(select 1 from private.common_library_editorial_shares s where s.revision_id=r.id)
        or exists(select 1 from private.common_library_fact_version_members m
          join public.drinking_window_reference_versions v on v.id=m.version_id and v.status='active'
          where m.revision_id=r.id))
  )
  select exists(select 1 from eligible e join public.wine_reference_products p on p.id=e.product_id
    join public.wine_reference_producers producer on producer.id=p.producer_id
    where (producer.id=v_preferred or (v_preferred is null and (
        private.common_library_identity_text(producer.canonical_name) OPERATOR(extensions.%) v_producer_name
        or private.common_library_identity_text(producer.canonical_name) like '%'||v_producer_name||'%'
        or exists(select 1 from public.wine_reference_aliases a where a.entity_id=producer.id and a.entity_type='producer'
          and (a.normalized_value OPERATOR(extensions.%) private.normalize_wine_reference_text(p_wine.producer)
            or a.normalized_value=private.normalize_wine_reference_text(p_wine.producer))))))
      and (
        private.common_library_identity_text(p.canonical_name) OPERATOR(extensions.%) v_name
        or private.common_library_identity_text(p.canonical_name) like '%'||v_name||'%'
        or exists(select 1 from public.wine_reference_aliases a where a.entity_id=p.id and a.entity_type='product'
          and (a.normalized_value OPERATOR(extensions.%) private.normalize_wine_reference_text(p_wine.cuvee)
            or a.normalized_value=private.normalize_wine_reference_text(p_wine.cuvee)))
        or exists(select 1 from private.drinking_window_reviewed_release_anchors a
          where a.product_id=p.id and exists(select 1 from unnest(a.name_keys) k
            where k OPERATOR(extensions.%) v_name or k like '%'||v_name||'%' or v_name like '%'||k||'%')))) into v_candidate;
  return v_candidate;
end;
$$;
revoke all on function private.common_library_pairing_may_apply(public.wines)
  from public,anon,authenticated,powersync_role,service_role;

create function private.common_library_pairing_may_apply_prepared(
  p_wine public.wines,p_candidates jsonb,p_broad boolean,p_linked_names text[])
returns boolean language plpgsql stable security definer set search_path='' as $$
declare v_preferred uuid; v_candidate boolean;
  v_name text:=private.common_library_identity_text(p_wine.cuvee);
  v_raw_name text:=private.normalize_wine_reference_text(p_wine.cuvee);
  v_producer text:=private.common_library_identity_text(p_wine.producer);
  v_raw_producer text:=private.normalize_wine_reference_text(p_wine.producer);
begin
  if p_broad or p_wine.wine_reference_id is not null then return true; end if;
  if (v_raw_producer||'|'||v_raw_name)=any(p_linked_names) then return true; end if;
  select p.producer_id into v_preferred from public.wine_reference_household_producer_preferences p
    where p.household_id=p_wine.household_id and p.source_producer_normalized=v_raw_producer;
  select exists(select 1 from jsonb_array_elements(p_candidates) c
    where ((v_preferred is not null and c->>'producer_id'=v_preferred::text) or
      (v_preferred is null and (c->>'producer' OPERATOR(extensions.%) v_producer
        or c->>'producer' like '%'||v_producer||'%'
        or exists(select 1 from jsonb_array_elements_text(c->'producer_aliases') a
          where a OPERATOR(extensions.%) v_raw_producer or a=v_raw_producer))))
    and (c->>'product' OPERATOR(extensions.%) v_name or c->>'product' like '%'||v_name||'%'
      or exists(select 1 from jsonb_array_elements_text(c->'product_aliases') a
        where a OPERATOR(extensions.%) v_raw_name or a=v_raw_name)
      or exists(select 1 from jsonb_array_elements_text(c->'anchors') a
        where a OPERATOR(extensions.%) v_name or a like '%'||v_name||'%' or v_name like '%'||a||'%'))) into v_candidate;
  return v_candidate;
end;
$$;
revoke all on function private.common_library_pairing_may_apply_prepared(public.wines,jsonb,boolean,text[])
  from public,anon,authenticated,powersync_role,service_role;

do $migration$
declare d text; needle text;
begin
  select pg_get_functiondef('private.common_library_effective_pairing_traits(uuid,jsonb)'::regprocedure) into d;
  needle := $old$  v_identity:=public.get_wine_editorial_identity(p_wine);$old$;
  if position(needle in d)=0 then raise exception 'Unexpected pairing identity lookup'; end if;
  d:=replace(d,needle,$new$  if not private.common_library_pairing_may_apply(v_wine) then return p_legacy; end if;
  v_identity:=public.get_wine_editorial_identity(p_wine);$new$);
  execute d;
end;
$migration$;

-- The scorer can see hundreds of wines against the same revisions. Verify
-- each versioned source once per request, then pass the exact verified
-- revision/exchange pairs to a private equivalent of the existing trait reader.
-- The arrays never come from the client and are not persisted between calls.
do $migration$
declare d text; needle text;
begin
  select pg_get_functiondef('private.common_library_effective_pairing_traits(uuid,jsonb)'::regprocedure) into d;
  needle := 'private.common_library_effective_pairing_traits(p_wine uuid, p_legacy jsonb)';
  if position(needle in d)=0 then raise exception 'Unexpected pairing trait reader'; end if;
  d:=replace(d,needle,'private.common_library_pairing_traits_prevalidated(p_wine uuid, p_legacy jsonb, p_shared text[], p_published text[], p_candidates jsonb, p_broad boolean, p_linked_names text[])');
  needle := 'private.common_library_pairing_may_apply(v_wine)';
  if position(needle in d)=0 then raise exception 'Missing pairing candidate prefilter'; end if;
  d:=replace(d,needle,'private.common_library_pairing_may_apply_prepared(v_wine,p_candidates,p_broad,p_linked_names)');
  needle := 'sh.content_sha256=private.common_library_fact_review_fingerprint(r.id)';
  if position(needle in d)=0 then raise exception 'Missing current shared fingerprint'; end if;
  d:=replace(d,needle,$new$sh.revision_id::text||':'||sh.exchange_id::text = any(p_shared)$new$);
  needle := 'ns.content_sha256=private.common_library_fact_review_fingerprint(newer.id)';
  if position(needle in d)=0 then raise exception 'Missing newer shared fingerprint'; end if;
  d:=replace(d,needle,$new$ns.revision_id::text||':'||ns.exchange_id::text = any(p_shared)$new$);
  needle := 'sh.content_sha256=private.common_library_fact_review_fingerprint(c.id)';
  if position(needle in d)=0 then raise exception 'Missing shared provenance fingerprint'; end if;
  d:=replace(d,needle,$new$sh.revision_id::text||':'||sh.exchange_id::text = any(p_shared)$new$);
  needle := $old$h.subject_sha256=private.common_library_fact_review_fingerprint(r.id)
          and jsonb_build_object('kind',h.profile_kind,'id',h.profile_id)=private.common_library_fact_profile(r.id)
          and private.common_library_fact_has_reusable_support(r.id)$old$;
  if position(needle in d)=0 then raise exception 'Missing published fingerprint'; end if;
  d:=replace(d,needle,$new$m.revision_id::text||':'||m.version_id::text = any(p_published)$new$);
  needle := $old$h.subject_sha256=private.common_library_fact_review_fingerprint(r.id)
            and jsonb_build_object('kind',h.profile_kind,'id',h.profile_id)=private.common_library_fact_profile(r.id)
            and private.common_library_fact_has_reusable_support(r.id)$old$;
  if position(needle in d)=0 then raise exception 'Missing eligible published fingerprint'; end if;
  d:=replace(d,needle,$new$m.revision_id::text||':'||m.version_id::text = any(p_published)$new$);
  execute d;

  select pg_get_functiondef('public.get_pairing_suggestions_v1(uuid,text,jsonb,text[],text,integer)'::regprocedure) into d;
  needle := '    v_order integer;';
  if position(needle in d)=0 then raise exception 'Unexpected pairing scorer declaration'; end if;
  d:=replace(d,needle,'    v_order integer; v_shared text[]; v_published text[]; v_candidates jsonb; v_broad boolean; v_linked_names text[];');
  needle := '    select count(distinct holding.wine_id)::integer into v_stock_count';
  if position(needle in d)=0 then raise exception 'Unexpected pairing scorer entry'; end if;
  d:=replace(d,needle,$new$    select coalesce(array_agg(s.revision_id::text||':'||s.exchange_id::text),'{}'::text[]) into v_shared
    from private.common_library_editorial_shares s join public.common_library_fact_revisions r on r.id=s.revision_id
    where r.fact_family='structure' and s.content_sha256=private.common_library_fact_review_fingerprint(r.id);
    select coalesce(array_agg(m.revision_id::text||':'||m.version_id::text),'{}'::text[]) into v_published
    from private.common_library_fact_version_members m
    join public.drinking_window_reference_versions v on v.id=m.version_id and v.status='active'
    join public.common_library_fact_revisions r on r.id=m.revision_id and r.fact_family='structure'
    join private.common_library_fact_member_hashes h on h.version_id=m.version_id and h.revision_id=m.revision_id
    where h.subject_sha256=private.common_library_fact_review_fingerprint(r.id)
      and jsonb_build_object('kind',h.profile_kind,'id',h.profile_id)=private.common_library_fact_profile(r.id)
      and private.common_library_fact_has_reusable_support(r.id);
    with eligible as materialized (
      select r.* from public.common_library_fact_revisions r where r.fact_family='structure'
        and (exists(select 1 from private.common_library_editorial_shares s where s.revision_id=r.id)
          or exists(select 1 from private.common_library_fact_version_members m
            join public.drinking_window_reference_versions v on v.id=m.version_id and v.status='active'
            where m.revision_id=r.id))
    ), products as materialized (
      select distinct case when r.subject_kind='product' then r.wine_entity_id else release.product_id end id
      from eligible r left join public.wine_reference_releases release
        on r.subject_kind='release' and release.id=r.wine_entity_id where r.subject_kind in ('product','release')
    )
    select exists(select 1 from eligible where subject_kind not in ('product','release')),
      coalesce((select jsonb_agg(jsonb_build_object('producer_id',producer.id,
        'producer',private.common_library_identity_text(producer.canonical_name),
        'product',private.common_library_identity_text(product.canonical_name),
        'producer_aliases',coalesce((select jsonb_agg(a.normalized_value) from public.wine_reference_aliases a
          where a.entity_id=producer.id and a.entity_type='producer'),'[]'::jsonb),
        'product_aliases',coalesce((select jsonb_agg(a.normalized_value) from public.wine_reference_aliases a
          where a.entity_id=product.id and a.entity_type='product'),'[]'::jsonb),
        'anchors',coalesce((select jsonb_agg(k) from private.drinking_window_reviewed_release_anchors a
          cross join lateral unnest(a.name_keys) k where a.product_id=product.id),'[]'::jsonb)))
       from products e join public.wine_reference_products product on product.id=e.id
       join public.wine_reference_producers producer on producer.id=product.producer_id),'[]'::jsonb)
    into v_broad,v_candidates;
    select coalesce(array_agg(distinct private.normalize_wine_reference_text(w.producer)||'|'||private.normalize_wine_reference_text(w.cuvee)),'{}'::text[])
      into v_linked_names from public.wines w join private.household_wine_identity_decisions d
        on d.wine_id=w.id and d.household_id=w.household_id and d.action='link'
      where w.household_id=p_household_id and w.merged_into_wine_id is null and w.wine_reference_id is not null;
    select count(distinct holding.wine_id)::integer into v_stock_count$new$);
  needle := $old$private.common_library_effective_pairing_traits(w.id,'{}'::jsonb)$old$;
  if position(needle in d)=0 then raise exception 'Missing library-only scorer'; end if;
  d:=replace(d,needle,$new$private.common_library_pairing_traits_prevalidated(w.id,'{}'::jsonb,v_shared,v_published,v_candidates,v_broad,v_linked_names)$new$);
  needle := $old$private.common_library_effective_pairing_traits(wine.id, coalesce(profile.recommendation -> 'traits','{}'::jsonb))$old$;
  if position(needle in d)=0 then raise exception 'Missing candidate trait scorer'; end if;
  d:=replace(d,needle,$new$private.common_library_pairing_traits_prevalidated(wine.id, coalesce(profile.recommendation -> 'traits','{}'::jsonb),v_shared,v_published,v_candidates,v_broad,v_linked_names)$new$);
  execute d;
end;
$migration$;
revoke all on function private.common_library_pairing_traits_prevalidated(uuid,jsonb,text[],text[],jsonb,boolean,text[])
  from public,anon,authenticated,powersync_role,service_role;

-- Previously authorized producer profiles can immediately provide the new
-- structure inputs. Keep first-time geographic intake ordered as before, and
-- use the existing bounded worker rather than requiring another curator login.
do $migration$
declare d text; needle text;
begin
  select pg_get_functiondef('private.refresh_authorized_editorial_profiles(integer)'::regprocedure) into d;
  needle := $old$order by case e.profile_kind when 'region' then 0 when 'appellation' then 1 else 2 end,o.exchange_id$old$;
  if position(needle in d)=0 then raise exception 'Unexpected authorized refresh order'; end if;
  d:=replace(d,needle,$new$order by case when e.profile_kind='producer'
      and case when jsonb_typeof(e.document->'structure_profiles')='array'
        then jsonb_array_length(e.document->'structure_profiles')>0 else false end
      and exists(select 1 from private.common_library_authorized_refresh_progress prior
        where prior.exchange_id=o.exchange_id and prior.document_sha256=o.document_sha256
          and prior.authorization_actor=o.authorized_by and prior.outcome='done') then -1
      when e.profile_kind='region' then 0 when e.profile_kind='appellation' then 1 else 2 end,o.exchange_id$new$);
  execute d;
  perform cron.schedule('cellarmanager-library-authorized-refresh','* * * * *',
    'select private.refresh_authorized_editorial_profiles(5)');
end;
$migration$;

-- A mixed location supports both purposes. Only explicitly incompatible or
-- overflow stock creates a movement suggestion; do not treat mixed stock as
-- absent from both service and ageing.
do $migration$
declare d text; needle text;
begin
  select pg_get_functiondef('private.common_library_editorial_storage(uuid,integer,integer,integer)'::regprocedure) into d;
  -- pg_get_functiondef preserves the original function body's spelling.
  needle := $old$filter(where l.storage_purpose='aging')$old$;
  if position(needle in d)=0 or position($old$filter(where l.storage_purpose='service')$old$ in d)=0 then
    raise exception 'Unexpected storage purpose aggregation';
  end if;
  d:=replace(d,needle,$new$filter(where l.storage_purpose in ('aging','mixed'))$new$);
  d:=replace(d,$old$filter(where l.storage_purpose='service')$old$,
    $new$filter(where l.storage_purpose in ('service','mixed'))$new$);
  needle := $old$'needed',v_quantity>0,'possible',v_possible$old$;
  if position(needle in d)=0 then raise exception 'Unexpected storage movement result'; end if;
  d:=replace(d,needle,$new$'needed',v_quantity>0 and v_possible,'possible',v_possible$new$);
  execute d;
end;
$migration$;

-- A confirmed product plus an exact, uniquely known vintage is sufficient to
-- resolve its release. Never infer one across an ambiguous or absent vintage.
do $migration$
declare d text; needle text;
begin
  select pg_get_functiondef('private.drinking_window_wine_context(uuid)'::regprocedure) into d;
  needle := $old$    if v_producer_id is not null and v_product_id is null$old$;
  if position(needle in d)=0 then raise exception 'Unexpected wine context lineage'; end if;
  d:=replace(d,needle,$new$    if v_product_id is not null and v_release_id is null then
        select min(r.id::text)::uuid into v_release_id
        from public.wine_reference_releases r
        where r.product_id=v_product_id and r.vintage_year=v_wine.vintage
          and not exists(select 1 from public.wine_reference_supersessions s where s.predecessor_entity_id=r.id)
        having count(*)=1;
    end if;
    if v_producer_id is not null and v_product_id is null$new$);
  execute d;
end;
$migration$;

-- An exact canonical producer/cuvee/vintage/format is usable when the
-- cellar has no appellation recorded. A recorded conflicting appellation is
-- still rejected; regional and producer fallbacks retain their own rules.
do $migration$
declare d text; needle text;
begin
  select pg_get_functiondef('private.drinking_window_preview_draft_match_for_wine(uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,integer,uuid)'::regprocedure) into d;
  needle := $old$and r.product_id = p_product_id
                  and r.producer_id = p_producer_id
                  and private.drinking_window_appellation_applies(r.appellation_id,p_appellation_id))$old$;
  if position(needle in d)=0 then raise exception 'Unexpected exact-release matching rule'; end if;
  d:=replace(d,needle,$new$and r.product_id = p_product_id
                  and r.producer_id = p_producer_id
                  and (p_appellation_id is null or private.drinking_window_appellation_applies(r.appellation_id,p_appellation_id)))$new$);
  execute d;
end;
$migration$;

-- Rank only authorized editorial rows. An unshared draft of higher specificity
-- must not mask a valid shared fallback in the same working version.
do $migration$
declare d text; needle text; fn text;
begin
  select pg_get_functiondef('private.drinking_window_preview_draft_match_for_wine(uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,integer,uuid)'::regprocedure) into d;
  needle := 'private.drinking_window_preview_draft_match_for_wine(';
  if position(needle in d)=0 or position('where r.region_id = p_region_id' in d)=0 then
    raise exception 'Unexpected editorial window selector';
  end if;
  d:=replace(d,needle,'private.common_library_authorized_window_match(');
  d:=replace(d,'where r.region_id = p_region_id',
    'where exists(select 1 from private.common_library_editorial_window_shares shared'
    ||' where shared.reference_row_id=r.id and shared.content_sha256=private.common_library_editorial_window_fingerprint(r.id))'
    ||' and r.region_id = p_region_id');
  execute d;
  foreach fn in array array['private.common_library_editorial_window_for_wine(uuid)',
    'private.common_library_editorial_window_with_context(uuid,jsonb)'] loop
    select pg_get_functiondef(fn::regprocedure) into d;
    if position(needle in d)=0 then raise exception 'Unexpected editorial reader: %',fn; end if;
    execute replace(d,needle,'private.common_library_authorized_window_match(');
  end loop;
end;
$migration$;
revoke all on function private.common_library_authorized_window_match(uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,integer,uuid)
  from public,anon,authenticated,powersync_role,service_role;

-- Restrict the legacy projection query before it builds JSON. Previously each
-- 40-wine page rebuilt the legacy result for the entire household.
do $migration$
declare d text; needle text;
begin
  select pg_get_functiondef('public.get_household_maturity_overview_legacy_four_date(uuid)'::regprocedure) into d;
  needle := 'public.get_household_maturity_overview_legacy_four_date(p_household_id uuid)';
  if position(needle in d)=0 or position('where wine.household_id = p_household_id' in d)=0 then
    raise exception 'Unexpected legacy maturity reader';
  end if;
  d:=replace(d,needle,'private.household_maturity_legacy_batch(p_household_id uuid, p_wine_ids uuid[])');
  d:=replace(d,'where wine.household_id = p_household_id',
    'where wine.household_id = p_household_id and wine.id = any(p_wine_ids)');
  execute d;

  select pg_get_functiondef('public.get_household_maturity_overview_before_references(uuid)'::regprocedure) into d;
  needle := 'public.get_household_maturity_overview_before_references(p_household_id uuid)';
  if position(needle in d)=0 or position('public.get_household_maturity_overview_legacy_four_date(p_household_id)' in d)=0 then
    raise exception 'Unexpected three-date maturity reader';
  end if;
  d:=replace(d,needle,'private.household_maturity_base_batch(p_household_id uuid, p_wine_ids uuid[])');
  d:=replace(d,'public.get_household_maturity_overview_legacy_four_date(p_household_id)',
    'private.household_maturity_legacy_batch(p_household_id,p_wine_ids)');
  execute d;

  select pg_get_functiondef('private.household_maturity_before_editorial_batch(uuid,uuid[])'::regprocedure) into d;
  needle := 'public.get_household_maturity_overview_before_references(p_household_id)';
  if position(needle in d)=0 then raise exception 'Unexpected paginated maturity reader'; end if;
  d:=replace(d,needle,'private.household_maturity_base_batch(p_household_id,p_wine_ids)');
  execute d;
end;
$migration$;
revoke all on function private.household_maturity_legacy_batch(uuid,uuid[]),
  private.household_maturity_base_batch(uuid,uuid[])
  from public,anon,authenticated,powersync_role,service_role;

-- Advertise page boundaries on the first page so the client can retrieve a
-- bounded number concurrently. Existing clients can ignore this extra field.
create or replace function public.get_household_maturity_overview_page(
  p_household_id uuid,p_after uuid default null,p_limit integer default 40
) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_ids uuid[]; v_next uuid; v_cursors jsonb;
begin
  perform private.require_household_member(p_household_id);
  if p_limit is null or p_limit not between 1 and 50 then
    raise exception using errcode='22023',message='Choose a page size between 1 and 50';
  end if;
  select coalesce(array_agg(id order by id),'{}'::uuid[]) into v_ids from (
    select id from public.wines where household_id=p_household_id
      and (p_after is null or id>p_after) order by id limit p_limit+1
  ) selected;
  if cardinality(v_ids)>p_limit then v_next:=v_ids[p_limit]; v_ids:=v_ids[1:p_limit]; end if;
  if p_after is null then
    select coalesce(jsonb_agg(id order by id),'[]'::jsonb) into v_cursors from (
      select id,row_number() over(order by id) rn,count(*) over() total
      from public.wines where household_id=p_household_id
    ) ranked where rn%p_limit=0 and rn<total;
  end if;
  return jsonb_build_object('items',private.household_maturity_batch(p_household_id,v_ids),
    'next_cursor',v_next,'page_cursors',v_cursors);
end;
$$;

commit;
