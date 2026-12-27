-- A known optimum does not imply a known first tasting or readiness today.
-- Keep the existing score and thresholds; only qualify the unsupported text.
begin;
create or replace function private.library_score_pairing(
 p_traits jsonb,p_attributes jsonb,p_decision jsonb,p_style text,p_verdict text
) returns jsonb language sql stable set search_path='' as $$
 with score as (
  select private.score_wine_pairing(p_traits,p_attributes,p_decision->>'state',p_style,p_verdict) value
 ), adjusted as (
  select case when p_decision->>'state' is null and p_decision->>'best_start_year' is not null
    and p_decision->>'best_end_year' is not null then jsonb_set(value,'{cautions}',
      coalesce((select jsonb_agg(case when item.value #>> '{}' = 'No maturity window is available, so readiness is uncertain.'
       then to_jsonb('The optimum interval is known, but readiness is uncertain.'::text) else item.value end order by item.ordinality)
       from jsonb_array_elements(coalesce(value->'cautions','[]'::jsonb)) with ordinality item(value,ordinality)),'[]'::jsonb))
    else value end value from score
 )
 select value || jsonb_build_object('maturity_version',p_decision->'decision_version') from adjusted
$$;
-- Older supported readers use the same decision and warning semantics.
do $patch$
declare original text:=pg_get_functiondef('public.get_pairing_suggestions_v1(uuid,text,jsonb,text[],text,integer)'::regprocedure); body text;
begin
 body:=replace(original, $old$private.score_wine_pairing(
                library.traits,
                v_attributes,
                decision.maturity ->> 'state',$old$,
  $new$private.library_score_pairing(
                library.traits,
                v_attributes,
                decision.maturity,$new$);
 if body=original or (length(body)-length(replace(body,'private.library_score_pairing(','')))/length('private.library_score_pairing(')<>2 then
   raise exception 'Unexpected legacy pairing score calls'; end if;
 execute body;
end;
$patch$;
commit;
