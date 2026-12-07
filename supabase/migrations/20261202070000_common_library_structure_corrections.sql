begin;

-- The original editor cannot represent concentration, aromas or the model's
-- provenance. It must not silently erase them from a correction.
do $$
declare v_def text; v_old text:=$old$  v_hash:=pg_catalog.encode(extensions.digest(pg_catalog.convert_to(pg_catalog.jsonb_build_object(
    'family','structure'$old$;
 v_new text:=$new$  if p_predecessor_id is not null and exists(select 1 from public.common_library_structure_details where revision_id=p_predecessor_id) then
    raise exception using errcode='23514', message='Use the complete sensory correction editor';
  end if;
  v_hash:=pg_catalog.encode(extensions.digest(pg_catalog.convert_to(pg_catalog.jsonb_build_object(
    'family','structure'$new$;
begin
 v_def:=pg_catalog.pg_get_functiondef('public.create_common_library_structure_draft(uuid,text,uuid,text,numeric,numeric,numeric,numeric,numeric,numeric,numeric,integer,integer,text,numeric,uuid)'::regprocedure);
 if pg_catalog.strpos(v_def,v_old)=0 then raise exception 'Unexpected sensory draft editor'; end if;
 execute pg_catalog.replace(v_def,v_old,v_new);
end;
$$;

create function public.correct_common_library_modelled_structure(
 p_request_id uuid,p_predecessor_id uuid,p_body numeric,p_acidity numeric,p_tannin numeric,p_sweetness numeric,
 p_alcohol numeric,p_freshness numeric,p_savory numeric,p_concentration numeric,p_aromas text[]
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_previous public.common_library_fact_revisions%rowtype; v_details public.common_library_structure_details%rowtype;
 v_result jsonb; v_hash text; v_item text; v_ordinal integer:=0; v_id uuid;
begin
 perform private.require_enrichment_curator(auth.uid(),'drinking-window');
 select * into v_previous from public.common_library_fact_revisions where id=p_predecessor_id for share;
 select * into v_details from public.common_library_structure_details where revision_id=p_predecessor_id for share;
 if v_previous.id is null or v_previous.fact_family<>'structure' or v_previous.review_status<>'reviewed'
   or v_details.revision_id is null or v_previous.assertion_origin<>'editorial_estimate' then
  raise exception using errcode='22023', message='Choose a reviewed modelled sensory profile';
 end if;
 if p_aromas is null or pg_catalog.cardinality(p_aromas)>100 or exists(select 1 from pg_catalog.unnest(p_aromas) a
   where a is null or length(pg_catalog.btrim(a)) not between 1 and 150) then
  raise exception using errcode='22023', message='Check the aroma list';
 end if;
 v_hash:=pg_catalog.encode(extensions.digest(pg_catalog.convert_to(pg_catalog.jsonb_build_object(
  'family','modelled_structure','predecessor',p_predecessor_id,'body',p_body,'acidity',p_acidity,'tannin',p_tannin,
  'sweetness',p_sweetness,'alcohol',p_alcohol,'freshness',p_freshness,'savory',p_savory,
  'concentration',p_concentration,'aromas',p_aromas,'metadata',pg_catalog.to_jsonb(v_details)-'revision_id')::text,'UTF8'),'sha256'),'hex');
 v_result:=private.prepare_common_library_fact_root(p_request_id,v_hash,v_previous.subject_kind,
  coalesce(v_previous.wine_entity_id,v_previous.place_id),'structure',v_previous.assertion_origin,
  v_previous.first_vintage_year,v_previous.last_vintage_year,v_previous.wine_color,v_previous.confidence,p_predecessor_id);
 if not (v_result->>'reused')::boolean then
  v_id:=(v_result->>'revision_id')::uuid;
  insert into public.common_library_structure_facts(revision_id,body,acidity,tannin,sweetness,alcohol,freshness,savory)
   values(v_id,p_body,p_acidity,p_tannin,p_sweetness,p_alcohol,p_freshness,p_savory);
  insert into public.common_library_structure_details(revision_id,concentration,model_confidence,interpretation,language,source_scope,source_interpretation)
   values(v_id,p_concentration,v_details.model_confidence,v_details.interpretation,v_details.language,
    v_details.source_scope,v_details.source_interpretation);
  foreach v_item in array p_aromas loop
   v_ordinal:=v_ordinal+1;
   insert into public.common_library_structure_aromas(revision_id,position,aroma_name) values(v_id,v_ordinal,v_item);
  end loop;
 end if;
 return v_result || pg_catalog.jsonb_build_object('published',false);
end;
$$;
revoke all on function public.correct_common_library_modelled_structure(uuid,uuid,numeric,numeric,numeric,numeric,numeric,numeric,numeric,numeric,text[])
 from public,anon,authenticated,powersync_role,service_role;
grant execute on function public.correct_common_library_modelled_structure(uuid,uuid,numeric,numeric,numeric,numeric,numeric,numeric,numeric,numeric,text[])
 to authenticated;
commit;
