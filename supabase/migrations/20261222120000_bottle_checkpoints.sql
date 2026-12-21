begin;

-- A position revision alone cannot identify a writer. Preserve the state of
-- this wine so even a later transfer can arrive before an earlier one.
-- Existing balances and historical receipts stay untouched.
alter table public.holdings add column stock_change jsonb;
alter table public.bottle_allocations add column stock_change jsonb;
alter table public.inventory_operations add column stock_change jsonb;

create index inventory_stock_version on public.inventory_operations
  (household_id,wine_id,((stock_change->>'version')::bigint) desc) where stock_change is not null;

-- All supported inventory RPCs write the balances before inserting their
-- accepted receipt, including ADD and legacy MOVE/REMOVE. Never copy a
-- request, label, device or private selection into a balance.
create function private.record_stock_change()
returns trigger language plpgsql set search_path='' as $$
declare
  m jsonb := new.movement;
  src uuid := case when (m is null and new.operation_type in ('MOVE','REMOVE'))
    or m ? 'source_revision_after' then new.source_location_id end;
  dst uuid := case when (m is null and new.operation_type in ('MOVE','ADD'))
    or m ? 'destination_revision_after' then new.destination_location_id end;
  positions jsonb;
  allocations jsonb;
  version_number bigint;
  changed_ids uuid[] := array[new.id,(m->>'allocation_id')::uuid,(m->>'restored_allocation_id')::uuid,
    (m->>'closed_allocation_id')::uuid];
begin
  -- Inventory writers already hold the same household transaction lock.
  -- Number changes within this wine. No clock or global counter is shared.
  select (stock_change->>'version')::bigint into version_number
    from public.inventory_operations
    where household_id=new.household_id and wine_id=new.wine_id and stock_change is not null
    order by (stock_change->>'version')::bigint desc limit 1;

  select jsonb_agg(jsonb_build_object('id',id,'location_id',location_id,
    'writer_id',case when location_id in (src,dst) then new.id::text else stock_change->>'id' end,
    'revision',revision,'quantity',quantity,'held_quantity',held_quantity) order by location_id)
  into positions from public.holdings
  where household_id=new.household_id and wine_id=new.wine_id;

  -- Include the active set plus terminal revisions from this operation.
  -- A closed allocation must never be revived by an older delivery.
  select jsonb_agg(jsonb_build_object('id',id,'kind',kind,'revision',revision,'quantity',quantity,
    'writer_id',case when id=any(changed_ids) then new.id::text else stock_change->>'id' end,
    'source_location_id',source_location_id,'destination_location_id',destination_location_id) order by id)
  into allocations from public.bottle_allocations
  where household_id=new.household_id and wine_id=new.wine_id and (quantity>0 or id=any(changed_ids));

  new.stock_change := jsonb_build_object('id',new.id,'version',coalesce(version_number,0)+1,
    'positions',coalesce(positions,'[]'::jsonb),'allocations',coalesce(allocations,'[]'::jsonb));
  if positions is not null then
    update public.holdings set stock_change=new.stock_change
    where household_id=new.household_id and wine_id=new.wine_id and location_id in (src,dst);
  end if;
  if allocations is not null then
    update public.bottle_allocations set stock_change=new.stock_change
    where household_id=new.household_id and wine_id=new.wine_id
      and id=any(changed_ids);
  end if;
  return new;
end
$$;
revoke all on function private.record_stock_change() from public,anon,authenticated,service_role,powersync_role;
create trigger inventory_record_stock_change before insert on public.inventory_operations
  for each row when (new.status='ACCEPTED') execute function private.record_stock_change();

-- A merge or identity correction may advance a balance without posting a
-- movement. An earlier writer must no longer appear to own that revision.
create function private.clear_stock_change()
returns trigger language plpgsql set search_path='' as $$
begin
  new.stock_change:=null;
  return new;
end
$$;
revoke all on function private.clear_stock_change() from public,anon,authenticated,service_role,powersync_role;
create trigger holdings_clear_stock_change before update of revision,quantity,held_quantity,wine_id,location_id on public.holdings
  for each row execute function private.clear_stock_change();

-- Recording the writer after the balance changed is metadata-only. The
-- original stock change still invalidates maturity exactly once.
drop trigger holdings_requeue_maturity on public.holdings;
create trigger holdings_requeue_maturity
  after insert or update of household_id,wine_id,location_id,quantity,held_quantity,revision,updated_at
  or delete on public.holdings for each row execute function private.requeue_maturity_after_holding_change();

commit;
