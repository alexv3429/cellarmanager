import assert from "node:assert/strict"
import { execFileSync } from "node:child_process"
import { readFileSync } from "node:fs"
import { stripTypeScriptTypes } from "node:module"
import test from "node:test"
import { projectCellar, projectHoldings } from "../../apps/web/src/data/inventoryProjection.ts"

// Test the actual last released Phase 2 code against the same synthetic rows.
// Its schema deliberately has no allocation or held-quantity fields.
const oldRevision = "755b2727939ba1674c4f877b717c2277198ebb1e"
const oldSource = execFileSync("git", ["show", `${oldRevision}:apps/web/src/data/inventoryProjection.ts`], { encoding: "utf8" })
const oldCode = stripTypeScriptTypes(oldSource)
const old = await import(`data:text/javascript;base64,${Buffer.from(oldCode).toString("base64")}`)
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
