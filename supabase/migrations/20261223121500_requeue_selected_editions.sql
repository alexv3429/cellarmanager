-- A selected library edition is an input to both model workers. Keep the
-- historical fingerprint for wines without a selected edition.
begin;
create function private.wine_enrichment_base_fingerprint(p_wine public.wines) returns text
language sql immutable parallel safe set search_path='' as $$
 select encode(extensions.digest(convert_to(concat_ws('|',
  private.normalize_wine_reference_text(p_wine.producer),private.normalize_wine_reference_text(p_wine.cuvee),
  coalesce(p_wine.vintage::text,'NV'),private.normalize_wine_reference_text(p_wine.color),
  private.normalize_wine_reference_text(p_wine.appellation),private.normalize_wine_reference_text(p_wine.area),
  p_wine.format_ml::text,coalesce(p_wine.wine_reference_id::text,''),coalesce(p_wine.wine_reference_type,'')),
 'UTF8'),'sha256'),'hex')
$$;
revoke all on function private.wine_enrichment_base_fingerprint(public.wines) from public,anon,authenticated,powersync_role,service_role;
create or replace function private.wine_enrichment_input_fingerprint(p_wine public.wines) returns text
language sql stable security definer set search_path='' as $$
 select case when private.library_wine_variant(p_wine.id) is null then private.wine_enrichment_base_fingerprint(p_wine)
  else encode(extensions.digest(convert_to(jsonb_build_array(private.wine_enrichment_base_fingerprint(p_wine),
   private.library_wine_variant(p_wine.id))::text,'UTF8'),'sha256'),'hex') end
$$;

create function private.refresh_selected_edition_demands(p_wine uuid) returns void
language plpgsql security definer set search_path='' as $$
declare w public.wines%rowtype; v_capability text; v_fingerprint text; v_demand_id uuid;
begin
 select * into w from public.wines where id=p_wine;
 if not found or w.merged_into_wine_id is not null then return; end if;
 foreach v_capability in array array['maturity','pairing-profile'] loop
  v_fingerprint:=case when v_capability='maturity' then private.maturity_enrichment_input_fingerprint(w)
    else private.wine_enrichment_input_fingerprint(w) end;
  v_demand_id:=null;
  insert into public.enrichment_demands(household_id,wine_id,capability,input_fingerprint)
   values(w.household_id,w.id,v_capability,v_fingerprint)
  on conflict (household_id,wine_id,capability) do update set
   input_fingerprint=excluded.input_fingerprint,demand_status='queued',attempt_count=0,
   next_attempt_at=null,last_attempted_at=null,last_completed_at=null,last_error_code=null,
   requested_at=now(),updated_at=now()
  where public.enrichment_demands.input_fingerprint is distinct from excluded.input_fingerprint
  returning id into v_demand_id;
  if v_demand_id is not null then
   update public.enrichment_jobs j set job_status='cancelled',lease_token=null,leased_by=null,
    lease_expires_at=null,next_attempt_at=null,completed_at=now(),updated_at=now(),last_error_code='stale-wine-input'
   where j.demand_id=v_demand_id and j.job_status in ('queued','leased','retrying')
    and j.input_fingerprint<>v_fingerprint;
  end if;
 end loop;
end $$;
revoke all on function private.refresh_selected_edition_demands(uuid) from public,anon,authenticated,powersync_role,service_role;
create function private.requeue_selected_edition() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 perform private.refresh_selected_edition_demands(new.wine_id);
 return new;
end $$;
revoke all on function private.requeue_selected_edition() from public,anon,authenticated,powersync_role,service_role;
create trigger selected_edition_requeues_models after insert on private.household_wine_identity_decisions
 for each row execute function private.requeue_selected_edition();
-- Existing completed demands are deliberately requeued only if their selected
-- edition makes the old fingerprint incomplete. Pending inventory is untouched.
select private.refresh_selected_edition_demands(w.id) from public.wines w
 where w.merged_into_wine_id is null and private.library_wine_variant(w.id) is not null;
commit;
