begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions, pg_catalog;
select no_plan();
create function pg_temp.result(decision jsonb) returns jsonb language sql as $$
 select private.library_score_pairing(
 '{"body":2,"acidity":3,"tannin":1,"sweetness":0,"alcohol":2,"freshness":3,"savory":2,"concentration":2}'::jsonb,
 '{"intensity":2,"acidity":2,"fat":1,"salt":1,"sweetness":0,"spice":0,"umami":1,"protein":1,"fish":0}'::jsonb,
 decision,null,null)
$$;
select ok(pg_temp.result('{"state":null,"best_start_year":2030,"best_end_year":2032}')::text like '%The optimum interval is known, but readiness is uncertain.%','Known interval is not described as absent');
select ok(pg_temp.result('{"state":null,"best_start_year":2030,"best_end_year":2032}')::text not like '%No maturity window is available%','Known interval removes the misleading caution');
select ok(pg_temp.result('{"state":null}')::text like '%No maturity window is available%','Actually missing window retains its caution');
select is(pg_temp.result('{"state":null,"best_start_year":2030,"best_end_year":2032}')->>'score',pg_temp.result('{"state":null}')->>'score','A wording correction does not change the score');
select * from finish();
rollback;
