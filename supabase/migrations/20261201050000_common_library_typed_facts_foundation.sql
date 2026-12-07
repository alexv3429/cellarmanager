begin;

-- Typed common knowledge. These are additions to the existing canonical
-- graph, not another identity catalogue. Nothing in this migration imports,
-- approves, publishes or changes an existing fact, window or household.
create table public.common_library_fact_revisions (
  id uuid primary key default pg_catalog.gen_random_uuid(),
  predecessor_id uuid references public.common_library_fact_revisions(id),
  subject_kind text not null check(subject_kind in ('producer','product','release','package','appellation','region')),
  wine_entity_id uuid references public.wine_reference_entities(id),
  place_id uuid references public.enrichment_places(id),
  fact_family text not null check(fact_family in ('narrative','grape','structure')),
  assertion_origin text not null check(assertion_origin in ('documented_fact','producer_statement','editorial_estimate','recommendation')),
  first_vintage_year integer check(first_vintage_year between 1800 and 2200),
  last_vintage_year integer check(last_vintage_year between 1800 and 2200),
  wine_color text check(wine_color in ('red','white','rose','sparkling','sweet','fortified','other')),
  confidence numeric(4,3) check(confidence between 0 and 1),
  review_status text not null default 'draft' check(review_status in ('draft','reviewed','rejected')),
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  review_reason text,
  check((subject_kind in ('producer','product','release','package') and wine_entity_id is not null and place_id is null)
    or (subject_kind in ('appellation','region') and place_id is not null and wine_entity_id is null)),
  check(last_vintage_year is null or first_vintage_year is not null),
  check(last_vintage_year is null or last_vintage_year>=first_vintage_year),
  check(predecessor_id is distinct from id),
  check((review_status='draft' and reviewed_by is null and reviewed_at is null and review_reason is null)
    or (review_status in ('reviewed','rejected') and reviewed_by is not null and reviewed_at is not null and review_reason is not null
      and length(pg_catalog.btrim(review_reason)) between 10 and 2000))
);
create index common_library_fact_revisions_wine_subject_idx
  on public.common_library_fact_revisions(wine_entity_id,fact_family,review_status) where wine_entity_id is not null;
create index common_library_fact_revisions_place_subject_idx
  on public.common_library_fact_revisions(place_id,fact_family,review_status) where place_id is not null;
create index common_library_fact_revisions_predecessor_idx on public.common_library_fact_revisions(predecessor_id);

-- Exactly one named narrative field per fact keeps the meaning and source
-- granular; it is not an untyped attribute/value or imported JSON container.
create table public.common_library_narrative_facts (
  revision_id uuid primary key references public.common_library_fact_revisions(id),
  language text not null check(language ~ '^[a-z]{2}(-[A-Z]{2})?$'),
  history_text text, terroir_text text, vinification_text text, ageing_text text,
  service_text text, pairing_text text, style_text text,
  check(pg_catalog.num_nonnulls(history_text,terroir_text,vinification_text,ageing_text,service_text,pairing_text,style_text)=1),
  check(length(pg_catalog.btrim(coalesce(history_text,terroir_text,vinification_text,ageing_text,service_text,pairing_text,style_text))) between 2 and 2000)
);
create table public.common_library_grape_facts (
  revision_id uuid primary key references public.common_library_fact_revisions(id),
  grape_name text not null check(length(pg_catalog.btrim(grape_name)) between 2 and 150),
  percentage numeric(5,2) check(percentage > 0 and percentage <= 100)
);
create index common_library_grape_facts_name_idx on public.common_library_grape_facts
  (private.normalize_wine_reference_text(grape_name));
create table public.common_library_structure_facts (
  revision_id uuid primary key references public.common_library_fact_revisions(id),
  body numeric(3,2) check(body between 0 and 5),
  acidity numeric(3,2) check(acidity between 0 and 5),
  tannin numeric(3,2) check(tannin between 0 and 5),
  sweetness numeric(3,2) check(sweetness between 0 and 5),
  alcohol numeric(3,2) check(alcohol between 0 and 5),
  freshness numeric(3,2) check(freshness between 0 and 5),
  savory numeric(3,2) check(savory between 0 and 5),
  check(pg_catalog.num_nonnulls(body,acidity,tannin,sweetness,alcohol,freshness,savory)>0)
);
create table public.common_library_fact_evidence (
  revision_id uuid not null references public.common_library_fact_revisions(id),
  evidence_id uuid not null references public.enrichment_evidence(id),
  evidence_role text not null check(evidence_role in ('supports','contradicts','context')),
  primary key(revision_id,evidence_id,evidence_role)
);
create index common_library_fact_evidence_evidence_idx on public.common_library_fact_evidence(evidence_id);

