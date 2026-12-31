begin;

-- Keep the entire label (including vineyard and commercial qualifiers).
-- A leading article, accents, punctuation and standard cru abbreviations
-- are spelling differences. Containment and trigram scores are not proof.
create function private.editorial_product_label(value text)
returns text language sql immutable set search_path='' as $$
  select nullif(regexp_replace(private.common_library_identity_text(value),
    '^(les|la|le|l) (.{4,})$', '\2'), '')
$$;

-- Resolve established geographical aliases, but never equate places by
-- name similarity. The original, explicit place is usable before a new
-- place has been entered in the graph.
create function private.editorial_product_place(value text, kind text)
returns text language sql stable set search_path='' as $$
  select case when nullif(private.normalize_wine_reference_text(value),'') is null then null
    when count(*)=0 then nullif(private.common_library_identity_text(value),'')
    when count(*)=1 then private.common_library_identity_text(min(p.canonical_name)) end
  from public.enrichment_places p
  where (p.place_type=kind or (kind='region' and p.place_type='subregion'))
    and (p.normalized_name=private.normalize_wine_reference_text(value) or exists (
      select from public.enrichment_place_aliases a where a.place_id=p.id
        and a.normalized_value=private.normalize_wine_reference_text(value)))
$$;

-- Only direct declarations from the source document. In particular, never
-- walk aliases of aliases or copy a name inferred from an earlier match.
create function private.editorial_product_terms(c jsonb, doc jsonb)
returns table(label text, region text, appellation text, color text, grade text,
              aliases text[], periods jsonb, vintages integer[])
