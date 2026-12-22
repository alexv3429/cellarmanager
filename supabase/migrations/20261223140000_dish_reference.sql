-- A dish identity is distinct from a wine, a translation, a source assertion
-- and a scoring profile. Only explicitly verified mappings join these layers.
begin;
create table private.dish_reference_identities (
 id uuid primary key default gen_random_uuid(),
 names jsonb not null check(jsonb_typeof(names)='object'),
 profile_key text,
 status text not null default 'active' check(status in ('active','withdrawn')),
 created_at timestamptz not null default now()
);
create unique index dish_reference_profile_key on private.dish_reference_identities(profile_key)
 where profile_key is not null and status='active';
create table private.dish_reference_aliases (
 id uuid primary key default gen_random_uuid(),
 dish_id uuid not null references private.dish_reference_identities(id),
 language text not null check(language in ('en','fr')),
 alias text not null check(length(btrim(alias)) between 2 and 200),
 verified boolean not null default false,
 display_allowed boolean not null default false,
 cross_household_reuse_allowed boolean not null default false,
 valid_until timestamptz,
 reviewed_by uuid,
 review_basis text,
 rights_basis text,
 check(not verified or (reviewed_by is not null and length(btrim(coalesce(review_basis,''))) between 10 and 1000)),
 check(not (display_allowed or cross_household_reuse_allowed) or length(btrim(coalesce(rights_basis,''))) between 10 and 1000),
 unique(dish_id,language,alias)
);
-- A reference mapping is a verified assertion about an individual structured
-- source item, never a guess based on an equal label or local key. Source keys
-- identify the exact admitted claim or archived exchange and item index.
create table private.dish_reference_mappings (
 source_kind text not null check(source_kind in ('document','archive')),
 source_ref text not null,
 profile_index integer not null check(profile_index>=0),
 item_index integer not null check(item_index>=0),
 dish_id uuid references private.dish_reference_identities(id),
 resolution text not null default 'precise' check(resolution in ('precise','ambiguous')),
 first_vintage integer,
 last_vintage integer,
 format_ml integer,
 wine_color text,
 primary key(source_kind,source_ref,profile_index,item_index),
 check ((resolution='precise' and dish_id is not null) or (resolution='ambiguous' and dish_id is null)),
 check(first_vintage is null or last_vintage is null or first_vintage<=last_vintage),
 check(format_ml is null or format_ml>0),
 check(wine_color is null or wine_color in ('red','white','rose','orange'))
);
revoke all on private.dish_reference_identities,private.dish_reference_aliases,private.dish_reference_mappings
 from public,anon,authenticated,powersync_role,service_role;

-- A claim can be shared by multiple document grants. Its version alone does
-- not identify which exact source-item mapping is still authorized. Bind both
-- cached recommendations and the mounted library session to effective grants
-- and their claim authorizations, including expiry and narrowing.
create or replace function private.library_generation(p_household_id uuid) returns text
language sql stable set search_path='' as $$
 select md5(concat_ws('|',
   (select string_agg(c.version,',' order by c.claim_id) from private.library_admitted_claims(p_household_id) c),
   (select string_agg(document_sha256,',' order by exchange_id) from private.common_library_owned_editorial_profiles),
   (select max(d.id) from private.common_library_profile_identity_decisions d
     join private.common_library_owned_editorial_profiles o on o.exchange_id=d.exchange_id),
   (select max(b.created_at) from private.drinking_window_profile_identity_batches b
     join private.common_library_owned_editorial_profiles o on o.exchange_id=b.exchange_id),
   (select concat(count(*),max(decided_at)) from private.household_wine_identity_decisions where household_id=p_household_id),
   (select jsonb_agg(jsonb_build_array(g.id,g.digest,g.kinds,g.verified_sources,g.prepared_at,
      (select jsonb_agg(ca.claim_id order by ca.claim_id) from private.library_claim_authorizations ca where ca.grant_id=g.id))
      order by g.id)::text from private.library_effective_grants(p_household_id) g),
   (select jsonb_agg(jsonb_build_array(a.id,a.verified,a.display_allowed,a.cross_household_reuse_allowed,
      (a.valid_until is null or a.valid_until>statement_timestamp())) order by a.id)::text from private.dish_reference_aliases a)))
$$;

-- Only globally displayable and reusable aliases enter search or matching.
-- An identity review alone does not grant rights to publish the alias text.
create function private.dish_alias_usable(a private.dish_reference_aliases) returns boolean
language sql stable set search_path='' as $$
 select a.verified and a.display_allowed and a.cross_household_reuse_allowed
  and (a.valid_until is null or a.valid_until>statement_timestamp())
$$;
revoke all on function private.dish_alias_usable(private.dish_reference_aliases) from public,anon,authenticated,powersync_role,service_role;

-- A mounted client must stop using restricted source text at the earliest
-- known expiry even if its next refresh fails. Include the UTC policy-day
-- boundary because reviewed enrichment source rights are date based.
create function private.dish_authorization_deadline(p_household uuid) returns timestamptz
language sql stable security definer set search_path='' as $$
 select min(deadline) from (
  select a.valid_until deadline from private.dish_reference_aliases a
   where private.dish_alias_usable(a) and a.valid_until is not null
  union all
  select r.valid_until from private.library_effective_grants(p_household) g
   join private.library_editor_rules r on r.id=g.rule_id where r.valid_until>statement_timestamp()
  union all
  select ((statement_timestamp() at time zone 'UTC')::date + 1)::timestamp at time zone 'UTC'
 ) deadlines
$$;
revoke all on function private.dish_authorization_deadline(uuid) from public,anon,authenticated,powersync_role,service_role;
do $session_patch$
declare original text:=pg_get_functiondef('public.library_session(uuid,text)'::regprocedure); body text;
begin
 body:=replace(original, $old$return jsonb_build_object('version',gen);$old$,
  $new$return jsonb_build_object('version',gen,'source_deadline',private.dish_authorization_deadline(p_household_id),
    'server_time',statement_timestamp());$new$);
 body:=replace(body, $old$'pairing_version',pairing_version,'identity_tokens',identity_tokens);$old$,
  $new$'pairing_version',pairing_version,'identity_tokens',identity_tokens,
    'source_deadline',private.dish_authorization_deadline(p_household_id),'server_time',statement_timestamp());$new$);
 if body=original or (length(body)-length(replace(body,'''source_deadline''','')))/length('''source_deadline''')<>2 then
  raise exception 'Unexpected library authorization session'; end if;
 execute body;
end;
$session_patch$;

-- Normalize only typographic variants of an explicitly reviewed alias.
-- Punctuation such as '+' and '/' can express different preparations.
create function private.dish_alias_key(p_value text) returns text
language sql immutable set search_path='' as $$
 select pg_catalog.btrim(pg_catalog.regexp_replace(pg_catalog.lower(
  extensions.unaccent('extensions.unaccent'::pg_catalog.regdictionary,coalesce(p_value,''))),
  '[[:space:]_-]+',' ','g'))
$$;
revoke all on function private.dish_alias_key(text) from public,anon,authenticated,powersync_role,service_role;

