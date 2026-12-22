begin;

-- Keep the physical count authoritative, including reservations in place.
-- A check on the balance itself also protects uploads from older binaries.
alter table public.holdings
  add column held_quantity integer not null default 0,
  add column stock_change jsonb,
  add constraint holdings_held_bounds check (held_quantity between 0 and quantity);

-- Existing capacity is a planning estimate (including for CSV import).
-- These independent, optional physical limits are empty on upgrade.
alter table public.locations
  add column hard_capacity integer check (hard_capacity > 0),
  add column allowed_formats_ml integer[] check (cardinality(allowed_formats_ml) > 0
    and array_ndims(allowed_formats_ml)=1 and array_position(allowed_formats_ml,null) is null
    and 0 < all(allowed_formats_ml));

alter table public.inventory_operations
  add column movement jsonb,
  drop constraint inventory_operations_operation_type_check,
  drop constraint inventory_operations_shape_check,
  drop constraint inventory_operations_wine_identity_shape_check,
  add constraint inventory_operations_shape_check check (
    (operation_type='ADD' and movement is null and source_location_id is null
       and destination_location_id is not null and remove_reason is null)
    or (source_location_id is not null and (
      (operation_type='REMOVE' and destination_location_id is null and remove_reason is not null)
      or (operation_type='MOVE' and destination_location_id is not null
        and destination_location_id<>source_location_id and remove_reason is null)
      or (movement is not null and remove_reason is null and (
        (operation_type in ('HOLD','TAKE_OUT','PICK_UP','RELEASE','COUNT') and destination_location_id is null)
        or (operation_type in ('DEPART','RETURN','ARRIVE') and destination_location_id is not null
          and (operation_type<>'DEPART' or destination_location_id<>source_location_id))
        or operation_type='UNDO'
      ))
    ))
  ),
  add constraint inventory_operations_wine_identity_shape_check check (
    (wine_producer is null and wine_cuvee is null and wine_vintage is null
      and wine_color is null and wine_appellation is null and wine_area is null and wine_format_ml is null)
    or (operation_type='ADD' and wine_producer is not null and wine_cuvee is not null
      and wine_color is not null and wine_format_ml is not null)
  );
create unique index inventory_single_compensation on public.inventory_operations((movement->>'undo_of'))
  where status='ACCEPTED' and operation_type='UNDO';

-- A partial pickup creates a separate off-rack allocation. The opening
-- operation is the durable ID. A settled allocation keeps its last revision.
create table public.bottle_allocations (
  id uuid primary key references public.inventory_operations(id) deferrable initially deferred,
  household_id uuid not null,
  wine_id uuid not null,
  source_location_id uuid not null,
  destination_location_id uuid,
  kind text not null check (kind in ('HOLD','TAKE_OUT','DEPART')),
  quantity integer not null check (quantity>=0),
  revision bigint not null default 1 check (revision>=1),
  updated_at timestamptz not null default clock_timestamp(),
  foreign key (wine_id,household_id) references public.wines(id,household_id),
  foreign key (source_location_id,household_id) references public.locations(id,household_id),
  foreign key (destination_location_id,household_id) references public.locations(id,household_id),
  check ((kind='DEPART')=(destination_location_id is not null))
);
create index active_bottle_allocations on public.bottle_allocations(household_id,wine_id,source_location_id)
  where quantity>0;
alter table public.bottle_allocations enable row level security;
revoke all on public.bottle_allocations from public,anon,authenticated,powersync_role;
grant select on public.bottle_allocations to authenticated,powersync_role;
create policy bottle_allocations_members on public.bottle_allocations for select to authenticated
  using (private.is_household_member(household_id));
-- Schema-only acceptance databases may omit the replication publication.
do $$
begin
  if exists(select from pg_publication where pubname='powersync') then
    alter publication powersync add table public.bottle_allocations;
  end if;
end
$$;

-- An ADD can resolve a provisional ID. Retain the exact movement request
-- separately from the canonical wine ID and computed audit fields.
create table private.bottle_intents (
  operation_id uuid primary key,
  request jsonb not null,
  -- A failed provisional label has no authoritative wine FK. Its refusal
  -- still reserves the same operation key across retries and stop requests.
  refusal_code text,
  refusal_message text
);
alter table private.bottle_intents enable row level security;
revoke all on private.bottle_intents from public,anon,authenticated,powersync_role,service_role;

