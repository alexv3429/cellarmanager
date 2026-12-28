begin;

-- These read-only functions run inside security-definer loops, once or more
-- per wine. As in 269, cache the query plans per connection, never the rows.
-- Each invocation still checks the current snapshot, grants and generations.
do $plans$
declare
  reader regprocedure;
  definition text;
  query text;
  returns_rows boolean;
  body text;
begin
  foreach reader in array array[
    'private.common_library_cached_wine(uuid)'::regprocedure,
    'private.drinking_window_version_rows(uuid,uuid,text,integer)'::regprocedure,
    'private.drinking_window_place_contains(uuid,uuid)'::regprocedure,
    'private.library_admitted_claims(uuid)'::regprocedure
  ] loop
    select pg_get_functiondef(oid),prosrc,proretset into strict definition,query,returns_rows
    from pg_proc where oid=reader and prolang=(select oid from pg_language where lanname='sql')
      and provolatile='s';
    body := case when returns_rows then 'begin return query ' || rtrim(query,E' \n;') || '; end'
      else 'begin return (' || rtrim(query,E' \n;') || '); end' end;
    execute replace(replace(definition,'LANGUAGE sql','LANGUAGE plpgsql'),query,body);
  end loop;
end $plans$;

-- The final batch always computes storage from the effective decision (or
-- the household's explicit purpose). The intermediate legacy projection's
-- three placement fields are unconditionally replaced. Do not fetch a stale
-- placement or walk the entire cellar capacity for every ranked wine.
do $patch$
declare original text; body text;
begin
  original:=pg_get_functiondef('private.household_maturity_legacy_batch(uuid,uuid[])'::regprocedure);
  body:=replace(original, $old$        left join public.wine_enrichment_projections storage
          on storage.household_id = wine.household_id
         and storage.wine_id = wine.id
         and storage.projection_type = 'storage'
         and storage.context_key = ''
         and storage.status = 'current' and private.maturity_projection_applicable(storage.id,wine)$old$, '');
  if body=original or strpos(body,'storage.recommendation as storage_recommendation')=0
     or strpos(body,'private.maturity_projection_applicable(maturity.id,wine)')=0 then
    raise exception 'Unexpected legacy maturity reader';
  end if;
  execute replace(body,'storage.recommendation as storage_recommendation','null::jsonb as storage_recommendation');
end $patch$;

-- Structure lookup uses the same product resolver as traits. Materialize
-- its necessary condition once per ranking, not a second unrestricted product
-- search across every bottle. Membership, scope, profile eligibility, local
-- characteristics and every competing wine remain in the original query.
do $pairing$
declare
  reader regprocedure;
  original text;
  body text;
begin
  foreach reader in array array[
    'public.get_dinner_pairing_suggestions(uuid,text,jsonb,text[],text,uuid[],integer)'::regprocedure,
    'public.get_dinner_pairing_with_origin(uuid,text,jsonb,text[],text,uuid[],integer,uuid)'::regprocedure
  ] loop
    original := pg_get_functiondef(reader);
    body := replace(original,
      'private.library_wine_traits(w.id,w.id in (select private.library_candidate_wines(p_household_id))) characteristics',
      'private.library_wine_traits(w.id,w.id in (select * from documentary_wines)) characteristics');
    body := replace(body, '), profiles as materialized (',
      '), documentary_wines as materialized (select private.library_candidate_wines(p_household_id)),
      profiles as materialized (');
    body := replace(body,'private.library_structure_for(wine_id,v_structures,characteristics)',
      'case when wine_id in (select * from documentary_wines) then private.library_structure_for(wine_id,v_structures,characteristics) end');
    if strpos(body,'w.id in (select * from documentary_wines)')=0 or strpos(body,'documentary_wines as materialized')=0
       or strpos(body,'case when wine_id in (select * from documentary_wines)')=0 then
      raise exception 'Unexpected pairing query: %',reader;
    end if;
    execute body;
  end loop;
end $pairing$;

commit;
