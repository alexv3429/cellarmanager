-- Versioned, explicitly reviewed shared references. A reference grants no
-- culinary score and textual similarity alone never establishes identity.
begin;
create table private.dish_reference_import_versions (
 reference text not null, version integer not null check(version>0), manifest jsonb not null,
 imported_at timestamptz not null default now(), primary key(reference,version)
);
create table private.dish_reference_import_heads (
 reference text primary key, version integer not null,
 foreign key(reference,version) references private.dish_reference_import_versions(reference,version)
);
create table private.dish_reference_import_keys (
 reference text not null, key text not null, dish_id uuid not null references private.dish_reference_identities(id),
 primary key(reference,key)
);
create table private.dish_reference_import_entries (
 reference text not null, version integer not null, key text not null, dish_id uuid not null references private.dish_reference_identities(id),
 names jsonb not null, profile_key text, primary key(reference,version,key),
 foreign key(reference,version) references private.dish_reference_import_versions(reference,version)
);
create table private.dish_reference_import_aliases (
 reference text not null, version integer not null, alias_id uuid not null references private.dish_reference_aliases(id),
 reviewed_by uuid not null, review_basis text not null, rights_basis text not null, valid_until timestamptz,
 primary key(reference,version,alias_id), foreign key(reference,version) references private.dish_reference_import_versions(reference,version)
);
-- An effective link is derived from the current versions of all independent
-- references. The bootstrap ID remains as a reversible alias of the profile.
create table private.dish_reference_import_profile_links (
 profile_key text primary key, dish_id uuid not null references private.dish_reference_identities(id),
 placeholder_id uuid not null references private.dish_reference_identities(id), preserve_target boolean not null
);
create table private.dish_reference_import_unresolved (
 reference text not null, version integer not null, language text not null check(language in ('en','fr')),
 label text not null, reviewed_by uuid not null, review_basis text not null, rights_basis text not null, valid_until timestamptz,
 primary key(reference,version,language,label), foreign key(reference,version) references private.dish_reference_import_versions(reference,version)
);
-- Item assertions bind to exact immutable source content and never grant access to it.
create table private.dish_reference_import_items (
 reference text not null, version integer not null,
 source_kind text not null check(source_kind in ('document','archive')),
 source_ref text not null, source_digest text not null,
 profile_index integer not null check(profile_index>=0), item_index integer not null check(item_index>=0),
 resolution text not null check(resolution in ('precise','ambiguous')),
 dish_id uuid references private.dish_reference_identities(id),
 first_vintage integer, last_vintage integer, format_ml integer, wine_color text,
 reviewed_by uuid not null, review_basis text not null, rights_basis text not null,
 primary key(reference,version,source_kind,source_ref,profile_index,item_index),
 foreign key(reference,version) references private.dish_reference_import_versions(reference,version),
 check ((resolution='precise' and dish_id is not null) or (resolution='ambiguous' and dish_id is null)),
 check(first_vintage is null or last_vintage is null or first_vintage<=last_vintage),
 check(format_ml is null or format_ml>0),
 check(wine_color is null or wine_color in ('red','white','rose','orange'))
);
-- Ownership is retained after withdrawal so an old broad automatic match is
-- never silently revived. The mapping then becomes an unresolved tombstone.
create table private.dish_reference_import_item_ownership (
 source_kind text not null, source_ref text not null, profile_index integer not null, item_index integer not null,
 primary key(source_kind,source_ref,profile_index,item_index)
);
revoke all on private.dish_reference_import_items, private.dish_reference_import_item_ownership
 from public,anon,authenticated,powersync_role,service_role;
revoke all on private.dish_reference_import_versions, private.dish_reference_import_heads,
 private.dish_reference_import_keys, private.dish_reference_import_entries, private.dish_reference_import_aliases, private.dish_reference_import_unresolved, private.dish_reference_import_profile_links
 from public,anon,authenticated,powersync_role,service_role;

create or replace function private.dish_alias_usable(a private.dish_reference_aliases) returns boolean
language sql stable set search_path='' as $$
 select a.verified and a.display_allowed and a.cross_household_reuse_allowed
  and (a.valid_until is null or a.valid_until>statement_timestamp())
  and (not exists(select 1 from private.dish_reference_import_aliases x where x.alias_id=a.id)
    or exists(select 1 from private.dish_reference_import_aliases x
      join private.dish_reference_import_heads h on h.reference=x.reference and h.version=x.version
      where x.alias_id=a.id and (x.valid_until is null or x.valid_until>statement_timestamp())))
