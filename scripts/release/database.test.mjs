import assert from "node:assert/strict"
import { readdirSync } from "node:fs"
import test from "node:test"
import { syntheticDatabase } from "./database-fixture.mjs"
import { catalogRow, databaseIssues, databaseRequirements, databaseSql } from "./database.mjs"

const files = readdirSync(new URL("../../supabase/migrations/", import.meta.url)).sort()
const phase0 = databaseRequirements(files.slice(0, 242))
const phase1 = databaseRequirements(files.slice(0, 244))
const phase2 = databaseRequirements(files.slice(0, 249))
// Forward compatibility fixture. No movement DDL runs here.
const phase3 = databaseRequirements([...files.slice(0, 249),
  "20261222100000_bottle_movements.sql",
  "20261222110000_bottle_availability.sql",
  "20261222120000_bottle_checkpoints.sql",
])
const advice = databaseRequirements(files.slice(0, 263))
const dishes = databaseRequirements(files.slice(0, 264))
const beforeLineage = databaseRequirements(files.slice(0, 265))
const beforeOffline = databaseRequirements(files.slice(0, 266))
const imports = databaseRequirements(files.slice(0, 267))
const placement = databaseRequirements(files)

test("Supabase shell and agent responses require exactly one catalog row", () => {
  const row = syntheticDatabase(phase2)
  for (const result of [[row], { rows: [row] }]) assert.deepEqual(catalogRow(result), row)
  for (const result of [null, row, [], [row, row], [{}], { rows: [] }, { rows: [row, row] }]) {
    assert.throws(() => catalogRow(result), /catalog/)
  }
})

test("a single metadata query reads no application rows or application RPCs", () => {
  const sql = databaseSql.replace(/--.*$/gm, "").trim()
  assert.match(sql, /^with\b/i)
  assert.equal(sql.indexOf(";"), sql.length - 1)
  // SQL privilege names are metadata string literals, not mutation statements.
  const statements = sql.replace(/'(?:''|[^'])*'/gu, "''")
  assert.doesNotMatch(statements, /\b(insert|update|delete|truncate|alter|drop|grant|revoke|call|do)\b|\b(public|private)\.[a-z_]/i)
})

test("compatible cuts pass, both historical mismatches fail", () => {
  for (const cut of [phase0, phase1, phase2, phase3, advice, dishes, imports, placement]) {
    assert.deepEqual(databaseIssues(syntheticDatabase(cut), cut), [])
  }
  assert.match(databaseIssues(syntheticDatabase(phase0), phase2).join(" "), /library_session/)
  assert.match(databaseIssues(syntheticDatabase(phase2), phase3).join(" "), /apply_bottle_movement/)
  assert.match(databaseIssues(syntheticDatabase(phase3), advice).join(" "), /get_wine_override_recovery/)
  assert.match(databaseIssues(syntheticDatabase(advice), dishes).join(" "), /get_pairing_dish_references/)
  assert.ok(databaseIssues(null, phase2).length)
})

test("matching ledger length cannot conceal a missing ID, replaced RPC or stale definition", () => {
  const actual = syntheticDatabase(phase2)
  actual.migrations[55] = actual.migrations[54]
  assert.match(databaseIssues(actual, phase2).join(" "), /position 56/)
  for (const phase of [phase2, phase3, advice, dishes, imports, placement]) {
    // Includes both legacy ADD overloads, stopped uploads and contextual ADD.
    const expected = syntheticDatabase(phase)
    for (const [index, signature] of expected.routines.entries()) {
      const wrong = expected.routines.with(index, signature.replace("(", "(boolean, "))
      assert.ok(databaseIssues({ ...expected, routines: wrong }, phase).some(issue => issue.includes(signature)))
    }
    const stale = { ...expected, definitionHash: phase0.definitionHash }
    assert.match(databaseIssues(stale, phase).join(" "), /definitions/)
  }
})

test("dish identity constraints and indexes must match the reviewed release", () => {
  const actual = syntheticDatabase(dishes)
  for (const dishDefinitionHash of [undefined, "wrong"]) {
    assert.match(databaseIssues({ ...actual, dishDefinitionHash }, dishes).join(" "), /constraints or indexes/)
  }
  assert.deepEqual(databaseIssues(syntheticDatabase(advice), advice), [])
})

test("private dish reference ACL checks reject inherited, table and column privileges", () => {
  for (const cut of [dishes, imports, placement]) {
    const actual = syntheticDatabase(cut)
    assert.deepEqual(databaseIssues(actual, cut), [])
    for (const role of actual.dishReferenceAcl.roles) {
      for (const privilege of ["SELECT", "INSERT", "UPDATE", "DELETE", "TRUNCATE", "REFERENCES", "TRIGGER"]) {
        const violation = [role, "dish_reference_identities", privilege]
        const wrong = { ...actual, dishReferenceAcl: { ...actual.dishReferenceAcl, violations: [violation] } }
        assert.match(databaseIssues(wrong, cut).join(" "), /Unexpected private dish reference table privileges/)
      }
    }
    for (const acl of [undefined, {}, { ...actual.dishReferenceAcl, roles: [] },
      { ...actual.dishReferenceAcl, tables: [] }, { ...actual.dishReferenceAcl, violations: null }]) {
      assert.match(databaseIssues({ ...actual, dishReferenceAcl: acl }, cut).join(" "), /Could not verify private dish/)
    }
  }
  assert.deepEqual(databaseIssues(syntheticDatabase(advice), advice), [])
})

