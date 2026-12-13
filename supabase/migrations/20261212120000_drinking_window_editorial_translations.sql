begin;

-- Translation metadata belongs to one window revision, not to an identity
-- or to a household. Rows without metadata retain the historical v1 hash.
create table private.drinking_window_editorial_languages (
  row_id uuid primary key references public.drinking_window_reference_rows(id),
  source_language text not null check(source_language in ('en','fr')),
  source_sha256 text not null check(source_sha256 ~ '^[0-9a-f]{64}$')
);
create table private.drinking_window_editorial_translations (
  row_id uuid not null references private.drinking_window_editorial_languages(row_id),
  language text not null check(language in ('en','fr')),
  source_sha256 text not null check(source_sha256 ~ '^[0-9a-f]{64}$'),
  translated_text text not null check(length(pg_catalog.btrim(translated_text)) between 10 and 2000),
  primary key(row_id,language)
);
create table private.drinking_window_editorial_changes (
  id bigint generated always as identity primary key,
  row_id uuid not null references public.drinking_window_reference_rows(id),
  curator_id uuid not null references auth.users(id),
  before_sha256 text not null, after_sha256 text not null,
  before_payload jsonb, after_payload jsonb,
  created_at timestamptz not null default now()
);
create trigger drinking_window_editorial_changes_immutable before update or delete
  on private.drinking_window_editorial_changes for each row execute function private.reject_drinking_window_shadow_update();
revoke all on private.drinking_window_editorial_languages,private.drinking_window_editorial_translations,private.drinking_window_editorial_changes
  from public,anon,authenticated,powersync_role,service_role;

create function private.drinking_window_editorial_source_hash(p_text text)
returns text language sql immutable strict set search_path = '' as $$
  select pg_catalog.encode(extensions.digest(pg_catalog.convert_to(p_text,'UTF8'),'sha256'),'hex')
$$;
revoke all on function private.drinking_window_editorial_source_hash(text) from public,anon,authenticated,powersync_role,service_role;

create function private.guard_drinking_window_editorial_text()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_row uuid; v_status text;
begin
  v_row:=case when tg_op='DELETE' then old.row_id else new.row_id end;
  if tg_op='UPDATE' and new.row_id<>old.row_id then
    raise exception using errcode='23514',message='Editorial text cannot change window revision';
  end if;
  select v.status into v_status from public.drinking_window_reference_rows r
    join public.drinking_window_reference_versions v on v.id=r.version_id
    where r.id=v_row for share of v;
  if v_status is distinct from 'draft' then
    raise exception using errcode='23514',message='Published editorial text is immutable';
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end;
$$;
revoke all on function private.guard_drinking_window_editorial_text() from public,anon,authenticated,powersync_role,service_role;
create trigger drinking_window_editorial_languages_guard before insert or update or delete
  on private.drinking_window_editorial_languages for each row execute function private.guard_drinking_window_editorial_text();
create trigger drinking_window_editorial_translations_guard before insert or update or delete
  on private.drinking_window_editorial_translations for each row execute function private.guard_drinking_window_editorial_text();

-- The historical working-draft copier remains available for non-selective
-- versions. Carry revision-specific editorial records with each copied row;
-- otherwise a subsequent review could silently lose the translations.
do $migration$
declare d text;
  old_insert text:=$old$        v_row_map := v_row_map || pg_catalog.jsonb_build_object(v_row.id::text, v_new_id);$old$;
  new_insert text:=$new$        insert into private.drinking_window_editorial_languages(row_id,source_language,source_sha256)
          select v_new_id,source_language,source_sha256 from private.drinking_window_editorial_languages where row_id=v_row.id;
        insert into private.drinking_window_editorial_translations(row_id,language,source_sha256,translated_text)
          select v_new_id,language,source_sha256,translated_text from private.drinking_window_editorial_translations where row_id=v_row.id;
        v_row_map := v_row_map || pg_catalog.jsonb_build_object(v_row.id::text, v_new_id);$new$;
begin
  select pg_catalog.pg_get_functiondef('private.create_legacy_drinking_window_working_draft(uuid)'::regprocedure) into d;
  if d is null or (length(d)-length(replace(d,old_insert,'')))<>length(old_insert) then
    raise exception 'Historical working-draft copier definition changed';
  end if;
  execute replace(d,old_insert,new_insert);