$$;
create or replace function private.dish_authorization_deadline(p_household uuid) returns timestamptz
language sql stable security definer set search_path='' as $$
 select min(deadline) from (
  select a.valid_until deadline from private.dish_reference_aliases a where private.dish_alias_usable(a) and a.valid_until is not null
  union all
  select x.valid_until from private.dish_reference_import_aliases x
   join private.dish_reference_import_heads h on h.reference=x.reference and h.version=x.version
   join private.dish_reference_aliases a on a.id=x.alias_id
   where private.dish_alias_usable(a) and x.valid_until>statement_timestamp()
  union all
  select x.valid_until from private.dish_reference_import_unresolved x join private.dish_reference_import_heads h on h.reference=x.reference and h.version=x.version where x.valid_until>statement_timestamp()
  union all
  select r.valid_until from private.library_effective_grants(p_household) g
   join private.library_editor_rules r on r.id=g.rule_id where r.valid_until>statement_timestamp()
  union all select ((statement_timestamp() at time zone 'UTC')::date + 1)::timestamp at time zone 'UTC'
 ) deadlines
$$;
create or replace function private.dish_alias_key(p_value text) returns text
language sql immutable set search_path='' as $$
 select pg_catalog.btrim(pg_catalog.regexp_replace(pg_catalog.lower(
  extensions.unaccent('extensions.unaccent'::pg_catalog.regdictionary,coalesce(p_value,''))),
  '[[:space:]_.''(),;:!?-]+',' ','g'))
$$;
-- Expiration can happen without a transaction; the session version therefore
-- includes effective authorization, not only the raw alias row.
do $patch$
declare original text:=pg_get_functiondef('private.library_generation(uuid)'::regprocedure); changed text;
begin
 changed:=replace(original,'(a.valid_until is null or a.valid_until>statement_timestamp())','private.dish_alias_usable(a)');
 changed:=replace(changed, 'select md5(concat_ws(''|'',', 'select md5(concat_ws(''|'', (select jsonb_agg(jsonb_build_array(i.id,i.names,i.profile_key,i.status) order by i.id)::text from private.dish_reference_identities i), (select jsonb_agg(jsonb_build_array(h.reference,h.version) order by h.reference)::text from private.dish_reference_import_heads h), (select jsonb_agg(jsonb_build_array(x.reference,x.version,x.language,x.label,(x.valid_until is null or x.valid_until>statement_timestamp())) order by x.reference,x.version,x.language,x.label)::text from private.dish_reference_import_unresolved x join private.dish_reference_import_heads h on h.reference=x.reference and h.version=x.version),');
 if changed=original then raise exception 'Unexpected library generation definition'; end if;
 execute changed;
end $patch$;
-- An explicitly unresolved expression takes priority over automatic alias
-- matching, without deleting or attributing the underlying contribution.
do $unresolved_patch$
declare original text:=pg_get_functiondef('private.dish_identity_for_item(text,text,integer,integer,text,text)'::regprocedure); changed text;
begin
 changed:=replace(original, 'when resolved.n=1 then resolved.id',
  'when exists(select 1 from private.dish_reference_import_unresolved u
    join private.dish_reference_import_heads h on h.reference=u.reference and h.version=u.version
    where u.language=split_part(replace(lower(p_language),''_'',''-''),''-'',1)
      and private.dish_alias_key(u.label)=private.dish_alias_key(p_key)
      and (u.valid_until is null or u.valid_until>statement_timestamp())) then null
   when resolved.n=1 then resolved.id');
 if changed=original then raise exception 'Unexpected dish identity definition'; end if;
 execute changed;
end $unresolved_patch$;
create trigger dish_reference_import_heads_invalidate after insert or update or delete or truncate on private.dish_reference_import_heads
 for each statement execute function private.invalidate_common_library_cache();

-- Reuse the identifier already returned for scored dishes before this
-- migration. Creating identities does not copy scores or source text.
create function private.bootstrap_dish_profile_identities() returns void
language plpgsql security definer set search_path='' as $$
begin
 -- Reference imports and profile activation must serialize at the link boundary.
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('dish-reference-import',0));
 -- Avoid firing the global reference-cache invalidation trigger for a no-op.
 if exists(select 1 from public.enrichment_dish_profiles d
   where private.enrichment_profile_usable(d.profile_id)
    and not exists(select 1 from private.dish_reference_identities i where i.profile_key=d.dish_key and i.status='active')
    and not exists(select 1 from private.dish_reference_identities i where i.id=private.enrichment_seed_uuid('dish-profile:'||d.dish_key))) then
  insert into private.dish_reference_identities(id,names,profile_key)
  select distinct private.enrichment_seed_uuid('dish-profile:'||d.dish_key),'{}'::jsonb,d.dish_key
  from public.enrichment_dish_profiles d
  where private.enrichment_profile_usable(d.profile_id)
   and not exists(select 1 from private.dish_reference_identities i where i.profile_key=d.dish_key and i.status='active')
  on conflict do nothing;
 end if;
