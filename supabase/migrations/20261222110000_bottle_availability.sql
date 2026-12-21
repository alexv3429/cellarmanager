begin;

-- Never add allocations to this relation. A hold is physically present and
-- already included in the rack, while an off-rack bottle has left holdings.
create view private.available_bottles with (security_invoker = true) as
select h.id,h.household_id,h.wine_id,h.location_id,h.revision,h.updated_at,
  h.quantity-h.held_quantity as quantity
from public.holdings h
join public.locations l on l.household_id=h.household_id and l.id=h.location_id and l.is_active
join public.cellars c on c.household_id=l.household_id and c.id=l.cellar_id and c.is_active
where h.quantity>h.held_quantity;
revoke all on private.available_bottles from public,anon,authenticated,service_role,powersync_role;

-- Change the inputs of the installed Phase 2 scoring and placement routines.
-- Preserve every existing filter, evidence source and tie break. Both the
-- initial candidate set and the "elsewhere" subquery must see free stock.
do $patch$
declare
  fn regprocedure;
  body text;
  original text;
begin
  foreach fn in array array[
    'public.get_dinner_pairing_suggestions(uuid,text,jsonb,text[],text,uuid[],integer)'::regprocedure,
    'public.get_pairing_suggestions_v1(uuid,text,jsonb,text[],text,integer)'::regprocedure,
    'private.library_place_for_decision(uuid,jsonb)'::regprocedure,
    'private.hierarchical_storage_recommendation(uuid,text)'::regprocedure,
    'private.calculate_flat_maturity_projection(uuid)'::regprocedure
  ] loop
    original:=pg_get_functiondef(fn);
    body:=replace(original,'public.holdings','private.available_bottles');
    if original=body then raise exception 'Unexpected stock source in %',fn; end if;
    body:=replace(body,'No bottles are currently in stock.','No bottles are currently available for placement.');
    execute body;
  end loop;
end
$patch$;

-- Keep both sides of a correction in the audit trail, with their own dates.
-- Stock reconciles through signed deltas. A reversed opening is never an
-- effective consumption, including when reversed in a later period.
create or replace view public.inventory_reporting_events
with (security_invoker = true) as
select
    'operation:' || operation.id::text as event_key,
    'ACCEPTED_OPERATION'::text as event_source,
    operation.id::text as source_record_id,
    operation.household_id,
    operation.wine_id,
    operation.operation_type as event_type,
    operation.quantity,
    operation.source_location_id,
    operation.destination_location_id,
    operation.remove_reason,
    operation.user_id as actor_user_id,
    operation.created_at_client as occurred_at,
    'INSTANT'::text as occurred_at_precision,
    operation.received_at_server as recorded_at,
    true as was_applied_to_stock,
    null::uuid as source_legacy_cellar_id,
    null::text as source_legacy_location,
    null::uuid as destination_legacy_cellar_id,
    null::text as destination_legacy_location,
    operation.movement,
    reversal.id is not null as is_compensated,
    case operation.operation_type
      when 'ADD' then operation.quantity
      when 'REMOVE' then -operation.quantity
      when 'UNDO' then (operation.movement->>'delta')::integer
      when 'COUNT' then (operation.movement->>'delta')::integer
      else 0 end as stock_delta,
    case when operation.operation_type='REMOVE' and operation.remove_reason='DRANK'
      and reversal.id is null then operation.quantity else 0 end as consumed_quantity
from public.inventory_operations as operation
left join public.inventory_operations reversal on reversal.household_id=operation.household_id
  and reversal.operation_type='UNDO' and reversal.status='ACCEPTED'
  and reversal.movement->>'undo_of'=operation.id::text
where operation.status = 'ACCEPTED'
union all
select
    'legacy-v01:' || legacy.source_record_id::text,
    'LEGACY_V01'::text,
    legacy.source_record_id::text,
    legacy.household_id,
    legacy.wine_id,
    legacy.event_type,
    legacy.quantity,
    null::uuid,
    null::uuid,
    legacy.remove_reason,
    null::uuid,
    legacy.occurred_at,
    'INSTANT'::text,
    legacy.recorded_at,
    false,
    legacy.source_from_cellar_id,
    legacy.source_from_location,
    legacy.source_to_cellar_id,
    legacy.source_to_location,
    null::jsonb,
    false,
    case when legacy.event_type='OPENING_BALANCE' then legacy.quantity else -legacy.quantity end,
    case when legacy.event_type='REMOVE' and legacy.remove_reason='DRANK' then legacy.quantity else 0 end
from public.legacy_inventory_events as legacy;

comment on view public.inventory_reporting_events is
  'Accepted history with net stock deltas and effective consumption. Legacy opening balances are historical baselines.';

commit;