create function private.dish_identity_for_item(p_kind text,p_ref text,p_profile integer,p_item integer,p_key text,p_language text) returns uuid
language sql stable security definer set search_path='' as $$
 with explicit as materialized (
  select m.resolution,m.dish_id from private.dish_reference_mappings m
   where m.source_kind=p_kind and m.source_ref=p_ref and m.profile_index=p_profile and m.item_index=p_item
 ), reviewed as materialized (
  select distinct a.dish_id from private.dish_reference_aliases a join private.dish_reference_identities i on i.id=a.dish_id and i.status='active'
   where private.dish_alias_usable(a) and lower(p_language) ~ '^(en|fr)([-_][a-z0-9]{2,8})*$'
    and a.language=split_part(replace(lower(p_language),'_','-'),'-',1)
    and private.dish_alias_key(p_key) ~ '[[:alnum:]]'
    and private.dish_alias_key(a.alias)=private.dish_alias_key(p_key)
 ), resolved as (select count(*) n,(array_agg(dish_id order by dish_id))[1] id from reviewed)
 select case
  when exists(select 1 from explicit where resolution='ambiguous') then null
  when exists(select 1 from explicit) then (select i.id from explicit e
    join private.dish_reference_identities i on i.id=e.dish_id and i.status='active')
  when resolved.n=1 then resolved.id
  when resolved.n>1 then null
  else private.enrichment_seed_uuid('dish-contribution:'||p_kind||':'||p_ref||':'||p_profile::text||':'||p_item::text) end
 from resolved
$$;
revoke all on function private.dish_identity_for_item(text,text,integer,integer,text,text) from public,anon,authenticated,powersync_role,service_role;

-- Only already admitted claims are considered. Individual dish sources were
-- verified at preparation, and remain within the current recipient grant.
-- Unknown scopes and ambiguous structures remain contextual data, not links.
create function private.current_document_dish_items(p_household uuid)
returns table(dish_id uuid,source_kind text,source_ref text,profile_index integer,item_index integer,
 product_id uuid,format_ml integer,wine_color text,first_vintage integer,last_vintage integer,
 raw_key text,strength text,rationale text,language text,sources jsonb,version text)
language sql stable security definer set search_path='' as $$
 with claims as materialized (
  select c.* from private.library_admitted_claims(p_household) c
  where c.kind='fact' and c.product_id is not null and c.payload->>'kind'='pairing'
   and c.payload->>'scope' in ('cuvee','cuvee_general_not_exact_release','style_de_cuvee','cuvee_typical_style_not_vintage_specific',
     'style_de_cuvee_non_millesime','general_cuvee_not_release','style général; accords éditoriaux',
     'style de cuvée','cuvee_style_not_vintage_specific')
   and jsonb_typeof(c.payload->'pairings')='array'
 ), items as (
  select c.*,x.value item from claims c cross join lateral jsonb_array_elements(c.payload->'pairings') x(value)
 ), origin_candidates as (
  select distinct c.*,d.digest,d.document->>'language' doc_language,
   (select min(t.payload->>'color') from private.library_admitted_claims(p_household) t
     join private.library_claim_authorizations ta on ta.claim_id=t.claim_id and ta.grant_id=g.id
     where t.product_id=c.product_id and t.kind in ('product','traits') and t.vintage is null and t.release_id is null
       and (t.format_ml is null or t.format_ml=c.format_ml) and t.payload->>'color' in ('red','white','rose','orange')
     having count(distinct t.payload->>'color')=1) doc_color,
   (profile.ordinality-1)::integer profile_idx,(raw.ordinality-1)::integer item_idx
  from items c join private.library_claim_authorizations ca on ca.claim_id=c.claim_id
  join private.library_effective_grants(p_household) g on g.id=ca.grant_id and g.prepared_at is not null
  join private.library_documents d on d.digest=g.digest
  cross join lateral jsonb_array_elements(d.document->'pairing_profiles') with ordinality profile(value,ordinality)
  cross join lateral jsonb_array_elements(profile.value->'pairings') with ordinality raw(value,ordinality)
  where raw.value=c.item and c.payload-array['kind','pairings']=profile.value-array['cuvee_id','source_ids','pairings']
   and (select count(*) from jsonb_array_elements(profile.value->'pairings') z where z=c.item)=1
   and c.payload->'pairings'=(select coalesce(jsonb_agg(z.value order by z.ordinality)
      filter(where private.library_verified_sources(d.document,z.value->'source_ids',g.verified_sources) is not null),'[]'::jsonb)
      from jsonb_array_elements(profile.value->'pairings') with ordinality z(value,ordinality))
   and c.sources=private.library_verified_sources(d.document,profile.value->'source_ids'||coalesce((
      select jsonb_agg(ref.value) from jsonb_array_elements(profile.value->'pairings') z(value)
      cross join lateral jsonb_array_elements(z.value->'source_ids') ref(value)
      where private.library_verified_sources(d.document,z.value->'source_ids',g.verified_sources) is not null),'[]'::jsonb),g.verified_sources)
   and (select count(*) from jsonb_array_elements(d.document->'cuvees') cv where cv->>'id'=profile.value->>'cuvee_id')=1
   and exists(select 1 from jsonb_array_elements(d.document->'cuvees') cv
     join private.library_admitted_claims(p_household) product on product.kind='product' and product.product_id=c.product_id
      and product.payload=cv-array['id','source_ids','identity_status','vintage_existence_policy','identity_note',
        'style_summary','site_description','grape','traits']
     join private.library_claim_authorizations product_auth on product_auth.claim_id=product.claim_id and product_auth.grant_id=g.id
     where cv->>'id'=profile.value->>'cuvee_id')
 ), origins as (
  select c.*,count(*) over(partition by c.claim_id,c.digest,c.item) origin_count from origin_candidates c
 )
 select private.dish_identity_for_item('document',c.digest,c.profile_idx,c.item_idx,c.item->>'dish_key',c.doc_language),'document'::text,c.digest,c.profile_idx,c.item_idx,
  c.product_id,coalesce(m.format_ml,c.format_ml),coalesce(m.wine_color,c.doc_color),m.first_vintage,m.last_vintage,
  c.item->>'dish_key',c.item->>'strength',c.item->>'rationale',c.doc_language,
  coalesce((select jsonb_agg(s.value order by s.value->>'url') from jsonb_array_elements(c.sources) s
   where c.item->'source_ids' ? (s.value->>'id')),'[]'::jsonb),c.version
 from origins c left join private.dish_reference_mappings m on m.source_kind='document' and m.source_ref=c.digest
  and m.profile_index=c.profile_idx and m.item_index=c.item_idx
 left join private.dish_reference_identities mi on mi.id=m.dish_id
 where length(btrim(coalesce(c.item->>'dish_key',''))) between 2 and 200
  and c.item->>'strength' in ('strong','medium','possible','avoid')
  and length(btrim(coalesce(c.item->>'rationale',''))) between 1 and 2000
  and jsonb_typeof(c.item->'source_ids')='array' and jsonb_array_length(c.item->'source_ids')>0
  and not exists(select 1 from jsonb_array_elements_text(c.item->'source_ids') sid
    where not exists(select 1 from jsonb_array_elements(c.sources) s where s->>'id'=sid))
  and (m.format_ml is null or c.format_ml is null or m.format_ml=c.format_ml)
  and (m.wine_color is null or c.doc_color is null or m.wine_color=c.doc_color)
  and c.origin_count=1
  and (m.dish_id is null or mi.status='active')
$$;
revoke all on function private.current_document_dish_items(uuid) from public,anon,authenticated,powersync_role,service_role;

-- Recover only exact archived structured items behind a still-valid owned
-- editorial share. Prose is never parsed into dishes; source URLs are not
-- inferred to be redistributable merely because the owner shared an estimate.
create function private.current_archived_dish_items(p_household uuid)
returns table(dish_id uuid,source_kind text,source_ref text,profile_index integer,item_index integer,
 product_id uuid,format_ml integer,wine_color text,first_vintage integer,last_vintage integer,
 raw_key text,strength text,rationale text,language text,sources jsonb,version text)