end $$;
revoke all on function private.bootstrap_dish_profile_identities() from public,anon,authenticated,powersync_role,service_role;
select private.bootstrap_dish_profile_identities();
create function private.bootstrap_dish_profiles_after_change() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 perform private.bootstrap_dish_profile_identities();
 return null;
end $$;
revoke all on function private.bootstrap_dish_profiles_after_change() from public,anon,authenticated,powersync_role,service_role;
create trigger dish_profile_bootstrap_review after insert or update on public.enrichment_profiles
 for each statement execute function private.bootstrap_dish_profiles_after_change();
create trigger dish_profile_bootstrap_dish after insert or update on public.enrichment_dish_profiles
 for each statement execute function private.bootstrap_dish_profiles_after_change();
create trigger dish_profile_bootstrap_knowledge after insert or update on public.enrichment_knowledge_versions
 for each statement execute function private.bootstrap_dish_profiles_after_change();
create trigger dish_profile_bootstrap_evidence after insert or update on public.enrichment_profile_evidence
 for each statement execute function private.bootstrap_dish_profiles_after_change();
create trigger dish_profile_bootstrap_policy after insert or update on public.enrichment_source_policies
 for each statement execute function private.bootstrap_dish_profiles_after_change();

-- A stable bootstrap ID remains callable during a reviewed temporary join.
-- Once the last source withdraws the link, the redirect disappears atomically.
create function private.dish_reference_resolved_id(p_id uuid) returns uuid
language sql stable security definer set search_path='' as $$
 select coalesce((select l.dish_id from private.dish_reference_import_profile_links l where l.placeholder_id=p_id),p_id)
