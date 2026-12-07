begin;

-- Historical fact manifests must be verifiable without reconstructing a
-- draft. Refuse to manufacture historical hashes for already published
-- facts: those would require a separately reviewed migration.
do $migration$
begin
  if exists(select 1 from private.common_library_fact_version_members m
    join public.drinking_window_reference_versions v on v.id=m.version_id where v.status in ('active','superseded')) then
    raise exception 'Published common facts require a reviewed historical hash migration';
  end if;
end;
$migration$;

create table private.common_library_fact_member_hashes (
  version_id uuid not null,
  revision_id uuid not null,
  subject_sha256 text not null check(subject_sha256 ~ '^[0-9a-f]{64}$'),
  profile_kind text not null check(profile_kind in ('producer','appellation','region')),
  profile_id uuid not null,
  primary key(version_id,revision_id),
  foreign key(version_id,revision_id) references private.common_library_fact_version_members(version_id,revision_id) on delete cascade
);
revoke all on private.common_library_fact_member_hashes from public,anon,authenticated,powersync_role,service_role;
insert into private.common_library_fact_member_hashes(version_id,revision_id,subject_sha256,profile_kind,profile_id)
  select version_id,revision_id,private.common_library_fact_review_fingerprint(revision_id),
    private.common_library_fact_profile(revision_id)->>'kind',(private.common_library_fact_profile(revision_id)->>'id')::uuid
  from private.common_library_fact_version_members;

create function private.record_common_library_fact_member_hash()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into private.common_library_fact_member_hashes(version_id,revision_id,subject_sha256,profile_kind,profile_id)
    values(new.version_id,new.revision_id,private.common_library_fact_review_fingerprint(new.revision_id),
      private.common_library_fact_profile(new.revision_id)->>'kind',(private.common_library_fact_profile(new.revision_id)->>'id')::uuid);
  return new;
end;
$$;
revoke all on function private.record_common_library_fact_member_hash() from public,anon,authenticated,powersync_role,service_role;
create trigger common_library_fact_member_hash_after_insert after insert on private.common_library_fact_version_members
  for each row execute function private.record_common_library_fact_member_hash();

-- A changed or missing historical hash invalidates any later selective
-- revision. Snapshot fingerprints also include the original hash, not only
-- the current source state.
do $migration$
declare v_definition text;
  v_old_issue text := $old$    union all select 'stale_candidate',c.candidate_revision_id from private.common_library_fact_revision_changes c$old$;
  v_new_issue text := $new$    union all select 'baseline_fact_changed',m.revision_id from private.common_library_fact_version_members m
      left join private.common_library_fact_member_hashes h on h.version_id=m.version_id and h.revision_id=m.revision_id
      where m.version_id=v_lineage.base_version_id and (h.subject_sha256 is null
        or h.subject_sha256 is distinct from private.common_library_fact_review_fingerprint(m.revision_id)
        or pg_catalog.jsonb_build_object('kind',h.profile_kind,'id',h.profile_id) is distinct from private.common_library_fact_profile(m.revision_id))
    union all select 'stale_candidate',c.candidate_revision_id from private.common_library_fact_revision_changes c$new$;
  v_old_hash text := $old$'profile',private.common_library_fact_profile(m.revision_id)) order by m.revision_id)$old$;
  v_new_hash text := $new$'profile',private.common_library_fact_profile(m.revision_id),
      'published_snapshot',(select pg_catalog.jsonb_build_object('sha256',h.subject_sha256,'profile_kind',h.profile_kind,'profile_id',h.profile_id)
        from private.common_library_fact_member_hashes h where h.version_id=m.version_id and h.revision_id=m.revision_id)) order by m.revision_id)$new$;
begin
  select pg_catalog.pg_get_functiondef('private.common_library_fact_revision_issues(uuid)'::regprocedure) into v_definition;
  if v_definition is null or (length(v_definition)-length(replace(v_definition,v_old_issue,'')))<>length(v_old_issue) then
    raise exception 'Fact issue checks changed; refusing unsafe historical hash replacement';
  end if;
  execute replace(v_definition,v_old_issue,v_new_issue);
  select pg_catalog.pg_get_functiondef('private.common_library_fact_revision_fingerprint(uuid)'::regprocedure) into v_definition;
  if v_definition is null or (length(v_definition)-length(replace(v_definition,v_old_hash,'')))<>length(v_old_hash) then
    raise exception 'Fact fingerprint changed; refusing unsafe historical hash replacement';
  end if;
  execute replace(v_definition,v_old_hash,v_new_hash);
end;
$migration$;

commit;
