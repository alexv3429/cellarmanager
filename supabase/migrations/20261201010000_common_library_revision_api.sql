begin;

-- These endpoints expose only common-reference information to an authorized
-- curator. Candidate and baseline fingerprints make the user's comparison
-- explicit and prevent a stale selection from overwriting a newer release.
create function public.get_common_library_revision_candidate(p_row_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_row public.drinking_window_reference_rows%rowtype; v_previous public.drinking_window_reference_rows%rowtype;
  v_active uuid; v_kind text; v_profile uuid; v_count integer;
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  select r.* into v_row from public.drinking_window_reference_rows r
    join public.drinking_window_reference_versions v on v.id=r.version_id
    where r.id=p_row_id and v.status='draft';
  if not found then raise exception using errcode='22023', message='Choose a window in preparation'; end if;
  v_kind := case when v_row.scope in ('release','producer_appellation','producer_region') then 'producer'
    when v_row.scope='appellation' then 'appellation' else 'region' end;
  v_profile := case v_kind when 'producer' then v_row.producer_id
    when 'appellation' then v_row.appellation_id else v_row.region_id end;
  if v_profile is null then raise exception using errcode='23514', message='The canonical profile is incomplete'; end if;
  select id into v_active from public.drinking_window_reference_versions where status='active';
  select count(*) into v_count from private.drinking_window_version_rows(v_active,v_row.region_id,v_row.wine_color,v_row.vintage_year) r
    where private.drinking_window_row_identity_key(r.id)=private.drinking_window_row_identity_key(v_row.id);
  if v_count>1 then raise exception using errcode='23514', message='Several published windows match; resolve the conflict first'; end if;
  select r.* into v_previous from private.drinking_window_version_rows(v_active,v_row.region_id,v_row.wine_color,v_row.vintage_year) r
    where private.drinking_window_row_identity_key(r.id)=private.drinking_window_row_identity_key(v_row.id);
  return pg_catalog.jsonb_build_object('candidate_id',v_row.id,'candidate_sha256',private.drinking_window_selective_subject_hash(v_row.id),
    'profile_kind',v_kind,'profile_id',v_profile,'scope',v_row.scope,'vintage_year',v_row.vintage_year,
    'format_ml',v_row.format_ml,'first_trial_year',v_row.first_trial_year,'best_start_year',v_row.best_start_year,
    'best_end_year',v_row.best_end_year,'previous_id',v_previous.id,
    'previous_sha256',case when v_previous.id is null then null else private.drinking_window_selective_subject_hash(v_previous.id) end,
    'previous_first_trial_year',v_previous.first_trial_year,'previous_best_start_year',v_previous.best_start_year,
    'previous_best_end_year',v_previous.best_end_year,
    'unchanged',case when v_previous.id is null then false else
      private.drinking_window_semantic_hash(v_previous.id)=private.drinking_window_semantic_hash(v_row.id) end);
end;
$$;

create function public.prepare_common_library_revision(
  p_request_id uuid,p_candidate_id uuid,p_candidate_sha256 text,p_previous_id uuid,p_previous_sha256 text,p_rationale text
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_user uuid := auth.uid(); v_candidate jsonb; v_created jsonb; v_change jsonb; v_version uuid;
begin
  perform private.require_enrichment_curator(v_user,'drinking-window');
  v_candidate := public.get_common_library_revision_candidate(p_candidate_id);
  if v_candidate->>'candidate_sha256' is distinct from p_candidate_sha256
    or (v_candidate->>'previous_id')::uuid is distinct from p_previous_id
    or v_candidate->>'previous_sha256' is distinct from p_previous_sha256 then
    raise exception using errcode='40001', message='The comparison changed; review it again';
  end if;
  if (v_candidate->>'unchanged')::boolean then
    raise exception using errcode='23514', message='The proposed window is unchanged';
  end if;
  v_created := private.prepare_drinking_window_revision(p_request_id,v_candidate->>'profile_kind',(v_candidate->>'profile_id')::uuid);
  v_version := (v_created->>'version_id')::uuid;
  if (v_created->>'reused')::boolean then
    if (select count(*) from private.drinking_window_revision_changes where version_id=v_version)<>1
      or not exists (select 1 from private.drinking_window_revision_changes c
        join private.drinking_window_revision_change_notes n on n.change_id=c.id
        where c.version_id=v_version and c.candidate_row_id=p_candidate_id and c.candidate_sha256=p_candidate_sha256
          and c.previous_row_id is not distinct from p_previous_id and c.previous_sha256 is not distinct from p_previous_sha256
          and n.curator_id=v_user and n.rationale=pg_catalog.btrim(p_rationale)) then
      raise exception using errcode='23514', message='This request already describes another revision';
    end if;
    return private.preview_drinking_window_revision(v_version);
  end if;
  v_change := private.stage_drinking_window_revision_change(v_version,
    case when p_previous_id is null then 'add' else 'modify' end,p_previous_id,p_previous_sha256,
    p_candidate_id,p_candidate_sha256);
  perform private.record_drinking_window_revision_change_reason((v_change->>'change_id')::uuid,p_rationale);
  return private.preview_drinking_window_revision(v_version);
end;
$$;

create function public.get_common_library_selective_revisions()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  return pg_catalog.jsonb_build_object('items',coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
    'version_id',v.id,'version_number',v.version_number,'profile_kind',l.profile_kind,'profile_id',l.profile_id,
    'profile_name',case when l.profile_kind='producer' then
      (select p.canonical_name from public.wine_reference_producers p where p.id=l.profile_id)
      else (select p.canonical_name from public.enrichment_places p where p.id=l.profile_id) end,
    'change_count',(select count(*) from private.drinking_window_revision_changes c where c.version_id=v.id)
  ) order by v.version_number desc) from public.drinking_window_reference_versions v
  join private.drinking_window_version_lineage l on l.version_id=v.id
  where v.status='draft' and l.profile_kind in ('producer','appellation','region')),'[]'::jsonb));
