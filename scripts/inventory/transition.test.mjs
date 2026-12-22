import assert from "node:assert/strict"
import { execFileSync } from "node:child_process"
import { readFileSync } from "node:fs"
import { stripTypeScriptTypes } from "node:module"
import test from "node:test"
import { DatabaseSync } from "node:sqlite"
import { projectCellar, projectHoldings } from "../../apps/web/src/data/inventoryProjection.ts"

// Test the actual last released Phase 2 code against the same synthetic rows.
// Its schema deliberately has no allocation or held-quantity fields.
const oldRevision = "755b2727939ba1674c4f877b717c2277198ebb1e"
const oldSource = execFileSync("git", ["show", `${oldRevision}:apps/web/src/data/inventoryProjection.ts`], { encoding: "utf8" })
const oldCode = stripTypeScriptTypes(oldSource)
const old = await import(`data:text/javascript;base64,${Buffer.from(oldCode).toString("base64")}`)
const oldHistorySource = execFileSync("git", ["show", `${oldRevision}:apps/web/src/data/inventoryHistory.ts`], { encoding: "utf8" })
const oldHistory = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(oldHistorySource)).toString("base64")}`)
const projectionSource = readFileSync(new URL("../../apps/web/src/data/inventoryProjection.ts", import.meta.url), "utf8")
const projectionUrl = `data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(projectionSource)).toString("base64")}`
const historySource = readFileSync(new URL("../../apps/web/src/data/inventoryHistory.ts", import.meta.url), "utf8")
const historyCode = stripTypeScriptTypes(historySource).replace('from "./inventoryProjection"', `from "${projectionUrl}"`)
const history = await import(`data:text/javascript;base64,${Buffer.from(historyCode).toString("base64")}`)
const holding = { id: "h", household_id: "home", wine_id: "wine", location_id: "rack", producer: "Synthetic",
  cuvee: "Example", vintage: 2020, color: "red", appellation: null, area: null, format_ml: 750,
  location_code: "A", quantity: 1, revision: 1 }
const base = { holdings: [holding], locations: [{ id: "rack", household_id: "home", code: "A" }], operations: [] }

test("an older installed client cannot represent a reservation", () => {
  const input = { ...base, holdings: [{ ...holding, held_quantity: 1 }] }
  assert.equal(old.projectHoldings(input)[0].quantity, 1)
  assert.equal(projectHoldings(input)[0].quantity, 0)
})

test("off-rack and in-transit ownership require the new allocation stream", () => {
  for (const [kind, field] of [["TAKE_OUT", "away_quantity"], ["DEPART", "transit_quantity"]]) {
    const allocation = { id: "allocation", household_id: "home", wine_id: "wine", source_location_id: "rack",
      destination_location_id: null, kind, quantity: 1, revision: 1, updated_at: "2026-01-01T00:00:00Z" }
    const input = { ...base, holdings: [{ ...holding, quantity: 0 }], allocations: [allocation] }
    assert.equal(old.projectHoldings(input).length, 0)
    const row = projectCellar(input).holdings[0]
    assert.equal(row[field], 1)
    assert.equal(row.owned_quantity, 1)
  }
})

test("a pending old operation keeps its ID during projection by the new client", () => {
  const operation = { id: "original-operation", household_id: "home", operation_type: "REMOVE", wine_id: "wine",
    source_location_id: "rack", destination_location_id: null, quantity: 1, status: "PENDING" }
  const input = { ...base, operations: [operation] }
  assert.equal(old.projectHoldings(input)[0].quantity, 0)
  const next = projectCellar(input)
  assert.equal(next.holdings[0].quantity, 0)
  assert.equal(next.pendingOperations[0].id, operation.id)
})

test("the Phase 2 schema cannot receive Phase 3 allocation fields", () => {
  const schema = execFileSync("git", ["show", `${oldRevision}:apps/web/src/data/powersync/AppSchema.ts`], { encoding: "utf8" })
  assert.doesNotMatch(schema, /held_quantity|bottle_allocations|stock_change/)
  assert.match(readFileSync(new URL("../../apps/web/src/data/powersync/AppSchema.ts", import.meta.url), "utf8"), /bottle_allocations/)
})

test("only a confirmed compensation removes effective consumption in Phase 3", () => {
  const timestamp = "2026-03-05T05:30:00Z"
  const drink = { id: "00000000-0000-4000-8000-000000000101", household_id: "home", user_id: "owner",
    operation_type: "REMOVE", wine_id: "wine", source_location_id: "rack", destination_location_id: null,
    quantity: 1, remove_reason: "DRANK", status: "ACCEPTED", created_at_client: timestamp, received_at_server: timestamp }
  const undo = { ...drink, id: "00000000-0000-4000-8000-000000000102", operation_type: "UNDO",
    remove_reason: null, movement: JSON.stringify({ undo_of: drink.id }) }
  const consumed = (module, rows) => module.acceptedInventoryHistoryEvents(rows, "home").filter(module.isConfirmedConsumption).length
  assert.equal(consumed(oldHistory, [drink, undo]), 1, "Phase 2 still reports the drinking exit")
  assert.equal(consumed(history, [drink, undo]), 0, "Phase 3 excludes the accepted compensated exit")
  for (const control of [
    { ...undo, status: "PENDING", received_at_server: null },
    { ...undo, status: "REJECTED" },
    { ...undo, status: "ACCEPTED", received_at_server: null },
    { ...undo, household_id: "other" },
    { ...undo, movement: JSON.stringify({ undo_of: "00000000-0000-4000-8000-000000000103" }) },
  ]) assert.equal(consumed(history, [drink, control]), 1, "Unconfirmed or unrelated compensation cannot hide consumption")
})


test("the actual consumption screens disagree only for a confirmed undo", () => {
  const extract = source => {
    const match = source.match(/const CONSUMPTION_QUERY = `([\s\S]*?)`/)
    assert.ok(match, "ConsumptionHistoryView query must be present")
    return match[1]
  }
  const oldView = execFileSync("git", ["show", `${oldRevision}:apps/web/src/components/ConsumptionHistoryView.tsx`], { encoding: "utf8" })
  const newView = readFileSync(new URL("../../apps/web/src/components/ConsumptionHistoryView.tsx", import.meta.url), "utf8")
  const db = new DatabaseSync(":memory:")
  db.exec(`create table wines (id text, merged_into_wine_id text, producer text, cuvee text, vintage int);
    create table locations (id text, cellar_id text, code text); create table cellars (id text, name text);
    create table inventory_operations (id text, household_id text, wine_id text, wine_producer text, wine_cuvee text,
      wine_vintage int, source_location_id text, operation_type text, quantity int, remove_reason text,
      status text, created_at_client text, received_at_server text, movement text);
    insert into inventory_operations(id,household_id,wine_id,operation_type,quantity,remove_reason,status,created_at_client,received_at_server)
      values ('drink','home','wine','REMOVE',1,'DRANK','ACCEPTED','2026-03-05T05:30:00Z','2026-03-05T05:30:00Z');`)
  const oldQuery = db.prepare(extract(oldView)), currentQuery = db.prepare(extract(newView))
  const insert = db.prepare("insert into inventory_operations(id,household_id,operation_type,status,received_at_server,movement) values(?,?,?,?,?,?)")
  const scenarios = [
    ["ACCEPTED", "2026-03-05T05:31:00Z", "home", "drink", 0],
    ["PENDING", null, "home", "drink", 1],
    ["REJECTED", "2026-03-05T05:31:00Z", "home", "drink", 1],
    ["ACCEPTED", null, "home", "drink", 1],
    ["ACCEPTED", "2026-03-05T05:31:00Z", "other", "drink", 1],
    ["ACCEPTED", "2026-03-05T05:31:00Z", "home", "another", 1],
  ]
  for (const [status, received, household, target, expected] of scenarios) {
    db.prepare("delete from inventory_operations where id = 'undo'").run()
    insert.run("undo", household, "UNDO", status, received, JSON.stringify({ undo_of: target }))
    assert.equal(oldQuery.all("home").length, 1, "Phase 2 continues counting the exit")
    assert.equal(currentQuery.all("home").length, expected, `Phase 3: ${status}/${received}/${household}/${target}`)
  }
  db.close()
})