-- Version membership is only a prepared foundation. Until the existing
-- publication and restore transactions include it, no application writes or
-- publication API is granted for these new facts.
create table private.common_library_fact_version_members (
  version_id uuid not null references public.drinking_window_reference_versions(id),
  revision_id uuid not null references public.common_library_fact_revisions(id),
  primary key(version_id,revision_id)
);

create function private.guard_common_library_fact_version_member()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_version uuid; v_fact uuid; v_status text;
begin
  if tg_op='UPDATE' then raise exception using errcode='23514', message='Fact snapshot membership cannot be changed in place'; end if;
  if tg_op='DELETE' then v_version:=old.version_id; v_fact:=old.revision_id;
  else v_version:=new.version_id; v_fact:=new.revision_id; end if;
  select status into v_status from public.drinking_window_reference_versions where id=v_version for share;
  if v_status is distinct from 'draft' then
    raise exception using errcode='23514', message='Published fact snapshot membership is immutable';
  end if;
  if tg_op='INSERT' and not exists (
    select 1 from public.common_library_fact_revisions r
    join public.common_library_fact_evidence link on link.revision_id=r.id and link.evidence_role='supports'
    join public.enrichment_evidence evidence on evidence.id=link.evidence_id and evidence.review_status='reviewed'
    join public.enrichment_source_policies policy on policy.id=evidence.source_policy_id and policy.source_id=evidence.source_id
    where r.id=v_fact and r.review_status='reviewed' and policy.status='reviewed'
      and policy.normalized_storage_right='allowed' and policy.cross_household_reuse_right='allowed'
      and policy.display_right='allowed' and policy.effective_from<=current_date
      and (policy.effective_to is null or policy.effective_to>=current_date)
      and (evidence.wine_color is null or evidence.wine_color=r.wine_color)
      and ((r.subject_kind='producer' and evidence.scope_level='producer' and evidence.producer_id=r.wine_entity_id)
        or (r.subject_kind='product' and evidence.scope_level='product' and evidence.product_id=r.wine_entity_id)
        or (r.subject_kind='release' and evidence.scope_level='release' and evidence.release_id=r.wine_entity_id)
        or (r.subject_kind='package' and evidence.scope_level='package' and evidence.package_id=r.wine_entity_id)
        or (r.subject_kind in ('region','appellation') and evidence.scope_level in ('place','vintage')
          and evidence.place_id=r.place_id and (evidence.vintage_year is null
            or (r.first_vintage_year=evidence.vintage_year and r.last_vintage_year=evidence.vintage_year))))
  ) then raise exception using errcode='23514', message='A fact snapshot requires a reviewed fact and currently reusable source'; end if;
  return case when tg_op='DELETE' then old else new end;
end;
$$;
create trigger common_library_fact_version_members_guard before insert or update or delete
on private.common_library_fact_version_members for each row execute function private.guard_common_library_fact_version_member();

-- Fail closed until both selective publication and restoration include fact
-- membership in their fingerprints, impact and atomic switch. In particular,
-- an old window-only publisher must never silently discard common facts.
create function private.block_unintegrated_common_fact_publication()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status='active' and old.status is distinct from 'active' and (
    exists(select 1 from private.common_library_fact_version_members where version_id=new.id)
    or exists(select 1 from private.common_library_fact_version_members m
      join public.drinking_window_reference_versions v on v.id=m.version_id
      where v.status in ('active','superseded'))
  ) then
    raise exception using errcode='23514', message='Common fact publication requires the integrated reference workflow';
  end if;
  return new;
end;
$$;
create trigger common_library_facts_publication_guard before update of status on public.drinking_window_reference_versions
for each row execute function private.block_unintegrated_common_fact_publication();

