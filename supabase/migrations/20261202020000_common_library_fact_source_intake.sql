begin;

-- A common-profile source is a pointer with an explicit curator assessment,
-- not an imported quotation and not an automatic review of the fact itself.
alter table public.enrichment_evidence drop constraint enrichment_evidence_claim_type_check;
alter table public.enrichment_evidence add constraint enrichment_evidence_claim_type_check check(claim_type in
 ('legal-definition','vintage-conditions','producer-style','cuvee-site','wine-structure','maturity-window',
  'food-pairing','methodology','profile-knowledge'));

create table private.common_library_fact_source_assessments (
 request_id uuid primary key,
 request_sha256 text not null check(request_sha256 ~ '^[0-9a-f]{64}$'),
 revision_id uuid not null references public.common_library_fact_revisions(id),
 fact_sha256 text not null check(fact_sha256 ~ '^[0-9a-f]{64}$'),
 source_id uuid not null references public.enrichment_sources(id),
 policy_id uuid not null references public.enrichment_source_policies(id),
 evidence_id uuid not null references public.enrichment_evidence(id),
 source_url text not null,
 claim_note text not null,
 rights_evidence_url text not null,
 rights_note text not null,
 assessed_by uuid not null references auth.users(id),
 assessed_at timestamptz not null default now()
);
revoke all on private.common_library_fact_source_assessments from public,anon,authenticated,powersync_role,service_role;
create trigger common_library_fact_source_assessments_immutable before update or delete
 on private.common_library_fact_source_assessments for each row execute function private.reject_drinking_window_shadow_update();

