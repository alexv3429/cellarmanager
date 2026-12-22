import { column, Schema, Table } from '@powersync/web';
// OR: import { column, Schema, Table } from '@powersync/react-native';

const households = new Table(
  {
    // id column (text) is automatically included
    name: column.text,
    created_at: column.text
  },
  { indexes: {} }
);

const household_members = new Table(
  {
    // id column (text) is automatically included
    household_id: column.text,
    user_id: column.text,
    role: column.text,
    created_at: column.text
  },
  { indexes: {} }
);

const wines = new Table(
  {
    // id column (text) is automatically included
    household_id: column.text,
    producer: column.text,
    cuvee: column.text,
    vintage: column.integer,
    color: column.text,
    appellation: column.text,
    area: column.text,
    country: column.text,
    classification: column.text,
    vineyard: column.text,
    grape_composition: column.text,
    sweetness_category: column.text,
    alcohol_percent: column.real,
    certifications: column.text,
    format_ml: column.integer,
    wine_reference_id: column.text,
    wine_reference_type: column.text,
    merged_into_wine_id: column.text,
    merged_at: column.text,
    merged_by: column.text,
    created_at: column.text
  },
  { indexes: {} }
);

const cellars = new Table(
  {
    // id column (text) is automatically included
    household_id: column.text,
    name: column.text,
    is_active: column.integer,
    created_at: column.text
  },
  { indexes: {} }
);

const locations = new Table(
  {
    // id column (text) is automatically included
    household_id: column.text,
    cellar_id: column.text,
    code: column.text,
    is_active: column.integer,
    display_order: column.integer,
    capacity: column.integer,
    hard_capacity: column.integer,
    allowed_formats_ml: column.text,
    storage_purpose: column.text,
    created_at: column.text
  },
  { indexes: {} }
);

const holdings = new Table(
  {
    // id column (text) is automatically included
    household_id: column.text,
    wine_id: column.text,
    location_id: column.text,
    quantity: column.integer,
    held_quantity: column.integer,
    stock_change: column.text,
    revision: column.integer,
    updated_at: column.text
  },
  { indexes: { by_position: ['household_id', 'wine_id', 'location_id'] } }
);

const bottle_allocations = new Table({
  household_id: column.text,
  wine_id: column.text,
  source_location_id: column.text,
  destination_location_id: column.text,
  quantity: column.integer,
  revision: column.integer,
  kind: column.text,
  stock_change: column.text,
  updated_at: column.text,
}, { indexes: { by_wine: ['household_id', 'wine_id'] } });

const rack_count_drafts = new Table({
  household_id: column.text,
  user_id: column.text,
  membership_id: column.text,
  content: column.text,
}, { localOnly: true });

const inventory_operations = new Table(
  {
    // id column (text) is automatically included
    household_id: column.text,
    device_id: column.text,
    user_id: column.text,
    operation_type: column.text,
    wine_id: column.text,
    wine_producer: column.text,
    wine_cuvee: column.text,
    wine_vintage: column.integer,
    wine_color: column.text,
    wine_appellation: column.text,
    wine_area: column.text,
    wine_format_ml: column.integer,
    // Outbound context only. The server stores private intent separately;
    // a synchronized stock receipt has no raw library selection.
    wine_selection: column.text,
    movement: column.text,
    stock_change: column.text,
    // Outbound only. Local per-leg fences, never a server authorization.
    projection: column.text,
    source_location_id: column.text,
    destination_location_id: column.text,
    quantity: column.integer,
    remove_reason: column.text,
    status: column.text,
    error_code: column.text,
    error_message: column.text,
    created_at_client: column.text,
    received_at_server: column.text
  },
  { indexes: { by_status: ['household_id', 'status', 'wine_id'] } }
);

// Historical v0.1 evidence is synchronized separately from modern stock
// operations. It is never queued for upload or replayed into holdings.
const legacy_inventory_events = new Table(
  {
    household_id: column.text,
    wine_id: column.text,
    archive_source_sha256: column.text,
    source_record_id: column.text,
    source_holding_id: column.text,
    event_type: column.text,
    quantity: column.integer,
    remove_reason: column.text,
    occurred_at: column.text,
    recorded_at: column.text,
    source_from_cellar_id: column.text,
    source_from_location: column.text,
    source_to_cellar_id: column.text,
    source_to_location: column.text,
    imported_at: column.text,
    imported_by: column.text,
  },
  { indexes: {} },
);

const devices = new Table(
  {
    // id column (text) is automatically included
    household_id: column.text,
    user_id: column.text,
    name: column.text,
    created_at: column.text,
    last_seen_at: column.text,
    revoked_at: column.text
  },
  { indexes: {} }
);

// Confirmed server receipts for refused or reviewed uploads. Local-only: writing
// one must not enqueue another upload or alter the authoritative stock journal.
const inventory_upload_receipts = new Table({
  household_id: column.text,
  user_id: column.text,
  device_id: column.text,
  status: column.text,
  request: column.text,
  error_code: column.text,
  recorded_at: column.text,
}, { localOnly: true });

export const AppSchema = new Schema({
  households,
  household_members,
  wines,
  cellars,
  locations,
  holdings,
  bottle_allocations,
  rack_count_drafts,
  inventory_operations,
  legacy_inventory_events,
  inventory_upload_receipts,
  devices
});

export type Database = (typeof AppSchema)['types'];