test("Worker access is required independently of member RPCs and the definition hash", () => {
  for (const cut of [phase0, phase1, phase2, phase3, imports, placement]) {
    const actual = syntheticDatabase(cut)
    assert.ok(actual.workerRoutines.includes("claim_capture_cleanup(integer)"))
    assert.ok(actual.workerRoutines.includes("claim_enrichment_research_cases(text, integer, integer)"))
    // Schema USAGE denied, or no usable service_role functions in the catalog.
    assert.match(databaseIssues({ ...actual, workerRoutines: null }, cut).join(" "), /service_role/)
    for (const [index, signature] of actual.workerRoutines.entries()) {
      // The wrong overload and a matching grant to the user role cannot substitute.
      const workerRoutines = actual.workerRoutines.with(index, signature.replace("(", "(boolean, "))
      const issues = databaseIssues({ ...actual, routines: [...actual.routines, signature], workerRoutines }, cut)
      assert.equal(issues.length, 1)
      assert.ok(issues[0].includes(signature) && issues[0].includes("service_role"))
    }
  }
})

test("the reviewed reference importer is service-only and required by the new cut", () => {
  const actual = syntheticDatabase(imports)
  const signature = "import_reviewed_dish_reference(jsonb)"
  assert.ok(actual.workerRoutines.includes(signature))
  assert.ok(!actual.routines.includes(signature))
  assert.match(databaseIssues({ ...actual, workerRoutines: actual.workerRoutines.filter(x => x !== signature) }, imports).join(" "), /import_reviewed_dish_reference/)
  assert.match(databaseIssues(syntheticDatabase(dishes), imports).join(" "), /Migration mismatch/)
  assert.match(databaseIssues(syntheticDatabase(imports), placement).join(" "), /Migration mismatch/)
  assert.match(databaseIssues({ ...syntheticDatabase(placement), definitionHash: imports.definitionHash }, placement).join(" "), /definitions/)
})

test("item reference operations require service access and restricted private tables", () => {
  const actual = syntheticDatabase(imports)
  const signature = "list_reviewed_dish_source_items(uuid)"
  assert.ok(actual.workerRoutines.includes(signature))
  assert.ok(!actual.routines.includes(signature))
  assert.match(databaseIssues({ ...actual, workerRoutines: actual.workerRoutines.filter(x => x !== signature) }, imports).join(" "), /list_reviewed_dish_source_items/)
  for (const table of ["dish_reference_import_items", "dish_reference_import_item_ownership"]) {
    assert.ok(actual.dishReferenceAcl.tables.includes(table))
    const missing = { ...actual, dishReferenceAcl: { ...actual.dishReferenceAcl, tables: actual.dishReferenceAcl.tables.filter(x => x !== table) } }
    assert.match(databaseIssues(missing, imports).join(" "), /Could not verify private dish/)
    for (const role of actual.dishReferenceAcl.roles) {
      const wrong = { ...actual, dishReferenceAcl: { ...actual.dishReferenceAcl, violations: [[role, table, "SELECT"]] } }
      assert.match(databaseIssues(wrong, imports).join(" "), /Unexpected private dish reference table privileges/)
    }
  }
})

test("the confirmed lineage trigger is required even with an otherwise compatible catalog", () => {
  assert.deepEqual(databaseIssues(syntheticDatabase(imports), imports), [])
  const stale = { ...syntheticDatabase(imports), definitionHash: beforeLineage.definitionHash }
  assert.match(databaseIssues(stale, imports).join(" "), /Database definitions or privileges differ/)
  assert.match(databaseIssues(syntheticDatabase(beforeLineage), imports).join(" "), /Migration mismatch/)
})

test("offline source entitlements require the reviewed reader and importer definitions", () => {
  assert.deepEqual(databaseIssues(syntheticDatabase(imports), imports), [])
  const stale = { ...syntheticDatabase(imports), definitionHash: beforeOffline.definitionHash }
  assert.match(databaseIssues(stale, imports).join(" "), /Database definitions or privileges differ/)
  assert.match(databaseIssues(syntheticDatabase(beforeOffline), imports).join(" "), /Migration mismatch/)
})

test("required extensions must be installed with the reviewed schema and version", () => {
  for (const name of Object.keys(phase2.extensions)) {
    for (const value of [undefined, "extensions/0.0.0", "public/0.3.3"]) {
      const actual = syntheticDatabase(phase2)
      actual.extensions[name] = value
      assert.ok(databaseIssues(actual, phase2).some(issue => issue.includes(name)))
    }
  }
})

test("an interrupted migration keeps promotion blocked until the ledger and schema both recover", () => {
  const committed = syntheticDatabase(phase1)
  const partial = { ...committed, migrations: phase2.migrations.slice(0, 245) }
  assert.match(databaseIssues(partial, phase2).join(" "), /20261221120000/)
  assert.ok(databaseIssues({ ...partial, migrations: phase2.migrations }, phase2).length)
  assert.ok(databaseIssues({ ...syntheticDatabase(phase2), migrations: committed.migrations }, phase2).length)
  assert.deepEqual(databaseIssues(syntheticDatabase(phase2), phase2), [])
})

test("invalid, duplicate, incomplete or unreviewed candidate migrations stop preflight", () => {
  assert.throws(() => databaseRequirements([]))
  assert.throws(() => databaseRequirements(files.slice(0, 246)))
  assert.throws(() => databaseRequirements(files.slice(0, 249).with(1, files[0])))
  assert.throws(() => databaseRequirements([...files, "20990101120000_unreviewed.sql"]))
  assert.throws(() => databaseRequirements([...files, "bad.sql"]))
})
