import { DatabaseSync, type SQLInputValue } from "node:sqlite"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"

import { readStockCheck, stockCheckQuery, stockCheckArgs } from "./bottleMovements"
import { AppSchema } from "./AppSchema"
import {
  createInventoryOperationQueue,
  queueAdd,
  queueMove,
  queueRemove,
} from "./inventoryOperations"

const local = vi.hoisted(() => ({
  getOptional: vi.fn(),
  execute: vi.fn(),
  writeTransaction: vi.fn(),
}))
vi.mock("./database", () => ({ powerSyncDatabase: local }))

function createQueue(role: string | null = "owner", deviceActive = true) {
  const execute = vi.fn(
    async (
      _sql: string,
      _parameters: Array<string | number | null>,
    ) => undefined,
  )

  const queue = createInventoryOperationQueue({
    getRole: async () => role,
    isDeviceActive: async () => deviceActive,
    execute,
    createOperationId: () => "operation-1",
    now: () => new Date("2026-08-05T20:00:00Z"),
  })

  return { execute, queue }
}

const commonInput = {
  householdId: "household-1",
  deviceId: "device-current-browser",
  userId: "user-1",
  wineId: "wine-1",
  quantity: 1,
}

describe("inventory operation queue", () => {
  it("refuses all new local stock changes under a missing or revoked registration", async () => {
    const { execute, queue } = createQueue("owner", false)
    await expect(queue.queueAdd({ ...commonInput, destinationLocationId: "b" })).rejects.toThrow("registration is not active")
    await expect(queue.queueMove({ ...commonInput, sourceLocationId: "a", destinationLocationId: "b" })).rejects.toThrow("registration is not active")
    await expect(queue.queueRemove({ ...commonInput, sourceLocationId: "a", removeReason: "DRANK" })).rejects.toThrow("registration is not active")
    expect(execute).not.toHaveBeenCalled()
  })
  it.each(["member", null, "unknown"])("refuses every stock operation for role %s without a local write", async (role) => {
    const { execute, queue } = createQueue(role)
    await expect(queue.queueAdd({ ...commonInput, destinationLocationId: "location-a" })).rejects.toThrow("Only a household Owner")
    await expect(queue.queueMove({ ...commonInput, sourceLocationId: "location-a", destinationLocationId: "location-b" })).rejects.toThrow("Only a household Owner")
    await expect(queue.queueRemove({ ...commonInput, sourceLocationId: "location-a", removeReason: "DRANK" })).rejects.toThrow("Only a household Owner")
    await expect(queue.queueAdd({ ...commonInput, destinationLocationId: "location-a", wineProducer: "New", wineCuvee: "Wine", wineVintage: 2024, wineColor: "red", wineFormatMl: 750 })).rejects.toThrow("Only a household Owner")
    expect(execute).not.toHaveBeenCalled()
  })

  it("rechecks the role for each operation after a demotion", async () => {
    const getRole = vi.fn().mockResolvedValueOnce("owner").mockResolvedValue("member")
    const execute = vi.fn()
    const queue = createInventoryOperationQueue({ getRole, execute, isDeviceActive: async () => true, createOperationId: () => "op", now: () => new Date() })
    await queue.queueAdd({ ...commonInput, destinationLocationId: "location-a" })
    await expect(queue.queueRemove({ ...commonInput, sourceLocationId: "location-a", removeReason: "DRANK" })).rejects.toThrow("Only a household Owner")
    expect(getRole).toHaveBeenLastCalledWith(commonInput.householdId, commonInput.userId)
    expect(execute).toHaveBeenCalledTimes(1)
  })
  it("queues an add without a source", async () => {
    const { execute, queue } = createQueue()

    await expect(
      queue.queueAdd({
        ...commonInput,
        destinationLocationId: "location-a",
      }),
    ).resolves.toBe("operation-1")

    expect(execute.mock.calls[0]?.[1]).toEqual([
      "operation-1",
      "household-1",
      "device-current-browser",
      "user-1",
      "ADD",
      "wine-1",
      null,
      "location-a",
      1,
      null,
      "2026-08-05T20:00:00.000Z",
    ])
  })

  it("queues a move with source and destination", async () => {
    const { execute, queue } = createQueue()

    await expect(
      queue.queueMove({
        ...commonInput,
        sourceLocationId: "location-a",
        destinationLocationId: "location-b",
      }),
    ).resolves.toBe("operation-1")

    expect(execute.mock.calls[0]?.[1]).toEqual([
      "operation-1",
      "household-1",
      "device-current-browser",
      "user-1",
      "MOVE",
      "wine-1",
      "location-a",
      "location-b",
      1,
      null,
      "2026-08-05T20:00:00.000Z",
    ])
  })

  it("queues a remove with an explicit reason", async () => {
    const { execute, queue } = createQueue()

    await expect(
      queue.queueRemove({
        ...commonInput,
        sourceLocationId: "location-a",
        removeReason: "GIFTED",
      }),
    ).resolves.toBe("operation-1")

    expect(execute.mock.calls[0]?.[1]).toEqual([
      "operation-1",
      "household-1",
      "device-current-browser",
      "user-1",
      "REMOVE",
      "wine-1",
      "location-a",
      null,
      1,
      "GIFTED",
      "2026-08-05T20:00:00.000Z",
    ])
  })

  it("rejects invalid quantities before writing", async () => {
    const { execute, queue } = createQueue()

    await expect(
      queue.queueRemove({
        ...commonInput,
        sourceLocationId: "location-a",
        removeReason: "DRANK",
        quantity: 0,
      }),
    ).rejects.toThrow(
      "Operation quantity must be a positive integer",
    )

    expect(execute).not.toHaveBeenCalled()
  })

  it("rejects moves to the same location", async () => {
    const { execute, queue } = createQueue()

    await expect(
      queue.queueMove({
        ...commonInput,
        sourceLocationId: "location-a",
        destinationLocationId: "location-a",
      }),
    ).rejects.toThrow(
      "Source and destination locations must differ",
    )

    expect(execute).not.toHaveBeenCalled()
  })
})