end;
$migration$;

create table private.drinking_window_editorial_copy_requests (
  request_id uuid primary key,
  source_version_id uuid not null references public.drinking_window_reference_versions(id),
  source_row_id uuid not null references public.drinking_window_reference_rows(id),
  source_sha256 text not null,
  candidate_version_id uuid not null references public.drinking_window_reference_versions(id),
  candidate_row_id uuid not null references public.drinking_window_reference_rows(id),
  curator_id uuid not null references auth.users(id),
  created_at timestamptz not null default now()
);
create trigger drinking_window_editorial_copy_requests_immutable before update or delete
  on private.drinking_window_editorial_copy_requests for each row execute function private.reject_drinking_window_shadow_update();
revoke all on private.drinking_window_editorial_copy_requests from public,anon,authenticated,powersync_role,service_role;

-- Clone the exact v1 implementations before installing version-aware wrappers.
-- No existing hash, approval, row, publication or stored snapshot is changed.
do $migration$
declare d text; old_name text; new_name text;
begin
  old_name:='CREATE OR REPLACE FUNCTION private.drinking_window_review_subject_hash(';
  new_name:='CREATE OR REPLACE FUNCTION private.drinking_window_review_subject_hash_v1(';
  select pg_catalog.pg_get_functiondef('private.drinking_window_review_subject_hash(uuid,text,uuid)'::regprocedure) into d;
  if d is null or (length(d)-length(replace(d,old_name,'')))<>length(old_name) then
    raise exception 'Historical review hash definition changed'; end if;
  execute replace(d,old_name,new_name);
  old_name:='CREATE OR REPLACE FUNCTION private.drinking_window_semantic_hash(';
  new_name:='CREATE OR REPLACE FUNCTION private.drinking_window_semantic_hash_v1(';
  select pg_catalog.pg_get_functiondef('private.drinking_window_semantic_hash(uuid)'::regprocedure) into d;
  if d is null or (length(d)-length(replace(d,old_name,'')))<>length(old_name) then
    raise exception 'Historical semantic hash definition changed'; end if;
  execute replace(d,old_name,new_name);
end;
$migration$;
revoke all on function private.drinking_window_review_subject_hash_v1(uuid,text,uuid),
  private.drinking_window_semantic_hash_v1(uuid) from public,anon,authenticated,powersync_role,service_role;

create function private.drinking_window_editorial_hash_payload(p_row_id uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select pg_catalog.jsonb_build_object('contract','editorial-v2',
    'source_language',l.source_language,'source_sha256',l.source_sha256,
    'translations',coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
      'language',t.language,'source_sha256',t.source_sha256,'text',t.translated_text) order by t.language)
      from private.drinking_window_editorial_translations t where t.row_id=l.row_id),'[]'::jsonb))
  from private.drinking_window_editorial_languages l where l.row_id=p_row_id
$$;
revoke all on function private.drinking_window_editorial_hash_payload(uuid) from public,anon,authenticated,powersync_role,service_role;

create or replace function private.drinking_window_review_subject_hash(p_version_id uuid,p_subject_kind text,p_subject_id uuid)
returns text language plpgsql stable security definer set search_path = '' as $$
declare v_legacy text; v_payload jsonb;
begin
  v_legacy:=private.drinking_window_review_subject_hash_v1(p_version_id,p_subject_kind,p_subject_id);
  if p_subject_kind='row' then v_payload:=private.drinking_window_editorial_hash_payload(p_subject_id); end if;
  if v_payload is null then return v_legacy; end if;
  return pg_catalog.encode(extensions.digest(pg_catalog.convert_to(
    pg_catalog.jsonb_build_object('contract','review-v2','legacy_sha256',v_legacy,'editorial',v_payload)::text,'UTF8'),'sha256'),'hex');
end;
$$;

create or replace function private.drinking_window_semantic_hash(p_row_id uuid)
returns text language plpgsql stable security definer set search_path = '' as $$
declare v_legacy text; v_payload jsonb;
begin
  v_legacy:=private.drinking_window_semantic_hash_v1(p_row_id);
  v_payload:=private.drinking_window_editorial_hash_payload(p_row_id);
  if v_payload is null then return v_legacy; end if;
  return pg_catalog.encode(extensions.digest(pg_catalog.convert_to(
    pg_catalog.jsonb_build_object('contract','semantic-v2','legacy_sha256',v_legacy,'editorial',v_payload)::text,'UTF8'),'sha256'),'hex');
