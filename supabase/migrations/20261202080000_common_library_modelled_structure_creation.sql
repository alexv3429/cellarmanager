begin;
-- A curator can also create a modelled sensory profile directly in the
-- library. This is a draft with no evidence, review or publication attached.
create function public.create_common_library_modelled_structure(
 p_request_id uuid,p_subject_kind text,p_subject_id uuid,p_body numeric,p_acidity numeric,p_tannin numeric,
 p_sweetness numeric,p_alcohol numeric,p_freshness numeric,p_savory numeric,p_concentration numeric,
 p_aromas text[],p_model_confidence text,p_language text,p_first integer,p_last integer,p_color text
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_result jsonb; v_hash text; v_item text; v_ordinal integer:=0; v_id uuid;
begin
 perform private.require_enrichment_curator(auth.uid(),'drinking-window');
 if p_aromas is null or pg_catalog.cardinality(p_aromas)>100 or exists(select 1 from pg_catalog.unnest(p_aromas) a
   where a is null or length(pg_catalog.btrim(a)) not between 1 and 150) then
  raise exception using errcode='22023', message='Check the aroma list';
 end if;
 if p_model_confidence is not null and p_model_confidence not in ('low','medium','high') then
  raise exception using errcode='22023', message='Choose a valid confidence level';
 end if;
 v_hash:=pg_catalog.encode(extensions.digest(pg_catalog.convert_to(pg_catalog.jsonb_build_object(
  'family','new_modelled_structure','subject_kind',p_subject_kind,'subject_id',p_subject_id,
  'body',p_body,'acidity',p_acidity,'tannin',p_tannin,'sweetness',p_sweetness,'alcohol',p_alcohol,
  'freshness',p_freshness,'savory',p_savory,'concentration',p_concentration,'aromas',p_aromas,
  'model_confidence',p_model_confidence,'language',p_language,'first',p_first,'last',p_last,'color',p_color)::text,'UTF8'),'sha256'),'hex');
 v_result:=private.prepare_common_library_fact_root(p_request_id,v_hash,p_subject_kind,p_subject_id,'structure','editorial_estimate',
  p_first,p_last,p_color,null,null);
 if not (v_result->>'reused')::boolean then
  v_id:=(v_result->>'revision_id')::uuid;
  insert into public.common_library_structure_facts(revision_id,body,acidity,tannin,sweetness,alcohol,freshness,savory)
   values(v_id,p_body,p_acidity,p_tannin,p_sweetness,p_alcohol,p_freshness,p_savory);
  insert into public.common_library_structure_details(revision_id,concentration,model_confidence,interpretation,language)
   values(v_id,p_concentration,p_model_confidence,'modelled_hypothesis',p_language);
  foreach v_item in array p_aromas loop
   v_ordinal:=v_ordinal+1;
   insert into public.common_library_structure_aromas(revision_id,position,aroma_name) values(v_id,v_ordinal,v_item);
  end loop;
 end if;
 return v_result || pg_catalog.jsonb_build_object('published',false);
end;
$$;
revoke all on function public.create_common_library_modelled_structure(uuid,text,uuid,numeric,numeric,numeric,numeric,numeric,numeric,numeric,numeric,text[],text,text,integer,integer,text)
 from public,anon,authenticated,powersync_role,service_role;
grant execute on function public.create_common_library_modelled_structure(uuid,text,uuid,numeric,numeric,numeric,numeric,numeric,numeric,numeric,numeric,text[],text,text,integer,integer,text)
 to authenticated;
commit;