language sql stable security definer set search_path='' as $$
 with eligible as materialized (
  select distinct e.id exchange_id,e.document,e.document_sha256,e.profile_name,l.item_index profile_idx,r.id revision_id,
    r.wine_entity_id product_id,r.wine_color,r.first_vintage_year,r.last_vintage_year,n.pairing_text,
    e.document->'pairing_profiles'->l.item_index profile
  from private.common_library_cuvee_guidance_imports l
  join private.drinking_window_profile_exchanges e on e.id=l.exchange_id
  join private.common_library_owned_editorial_profiles own on own.exchange_id=e.id and own.document_sha256=e.document_sha256
  join public.common_library_fact_revisions r on r.id=l.revision_id and r.subject_kind='product'
  join public.wine_reference_products product on product.id=r.wine_entity_id
  join public.common_library_narrative_facts n on n.revision_id=r.id
  join private.common_library_editorial_shares share on share.revision_id=r.id and share.exchange_id=e.id
   and share.content_sha256=private.common_library_fact_review_fingerprint(r.id)
  where l.category='pairing' and r.review_status<>'rejected' and r.assertion_origin in ('editorial_estimate','recommendation')
   and not exists(select 1 from public.common_library_fact_revisions newer
    join private.common_library_editorial_shares ns on ns.revision_id=newer.id
      and ns.content_sha256=private.common_library_fact_review_fingerprint(newer.id)
    where newer.predecessor_id=r.id and newer.review_status<>'rejected')
   and private.library_intake_current(e.id,e.document->'pairing_profiles'->l.item_index->>'cuvee_id',
      product.producer_id,r.wine_entity_id)
   and not exists(select 1 from public.wine_reference_supersessions supersession where supersession.predecessor_entity_id=r.wine_entity_id)
 ), exact as (
  select e.*,cuvee.value cuvee from eligible e
  cross join lateral jsonb_array_elements(e.document->'cuvees') cuvee(value)
  where cuvee.value->>'id'=e.profile->>'cuvee_id'
   and (select count(*) from jsonb_array_elements(e.document->'cuvees') c where c->>'id'=e.profile->>'cuvee_id')=1
   and jsonb_typeof(e.profile->'pairings')='array'
   and e.profile->>'scope' in ('cuvee_general_not_exact_release','style_de_cuvee','cuvee_typical_style_not_vintage_specific',
     'style_de_cuvee_non_millesime','general_cuvee_not_release','style général; accords éditoriaux',
     'style de cuvée','cuvee_style_not_vintage_specific')
   and e.pairing_text=(select string_agg(replace(btrim(x.value->>'dish_key'),'_',' ')||case
     when nullif(btrim(x.value->>'rationale'),'') is null then '' else ' : '||btrim(x.value->>'rationale') end,
     ' ; ' order by x.ordinality) from jsonb_array_elements(e.profile->'pairings') with ordinality x(value,ordinality)
     where length(btrim(coalesce(x.value->>'dish_key',''))) between 2 and 100 and length(coalesce(x.value->>'rationale',''))<=500)
 ), items as (
  select e.*,x.value item,(x.ordinality-1)::integer item_idx from exact e
   cross join lateral jsonb_array_elements(e.profile->'pairings') with ordinality x(value,ordinality)
 )
 select private.dish_identity_for_item('archive',c.exchange_id::text,c.profile_idx,c.item_idx,c.item->>'dish_key',c.document->>'language'),
  'archive'::text,c.exchange_id::text,c.profile_idx,c.item_idx,c.product_id,
  coalesce(m.format_ml,nullif(c.cuvee->>'format_constraint_ml','')::integer),coalesce(m.wine_color,c.wine_color),
  coalesce(m.first_vintage,c.first_vintage_year),coalesce(m.last_vintage,c.last_vintage_year),
  c.item->>'dish_key',c.item->>'strength',c.item->>'rationale',c.document->>'language',
  jsonb_build_array(jsonb_build_object('name','Owned editorial profile: '||c.profile_name||' · '||left(c.document_sha256,12),
    'url',null,'role','context','reuse_right','owned_editorial')),
  c.document_sha256||':'||c.revision_id::text
 from items c left join private.dish_reference_mappings m on m.source_kind='archive' and m.source_ref=c.exchange_id::text
  and m.profile_index=c.profile_idx and m.item_index=c.item_idx
 left join private.dish_reference_identities mi on mi.id=m.dish_id
 where length(btrim(coalesce(c.item->>'dish_key',''))) between 2 and 100
  and c.item->>'strength' in ('strong','medium','possible','avoid')
  and length(btrim(coalesce(c.item->>'rationale','')))>=1 and length(coalesce(c.item->>'rationale',''))<=500
  and jsonb_typeof(c.item->'source_ids')='array' and jsonb_array_length(c.item->'source_ids')>0
  and not exists(select 1 from jsonb_array_elements_text(c.item->'source_ids') ref where not (c.profile->'source_ids' ? ref))
  and (m.format_ml is null or c.cuvee->>'format_constraint_ml' is null or m.format_ml=(c.cuvee->>'format_constraint_ml')::integer)
  and (m.wine_color is null or c.wine_color is null or m.wine_color=c.wine_color)
  and (m.first_vintage is null or c.first_vintage_year is null or m.first_vintage>=c.first_vintage_year)
  and (m.last_vintage is null or c.last_vintage_year is null or m.last_vintage<=c.last_vintage_year)
  and (m.dish_id is null or mi.status='active')
$$;
revoke all on function private.current_archived_dish_items(uuid) from public,anon,authenticated,powersync_role,service_role;

create function private.current_dish_items(p_household uuid)
returns table(dish_id uuid,source_kind text,source_ref text,profile_index integer,item_index integer,
 product_id uuid,format_ml integer,wine_color text,first_vintage integer,last_vintage integer,
 raw_key text,strength text,rationale text,language text,sources jsonb,version text)
language sql stable security definer set search_path='' as $$
 select * from private.current_document_dish_items(p_household)
 union all select * from private.current_archived_dish_items(p_household)
$$;
revoke all on function private.current_dish_items(uuid) from public,anon,authenticated,powersync_role,service_role;

-- Both the ranking and documentary calls compare this same household/member
-- input generation. Only wine-profile and maturity inputs are included: meal
-- projections produced by a comparison must not invalidate that comparison.
create or replace function private.pairing_evidence_generation(p_household uuid,p_member uuid) returns text
language sql stable security definer set search_path='' as $$
 select md5(jsonb_build_array(private.library_generation(p_household),private.library_advice_day(),
  (select generation from private.common_library_cache_generation where singleton),
  (select generation from private.common_library_household_generation where household_id=p_household),
  (select jsonb_agg(to_jsonb(p) order by p.dish_key) from public.wine_pairing_preferences p
    where p.household_id=p_household and p.user_id=p_member),
  (select jsonb_agg(jsonb_build_array(f.projection_id,f.verdict,f.updated_at) order by f.projection_id)
    from public.wine_enrichment_projection_feedback f where f.household_id=p_household and f.reviewed_by=p_member),
  (select to_jsonb(c) from private.member_maturity_calibrations c where c.user_id=p_member),
  (select jsonb_agg(to_jsonb(o) order by o.wine_id) from public.wine_maturity_overrides o where o.household_id=p_household),
  (select jsonb_agg(to_jsonb(r) order by r.id) from private.household_producer_window_rules r where r.household_id=p_household),
  (select jsonb_agg(jsonb_build_array(w.id,private.wine_edit_token(w.id)) order by w.id)
    from public.wines w where w.household_id=p_household and w.merged_into_wine_id is null),
  (select jsonb_agg(jsonb_build_array(p.id,p.wine_id,p.projection_type,p.knowledge_version_id,p.status,p.recommendation,
    p.confidence,p.specificity,p.valid_until,(p.valid_until is null or p.valid_until>statement_timestamp()),
    case when p.projection_type='maturity' then private.maturity_projection_applicable(p.id,w)
      else private.pairing_profile_applicable(p.id) end) order by p.id)
    from public.wine_enrichment_projections p join public.wines w on w.id=p.wine_id and w.household_id=p.household_id
    where p.household_id=p_household and p.status='current'
    and (p.projection_type='maturity' or (p.projection_type='pairing' and p.context_key='wine-profile'))),
  (select jsonb_agg(to_jsonb(i) order by i.projection_id)
    from private.maturity_projection_inputs i join public.wine_enrichment_projections p on p.id=i.projection_id
    where p.household_id=p_household and p.status='current'
    and (p.projection_type='maturity' or (p.projection_type='pairing' and p.context_key='wine-profile'))),
  (select jsonb_agg(to_jsonb(i) order by i.projection_id)
    from private.pairing_profile_sources i join public.wine_enrichment_projections p on p.id=i.projection_id
    where p.household_id=p_household and p.status='current'),
  (select jsonb_agg(to_jsonb(i) order by i.projection_id,i.profile_id)
    from public.wine_enrichment_projection_profiles i join public.wine_enrichment_projections p on p.id=i.projection_id
    where p.household_id=p_household and p.status='current'
    and (p.projection_type='maturity' or (p.projection_type='pairing' and p.context_key='wine-profile'))))::text)