create function public.assess_common_library_fact_source(
 p_request_id uuid,p_revision_id uuid,p_expected_sha256 text,p_existing_source_id uuid,
 p_source_name text,p_source_kind text,p_source_url text,p_claim_note text,
 p_rights_evidence_url text,p_rights_note text,p_claim_checked boolean,p_rights_checked boolean
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
 v_user uuid:=auth.uid(); v_request_hash text; v_prior private.common_library_fact_source_assessments%rowtype;
 v_fact public.common_library_fact_revisions%rowtype; v_source public.enrichment_sources%rowtype;
 v_source_id uuid; v_policy uuid; v_evidence uuid; v_count integer; v_scope text; v_vintage integer;
begin
 perform private.require_enrichment_curator(v_user,'drinking-window');
 if p_request_id is null or p_expected_sha256 is null or p_expected_sha256 !~ '^[0-9a-f]{64}$'
   or p_source_kind is null or p_source_kind not in ('regulatory','producer','vintage-report','critic','provider','owner','cellarmanager')
   or length(pg_catalog.btrim(coalesce(p_source_name,''))) not between 3 and 160
   or length(coalesce(p_source_url,'')) not between 12 and 1000 or p_source_url !~ '^https://[^[:space:]]+$'
   or length(pg_catalog.btrim(coalesce(p_claim_note,''))) not between 20 and 2000
   or length(coalesce(p_rights_evidence_url,'')) not between 12 and 1000 or p_rights_evidence_url !~ '^https://[^[:space:]]+$'
   or length(pg_catalog.btrim(coalesce(p_rights_note,''))) not between 20 and 2000
   or p_claim_checked is distinct from true or p_rights_checked is distinct from true then
   raise exception using errcode='22023', message='Verify the information and document the source and its reuse rights';
 end if;
 v_request_hash:=pg_catalog.encode(extensions.digest(pg_catalog.convert_to(pg_catalog.jsonb_build_object(
   'revision',p_revision_id,'fact_hash',p_expected_sha256,'existing_source',p_existing_source_id,
   'name',pg_catalog.btrim(p_source_name),'kind',p_source_kind,'url',p_source_url,'claim',pg_catalog.btrim(p_claim_note),
   'rights_url',p_rights_evidence_url,'rights_note',pg_catalog.btrim(p_rights_note))::text,'UTF8'),'sha256'),'hex');
 -- Follow the fact-review lock order; all checks and writes remain atomic.
 lock table public.common_library_fact_revisions,public.common_library_narrative_facts,public.common_library_grape_facts,
   public.common_library_structure_facts,public.common_library_fact_evidence,public.enrichment_evidence,
   public.enrichment_sources,public.enrichment_source_policies,public.enrichment_curator_eligibilities,
   private.common_library_fact_source_assessments in share row exclusive mode;
 perform private.require_enrichment_curator(v_user,'drinking-window');
 select * into v_prior from private.common_library_fact_source_assessments where request_id=p_request_id;
 if found then
   if v_prior.assessed_by<>v_user or v_prior.request_sha256<>v_request_hash then
     raise exception using errcode='23514', message='This request already describes another source assessment';
   end if;
   return pg_catalog.jsonb_build_object('evidence_id',v_prior.evidence_id,'reused_request',true,'published',false);
 end if;
 select * into v_fact from public.common_library_fact_revisions where id=p_revision_id for update;
 if not found or v_fact.review_status<>'draft' then raise exception using errcode='23514', message='Choose an editable fact draft'; end if;
 if private.common_library_fact_review_fingerprint(p_revision_id) is distinct from p_expected_sha256 then
   raise exception using errcode='40001', message='The fact or its sources changed; review again';
 end if;
 -- Only a unique existing identity may be reused. A name collision is not a
 -- licence to create a duplicate or guess which source the curator intended.
 select count(distinct source_id),min(source_id::text)::uuid into v_count,v_source_id from (
   select id source_id from public.enrichment_sources where homepage_url=p_source_url
   union select source_id from public.enrichment_evidence where source_record_url=p_source_url
 ) matches;
 if v_count>1 or (p_existing_source_id is not null and v_count=1 and v_source_id<>p_existing_source_id) then
   raise exception using errcode='23505', message='This source URL has conflicting identities';
 end if;
 if p_existing_source_id is not null then v_source_id:=p_existing_source_id; end if;
 if v_source_id is null and exists(select 1 from public.enrichment_sources
   where private.normalize_wine_reference_text(source_name)=private.normalize_wine_reference_text(p_source_name)) then
   raise exception using errcode='23505', message='A source with this name exists; choose it explicitly';
 end if;
 if v_source_id is not null then
   select * into v_source from public.enrichment_sources where id=v_source_id;
   if not found then raise exception using errcode='22023', message='Choose an existing source'; end if;
   if v_source.source_kind<>p_source_kind then raise exception using errcode='23514', message='The selected source type differs'; end if;
   select count(*),min(id::text)::uuid into v_count,v_policy from public.enrichment_source_policies
     where source_id=v_source_id and status='reviewed' and effective_from<=current_date
       and (effective_to is null or effective_to>=current_date);
   if v_count<>1 or not exists(select 1 from public.enrichment_source_policies where id=v_policy
     and display_right='allowed' and normalized_storage_right='allowed'
     and retention_right='allowed' and cross_household_reuse_right='allowed') then
     raise exception using errcode='23514', message='The existing source needs a current reusable rights policy';
   end if;
 else
   v_source_id:=pg_catalog.gen_random_uuid(); v_policy:=pg_catalog.gen_random_uuid();
   insert into public.enrichment_sources(id,source_key,source_name,source_kind,homepage_url)
    values(v_source_id,'common-source-'||replace(v_source_id::text,'-',''),pg_catalog.btrim(p_source_name),p_source_kind,p_source_url);
   insert into public.enrichment_source_policies(id,source_id,policy_version,status,effective_from,terms_checked_on,evidence_url,
     display_right,normalized_storage_right,raw_payload_storage_right,offline_sync_right,retention_right,cross_household_reuse_right,
     attribution_text,notes)
    values(v_policy,v_source_id,1,'reviewed',current_date,current_date,p_rights_evidence_url,'allowed','allowed',
     'prohibited','prohibited','allowed','allowed',pg_catalog.btrim(p_source_name),pg_catalog.btrim(p_rights_note));
 end if;
 if v_fact.assertion_origin='producer_statement' and p_source_kind<>'producer' then
   raise exception using errcode='23514', message='A producer statement requires a producer source';
 end if;
 v_scope:=case when v_fact.subject_kind in ('region','appellation') then
   case when v_fact.first_vintage_year is not null and v_fact.first_vintage_year=v_fact.last_vintage_year then 'vintage' else 'place' end
   else v_fact.subject_kind end;
 v_vintage:=case when v_scope='vintage' then v_fact.first_vintage_year end;
 select count(*),min(id::text)::uuid into v_count,v_evidence from public.enrichment_evidence e
   where e.source_id=v_source_id and e.source_policy_id=v_policy and e.source_record_url=p_source_url
     and e.claim_type='profile-knowledge' and e.content_mode='pointer-only' and e.review_status='reviewed'
     and e.scope_level=v_scope and e.place_id is not distinct from v_fact.place_id
     and e.producer_id is not distinct from case when v_scope='producer' then v_fact.wine_entity_id end
     and e.product_id is not distinct from case when v_scope='product' then v_fact.wine_entity_id end
     and e.release_id is not distinct from case when v_scope='release' then v_fact.wine_entity_id end
     and e.package_id is not distinct from case when v_scope='package' then v_fact.wine_entity_id end
     and e.vintage_year is not distinct from v_vintage and e.wine_color is not distinct from v_fact.wine_color;
 if v_count>1 then raise exception using errcode='23505', message='Existing source evidence is ambiguous'; end if;
 if v_evidence is null then
   v_evidence:=pg_catalog.gen_random_uuid();
   insert into public.enrichment_evidence(id,source_id,source_policy_id,source_record_url,content_mode,claim_type,
     scope_level,place_id,producer_id,product_id,release_id,package_id,vintage_year,wine_color,review_status,reviewed_by,reviewed_at)
   values(v_evidence,v_source_id,v_policy,p_source_url,'pointer-only','profile-knowledge',v_scope,v_fact.place_id,
     case when v_scope='producer' then v_fact.wine_entity_id end,case when v_scope='product' then v_fact.wine_entity_id end,
     case when v_scope='release' then v_fact.wine_entity_id end,case when v_scope='package' then v_fact.wine_entity_id end,
     v_vintage,v_fact.wine_color,'reviewed',v_user,now());
 end if;
 insert into public.common_library_fact_evidence(revision_id,evidence_id,evidence_role)
   values(p_revision_id,v_evidence,'supports') on conflict do nothing;
 insert into private.common_library_fact_source_assessments(request_id,request_sha256,revision_id,fact_sha256,source_id,policy_id,
   evidence_id,source_url,claim_note,rights_evidence_url,rights_note,assessed_by)
 values(p_request_id,v_request_hash,p_revision_id,p_expected_sha256,v_source_id,v_policy,v_evidence,p_source_url,
   pg_catalog.btrim(p_claim_note),p_rights_evidence_url,pg_catalog.btrim(p_rights_note),v_user);
 return pg_catalog.jsonb_build_object('evidence_id',v_evidence,'reused_request',false,'published',false);
end;
$$;

create function public.get_common_library_fact_source_leads(p_revision_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_items jsonb;
begin
 perform private.require_enrichment_curator(auth.uid(),'drinking-window');
 if not exists(select 1 from public.common_library_fact_revisions where id=p_revision_id) then
   raise exception using errcode='22023', message='Choose an existing common fact';
 end if;
 with contributions as (
   select e.document,e.document#>'{producer,source_ids}' refs
   from private.common_library_producer_style_imports l join private.drinking_window_profile_exchanges e on e.id=l.exchange_id
   where l.revision_id=p_revision_id
   union all
   select e.document,e.document->'facts'->l.item_index->'source_ids'
   from private.common_library_place_fact_imports l join private.drinking_window_profile_exchanges e on e.id=l.exchange_id
   where l.revision_id=p_revision_id
 ), leads as (
   select distinct s.value->>'title' name,s.value->>'url' url
   from contributions c cross join lateral pg_catalog.jsonb_array_elements_text(c.refs) ref
     cross join lateral pg_catalog.jsonb_array_elements(c.document->'sources') s
   where s.value->>'id'=ref.value and length(pg_catalog.btrim(coalesce(s.value->>'title','')))>=2
     and s.value->>'url' ~ '^https://[^[:space:]]+$'
   order by 1,2 limit 100
 )
 select coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('name',name,'url',url) order by name,url),'[]'::jsonb)
   into v_items from leads;
 return pg_catalog.jsonb_build_object('items',v_items,'reviewed',false);