end;
$$;

-- Curators edit only drafts. Their expected hash protects against concurrent
-- changes; a changed text or translation invalidates any earlier approval.
create function public.set_drinking_window_editorial_language(
 p_version_id uuid,p_row_id uuid,p_expected_hash text,p_source_language text,p_translation_language text,p_translation text
)
returns text language plpgsql security definer set search_path = '' as $$
declare v_row public.drinking_window_reference_rows%rowtype; v_sha text; v_old text; v_after text; v_before jsonb;
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  lock table public.drinking_window_reference_versions in share row exclusive mode;
  lock table public.drinking_window_reference_rows in share row exclusive mode;
  select r.* into v_row from public.drinking_window_reference_rows r
    join public.drinking_window_reference_versions v on v.id=r.version_id
    where r.id=p_row_id and r.version_id=p_version_id and v.status='draft' for update of r;
  if not found then raise exception using errcode='22023',message='Only a draft window can be translated'; end if;
  v_old:=private.drinking_window_review_subject_hash(p_version_id,'row',p_row_id);
  if v_old is distinct from p_expected_hash then raise exception using errcode='40001',message='This draft changed; refresh before correcting it'; end if;
  v_before:=private.drinking_window_editorial_hash_payload(p_row_id);
  if p_source_language not in ('en','fr') or p_source_language is null
    or (p_translation_language is not null and (p_translation_language not in ('en','fr') or p_translation_language=p_source_language))
    or (p_translation_language is null and p_translation is not null)
    or (p_translation_language is not null and p_translation is not null and length(pg_catalog.btrim(p_translation)) not between 10 and 2000) then
    raise exception using errcode='22023',message='Choose a source language and a valid translation'; end if;
  v_sha:=private.drinking_window_editorial_source_hash(v_row.rationale);
  insert into private.drinking_window_editorial_languages(row_id,source_language,source_sha256)
    values(p_row_id,p_source_language,v_sha) on conflict(row_id) do update
    set source_language=excluded.source_language,source_sha256=excluded.source_sha256;
  delete from private.drinking_window_editorial_translations where row_id=p_row_id and language=p_source_language;
  if p_translation_language is not null and p_translation is null then
    delete from private.drinking_window_editorial_translations where row_id=p_row_id and language=p_translation_language;
  elsif p_translation_language is not null then
    insert into private.drinking_window_editorial_translations(row_id,language,source_sha256,translated_text)
      values(p_row_id,p_translation_language,v_sha,pg_catalog.btrim(p_translation))
      on conflict(row_id,language) do update set source_sha256=excluded.source_sha256,translated_text=excluded.translated_text;
  end if;
  v_after:=private.drinking_window_review_subject_hash(p_version_id,'row',p_row_id);
  if v_old is distinct from v_after then
    insert into private.drinking_window_editorial_changes(row_id,curator_id,before_sha256,after_sha256,before_payload,after_payload)
    values(p_row_id,auth.uid(),v_old,v_after,v_before,private.drinking_window_editorial_hash_payload(p_row_id));
  end if;
  return v_after;
end;
$$;
revoke all on function public.set_drinking_window_editorial_language(uuid,uuid,text,text,text,text) from public,anon,powersync_role,service_role;
grant execute on function public.set_drinking_window_editorial_language(uuid,uuid,text,text,text,text) to authenticated;

