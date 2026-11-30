begin;

-- Addition, correction and removal reasons are kept as append-only history.
-- They explain a proposed change, but do not themselves approve its sources.
create table private.drinking_window_revision_change_notes (
  id bigint generated always as identity primary key,
  change_id uuid not null references private.drinking_window_revision_changes(id),
  curator_id uuid not null references auth.users(id),
  rationale text not null check (length(pg_catalog.btrim(rationale)) between 10 and 1000),
  created_at timestamptz not null default now()
);
revoke all on private.drinking_window_revision_change_notes from public,anon,authenticated,powersync_role;

create function private.guard_drinking_window_revision_change_note()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op <> 'INSERT' then
    raise exception using errcode='23514', message='Revision change history is immutable';
  end if;
  if not exists (select 1 from private.drinking_window_revision_changes c
    join public.drinking_window_reference_versions v on v.id=c.version_id
    where c.id=new.change_id and v.status='draft') then
    raise exception using errcode='23514', message='Only a selective draft can receive a reason';
  end if;
  return new;
end;
$$;
revoke all on function private.guard_drinking_window_revision_change_note()
from public,anon,authenticated,powersync_role;
create trigger drinking_window_revision_change_notes_guard
before insert or update or delete on private.drinking_window_revision_change_notes
for each row execute function private.guard_drinking_window_revision_change_note();

create function private.record_drinking_window_revision_change_reason(p_change_id uuid,p_rationale text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_user uuid := auth.uid(); v_previous private.drinking_window_revision_change_notes%rowtype; v_id bigint;
begin
  perform private.require_enrichment_curator(v_user,'drinking-window');
  if p_rationale is null or length(pg_catalog.btrim(p_rationale)) not between 10 and 1000 then
    raise exception using errcode='22023', message='Explain the revision change';
  end if;
  perform 1 from private.drinking_window_revision_changes c
    join public.drinking_window_reference_versions v on v.id=c.version_id
    where c.id=p_change_id and v.status='draft' for update of v;
  if not found then raise exception using errcode='23514', message='A selective draft change is required'; end if;
  select * into v_previous from private.drinking_window_revision_change_notes
    where change_id=p_change_id order by id desc limit 1;
  if found and v_previous.curator_id=v_user and v_previous.rationale=pg_catalog.btrim(p_rationale) then
    return pg_catalog.jsonb_build_object('note_id',v_previous.id,'reused',true);
  end if;
  insert into private.drinking_window_revision_change_notes(change_id,curator_id,rationale)
  values(p_change_id,v_user,pg_catalog.btrim(p_rationale)) returning id into v_id;
  return pg_catalog.jsonb_build_object('note_id',v_id,'reused',false);
end;
$$;
revoke all on function private.record_drinking_window_revision_change_reason(uuid,text)
from public,anon,authenticated,powersync_role;

-- A future release cannot remove or change advice without an auditable
-- explanation. Additions need one too, to make the scope understandable.
do $migration$
declare
  v_definition text;
  v_old text := $old$    union all
    select 'snapshot'::text,i.issue_code,'row'::text,i.reference_row_id,null::uuid$old$;
  v_new text := $new$    union all
    select 'scope'::text,'missing_change_reason'::text,'change'::text,c.id,null::uuid
    from private.drinking_window_revision_changes c where c.version_id=p_version_id
      and not exists (select 1 from private.drinking_window_revision_change_notes n where n.change_id=c.id)
    union all
    select 'snapshot'::text,i.issue_code,'row'::text,i.reference_row_id,null::uuid$new$;
begin
  select pg_catalog.pg_get_functiondef('private.drinking_window_revision_readiness_issues(uuid)'::regprocedure) into v_definition;
  if (length(v_definition)-length(replace(v_definition,v_old,'')))<>length(v_old) then
    raise exception 'Selective readiness changed; refusing unsafe reason-check replacement';
  end if;
  execute replace(v_definition,v_old,v_new);
end;
$migration$;

do $migration$
declare
  v_definition text;
  v_old text := $old$    'reviews',coalesce((select pg_catalog.jsonb_agg$old$;
  v_new text := $new$    'change_notes',coalesce((select pg_catalog.jsonb_agg(pg_catalog.to_jsonb(n) order by n.id)
      from private.drinking_window_revision_change_notes n join private.drinking_window_revision_changes c on c.id=n.change_id
      where c.version_id=p_version_id),'[]'::jsonb),
    'reviews',coalesce((select pg_catalog.jsonb_agg$new$;
begin
  select pg_catalog.pg_get_functiondef('private.drinking_window_revision_fingerprint(uuid)'::regprocedure) into v_definition;
  if (length(v_definition)-length(replace(v_definition,v_old,'')))<>length(v_old) then
    raise exception 'Selective fingerprint changed; refusing unsafe reason-history replacement';
  end if;
  execute replace(v_definition,v_old,v_new);
end;
$migration$;

commit;