end;
$$;

create function public.search_common_library_source_catalog(p_query text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_query text:=private.normalize_wine_reference_text(coalesce(p_query,'')); v_items jsonb;
begin
 perform private.require_enrichment_curator(auth.uid(),'drinking-window');
 if length(v_query) not between 2 and 100 then raise exception using errcode='22023', message='Enter a source name'; end if;
 select coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id',s.id,'name',s.source_name,
   'kind',s.source_kind,'url',s.homepage_url,'usable',s.usable) order by s.source_name,s.id),'[]'::jsonb) into v_items
 from (select source.id,source.source_name,source.source_kind,source.homepage_url,coalesce((
   select count(*)=1 and bool_and(policy.display_right='allowed' and policy.normalized_storage_right='allowed'
     and policy.retention_right='allowed' and policy.cross_household_reuse_right='allowed')
   from public.enrichment_source_policies policy where policy.source_id=source.id and policy.status='reviewed'
     and policy.effective_from<=current_date and (policy.effective_to is null or policy.effective_to>=current_date)
   ),false) usable
   from public.enrichment_sources source
   where pg_catalog.strpos(private.normalize_wine_reference_text(source.source_name),v_query)>0
   order by source.source_name,source.id limit 30) s;
 return pg_catalog.jsonb_build_object('items',v_items);