-- Copy exactly one current window to a new unapproved draft. No other draft,
-- household, published snapshot, approval or runtime switch is changed.
create function public.prepare_drinking_window_editorial_correction(
 p_request_id uuid,p_source_version_id uuid,p_source_row_id uuid,p_expected_sha256 text
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_user uuid:=auth.uid(); v_prior private.drinking_window_editorial_copy_requests%rowtype;
 v_row public.drinking_window_reference_rows%rowtype; v_new_version uuid:=pg_catalog.gen_random_uuid();
 v_new_row uuid:=pg_catalog.gen_random_uuid(); v_number integer; v_new_group uuid; v_new_member uuid;
 v_group public.drinking_window_ageing_groups%rowtype; v_member public.drinking_window_ageing_group_memberships%rowtype;
begin
  perform private.require_enrichment_curator(v_user,'drinking-window');
  if p_request_id is null or p_expected_sha256 is null then
    raise exception using errcode='22023',message='Choose a published release and its current fingerprint'; end if;
  lock table public.drinking_window_reference_versions in share row exclusive mode;
  lock table public.drinking_window_reference_rows,public.drinking_window_reference_evidence in share row exclusive mode;
  select * into v_prior from private.drinking_window_editorial_copy_requests where request_id=p_request_id;
  if found then
    if v_prior.curator_id<>v_user or v_prior.source_version_id<>p_source_version_id
      or v_prior.source_row_id<>p_source_row_id or v_prior.source_sha256<>p_expected_sha256 then
      raise exception using errcode='23514',message='This request already describes another correction'; end if;
    return pg_catalog.jsonb_build_object('version_id',v_prior.candidate_version_id,'row_id',v_prior.candidate_row_id,'reused',true);
  end if;
  select r.* into v_row from public.drinking_window_reference_rows r
    join public.drinking_window_reference_versions v on v.id=p_source_version_id and v.status='active'
    where r.id=p_source_row_id and private.drinking_window_version_contains(v.id,r.id);
  if not found then raise exception using errcode='22023',message='Choose an active window'; end if;
  if private.drinking_window_selective_subject_hash(v_row.id) is distinct from p_expected_sha256 then
    raise exception using errcode='40001',message='The published window changed; refresh before preparing a correction'; end if;
  select coalesce(max(version_number),0)+1 into v_number from public.drinking_window_reference_versions;
  insert into public.drinking_window_reference_versions(id,version_number) values(v_new_version,v_number);
  if v_row.ageing_group_id is not null then
    select * into strict v_group from public.drinking_window_ageing_groups where id=v_row.ageing_group_id;
    v_new_group:=pg_catalog.gen_random_uuid();
    insert into public.drinking_window_ageing_groups(id,version_id,scope,region_id,wine_color,group_key,definition,producer_id,appellation_id)
    values(v_new_group,v_new_version,v_group.scope,v_group.region_id,v_group.wine_color,v_group.group_key,v_group.definition,v_group.producer_id,v_group.appellation_id);
    insert into public.drinking_window_reference_evidence(version_id,ageing_group_id,evidence_id,claim_part,evidence_role)
    select v_new_version,v_new_group,evidence_id,claim_part,evidence_role from public.drinking_window_reference_evidence
    where version_id=v_group.version_id and ageing_group_id=v_group.id;
    for v_member in select * from public.drinking_window_ageing_group_memberships
      where version_id=v_group.version_id and group_id=v_group.id order by id loop
      v_new_member:=pg_catalog.gen_random_uuid();
      insert into public.drinking_window_ageing_group_memberships(id,version_id,group_id,member_kind,member_place_id,
        member_product_id,member_release_id,first_vintage_year,last_vintage_year,rationale)
      values(v_new_member,v_new_version,v_new_group,v_member.member_kind,v_member.member_place_id,
        v_member.member_product_id,v_member.member_release_id,v_member.first_vintage_year,v_member.last_vintage_year,v_member.rationale);
      insert into public.drinking_window_reference_evidence(version_id,membership_id,evidence_id,claim_part,evidence_role)
      select v_new_version,v_new_member,evidence_id,claim_part,evidence_role from public.drinking_window_reference_evidence
      where version_id=v_member.version_id and membership_id=v_member.id;
    end loop;
  end if;
  insert into public.drinking_window_reference_rows(id,version_id,scope,producer_id,product_id,release_id,appellation_id,
    region_id,wine_color,vintage_year,ageing_group_id,all_at_scope,first_trial_year,best_start_year,best_end_year,rationale,format_ml)
  values(v_new_row,v_new_version,v_row.scope,v_row.producer_id,v_row.product_id,v_row.release_id,v_row.appellation_id,
    v_row.region_id,v_row.wine_color,v_row.vintage_year,v_new_group,v_row.all_at_scope,v_row.first_trial_year,
    v_row.best_start_year,v_row.best_end_year,v_row.rationale,v_row.format_ml);
  insert into public.drinking_window_reference_evidence(version_id,reference_row_id,evidence_id,claim_part,evidence_role)
    select v_new_version,v_new_row,evidence_id,claim_part,evidence_role from public.drinking_window_reference_evidence
    where version_id=v_row.version_id and reference_row_id=v_row.id;
  insert into private.drinking_window_editorial_languages(row_id,source_language,source_sha256)
    select v_new_row,source_language,source_sha256 from private.drinking_window_editorial_languages where row_id=v_row.id;
  insert into private.drinking_window_editorial_translations(row_id,language,source_sha256,translated_text)
    select v_new_row,language,source_sha256,translated_text from private.drinking_window_editorial_translations where row_id=v_row.id;
  insert into private.drinking_window_editorial_copy_requests(request_id,source_version_id,source_row_id,source_sha256,
    candidate_version_id,candidate_row_id,curator_id)
  values(p_request_id,p_source_version_id,p_source_row_id,p_expected_sha256,v_new_version,v_new_row,v_user);
  return pg_catalog.jsonb_build_object('version_id',v_new_version,'row_id',v_new_row,'reused',false);
end;
$$;
revoke all on function public.prepare_drinking_window_editorial_correction(uuid,uuid,uuid,text)
 from public,anon,powersync_role,service_role;
grant execute on function public.prepare_drinking_window_editorial_correction(uuid,uuid,uuid,text) to authenticated;

create function private.drinking_window_editorial_issue(p_row_id uuid)
returns text language sql stable security definer set search_path = '' as $$
  select case
    when l.source_sha256 is distinct from private.drinking_window_editorial_source_hash(r.rationale)
      then 'editorial_source_changed'
    when exists(select 1 from private.drinking_window_editorial_translations t
      where t.row_id=r.id and (t.source_sha256 is distinct from l.source_sha256 or t.language=l.source_language))
      then 'editorial_translation_stale'
    else null end
  from public.drinking_window_reference_rows r
  join private.drinking_window_editorial_languages l on l.row_id=r.id where r.id=p_row_id
$$;
revoke all on function private.drinking_window_editorial_issue(uuid) from public,anon,authenticated,powersync_role,service_role;

do $migration$
declare d text; old_name text:='CREATE OR REPLACE FUNCTION private.drinking_window_revision_readiness_issues(';
  new_name text:='CREATE OR REPLACE FUNCTION private.drinking_window_revision_readiness_issues_v1(';
begin
  select pg_catalog.pg_get_functiondef('private.drinking_window_revision_readiness_issues(uuid)'::regprocedure) into d;
  if d is null or (length(d)-length(replace(d,old_name,'')))<>length(old_name) then
    raise exception 'Revision readiness definition changed'; end if;
  execute replace(d,old_name,new_name);
end;
$migration$;
revoke all on function private.drinking_window_revision_readiness_issues_v1(uuid) from public,anon,authenticated,powersync_role,service_role;
create or replace function private.drinking_window_revision_readiness_issues(p_version_id uuid)
returns table(check_name text,issue_code text,subject_kind text,subject_id uuid,related_id uuid)
language sql stable security definer set search_path = '' as $$
  select * from private.drinking_window_revision_readiness_issues_v1(p_version_id)
  union all
  select 'editorial'::text,private.drinking_window_editorial_issue(c.candidate_row_id),
    'row'::text,c.candidate_row_id,null::uuid
  from private.drinking_window_revision_changes c where c.version_id=p_version_id
    and c.candidate_row_id is not null and private.drinking_window_editorial_issue(c.candidate_row_id) is not null
  union all
  select 'editorial'::text,'editorial_workflow_wording'::text,'row'::text,r.id,null::uuid
  from private.drinking_window_revision_changes c
  join public.drinking_window_reference_rows r on r.id=c.candidate_row_id
  where c.version_id=p_version_id and r.rationale ~* '(toujours candidats?|non validé(e|s|es)?|à (vérifier|valider|approuver)|avant.{0,50}(publi|valid|approb)|before.{0,50}(publi|approv)|requires? .{0,80}(review|approv)|pending.{0,40}(review|approv)|not (reviewed|approved))'
  union all
  select 'editorial'::text,'editorial_translation_workflow_wording'::text,'row'::text,r.id,null::uuid
  from private.drinking_window_revision_changes c
  join public.drinking_window_reference_rows r on r.id=c.candidate_row_id
  join private.drinking_window_editorial_translations t on t.row_id=r.id
  where c.version_id=p_version_id and t.translated_text ~* '(toujours candidats?|non validé(e|s|es)?|à (vérifier|valider|approuver)|avant.{0,50}(publi|valid|approb)|before.{0,50}(publi|approv)|requires? .{0,80}(review|approv)|pending.{0,40}(review|approv)|not (reviewed|approved))'
$$;

-- Materialization copies translation records with the selected row, and saves
-- the source texts in the immutable audit snapshot. The existing row lock in
-- the publisher serializes this with all editor RPCs.
do $migration$
declare d text;
  old_snapshot text:=$old$    ) into v_snapshot;$old$;
  new_snapshot text:=$new$    ) || pg_catalog.jsonb_build_object('editorial',private.drinking_window_editorial_hash_payload(v_change.candidate_row_id)) into v_snapshot;$new$;
  old_insert text:=$old$      insert into public.drinking_window_reference_evidence(version_id,reference_row_id,evidence_id,claim_part,evidence_role)$old$;
  new_insert text:=$new$      insert into private.drinking_window_editorial_languages(row_id,source_language,source_sha256)
        select v_row_id,source_language,source_sha256 from private.drinking_window_editorial_languages where row_id=v_row.id;
      insert into private.drinking_window_editorial_translations(row_id,language,source_sha256,translated_text)
        select v_row_id,language,source_sha256,translated_text from private.drinking_window_editorial_translations where row_id=v_row.id;
      insert into public.drinking_window_reference_evidence(version_id,reference_row_id,evidence_id,claim_part,evidence_role)$new$;