create function public.set_bottle_limits(p_location_id uuid, p_hard_capacity int, p_allowed_formats_ml int[])
returns void language plpgsql security definer set search_path='' as $$
declare h uuid;
begin
  select household_id into strict h from public.locations where id=p_location_id;
  perform pg_advisory_xact_lock(hashtextextended(h::text,0));
  perform private.require_household_owner(h);
  perform 1 from public.locations where id=p_location_id for update;
  if (select coalesce(sum(quantity),0) from public.holdings where location_id=p_location_id)>p_hard_capacity
    or exists(select from public.holdings b join public.wines w on w.id=b.wine_id
      where b.location_id=p_location_id and b.quantity>0 and not w.format_ml=any(p_allowed_formats_ml))
  then raise exception using errcode='22023',message='The proposed limits conflict with existing bottles'; end if;
  update public.locations set hard_capacity=p_hard_capacity,allowed_formats_ml=p_allowed_formats_ml
    where id=p_location_id;
end
$$;

-- Run after the upsert so an ON CONFLICT increment is checked exactly once.
-- All RPCs serialize on the household. Lock the slot too for setup changes.
create function private.check_bottle_storage()
returns trigger language plpgsql security definer set search_path='' as $$
declare slot public.locations;
begin
  if new.quantity=0 or (tg_op='UPDATE' and new.quantity<=old.quantity
       and new.wine_id=old.wine_id and new.location_id=old.location_id) then return null; end if;
  select * into strict slot from public.locations where id=new.location_id for update;
  if slot.hard_capacity is not null and
     (select sum(quantity) from public.holdings where location_id=slot.id)>slot.hard_capacity then
    raise exception using errcode='P3001',message='LOCATION_FULL',detail='Choose another position. This one has too few free slots.';
  end if;
  if slot.allowed_formats_ml is not null and not exists(select from public.wines
      where id=new.wine_id and format_ml=any(slot.allowed_formats_ml)) then
    raise exception using errcode='P3001',message='FORMAT_NOT_ALLOWED',detail='Choose a position that fits this bottle format.';
  end if;
  return null;
end
$$;
create trigger holdings_physical_limits after insert or update of quantity,location_id,wine_id on public.holdings
  for each row execute function private.check_bottle_storage();

-- An off-rack wine has no positive rack balance to protect its identity.
create function private.protect_allocated_wine()
returns trigger language plpgsql security definer set search_path='' as $$
begin
  if new.merged_into_wine_id is distinct from old.merged_into_wine_id or
     (new.format_ml,new.vintage,new.color) is distinct from (old.format_ml,old.vintage,old.color) then
    if exists(select from public.bottle_allocations where wine_id=old.id and quantity>0) then
      raise exception using errcode='22023',message='Finish the active preparations and trips before changing this wine.';
    end if;
    if new.format_ml is distinct from old.format_ml and exists(
        select from public.holdings b join public.locations l on l.id=b.location_id
        where b.wine_id=old.id and b.quantity>0 and not new.format_ml=any(l.allowed_formats_ml)) then
      raise exception using errcode='22023',message='The new bottle format does not fit its current position.';
    end if;
    -- Invalidate pending selections and count previews when a private line
    -- changes variant. Quantities, positions and stock history stay intact.
    if (new.format_ml,new.vintage,new.color) is distinct from (old.format_ml,old.vintage,old.color) then
      update public.holdings set revision=revision+1,updated_at=clock_timestamp()
        where household_id=old.household_id and wine_id=old.id;
    end if;
  end if;
  return new;
end
$$;
create trigger wines_active_bottle_identity after update of merged_into_wine_id,format_ml,vintage,color on public.wines
  for each row execute function private.protect_allocated_wine();