$$;

-- Response consistency includes live stock and runtime switches, which are
-- deliberately excluded from persisted meal-projection lineage.
create function private.pairing_response_generation(p_household uuid,p_member uuid) returns text
language sql stable security definer set search_path='' as $$
 select md5(jsonb_build_array(private.pairing_evidence_generation(p_household,p_member),
  (select jsonb_agg(k.id order by k.id) from public.enrichment_knowledge_versions k where k.status='active'),
  (select to_jsonb(s) from private.drinking_window_runtime_switch s where s.singleton),
  (select jsonb_agg(jsonb_build_array(d.wine_id,d.capability,d.demand_status,
    case when d.demand_status in ('not-found','needs-review','failed') then d.last_error_code end) order by d.wine_id,d.capability)
    from public.enrichment_demands d where d.household_id=p_household and d.capability in ('maturity','pairing-profile')),
  (select jsonb_agg(to_jsonb(i) order by i.wine_id,i.kind) from private.wine_override_identity i where i.household_id=p_household),
  (select jsonb_agg(to_jsonb(c) order by c.id) from public.cellars c where c.household_id=p_household),
  (select jsonb_agg(to_jsonb(l) order by l.id) from public.locations l where l.household_id=p_household),
  (select jsonb_agg(jsonb_build_array(h.wine_id,h.location_id,h.quantity,h.held_quantity,h.revision) order by h.wine_id,h.location_id)
    from public.holdings h where h.household_id=p_household and (h.quantity>0 or h.held_quantity>0)),
  (select jsonb_agg(jsonb_build_array(a.wine_id,a.kind,a.source_location_id,a.destination_location_id,a.quantity,a.revision) order by a.id)
    from public.bottle_allocations a where a.household_id=p_household and a.quantity>0),
  (select jsonb_agg(jsonb_build_array(b.wine_id,b.location_id,b.quantity,b.revision) order by b.wine_id,b.location_id)
    from private.available_bottles b where b.household_id=p_household))::text)
$$;
revoke all on function private.pairing_response_generation(uuid,uuid) from public,anon,authenticated,powersync_role,service_role;