end;
$$;

-- Add another explicitly selected window to the same profile revision.
-- The source and previous-state hashes are checked again in the transaction.
create function public.add_common_library_revision_candidate(
  p_version_id uuid,p_candidate_id uuid,p_candidate_sha256 text,p_previous_id uuid,p_previous_sha256 text,p_rationale text
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_candidate jsonb; v_change jsonb;
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  v_candidate := public.get_common_library_revision_candidate(p_candidate_id);
  if v_candidate->>'candidate_sha256' is distinct from p_candidate_sha256
    or (v_candidate->>'previous_id')::uuid is distinct from p_previous_id
    or v_candidate->>'previous_sha256' is distinct from p_previous_sha256 then
    raise exception using errcode='40001', message='The comparison changed; review it again';
  end if;
  if (v_candidate->>'unchanged')::boolean then
    raise exception using errcode='23514', message='The proposed window is unchanged';
  end if;
  v_change := private.stage_drinking_window_revision_change(p_version_id,
    case when p_previous_id is null then 'add' else 'modify' end,p_previous_id,p_previous_sha256,
    p_candidate_id,p_candidate_sha256);
  perform private.record_drinking_window_revision_change_reason((v_change->>'change_id')::uuid,p_rationale);
  return private.preview_drinking_window_revision(p_version_id);
end;
$$;

create function public.preview_common_library_revision(p_version_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_preview jsonb; v_changes jsonb;
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  v_preview := private.preview_drinking_window_revision(p_version_id);
  select coalesce(pg_catalog.jsonb_agg(change.value || pg_catalog.jsonb_build_object(
    'producer_name',producer.canonical_name,'product_name',product.canonical_name,
    'appellation_name',appellation.canonical_name,'region_name',region.canonical_name,
    'change_reason',(select n.rationale from private.drinking_window_revision_change_notes n
      where n.change_id=(change.value->>'change_id')::uuid order by n.id desc limit 1),
    'sources',coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
      'name',source.source_name,'url',evidence.source_record_url,'part',link.claim_part,
      'role',link.evidence_role,'review_status',evidence.review_status,'reuse_right',policy.cross_household_reuse_right)
      order by source.source_name,link.id)
      from public.drinking_window_reference_evidence link
      join public.enrichment_evidence evidence on evidence.id=link.evidence_id
      join public.enrichment_sources source on source.id=evidence.source_id
      join public.enrichment_source_policies policy on policy.id=evidence.source_policy_id
      where link.version_id=candidate.version_id and (link.reference_row_id=candidate.id
        or link.ageing_group_id=candidate.ageing_group_id or link.membership_id in (
          select member.id from public.drinking_window_ageing_group_memberships member
          where member.version_id=candidate.version_id and member.group_id=candidate.ageing_group_id))),'[]'::jsonb)
  ) order by change.ordinality),'[]'::jsonb) into v_changes
  from pg_catalog.jsonb_array_elements(v_preview->'changes') with ordinality change(value,ordinality)
  left join public.drinking_window_reference_rows candidate on candidate.id=(change.value->'candidate'->>'id')::uuid
  left join public.drinking_window_reference_rows previous on previous.id=(change.value->'previous'->>'id')::uuid
  left join public.wine_reference_producers producer on producer.id=coalesce(candidate.producer_id,previous.producer_id)
  left join public.wine_reference_products product on product.id=coalesce(candidate.product_id,previous.product_id)
  left join public.enrichment_places appellation on appellation.id=coalesce(candidate.appellation_id,previous.appellation_id)
  left join public.enrichment_places region on region.id=coalesce(candidate.region_id,previous.region_id);
  return pg_catalog.jsonb_set(v_preview,'{changes}',v_changes);