-- Keep the historical path for older uploads. The balance constraint
-- prevents every legacy spender from spending a held unit. Record normal
-- rejections for physical limits and holds, rolling back both legs first.
create or replace function public.apply_inventory_operation(
  p_operation_id uuid,p_household_id uuid,p_device_id uuid,p_operation_type text,p_wine_id uuid,
  p_source_location_id uuid,p_destination_location_id uuid default null,p_quantity integer default 1,
  p_created_at_client timestamptz default now(),p_remove_reason text default null
) returns table(operation_id uuid,operation_status text,operation_error_code text,operation_error_message text)
language plpgsql security definer set search_path='' as $$
declare violation text; code text; explanation text;
begin
  perform pg_advisory_xact_lock(hashtextextended(p_household_id::text,0));
  perform pg_advisory_xact_lock(hashtextextended(p_operation_id::text,0));
  if private.inventory_upload_was_stopped(p_operation_id,p_household_id,p_device_id) then
    return query select p_operation_id,'REJECTED'::text,'USER_CANCELLED'::text,
      'The originating user stopped this request before acceptance'::text;
    return;
  end if;
  if exists(select from private.bottle_intents i where i.operation_id=p_operation_id) then
    raise exception using errcode='22023',message='operation_id was reused with a different payload';
  end if;
  begin
    return query select * from private.apply_inventory_operation_before_stop(p_operation_id,p_household_id,p_device_id,
      p_operation_type,p_wine_id,p_source_location_id,p_destination_location_id,p_quantity,p_created_at_client,p_remove_reason);
    return;
  exception
    when check_violation then
      get stacked diagnostics violation=constraint_name;
      if violation<>'holdings_held_bounds' then raise; end if;
      code:='INSUFFICIENT_STOCK';
      explanation:='Bottles are set aside. Refresh the position or release the hold.';
    when sqlstate 'P3001' then
      get stacked diagnostics code=message_text,explanation=pg_exception_detail;
  end;
  insert into public.inventory_operations(id,household_id,device_id,user_id,operation_type,wine_id,source_location_id,
    destination_location_id,quantity,remove_reason,status,error_code,error_message,created_at_client)
  values(p_operation_id,p_household_id,p_device_id,auth.uid(),upper(btrim(p_operation_type)),p_wine_id,
    p_source_location_id,p_destination_location_id,p_quantity,nullif(upper(btrim(p_remove_reason)),''),
    'REJECTED',code,explanation,coalesce(p_created_at_client,now()));
  return query select p_operation_id,'REJECTED'::text,code,explanation;
end
$$;

-- Atomic rack delta, never a wholesale replacement. Callers hold the
-- household lock, including for a new (wine, location) pair.
create function private.change_bottle_balance(h uuid,w uuid,loc uuid,physical int,reserved int)
returns bigint language plpgsql set search_path='' as $$
declare after_revision bigint;
begin
  update public.holdings set quantity=quantity+physical,held_quantity=held_quantity+reserved,
    revision=revision+1,updated_at=clock_timestamp()
  where household_id=h and wine_id=w and location_id=loc returning revision into after_revision;
  if not found then
    insert into public.holdings(household_id,wine_id,location_id,quantity,held_quantity,revision)
      values(h,w,loc,physical,reserved,1) returning revision into after_revision;
  end if;
  return after_revision;
end
$$;

-- An operation describes one physical gesture. Compute its rack, reservation
-- and allocation legs here once, then apply all legs in the same transaction.
-- P3001 denotes a business rejection. The calling RPC rolls back all legs
-- before journalling the rejected intent and returning the error to the queue.
create function private.apply_bottle_transition(op public.inventory_operations)
returns jsonb language plpgsql set search_path='' as $$
declare
  m jsonb:=op.movement;
  k text:=op.operation_type;
  h uuid:=op.household_id;
  w uuid:=op.wine_id;
  src uuid:=op.source_location_id;
  dst uuid:=op.destination_location_id;
  q int:=op.quantity;
  a_id uuid:=(m->>'allocation_id')::uuid;
  undo_id uuid:=(m->>'undo_of')::uuid;
  original public.inventory_operations;
  a public.bottle_allocations;
  origin public.holdings;
  target public.holdings;
  source_active boolean;
  destination_active boolean;
  destination_formats int[];
  bottle_size int;
  variant jsonb;
  count_identity jsonb;
  old_count int;
  reserved int;
  observed int:=(m->>'observed')::int;
  change_source int:=0;
  change_held int:=0;
  change_destination int:=0;
  change_allocation int:=0;
  new_kind text;
  close_created boolean:=false;
  net int:=0;
  source_after bigint;
  destination_after bigint;
  allocation_after bigint;
  created_after bigint;
