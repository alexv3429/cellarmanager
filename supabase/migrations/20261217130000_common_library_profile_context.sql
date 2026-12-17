begin;

-- The canonical intake already records product identities and their source
-- profiles. Index that existing relationship; do not make a second catalogue.
create index common_library_profile_intake_product_idx
  on private.common_library_profile_canonical_intake(canonical_id,exchange_id)
  where identity_kind='product';

-- A shared, unchanged editorial profile may corroborate a product's place
-- even when no drinking-window row exists for it. Never read unshared source
-- documents, and never turn a household decision into a global association.
create function private.common_library_profile_place_support(
  p_product uuid,p_region uuid,p_appellation uuid,p_color text
) returns boolean language sql stable security definer set search_path='' as $$
  select case when p_region is null and p_appellation is null then false else exists (
    select 1
    from private.common_library_profile_canonical_intake i
    join private.common_library_owned_editorial_profiles owned on owned.exchange_id=i.exchange_id
    join private.drinking_window_profile_exchanges e on e.id=i.exchange_id
      and e.document_sha256=owned.document_sha256 and e.profile_kind='producer'
    cross join lateral jsonb_array_elements(case when jsonb_typeof(e.document->'cuvees')='array'
      then e.document->'cuvees' else '[]'::jsonb end) c
    where i.identity_kind='product' and i.canonical_id=p_product and c->>'id'=i.profile_key
      -- A subsequent review, including one inherited from another version,
      -- supersedes automatic intake. Do not call curator-only RPCs on a
      -- regular user's read path; defer those cases to the existing resolver.
      and not exists(select 1 from private.drinking_window_profile_identity_batches b where b.exchange_id=e.id)
      and not exists(select 1 from private.common_library_profile_identity_decisions d
        join private.drinking_window_profile_exchanges reviewed on reviewed.id=d.exchange_id
        where d.exchange_id=e.id or (coalesce(e.document#>>'{producer,id}','')<>''
          and reviewed.document#>>'{producer,id}'=e.document#>>'{producer,id}'
          and reviewed.document#>>'{producer,name}'=e.document#>>'{producer,name}'
          and reviewed.document#>>'{producer,country}'=e.document#>>'{producer,country}'
          and reviewed.document#>>'{producer,region}'=e.document#>>'{producer,region}'))
      and (p_color is null or private.canonical_enrichment_wine_color(c->>'color')=p_color)
      and (p_region is null or exists(select 1 from public.enrichment_places region
        where region.id=p_region and region.country_code=case lower(btrim(e.document#>>'{producer,country}'))
          when 'france' then 'FR' when 'italie' then 'IT' when 'italy' then 'IT'
          when 'espagne' then 'ES' when 'spain' then 'ES' else null end
          and (region.normalized_name=private.normalize_wine_reference_text(c->>'region')
          or exists(select 1 from public.enrichment_place_aliases a where a.place_id=region.id
            and a.normalized_value=private.normalize_wine_reference_text(c->>'region')))))
      and (p_appellation is null or exists(select 1 from public.enrichment_places appellation
        where appellation.id=p_appellation and appellation.country_code=case lower(btrim(e.document#>>'{producer,country}'))
          when 'france' then 'FR' when 'italie' then 'IT' when 'italy' then 'IT'
          when 'espagne' then 'ES' when 'spain' then 'ES' else null end
          and exists(select 1 from public.enrichment_places profile_place
            where profile_place.place_type='appellation' and profile_place.country_code=appellation.country_code
              and (profile_place.normalized_name=private.normalize_wine_reference_text(c->>'appellation')
                or exists(select 1 from public.enrichment_place_aliases a where a.place_id=profile_place.id
                  and a.normalized_value=private.normalize_wine_reference_text(c->>'appellation')))
              and private.drinking_window_place_contains(profile_place.id,appellation.id))
          and (p_region is null or private.drinking_window_place_contains(p_region,appellation.id))))
  ) end;
$$;
revoke all on function private.common_library_profile_place_support(uuid,uuid,uuid,text)
  from public,anon,authenticated,powersync_role,service_role;

-- Preserve the existing matcher, shortlist, ambiguity threshold and safety
-- checks: add only a further independent source of geographic corroboration.
do $migration$
declare d text; needle text:=
  'or p_region is not null and private.drinking_window_place_contains(p_region,r.region_id))) supported,';
begin
  select pg_get_functiondef('private.common_library_product_candidates(text,text,integer,text,uuid,uuid,uuid)'::regprocedure) into d;
  if (length(d)-length(replace(d,needle,'')))/length(needle)<>1 then
    raise exception 'Product candidate matcher changed; refusing unsafe rewrite';
  end if;
  d:=replace(d,needle,
    'or p_region is not null and private.drinking_window_place_contains(p_region,r.region_id)))'
    ||' or case when (p_region is not null or p_appellation is not null) and exists('
    ||'select 1 from private.common_library_profile_canonical_intake intake '
    ||'where intake.identity_kind=''product'' and intake.canonical_id=c.product_id) '
    ||'then private.common_library_profile_place_support(c.product_id,p_region,p_appellation,p_color) '
    ||'else false end supported,');
  execute d;
end;
$migration$;

-- Cache invalidation follows changes to the existing global association and
-- authorization, while the existing household invalidation remains separate.
create trigger common_library_cache_invalidation
  after insert or update or delete or truncate on private.common_library_profile_canonical_intake
  for each statement execute function private.invalidate_common_library_cache();
create trigger common_library_cache_invalidation
  after insert or update or delete or truncate on private.common_library_owned_editorial_profiles
  for each statement execute function private.invalidate_common_library_cache();
create trigger common_library_cache_invalidation
  after insert or update or delete or truncate on private.common_library_profile_identity_decisions
  for each statement execute function private.invalidate_common_library_cache();
create trigger common_library_cache_invalidation
  after insert or update or delete or truncate on private.drinking_window_profile_identity_batches
  for each statement execute function private.invalidate_common_library_cache();

commit;