describe("opening a bottle against the synchronized SQLite stock", () => {
  const opening = {
    ...commonInput,
    sourceLocationId: "a",
    removeReason: "DRANK" as const,
    expected: {
      id: "first", revision: 7, quantity: 1, authoritative_quantity: 1, pending: 0,
      producer: "Hill", cuvee: "Spring", vintage: 2020, color: "red", format_ml: 750,
      appellation: null, area: null, sweetness_category: null,
      location_code: "A2", cellar_id: "north", cellar_name: "Patio",
    },
  }
  let db: DatabaseSync
  let beforeWrite: string | undefined

  function stock(location: string) {
    const row = db.prepare(stockCheckQuery).get(...stockCheckArgs({ ...commonInput, sourceLocationId: location }))
    return row && readStockCheck(row as unknown as Parameters<typeof readStockCheck>[0]).opening
  }

  function removals() {
    return db.prepare("select * from inventory_operations where operation_type = 'REMOVE'").all()
  }

  beforeEach(() => {
    db = new DatabaseSync(":memory:")
    for (const table of AppSchema.tables) {
      const columns = table.columns.map((column) => `"${column.name}" ${column.type}`)
      db.exec(`create table "${table.name}" (id text primary key, ${columns.join(", ")})`)
    }
    db.exec(`
      insert into household_members (id, household_id, user_id, role)
        values ('membership', 'household-1', 'user-1', 'owner');
      insert into devices (id, household_id, user_id)
        values ('device-current-browser', 'household-1', 'user-1');
      insert into wines (id, household_id) values ('wine-1', 'household-1'), ('wine-2', 'household-1');
      update wines set producer = 'Hill', cuvee = 'Spring', vintage = 2020, color = 'red', format_ml = 750;
      insert into cellars (id, household_id) values ('north', 'household-1'), ('south', 'household-1');
      update cellars set name = case id when 'north' then 'Patio' else 'Terrace' end;
      insert into locations (id, household_id, cellar_id) values
        ('a', 'household-1', 'north'), ('b', 'household-1', 'south'), ('empty', 'household-1', 'south');
      update locations set code = case id when 'a' then 'A2' when 'b' then 'B4' else 'B6' end;
      insert into holdings (id, household_id, wine_id, location_id, quantity, revision) values
        ('first', 'household-1', 'wine-1', 'a', 1, 7), ('second', 'household-1', 'wine-1', 'b', 3, 10),
        ('other-wine', 'household-1', 'wine-2', 'a', 6, 1);
    `)

    // Keep the real queue and SQL. Only replace PowerSync's serialized writer
    // and its local I/O, including a hook for changes while waiting for the lock.
    beforeWrite = undefined
    const tx = {
      getOptional: async (sql: string, args: SQLInputValue[]) => db.prepare(sql).get(...args),
      execute: async (sql: string, args: SQLInputValue[]) => db.prepare(sql).run(...args),
    }
    local.getOptional.mockImplementation(tx.getOptional)
    local.execute.mockImplementation(tx.execute)
    let writer = Promise.resolve()
    local.writeTransaction.mockImplementation((body: (connection: typeof tx) => Promise<void>) => {
      const result = writer.then(async () => {
        if (beforeWrite) db.exec(beforeWrite)
        db.exec("begin immediate")
        try {
          await body(tx)
          db.exec("commit")
        } catch (error) {
          db.exec("rollback")
          throw error
        }
      })
      writer = result.catch(() => undefined)
      return result
    })
  })

  afterEach(() => {
    db.close()
    vi.clearAllMocks()
  })

  it("serializes two attempts on the last bottle and debits only the selected position once", async () => {
    const results = await Promise.allSettled([queueRemove(opening), queueRemove(opening)])
    expect(results.map((result) => result.status).sort()).toEqual(["fulfilled", "rejected"])
    expect(results).toContainEqual({ status: "rejected", reason: new Error("Local stock or access changed") })
    expect(local.writeTransaction).toHaveBeenCalledTimes(2)
    expect(local.execute).not.toHaveBeenCalled()
    expect(removals()).toEqual([expect.objectContaining({
      household_id: "household-1", user_id: "user-1", device_id: "device-current-browser",
      wine_id: "wine-1", quantity: 1, source_location_id: "a", destination_location_id: null,
      remove_reason: "DRANK", status: "PENDING",
    })])
    expect(stock("a")).toMatchObject({ revision: 7, quantity: 0, pending: 1 })
    expect(stock("b")).toMatchObject({ revision: 10, quantity: 3, pending: 0 })
    expect(db.prepare("select quantity from holdings where id = 'first'").get()).toEqual({ quantity: 1 })

    db.exec(`
      update holdings set quantity = 0, revision = 8 where id = 'first';
      update inventory_operations set status = 'ACCEPTED';
    `)
    expect(stock("a")).toMatchObject({ revision: 8, quantity: 0, pending: 0 })
    await expect(queueRemove(opening)).rejects.toThrow("Local stock or access changed")
    expect(removals()).toHaveLength(1)
  })

  it("restores a rejected opening without counting other wines and allows a fresh attempt", async () => {
    await queueAdd({ ...commonInput, wineId: "wine-2", destinationLocationId: "a", quantity: 4 })
    const first = await queueRemove(opening)
    db.prepare("update inventory_operations set status = 'REJECTED' where id = ?").run(first)
    expect(stock("a")).toEqual(opening.expected)
    const retry = await queueRemove(opening)
    expect(retry).not.toBe(first)
    expect(stock("a")).toMatchObject({ revision: 7, quantity: 0, pending: 1 })
  })

  it("counts pending transfers on both sides, including a destination without a synchronized holding", async () => {
    await queueMove({ ...commonInput, sourceLocationId: "a", destinationLocationId: "empty" })
    expect(stock("a")).toMatchObject({ revision: 7, quantity: 0, pending: 1 })
    await expect(queueRemove(opening)).rejects.toThrow("Local stock or access changed")
    const incoming = {
      ...opening.expected, id: "optimistic:wine-1:empty", revision: 0, quantity: 1, authoritative_quantity: 0,
      pending: 1, location_code: "B6", cellar_id: "south", cellar_name: "Terrace",
    }
    expect(stock("empty")).toEqual(incoming)
    await queueRemove({ ...opening, sourceLocationId: "empty", expected: incoming })
    expect(stock("empty")).toMatchObject({ revision: 0, quantity: 0, pending: 2 })
    expect(removals()).toEqual([expect.objectContaining({ source_location_id: "empty" })])
  })

  it("detects a changed pending count even when the net quantity and revision match", async () => {
    await queueAdd({ ...commonInput, destinationLocationId: "a" })
    await queueMove({ ...commonInput, sourceLocationId: "a", destinationLocationId: "b" })
    expect(stock("a")).toEqual({ ...opening.expected, pending: 2 })
    await expect(queueRemove(opening)).rejects.toThrow("Local stock or access changed")
    expect(removals()).toHaveLength(0)
  })

  it("refuses an overdraft even when the displayed stock is current", async () => {
    await expect(queueRemove({ ...opening, quantity: 2 })).rejects.toThrow("Local stock or access changed")
    expect(removals()).toHaveLength(0)
  })

  it.each([
    ["new producer", "update wines set producer = 'Fields'"],
    ["new cuvée", "update wines set cuvee = 'Snow'"],
    ["new color", "update wines set color = 'white'"],
    ["new vintage", "update wines set vintage = 2022"],
    ["new bottle format", "update wines set format_ml = 1500"],
    ["new sweetness", "update wines set sweetness_category = 'liquoreux'"],
    ["new appellation", "update wines set appellation = 'Mont'"],
    ["new area", "update wines set area = 'Rives'"],
    ["new position ID", "update holdings set id = 'new' where id = 'first'"],
    ["new cellar name", "update cellars set name = 'Vault' where id = 'north'"],
    ["new cellar ID", "update cellars set name = 'Patio'; update locations set cellar_id = 'south' where id = 'a'"],
    ["new location code", "update locations set code = 'A3' where id = 'a'"],
    ["new revision", "update holdings set revision = 8 where id = 'first'"],
    ["new quantity", "update holdings set quantity = 2 where id = 'first'"],
    ["demotion", "update household_members set role = 'member'"],
    ["lost membership", "delete from household_members"],
    ["revoked device", "update devices set revoked_at = '2026-03-15'"],
    ["reassigned device", "update devices set user_id = 'user-2'"],
    ["closed cellar", "update cellars set is_active = 0 where id = 'north'"],
    ["closed location", "update locations set is_active = 0 where id = 'a'"],
    ["merged wine", "update wines set merged_into_wine_id = 'wine-2' where id = 'wine-1'"],
  ])("rechecks %s inside the writer after the initial access checks", async (_, change) => {
    beforeWrite = change
    await expect(queueRemove(opening)).rejects.toThrow("Local stock or access changed")
    expect(local.writeTransaction).toHaveBeenCalledOnce()
    expect(removals()).toHaveLength(0)
  })
})
