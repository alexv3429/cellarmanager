-- Repair only automatic many-to-one intake bindings for which the current
-- planner both confirms an incumbent and independently calls for a new product.
-- Keep the original UUIDs, evidence and before-images for operator recovery.
create table private.editorial_product_recoveries (
  exchange_id uuid not null references private.drinking_window_profile_exchanges(id),
  profile_key text not null,
  document_sha256 text not null,
  original_product uuid not null references public.wine_reference_products(id),
  recovered_product uuid not null unique references public.wine_reference_products(id),
  moved_aliases uuid[] not null,
  release_bindings jsonb not null,
  draft_bindings jsonb not null,
  recovered_at timestamptz not null default now(),
  primary key (exchange_id, profile_key),
  check (original_product <> recovered_product)
);
alter table private.editorial_product_recoveries enable row level security;
revoke all on private.editorial_product_recoveries from public, anon, authenticated, service_role, powersync_role;

create function private.recover_editorial_products()
returns integer language plpgsql set search_path = '' as $$
declare
  candidate record;
  binding record;
  draft record;
  places jsonb;
  new_hash text;
  destination uuid;
  release_id_new uuid;
  aliases uuid[];
  releases jsonb;
  drafts jsonb;
  recovered integer := 0;
begin
  lock table private.common_library_profile_canonical_intake, private.common_library_owned_editorial_profiles,
    private.drinking_window_profile_lwin_reviews, private.drinking_window_profile_identity_batches, private.common_library_profile_identity_decisions,
    public.wine_reference_products, public.wine_reference_aliases, public.wine_reference_releases,
    public.wine_reference_supersessions, private.drinking_window_profile_exchange_links,
    public.drinking_window_reference_versions, public.drinking_window_reference_reviews,
    public.drinking_window_reference_evidence, private.drinking_window_version_members,
    private.drinking_window_draft_row_corrections, private.drinking_window_revision_changes,
    private.drinking_window_editorial_changes, private.drinking_window_editorial_languages,
    private.drinking_window_editorial_estimates, private.drinking_window_editorial_copy_requests,
    public.drinking_window_reference_rows, private.common_library_editorial_window_shares,
    private.common_library_cuvee_fact_imports, private.common_library_cuvee_structure_imports,
    private.common_library_cuvee_guidance_imports in share row exclusive mode;

  -- Evaluate the entire cohort before writing. No JWT, curator impersonation,
  -- alias chaining or decisions inferred from household wines.
  create temporary table recovery_definitions on commit drop as
  with documents as materialized (
    select e.id exchange_id, e.document doc, e.document_sha256, i.canonical_id producer_id
    from private.drinking_window_profile_exchanges e
    join private.common_library_owned_editorial_profiles o
      on o.exchange_id=e.id and o.document_sha256=e.document_sha256
    join private.common_library_profile_canonical_intake i
      on i.exchange_id=e.id and i.identity_kind='producer' and i.profile_key='producer'
    where e.profile_kind='producer'
  )
  select d.exchange_id, d.document_sha256, d.producer_id, c->>'id' profile_key, c, t.*,
         i.canonical_id original,
         private.editorial_product_label(p.canonical_name) canonical,
         exists(select from jsonb_array_elements(d.doc->'sources') s
           where c->'source_ids' ? (s->>'id') and s->>'url' ~ '^https://[^[:space:]]+$') supported
  from documents d
  cross join lateral jsonb_array_elements(d.doc->'cuvees') c
  cross join lateral private.editorial_product_terms(c,d.doc) t
  left join private.common_library_profile_canonical_intake i
    on i.exchange_id=d.exchange_id and i.identity_kind='product' and i.profile_key=c->>'id'
  left join public.wine_reference_products p on p.id=i.canonical_id and p.producer_id=d.producer_id;

  -- Reviews can be inherited from a different version of the same producer.
  -- Withhold the entire producer if any such decision may apply.
  create temporary table recovery_protected on commit drop as
  with reviewed as (
    select exchange_id from private.common_library_profile_identity_decisions
    union select exchange_id from private.drinking_window_profile_identity_batches
    union select exchange_id from private.drinking_window_profile_lwin_reviews
  )
  select distinct d.producer_id
  from pg_temp.recovery_definitions d
  join private.drinking_window_profile_exchanges e on e.id=d.exchange_id
  join private.drinking_window_profile_exchanges other on other.id=e.id or
    (other.document#>>'{producer,id}'=e.document#>>'{producer,id}' and
     other.document#>>'{producer,name}'=e.document#>>'{producer,name}')
  join reviewed r on r.exchange_id=other.id;

  -- A fact's subject is immutable. A revision reused by multiple definitions
  -- can stay in place only when the retained anchor independently cites it.
  -- Never copy revisions or mutate import/review history.
  create temporary table recovery_facts on commit drop as
    select f.exchange_id, f.cuvee_id profile_key, f.revision_id
    from private.common_library_cuvee_fact_imports f
    union all
    select s.exchange_id, e.document->'structure_profiles'->s.item_index->>'cuvee_id', s.revision_id
    from private.common_library_cuvee_structure_imports s
    join private.drinking_window_profile_exchanges e on e.id=s.exchange_id
    union all
    select g.exchange_id, e.document->'pairing_profiles'->g.item_index->>'cuvee_id', g.revision_id
    from private.common_library_cuvee_guidance_imports g
    join private.drinking_window_profile_exchanges e on e.id=g.exchange_id;

  create temporary table recovery_vintages on commit drop as
  select e.id exchange_id, w->>'cuvee_id' profile_key, w->>'vintage' yr,
         concat(w->>'cuvee_id',' · ',w->>'vintage',' · ',coalesce(w->>'format_ml','?'),' ml') source_key,
         w, i.canonical_id previous_release, r.product_id,
         w#>>'{release_existence,status}'='confirmed_by_named_vintage_source' and
         r.vintage_year::text=w->>'vintage' and exists(
           select from jsonb_array_elements(e.document->'sources') s
           where w#>'{release_existence,source_ids}' ? (s->>'id')
             and s->>'url' ~ '^https://[^[:space:]]+$') and not exists(
           select from public.wine_reference_supersessions x where x.predecessor_entity_id=i.canonical_id) verified
  from private.drinking_window_profile_exchanges e
  cross join lateral jsonb_array_elements(e.document->'exact_release_calibrations') w
  left join private.common_library_profile_canonical_intake i on i.exchange_id=e.id and i.identity_kind='release'
    and i.profile_key=(w->>'cuvee_id')||':'||(w->>'vintage')
  left join public.wine_reference_releases r on r.id=i.canonical_id
  where e.id in (select exchange_id from pg_temp.recovery_definitions);

  create index on pg_temp.recovery_definitions(exchange_id,profile_key);
  create index on pg_temp.recovery_vintages(exchange_id,source_key);
  analyze pg_temp.recovery_definitions;
  analyze pg_temp.recovery_facts;
  analyze pg_temp.recovery_vintages;
  create temporary table recovery_windows on commit drop as
  select v.exchange_id,v.profile_key,v.yr,r.id,r.region_id,r.appellation_id,s.content_sha256,
         (count(*) over(partition by r.id)=1 and
          exists(select from private.common_library_editorial_workspace x
            join public.drinking_window_reference_versions b on b.id=x.version_id
            where b.status='draft' and x.version_id=r.version_id) and
          r.scope='release' and r.product_id=v.product_id and r.release_id=v.previous_release and
          v.verified and r.vintage_year::text=v.yr and r.format_ml::text=v.w->>'format_ml'
          and v.w#>>'{proposal,date_origin}'='curator_model_estimate_not_source_fact'
          and exists(select from pg_temp.recovery_definitions d where d.exchange_id=v.exchange_id
            and d.profile_key=v.profile_key and d.producer_id=r.producer_id and d.color=r.wine_color
            and r.appellation_id is not null and private.drinking_window_place_contains(r.region_id,r.appellation_id))
          and r.first_trial_year::text=v.w#>>'{proposal,first_trial_year}'
          and r.best_start_year::text=v.w#>>'{proposal,best_start_year}'
          and r.best_end_year::text=v.w#>>'{proposal,best_end_year}'
          and s.exchange_id=l.exchange_id and s.content_sha256=private.common_library_editorial_window_fingerprint(r.id)
          and not exists(select from public.drinking_window_reference_reviews x where x.reference_row_id=r.id)
          and not exists(select from public.drinking_window_reference_evidence x where x.reference_row_id=r.id)
          and not exists(select from private.drinking_window_version_members x where x.reference_row_id=r.id)
          and not exists(select from private.drinking_window_draft_row_corrections x where x.row_id=r.id)
          and not exists(select from private.drinking_window_revision_changes x where r.id in (x.previous_row_id,x.candidate_row_id))
          and not exists(select from private.drinking_window_editorial_changes x where x.row_id=r.id)
          and not exists(select from private.drinking_window_editorial_languages x where x.row_id=r.id)
          and not exists(select from private.drinking_window_editorial_estimates x where x.row_id=r.id)
          and not exists(select from private.drinking_window_editorial_copy_requests x where r.id in (x.source_row_id,x.candidate_row_id))
          and not exists(select from private.drinking_window_profile_exchange_links x
             where x.reference_row_id=r.id and (x.exchange_id,x.source_key)<>(l.exchange_id,l.source_key))) movable
  from pg_temp.recovery_vintages v
  join private.drinking_window_profile_exchange_links l using(exchange_id,source_key)
  join public.drinking_window_reference_rows r on r.id=l.reference_row_id
  left join private.common_library_editorial_window_shares s on s.reference_row_id=r.id;

  analyze pg_temp.recovery_windows;
  for candidate in
    with anchors as (
      select * from pg_temp.recovery_definitions where label=canonical and supported
    ), eligible as materialized (
      select d.*,a.profile_key anchor_key from pg_temp.recovery_definitions d
      join anchors a on a.original=d.original and a.exchange_id=d.exchange_id and a.profile_key<>d.profile_key
      where d.supported
        and d.label<>d.canonical and d.periods is null
        and coalesce(d.c->'name_history','[]')='[]' and coalesce(d.c->'classification_history','[]')='[]' and d.c->>'format_constraint_ml' is null
        and not exists(select from pg_temp.recovery_definitions b where b.original=d.original and b.label=b.canonical and
          (b.exchange_id,b.profile_key)<>(a.exchange_id,a.profile_key))
        and not exists(select from pg_temp.recovery_protected z where z.producer_id=d.producer_id)
        and not exists(select from private.editorial_product_recoveries z where z.original_product=d.original)
        and not exists(select from public.wine_reference_supersessions z
                       where z.predecessor_entity_id in (d.original,d.producer_id))
        and not exists(select from pg_temp.recovery_definitions z where z.producer_id=d.producer_id
          and (z.exchange_id,z.profile_key)<>(d.exchange_id,d.profile_key)
          and (z.label=d.label or z.label=any(d.aliases) or d.label=any(z.aliases) or z.aliases && d.aliases
            or exists(select from jsonb_array_elements(case when jsonb_typeof(z.c->'name_history')='array'
                then z.c->'name_history' else '[]' end) j
              where private.editorial_product_label(j->>'name')=any(array_prepend(d.label,d.aliases)))
            or (z.original=d.original and z.color=d.color and z.appellation<>d.appellation
              and position(' '||d.label||' ' in ' '||z.label||' ')>0)))
        and not exists(select from public.wine_reference_products p where p.producer_id=d.producer_id
          and private.editorial_product_label(p.canonical_name)=any(array_prepend(d.label,d.aliases)))
        and (a.color<>d.color or exists(select from pg_temp.recovery_vintages v
          where v.exchange_id=d.exchange_id and v.profile_key=d.profile_key and v.verified and v.product_id=d.original))
        and not exists(select from private.common_library_profile_canonical_intake i
          where i.exchange_id=d.exchange_id and i.identity_kind='release' and starts_with(i.profile_key,d.profile_key||':')
            and not exists(select from pg_temp.recovery_vintages v where v.exchange_id=i.exchange_id
              and v.profile_key=d.profile_key and v.profile_key||':'||v.yr=i.profile_key
              and v.verified and v.product_id=d.original))
        and not exists(select from pg_temp.recovery_windows w where w.exchange_id=d.exchange_id
          and w.profile_key=d.profile_key and w.movable is not true)
        and not exists(select from pg_temp.recovery_facts f where f.exchange_id=d.exchange_id
          and f.profile_key=d.profile_key and not exists(
            select from pg_temp.recovery_facts incumbent
            join public.common_library_fact_revisions r on r.id=incumbent.revision_id
            where incumbent.exchange_id=a.exchange_id and incumbent.profile_key=a.profile_key
              and incumbent.revision_id=f.revision_id and r.wine_entity_id=a.original))
    ), planned as materialized (
      -- Evaluate complete documents only after excluding unsafe dependencies.
      select d.exchange_id,p.profile_key,p.product,p.reason
      from (select distinct exchange_id,producer_id from eligible) d
      join private.drinking_window_profile_exchanges e on e.id=d.exchange_id
      cross join lateral private.editorial_product_plan(e.document,d.producer_id,'{}'::jsonb) p
    )
    select d.* from eligible d
    join planned a on a.exchange_id=d.exchange_id and a.profile_key=d.anchor_key
    join planned p on p.exchange_id=d.exchange_id and p.profile_key=d.profile_key
    where a.product=d.original and a.reason is null and p.product is null and p.reason is null
    order by d.exchange_id,d.profile_key
  loop
    if exists(select from pg_temp.recovery_windows w where w.exchange_id=candidate.exchange_id
        and w.profile_key=candidate.profile_key) then
      places := private.common_library_profile_window_places(candidate.exchange_id,'{}');
      if exists(select from pg_temp.recovery_windows w where w.exchange_id=candidate.exchange_id
        and w.profile_key=candidate.profile_key and (
          w.region_id::text is distinct from places#>>array['regions',candidate.c->>'region']
          or w.appellation_id::text is distinct from places#>>array['appellations',candidate.c->>'appellation'])) then
        continue;
      end if;
    end if;
    destination := gen_random_uuid();
    releases := '[]';
    drafts := '[]';
    insert into public.wine_reference_entities(id,entity_type) values(destination,'product');
    insert into public.wine_reference_products(id,producer_id,canonical_name)
      values(destination,candidate.producer_id,btrim(candidate.c->>'name'));
    update private.common_library_profile_canonical_intake set canonical_id=destination
      where exchange_id=candidate.exchange_id and identity_kind='product'
        and profile_key=candidate.profile_key and canonical_id=candidate.original;
    if not found then raise exception 'Editorial product binding changed during recovery'; end if;

    -- Only the source document's own uniquely attributable terms can move.
    with moved as (
      update public.wine_reference_aliases set entity_id=destination
      where entity_id=candidate.original and entity_type='product'
        and source_name='profile:'||candidate.exchange_id::text
        and (private.editorial_product_label(alias_value)=candidate.label
          or private.editorial_product_label(alias_value)=any(candidate.aliases))
      returning id
    ) select coalesce(array_agg(id order by id),'{}') into aliases from moved;

    for binding in
      select distinct v.yr,v.previous_release from pg_temp.recovery_vintages v
      where v.exchange_id=candidate.exchange_id and v.profile_key=candidate.profile_key
        and v.verified and v.product_id=candidate.original order by v.yr
    loop
      -- A release may still belong to the anchor. Never reparent it or
      -- invent a vintage from an unsupported calibration.
      release_id_new := gen_random_uuid();
      insert into public.wine_reference_entities(id,entity_type) values(release_id_new,'release');
      insert into public.wine_reference_releases(id,product_id,vintage_year)
        values(release_id_new,destination,binding.yr::integer);
      update private.common_library_profile_canonical_intake set canonical_id=release_id_new
        where exchange_id=candidate.exchange_id and identity_kind='release'
          and profile_key=candidate.profile_key||':'||binding.yr and canonical_id=binding.previous_release;
      if not found then raise exception 'Editorial release binding changed during recovery'; end if;
      releases := releases || jsonb_build_object('year',binding.yr,'from',binding.previous_release,'to',release_id_new);

      for draft in select * from pg_temp.recovery_windows w
        where w.exchange_id=candidate.exchange_id and w.profile_key=candidate.profile_key and w.yr=binding.yr
        order by w.id
      loop
        update public.drinking_window_reference_rows set product_id=destination,release_id=release_id_new
          where id=draft.id and product_id=candidate.original and release_id=binding.previous_release;
        if not found then raise exception 'Editorial draft changed during recovery'; end if;
        update private.common_library_editorial_window_shares
          set content_sha256=private.common_library_editorial_window_fingerprint(draft.id)
          where reference_row_id=draft.id and content_sha256=draft.content_sha256 returning content_sha256 into new_hash;
        if not found then raise exception 'Editorial share changed during recovery'; end if;
        drafts := drafts || jsonb_build_object('id',draft.id,'year',binding.yr,'from',draft.content_sha256,'to',new_hash);
      end loop;
    end loop;
    insert into private.editorial_product_recoveries(exchange_id,profile_key,document_sha256,
      original_product,recovered_product,moved_aliases,release_bindings,draft_bindings)
    values(candidate.exchange_id,candidate.profile_key,candidate.document_sha256,
      candidate.original,destination,aliases,releases,drafts);
    recovered := recovered+1;
  end loop;
  drop table pg_temp.recovery_definitions, pg_temp.recovery_protected, pg_temp.recovery_facts,
    pg_temp.recovery_vintages, pg_temp.recovery_windows;
  return recovered;
end;
$$;
revoke all on function private.recover_editorial_products() from public, anon, authenticated, service_role, powersync_role;

select private.recover_editorial_products();
