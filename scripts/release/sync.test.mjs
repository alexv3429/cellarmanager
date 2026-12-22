import assert from "node:assert/strict"
import { readFileSync, readdirSync } from "node:fs"
import test from "node:test"
import { AppSchema } from "../../apps/web/src/data/powersync/AppSchema.ts"
import { streamDigest, syncIssues, syncRequirements } from "./sync.mjs"

const files = readdirSync(new URL("../../supabase/migrations/", import.meta.url))
const yaml = readFileSync(new URL("../../powersync/sync-streams.yaml", import.meta.url), "utf8")
const required = syncRequirements(yaml, files)
const published = Object.fromEntries(AppSchema.toJSON().tables.filter(t => !t.local_only).map(t => {
  const localFields = t.name === "inventory_operations" ? ["wine_selection", "projection"] : []
  return [t.name, ["id", ...t.columns.map(c => c.name).filter(c => !localFields.includes(c))]]
}))
const database = { published, replicationActive: true }
const streams = {
  status: "active", instanceId: required.instanceId, source: required.source, version: 6, yaml,
}

test("all replicated client columns and only those columns have a release check", () => {
  const sorted = tables => Object.fromEntries(Object.entries(tables).map(([k, v]) => [k, [...v].sort()]))
  assert.deepEqual(sorted(required.columns), sorted(published))
  assert.deepEqual(syncIssues(database, streams, required), [])
})

test("active stream evidence must identify the target, revision and complete deployed YAML", () => {
  const yamlSha256 = streamDigest(yaml)
  const copy = "# Hosted copy\r\n" + yaml.trimEnd().replaceAll("\n", "   \r\n")
  assert.equal(streamDigest(copy), yamlSha256)
  assert.deepEqual(syncIssues(database, { ...streams, yaml: undefined, yamlSha256 }, required), [])
  assert.ok(syncIssues(database, null, required).length)
  for (const mismatch of [
    { status: "stopped" }, { instanceId: "other" }, { source: "db.other.invalid" },
    { yaml: null, yamlSha256 }, { version: 0 }, { version: "6" }, { yaml: undefined }, { yaml: "" },
    { yaml: yaml.replace("edition: 3", "edition: 2"), yamlSha256 }, { yamlSha256: "wrong" },
  ]) assert.ok(syncIssues(database, { ...streams, ...mismatch }, required).length)
})

test("a matching deployment still fails if the candidate omits data or changes household scope", () => {
  for (const change of [
    yaml.replace("edition: 3", "edition: 2"),
    yaml.replace("auto_subscribe: true", "auto_subscribe: false"),
    yaml.replace("WHERE user_id = auth.user_id()", "WHERE true"),
    yaml.replace("WHERE id IN user_households", "WHERE true"),
    yaml.replace("FROM holdings", "FROM wines"),
    yaml.replace("FROM holdings", "# invalid SQL inside a block\n        FROM holdings"),
    yaml.replace("role, created_at", "role"),
    yaml.replace("SELECT *\n        FROM inventory_operations", "SELECT id\n        FROM inventory_operations"),
  ]) {
    const changed = syncRequirements(change, files)
    assert.match(syncIssues(database, { ...streams, yaml: change }, changed).join(" "), /scope/)
  }
})

test("inactive replication, missing columns or exposed raw intents stop a release", () => {
  assert.match(syncIssues({ published }, streams, required).join(" "), /replication/)
  assert.match(syncIssues({ ...database, published: {} }, streams, required).join(" "), /holdings/)
  const leaked = { ...published, inventory_operations: [...published.inventory_operations, "wine_selection"] }
  assert.match(syncIssues({ ...database, published: leaked }, streams, required).join(" "), /outbound-only/)
  for (const [table, column] of [
    ["inventory_operations", "id"], ["inventory_operations", "status"],
    ["inventory_operations", "error_code"], ["inventory_operations", "wine_format_ml"],
    ["holdings", "revision"], ["wines", "merged_into_wine_id"], ["devices", "revoked_at"],
  ]) {
    const partial = { ...published, [table]: published[table].filter(name => name !== column) }
    const issues = syncIssues({ ...database, published: partial }, streams, required)
    assert.ok(issues.some(issue => issue.includes(table) && issue.includes(column)))
  }
})

test("movement releases require allocations and complete checkpoint columns even with active replication", () => {
  const fixture = yaml.includes("FROM bottle_allocations") ? yaml :
    yaml.replace("FROM holdings", "FROM bottle_allocations\n        WHERE household_id IN user_households\n\n      - |\n        SELECT *\n        FROM holdings")
  const next = syncRequirements(fixture, ["20261222100000_bottle_movements.sql"])
  const nextStreams = { ...streams, yaml: fixture }
  const upgraded = { published: next.columns, replicationActive: true }
  assert.deepEqual(syncIssues(upgraded, nextStreams, next), [])
  const stale = fixture.replace("FROM bottle_allocations", "FROM holdings")
  assert.match(syncIssues(upgraded, { ...streams, yaml: stale }, next).join(" "), /configuration/)
  const incomplete = structuredClone(upgraded)
  delete incomplete.published.bottle_allocations
  for (const table of ["inventory_operations", "holdings"]) {
    incomplete.published[table] = incomplete.published[table].filter(name => name !== "stock_change")
  }
  const issues = syncIssues(incomplete, nextStreams, next).join("\n")
  for (const missing of [/bottle_allocations/, /holdings.*stock_change/, /inventory_operations.*stock_change/]) {
    assert.match(issues, missing)
  }
})