end;
$$;

create function public.get_common_library_fact_source_assessments(p_revision_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_items jsonb;
begin
 perform private.require_enrichment_curator(auth.uid(),'drinking-window');
 if not exists(select 1 from public.common_library_fact_revisions where id=p_revision_id) then
   raise exception using errcode='22023', message='Choose an existing common fact';
 end if;
 select coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('source_name',source.source_name,
   'source_url',a.source_url,'claim_note',a.claim_note,'rights_evidence_url',a.rights_evidence_url,
   'rights_note',a.rights_note,'assessed_at',a.assessed_at) order by a.assessed_at desc,a.request_id),'[]'::jsonb)
 into v_items from (select * from private.common_library_fact_source_assessments where revision_id=p_revision_id
   order by assessed_at desc,request_id limit 100) a join public.enrichment_sources source on source.id=a.source_id;
 return pg_catalog.jsonb_build_object('items',v_items);
end;
$$;

revoke all on function public.assess_common_library_fact_source(uuid,uuid,text,uuid,text,text,text,text,text,text,boolean,boolean)
 from public,anon,authenticated,powersync_role;
revoke all on function public.get_common_library_fact_source_leads(uuid),public.search_common_library_source_catalog(text),
 public.get_common_library_fact_source_assessments(uuid)
 from public,anon,authenticated,powersync_role;
grant execute on function public.assess_common_library_fact_source(uuid,uuid,text,uuid,text,text,text,text,text,text,boolean,boolean)
 to authenticated;
grant execute on function public.get_common_library_fact_source_leads(uuid),public.search_common_library_source_catalog(text),
 public.get_common_library_fact_source_assessments(uuid)
 to authenticated;
commit;