language sql stable set search_path='' as $$
  with history as (
    select h,kind from (values ('name',c->'name_history'),('grade',c->'classification_history')) a(kind,items)
    cross join lateral jsonb_array_elements(case when jsonb_typeof(items)='array' then items else '[]' end) h
    where coalesce(h->>'through_vintage',h->>'from_vintage',h->>'from_year') ~ '^[0-9]{4}$'
      and exists(select from jsonb_array_elements(case when jsonb_typeof(doc->'sources')='array' then doc->'sources' else '[]' end) s
        where jsonb_typeof(h->'source_ids')='array' and h->'source_ids' ? (s->>'id'))
  )
  select private.editorial_product_label(c->>'name'),
         private.editorial_product_place(c->>'region','region'),
         private.editorial_product_place(c->>'appellation','appellation'),
         nullif(private.canonical_enrichment_wine_color(c->>'color'),'other'),
         nullif(private.common_library_identity_text(c->>'classification'),''),
         array(select private.editorial_product_label(a#>>'{}')
           from jsonb_array_elements(case when jsonb_typeof(c->'aliases')='array' then c->'aliases' else '[]' end) a
           where jsonb_typeof(a)='string' and length(private.editorial_product_label(a#>>'{}'))>=4
             and not exists(select from jsonb_array_elements(case when jsonb_typeof(c->'name_history')='array'
               then c->'name_history' else '[]' end) h
               where private.common_library_identity_name_score(h->>'name',a#>>'{}',false)>=0.93)),
         (select jsonb_agg(jsonb_build_object('kind',kind,'term',case when kind='name'
             then private.editorial_product_label(h->>'name') else private.common_library_identity_text(h->>'classification') end,
             'lo',coalesce(h->>'from_vintage',h->>'from_year','0'),
             'hi',coalesce(h->>'through_vintage',h->>'to_year','9999'))) from history),
         array(select (v->>'vintage')::integer from jsonb_array_elements(case
           when jsonb_typeof(doc->'exact_release_calibrations')='array'
           then doc->'exact_release_calibrations' else '[]' end) v
           where v->>'cuvee_id'=c->>'id' and v->>'vintage' ~ '^[0-9]{4}$'
             and v#>>'{release_existence,status}'='confirmed_by_named_vintage_source'
             and exists(select from jsonb_array_elements(case when jsonb_typeof(doc->'sources')='array'
               then doc->'sources' else '[]' end) s
               where jsonb_typeof(v#>'{release_existence,source_ids}')='array'
                 and (v#>'{release_existence,source_ids}') ? (s->>'id')))
$$;

-- Dated continuity can bridge a label or classification only for documented
-- years of the other definition. It never makes a name a timeless synonym.
create function private.editorial_period_covers(periods jsonb, kind text, term text, years integer[])
returns boolean language sql immutable set search_path='' as $$
  select cardinality(years)>0 and exists(
    select from jsonb_array_elements(periods) p where p->>'kind'=kind and p->>'term'=term
      and p->>'lo' ~ '^[0-9]{1,4}$' and p->>'hi' ~ '^[0-9]{1,4}$'
      and case when p->>'lo' ~ '^[0-9]{1,4}$' and p->>'hi' ~ '^[0-9]{1,4}$'
        then (p->>'lo')::int<=all(years) and (p->>'hi')::int>=all(years) else false end)
$$;
-- Build one plan against the pre-write graph. Multiple keys with the
-- same signature are not a license to pick a winner by vintage or order.
create function private.editorial_product_plan(doc jsonb, producer uuid, reviewed jsonb)
returns table(profile_key text, product uuid, reason text, permitted_aliases text[])
language sql stable set search_path='' as $$
  with raw as materialized (
    select c->>'id' as k,t.*,nullif(reviewed#>>array['cuvees',c->>'id'],'')::uuid as decided,
           count(*) over (partition by c->>'id') as occurrences
    from jsonb_array_elements(case when jsonb_typeof(doc->'cuvees')='array' then doc->'cuvees' else '[]' end) c
    cross join lateral private.editorial_product_terms(c,doc) t
  ), incoming as materialized (
    select i.*,array(select a from unnest(i.aliases) a where not exists(
      select from raw j where j.k<>i.k and (j.label=a or a=any(j.aliases)))) as usable_aliases
    from raw i
  ), canonical as materialized (
    select p.id,private.editorial_product_label(p.canonical_name) as label
    from public.wine_reference_products p where p.producer_id=producer
      and not exists(select from public.wine_reference_supersessions s where s.predecessor_entity_id=p.id)
  ), linked as materialized (
    select p.id,p.label as canonical_label,i.exchange_id,i.profile_key,
           e.document->'cuvees' as siblings,t.* from canonical p
    join private.common_library_profile_canonical_intake i
      on i.canonical_id=p.id and i.identity_kind='product'
    join private.drinking_window_profile_exchanges e on e.id=i.exchange_id
    cross join lateral jsonb_array_elements(e.document->'cuvees') c
    cross join lateral private.editorial_product_terms(c,e.document) t
    where c->>'id'=i.profile_key
  ), direct as materialized (
    select * from linked where label=canonical_label
  ), unresolved_history as materialized (
    -- If both names already have independent identities, intake cannot
    -- retroactively join them. A sourced, unassigned rename on the same
    -- producer can only flag a conflict; it never supplies a match or alias.
    select t.* from private.common_library_profile_canonical_intake i
    join private.common_library_owned_editorial_profiles o on o.exchange_id=i.exchange_id
    join private.drinking_window_profile_exchanges e on e.id=i.exchange_id and e.document_sha256=o.document_sha256
    cross join lateral jsonb_array_elements(e.document->'cuvees') c
    cross join lateral private.editorial_product_terms(c,e.document) t
    where i.identity_kind='producer' and i.canonical_id=producer and c ? 'name_history'
      and not exists(select from private.common_library_profile_canonical_intake x
        where x.exchange_id=i.exchange_id and x.identity_kind='product' and x.profile_key=c->>'id')
      and not exists(select from private.common_library_profile_identity_decisions x where x.exchange_id=i.exchange_id)
      and not exists(select from private.drinking_window_profile_identity_batches x where x.exchange_id=i.exchange_id)
      and exists(select from direct d where d.label=t.label and d.region=t.region and d.appellation=t.appellation
        and d.color=t.color and d.grade is not distinct from t.grade)
  ), successors as materialized (
    -- The first import may have supplied the former canonical name. A link
    -- alone proves nothing: require a direct sourced timeline covering every
    -- original definition, including any change in classification.
    select s.* from linked s
    where s.label<>s.canonical_label and s.periods is not null
      and (select bool_and((s.region=d.region and s.appellation=d.appellation and s.color=d.color
             and private.editorial_period_covers(s.periods,'name',d.label,d.vintages)
             and (s.grade is not distinct from d.grade
               or private.editorial_period_covers(s.periods,'grade',d.grade,d.vintages))) is true)
           from direct d where d.id=s.id)
  ), anchored as materialized (
    -- Evaluate later definitions against the documented current identity.
    -- The old label and rank are now reachable only through dated evidence.
    select * from direct d where not exists(select from successors s where s.id=d.id)
    union all select * from successors
  ), products as materialized (
    select distinct p.id,coalesce(a.label,p.label) as label from canonical p
    left join anchored a on a.id=p.id
  ), evidence as materialized (
    select id,region,appellation,color,grade,periods,vintages from anchored
    union all
    select p.id,private.common_library_identity_text(g.canonical_name),
      private.common_library_identity_text(a.canonical_name),r.wine_color,null::text,null::jsonb,'{}'::int[]
    from products p join public.drinking_window_reference_rows r on r.product_id=p.id
    join public.enrichment_places g on g.id=r.region_id
    join public.enrichment_places a on a.id=r.appellation_id
    where r.wine_color is not null and not exists(select from anchored x where x.id=p.id)
  ), names as materialized (
    select p.id,p.label from products p
    union select x.id,private.editorial_product_label(a.alias_value)
      from anchored x join public.wine_reference_aliases a on a.entity_id=x.id
      where x.label=x.canonical_label
        and a.entity_type='product' and a.source_name='profile:'||x.exchange_id::text
        and private.editorial_product_label(a.alias_value)=any(x.aliases)
        and not exists(select from jsonb_array_elements(x.siblings) j
          where j->>'id'<>x.profile_key and private.editorial_product_label(a.alias_value)
            =private.editorial_product_label(j->>'name'))
    union select p.id,private.editorial_product_label(a.alias_value)
      from products p join public.wine_reference_aliases a on a.entity_id=p.id
      where a.entity_type='product' and a.source_name not like 'profile:%'
  ), matches as materialized (
    select i.k,p.id,
      e.region=i.region and e.appellation=i.appellation and e.color=i.color and
        (i.grade is not distinct from e.grade
         or private.editorial_period_covers(i.periods,'grade',e.grade,e.vintages)
         or private.editorial_period_covers(e.periods,'grade',i.grade,i.vintages)
         or exists(select from anchored b where b.id=p.id and b.grade=i.grade
           and b.color=i.color and b.region=i.region and b.appellation=i.appellation
           and private.editorial_period_covers(b.periods,'grade',e.grade,e.vintages))) as agrees,
      e.id is null or e.color is null or e.region is null or e.appellation is null
        or (i.label=p.label and e.region=i.region and e.appellation=i.appellation and e.color=i.color
          and i.grade is not distinct from e.grade and exists(select from unresolved_history u
          where u.label<>p.label and u.region=e.region and u.appellation=e.appellation and u.color=e.color
            and private.editorial_period_covers(u.periods,'name',p.label,e.vintages)
            and (u.grade is not distinct from e.grade or private.editorial_period_covers(u.periods,'grade',e.grade,e.vintages))
            and not private.editorial_period_covers(u.periods,'name',i.label,i.vintages)))
        -- A late declaration cannot split an already established product.
        -- A partial fit to its vintages must not authorize the whole link.
        or (private.editorial_period_covers(i.periods,'name',p.label,e.vintages)
          and exists(select from evidence other where other.id=p.id
            and not private.editorial_period_covers(i.periods,'name',p.label,other.vintages)))
        or (e.region=i.region and e.appellation=i.appellation and e.color=i.color
          and (i.grade is null)<>(e.grade is null)) as missing
    from incoming i cross join products p left join evidence e on e.id=p.id
    where p.label=any(i.usable_aliases)
      or exists(select from names n where n.id=p.id and n.label=i.label)
      or private.editorial_period_covers(i.periods,'name',p.label,e.vintages)
      or private.editorial_period_covers(e.periods,'name',i.label,i.vintages)
  ), hits as materialized (
    select k,id,bool_and(agrees) as agrees,
      bool_or(missing) or (bool_or(agrees) and not bool_and(agrees)) as missing
    from matches group by k,id
  ), dated as materialized (
    select h.k,h.id,a.periods from hits h
    join incoming i on i.k=h.k join anchored a on a.id=h.id
    where h.agrees and not h.missing and a.label<>i.label
      and private.editorial_period_covers(a.periods,'name',i.label,i.vintages)
  ), choices as materialized (
    select i.*,coalesce(i.decided,matched.target) as target,matched.uncertain
    from incoming i cross join lateral (
      select case when count(*) filter(where h.agrees)=1 then min(h.id::text) filter(where h.agrees)::uuid end as target,
        count(*) filter(where h.agrees)>1 or bool_or(h.missing) as uncertain
      from hits h where h.k=i.k
        -- A later reuse of the old label may already exist when the earlier
        -- vintage arrives. Discount it only if the sourced period covers
        -- the input and every dated observation of that namesake is outside.
        -- Unknown or overlapping vintages leave the ambiguity intact.
        and not exists (
          select from dated d where d.k=h.k and d.id<>h.id
            and (select bool_and(cardinality(a.vintages)>0 and not exists(
                   select from unnest(a.vintages) y
                   where private.editorial_period_covers(d.periods,'name',i.label,array[y])))
                 from anchored a where a.id=h.id and a.label=i.label))
    ) matched
  )
  select i.k,i.target,
    case
      when i.occurrences>1 then 'Duplicate cuvée key: give each definition a distinct ID'
      when i.decided is not null then null
      when i.label is null or i.color is null or i.region is null or i.appellation is null
        then 'Specify the cuvée name, color, region and appellation'
      when i.uncertain then 'Verify the cuvée: multiple candidates or missing product context'
      when exists(select from choices j where j.k<>i.k and (
        (j.target=i.target) or
        (j.label=i.label and j.color=i.color and j.region=i.region and j.appellation=i.appellation
          and (j.grade=i.grade or j.grade is null or i.grade is null))))
        then 'Overlapping cuvée definitions: verify distinct identities before sharing'
    end,i.usable_aliases
  from choices i
$$;

revoke all on function private.editorial_product_label(text),private.editorial_product_place(text,text),
  private.editorial_product_terms(jsonb,jsonb),
  private.editorial_period_covers(jsonb,text,text,integer[]),private.editorial_product_plan(jsonb,uuid,jsonb)
  from public,anon,authenticated,powersync_role,service_role;

-- Keep the existing source gates, producer/place intake, review precedence
-- and release creation. Replace only the product loop and alias admission.
do $migration$
declare
  d text:=pg_get_functiondef('private.common_library_intake_profile_identities(uuid)'::regprocedure);
  first_pos integer; last_pos integer;
begin
  d:=replace(d,'v_mapping jsonb; v_norm text;', 'v_mapping jsonb; v_norm text; plan record;');
  first_pos:=strpos(d,'  for c in select value from jsonb_array_elements(');
  last_pos:=strpos(d,'    v_name:=btrim(coalesce(c->>');
  if first_pos=0 or last_pos<first_pos then raise exception 'Unexpected intake loop'; end if;
  d:=left(d,first_pos-1)||$new$
  for plan in
    select t.*,j.value as definition
    from private.editorial_product_plan(d,v_producer,v_mapping) t
    join jsonb_array_elements(case when jsonb_typeof(d->'cuvees')='array'
      then d->'cuvees' else '[]' end) j on j.value->>'id'=t.profile_key
    where t.reason is null order by t.profile_key
  loop
    c:=plan.definition;
$new$||substr(d,last_pos);
  first_pos:=strpos(d,'    v_product:=nullif(v_mapping');
  last_pos:=strpos(d,$old$    insert into private.common_library_profile_canonical_intake(exchange_id,identity_kind,profile_key,canonical_id)
      values(p.id,'product'$old$);
  if first_pos=0 or last_pos<first_pos then raise exception 'Unexpected product resolver'; end if;
  d:=left(d,first_pos-1)||$new$
    if v_mapping#>>array['cuvees',v_key] is null and (
      exists(select from private.common_library_profile_identity_decisions z where z.exchange_id=p.id)
      or exists(select from private.drinking_window_profile_identity_batches z where z.exchange_id=p.id)) then continue; end if;
    v_product:=plan.product;
    if v_product is null then
      v_product:=gen_random_uuid();
      insert into public.wine_reference_entities(id,entity_type) values(v_product,'product');
      insert into public.wine_reference_products(id,producer_id,canonical_name) values(v_product,v_producer,v_name);
    end if;
$new$||substr(d,last_pos);
  d:=replace(d,$old$jsonb_build_array(c->>'name') || case$old$,$new$case$new$);
  d:=replace(d,'-- Dated historical names are not unconditional aliases.',
    $new$if not (private.editorial_product_label(v_name)=any(plan.permitted_aliases))
        or not exists(select from public.wine_reference_products x where x.id=v_product
          and private.editorial_product_label(x.canonical_name)=private.editorial_product_label(c->>'name'))
        then continue; end if;$new$);
  if strpos(d,'any(plan.permitted_aliases)')=0 or strpos(d,'jsonb_build_array(c->>''name'')')>0 then
    raise exception 'Unexpected alias admission';
  end if;
  -- Freeze completed intake, not downstream processing. A retry is not
  -- permission to reinterpret historical assignments or omissions.
  d:=replace(d,'-- Existing review decisions,', $new$
  if exists(select from private.common_library_profile_canonical_intake i where i.exchange_id=p.id)
     or exists(select from private.common_library_authorized_refresh_progress r
       where r.exchange_id=p.id and r.document_sha256=p.document_sha256 and r.outcome='done')
  then return; end if;
  -- Existing review decisions,$new$);
  execute d;
end $migration$;
-- An unresolved producer must not bypass the plan via the older fuzzy
-- reader. Explicit decisions (including empty maps) still take precedence.
do $migration$
declare d text; needle text;
begin
  d:=pg_get_functiondef('private.common_library_effective_profile_mappings(uuid)'::regprocedure);
  needle:='if v_producer is null then return private.common_library_effective_profile_mappings_pre_intake(p_id); end if;';
  if strpos(d,needle)=0 then raise exception 'Unexpected fallback'; end if;
  execute replace(d,needle,$new$if v_producer is null then
    if exists(select from private.common_library_owned_editorial_profiles where exchange_id=p_id) then return v_result; end if;
    return private.common_library_effective_profile_mappings_pre_intake(p_id);
  end if;$new$);

  -- Retain candidate suggestions before authorization. Once intake runs,
  -- mark ownership in this same transaction before any automatic staging,
  -- including when the producer itself was ambiguous. The existing final
  -- INSERT ... ON CONFLICT DO NOTHING remains idempotent.
  d:=pg_get_functiondef('public.share_owned_editorial_profiles(uuid[],boolean)'::regprocedure);
  needle:='perform private.common_library_intake_profile_identities(v_exchange);';
  if strpos(d,needle)=0 then raise exception 'Unexpected intake boundary'; end if;
  execute replace(d,needle,needle||$new$
    insert into private.common_library_owned_editorial_profiles(exchange_id,document_sha256,authorized_by)
      select id,document_sha256,auth.uid() from private.drinking_window_profile_exchanges where id=v_exchange
      on conflict do nothing;$new$);

  d:=pg_get_functiondef('public.get_common_library_producer_contribution_status(uuid)'::regprocedure);
  needle:='why:=case when product is null then ''Identity unresolved, conflicting or insufficiently documented'' else null end;';
  if strpos(d,needle)=0 then raise exception 'Unexpected contribution status'; end if;
  d:=replace(d,'declare d jsonb;', 'declare reasons jsonb; d jsonb;');
  d:=replace(d,'select version_id into workspace',$new$
  select jsonb_object_agg(t.profile_key,t.reason) into reasons
  from private.editorial_product_plan(d,(mapping->>'producer_id')::uuid,mapping) t
  where t.reason is not null and t.profile_key is not null;
  select version_id into workspace$new$);
  d:=replace(d,'when is_shared then null', $new$when is_shared then null
      when reasons ? (w->>'cuvee_id') then reasons->>(w->>'cuvee_id')$new$);
  execute replace(d,needle,$new$why:=case when product is null then
      coalesce(reasons->>(c->>'id'),'Verify the cuvée mapping, identity status and documentary sources') end;$new$);

  d:=pg_get_functiondef('private.common_library_processing_generation()'::regprocedure);
  needle:='''common_library_intake_profile_identities'',';
  if strpos(d,needle)=0 then raise exception 'Unexpected generation'; end if;
  execute replace(d,needle,needle||$new$
      'editorial_product_label','editorial_product_place','editorial_product_terms',
      'editorial_period_covers','editorial_product_plan',$new$);
end $migration$;

commit;
