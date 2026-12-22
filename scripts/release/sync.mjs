import { createHash } from "node:crypto"

// Keep the download contract independent of the database being checked. The
// AppSchema test guards it against changes to the client's offline tables.
const columns = {
  households: "id name created_at",
  household_members: "id household_id user_id role created_at",
  devices: "id household_id user_id name created_at last_seen_at revoked_at",
  wines: `id household_id producer cuvee vintage color appellation area country
    classification vineyard grape_composition sweetness_category alcohol_percent
    certifications format_ml wine_reference_id wine_reference_type merged_into_wine_id
    merged_at merged_by created_at`,
  cellars: "id household_id name is_active created_at",
  locations: "id household_id cellar_id code is_active display_order capacity storage_purpose created_at",
  holdings: "id household_id wine_id location_id quantity revision updated_at",
  inventory_operations: `id household_id device_id user_id operation_type wine_id
    wine_producer wine_cuvee wine_vintage wine_color wine_appellation wine_area
    wine_format_ml source_location_id destination_location_id quantity remove_reason
    status error_code error_message created_at_client received_at_server`,
  legacy_inventory_events: `id household_id wine_id archive_source_sha256 source_record_id
    source_holding_id event_type quantity remove_reason occurred_at recorded_at
    source_from_cellar_id source_from_location source_to_cellar_id source_to_location
    imported_at imported_by`,
}

// Only the movement candidate requires these additional receipt and stock fields.
// A local count draft and the outgoing selection/projection never replicate.
const movementColumns = {
  locations: "hard_capacity allowed_formats_ml",
  holdings: "held_quantity stock_change",
  inventory_operations: "movement stock_change",
  bottle_allocations: `id household_id wine_id source_location_id destination_location_id
    quantity revision kind stock_change updated_at`,
}

function normalize(yaml) {
  // Retain meaningful indentation, including the nesting of household filters.
  return yaml.split("\n").map(line => line.trimEnd())
    .filter(line => line && !line.startsWith("#")).join("\n")
}

export function streamDigest(yaml) {
  return createHash("sha256").update(normalize(yaml)).digest("hex")
}

// Accept only the reviewed household scope. This is intentionally specific to
// this small stream, so a change to the access model requires an explicit review.
function checkScope(yaml, tables) {
  const [header, ...queries] = normalize(yaml).split("\n      - |\n")
  if (header !== `config:
  edition: 3
streams:
  household_data:
    auto_subscribe: true
    with:
      user_households: |
        SELECT household_id
        FROM household_members
        WHERE user_id = auth.user_id()
    queries:`) return false

  const expected = new Set(tables.map(table => {
    const select = table === "household_members" ? columns[table].replaceAll(" ", ", ") : "*"
    const key = table === "households" ? "id" : "household_id"
    const device = table === "devices" ? "user_id = auth.user_id() AND " : ""
    return `SELECT ${select} FROM ${table} WHERE ${device}${key} IN user_households`
  }))
  return queries.every(query => query.split("\n").every(line => line.startsWith("        ")) &&
    expected.delete(query.trim().replace(/\s+/g, " "))) && !expected.size
}

export function syncRequirements(streamYaml, migrationFilenames) {
  const fields = { ...columns }
  if (migrationFilenames.some(file => file.endsWith("_bottle_movements.sql"))) {
    for (const [table, extra] of Object.entries(movementColumns)) {
      fields[table] = [fields[table], extra].filter(Boolean).join(" ")
    }
  }
  return {
    instanceId: "6a72324c53f73afec8a6e7fc",
    source: "db.sxdqcvnjtayfxinyospb.supabase.co",
    columns: Object.fromEntries(Object.entries(fields).map(([table, names]) => [table, names.split(/\s+/)])),
    yamlSha256: streamDigest(streamYaml),
    validScope: checkScope(streamYaml, Object.keys(fields)),
  }
}

export function publicationIssues(database, required) {
  const issues = []
  if (!required.validScope) issues.push("Candidate PowerSync queries do not match the required household scope and tables")
  for (const [table, names] of Object.entries(required.columns)) {
    const actual = database?.published?.[table]
    if (!Array.isArray(actual)) {
      issues.push(`Missing PowerSync publication table public.${table}`)
      continue
    }
    const missing = names.filter(name => !actual.includes(name))
    if (missing.length) issues.push(`Missing PowerSync columns on ${table}: ${missing.join(", ")}`)
  }
  const receipts = database?.published?.inventory_operations
  if (Array.isArray(receipts) && (receipts.includes("wine_selection") || receipts.includes("projection"))) {
    issues.push("PowerSync exposes outbound-only inventory fields")
  }
  return issues
}

export function syncIssues(database, streams, required) {
  const issues = publicationIssues(database, required)
  if (database?.replicationActive !== true) issues.push("PowerSync replication is inactive or unverified")
  if (streams?.instanceId !== required.instanceId || streams?.source !== required.source) {
    issues.push("PowerSync instance or source database does not match production")
  }
  if (streams?.status !== "active" || !Number.isSafeInteger(streams.version) || streams.version < 1) {
    issues.push("Active PowerSync stream revision is missing or invalid")
  }
  const { yaml, yamlSha256 } = streams ?? {}
  const digest = yaml === undefined ? yamlSha256 : typeof yaml === "string" && streamDigest(yaml)
  if (digest !== required.yamlSha256 || (yamlSha256 !== undefined && yamlSha256 !== digest)) {
    issues.push("Deployed PowerSync stream configuration does not match the candidate")
  }
  return issues
}
