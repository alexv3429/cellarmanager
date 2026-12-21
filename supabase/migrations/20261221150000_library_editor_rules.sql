begin;

-- The issuer is authenticated by the application, never by a field in a
-- document. Only the database owner can accredit a specific membership
-- to supply original/delegated editorial material in the agreed scope.
create function private.apply_library_editor_rule(receipt uuid)
returns void language plpgsql set search_path='' as $$
declare
  entry private.library_deposits;
  policy private.library_editor_rules;
  doc jsonb; subject jsonb; source jsonb; approved jsonb; pointers jsonb:='{}';
  grant_key uuid;
begin
  select * into entry from private.library_deposits where id=receipt and problem is null;
  if not found then return; end if;
  select r.* into policy from private.library_editor_rules r join public.household_members m
    on m.id=r.membership_id and m.household_id=r.household_id and m.user_id=r.editor_id
    where r.membership_id=entry.membership_id and r.household_id=entry.household_id
      and r.editor_id=entry.user_id and r.revoked_at is null
      and entry.created_at>=r.received_from and clock_timestamp()<r.valid_until;
  if not found or exists(select 1 from private.library_document_grants g
    where g.household_id=entry.household_id and g.digest=entry.digest
      and (g.rule_id is null or g.revoked_at is not null)) then return; end if;

  select document into doc from private.library_documents where digest=entry.digest;
  if private.library_document_error(doc) is not null or (doc->>'generated_on')::date>current_date
     or doc#>'{import_policy,source_rights}' is not null then return; end if;
  subject:=jsonb_strip_nulls(jsonb_build_object(
    'schema',doc->>'schema_version','kind',coalesce(doc->>'profile_kind','producer'),
    'name',coalesce(doc#>>'{producer,name}',doc#>>'{place,name}'),
    'country',coalesce(doc#>>'{producer,country}',doc#>>'{place,country_code}'),
    'region',coalesce(doc#>>'{producer,region}',doc#>>'{place,region}')));

  -- Exact tuples, not a Cartesian product of permitted names and URLs.
  -- No partial admission of an input that mixes accredited and other origins.
  for source in select value from jsonb_array_elements(doc->'sources') loop
    if source#>>'{reuse,status}' is distinct from 'rights_not_reviewed'
       or (doc ? 'producer' and source#>>'{reuse,normalized_claim_publication}'
           is distinct from 'requires_curator_and_rights_review') then return; end if;
    select s into approved from jsonb_array_elements(policy.scope) s
      where s = subject || (source-array['id','checked_on','reuse']);
    if not found then return; end if;
    pointers:=pointers||jsonb_build_object(source->>'id',approved->>'url');
  end loop;

  -- Each revision receives an independent, retractable decision. Use the
  -- same projection and rights readers as the individually reviewed path.
  insert into private.library_document_grants
    (rule_id,digest,household_id,kinds,verified_sources,evidence,decided_by)
    values(policy.id,entry.digest,entry.household_id,policy.kinds,pointers,
      'editor rule '||policy.id||', receipt '||receipt,policy.decided_by)
    on conflict do nothing returning id into grant_key;
  if grant_key is not null then perform private.library_project_document(grant_key); end if;
end
$$;

create function private.on_library_editor_deposit()
returns trigger language plpgsql set search_path='' as $$
begin
  if new.user_id=auth.uid() then perform private.apply_library_editor_rule(new.id); end if;
  return new;
end
$$;

create trigger library_editor_deposit after insert on private.library_deposits
  for each row when (new.problem is null) execute function private.on_library_editor_deposit();

create function private.register_library_editor_rule(
  p_household uuid,p_editor uuid,p_scope jsonb,p_categories text[],p_individual_review text[],
  p_accreditation text,p_editorial_clearance text,p_valid_until timestamptz,
  p_received_from timestamptz default statement_timestamp()
) returns uuid language plpgsql set search_path='' as $$
declare
  membership uuid; rule_key uuid; receipt uuid; s jsonb; allowed text[];
  categories constant text[]:=array['identity','traits','fact','window'];
begin
  -- Same ordering as submit_library_attempt, including replay. Never acquire
  -- a digest lock while holding this lock (a concurrent deposit may own it).
  perform pg_advisory_xact_lock(hashtextextended('receipts:'||p_household||':'||p_editor,0));
  select id into membership from public.household_members
    where household_id=p_household and user_id=p_editor for key share;
  if not found or p_valid_until<=clock_timestamp() or not isfinite(p_received_from)
     or p_received_from>clock_timestamp() or jsonb_typeof(p_scope) is distinct from 'array' or p_scope='[]'
     or p_individual_review is null or array_position(p_individual_review,null) is not null
     or not p_individual_review <@ categories or not p_categories <@ categories then
    raise exception using errcode='22023',message='Check editor, period, sources and review obligations';
  end if;
  select array_agg(distinct k order by k) into allowed from unnest(p_categories) k
    where not k=any(p_individual_review);
  if allowed is null or not 'identity'=any(allowed) then
    raise exception using errcode='22023',message='Identity must be independently cleared for editorial use';
  end if;

  for s in select value from jsonb_array_elements(p_scope) loop
    if jsonb_typeof(s)<>'object' or not s ?& array['schema','kind','name','country','title','url']
       or s->>'url' !~ '^https://[^/@[:space:]]+([/?#]|$)'
       or not ((s->>'kind'='producer' and s ?& array['region','type'] and s->>'schema' in ('1.1.0','1.2.0'))
         or (s->>'kind' in ('appellation','region') and s->>'schema'='1.0.0'
             and (s->>'kind'='region' or s ? 'region')))
       or exists(select 1 from jsonb_each(s) x where jsonb_typeof(x.value)<>'string'
          or btrim(x.value#>>'{}')='' or x.key not in ('schema','kind','name','country','region','title','type','url')) then
      raise exception using errcode='22023',message='Register the exact subject and source together';
    end if;
  end loop;
  update private.library_editor_rules set revoked_at=clock_timestamp(),revoked_by=session_user,reason='Expired'
    where membership_id=membership and revoked_at is null and valid_until<=clock_timestamp();
  insert into private.library_editor_rules(membership_id,household_id,editor_id,scope,kinds,
      individual_review,accreditation,editorial_clearance,valid_until,received_from)
    values(membership,p_household,p_editor,p_scope,allowed,p_individual_review,
      p_accreditation,p_editorial_clearance,p_valid_until,p_received_from) returning id into rule_key;

  for receipt in select id from private.library_deposits
    where membership_id=membership and created_at>=p_received_from and problem is null
    order by created_at,id loop
    perform private.apply_library_editor_rule(receipt);
  end loop;
  return rule_key;
end
$$;

create function private.revoke_library_editor_rule(p_rule uuid,p_reason text)
returns void language plpgsql set search_path='' as $$
begin
  if nullif(btrim(p_reason),'') is null then raise exception 'Record a reason'; end if;
  update private.library_editor_rules set revoked_at=clock_timestamp(),revoked_by=session_user,reason=p_reason
    where id=p_rule and revoked_at is null;
end
$$;

revoke all on function private.apply_library_editor_rule(uuid),private.on_library_editor_deposit(),
  private.register_library_editor_rule(uuid,uuid,jsonb,text[],text[],text,text,timestamptz,timestamptz),
  private.revoke_library_editor_rule(uuid,text) from public,anon,authenticated,powersync_role,service_role;

commit;