$$;
revoke all on function private.dish_reference_resolved_id(uuid) from public,anon,authenticated,powersync_role,service_role;
-- A reviewed reference is discoverable in its own right, even before a
-- documentary occurrence or scoring profile exists. It carries no evidence
-- or score merely because its name is known.
do $discovery_patch$
declare original text:=pg_get_functiondef('public.get_pairing_dish_references(uuid)'::regprocedure); changed text;
begin
 changed:=replace(original,
  'ids as (select id from scored union select dish_id from items where dish_id is not null), rows as (',
  'ids as (select id from scored union select dish_id from items where dish_id is not null
    union select e.dish_id from private.dish_reference_import_entries e
      join private.dish_reference_import_heads h on h.reference=e.reference and h.version=e.version), rows as (');
 changed:=replace(changed, 'exists(select 1 from items x where x.dish_id=ids.id) has_editorial',
  'exists(select 1 from items x where x.dish_id=ids.id) has_editorial,
   exists(select 1 from private.dish_reference_import_entries e join private.dish_reference_import_heads h
     on h.reference=e.reference and h.version=e.version where e.dish_id=ids.id) has_reference,
   coalesce((select jsonb_agg(l.placeholder_id order by l.placeholder_id) from private.dish_reference_import_profile_links l
     where l.dish_id=ids.id and l.placeholder_id<>ids.id),''[]''::jsonb) redirect_ids');
 changed:=replace(changed, '''has_editorial'',has_editorial)', '''has_editorial'',has_editorial,''has_reference'',has_reference,''redirect_ids'',redirect_ids)');
 if changed=original or strpos(changed,'''has_reference'',has_reference')=0 or strpos(changed,'''redirect_ids'',redirect_ids')=0
   or strpos(changed,'union select e.dish_id from private.dish_reference_import_entries')=0 then
  raise exception 'Unexpected dish discovery definition'; end if;
 execute changed;
end $discovery_patch$;
do $redirect_patch$
declare original text:=pg_get_functiondef('public.get_dish_editorial_suggestions(uuid,uuid,uuid[],text[],uuid,integer)'::regprocedure); changed text;
begin
 changed:=replace(original, 'perform private.require_household_member(p_household_id);',
  'perform private.require_household_member(p_household_id); p_dish_id:=private.dish_reference_resolved_id(p_dish_id);');
 changed:=replace(changed,
  'if not exists(select 1 from private.current_dish_items(p_household_id) item where item.dish_id=p_dish_id) then',
  'if not exists(select 1 from private.current_dish_items(p_household_id) item where item.dish_id=p_dish_id)
    and not exists(select 1 from private.dish_reference_import_entries e
     join private.dish_reference_import_heads h on h.reference=e.reference and h.version=e.version where e.dish_id=p_dish_id) then');
 if changed=original or strpos(changed,'private.dish_reference_resolved_id(p_dish_id)')=0
   or strpos(changed,'private.dish_reference_import_entries e')=0 then raise exception 'Unexpected dish editorial suggestion definition'; end if;
 execute changed;
end $redirect_patch$;

create function private.reconcile_dish_reference_profiles() returns void
language plpgsql security definer set search_path='' as $$
declare previous record; requested record; placeholder uuid; current_identity uuid; keep_target boolean;
begin
 if exists(select 1 from private.dish_reference_import_entries e join private.dish_reference_import_heads h
    on h.reference=e.reference and h.version=e.version where e.profile_key is not null
    group by e.profile_key having count(distinct e.dish_id)>1)
  or exists(select 1 from private.dish_reference_import_entries e join private.dish_reference_import_heads h
    on h.reference=e.reference and h.version=e.version where e.profile_key is not null
    group by e.dish_id having count(distinct e.profile_key)>1) then
  raise exception 'Conflicting reviewed profile associations';
 end if;
 -- Remove only links no longer supported by any current reference. A prior
 -- independently established association is never cleared by an import.
 for previous in select l.* from private.dish_reference_import_profile_links l
  where not exists(select 1 from private.dish_reference_import_entries e
   join private.dish_reference_import_heads h on h.reference=e.reference and h.version=e.version
   where e.profile_key=l.profile_key and e.dish_id=l.dish_id) loop
  if not previous.preserve_target then
   update private.dish_reference_identities set profile_key=null where id=previous.dish_id and profile_key=previous.profile_key;
  end if;
  if previous.placeholder_id<>previous.dish_id and not previous.preserve_target then
   update private.dish_reference_identities set status='active' where id=previous.placeholder_id and profile_key=previous.profile_key;
  end if;
  delete from private.dish_reference_import_profile_links where profile_key=previous.profile_key;
 end loop;
 for requested in select distinct e.profile_key,e.dish_id from private.dish_reference_import_entries e
  join private.dish_reference_import_heads h on h.reference=e.reference and h.version=e.version
  where e.profile_key is not null and not exists(select 1 from private.dish_reference_import_profile_links l
    where l.profile_key=e.profile_key and l.dish_id=e.dish_id)
  order by e.profile_key loop
  placeholder:=private.enrichment_seed_uuid('dish-profile:'||requested.profile_key);
  select i.id into current_identity from private.dish_reference_identities i
   where i.profile_key=requested.profile_key and i.status='active';
  select exists(select 1 from private.dish_reference_identities i where i.id=requested.dish_id
   and i.profile_key=requested.profile_key) into keep_target;
  if exists(select 1 from private.dish_reference_identities i where i.id=requested.dish_id
     and i.profile_key is not null and i.profile_key<>requested.profile_key) then
   raise exception 'Dish identity already belongs to a different profile';
  end if;
  if current_identity is not null and current_identity<>requested.dish_id then
   if current_identity<>placeholder
    or exists(select 1 from private.dish_reference_identities i where i.id=placeholder and i.names<>'{}'::jsonb)
    or exists(select 1 from private.dish_reference_mappings m where m.dish_id=placeholder)
    or exists(select 1 from private.dish_reference_aliases a where a.dish_id=placeholder)
    or exists(select 1 from private.dish_reference_import_keys k where k.dish_id=placeholder) then
    raise exception 'Profile already belongs to a different reviewed dish identity';
   end if;
   update private.dish_reference_identities set status='withdrawn' where id=placeholder;
  end if;
  if placeholder<>requested.dish_id then
   insert into private.dish_reference_identities(id,names,profile_key,status)
    values(placeholder,'{}'::jsonb,requested.profile_key,'withdrawn') on conflict(id) do nothing;
   if not exists(select 1 from private.dish_reference_identities i where i.id=placeholder and i.profile_key=requested.profile_key and i.status='withdrawn') then
    raise exception 'Cannot preserve the scoring profile identity';
   end if;
  end if;
  update private.dish_reference_identities set profile_key=requested.profile_key,status='active' where id=requested.dish_id;
  insert into private.dish_reference_import_profile_links(profile_key,dish_id,placeholder_id,preserve_target)
   values(requested.profile_key,requested.dish_id,placeholder,keep_target or placeholder=requested.dish_id);
 end loop;
end $$;
revoke all on function private.reconcile_dish_reference_profiles() from public,anon,authenticated,powersync_role,service_role;

-- Authorized operators can obtain source coordinates only from currently
-- admitted structured items, without reading or editing private tables.
create function public.list_reviewed_dish_source_items(p_household_id uuid) returns jsonb
language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('source_kind',i.source_kind,'source_ref',i.source_ref,
  'source_digest',case when i.source_kind='document' then i.source_ref else
   (select e.document_sha256 from private.drinking_window_profile_exchanges e where e.id=i.source_ref::uuid) end,
  'profile_index',i.profile_index,'item_index',i.item_index,'raw_key',i.raw_key,'language',i.language,
  'first_vintage',i.first_vintage,'last_vintage',i.last_vintage,'format_ml',i.format_ml,'wine_color',i.wine_color)
  order by i.source_kind,i.source_ref,i.profile_index,i.item_index),'[]'::jsonb)
 from private.current_dish_items(p_household_id) i
$$;
revoke all on function public.list_reviewed_dish_source_items(uuid) from public,anon,authenticated,powersync_role,service_role;
grant execute on function public.list_reviewed_dish_source_items(uuid) to service_role;

-- All writes are atomic. Versions are immutable, with exact retries idempotent;
-- rollback of a reference is expressed as a new version, never ledger rewrite.
-- An identity_ref is an explicit reviewed cross-reference, not a text match.
create function public.import_reviewed_dish_reference(p_manifest jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare ref text; ver integer; entry jsonb; alias jsonb; dish uuid; previous uuid; v_alias_id uuid;
 profile text; link_ref text; link_key text; existing jsonb; normalized text; lang text; item jsonb; source_document jsonb; source_digest text;
begin
 if extensions.jsonb_matches_schema($schema${
  "type":"object","additionalProperties":false,"required":["format","schema_version","reference","version","entries"],
  "properties":{"format":{"const":"cellarmanager.dish_reference"},"schema_version":{"const":1},
   "reference":{"type":"string","pattern":"^[a-z0-9][a-z0-9-]{0,79}$"},"version":{"type":"integer","minimum":1,"maximum":2147483647},
   "entries":{"type":"array","maxItems":10000,"items":{"type":"object","additionalProperties":false,
    "required":["key","names","aliases","reviewed_by","review_basis","rights_basis"],"properties":{
     "key":{"type":"string","pattern":"^[a-z0-9][a-z0-9-]{0,79}$"},
     "identity_ref":{"type":["string","null"],"pattern":"^[a-z0-9][a-z0-9-]{0,79}/[a-z0-9][a-z0-9-]{0,79}$"},
     "profile_key":{"type":["string","null"],"pattern":"^[a-z0-9][a-z0-9_-]{0,79}$"},
     "reviewed_by":{"type":"string","format":"uuid"},"review_basis":{"type":"string","minLength":10,"maxLength":1000},
     "rights_basis":{"type":"string","minLength":10,"maxLength":1000},
     "names":{"type":"object","minProperties":1,"additionalProperties":false,"properties":{"en":{"type":"string","minLength":1,"maxLength":200},"fr":{"type":"string","minLength":1,"maxLength":200}}},
     "aliases":{"type":"array","maxItems":100,"items":{"type":"object","additionalProperties":false,"required":["language","text","reviewed_by","review_basis","rights_basis"],
      "properties":{"language":{"enum":["en","fr"]},"text":{"type":"string","minLength":2,"maxLength":200},
       "reviewed_by":{"type":"string","format":"uuid"},"review_basis":{"type":"string","minLength":10,"maxLength":1000},
       "rights_basis":{"type":"string","minLength":10,"maxLength":1000},"valid_until":{"type":["string","null"],"format":"date-time"}}}}
    }}},
   "items":{"type":"array","maxItems":10000,"items":{"type":"object","additionalProperties":false,
    "required":["source_kind","source_ref","source_digest","profile_index","item_index","resolution","reviewed_by","review_basis","rights_basis"],
    "properties":{"source_kind":{"enum":["document","archive"]},"source_ref":{"type":"string","minLength":1,"maxLength":128},
     "source_digest":{"type":"string","pattern":"^[a-f0-9]{64}$"},"profile_index":{"type":"integer","minimum":0,"maximum":2147483647},
     "item_index":{"type":"integer","minimum":0,"maximum":2147483647},"resolution":{"enum":["precise","ambiguous"]},
     "identity_ref":{"type":["string","null"],"pattern":"^[a-z0-9][a-z0-9-]{0,79}/[a-z0-9][a-z0-9-]{0,79}$"},
     "first_vintage":{"type":["integer","null"],"minimum":1000,"maximum":9999},"last_vintage":{"type":["integer","null"],"minimum":1000,"maximum":9999},
     "format_ml":{"type":["integer","null"],"minimum":1,"maximum":100000},"wine_color":{"enum":["red","white","rose","orange",null]},
     "reviewed_by":{"type":"string","format":"uuid"},"review_basis":{"type":"string","minLength":10,"maxLength":1000},
     "rights_basis":{"type":"string","minLength":10,"maxLength":1000}}}},
   "unresolved":{"type":"array","maxItems":10000,"items":{"type":"object","additionalProperties":false,
    "required":["language","text","reviewed_by","review_basis","rights_basis"],
    "properties":{"language":{"enum":["en","fr"]},"text":{"type":"string","minLength":2,"maxLength":200},
     "reviewed_by":{"type":"string","format":"uuid"},"review_basis":{"type":"string","minLength":10,"maxLength":1000},
     "rights_basis":{"type":"string","minLength":10,"maxLength":1000},"valid_until":{"type":["string","null"],"format":"date-time"}}}}
 }}$schema$::json,p_manifest) is not true then raise exception 'Invalid reviewed dish reference manifest'; end if;
 ref:=p_manifest->>'reference'; ver:=(p_manifest->>'version')::integer;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('dish-reference-import',0));
 select manifest into existing from private.dish_reference_import_versions where reference=ref and version=ver;
 if found then
  if existing<>p_manifest then raise exception 'Reference version already exists with different contents'; end if;
  if exists(select 1 from private.dish_reference_import_heads where reference=ref and version=ver) then
   return jsonb_build_object('reference',ref,'version',ver,'status','already_imported');
  end if;
  raise exception 'An older reference version cannot be reactivated';
 end if;
 if exists(select 1 from private.dish_reference_import_heads where reference=ref and version>=ver) then raise exception 'Reference versions must increase'; end if;
 if (select count(*)<>count(distinct x->>'key') from jsonb_array_elements(p_manifest->'entries') x) then raise exception 'Duplicate identity key'; end if;
 if exists(select 1 from jsonb_array_elements(p_manifest->'entries') x where x->>'profile_key' is not null
    group by x->>'profile_key' having count(*)>1) then raise exception 'Duplicate profile key'; end if;
 insert into private.dish_reference_import_versions values(ref,ver,p_manifest,now());
 for entry in select value from jsonb_array_elements(p_manifest->'entries') loop
  if length(btrim(entry->>'review_basis'))<10 or length(btrim(entry->>'rights_basis'))<10 then raise exception 'Entry lacks review or reuse rights'; end if;
  perform (entry->>'reviewed_by')::uuid;
  profile:=entry->>'profile_key'; dish:=null; previous:=null;
  select k.dish_id into previous from private.dish_reference_import_keys k where k.reference=ref and k.key=entry->>'key';
  if entry->>'identity_ref' is not null then
   link_ref:=split_part(entry->>'identity_ref','/',1); link_key:=split_part(entry->>'identity_ref','/',2);
   select k.dish_id into dish from private.dish_reference_import_keys k where k.reference=link_ref and k.key=link_key;
   if dish is null then raise exception 'Unknown reviewed identity reference %',entry->>'identity_ref'; end if;
  elsif previous is not null then dish:=previous;
  elsif profile is not null then
   -- An explicitly reviewed assertion of the same stable profile can reuse
   -- its one current identity; a similar name alone never establishes this.
   select l.dish_id into dish from private.dish_reference_import_profile_links l where l.profile_key=profile;
   dish:=coalesce(dish,private.enrichment_seed_uuid('dish-reference:'||ref||':'||(entry->>'key')));
  else
   -- A reviewed preparation owns its own stable ID even when a scoring
   -- profile exists. The association can then be withdrawn without
   -- silently turning another source's preparation into that profile.
   dish:=private.enrichment_seed_uuid('dish-reference:'||ref||':'||(entry->>'key'));
  end if;
  if previous is not null and previous<>dish then raise exception 'Reference key cannot change identity'; end if;
  if exists(select 1 from private.dish_reference_identities i where i.id=dish and i.names<>'{}'::jsonb)
    and not exists(select 1 from private.dish_reference_import_keys k where k.dish_id=dish) then
   raise exception 'Existing independently reviewed names require separate management'; end if;
  insert into private.dish_reference_identities(id,names,profile_key) values(dish,'{}'::jsonb,null)
   on conflict(id) do update set status='active';
  insert into private.dish_reference_import_keys(reference,key,dish_id) values(ref,entry->>'key',dish) on conflict do nothing;
  insert into private.dish_reference_import_entries values(ref,ver,entry->>'key',dish,entry->'names',profile);
  for alias in select value from jsonb_array_elements(entry->'aliases') loop
   lang:=alias->>'language'; normalized:=btrim(alias->>'text');
   if length(normalized)<2 or length(btrim(alias->>'review_basis'))<10 or length(btrim(alias->>'rights_basis'))<10 then raise exception 'Alias lacks review or reuse rights'; end if;
   perform (alias->>'reviewed_by')::uuid;
   select a.id into v_alias_id from private.dish_reference_aliases a where a.dish_id=dish and a.language=lang and a.alias=normalized;
   if v_alias_id is not null and not exists(select 1 from private.dish_reference_import_aliases x where x.alias_id=v_alias_id) then
    raise exception 'Existing independently reviewed alias requires separate management'; end if;
   if v_alias_id is null then
    insert into private.dish_reference_aliases(dish_id,language,alias,verified,display_allowed,cross_household_reuse_allowed,reviewed_by,review_basis,rights_basis)
     values(dish,lang,normalized,true,true,true,(alias->>'reviewed_by')::uuid,alias->>'review_basis',alias->>'rights_basis') returning id into v_alias_id;
   end if;
   insert into private.dish_reference_import_aliases values(ref,ver,v_alias_id,(alias->>'reviewed_by')::uuid,alias->>'review_basis',alias->>'rights_basis',nullif(alias->>'valid_until','')::timestamptz);
  end loop;
 end loop;
 for alias in select value from jsonb_array_elements(coalesce(p_manifest->'unresolved','[]'::jsonb)) loop
  if length(btrim(alias->>'text'))<2 or length(btrim(alias->>'review_basis'))<10 or length(btrim(alias->>'rights_basis'))<10 then raise exception 'Unresolved rule lacks review or reuse rights'; end if;
  insert into private.dish_reference_import_unresolved values(ref,ver,alias->>'language',btrim(alias->>'text'),(alias->>'reviewed_by')::uuid,alias->>'review_basis',alias->>'rights_basis',nullif(alias->>'valid_until','')::timestamptz);
 end loop;
 for item in select value from jsonb_array_elements(coalesce(p_manifest->'items','[]'::jsonb)) loop
  if length(btrim(item->>'review_basis'))<10 or length(btrim(item->>'rights_basis'))<10 then raise exception 'Item lacks review or reuse rights'; end if;
  if item->>'resolution'='precise' and item->>'identity_ref' is null or item->>'resolution'='ambiguous' and item->>'identity_ref' is not null then
   raise exception 'Item resolution and identity must agree'; end if;
  if item->>'first_vintage' is not null and item->>'last_vintage' is not null and (item->>'first_vintage')::integer>(item->>'last_vintage')::integer then
   raise exception 'Invalid item vintage bounds'; end if;
  source_document:=null; source_digest:=null;
  if item->>'source_kind'='document' then
   select d.document,d.digest into source_document,source_digest from private.library_documents d where d.digest=item->>'source_ref';
  else
   if item->>'source_ref' !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then raise exception 'Invalid archive reference'; end if;
   select d.document,d.document_sha256 into source_document,source_digest from private.drinking_window_profile_exchanges d where d.id=(item->>'source_ref')::uuid;
  end if;
  if source_document is null or source_digest is distinct from item->>'source_digest'
   or jsonb_typeof(source_document->'pairing_profiles'->(item->>'profile_index')::integer->'pairings'->(item->>'item_index')::integer) is distinct from 'object' then
   raise exception 'Unknown source item or mismatched content digest'; end if;
  dish:=null;
  if item->>'resolution'='precise' then
   link_ref:=split_part(item->>'identity_ref','/',1); link_key:=split_part(item->>'identity_ref','/',2);
   select k.dish_id into dish from private.dish_reference_import_keys k
    join private.dish_reference_import_entries e on e.reference=k.reference and e.key=k.key
    where k.reference=link_ref and k.key=link_key and ((e.reference=ref and e.version=ver) or
     exists(select 1 from private.dish_reference_import_heads h where h.reference=e.reference and h.version=e.version));
   if dish is null then raise exception 'Unknown current reviewed item identity'; end if;
  end if;
  if exists(select 1 from private.dish_reference_mappings m where m.source_kind=item->>'source_kind' and m.source_ref=item->>'source_ref'
     and m.profile_index=(item->>'profile_index')::integer and m.item_index=(item->>'item_index')::integer)
    and not exists(select 1 from private.dish_reference_import_item_ownership o where o.source_kind=item->>'source_kind' and o.source_ref=item->>'source_ref'
     and o.profile_index=(item->>'profile_index')::integer and o.item_index=(item->>'item_index')::integer) then
   raise exception 'Existing independently reviewed item requires separate management'; end if;
  insert into private.dish_reference_import_item_ownership values(item->>'source_kind',item->>'source_ref',(item->>'profile_index')::integer,(item->>'item_index')::integer) on conflict do nothing;
  insert into private.dish_reference_import_items values(ref,ver,item->>'source_kind',item->>'source_ref',source_digest,
   (item->>'profile_index')::integer,(item->>'item_index')::integer,item->>'resolution',dish,
   (item->>'first_vintage')::integer,(item->>'last_vintage')::integer,(item->>'format_ml')::integer,item->>'wine_color',
   (item->>'reviewed_by')::uuid,item->>'review_basis',item->>'rights_basis');
 end loop;
 insert into private.dish_reference_import_heads values(ref,ver) on conflict(reference) do update set version=excluded.version;
 -- Conflicting independent current reviews cannot be guessed or overwritten.
 if exists(select 1 from private.dish_reference_import_items x join private.dish_reference_import_heads h on h.reference=x.reference and h.version=x.version
  group by x.source_kind,x.source_ref,x.profile_index,x.item_index
  having count(distinct jsonb_build_array(x.resolution,x.dish_id,x.first_vintage,x.last_vintage,x.format_ml,x.wine_color))>1) then
  raise exception 'Conflicting reviewed item mappings'; end if;
 insert into private.dish_reference_mappings(source_kind,source_ref,profile_index,item_index,resolution,dish_id,first_vintage,last_vintage,format_ml,wine_color)
 select o.source_kind,o.source_ref,o.profile_index,o.item_index,coalesce(x.resolution,'ambiguous'),x.dish_id,x.first_vintage,x.last_vintage,x.format_ml,x.wine_color
 from private.dish_reference_import_item_ownership o left join lateral (
  select i.* from private.dish_reference_import_items i join private.dish_reference_import_heads h on h.reference=i.reference and h.version=i.version
  where i.source_kind=o.source_kind and i.source_ref=o.source_ref and i.profile_index=o.profile_index and i.item_index=o.item_index
   and (i.resolution='ambiguous' or exists(select 1 from private.dish_reference_import_entries e
     join private.dish_reference_import_heads eh on eh.reference=e.reference and eh.version=e.version where e.dish_id=i.dish_id))
  order by i.reference limit 1
 ) x on true
 on conflict(source_kind,source_ref,profile_index,item_index) do update set resolution=excluded.resolution,dish_id=excluded.dish_id,
  first_vintage=excluded.first_vintage,last_vintage=excluded.last_vintage,format_ml=excluded.format_ml,wine_color=excluded.wine_color;

 perform private.reconcile_dish_reference_profiles();
 -- Names remain visible only while at least one current reviewed reference
 -- authorizes them. Different languages may come from independent references.
 update private.dish_reference_identities i set names=coalesce((
  select jsonb_object_agg(chosen.language,chosen.name) from (
   select distinct on (n.key) n.key language,n.value name
   from private.dish_reference_import_entries e join private.dish_reference_import_heads h on h.reference=e.reference and h.version=e.version
   cross join lateral jsonb_each_text(e.names) n where e.dish_id=i.id order by n.key,e.reference,e.key
  ) chosen),'{}'::jsonb)
 where exists(select 1 from private.dish_reference_import_keys k where k.dish_id=i.id);
 return jsonb_build_object('reference',ref,'version',ver,'status','imported');
end $$;
revoke all on function public.import_reviewed_dish_reference(jsonb) from public,anon,authenticated,powersync_role,service_role;
grant execute on function public.import_reviewed_dish_reference(jsonb) to service_role;
commit;