begin
  select format_ml,jsonb_build_array(vintage,color,format_ml),
    jsonb_build_array(producer,cuvee,vintage,color,format_ml,appellation,area)
    into bottle_size,variant,count_identity
    from public.wines where id=w and household_id=h
    and merged_into_wine_id is null for update;
  if not found then
    raise exception using errcode='P3001',message='WINE_CHANGED',detail='Check the original wine. It has changed.';
  end if;

  -- The provisional ID may have resolved to an existing wine. Compare the
  -- ADD's canonical snapshot under the wine lock, including nullable fields.
  -- A replay already returned its original receipt before reaching this point.
  if m ? 'add_id' and not exists (
    select from public.inventory_operations e
    where e.id=(m->>'add_id')::uuid and e.operation_type='ADD' and e.status='ACCEPTED'
      and e.household_id=h and e.wine_id=w and e.user_id=op.user_id and e.device_id=op.device_id
      and jsonb_build_array(e.wine_producer,e.wine_cuvee,e.wine_vintage,e.wine_color,
        e.wine_format_ml,e.wine_appellation,e.wine_area)=count_identity
  ) then
    raise exception using errcode='P3001',message='WINE_CHANGED',detail='Check the wine added on this device before trying again.';
  end if;

  -- The locked wine is the only versioned object available at a never-used
  -- position. Both adjustments and paired count transfers require evidence
  -- captured at observation time. Refuse unstamped drafts as a normal receipt.
  if ((k='COUNT' and not m ? 'label') or (k='MOVE' and m ? 'destination_revision'))
    and m->'reviewed_identity' is distinct from count_identity then
    raise exception using errcode='P3001',message='WINE_CHANGED',detail='Recheck the wine before counting this position.';
  end if;

  -- Inventory never follows a renamed position code or different wine ID.
  perform 1 from public.locations l join public.cellars c on c.id=l.cellar_id
    where l.household_id=h and l.id in (src,dst) order by l.id for update of l,c;
  select l.is_active and c.is_active into source_active from public.locations l
    join public.cellars c on c.id=l.cellar_id where l.household_id=h and l.id=src;
  select l.is_active and c.is_active,l.allowed_formats_ml into destination_active,destination_formats
    from public.locations l join public.cellars c on c.id=l.cellar_id where l.household_id=h and l.id=dst;
  select * into origin from public.holdings where household_id=h and wine_id=w and location_id=src for update;
  select * into target from public.holdings where household_id=h and wine_id=w and location_id=dst for update;
  old_count:=coalesce(origin.quantity,0);
  reserved:=coalesce(origin.held_quantity,0);

  if k='UNDO' then
    select * into original from public.inventory_operations e where e.id=undo_id and e.household_id=h
      and e.status='ACCEPTED' and e.movement is not null and e.operation_type<>'UNDO'
      and e.source_location_id=src and e.destination_location_id is not distinct from dst
      and e.wine_id=w and e.quantity=q;
    if not found or exists(select from public.inventory_operations e where e.operation_type='UNDO'
      and e.status='ACCEPTED' and e.movement->>'undo_of'=undo_id::text) then
      raise exception using errcode='P3001',message='UNDO_UNAVAILABLE',detail='This event cannot be reversed again.';
    end if;
    -- An exit resolved off the rack can have no changed rack revision.
    -- Do not silently restore it to a subsequently edited variant.
    if original.movement->'variant' is distinct from variant then
      raise exception using errcode='P3001',message='WINE_CHANGED',detail='The wine changed after this action.';
    end if;
    a_id:=(original.movement->>'allocation_id')::uuid;
    close_created:=original.operation_type in ('HOLD','TAKE_OUT','DEPART','PICK_UP');
    change_source:=-(original.movement->>'source_change')::int;
    change_held:=-(original.movement->>'held_change')::int;
    change_destination:=-(original.movement->>'destination_change')::int;
    change_allocation:=case when a_id is not null then q else 0 end;
    net:=-(original.movement->>'delta')::int;
    if ((original.movement ? 'source_revision_after') and
         origin.revision is distinct from (original.movement->>'source_revision_after')::bigint)
      or ((original.movement ? 'destination_revision_after') and
         target.revision is distinct from (original.movement->>'destination_revision_after')::bigint) then
      raise exception using errcode='P3001',message='STALE_REVISION',detail='A position changed after this action. Recheck the bottles.';
    end if;
  end if;

  if a_id is not null then
    select * into a from public.bottle_allocations b where b.id=a_id and b.household_id=h
      and b.wine_id=w and b.source_location_id=src for update;
    if not found or (k<>'UNDO' and a.quantity<q) or
        a.revision is distinct from (case when k='UNDO' then (original.movement->>'allocation_revision_after')::bigint
          else (m->>'allocation_revision')::bigint end) then
      raise exception using errcode='P3001',message='ALLOCATION_CHANGED',detail='This preparation or trip has changed. Check the outstanding quantity.';
    end if;
    if k<>'UNDO' then
      if (k in ('PICK_UP','RELEASE') and a.kind<>'HOLD')
        or (k='RETURN' and a.kind<>'TAKE_OUT') or (k='ARRIVE' and a.kind<>'DEPART')
        or (k='REMOVE' and a.kind='DEPART' and op.remove_reason not in ('LOST','BROKEN')) then
        raise exception using errcode='P3001',message='ALLOCATION_CHANGED',detail='Choose an action for this bottle’s current state.';
      end if;
      change_allocation:=-q;
      if a.kind='HOLD' then
        change_held:=-q;
        if k<>'RELEASE' then change_source:=-q; end if;
      end if;
      if k='PICK_UP' then new_kind:='TAKE_OUT'; end if;
      if k in ('ARRIVE','RETURN') then change_destination:=q; end if;
      if k='REMOVE' then net:=-q; end if;
    end if;
  elsif k<>'UNDO' then
    if (m->>'source_revision')::bigint is distinct from coalesce(origin.revision,0)
      and (k='COUNT' or m->>'source_revision' is not null or not m ? 'add_id' or not exists(
        select from public.inventory_operations e where e.household_id=h and e.wine_id=w
          -- An intervening replacement can leave the quantity unchanged.
          -- Only a dependency that wrote this balance can supply its revision.
          and e.id::text=origin.stock_change->>'id'
          and e.id::text in (select jsonb_array_elements_text(m->'dependencies'))
          and (e.destination_location_id=src or e.source_location_id=src)
      )) then
      raise exception using errcode='P3001',message='STALE_REVISION',detail='The position changed. Recheck the bottles here.';
    end if;
    if k='COUNT' then
      if old_count is distinct from (m->>'expected')::int then
        raise exception using errcode='P3001',message='STALE_REVISION',detail='The physical quantity changed. Recheck this line.';
      end if;
      if observed<reserved then
        raise exception using errcode='P3001',message='HOLD_CONFLICT',detail='Resolve bottles set aside in this rack before correcting its count.';
      end if;
      change_source:=observed-old_count;
      net:=change_source;
    else
      if q>old_count-reserved then
        raise exception using errcode='P3001',message='INSUFFICIENT_STOCK',detail='Too few bottles are available in this position.';
      end if;
      if k='HOLD' then change_held:=q; else change_source:=-q; end if;
      if k in ('HOLD','TAKE_OUT','DEPART') then new_kind:=k; end if;
      if k='REMOVE' then net:=-q; end if;
      if k='MOVE' then change_destination:=q; end if;
    end if;
  end if;

  if k<>'UNDO' and m->>'destination_revision' is not null
      and (m->>'destination_revision')::bigint<>coalesce(target.revision,0) then
    raise exception using errcode='P3001',message='STALE_REVISION',detail='The destination changed. Recheck the other position.';
  end if;
  -- An archived origin of an off-rack allocation is only a memory. It
  -- cannot prevent receipt elsewhere, a gift or an exit on the journey.
  if ((change_source<>0 or change_held<>0) and source_active is not true)
      or ((change_destination<>0 or k='DEPART') and destination_active is not true) then
    raise exception using errcode='P3001',message='INACTIVE_LOCATION',detail='Choose an active position in an active cellar.';
  end if;
  if k='DEPART' and not bottle_size=any(destination_formats) then
    raise exception using errcode='P3001',message='FORMAT_NOT_ALLOWED',detail='Choose a position that fits this bottle format.';
  end if;

  if close_created then
    update public.bottle_allocations set quantity=0,revision=revision+1,updated_at=clock_timestamp()
      where id=undo_id and household_id=h and quantity=q and revision=1 returning revision into created_after;
    if not found then
      raise exception using errcode='P3001',message='ALLOCATION_CHANGED',detail='A later action already used this preparation or trip.';
    end if;
  end if;
  if change_allocation<>0 then
    update public.bottle_allocations set quantity=quantity+change_allocation,revision=revision+1,updated_at=clock_timestamp()
      where id=a_id returning revision into allocation_after;
  end if;
  if new_kind is not null then
    insert into public.bottle_allocations(id,household_id,wine_id,source_location_id,destination_location_id,kind,quantity)
      values(op.id,h,w,src,dst,new_kind,q) returning revision into created_after;
  end if;
  if change_source<>0 or change_held<>0 then
    source_after:=private.change_bottle_balance(h,w,src,change_source,change_held);
  end if;
  if change_destination<>0 then
    destination_after:=private.change_bottle_balance(h,w,dst,change_destination,0);
  end if;
  return m||jsonb_strip_nulls(jsonb_build_object(
    'variant',variant,'source_change',change_source,'held_change',change_held,'destination_change',change_destination,
    'restored_allocation_id',case when k='UNDO' then a_id end,
    'closed_allocation_id',case when close_created then undo_id end,
    'closed_allocation_revision_after',case when close_created then created_after end,
    'source_revision_after',source_after,'destination_revision_after',destination_after,
    'allocation_revision_after',coalesce(allocation_after,created_after),'delta',net));
