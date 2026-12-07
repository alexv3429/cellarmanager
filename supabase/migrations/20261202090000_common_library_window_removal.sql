begin;
-- Removing a published window is a proposed, profile-scoped revision. It
-- never removes the historical row, sources, other profiles or cellar data.
create function public.get_common_library_window_removal(p_row_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_row public.drinking_window_reference_rows%rowtype; v_active uuid; v_kind text; v_profile uuid;
begin
 perform private.require_enrichment_curator(auth.uid(),'drinking-window');
 select * into v_row from public.drinking_window_reference_rows where id=p_row_id;
 select id into v_active from public.drinking_window_reference_versions where status='active';
 if v_row.id is null or v_active is null or not private.drinking_window_version_contains(v_active,v_row.id) then
  raise exception using errcode='23514', message='Choose a currently published window'; end if;
 v_kind:=case when v_row.scope in ('release','producer_appellation','producer_region') then 'producer'
  when v_row.scope='appellation' then 'appellation' else 'region' end;
 v_profile:=case v_kind when 'producer' then v_row.producer_id when 'appellation' then v_row.appellation_id else v_row.region_id end;
 if v_profile is null then raise exception using errcode='23514', message='The canonical profile is incomplete'; end if;
 return pg_catalog.jsonb_build_object('row_id',v_row.id,'subject_sha256',private.drinking_window_selective_subject_hash(v_row.id),
  'profile_kind',v_kind,'profile_id',v_profile,'first_trial_year',v_row.first_trial_year,
  'best_start_year',v_row.best_start_year,'best_end_year',v_row.best_end_year,'published',true);
end;
$$;

-- Show the existing window's provenance for a removal, which has no
-- proposed replacement row. The same source links are never copied.
do $$
declare v_definition text; v_old text; v_new text;
begin
 v_definition:=pg_catalog.pg_get_functiondef('public.preview_common_library_revision(uuid)'::regprocedure);
 v_old:=$old$where link.version_id=candidate.version_id and (link.reference_row_id=candidate.id
        or link.ageing_group_id=candidate.ageing_group_id or link.membership_id in (
          select member.id from public.drinking_window_ageing_group_memberships member
          where member.version_id=candidate.version_id and member.group_id=candidate.ageing_group_id))$old$;
 v_new:=$new$where link.version_id=coalesce(candidate.version_id,previous.version_id)
       and (link.reference_row_id=coalesce(candidate.id,previous.id)
        or link.ageing_group_id=case when candidate.id is not null then candidate.ageing_group_id else previous.ageing_group_id end or link.membership_id in (
          select member.id from public.drinking_window_ageing_group_memberships member
          where member.version_id=coalesce(candidate.version_id,previous.version_id)
            and member.group_id=case when candidate.id is not null then candidate.ageing_group_id else previous.ageing_group_id end))$new$;
 if (length(v_definition)-length(pg_catalog.replace(v_definition,v_old,'')))<>length(v_old) then
  raise exception 'Unexpected selective preview source definition';
 end if;
 execute pg_catalog.replace(v_definition,v_old,v_new);
end;
$$;
create function public.prepare_common_library_window_removal(p_request_id uuid,p_row_id uuid,p_expected_sha256 text,p_reason text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_user uuid:=auth.uid(); v_candidate jsonb; v_created jsonb; v_change jsonb; v_version uuid;
begin
 perform private.require_enrichment_curator(v_user,'drinking-window');
 if p_request_id is null or length(pg_catalog.btrim(coalesce(p_reason,''))) not between 10 and 2000 then
  raise exception using errcode='22023', message='Explain why the window should be removed';
 end if;
 lock table public.drinking_window_reference_versions in share row exclusive mode;
 v_candidate:=public.get_common_library_window_removal(p_row_id);
 if p_expected_sha256 is null or p_expected_sha256 is distinct from v_candidate->>'subject_sha256' then
  raise exception using errcode='40001', message='The published window changed; review it again';
 end if;
 v_created:=private.prepare_drinking_window_revision(p_request_id,v_candidate->>'profile_kind',(v_candidate->>'profile_id')::uuid);
 v_version:=(v_created->>'version_id')::uuid;
 if (v_created->>'reused')::boolean then
  if exists(select 1 from private.drinking_window_version_lineage l where l.version_id=v_version
   and l.base_version_id is distinct from (select id from public.drinking_window_reference_versions where status='active')) then
   raise exception using errcode='40001', message='The published baseline changed; prepare a fresh revision';
  end if;
  if (select count(*) from private.drinking_window_revision_changes where version_id=v_version)<>1 or not exists(
   select 1 from private.drinking_window_revision_changes c join private.drinking_window_revision_change_notes n on n.change_id=c.id
   where c.version_id=v_version and c.action='remove' and c.previous_row_id=p_row_id and c.previous_sha256=p_expected_sha256
    and n.curator_id=v_user and n.rationale=pg_catalog.btrim(p_reason)) then
   raise exception using errcode='23514', message='This request already describes another revision';
  end if;
  return private.preview_drinking_window_revision(v_version) || pg_catalog.jsonb_build_object('reused',true);
 end if;
 v_change:=private.stage_drinking_window_revision_change(v_version,'remove',p_row_id,p_expected_sha256,null,null);
 perform private.record_drinking_window_revision_change_reason((v_change->>'change_id')::uuid,p_reason);
 return private.preview_drinking_window_revision(v_version) || pg_catalog.jsonb_build_object('reused',false);
end;
$$;
revoke all on function public.get_common_library_window_removal(uuid),
 public.prepare_common_library_window_removal(uuid,uuid,text,text) from public,anon,authenticated,powersync_role,service_role;
grant execute on function public.get_common_library_window_removal(uuid),
 public.prepare_common_library_window_removal(uuid,uuid,text,text) to authenticated;
commit;
