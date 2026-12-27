-- A wine can return to an earlier identity. Reuse its historical job ID for a
-- new attempt, and do not let an already active job occupy an enqueue slot.
begin;
do $patch$
declare signature text; original text; body text;
begin
 foreach signature in array array['public.enqueue_maturity_enrichment_jobs(integer)','public.enqueue_pairing_profile_jobs(integer)'] loop
  original:=pg_get_functiondef(signature::regprocedure);
  body:=replace(original, $old$        order by demand.priority desc, demand.requested_at, demand.id
        for update skip locked$old$, $new$        and not exists (select 1 from public.enrichment_jobs active
          where active.demand_id=demand.id and active.job_status in ('queued','leased','retrying'))
        order by demand.priority desc, demand.requested_at, demand.id
        for update skip locked$new$);
  body:=replace(body, $old$        where not exists (
            select 1
            from public.enrichment_jobs job
            where job.demand_id = demand.id
              and job.knowledge_version_id = v_version_id
              and job.input_fingerprint = demand.input_fingerprint
        )
        returning id$old$, $new$        on conflict (demand_id,knowledge_version_id,input_fingerprint) do update
        set job_status='queued',attempt_count=0,next_attempt_at=null,
            lease_token=null,leased_by=null,lease_expires_at=null,last_error_code=null,
            completed_at=null,updated_at=now()
        where public.enrichment_jobs.job_status in ('succeeded','not-found','failed','cancelled')
        returning id$new$);
  if body=original or strpos(body,'on conflict (demand_id,knowledge_version_id,input_fingerprint)')=0
    or strpos(body,'active.job_status in')=0 then
   raise exception 'Unexpected enqueue definition: %',signature;
  end if;
  execute body;
 end loop;
end;
$patch$;
commit;