begin
  select pg_catalog.pg_get_functiondef('private.materialize_drinking_window_revision(uuid,text)'::regprocedure) into d;
  if d is null or (length(d)-length(replace(d,old_snapshot,'')))<>length(old_snapshot)
    or (length(d)-length(replace(d,old_insert,'')))<>length(old_insert) then
    raise exception 'Selective materialization definition changed'; end if;
  execute replace(replace(d,old_snapshot,new_snapshot),old_insert,new_insert);
end;
$migration$;

-- The legacy whole-version publisher does not snapshot editorial translations.
-- Require the selective workflow whenever this new contract is in use.
create function private.guard_drinking_window_editorial_publication()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status='active' and old.status is distinct from 'active'
    and not exists(select 1 from private.drinking_window_version_lineage where version_id=new.id)
    and exists(select 1 from public.drinking_window_reference_rows r
      join private.drinking_window_editorial_languages l on l.row_id=r.id where r.version_id=new.id) then
    raise exception using errcode='23514',message='Editorial translations require selective publication';
  end if;
  return new;
end;
$$;
revoke all on function private.guard_drinking_window_editorial_publication() from public,anon,authenticated,powersync_role,service_role;
create trigger drinking_window_editorial_publication_guard before update on public.drinking_window_reference_versions
  for each row execute function private.guard_drinking_window_editorial_publication();