end
$$;

-- Display labels belong to recovery on the originating device. Neither an
-- edited display name nor the omission of a null column changes the intent.
create function private.bottle_request(r jsonb)
returns jsonb language sql immutable set search_path='' as $$
  select jsonb_strip_nulls(r-array['wine_label','household_label','device_label','source_label','destination_label'])
$$;

create function public.apply_bottle_movement(p_request jsonb)
returns table(operation_id uuid,operation_status text,operation_error_code text,operation_error_message text)
language plpgsql security definer set search_path='' as $$
declare
  request jsonb:=private.bottle_request(p_request);
  m jsonb:=request->'movement';
  k text:=request->>'operation_type';
  id_key uuid:=(request->>'id')::uuid;
  h uuid:=(request->>'household_id')::uuid;
  device uuid:=(request->>'device_id')::uuid;
  actor uuid:=auth.uid();
  op public.inventory_operations;
  previous public.inventory_operations;
  stored jsonb;
  needs_parent boolean;
  failed_dependency boolean;
  creation uuid:=(m->>'add_id')::uuid;
  add_wine uuid;
  is_new boolean;
  missing_wine boolean;
begin
  if actor is null or (request->>'user_id')::uuid is distinct from actor then
    raise exception using errcode='42501',message='Use the originating inventory account';
  end if;
  if id_key is null or h is null or device is null or octet_length(p_request::text)>8192
    or jsonb_typeof(m) is distinct from 'object' then
    raise exception using errcode='22023',message='A complete bounded movement request is required';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(h::text,0));
  perform pg_advisory_xact_lock(hashtextextended(id_key::text,0));
  if private.inventory_upload_was_stopped(id_key,h,device) then
    select private.bottle_request(s.request) into stored from private.stopped_inventory_uploads s
      where s.operation_id=id_key;
    if stored is distinct from request then
      raise exception using errcode='22023',message='A stopped request cannot be rewritten';
    end if;
    return query select id_key,'REJECTED'::text,'USER_CANCELLED'::text,
      'The originating user stopped this request before acceptance'::text;
    return;
  end if;
  perform private.require_household_owner(h);

  select i.request,i.refusal_code,i.refusal_message into stored,op.error_code,op.error_message
    from private.bottle_intents i where i.operation_id=id_key;
  if found and op.error_code is not null then
    if stored is distinct from request then
      raise exception using errcode='22023',message='operation_id was reused with a different payload';
    end if;
    return query select id_key,'REJECTED'::text,op.error_code,op.error_message;
    return;
  end if;
  select * into previous from public.inventory_operations where id=id_key;
  if found then
    if stored is distinct from request then
      raise exception using errcode='22023',message='operation_id was reused with a different payload';
    end if;
    return query select previous.id,previous.status,previous.error_code,previous.error_message;
    return;
  end if;
  if not exists(select from public.devices d where d.household_id=h and d.id=device and d.user_id=actor
    and d.revoked_at is null) then
    raise exception using errcode='42501',message='Device registration is no longer active';
  end if;

  op.id:=id_key;
  op.household_id:=h;
  op.device_id:=device;
  op.user_id:=actor;
  op.operation_type:=k;
  op.wine_id:=(request->>'wine_id')::uuid;
  op.source_location_id:=(request->>'source_location_id')::uuid;
  op.destination_location_id:=(request->>'destination_location_id')::uuid;
  op.quantity:=(request->>'quantity')::int;
  op.created_at_client:=(request->>'created_at_client')::timestamptz;
  op.remove_reason:=request->>'remove_reason';
  op.movement:=m;
  needs_parent:=k in ('PICK_UP','RELEASE','RETURN','ARRIVE') or (k='REMOVE' and m ? 'allocation_id');
  if k is null or k not in ('MOVE','REMOVE','HOLD','TAKE_OUT','DEPART','ARRIVE','RELEASE','RETURN','PICK_UP','COUNT','UNDO')
    or op.wine_id is null or op.source_location_id is null or coalesce(op.quantity,0)<=0 or op.created_at_client is null
    or (k='REMOVE')<>(op.remove_reason is not null)
    or op.remove_reason not in ('DRANK','GIFTED','BROKEN','LOST','OTHER')
    or (k<>'UNDO' and (k in ('MOVE','DEPART','ARRIVE','RETURN'))<>(op.destination_location_id is not null))
    or (k in ('MOVE','DEPART') and op.source_location_id=op.destination_location_id)
    or needs_parent<>(m ? 'allocation_id') or needs_parent<>(m ? 'allocation_revision')
    or (k='UNDO')<>(m ? 'undo_of')
    or m-array['source_revision','destination_revision','allocation_id','allocation_revision','expected',
       'observed','reason','label','undo_of','dependencies','add_id','reviewed_identity']<>'{}'::jsonb
    or (m ? 'reviewed_identity' and not ((k='COUNT' and not m ? 'label') or (k='MOVE' and m ? 'destination_revision')))
    or (m ? 'dependencies' and jsonb_typeof(m->'dependencies')<>'array')
    or (k<>'COUNT' and m ?| array['expected','observed','label'])
    or length(m->>'reason')>256 or length(m->>'label')>256 then
    raise exception using errcode='22023',message='Invalid movement, quantity, allocation or destination';
  end if;
  if k='COUNT' and (not m ?& array['expected','observed','source_revision']
    or (m->>'expected')::int<0 or (m->>'observed')::int<0
    or abs((m->>'expected')::bigint-(m->>'observed')::bigint)<>op.quantity
    or nullif(btrim(m->>'reason'),'') is null) then
    raise exception using errcode='22023',message='Supply the original count, revision, observation, difference and reason';
  end if;
  if k='UNDO' then op.movement:=m||jsonb_build_object('undo_of',(m->>'undo_of')::uuid); end if;
  if not exists(select from public.locations where id=op.source_location_id and household_id=h)
    or (op.destination_location_id is not null and
      not exists(select from public.locations where id=op.destination_location_id and household_id=h)) then
    raise exception using errcode='22023',message='Unknown household position';
  end if;

  -- Resolve only the originating provisional label, never a look-alike.
  select exists(
    select from jsonb_array_elements_text(m->'dependencies') dep
    where not exists(select from public.inventory_operations e where e.id=dep::uuid and e.household_id=h
      and e.status='ACCEPTED' and not exists(select from public.inventory_operations u
        where u.operation_type='UNDO' and u.status='ACCEPTED' and u.movement->>'undo_of'=e.id::text))
  ) into failed_dependency;
  if creation is not null then
    select e.wine_id into add_wine from public.inventory_operations e
      left join private.inventory_add_intents i on e.id=i.operation_id
      where e.id=creation and e.household_id=h and e.operation_type='ADD' and e.status='ACCEPTED'
        and e.user_id=actor and e.device_id=device and
        (e.wine_id=op.wine_id or i.request->>0=op.wine_id::text);
    if not found then failed_dependency:=true; else op.wine_id:=add_wine; end if;
  end if;
  is_new:=m ? 'label';
  missing_wine:=not exists(select from public.wines where id=op.wine_id and household_id=h);
  if missing_wine then
    if not is_new and not failed_dependency then raise exception using errcode='22023',message='Unknown household wine'; end if;
  elsif is_new then
    raise exception using errcode='22023',message='Use a separate identity for an unidentified bottle';
  end if;

  op.status:='ACCEPTED';
  begin
    if failed_dependency then
      raise exception using errcode='P3001',message='DEPENDENCY_FAILED',detail='Check the previous action before using this bottle.';
    end if;
    if is_new then
      perform private.resolve_bottle_for_add(h,op.wine_id,'To identify',m->>'label',null,'other',null,null,750,true);
      insert into private.library_deferred_wines(wine_id,actor) values(op.wine_id,actor);
    end if;
    op.movement:=private.apply_bottle_transition(op);
  exception when sqlstate 'P3001' then
    get stacked diagnostics op.error_code=message_text,op.error_message=pg_exception_detail;
    -- The wine creation was rolled back. Do not invent a catalogue entry
    -- for a rejected count merely to satisfy the journal's wine FK.
    op.status:='REJECTED';
    if missing_wine then
      insert into private.bottle_intents(operation_id,request,refusal_code,refusal_message)
        values(id_key,request,op.error_code,op.error_message);
      return query select op.id,op.status,op.error_code,op.error_message;
      return;
    end if;
  end;
  insert into public.inventory_operations(id,household_id,user_id,device_id,operation_type,wine_id,
    source_location_id,destination_location_id,quantity,remove_reason,status,error_code,error_message,
    created_at_client,received_at_server,movement)
  values(op.id,h,actor,device,k,op.wine_id,op.source_location_id,op.destination_location_id,op.quantity,
    op.remove_reason,op.status,op.error_code,op.error_message,op.created_at_client,clock_timestamp(),op.movement);
  insert into private.bottle_intents(operation_id,request) values(id_key,request);
  return query select op.id,op.status,op.error_code,op.error_message;
