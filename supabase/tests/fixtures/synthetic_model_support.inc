-- Test-only setup for deliberately fabricated projections in inventory and
-- privacy fixtures. The helper uses a reviewed place profile and explicitly
-- grants its pointer-only support inside the surrounding rolled-back test.
-- It makes no statement about source rights outside that disposable session.
create function pg_temp.authorize_synthetic_model_support(p_household uuid) returns void
language plpgsql as $$
declare v_profile uuid;
begin
 select p.id into v_profile from public.enrichment_profiles p
 join public.enrichment_knowledge_versions k on k.id=p.knowledge_version_id and k.status='active'
 join public.enrichment_profile_evidence l on l.profile_id=p.id and l.evidence_role='supports'
 join public.enrichment_evidence e on e.id=l.evidence_id and e.review_status='reviewed'
 where p.profile_type='place' and p.review_status='reviewed' and e.content_mode='pointer-only'
 order by p.id limit 1;
 if v_profile is null then raise exception 'Synthetic place support unavailable'; end if;
 update public.enrichment_source_policies set status='reviewed',effective_to=current_date,
  terms_checked_on=current_date,evidence_url='https://example.invalid/synthetic-model-support',
  display_right='allowed',normalized_storage_right='prohibited',raw_payload_storage_right='prohibited',
  offline_sync_right='allowed',retention_right='allowed',cross_household_reuse_right='allowed'
 where id in (select e.source_policy_id from public.enrichment_profile_evidence l
   join public.enrichment_evidence e on e.id=l.evidence_id where l.profile_id=v_profile and l.evidence_role='supports');
 insert into public.wine_enrichment_projection_profiles(projection_id,knowledge_version_id,profile_id,contribution_order)
 select p.id,p.knowledge_version_id,v_profile,
   coalesce((select max(l.contribution_order) from public.wine_enrichment_projection_profiles l where l.projection_id=p.id),0)+1
 from public.wine_enrichment_projections p
 where p.household_id=p_household and p.status='current' and p.knowledge_version_id=(select knowledge_version_id from public.enrichment_profiles where id=v_profile)
  and (p.projection_type in ('maturity','storage') or (p.projection_type='pairing' and p.context_key='wine-profile'))
  and not exists(select 1 from public.wine_enrichment_projection_profiles l where l.projection_id=p.id and l.profile_id=v_profile);
 -- Fabricated projection rows in these fixtures explicitly bind to their
 -- synthetic reviewed place; actual workers record the selected place.
 update private.maturity_projection_inputs i set source_place_id=pp.place_id,
   place_fingerprint=private.place_ancestry_fingerprint(pp.place_id)
 from public.wine_enrichment_projections p,public.enrichment_place_profiles pp
 where i.projection_id=p.id and p.household_id=p_household and p.projection_type in ('maturity','storage')
   and i.source_place_id is null and pp.profile_id=v_profile;
 update public.enrichment_source_policies set status='reviewed',effective_to=current_date,
  terms_checked_on=current_date,evidence_url='https://example.invalid/synthetic-model-support',
  display_right='allowed',normalized_storage_right='prohibited',raw_payload_storage_right='prohibited',
  offline_sync_right='allowed',retention_right='allowed',cross_household_reuse_right='allowed'
 where id in (select e.source_policy_id from public.wine_enrichment_projections p
   join public.wine_enrichment_projection_profiles pl on pl.projection_id=p.id
   join public.enrichment_profile_evidence l on l.profile_id=pl.profile_id and l.evidence_role='supports'
   join public.enrichment_evidence e on e.id=l.evidence_id and e.content_mode='pointer-only'
   where p.household_id=p_household);
end $$;