create function private.drinking_window_editorial_presentation(p_row_id uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select pg_catalog.jsonb_build_object(
    'source_language',l.source_language,
    'source_current',l.source_sha256=private.drinking_window_editorial_source_hash(r.rationale),
    'translations',coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
      'language',t.language,'text',t.translated_text,
      'current',t.source_sha256=l.source_sha256 and t.language<>l.source_language
        and l.source_sha256=private.drinking_window_editorial_source_hash(r.rationale)) order by t.language)
      from private.drinking_window_editorial_translations t where t.row_id=r.id),'[]'::jsonb))
  from public.drinking_window_reference_rows r
  join private.drinking_window_editorial_languages l on l.row_id=r.id where r.id=p_row_id
$$;
revoke all on function private.drinking_window_editorial_presentation(uuid) from public,anon,authenticated,powersync_role,service_role;

create function public.get_drinking_window_editorial(p_version_id uuid,p_row_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_rationale text;
begin
  perform private.require_enrichment_curator(auth.uid(),'drinking-window');
  select r.rationale into v_rationale from public.drinking_window_reference_rows r
    join public.drinking_window_reference_versions v on v.id=r.version_id
    where r.id=p_row_id and r.version_id=p_version_id and v.status='draft';
  if not found then raise exception using errcode='22023',message='Choose a draft window'; end if;
  return pg_catalog.jsonb_build_object('rationale',v_rationale,
    'hash',private.drinking_window_review_subject_hash(p_version_id,'row',p_row_id),
    'editorial',private.drinking_window_editorial_presentation(p_row_id));
end;
$$;
revoke all on function public.get_drinking_window_editorial(uuid,uuid) from public,anon,powersync_role,service_role;
grant execute on function public.get_drinking_window_editorial(uuid,uuid) to authenticated;

do $migration$
declare d text;
 old_text text:=$old$'rationale', v_row.rationale,$old$;
 new_text text:=$new$'rationale', v_row.rationale,
        'editorial',private.drinking_window_editorial_presentation(v_row.id),$new$;
begin
  select pg_catalog.pg_get_functiondef('public.get_drinking_window_draft_row_correction(uuid,uuid)'::regprocedure) into d;
  if d is null or (length(d)-length(replace(d,old_text,'')))<>length(old_text) then
    raise exception 'Draft correction reader changed'; end if;
  execute replace(d,old_text,new_text);
end;
$migration$;

do $migration$
declare d text;
 old_text text:=$old$'rationale',r.rationale,'sources',$old$;
 new_text text:=$new$'rationale',r.rationale,'editorial',private.drinking_window_editorial_presentation(r.id),'sources',$new$;
begin
  select pg_catalog.pg_get_functiondef('public.get_common_library_subject(text,uuid,integer,integer)'::regprocedure) into d;
  if d is null or (length(d)-length(replace(d,old_text,'')))<>length(old_text) then
    raise exception 'Common library reader changed'; end if;
  execute replace(d,old_text,new_text);
end;
$migration$;

do $migration$
declare d text;
 old_text text:=$old$            if v_subject ->> 'kind' = 'row' then$old$;
 new_text text:=$new$            if v_subject ->> 'kind' = 'row' then
                v_subject:=v_subject || pg_catalog.jsonb_build_object('editorial',
                  private.drinking_window_editorial_presentation((v_subject->>'id')::uuid));$new$;
begin
  select pg_catalog.pg_get_functiondef('public.get_drinking_window_reference_drafts()'::regprocedure) into d;
  if d is null or (length(d)-length(replace(d,old_text,'')))<>length(old_text) then
    raise exception 'Draft review reader changed'; end if;
  execute replace(d,old_text,new_text);
end;
$migration$;

do $migration$
declare d text;
 old_text text:=$old$'candidate',case when proposed.id is null then null else pg_catalog.to_jsonb(proposed) end,$old$;
 new_text text:=$new$'candidate',case when proposed.id is null then null else pg_catalog.to_jsonb(proposed) end,
        'previous_editorial',private.drinking_window_editorial_presentation(old_row.id),
        'candidate_editorial',private.drinking_window_editorial_presentation(proposed.id),$new$;
begin
  select pg_catalog.pg_get_functiondef('private.preview_drinking_window_revision(uuid)'::regprocedure) into d;
  if d is null or (length(d)-length(replace(d,old_text,'')))<>length(old_text) then
    raise exception 'Selective revision preview changed'; end if;
  execute replace(d,old_text,new_text);
end;
$migration$;

do $migration$
declare d text;
 old_text text:=$old$'rationale', v_rationale$old$;
 new_text text:=$new$'rationale', v_rationale,
        'editorial',private.drinking_window_editorial_presentation(v_match.reference_row_id),
        'evidence_link_count',(select count(*) from public.drinking_window_reference_evidence l where l.reference_row_id=v_match.reference_row_id),
        'source_record_count',(select count(distinct e.source_id) from public.drinking_window_reference_evidence l
          join public.enrichment_evidence e on e.id=l.evidence_id where l.reference_row_id=v_match.reference_row_id)$new$;
begin
  select pg_catalog.pg_get_functiondef('private.drinking_window_active_match(uuid)'::regprocedure) into d;
  if d is null or (length(d)-length(replace(d,old_text,'')))<>length(old_text) then
    raise exception 'Active reference reader changed'; end if;
  execute replace(d,old_text,new_text);
end;
$migration$;

commit;
