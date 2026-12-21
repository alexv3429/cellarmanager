import { describe, expect, it, vi } from "vitest"

import {
  createInventoryOperationQueue,
} from "./inventoryOperations"

describe("new-wine ADD queue", () => {
  it("stores offline wine identity with the pending operation", async () => {
    const execute = vi.fn(
      async (
        _sql: string,
        _parameters: Array<string | number | null>,
      ) => undefined,
    )

    const queue = createInventoryOperationQueue({
      getRole: async () => "owner",
      isDeviceActive: async () => true,
      execute,
      createOperationId: () => "operation-new-wine",
      now: () => new Date("2026-08-07T14:30:00Z"),
    })

    await queue.queueAdd({
      householdId: "household-1",
      deviceId: "device-1",
      userId: "user-1",
      wineId: "wine-new",
      destinationLocationId: "location-a",
      quantity: 2,
      wineProducer: "  New   Domaine ",
      wineCuvee: " Offline  Cuvée ",
      wineVintage: 2022,
      wineColor: " Red ",
      wineAppellation: "  Morgon ",
      wineArea: " Beaujolais ",
      wineFormatMl: 1500,
    })

    expect(execute.mock.calls[0]?.[1]).toEqual([
      "operation-new-wine",
      "household-1",
      "device-1",
      "user-1",
      "ADD",
      "wine-new",
      null,
      "location-a",
      2,
      null,
      "New Domaine",
      "Offline Cuvée",
      2022,
      "red",
      "Morgon",
      "Beaujolais",
      1500,
      null,
      "2026-08-07T14:30:00.000Z",
    ])
  })

  it("requires the full core identity for a new wine", async () => {
    const execute = vi.fn(
      async (
        _sql: string,
        _parameters: Array<string | number | null>,
      ) => undefined,
    )

    const queue = createInventoryOperationQueue({
      getRole: async () => "owner",
      isDeviceActive: async () => true,
      execute,
      createOperationId: () => "operation-new-wine",
      now: () => new Date("2026-08-07T14:30:00Z"),
    })

    await expect(
      queue.queueAdd({
        householdId: "household-1",
        deviceId: "device-1",
        userId: "user-1",
        wineId: "wine-new",
        destinationLocationId: "location-a",
        quantity: 1,
        wineProducer: "New Domaine",
        wineCuvee: "Offline Cuvée",
        wineVintage: 2022,
      }),
    ).rejects.toThrow(
      "New-wine ADD details must include producer, cuvée, vintage/NV, color, and format together",
    )

    expect(execute).not.toHaveBeenCalled()
  })

  it("writes the library decision with the label or nothing", async () => {
    const execute = vi.fn(async (_sql: string, _args: (string | number | null)[]) => undefined)
    const queue = createInventoryOperationQueue({
      getRole: async () => "owner", isDeviceActive: async () => true,
      execute, createOperationId: () => "op", now: () => new Date("2026-03-26"),
    })
    const request = { householdId: "h", userId: "u", deviceId: "d", wineId: "w", destinationLocationId: "A",
      quantity: 1, selection: { product_id: "target", version: "known" } }
    await expect(queue.queueAdd(request)).rejects.toThrow("must include producer")
    expect(execute).not.toHaveBeenCalled()
    await queue.queueAdd({ ...request, wineProducer: "Alta", wineCuvee: "Orme",
      wineVintage: null, wineColor: "white", wineFormatMl: 750 })
    expect(execute).toHaveBeenCalledExactlyOnceWith(expect.stringContaining("wine_selection"),
      expect.arrayContaining([JSON.stringify(request.selection)]))
  })
})