create function private.validate_common_library_fact_root()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_type text; v_parent public.common_library_fact_revisions%rowtype;
begin
  if tg_op in ('UPDATE','DELETE') and old.review_status<>'draft' then
    raise exception using errcode='23514', message='Reviewed common facts are immutable';
  end if;
  if tg_op='DELETE' then return old; end if;
  if tg_op='UPDATE' and (new.id is distinct from old.id or new.predecessor_id is distinct from old.predecessor_id
    or new.subject_kind is distinct from old.subject_kind or new.wine_entity_id is distinct from old.wine_entity_id
    or new.place_id is distinct from old.place_id or new.fact_family is distinct from old.fact_family
    or new.created_by is distinct from old.created_by or new.created_at is distinct from old.created_at) then
    raise exception using errcode='23514', message='A fact revision cannot change its identity or provenance';
  end if;
  if new.wine_entity_id is not null then
    select entity_type into v_type from public.wine_reference_entities where id=new.wine_entity_id;
    if v_type is distinct from new.subject_kind or not coalesce(case new.subject_kind
      when 'producer' then exists(select 1 from public.wine_reference_producers where id=new.wine_entity_id)
      when 'product' then exists(select 1 from public.wine_reference_products where id=new.wine_entity_id)
      when 'release' then exists(select 1 from public.wine_reference_releases where id=new.wine_entity_id)
      when 'package' then exists(select 1 from public.wine_reference_packages where id=new.wine_entity_id)
      else false end,false) then
      raise exception using errcode='23514', message='Fact subject does not match the canonical wine identity type';
    end if;
  else
    select place_type into v_type from public.enrichment_places where id=new.place_id;
    if not coalesce((new.subject_kind='appellation' and v_type='appellation')
      or (new.subject_kind='region' and v_type in ('region','subregion')),false) then
      raise exception using errcode='23514', message='Fact subject does not match the canonical place type';
    end if;
  end if;
  if new.predecessor_id is not null then
    select * into v_parent from public.common_library_fact_revisions where id=new.predecessor_id;
    if not found or v_parent.review_status<>'reviewed' or v_parent.subject_kind<>new.subject_kind
      or v_parent.wine_entity_id is distinct from new.wine_entity_id or v_parent.place_id is distinct from new.place_id
      or v_parent.fact_family<>new.fact_family then
      raise exception using errcode='23514', message='The predecessor must be a reviewed fact for the same subject and family';
    end if;
  end if;
  if new.review_status='reviewed' and not exists (
    select 1 from public.common_library_fact_evidence link
    join public.enrichment_evidence evidence on evidence.id=link.evidence_id
    join public.enrichment_source_policies policy on policy.id=evidence.source_policy_id and policy.source_id=evidence.source_id
    where link.revision_id=new.id and link.evidence_role='supports' and evidence.review_status='reviewed'
      and policy.status='reviewed' and policy.normalized_storage_right='allowed'
      and policy.cross_household_reuse_right='allowed' and policy.display_right='allowed'
      and policy.effective_from<=current_date and (policy.effective_to is null or policy.effective_to>=current_date)
      and (evidence.wine_color is null or evidence.wine_color=new.wine_color)
      and ((new.subject_kind='producer' and evidence.scope_level='producer' and evidence.producer_id=new.wine_entity_id)
        or (new.subject_kind='product' and evidence.scope_level='product' and evidence.product_id=new.wine_entity_id)
        or (new.subject_kind='release' and evidence.scope_level='release' and evidence.release_id=new.wine_entity_id)
        or (new.subject_kind='package' and evidence.scope_level='package' and evidence.package_id=new.wine_entity_id)
        or (new.subject_kind in ('region','appellation') and evidence.scope_level in ('place','vintage')
          and evidence.place_id=new.place_id and (evidence.vintage_year is null
            or (new.first_vintage_year=evidence.vintage_year and new.last_vintage_year=evidence.vintage_year))))
  ) then
    raise exception using errcode='23514', message='Reviewed common facts require a reviewed reusable supporting source';
  end if;
  return new;
end;
$$;
create trigger common_library_fact_root_guard before insert or update or delete on public.common_library_fact_revisions
for each row execute function private.validate_common_library_fact_root();

create function private.guard_common_library_fact_detail()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_family text; v_status text; v_expected text;
begin
  v_id := case when tg_op='DELETE' then old.revision_id else new.revision_id end;
  if tg_op='UPDATE' and new.revision_id is distinct from old.revision_id then
    raise exception using errcode='23514', message='A fact detail cannot change revision';
  end if;
  select fact_family,review_status into v_family,v_status from public.common_library_fact_revisions where id=v_id for share;
  if not found or v_status<>'draft' then
    raise exception using errcode='23514', message='Only a draft common fact can be edited';
  end if;
  v_expected := case tg_table_name when 'common_library_narrative_facts' then 'narrative'
    when 'common_library_grape_facts' then 'grape' when 'common_library_structure_facts' then 'structure' else v_family end;
  if v_family<>v_expected then raise exception using errcode='23514', message='Fact detail type does not match its revision'; end if;
  return case when tg_op='DELETE' then old else new end;