end;
$$;
create function public.check_common_library_revision(p_version_id uuid,p_expected_sha256 text)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  return private.record_drinking_window_selective_preflight(p_version_id,p_expected_sha256);
end;
$$;
create function public.preview_common_library_revision_impact(p_version_id uuid,p_expected_sha256 text)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  return private.record_drinking_window_selective_impact(p_version_id,p_expected_sha256);
end;
$$;
create function public.publish_common_library_revision(p_version_id uuid,p_expected_sha256 text)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  return private.publish_drinking_window_selective_revision(p_version_id,p_expected_sha256);
end;
$$;

-- The legacy copier only copies physically owned rows, not selective members.
-- Keep it for old versions, but never allow it to silently copy an incomplete
-- selective snapshot. Restores use the manifest-aware path below.
alter function public.create_drinking_window_working_draft(uuid) set schema private;
alter function private.create_drinking_window_working_draft(uuid) rename to create_legacy_drinking_window_working_draft;
revoke all on function private.create_legacy_drinking_window_working_draft(uuid) from public,anon,authenticated,powersync_role;
create function public.create_drinking_window_working_draft(p_base_version_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  if exists (select 1 from private.drinking_window_version_lineage where version_id=p_base_version_id) then
    raise exception using errcode='23514', message='Use the history restoration comparison for selective versions';
  end if;
  return private.create_legacy_drinking_window_working_draft(p_base_version_id);
end;
$$;
revoke all on function public.create_drinking_window_working_draft(uuid) from public,anon,authenticated,powersync_role;
grant execute on function public.create_drinking_window_working_draft(uuid) to authenticated;

create function public.get_common_library_publication_history()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  return pg_catalog.jsonb_build_object('items',coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
    'version_id',v.id,'version_number',v.version_number,'status',v.status,'published_at',v.published_at,
    'window_count',case when l.version_id is null then
      (select count(*) from public.drinking_window_reference_rows r where r.version_id=v.id)
      else (select count(*) from private.drinking_window_version_members m where m.version_id=v.id) end
  ) order by v.version_number desc) from public.drinking_window_reference_versions v
    left join private.drinking_window_version_lineage l on l.version_id=v.id
    where v.status in ('active','superseded')),'[]'::jsonb),
    'restores',coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
      'version_id',v.id,'target_number',target.version_number,'rationale',p.rationale
    ) order by v.version_number desc) from private.drinking_window_restore_plans p
    join public.drinking_window_reference_versions v on v.id=p.version_id and v.status='draft'
    join public.drinking_window_reference_versions target on target.id=p.target_version_id),'[]'::jsonb));
