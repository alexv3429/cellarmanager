begin;
-- A removal refers to the published fact, never to a fabricated replacement.
alter table private.common_library_fact_revision_changes
 drop constraint common_library_fact_revision_changes_action_check,
 drop constraint common_library_fact_revision_changes_check,
 alter column candidate_revision_id drop not null,
 alter column candidate_sha256 drop not null,
 add constraint common_library_fact_revision_changes_action_check check(action in ('add','modify','remove')),
 add constraint common_library_fact_revision_changes_shape_check check(
  (action='add' and previous_revision_id is null and previous_sha256 is null and candidate_revision_id is not null and candidate_sha256 is not null)
  or (action='modify' and previous_revision_id is not null and previous_sha256 is not null and candidate_revision_id is not null and candidate_sha256 is not null)
  or (action='remove' and previous_revision_id is not null and previous_sha256 is not null and candidate_revision_id is null and candidate_sha256 is null));

-- Removal has no candidate; its baseline, identity and source snapshot still
-- participate in the existing fingerprint and consistency checks.
do $$
declare v_definition text; v_old text; v_new text;
begin
 v_definition:=pg_catalog.pg_get_functiondef('private.common_library_fact_revision_issues(uuid)'::regprocedure);
 v_old:=$old$where c.version_id=p_version_id and private.common_library_fact_profile(c.candidate_revision_id) is distinct from$old$;
 v_new:=$new$where c.version_id=p_version_id and c.candidate_revision_id is not null and private.common_library_fact_profile(c.candidate_revision_id) is distinct from$new$;
 if pg_catalog.strpos(v_definition,v_old)=0 then raise exception 'Unexpected candidate scope check'; end if;
 v_definition:=pg_catalog.replace(v_definition,v_old,v_new);
 v_old:=$old$where c.version_id=p_version_id and not exists (select 1 from private.common_library_fact_review_decisions d$old$;
 v_new:=$new$where c.version_id=p_version_id and c.candidate_revision_id is not null and not exists (select 1 from private.common_library_fact_review_decisions d$new$;
 if pg_catalog.strpos(v_definition,v_old)=0 then raise exception 'Unexpected candidate review check'; end if;
 v_definition:=pg_catalog.replace(v_definition,v_old,v_new);
 v_old:=$old$where c.version_id=p_version_id and not private.common_library_fact_has_reusable_support(c.candidate_revision_id)$old$;
 v_new:=$new$where c.version_id=p_version_id and c.candidate_revision_id is not null and not private.common_library_fact_has_reusable_support(c.candidate_revision_id)$new$;
 if pg_catalog.strpos(v_definition,v_old)=0 then raise exception 'Unexpected candidate source check'; end if;
 v_definition:=pg_catalog.replace(v_definition,v_old,v_new);
 v_old:=$old$    union all select 'stale_previous',c.previous_revision_id from private.common_library_fact_revision_changes c$old$;
 v_new:=$new$    union all select 'previous_scope_changed',c.previous_revision_id from private.common_library_fact_revision_changes c
      where c.version_id=p_version_id and c.action='remove' and private.common_library_fact_profile(c.previous_revision_id) is distinct from
        pg_catalog.jsonb_build_object('kind',v_lineage.profile_kind,'id',v_lineage.profile_id)
    union all select 'stale_previous',c.previous_revision_id from private.common_library_fact_revision_changes c$new$;
 if pg_catalog.strpos(v_definition,v_old)=0 then raise exception 'Unexpected previous fact check'; end if;
 execute pg_catalog.replace(v_definition,v_old,v_new);

 -- Exclude the absent candidate from all three manifest set operations.
 v_definition:=pg_catalog.pg_get_functiondef('private.materialize_common_library_fact_revision(uuid,text)'::regprocedure);
 v_old:=$old$union select c.candidate_revision_id from private.common_library_fact_revision_changes c where c.version_id=p_version_id$old$;
 v_new:=$new$union select c.candidate_revision_id from private.common_library_fact_revision_changes c where c.version_id=p_version_id and c.candidate_revision_id is not null$new$;
 if (length(v_definition)-length(pg_catalog.replace(v_definition,v_old,'')))<>2*length(v_old) then
  raise exception 'Unexpected fact manifest comparison'; end if;
 v_definition:=pg_catalog.replace(v_definition,v_old,v_new);
 v_old:=$old$union select p_version_id,c.candidate_revision_id from private.common_library_fact_revision_changes c where c.version_id=p_version_id;$old$;
 v_new:=$new$union select p_version_id,c.candidate_revision_id from private.common_library_fact_revision_changes c where c.version_id=p_version_id and c.candidate_revision_id is not null;$new$;
 if pg_catalog.strpos(v_definition,v_old)=0 then raise exception 'Unexpected fact manifest insertion'; end if;
 execute pg_catalog.replace(v_definition,v_old,v_new);

 v_definition:=pg_catalog.pg_get_functiondef('public.preview_common_library_fact_revision(uuid)'::regprocedure);
 v_old:=$old$'removals',0,'unchanged'$old$;
 v_new:=$new$'removals',count(*) filter(where action='remove'),'unchanged'$new$;
 if pg_catalog.strpos(v_definition,v_old)=0 then raise exception 'Unexpected fact impact summary'; end if;
 execute pg_catalog.replace(v_definition,v_old,v_new);
end;
$$;

create function public.get_common_library_fact_removal(p_revision_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_profile jsonb; v_hash text;
begin
 perform private.require_enrichment_curator(auth.uid(),'drinking-window');
 if not exists(select 1 from private.common_library_fact_version_members m
  join public.drinking_window_reference_versions v on v.id=m.version_id and v.status='active' where m.revision_id=p_revision_id) then
  raise exception using errcode='23514', message='Choose a currently published information item';
 end if;
 v_profile:=private.common_library_fact_profile(p_revision_id);
 v_hash:=private.common_library_fact_review_fingerprint(p_revision_id);
 if v_profile is null or v_profile->>'id' is null or v_hash is null then
  raise exception using errcode='23514', message='The common profile identity is incomplete'; end if;
 return pg_catalog.jsonb_build_object('revision_id',p_revision_id,'content_sha256',v_hash,
  'profile_kind',v_profile->>'kind','profile_id',v_profile->>'id','published',true);
end;
$$;
create function public.prepare_common_library_fact_removal(p_request_id uuid,p_revision_id uuid,p_expected_sha256 text,p_reason text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_user uuid:=auth.uid(); v_fact jsonb; v_created jsonb; v_version uuid; v_id uuid;
begin
 perform private.require_enrichment_curator(v_user,'drinking-window');
 if p_request_id is null or length(pg_catalog.btrim(coalesce(p_reason,''))) not between 10 and 2000 then
  raise exception using errcode='22023', message='Explain why the information should be removed'; end if;
 lock table public.drinking_window_reference_versions in share row exclusive mode;
 lock table public.common_library_fact_revisions,public.common_library_narrative_facts,public.common_library_grape_facts,
  public.common_library_structure_facts,public.common_library_structure_details,public.common_library_structure_aromas,
  public.common_library_fact_evidence,public.enrichment_evidence,public.enrichment_sources,public.enrichment_source_policies,
  public.enrichment_curator_eligibilities in share mode;
 perform private.require_enrichment_curator(v_user,'drinking-window');
 v_fact:=public.get_common_library_fact_removal(p_revision_id);
 if p_expected_sha256 is null or p_expected_sha256 is distinct from v_fact->>'content_sha256' then
  raise exception using errcode='40001', message='The published information changed; review it again'; end if;
 v_created:=private.prepare_drinking_window_revision(p_request_id,v_fact->>'profile_kind',(v_fact->>'profile_id')::uuid);
 v_version:=(v_created->>'version_id')::uuid;
 if (v_created->>'reused')::boolean then
  if exists(select 1 from private.drinking_window_version_lineage l where l.version_id=v_version
   and l.base_version_id is distinct from (select id from public.drinking_window_reference_versions where status='active')) then
   raise exception using errcode='40001', message='The published baseline changed; prepare a fresh revision'; end if;
  if (select count(*) from private.common_library_fact_revision_changes where version_id=v_version)<>1 or not exists(
   select 1 from private.common_library_fact_revision_changes c where c.version_id=v_version and c.action='remove'
    and c.previous_revision_id=p_revision_id and c.previous_sha256=p_expected_sha256 and c.curator_id=v_user
    and c.rationale=pg_catalog.btrim(p_reason)) then
   raise exception using errcode='23514', message='This request already describes another revision'; end if;
  return pg_catalog.jsonb_build_object('version_id',v_version,'published',false,'reused',true);
 end if;
 insert into private.common_library_fact_revision_changes(version_id,action,previous_revision_id,previous_sha256,
  candidate_revision_id,candidate_sha256,curator_id,rationale)
 values(v_version,'remove',p_revision_id,p_expected_sha256,null,null,v_user,pg_catalog.btrim(p_reason)) returning id into v_id;
 return pg_catalog.jsonb_build_object('version_id',v_version,'change_id',v_id,'published',false,'reused',false);
end;
$$;
revoke all on function public.get_common_library_fact_removal(uuid),public.prepare_common_library_fact_removal(uuid,uuid,text,text)
 from public,anon,authenticated,powersync_role,service_role;
grant execute on function public.get_common_library_fact_removal(uuid),public.prepare_common_library_fact_removal(uuid,uuid,text,text) to authenticated;
commit;