-- All ingredients are already authorized before grouping or counting. A
-- scoring profile and an editorial assertion can share an identity only via a
-- verified mapping; equal display strings never perform that association.
create function public.get_pairing_dish_references(p_household_id uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
 perform private.require_household_member(p_household_id);
 with scored as materialized (
  select x.value profile,coalesce(i.id,private.enrichment_seed_uuid('dish-profile:'||(x.value->>'key'))) id
  from jsonb_array_elements(public.get_pairing_dish_profiles(p_household_id)) x(value)
  left join private.dish_reference_identities i on i.profile_key=x.value->>'key' and i.status='active'
 ), items as materialized (select * from private.current_dish_items(p_household_id)),
 ids as (select id from scored union select dish_id from items where dish_id is not null), rows as (
  select ids.id,i.names,scored.profile,
   (select jsonb_agg(distinct jsonb_build_object('language',a.language,'text',a.alias) order by jsonb_build_object('language',a.language,'text',a.alias))
    from private.dish_reference_aliases a where a.dish_id=ids.id and private.dish_alias_usable(a)) aliases,
   (select jsonb_agg(distinct jsonb_build_object('language',x.language,'text',replace(x.raw_key,'_',' '))
      order by jsonb_build_object('language',x.language,'text',replace(x.raw_key,'_',' '))) from items x where x.dish_id=ids.id) source_names,
   exists(select 1 from items x where x.dish_id=ids.id) has_editorial
  from ids left join private.dish_reference_identities i on i.id=ids.id and i.status='active'
  left join scored on scored.id=ids.id
 )
 select coalesce(jsonb_agg(jsonb_build_object('id',id,'names',coalesce(names,'{}'::jsonb),
  'profile',profile,'aliases',coalesce(aliases,'[]'::jsonb),'source_names',coalesce(source_names,'[]'::jsonb),
  'has_editorial',has_editorial) order by id),'[]'::jsonb) into result from rows;
 return result;
end $$;
revoke all on function public.get_pairing_dish_references(uuid) from public,anon,powersync_role,service_role;
grant execute on function public.get_pairing_dish_references(uuid) to authenticated;

-- Keep an applicable editorial relationship visible even when no scoring
-- profile exists. The caller gets only evidence authorized for this household.
create function public.get_wine_dish_references(p_wine uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare w public.wines%rowtype; product uuid; legacy_product uuid; color text; effective_year integer; result jsonb; profile_keys text[];
begin
 select * into w from public.wines where id=p_wine and merged_into_wine_id is null;
 if not found or auth.uid() is null or not exists(select 1 from public.household_members m
   where m.household_id=w.household_id and m.user_id=auth.uid()) then
  raise exception using errcode='42501',message='Wine is not accessible';
 end if;
 product:=private.library_linked_product(w.id);
 -- An older identity reader may help recover archived shares only if the
 -- current library has not deliberately rejected, deferred or contradicted
 -- the wine. Never bypass a refused explicit link or variant.
 if product is null and w.wine_reference_id is null
   and not exists(select 1 from private.library_deferred_wines d where d.wine_id=w.id)
   and not exists(select 1 from private.household_wine_identity_decisions d where d.wine_id=w.id and d.action='remove')
   and not exists(select 1 from public.wine_reference_match_decisions d where d.wine_id=w.id and d.decision='rejected'
     and d.source_fingerprint=private.wine_reference_source_fingerprint(w)) then
  legacy_product:=nullif(public.get_wine_editorial_identity(w.id)->>'product_id','')::uuid;
  if legacy_product is not null and private.library_variant_matches(w,legacy_product)
    and not exists(select 1 from public.wine_reference_supersessions s where s.predecessor_entity_id=legacy_product)
    and not exists(select 1 from public.wine_reference_products p where p.id=legacy_product
      and p.canonical_name='restricted:'||p.id and not exists(select 1 from private.library_admitted_claims(w.household_id) c
        where c.kind='product' and c.product_id=legacy_product))
    and not exists(select 1 from private.library_admitted_claims(w.household_id) c where c.kind='product' and c.product_id=legacy_product
      having count(*)>0 and not bool_or(private.library_compatible(w,c.payload||jsonb_build_object('area',c.payload->'region','status','produced')))) then
   product:=legacy_product;
  end if;
 end if;
 select coalesce(array_agg(value->>'key'),'{}'::text[]) into profile_keys
  from jsonb_array_elements(public.get_pairing_dish_profiles(w.household_id));
 color:=case when w.color in ('red','white','rose','orange') then w.color else private.library_wine_traits(w.id)->>'color' end;
 effective_year:=coalesce(w.vintage,case when private.library_wine_traits(w.id)->>'vintage' ~ '^[0-9]{4}$'
  then (private.library_wine_traits(w.id)->>'vintage')::integer end);
 with matches as materialized (
  select distinct x.dish_id,x.raw_key,x.language,x.strength,x.rationale,x.sources,x.source_kind,
   x.format_ml,x.wine_color,x.first_vintage,x.last_vintage from private.current_dish_items(w.household_id) x
  where x.product_id=product and x.wine_color is not null and x.wine_color=color
   and (x.format_ml is null or x.format_ml=w.format_ml)
   and (x.first_vintage is null or effective_year>=x.first_vintage)
   and (x.last_vintage is null or effective_year<=x.last_vintage)
 ), grouped as (
  select dish_id,case when dish_id is null then raw_key end unresolved_key,
   bool_or(strength='avoid') avoids,bool_or(strength<>'avoid') supports,
   jsonb_agg(distinct jsonb_build_object('strength',strength,'reason',rationale,'language',language,'sources',sources,
     'scope',jsonb_build_object('kind',source_kind,'subject',case when source_kind='archive' then 'product' else 'cuvee' end,
       'format_ml',format_ml,'wine_color',wine_color,
       'first_vintage',first_vintage,'last_vintage',last_vintage))) evidence,
   jsonb_agg(distinct jsonb_build_object('language',language,'text',replace(raw_key,'_',' '))) source_names
  from matches group by dish_id,case when dish_id is null then raw_key end
 )
 select coalesce(jsonb_agg(jsonb_build_object('id',g.dish_id,'names',coalesce(i.names,'{}'::jsonb),
   'source_names',g.source_names,'wine_identity',private.wine_identity_snapshot(w),'wine_edit_token',private.wine_edit_token(w.id),
   'profile_key',case when i.profile_key=any(profile_keys) then i.profile_key end,
   'polarity',case when g.dish_id is null then 'unresolved' when avoids and supports then 'conflict' when avoids then 'avoid' else 'positive' end,
   'evidence',g.evidence) order by g.dish_id),'[]'::jsonb) into result
 from grouped g left join private.dish_reference_identities i on i.id=g.dish_id and i.status='active';
 return result;
end $$;
revoke all on function public.get_wine_dish_references(uuid) from public,anon,powersync_role,service_role;
grant execute on function public.get_wine_dish_references(uuid) to authenticated;

-- Match the existing scoring route's orthogonal color, bubbles, sweetness
-- and fortification filters; a sweet wine is not inferred to be liquoreux.
create function private.dish_wine_matches_colors(w public.wines,p_colors text[]) returns boolean
language sql stable security definer set search_path='' as $$
 select coalesce(cardinality(p_colors),0)=0 or coalesce(t.value->>'color',private.canonical_enrichment_wine_color(w.color))=any(p_colors)
  or ('sparkling'=any(p_colors) and t.value->'sparkling'='true'::jsonb)
  or ('fortified'=any(p_colors) and t.value->>'fortification' in ('fortified','muted'))
  or ('sweet'=any(p_colors) and t.value->>'sweetness' in ('medium-sweet','sweet','liquoreux'))
 from (select private.library_wine_traits(w.id) value) t
$$;
revoke all on function private.dish_wine_matches_colors(public.wines,text[]) from public,anon,authenticated,powersync_role,service_role;

-- Reuse the same effective structural ingredients as the scoring route to
-- distinguish an unassessed wine from a scored result. No score is invented.
create function private.dish_wine_profile_complete(w public.wines) returns boolean
language sql stable security definer set search_path='' as $$
 select private.common_library_pairing_traits_complete(private.library_scoring_traits(
  private.common_library_effective_pairing_traits(w.id,coalesce((select p.recommendation->'traits'
   from public.wine_enrichment_projections p where p.household_id=w.household_id and p.wine_id=w.id
    and p.projection_type='pairing' and p.context_key='wine-profile' and p.status='current'
    and private.pairing_profile_applicable(p.id) order by p.created_at desc limit 1),'{}'::jsonb)),
  characteristics.value,private.library_structure_for(w.id,private.library_structures(w.household_id),characteristics.value)))
 from (select private.library_wine_traits(w.id) value) characteristics
$$;
revoke all on function private.dish_wine_profile_complete(public.wines) from public,anon,authenticated,powersync_role,service_role;

-- A documentary suggestion is a separate, unscored relationship. Candidate
-- wines are restricted to free stock in selected active cellars before any
-- limiting; the optional origin only supplies an explanation, never a boost.
create function public.get_dish_editorial_suggestions(p_household_id uuid,p_dish_id uuid,
 p_cellar_ids uuid[] default null,p_colors text[] default null,p_origin_wine uuid default null,p_limit integer default 3)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb; warnings jsonb; total integer; origin_reason text; origin_polarity text; origin public.wines%rowtype; profile_key text;
 origin_local integer; origin_elsewhere integer; source_generation text;
begin
 perform private.require_household_member(p_household_id);
 source_generation:=private.pairing_response_generation(p_household_id,auth.uid());
 if p_dish_id is null or p_limit is null or p_limit<1 or
   (p_cellar_ids is not null and (array_position(p_cellar_ids,null) is not null or exists(
     select 1 from unnest(p_cellar_ids) selected(id) where not exists(select 1 from public.cellars c
      where c.id=selected.id and c.household_id=p_household_id and c.is_active)))) or
   (p_colors is not null and (array_position(p_colors,null) is not null or exists(
     select 1 from unnest(p_colors) color where color not in ('red','white','rose','sparkling','sweet','fortified','other')))) then
  raise exception using errcode='22023',message='Choose valid pairing filters';
 end if;
 if not exists(select 1 from private.current_dish_items(p_household_id) item where item.dish_id=p_dish_id) then
  raise exception using errcode='22023',message='Unknown pairing preparation';
 end if;
 -- A scoring profile must go through the ordinary comparison engine; an
 -- editorial mention never adds points or substitutes for missing attributes.
 select i.profile_key into profile_key from private.dish_reference_identities i
  where i.id=p_dish_id and i.status='active' and exists(
   select 1 from jsonb_array_elements(public.get_pairing_dish_profiles(p_household_id)) x where x->>'key'=i.profile_key);
 with scoped as materialized (
  select b.wine_id,sum(b.quantity)::integer quantity from private.available_bottles b
   join public.locations l on l.household_id=b.household_id and l.id=b.location_id
   where b.household_id=p_household_id and (p_cellar_ids is null or l.cellar_id=any(p_cellar_ids))
   group by b.wine_id
 ), eligible as materialized (
  select w.*,scoped.quantity,dish.value as evidence from scoped join public.wines w on w.id=scoped.wine_id and w.household_id=p_household_id
   cross join lateral jsonb_array_elements(public.get_wine_dish_references(w.id)) dish(value)
   where w.merged_into_wine_id is null and dish.value->>'id'=p_dish_id::text and dish.value->>'polarity'='positive'
    and private.dish_wine_matches_colors(w,p_colors)
    and (profile_key is null or not private.dish_wine_profile_complete(w))
 ), rows as (
  select e.*,row_number() over(order by lower(e.producer),lower(e.cuvee),e.vintage nulls last,e.id) position from eligible e
 )
 select (select count(*)::integer from rows),coalesce((select jsonb_agg(jsonb_build_object(
  'wine_id',r.id,'producer',r.producer,'cuvee',r.cuvee,'vintage',r.vintage,'color',r.color,'format_ml',r.format_ml,
  'appellation',r.appellation,'area',r.area,
  'quantity',r.quantity,'score',null,'evidence',r.evidence->'evidence',
  'maturity',public.get_wine_maturity(r.id)->'effective_maturity',
  'locations',(select coalesce(jsonb_agg(jsonb_build_object('location_id',l.id,'location',l.code,'cellar_id',c.id,
    'cellar',c.name,'quantity',b.quantity,'revision',b.revision) order by c.name,l.code,l.id),'[]'::jsonb)
    from private.available_bottles b join public.locations l on l.id=b.location_id and l.household_id=b.household_id
    join public.cellars c on c.id=l.cellar_id and c.household_id=l.household_id
    where b.household_id=p_household_id and b.wine_id=r.id and
     (p_cellar_ids is null or l.cellar_id=any(p_cellar_ids))),
  'quantity_elsewhere',(select coalesce(sum(b.quantity),0)::integer from private.available_bottles b
    join public.locations l on l.id=b.location_id and l.household_id=b.household_id
    where b.household_id=p_household_id and b.wine_id=r.id and p_cellar_ids is not null
      and not (l.cellar_id=any(p_cellar_ids)))) order by r.position)
  from rows r where r.position<=p_limit),'[]'::jsonb) into total,result;
 -- Negative and conflicting editorial relationships are visible as cautions,
 -- never as ranked suggestions or actions. Scope stock and filters first.
 with eligible_stock as materialized (
  select distinct b.wine_id from private.available_bottles b join public.locations l
    on l.id=b.location_id and l.household_id=b.household_id
   where b.household_id=p_household_id and (p_cellar_ids is null or l.cellar_id=any(p_cellar_ids))
 )
 select coalesce(jsonb_agg(jsonb_build_object('wine_id',w.id,'producer',w.producer,'cuvee',w.cuvee,
   'vintage',w.vintage,'polarity',item.value->>'polarity','evidence',item.value->'evidence',
   'maturity',public.get_wine_maturity(w.id)->'effective_maturity')
   order by lower(w.producer),lower(w.cuvee),w.id),'[]'::jsonb) into warnings
 from eligible_stock stock join public.wines w on w.id=stock.wine_id
 cross join lateral jsonb_array_elements(public.get_wine_dish_references(w.id)) item(value)
 where w.household_id=p_household_id and w.merged_into_wine_id is null
  and item.value->>'id'=p_dish_id::text and item.value->>'polarity' in ('avoid','conflict')
  and private.dish_wine_matches_colors(w,p_colors)
  and (profile_key is null or not private.dish_wine_profile_complete(w));
 if p_origin_wine is not null then
  select * into origin from public.wines w where w.id=p_origin_wine and w.household_id=p_household_id and w.merged_into_wine_id is null;
  if found then
   select d->>'polarity' into origin_polarity from jsonb_array_elements(public.get_wine_dish_references(origin.id)) d
    where d->>'id'=p_dish_id::text;
  end if;
  if origin_polarity is not null then
   select coalesce(sum(b.quantity) filter(where p_cellar_ids is null or l.cellar_id=any(p_cellar_ids)),0)::integer,
     coalesce(sum(b.quantity) filter(where p_cellar_ids is not null and not (l.cellar_id=any(p_cellar_ids))),0)::integer
    into origin_local,origin_elsewhere from private.available_bottles b join public.locations l on l.id=b.location_id and l.household_id=b.household_id
    where b.household_id=p_household_id and b.wine_id=origin.id;
   origin_reason:=case
    when origin_polarity='avoid' then 'discouraged'
    when origin_polarity='conflict' then 'conflicting-evidence'
    when not coalesce(private.dish_wine_matches_colors(origin,p_colors),false) then 'color-filter'
    when exists(select 1 from private.available_bottles b join public.locations l on l.id=b.location_id and l.household_id=b.household_id
      where b.household_id=p_household_id and b.wine_id=origin.id and (p_cellar_ids is null or l.cellar_id=any(p_cellar_ids)))
      and profile_key is not null and not private.dish_wine_profile_complete(origin) then 'profile-incomplete'
    when exists(select 1 from private.available_bottles b join public.locations l on l.id=b.location_id and l.household_id=b.household_id
      where b.household_id=p_household_id and b.wine_id=origin.id and (p_cellar_ids is null or l.cellar_id=any(p_cellar_ids))) then 'available'
    when exists(select 1 from public.holdings h join public.locations l on l.id=h.location_id and l.household_id=h.household_id and l.is_active
      join public.cellars c on c.id=l.cellar_id and c.household_id=l.household_id and c.is_active
      where h.household_id=p_household_id and h.wine_id=origin.id and h.held_quantity>0
       and (p_cellar_ids is null or l.cellar_id=any(p_cellar_ids))) then 'held'
    when exists(select 1 from public.bottle_allocations a join public.locations l on l.id=a.source_location_id and l.household_id=a.household_id and l.is_active
      join public.cellars c on c.id=l.cellar_id and c.household_id=l.household_id and c.is_active
      where a.household_id=p_household_id and a.wine_id=origin.id and a.kind='TAKE_OUT' and a.quantity>0
       and (p_cellar_ids is null or l.cellar_id=any(p_cellar_ids))) then 'out'
    when exists(select 1 from public.bottle_allocations a join public.locations l on l.id=a.source_location_id and l.household_id=a.household_id and l.is_active
      join public.cellars c on c.id=l.cellar_id and c.household_id=l.household_id and c.is_active
      where a.household_id=p_household_id and a.wine_id=origin.id and a.kind='DEPART' and a.quantity>0
       and (p_cellar_ids is null or l.cellar_id=any(p_cellar_ids))) then 'in-transit'
    when exists(select 1 from private.available_bottles b where b.household_id=p_household_id and b.wine_id=origin.id) then 'outside-selection'
    else 'unavailable' end;
  end if;
 end if;
 if source_generation is distinct from private.pairing_response_generation(p_household_id,auth.uid()) then
  raise exception using errcode='40001',message='Pairing inputs changed; retry the comparison'; end if;
 return jsonb_build_object('status',case when profile_key is null then 'unscored' else 'scored' end,'score',null,'suggestions',result,'total_count',total,
   'has_more',total>p_limit,'warnings',warnings,'origin_reason',origin_reason,'origin_local',origin_local,'origin_elsewhere',origin_elsewhere,
   'origin_wine_identity',case when origin_polarity is not null then private.wine_identity_snapshot(origin) end,
   'origin_wine_edit_token',case when origin_polarity is not null then private.wine_edit_token(origin.id) end,
   'advice_generation',source_generation);
end $$;
revoke all on function public.get_dish_editorial_suggestions(uuid,uuid,uuid[],text[],uuid,integer) from public,anon,powersync_role,service_role;
grant execute on function public.get_dish_editorial_suggestions(uuid,uuid,uuid[],text[],uuid,integer) to authenticated;

-- A changed identity or verified mapping must invalidate already mounted and
-- persisted advice in the same way as other shared source changes.
create trigger dish_reference_identities_invalidate after insert or update or delete or truncate on private.dish_reference_identities
 for each statement execute function private.invalidate_common_library_cache();
create trigger dish_reference_aliases_invalidate after insert or update or delete or truncate on private.dish_reference_aliases
 for each statement execute function private.invalidate_common_library_cache();
create trigger dish_reference_mappings_invalidate after insert or update or delete or truncate on private.dish_reference_mappings
 for each statement execute function private.invalidate_common_library_cache();

create function private.dish_profile_evidence(p_wine uuid,p_profile_key text) returns jsonb
language sql stable security definer set search_path='' as $$
 select case when exists(select 1 from private.dish_reference_identities i
  where i.profile_key=p_profile_key and i.status='active' and
   (exists(select 1 from private.dish_reference_mappings m where m.dish_id=i.id and m.resolution='precise') or
    exists(select 1 from private.dish_reference_aliases a where a.dish_id=i.id and private.dish_alias_usable(a)))) then (
   select value from jsonb_array_elements(public.get_wine_dish_references(p_wine)) x(value)
   where value->>'profile_key'=p_profile_key limit 1) end
$$;
revoke all on function private.dish_profile_evidence(uuid,text) from public,anon,authenticated,powersync_role,service_role;

-- Qualify a numerical model verdict only with a verified, currently admitted
-- relationship for the same wine and preparation. The numerical score and
-- ordering are untouched. Detailed source text is returned live, not copied
-- into the stored projection.
do $patch$
declare original text:=pg_get_functiondef('public.get_dinner_pairing_suggestions(uuid,text,jsonb,text[],text,uuid[],integer)'::regprocedure); body text;
begin
 body:=replace(original, $old$  v_suggestions jsonb[] := '{}';$old$,
  $new$  v_suggestions jsonb[] := '{}'; v_editorial jsonb;$new$);
 body:=replace(body, $old$    if v_candidate.wine_id is null then exit; end if;
    if not v_candidate.suitable then$old$,
  $new$    if v_candidate.wine_id is null then exit; end if;
    if v_candidate.suitable and cardinality(v_suggestions)>=p_limit then continue; end if;
    v_editorial:=private.dish_profile_evidence(v_candidate.wine_id,v_dish_key);
    if v_editorial->>'polarity' in ('avoid','conflict') then
      v_candidate.score:=jsonb_set(v_candidate.score,'{reasons}','[]'::jsonb,true);
      v_candidate.score:=jsonb_set(v_candidate.score,'{cautions}',coalesce(v_candidate.score->'cautions','[]'::jsonb)||
        jsonb_build_array(case when v_editorial->>'polarity'='avoid' then 'A documented source discourages this pairing.'
          else 'Permitted sources disagree about this pairing.' end),true);
    end if;
    if not v_candidate.suitable then$new$);
 body:=replace(body, $old$v_best_rejected := jsonb_build_object('maturity',v_candidate.maturity,'wine_id',v_candidate.wine_id,$old$,
  $new$v_best_rejected := jsonb_build_object('structured_pairing',v_editorial,'maturity',v_candidate.maturity,'wine_id',v_candidate.wine_id,$new$);
 body:=replace(body, $old$'score_label',case when v_candidate.compatibility >= 45 then 'Close, but not recommended'$old$,
  $new$'score_label',case when v_editorial->>'polarity'='avoid' then 'Pairing discouraged'
                           when v_editorial->>'polarity'='conflict' then 'Conflicting pairing evidence'
                           when v_candidate.compatibility >= 45 then 'Close, but not recommended'$new$);
 body:=replace(body, $old$    v_score_label := case when v_candidate.compatibility >= 80 then 'Excellent match'$old$,
  $new$    v_score_label := case when v_editorial->>'polarity'='avoid' then 'Pairing discouraged'
      when v_editorial->>'polarity'='conflict' then 'Conflicting pairing evidence'
      when v_candidate.compatibility >= 80 then 'Excellent match'$new$);
 body:=replace(body, $old$'offline_allowed',private.enrichment_profile_offline_usable(v_dish_profile_id)$old$,
  $new$'offline_allowed',v_editorial is null and private.enrichment_profile_offline_usable(v_dish_profile_id)$new$);
 body:=replace(body, $old$'editorial_pairing',private.common_library_editorial_guidance(v_candidate.wine_id,'pairing')$old$,
  $new$'structured_pairing',v_editorial,'editorial_pairing',private.common_library_editorial_guidance(v_candidate.wine_id,'pairing')$new$);
 if body=original or strpos(body,'v_editorial:=private.dish_profile_evidence')=0
   or strpos(body,'''structured_pairing'',v_editorial')=0 or strpos(body,'''offline_allowed'',v_editorial is null')=0
   or strpos(body,'''score_label'',case when v_editorial->>''polarity''')=0
   or strpos(body,'v_score_label := case when v_editorial->>''polarity''')=0
   or strpos(body,'''structured_pairing'',v_editorial,''maturity''')=0 then
  raise exception 'Unexpected dinner pairing verdict'; end if;
 execute body;
end;
$patch$;

-- Explain an optional originating wine from the very same scoped candidates
-- and ordering as the dinner decision. The established seven-argument RPC is
-- retained for installed clients; this additional endpoint neither promotes
-- the origin nor inserts another recommendation card.
do $origin_patch$
declare original text:=pg_get_functiondef('public.get_dinner_pairing_suggestions(uuid,text,jsonb,text[],text,uuid[],integer)'::regprocedure); body text;
begin
 body:=replace(original,'public.get_dinner_pairing_suggestions(', 'public.get_dinner_pairing_with_origin(');
 body:=replace(body,'p_limit integer DEFAULT 3)', 'p_limit integer, p_origin_wine uuid)');
 body:=replace(body, $old$  v_suggestions jsonb[] := '{}'; v_editorial jsonb;$old$,
  $new$  v_suggestions jsonb[] := '{}'; v_editorial jsonb; v_origin_decision jsonb; v_response_generation text;$new$);
 body:=replace(body, $old$  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_household_id::text,0));
  perform private.require_household_member(p_household_id);$old$,
  $new$  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_household_id::text,0));
  perform private.require_household_member(p_household_id);
  v_response_generation := private.pairing_response_generation(p_household_id,v_user_id);$new$);
 body:=replace(body, $old$    ), totals as (
      select (select count(*) from profiles) stock_count,$old$,
  $new$    ), ordered as materialized (
      select v.*,row_number() over (order by suitable desc, case when suitable then readiness_order end,
        case when suitable then personal_score end desc, compatibility desc, style_round,
        producer, cuvee, vintage, format_ml, locations#>>'{0,cellar}', locations#>>'{0,location}', wine_id) as decision_rank
      from varied v
    ), totals as (
      select (select count(*) from profiles) stock_count,$new$);
 body:=replace(body, $old$             (select count(*) from varied where suitable) result_count
    )
    select t.*, v.* from totals t left join varied v on true$old$,
  $new$             (select count(*) from ordered where suitable) result_count,
             (select jsonb_build_object('wine_id',v.wine_id,'suitable',v.suitable,
               'rank',case when v.suitable then v.decision_rank end,'maturity',v.maturity)
               from ordered v where v.wine_id=p_origin_wine limit 1) origin_decision
    )
    select t.*, v.* from totals t left join ordered v on true$new$);
 body:=replace(body, $old$    v_total := v_candidate.result_count;$old$,
  $new$    v_total := v_candidate.result_count;
    v_origin_decision := v_candidate.origin_decision;$new$);
 body:=replace(body, $old$  return jsonb_build_object(
    'status',case when v_total > 0 then 'suggestions'$old$,
  $new$  if v_response_generation is distinct from private.pairing_response_generation(p_household_id,v_user_id) then
    raise exception using errcode='40001',message='Pairing inputs changed; retry the comparison'; end if;
  return jsonb_build_object(
    'status',case when v_total > 0 then 'suggestions'$new$);
 body:=replace(body, $old$'best_rejected',v_best_rejected,'scorer_version',v_scorer);$old$,
  $new$'best_rejected',v_best_rejected,'scorer_version',v_scorer,'origin_decision',v_origin_decision,
      'advice_generation',v_response_generation);$new$);
 if body=original or strpos(body,'public.get_dinner_pairing_with_origin(')=0
  or strpos(body,'p_origin_wine uuid)')=0 or strpos(body,'from ordered v where v.wine_id=p_origin_wine')=0
  or strpos(body,'''origin_decision'',v_origin_decision')=0
  or strpos(body,'Pairing inputs changed; retry the comparison')=0
  or strpos(body,'v_response_generation := private.pairing_response_generation')=0 then
   raise exception 'Unexpected dinner candidate ordering'; end if;
 execute body;
end;
$origin_patch$;
revoke all on function public.get_dinner_pairing_with_origin(uuid,text,jsonb,text[],text,uuid[],integer,uuid)
 from public,anon,authenticated,powersync_role,service_role;
grant execute on function public.get_dinner_pairing_with_origin(uuid,text,jsonb,text[],text,uuid[],integer,uuid) to authenticated;

-- The earlier public endpoint and directly readable projections must receive
-- the same live qualification as dinner. Neither source text nor source
-- identifiers are persisted in the derived projection.
do $legacy_patch$
declare original text:=pg_get_functiondef('public.get_pairing_suggestions_v1(uuid,text,jsonb,text[],text,integer)'::regprocedure); body text;
begin
 body:=replace(original, $old$    v_suggestions jsonb := '[]'::jsonb;$old$,
  $new$    v_suggestions jsonb := '[]'::jsonb; v_editorial jsonb;$new$);
 body:=replace(body, $old$    loop
        if not (v_candidate.score_payload ->> 'suitable')::boolean then$old$,
  $new$    loop
        if (v_candidate.score_payload ->> 'suitable')::boolean and v_suggestion_count>=p_limit then continue; end if;
        if not (v_candidate.score_payload ->> 'suitable')::boolean and v_best_rejected is not null then continue; end if;
        v_editorial:=private.dish_profile_evidence(v_candidate.wine_id,v_dish_key);
        if v_editorial->>'polarity' in ('avoid','conflict') then
          v_candidate.score_payload:=jsonb_set(v_candidate.score_payload,'{reasons}','[]'::jsonb,true);
          v_candidate.score_payload:=jsonb_set(v_candidate.score_payload,'{cautions}',coalesce(v_candidate.score_payload->'cautions','[]'::jsonb)||
            jsonb_build_array(case when v_editorial->>'polarity'='avoid' then 'A documented source discourages this pairing.'
              else 'Permitted sources disagree about this pairing.' end),true);
        end if;
        if not (v_candidate.score_payload ->> 'suitable')::boolean then$new$);
 body:=replace(body,$old$when (v_candidate.score_payload ->> 'score')::integer >= 80$old$,
  $new$when v_editorial->>'polarity'='avoid' then 'Pairing discouraged'
                        when v_editorial->>'polarity'='conflict' then 'Conflicting pairing evidence'
                        when (v_candidate.score_payload ->> 'score')::integer >= 80$new$);
 body:=replace(body,$old$when (v_candidate.score_payload ->> 'score')::integer >= 45$old$,
  $new$when v_editorial->>'polarity'='avoid' then 'Pairing discouraged'
                        when v_editorial->>'polarity'='conflict' then 'Conflicting pairing evidence'
                        when (v_candidate.score_payload ->> 'score')::integer >= 45$new$);
 body:=replace(body,$old$'feedback_verdict', coalesce(v_feedback,v_candidate.previous_verdict)$old$,
  $new$'structured_pairing',v_editorial,'feedback_verdict', coalesce(v_feedback,v_candidate.previous_verdict)$new$);
 body:=replace(body,$old$v_best_rejected := jsonb_build_object(
                    'wine_id',$old$,
  $new$v_best_rejected := jsonb_build_object(
                    'structured_pairing',v_editorial,'wine_id',$new$);
 if body=original or strpos(body,'v_editorial:=private.dish_profile_evidence')=0
   or (length(body)-length(replace(body,'''Conflicting pairing evidence''','')))/length('''Conflicting pairing evidence''')<>3
   or strpos(body,'''structured_pairing'',v_editorial,''feedback_verdict''')=0
   or strpos(body,'''structured_pairing'',v_editorial,''wine_id''')=0 then
   raise exception 'Unexpected legacy pairing verdict'; end if;
 execute body;
end;
$legacy_patch$;

-- Reviewed grape facts are subject to their current source policy at read time.
-- An old review is not an enduring permission to display or reuse its content.
do $wine_fact_rights$
declare original text:=pg_get_functiondef('public.get_wine_fact_suggestions(uuid)'::regprocedure); body text;
begin
 body:=replace(original, $old$        join public.enrichment_sources source
          on source.id = evidence.source_id
        where evidence.content_mode = 'normalized-claim'$old$,
  $new$        join public.enrichment_sources source
          on source.id = evidence.source_id
        join public.enrichment_source_policies policy
          on policy.id=evidence.source_policy_id and policy.source_id=evidence.source_id
        where policy.status='reviewed' and policy.effective_from<=current_date
          and (policy.effective_to is null or policy.effective_to>=current_date)
          and policy.display_right='allowed' and policy.normalized_storage_right='allowed'
          and policy.retention_right='allowed' and policy.cross_household_reuse_right='allowed'
          and evidence.content_mode = 'normalized-claim'$new$);
 if body=original then raise exception 'Unexpected wine facts source boundary'; end if;
 execute body;
end;
$wine_fact_rights$;


-- Historical researched facts may have several independent reviewed sources.
-- Pick a claim only if at least one currently permits reuse, then return only
-- the source links that are themselves currently authorized.
create function private.researched_fact_evidence_usable(p_evidence uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.enrichment_evidence e
  join public.enrichment_source_policies p on p.id=e.source_policy_id and p.source_id=e.source_id
  where e.id=p_evidence and e.review_status='reviewed' and p.status='reviewed'
   and p.effective_from<=current_date and (p.effective_to is null or p.effective_to>=current_date)
   and p.display_right='allowed' and p.normalized_storage_right='allowed'
   and p.retention_right='allowed' and p.cross_household_reuse_right='allowed')
$$;
revoke all on function private.researched_fact_evidence_usable(uuid) from public,anon,authenticated,powersync_role,service_role;
do $researched_fact_rights$
declare original text:=pg_get_functiondef('public.get_researched_wine_fact_suggestions(uuid)'::regprocedure); body text;
begin
 body:=replace(original, $old$        where (v_release_id is not null and claim.release_id = v_release_id)
           or (claim.product_id = v_product_id)
        order by$old$,
  $new$        where ((v_release_id is not null and claim.release_id = v_release_id)
           or (claim.product_id = v_product_id))
          and exists(select 1 from public.enrichment_researched_fact_claim_evidence allowed
            where allowed.claim_id=claim.id and private.researched_fact_evidence_usable(allowed.evidence_id))
        order by$new$);
 body:=replace(body, $old$            where link.claim_id = v_claim.id
        ), '[]'::jsonb);$old$,
  $new$            where link.claim_id = v_claim.id and private.researched_fact_evidence_usable(evidence.id)
        ), '[]'::jsonb);$new$);
 if body=original or strpos(body,'private.researched_fact_evidence_usable(allowed.evidence_id)')=0
   or strpos(body,'private.researched_fact_evidence_usable(evidence.id)')=0 then
   raise exception 'Unexpected researched fact source boundary'; end if;
 execute body;
end;
$researched_fact_rights$;


commit;
