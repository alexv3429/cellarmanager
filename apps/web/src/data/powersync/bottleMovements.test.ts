import { mkdtempSync, rmSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"
import { DatabaseSync, type SQLInputValue } from "node:sqlite"
import { UpdateType, type AbstractPowerSyncDatabase } from "@powersync/web"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { AppSchema } from "./AppSchema"
import { PowerSyncConnector } from "./PowerSyncConnector"
import { movementReceiptQuery, queueAdd, queueMovement, queueRemove } from "./inventoryOperations"
import { locationsQuery, readLocation, readStock, stockSnapshotQuery, type RawLocation, type SnapshotRow } from "../inventorySnapshot"
import { ownedQuantity, physicalQuantity } from "../inventoryProjection"
import { matchesReviewedInventoryRequest } from "../inventoryRecovery"

// Use the production SQL, queue, projection, receipt handling and connector.
// Only the PowerSync transaction adapter and remote RPC are simulated.
const local = vi.hoisted(() => ({ getOptional: vi.fn(), execute: vi.fn(), writeTransaction: vi.fn() }))
const rpc = vi.hoisted(() => vi.fn())
vi.mock("./database", () => ({ powerSyncDatabase: local }))
vi.mock("../env", () => ({ environment: { powerSyncUrl: "https://example.invalid" } }))
vi.mock("../supabase", () => ({ supabase: { rpc } }))

let db: DatabaseSync
let directory: string
const actor = { userId: "writer", deviceId: "tablet", householdId: "home" }
const line = { ...actor, wineId: "gold", sourceLocationId: "east", quantity: 1 }
const consume = { ...line, operationType: "REMOVE", removeReason: "DRANK" } as const
const trip = { ...line, operationType: "DEPART", quantity: 2, destinationLocationId: "west", sourceRevision: 10 } as const

function read(wine: string | null = null, owner = true) {
  const snapshot = db.prepare(stockSnapshotQuery).all("home", wine, +owner) as unknown as SnapshotRow[]
  const locations = (db.prepare(locationsQuery).all("home") as unknown as RawLocation[]).map(readLocation)
  return readStock(snapshot, locations, [])
}
function totals() {
  const { holdings, allocations } = read()
  return [
    holdings.reduce((sum, h) => sum + ownedQuantity(h), 0),
    holdings.reduce((sum, h) => sum + physicalQuantity(h), 0),
    holdings.reduce((sum, h) => sum + h.quantity, 0),
    allocations.reduce((sum, a) => sum + a.quantity, 0),
  ]
}
function restart() {
  db.close()
  db = new DatabaseSync(join(directory, "stock.sqlite"))
}

function crud(id: string) {
  const row = db.prepare("select * from inventory_operations where id = ?").get(id)!
  const { id: key, ...opData } = row
  return { id: key, table: "inventory_operations", op: UpdateType.PUT, opData }
}

function uploader(ids: string[]) {
  const complete = vi.fn()
  const crudBatch = ids.map(crud)
  const connector = new PowerSyncConnector()
  return {
    complete,
    upload: () => connector.uploadData({
      ...local, getNextCrudTransaction: async () => ({ crud: crudBatch, complete }),
    } as unknown as AbstractPowerSyncDatabase),
  }
}

beforeEach(() => {
  directory = mkdtempSync(join(tmpdir(), "cellar-movements-"))
  db = new DatabaseSync(join(directory, "stock.sqlite"))
  for (const table of AppSchema.tables) {
    const columns = table.columns.map((column) => column.name + " " + column.type)
    db.exec("create table " + table.name + " (id text primary key, " + columns.join(", ") + ")")
  }
  db.exec(`
    insert into household_members(id,household_id,user_id,role) values
      ('member','home','writer','owner'),('reader','home','guest','member');
    insert into devices(id,household_id,user_id) values ('tablet','home','writer'),('mobile','home','guest');
    insert into wines(id,household_id,producer,cuvee,vintage,color,format_ml) values
      ('gold','home','Mount Ash','Heather',2021,'white',750),
      ('lime','home','Sunbeam','Cape',null,'rose',375),
      ('other','adjacent','Test','Private',2025,'red',1500);
    insert into cellars(id,household_id,name) values ('c1','home','Transport'),('c2','home','Elsewhere');
    insert into locations(id,household_id,cellar_id,code) values
      ('east','home','c1','G1'),('west','home','c2','G1'),('south','home','c2','Y2');
    insert into holdings(id,household_id,wine_id,location_id,quantity,revision,held_quantity)
      values ('a','home','gold','east',8,10,0),('b','home','gold','west',1,21,0);
  `)
  local.getOptional.mockImplementation(async (sql: string, args: SQLInputValue[]) => db.prepare(sql).get(...args))
  local.execute.mockImplementation(async (sql: string, args: SQLInputValue[]) => db.prepare(sql).run(...args))
  let writer = Promise.resolve()
  local.writeTransaction.mockImplementation((fn) => {
    const next = writer.then(async () => {
      db.exec("begin immediate")
      try { const result = await fn(local); db.exec("commit"); return result }
      catch (error) { db.exec("rollback"); throw error }
    })
    writer = next.catch(() => undefined)
    return next
  })
})

afterEach(() => {
  db.close()
  rmSync(directory, { recursive: true })
  vi.resetAllMocks()
})

describe("sealed bottles in a local snapshot", () => {
  it.each(["TAKE_OUT", "MOVE", "DEPART"] as const)("suppresses %s and dependent legs when another device wins", async (action) => {
    db.exec("delete from holdings where id='b'; update holdings set quantity=1 where id='a'")
    const id = await queueMovement({ ...line, operationType: action, sourceRevision: 10,
      destinationLocationId: action === "TAKE_OUT" ? null : "west" })
    if (action === "DEPART") {
      await queueMovement({ ...line, operationType: "ARRIVE", destinationLocationId: "west",
        allocationId: id, allocationRevision: 1 })
    }
    db.exec(`
      update holdings set quantity=0,revision=11 where id='a';
      insert into bottle_allocations(id,household_id,wine_id,source_location_id,kind,quantity,revision)
        values ('remote','home','gold','east','TAKE_OUT',1,1)`)
    expect(totals()).toEqual([1, 0, 0, 1])
    expect(read().allocations.map((a) => a.id)).toEqual(["remote"])
    expect(read().pendingOperations).toMatchObject([{ id, blocked: true }])
    db.exec(`insert into inventory_operations(id,household_id,wine_id,source_location_id,operation_type,quantity,status,movement)
      values ('remote','home','gold','east','TAKE_OUT',1,'ACCEPTED',
        '{"source_revision_after":11,"allocation_revision_after":1}')`)
    expect(totals()).toEqual([1, 0, 0, 1])
    expect(db.prepare(movementReceiptQuery).all("home", "writer")).toContainEqual(
      expect.objectContaining({ id, status: "PENDING" }))
  })

  it("does not display a local arrival at the wrong destination after a competing receipt", async () => {
    db.exec(`delete from holdings where id='b'; update holdings set quantity=0 where id='a';
      insert into bottle_allocations(id,household_id,wine_id,source_location_id,destination_location_id,kind,quantity,revision)
        values ('trip','home','gold','east','west','DEPART',1,1)`)
    const id = await queueMovement({ ...line, operationType: "ARRIVE", destinationLocationId: "west",
      allocationId: "trip", allocationRevision: 1 })
    db.exec(`update bottle_allocations set quantity=0,revision=2 where id='trip';
      insert into holdings(id,household_id,wine_id,location_id,quantity,revision) values ('c','home','gold','south',1,1);
      insert into inventory_operations
        (id,household_id,wine_id,source_location_id,destination_location_id,operation_type,quantity,status,movement)
        values ('remote','home','gold','east','south','ARRIVE',1,'ACCEPTED',
          '{"allocation_id":"trip","allocation_revision":1,"allocation_revision_after":2,"destination_revision_after":1}')`)
    expect(totals()).toEqual([1, 1, 1, 0])
    expect(read().holdings.find((r) => r.quantity === 1)?.location_id).toBe("south")
    expect(read().pendingOperations).toMatchObject([{ id, blocked: true }])
  })

  it("does not suppress the pending off-rack leg because of an older allocation", async () => {
    db.exec(`insert into bottle_allocations(id,household_id,wine_id,source_location_id,kind,quantity,revision)
      values ('previous','home','gold','east','TAKE_OUT',1,1)`)
    await queueMovement({ ...line, operationType: "TAKE_OUT", sourceRevision: 10 })
    expect(totals()).toEqual([10, 8, 8, 2])
    db.exec("update holdings set quantity=7,revision=11 where id='a'")
    expect(totals()).toEqual([10, 8, 8, 2])
  })

  it("uses the allocation revision chain when online receipts are delivered newest first", () => {
    db.exec(`insert into inventory_operations
      (id,household_id,wine_id,source_location_id,destination_location_id,operation_type,quantity,status,movement)
      values
      ('last','home','gold','east','east','RETURN',1,'ACCEPTED',
        '{"allocation_id":"away","allocation_revision":2,"allocation_revision_after":3,"destination_revision_after":13}'),
      ('first','home','gold','east','east','RETURN',1,'ACCEPTED',
        '{"allocation_id":"away","allocation_revision":1,"allocation_revision_after":2,"destination_revision_after":12}'),
      ('away','home','gold','east',null,'TAKE_OUT',2,'ACCEPTED',
        '{"source_revision_after":11,"allocation_revision_after":1}')`)
    expect(totals()).toEqual([9, 9, 9, 0])
    db.exec(`delete from inventory_operations where id <> 'away';
      insert into inventory_operations
      (id,household_id,wine_id,source_location_id,operation_type,quantity,status,movement)
      values ('rev','home','gold','east','UNDO',2,'ACCEPTED',
        '{"undo_of":"away","closed_allocation_id":"away","closed_allocation_revision_after":2,
          "source_change":2,"source_revision_after":12,"allocation_revision_after":2}')`)
    const rows = db.prepare(stockSnapshotQuery).all("home", null, 1) as unknown as SnapshotRow[]
    const stock = readStock(rows.reverse(), [], [])
    expect(stock.allocations).toHaveLength(0)
    expect(stock.holdings.reduce((n, r) => n + ownedQuantity(r), 0)).toBe(9)
  })

  it("counts a new label once when the holding appears before the ADD checkpoint", async () => {
    const wineId = "new"
    const entry = await queueAdd({ ...actor, wineId, destinationLocationId: "south", quantity: 1,
      wineProducer: "Hill Farm", wineCuvee: "New harvest", wineVintage: null, wineColor: "white", wineFormatMl: 375 })
    await queueMovement({ ...line, wineId, operationType: "TAKE_OUT", sourceLocationId: "south", sourceRevision: 1 })
    expect(totals()).toEqual([10, 9, 9, 1])
    db.exec(`insert into wines(id,household_id,producer,cuvee,vintage,color,format_ml) values
      ('new','home','Hill Farm','New harvest',null,'white',375);
      insert into holdings(id,household_id,wine_id,location_id,quantity,revision)
      values ('position','home','new','south',1,1)`)
    expect(totals()).toEqual([10, 9, 9, 1])
    db.prepare("update inventory_operations set status='ACCEPTED',projection=null where id=?").run(entry)
    expect(totals()).toEqual([10, 9, 9, 1])
  })

  it("rechecks every wine at a hard limit and supports PostgreSQL and JSON format lists", async () => {
    db.exec(`insert into holdings (id,household_id,wine_id,location_id,quantity,revision)
      values ('c','home','lime','east',1,1);
      update locations set hard_capacity=2,allowed_formats_ml='{375,750}' where id='west'`)
    const first = { ...trip, operationType: "MOVE", quantity: 1 } as const
    const other = { ...first, wineId: "lime", sourceRevision: 1 }
    const results = await Promise.allSettled([queueMovement(first), queueMovement(other)])
    expect(results.map((r) => r.status)).toEqual(["fulfilled", "rejected"])
    db.exec("update locations set hard_capacity=null,capacity=1,allowed_formats_ml='[750]' where id='west'")
    await expect(queueMovement(other)).rejects.toThrow("stock")
    db.exec("update locations set allowed_formats_ml='[375,750]' where id='west'")
    await queueMovement(other)
    expect(read().holdings.filter((r) => r.location_id === "west").reduce((n, r) => n + r.quantity, 0)).toBe(3)
  })

  it("stops a dependent movement even after the refused local operation disappears", async () => {
    const move = await queueMovement({ ...trip, operationType: "MOVE" })
    await queueMovement({ ...consume, sourceLocationId: "west" })
    expect(totals()).toEqual([8, 8, 8, 0])
    db.prepare(`insert into inventory_upload_receipts (id,household_id,user_id,status)
      values (?,'home','writer','STOPPED')`).run(move)
    db.prepare("delete from inventory_operations where id=?").run(move)
    restart()
    expect(totals()).toEqual([9, 9, 9, 0])
    expect(read().pendingOperations).toEqual([])
  })

  it("keeps ownership stable as pickup and its compensation settle in separate updates", () => {
    db.exec(`
      update holdings set quantity=7,revision=12 where id='a';
      insert into bottle_allocations(id,household_id,wine_id,source_location_id,kind,quantity,revision)
        values ('reserved','home','gold','east','HOLD',0,2);
      insert into inventory_operations(id,household_id,wine_id,source_location_id,operation_type,quantity,status,movement)
        values ('child','home','gold','east','PICK_UP',1,'ACCEPTED',
        '{"allocation_id":"reserved","allocation_revision":1,"allocation_revision_after":2,"source_revision_after":12}')
    `)
    expect(totals()).toEqual([9, 8, 8, 1])
    db.exec(`insert into bottle_allocations(id,household_id,wine_id,source_location_id,kind,quantity,revision)
      values ('child','home','gold','east','TAKE_OUT',1,1)`)
    expect(totals()).toEqual([9, 8, 8, 1])
    expect(read().pendingOperations).toEqual([])
    db.exec(`insert into inventory_operations(id,household_id,wine_id,source_location_id,operation_type,quantity,status,movement)
      values ('reverse','home','gold','east','UNDO',1,'ACCEPTED',
        '{"undo_of":"child","restored_allocation_id":"reserved","closed_allocation_id":"child",
          "closed_allocation_revision_after":2,"allocation_revision_after":3,"source_revision_after":13,
          "held_change":1,"source_change":1}')`)
    expect(totals()).toEqual([9, 9, 8, 1])
    db.exec(`update holdings set quantity=8,held_quantity=1,revision=13 where id='a';
      update bottle_allocations set quantity=1,revision=3 where id='reserved'`)
    expect(totals()).toEqual([9, 9, 8, 1])
    db.exec("update bottle_allocations set quantity=0,revision=2 where id='child'")
    expect(totals()).toEqual([9, 9, 8, 1])
    expect(read().pendingOperations).toEqual([])
  })

  it("settles an opening from a hold even when the closed allocation arrives before the rack", () => {
    db.exec(`
      update holdings set held_quantity=1 where id='a';
      insert into bottle_allocations(id,household_id,wine_id,source_location_id,kind,quantity,revision)
        values ('reserved','home','gold','east','HOLD',0,2);
      insert into inventory_operations(id,household_id,wine_id,source_location_id,operation_type,quantity,status,movement)
        values ('exit','home','gold','east','REMOVE',1,'ACCEPTED',
        '{"allocation_id":"reserved","allocation_revision":1,"allocation_revision_after":2,"source_revision_after":11}')
    `)
    expect(totals()).toEqual([8, 8, 8, 0])
    db.exec("update holdings set quantity=7,held_quantity=0,revision=11 where id='a'")
    expect(totals()).toEqual([8, 8, 8, 0])
    expect(read().pendingOperations).toEqual([])
  })

  it("prepares two wines, opens one once and returns the other after restart", async () => {
    db.exec("delete from holdings where id='b'; update holdings set quantity=1; insert into holdings(id,household_id,wine_id,location_id,quantity,revision) values ('c','home','lime','west',1,2)")
    expect(totals()).toEqual([2, 2, 2, 0])
    const gold = await queueMovement({ ...line, operationType: "TAKE_OUT", sourceRevision: 10 })
    const lime = await queueMovement({ ...line, wineId: "lime", operationType: "TAKE_OUT", sourceLocationId: "west", sourceRevision: 2 })
    expect(totals()).toEqual([2, 0, 0, 2])
    const exit = { ...consume, allocationId: gold, allocationRevision: 1 }
    const concurrent = await Promise.allSettled([queueMovement(exit), queueMovement(exit)])
    expect(concurrent.map((x) => x.status)).toEqual(["fulfilled", "rejected"])
    expect(totals()).toEqual([1, 0, 0, 1])
    restart()
    expect(read().allocations.map((a) => a.id)).toEqual([lime])
    await queueMovement({ ...line, wineId: "lime", operationType: "RETURN", sourceLocationId: "west",
      destinationLocationId: "west", allocationId: lime, allocationRevision: 1 })
    expect(totals()).toEqual([1, 1, 1, 0])
    expect(db.prepare("select id from inventory_operations where operation_type='REMOVE'").all()).toHaveLength(1)
    expect(db.prepare("select id from inventory_operations where operation_type='ADD'").all()).toEqual([])
  })

  it("counts a hold in its slot, debits only free stock and leaves away bottles owned", async () => {
    db.exec("update holdings set quantity=3 where id='a'")
    const hold = await queueMovement({ ...line, operationType: "HOLD", sourceRevision: 10 })
    await queueMovement({ ...line, operationType: "TAKE_OUT", sourceRevision: 11 })
    expect(totals()).toEqual([4, 3, 2, 2])
    await expect(queueRemove({ ...line, quantity: 2, removeReason: "GIFTED" })).rejects.toThrow("stock")
    await queueMovement({ ...line, operationType: "MOVE", sourceRevision: 12, destinationLocationId: "south" })
    expect(read().holdings.find((r) => r.location_id === "east")).toMatchObject({
      quantity: 0, physical_quantity: 1, held_quantity: 1, away_quantity: 1, owned_quantity: 2,
    })
    const pickup = await queueMovement({ ...line, operationType: "PICK_UP", allocationId: hold, allocationRevision: 1 })
    expect(totals()).toEqual([4, 2, 2, 2])
    db.exec("update locations set is_active=0 where id='east'")
    await expect(queueMovement({ ...line, operationType: "RETURN", allocationId: pickup, allocationRevision: 1,
      destinationLocationId: "east" })).rejects.toThrow("stock")
    await queueMovement({ ...line, operationType: "RETURN", allocationId: pickup, allocationRevision: 1,
      destinationLocationId: "west" })
    expect(totals()).toEqual([4, 3, 3, 1])
  })

  it("a trip remembers the intended rack, can partly arrive elsewhere and lose only its remainder", async () => {
    const allocationId = await queueMovement(trip)
    expect(read().allocations[0]).toMatchObject({ destination_location_id: "west", quantity: 2 })
    expect(totals()).toEqual([9, 7, 7, 2])
    const arrival = { ...line, operationType: "ARRIVE", allocationId, allocationRevision: 1, destinationLocationId: "south" } as const
    db.exec(`update locations set allowed_formats_ml='[375]' where id='south'`)
    await expect(queueMovement(arrival)).rejects.toThrow("stock")
    db.exec("update locations set allowed_formats_ml=null")
    await queueMovement(arrival)
    await expect(queueMovement(arrival)).rejects.toThrow("stock")
    expect(totals()).toEqual([9, 8, 8, 1])
    await expect(queueMovement({ ...consume, allocationId, allocationRevision: 2 })).rejects.toThrow("stock")
    await queueMovement({ ...consume, removeReason: "BROKEN", allocationId, allocationRevision: 2 })
    expect(totals()).toEqual([8, 8, 8, 0])
  })

  it("checks holds and both endpoints of a count and does not spend a pending find", async () => {
    db.exec("update holdings set held_quantity=1 where id='b'")
    const count = { ...line, sourceLocationId: "west", operationType: "COUNT", sourceRevision: 21,
      expectedQuantity: 1, observed: 0, reason: "unknown" } as const
    await expect(queueMovement(count)).rejects.toThrow("stock")
    await expect(queueMovement({ ...trip, operationType: "MOVE", destinationRevision: 20 })).rejects.toThrow("stock")
    await expect(queueMovement({ ...count, observed: 2, sourceRevision: 20 })).rejects.toThrow("stock")
    const id = await queueMovement({ ...count, observed: 2 })
    expect(JSON.parse(String(crud(id).opData.movement))).toMatchObject({ source_revision: 21, observed: 2, expected: 1 })
    await expect(queueMovement({ ...count, observed: 2 })).rejects.toThrow("stock")
    await expect(queueMovement({ ...trip, operationType: "MOVE", destinationRevision: 21 })).rejects.toThrow("stock")
    await expect(queueMovement({ ...consume, sourceLocationId: "west" })).rejects.toThrow("stock")
    expect(totals()).toEqual([9, 9, 8, 0])
  })

  it("authorizes reads independently from owner-only writes, even after a local revocation", async () => {
    db.exec(`
      update holdings set quantity=0 where id='a';
      insert into bottle_allocations(id,household_id,wine_id,source_location_id,kind,quantity,revision) values
        ('away','home','gold','east','TAKE_OUT',8,1),
        ('hidden','adjacent','other','east','DEPART',5,1);
    `)
    await queueMovement({ ...consume, sourceLocationId: "west" })
    expect(read(null, false).allocations).toMatchObject([{ id: "away", quantity: 8 }])
    expect(read(null, false).holdings.reduce((n, r) => n + ownedQuantity(r), 0)).toEqual(9)
    await expect(queueMovement({ ...trip, userId: "guest", deviceId: "mobile" })).rejects.toThrow("access")
    db.exec("update devices set revoked_at='now' where id='tablet'")
    await expect(queueMovement({ ...consume, allocationId: "away", allocationRevision: 1 })).rejects.toThrow("access")
  })

  it.each([true, false])("converges without replaying either leg when receipts arrive first = %s", async (receiptFirst) => {
    const move = await queueMovement({ ...trip, operationType: "MOVE", quantity: 3 })
    const exit = await queueRemove({ ...line, sourceLocationId: "west", quantity: 2, removeReason: "DRANK" })
    const args = JSON.parse(String(crud(exit).opData.movement))
    expect(args.dependencies).toContain(move)
    expect(args.source_revision).toBe(22)
    const verify = () => {
      expect(totals()).toEqual([7, 7, 7, 0])
      expect(read().holdings.map((row) => [row.location_id, row.quantity]).sort()).toEqual([["east", 5], ["west", 2]])
    }
    verify()
    restart()
    verify()
    const { upload, complete } = uploader([move, exit])
    rpc.mockImplementation(async (_, { p_request: req }) => ({
      data: [{ operation_id: req.id, operation_status: "ACCEPTED" }], error: null,
    })).mockRejectedValueOnce(new Error("lost reply"))
    await expect(upload()).rejects.toThrow("lost reply")
    expect(complete).not.toHaveBeenCalled()
    verify()
    await upload()
    expect(rpc.mock.calls[0]).toEqual(rpc.mock.calls[1])
    expect(complete).toHaveBeenCalledOnce()
    verify()
    function receipts() {
      db.prepare(`update inventory_operations set status='ACCEPTED', projection=null,
        movement=json_set(movement, '$.source_revision_after', 11, '$.destination_revision_after', 22) where id=?`).run(move)
      verify()
      db.prepare(`update inventory_operations set status='ACCEPTED', projection=null,
        movement=json_set(movement, '$.source_revision_after', 23) where id=?`).run(exit)
    }
    function balances() {
      db.exec("update holdings set quantity=5,revision=11 where id='a'; update holdings set quantity=4,revision=22 where id='b'")
      verify()
      db.exec("update holdings set quantity=2,revision=23 where id='b'")
    }
    if (receiptFirst) { receipts(); verify(); balances() }
    else { balances(); verify(); receipts() }
    verify()
    expect(read().pendingOperations).toEqual([])
  })

  it.each([false, true])("retains a provisional origin and every exact dependency, refusal = %s", async (refuse) => {
    const wineId = "provisional"
    const entry = await queueAdd({ ...actor, destinationLocationId: "east", wineId, quantity: 1,
      wineColor: "other", wineProducer: "To identify", wineCuvee: "Loose label", wineFormatMl: 500, wineVintage: null,
      selection: { deferred: true } })
    const child = await queueMovement({ ...line, operationType: "TAKE_OUT", wineId, sourceRevision: 1 })
    restart()
    const last = await queueMovement({ ...line, operationType: "RETURN", wineId,
      allocationId: child, allocationRevision: 1, destinationLocationId: "south" })
    const options = JSON.parse(String(crud(last).opData.movement))
    expect(options).toMatchObject({ allocation_id: child, add_id: entry, dependencies: expect.arrayContaining([child, entry]) })
    expect(read(wineId).holdings.find((r) => r.location_id === "south")?.quantity).toBe(1)
    if (refuse) db.prepare("update inventory_operations set status='REJECTED' where id=?").run(entry)
    const { upload } = uploader([child, last])
    rpc.mockImplementation(async (_, { p_request: req }) => ({ error: null, data: [{
      operation_id: req.id, operation_status: refuse ? "REJECTED" : "ACCEPTED",
      operation_error_code: refuse ? "DEPENDENCY_FAILED" : null,
    }] }))
    await upload()
    expect(rpc.mock.calls.map(([, p]) => p.p_request.id)).toEqual([child, last])
    expect(rpc.mock.calls[1][1].p_request.movement).toEqual(options)
    if (refuse) {
      expect(read(wineId).holdings).toHaveLength(0)
      db.exec("delete from inventory_operations where status='PENDING'")
      const rows = db.prepare(movementReceiptQuery).all("home", "writer")
      expect(rows.filter((r) => r.error_code === "DEPENDENCY_FAILED")).toHaveLength(2)
      expect(db.prepare(movementReceiptQuery).all("home", "guest")).toHaveLength(0)
      const saved = String(db.prepare("select request from inventory_upload_receipts where id=?").get(last)?.request)
      expect(matchesReviewedInventoryRequest(saved, last, JSON.parse(saved))).toBe(true)
      expect(matchesReviewedInventoryRequest(saved, last, { ...JSON.parse(saved), movement: "{}" })).toBe(false)
    }
  })

  it("never acknowledges a mismatched movement receipt or changes the request during retries", async () => {
    const id = await queueMovement(trip)
    const { upload, complete } = uploader([id])
    rpc.mockResolvedValueOnce({ data: [{ operation_id: "wrong", operation_status: "ACCEPTED" }], error: null })
      .mockResolvedValueOnce({ data: null, error: { code: "42501", message: "Device registration is no longer active" } })
    await expect(upload()).rejects.toThrow("Unconfirmed")
    await expect(upload()).rejects.toThrow("revoked")
    expect(rpc.mock.calls[0]).toEqual(rpc.mock.calls[1])
    expect(complete).not.toHaveBeenCalled()
  })
})