end;
$$;
create trigger common_library_narrative_guard before insert or update or delete on public.common_library_narrative_facts
for each row execute function private.guard_common_library_fact_detail();
create trigger common_library_grape_guard before insert or update or delete on public.common_library_grape_facts
for each row execute function private.guard_common_library_fact_detail();
create trigger common_library_structure_guard before insert or update or delete on public.common_library_structure_facts
for each row execute function private.guard_common_library_fact_detail();
create trigger common_library_evidence_guard before insert or update or delete on public.common_library_fact_evidence
for each row execute function private.guard_common_library_fact_detail();

create function private.validate_common_library_fact_shape()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_family text; v_count integer; v_predecessor uuid;
begin
  if tg_table_name='common_library_fact_revisions' then
    v_id := new.id;
  elsif tg_op='DELETE' then
    v_id := old.revision_id;
  else
    v_id := new.revision_id;
  end if;
  select fact_family,predecessor_id into v_family,v_predecessor from public.common_library_fact_revisions where id=v_id;
  if not found then return null; end if;
  select (exists(select 1 from public.common_library_narrative_facts where revision_id=v_id))::integer
       + (exists(select 1 from public.common_library_grape_facts where revision_id=v_id))::integer
       + (exists(select 1 from public.common_library_structure_facts where revision_id=v_id))::integer into v_count;
  if v_count<>1 or not ((v_family='narrative' and exists(select 1 from public.common_library_narrative_facts where revision_id=v_id))
    or (v_family='grape' and exists(select 1 from public.common_library_grape_facts where revision_id=v_id))
    or (v_family='structure' and exists(select 1 from public.common_library_structure_facts where revision_id=v_id))) then
    raise exception using errcode='23514', message='A common fact needs exactly one matching typed detail';
  end if;
  if v_predecessor is not null and v_family='narrative' and not exists (
    select 1 from public.common_library_narrative_facts a join public.common_library_narrative_facts b on b.revision_id=v_predecessor
    where a.revision_id=v_id and (a.history_text is not null)=(b.history_text is not null)
      and (a.terroir_text is not null)=(b.terroir_text is not null)
      and (a.vinification_text is not null)=(b.vinification_text is not null)
      and (a.ageing_text is not null)=(b.ageing_text is not null)
      and (a.service_text is not null)=(b.service_text is not null)
      and (a.pairing_text is not null)=(b.pairing_text is not null)
      and (a.style_text is not null)=(b.style_text is not null)
  ) then raise exception using errcode='23514', message='A narrative revision must retain the same kind of fact'; end if;
  if v_predecessor is not null and v_family='grape' and not exists (
    select 1 from public.common_library_grape_facts a join public.common_library_grape_facts b on b.revision_id=v_predecessor
    where a.revision_id=v_id and private.normalize_wine_reference_text(a.grape_name)=private.normalize_wine_reference_text(b.grape_name)
  ) then raise exception using errcode='23514', message='A grape revision must retain the same grape identity'; end if;
  return null;
end;
$$;
create constraint trigger common_library_fact_root_shape after insert or update on public.common_library_fact_revisions
deferrable initially deferred for each row execute function private.validate_common_library_fact_shape();
create constraint trigger common_library_narrative_shape after delete on public.common_library_narrative_facts
deferrable initially deferred for each row execute function private.validate_common_library_fact_shape();
create constraint trigger common_library_grape_shape after delete on public.common_library_grape_facts
deferrable initially deferred for each row execute function private.validate_common_library_fact_shape();
create constraint trigger common_library_structure_shape after delete on public.common_library_structure_facts
deferrable initially deferred for each row execute function private.validate_common_library_fact_shape();

alter table public.common_library_fact_revisions enable row level security;
alter table public.common_library_narrative_facts enable row level security;
alter table public.common_library_grape_facts enable row level security;
alter table public.common_library_structure_facts enable row level security;
alter table public.common_library_fact_evidence enable row level security;
revoke all on public.common_library_fact_revisions,public.common_library_narrative_facts,
  public.common_library_grape_facts,public.common_library_structure_facts,public.common_library_fact_evidence,
  private.common_library_fact_version_members from public,anon,authenticated,powersync_role,service_role;
revoke all on function private.validate_common_library_fact_root(),private.guard_common_library_fact_detail(),
  private.validate_common_library_fact_shape(),private.guard_common_library_fact_version_member(),
  private.block_unintegrated_common_fact_publication()
  from public,anon,authenticated,powersync_role,service_role;

commit;