end
$$;

-- Stopping a queue entry is independent of undoing a confirmed gesture.
-- Retain the former stop implementation intact for all pre-upgrade requests.
alter function public.stop_inventory_upload(uuid,jsonb) set schema private;
revoke all on function private.stop_inventory_upload(uuid,jsonb) from public,anon,authenticated,service_role;

create function public.stop_inventory_upload(p_operation_id uuid,p_request jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  h uuid:=(p_request->>'household_id')::uuid;
  device uuid:=(p_request->>'device_id')::uuid;
  actor uuid:=auth.uid();
  request jsonb:=private.bottle_request(p_request);
  prior jsonb;
  result_status text;
  result_code text;
begin
  if actor is null then raise exception using errcode='28000',message='Authentication is required'; end if;
  perform pg_advisory_xact_lock(hashtextextended(h::text,0));
  perform pg_advisory_xact_lock(hashtextextended(p_operation_id::text,0));
  if request->'movement' is null and not exists(
      select from private.bottle_intents i where i.operation_id=p_operation_id) then
    return private.stop_inventory_upload(p_operation_id,p_request-'movement');
  end if;
  if p_operation_id is null or (request->>'id')::uuid is distinct from p_operation_id
    or h is null or device is null or (request->>'user_id')::uuid is distinct from actor
    or jsonb_typeof(request->'movement') is distinct from 'object' or octet_length(p_request::text)>8192
    or (request->>'wine_id')::uuid is null or (request->>'source_location_id')::uuid is null
    or coalesce((request->>'quantity')::int,0)<=0 or (request->>'created_at_client')::timestamptz is null
    or coalesce(request->>'operation_type','') not in
      ('HOLD','TAKE_OUT','PICK_UP','RELEASE','RETURN','DEPART','ARRIVE','MOVE','REMOVE','COUNT','UNDO') then
    raise exception using errcode='22023',message='The original movement request is required';
  end if;
  if not exists(select from public.devices d where d.id=device and d.household_id=h and d.user_id=actor) then
    raise exception using errcode='42501',message='Only the originating account can stop this upload';
  end if;
  select i.request,coalesce(e.status,'REJECTED'),coalesce(e.error_code,i.refusal_code)
    into prior,result_status,result_code
    from private.bottle_intents i left join public.inventory_operations e
      on e.id=i.operation_id where i.operation_id=p_operation_id;
  if found then
    if prior is distinct from request then
      raise exception using errcode='22023',message='operation_id was reused with a different payload';
    end if;
  else
    if exists(select from public.inventory_operations where id=p_operation_id) then
      raise exception using errcode='22023',message='operation_id was reused with a different payload';
    end if;
    result_status:='STOPPED';
    result_code:='USER_CANCELLED';
    select private.bottle_request(s.request) into prior from private.stopped_inventory_uploads s
      where s.operation_id=p_operation_id;
    if found then
      if prior is distinct from request then
        raise exception using errcode='22023',message='A stopped request cannot be rewritten';
      end if;
    else
      if (select count(*) from private.stopped_inventory_uploads where user_id=actor
          and stopped_at>now()-interval '1 day')>=1000 then
        raise exception using errcode='54000',message='Daily upload-stop limit reached';
      end if;
      insert into private.stopped_inventory_uploads(operation_id,household_id,user_id,device_id,request)
        values(p_operation_id,h,actor,device,p_request);
    end if;
  end if;
  return jsonb_build_object('operation_id',p_operation_id,'household_id',h,'user_id',actor,'device_id',device,
    'status',result_status,'error_code',result_code);
end
$$;

revoke all on function private.check_bottle_storage(),private.protect_allocated_wine(),
  private.change_bottle_balance(uuid,uuid,uuid,int,int),private.apply_bottle_transition(public.inventory_operations),
  private.bottle_request(jsonb) from public,anon,authenticated,powersync_role,service_role;
revoke all on function public.apply_bottle_movement(jsonb),public.stop_inventory_upload(uuid,jsonb),
  public.set_bottle_limits(uuid,int,int[]) from public,anon,authenticated,powersync_role,service_role;
grant execute on function public.apply_bottle_movement(jsonb),public.stop_inventory_upload(uuid,jsonb),
  public.set_bottle_limits(uuid,int,int[]) to authenticated;

commit;