end;
$$;

create function public.prepare_common_library_restore(p_request_id uuid,p_target_version_id uuid,p_rationale text)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  return private.prepare_drinking_window_selective_restore(p_request_id,p_target_version_id,p_rationale);
end;
$$;
create function public.preview_common_library_restore(p_version_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_preview jsonb; v_changes jsonb;
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  v_preview := private.preview_drinking_window_selective_restore(p_version_id);
  select coalesce(pg_catalog.jsonb_agg(c.value || pg_catalog.jsonb_build_object(
    'producer_name',producer.canonical_name,'product_name',product.canonical_name,
    'appellation_name',appellation.canonical_name,'region_name',region.canonical_name
  ) order by c.ordinality),'[]'::jsonb) into v_changes
  from pg_catalog.jsonb_array_elements(v_preview->'changes') with ordinality c(value,ordinality)
  left join public.drinking_window_reference_rows old_row on old_row.id=(c.value->'previous'->>'id')::uuid
  left join public.drinking_window_reference_rows target_row on target_row.id=(c.value->'target'->>'id')::uuid
  left join public.wine_reference_producers producer on producer.id=coalesce(target_row.producer_id,old_row.producer_id)
  left join public.wine_reference_products product on product.id=coalesce(target_row.product_id,old_row.product_id)
  left join public.enrichment_places appellation on appellation.id=coalesce(target_row.appellation_id,old_row.appellation_id)
  left join public.enrichment_places region on region.id=coalesce(target_row.region_id,old_row.region_id);
  return pg_catalog.jsonb_set(v_preview,'{changes}',v_changes);
end;
$$;
create function public.check_common_library_restore(p_version_id uuid,p_expected_sha256 text)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  return private.check_drinking_window_selective_restore(p_version_id,p_expected_sha256);
end;
$$;
create function public.publish_common_library_restore(p_version_id uuid,p_expected_sha256 text,p_check_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  return private.publish_drinking_window_selective_restore(p_version_id,p_expected_sha256,p_check_id);
end;
$$;

revoke all on function public.get_common_library_revision_candidate(uuid),
 public.prepare_common_library_revision(uuid,uuid,text,uuid,text,text),
 public.add_common_library_revision_candidate(uuid,uuid,text,uuid,text,text),
 public.get_common_library_selective_revisions(),public.preview_common_library_revision(uuid),
 public.check_common_library_revision(uuid,text),public.preview_common_library_revision_impact(uuid,text),
 public.publish_common_library_revision(uuid,text),public.get_common_library_publication_history(),public.prepare_common_library_restore(uuid,uuid,text),
 public.preview_common_library_restore(uuid),public.check_common_library_restore(uuid,text),
 public.publish_common_library_restore(uuid,text,uuid) from public,anon,authenticated,powersync_role;
grant execute on function public.get_common_library_revision_candidate(uuid),
 public.prepare_common_library_revision(uuid,uuid,text,uuid,text,text),
 public.add_common_library_revision_candidate(uuid,uuid,text,uuid,text,text),
 public.get_common_library_selective_revisions(),public.preview_common_library_revision(uuid),
 public.check_common_library_revision(uuid,text),public.preview_common_library_revision_impact(uuid,text),
 public.publish_common_library_revision(uuid,text),public.get_common_library_publication_history(),public.prepare_common_library_restore(uuid,uuid,text),
 public.preview_common_library_restore(uuid),public.check_common_library_restore(uuid,text),
 public.publish_common_library_restore(uuid,text,uuid) to authenticated;

commit;
