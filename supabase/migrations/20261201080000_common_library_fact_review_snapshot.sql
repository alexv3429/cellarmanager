begin;

-- Bind the curator's displayed draft to the same snapshot used for approval.
-- The reader already checks the curator grant.  The fingerprint includes the
-- typed fact, all links and current source policies; it exposes no cellar data.
do $migration$
declare
  v_definition text;
  v_old text := $old$'id',r.id,'family',r.fact_family,'origin',r.assertion_origin,'status',r.review_status,$old$;
  v_new text := $new$'id',r.id,'family',r.fact_family,'origin',r.assertion_origin,'status',r.review_status,
      'review_sha256',case when r.review_status='draft' then private.common_library_fact_review_fingerprint(r.id) else null end,$new$;
begin
  select pg_catalog.pg_get_functiondef('public.get_common_library_subject_facts(text,uuid,integer,integer)'::regprocedure) into v_definition;
  if v_definition is null or (length(v_definition)-length(replace(v_definition,v_old,'')))<>length(v_old) then
    raise exception 'Common fact reader changed; refusing unsafe review snapshot replacement';
  end if;
  execute replace(v_definition,v_old,v_new);
end;
$migration$;

commit;
