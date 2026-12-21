import { cleanWineText } from "../wineCatalog"
import type { ProjectedHolding } from "../inventoryProjection"
import { powerSyncDatabase } from "./database"

interface QueueInventoryOperationInput {
  householdId: string
  deviceId: string
  userId: string
  wineId: string
  quantity: number
}

export type AddSelection = { product_id: string; version: string; non_vintage?: true } | { deferred: true }

export interface QueueAddInput
  extends QueueInventoryOperationInput {
  destinationLocationId: string
  wineProducer?: string
  wineCuvee?: string
  wineVintage?: number | null
  wineColor?: string
  wineAppellation?: string | null
  wineArea?: string | null
  wineFormatMl?: number
  selection?: AddSelection
}

export interface QueueMoveInput
  extends QueueInventoryOperationInput {
  sourceLocationId: string
  destinationLocationId: string
}

export type RemoveReason =
  | "DRANK"
  | "GIFTED"
  | "BROKEN"
  | "LOST"
  | "OTHER"

// Wine and location edits do not increment the stock revision. Compare the
// displayed identity as well as the balance under the same SQLite write lock.
export type ExpectedStock = Pick<ProjectedHolding,
  "id" | "producer" | "cuvee" | "vintage" | "color" | "format_ml" | "appellation" | "area" |
  "location_code" | "revision" | "quantity" | "authoritative_quantity"
> & { cellar_id: string; cellar_name: string; sweetness_category: string | null; pending: number }

export interface QueueRemoveInput
  extends QueueInventoryOperationInput {
  sourceLocationId: string
  removeReason: RemoveReason
  expected?: ExpectedStock
}

interface QueueOperationInput
  extends QueueInventoryOperationInput {
  selection?: AddSelection
  expected?: ExpectedStock
  operationType: "ADD" | "MOVE" | "REMOVE"
  sourceLocationId: string | null
  destinationLocationId: string | null
  removeReason: RemoveReason | null
  wineProducer: string | null
  wineCuvee: string | null
  wineVintage: number | null
  wineColor: string | null
  wineAppellation: string | null
  wineArea: string | null
  wineFormatMl: number | null
}

type SqlParameter = string | number | null

type ExecuteSql = (
  sql: string,
  parameters: SqlParameter[],
) => Promise<unknown>

interface QueueDependencies {
  getRole: (householdId: string, userId: string) => Promise<string | null>
  isDeviceActive: (householdId: string, userId: string, deviceId: string) => Promise<boolean>
  execute: ExecuteSql
  checkedRemove?: (input: QueueOperationInput, sql: string, values: SqlParameter[]) => Promise<void>
  createOperationId: () => string
  now: () => Date
}

function cleanOptionalWineText(
  value: string | null | undefined,
): string | null {
  if (value === null || value === undefined) {
    return null
  }

  const cleaned = cleanWineText(value)
  return cleaned.length > 0 ? cleaned : null
}

function validatePositiveQuantity(
  quantity: number,
): void {
  if (
    !Number.isInteger(quantity) ||
    quantity <= 0
  ) {
    throw new Error(
      "Operation quantity must be a positive integer",
    )
  }
}

function validateWineVintage(
  vintage: number | null,
): void {
  if (
    vintage !== null &&
    (
      !Number.isInteger(vintage) ||
      vintage < 1800 ||
      vintage > 2200
    )
  ) {
    throw new Error(
      "Wine vintage must be null or an integer between 1800 and 2200",
    )
  }
}

function validateWineFormatMl(
  formatMl: number | null,
): void {
  if (
    formatMl === null ||
    !Number.isInteger(formatMl) ||
    formatMl <= 0
  ) {
    throw new Error(
      "Wine format must be a positive whole number of millilitres",
    )
  }
}

function validateOperationShape(
  input: QueueOperationInput,
): void {
  if (input.operationType === "ADD") {
    if (input.sourceLocationId !== null) {
      throw new Error(
        "An ADD operation must not define a source",
      )
    }

    if (input.destinationLocationId === null) {
      throw new Error(
        "An ADD operation requires a destination",
      )
    }

    if (input.removeReason !== null) {
      throw new Error(
        "An ADD operation must not define a remove reason",
      )
    }

    const hasWineIdentity =
      input.wineProducer !== null ||
      input.wineCuvee !== null ||
      input.wineColor !== null ||
      input.wineFormatMl !== null ||
      input.wineAppellation !== null ||
      input.wineArea !== null

    if (hasWineIdentity || input.selection) {
      if (
        input.wineProducer === null ||
        cleanWineText(input.wineProducer).length === 0
      ) {
        throw new Error(
          "A new-wine ADD requires a producer",
        )
      }

      if (
        input.wineCuvee === null ||
        cleanWineText(input.wineCuvee).length === 0
      ) {
        throw new Error(
          "A new-wine ADD requires a cuvée",
        )
      }

      if (
        input.wineColor === null ||
        cleanWineText(input.wineColor).length === 0
      ) {
        throw new Error(
          "A new-wine ADD requires a color",
        )
      }

      validateWineVintage(input.wineVintage)
      validateWineFormatMl(input.wineFormatMl)
    }

    return
  }

  if (
    input.wineProducer !== null ||
    input.wineCuvee !== null ||
    input.wineVintage !== null ||
    input.wineColor !== null ||
    input.wineAppellation !== null ||
    input.wineArea !== null ||
    input.wineFormatMl !== null
  ) {
    throw new Error(
      `${input.operationType} must not define wine creation details`,
    )
  }

  if (input.operationType === "MOVE") {
    if (input.sourceLocationId === null) {
      throw new Error(
        "A MOVE operation requires a source",
      )
    }

    if (input.destinationLocationId === null) {
      throw new Error(
        "A MOVE operation requires a destination",
      )
    }

    if (
      input.sourceLocationId ===
      input.destinationLocationId
    ) {
      throw new Error(
        "Source and destination locations must differ",
      )
    }

    if (input.removeReason !== null) {
      throw new Error(
        "A MOVE operation must not define a remove reason",
      )
    }

    return
  }

  if (input.sourceLocationId === null) {
    throw new Error(
      "A REMOVE operation requires a source",
    )
  }

  if (input.destinationLocationId !== null) {
    throw new Error(
      "A REMOVE operation must not define a destination",
    )
  }

  if (input.removeReason === null) {
    throw new Error(
      "A REMOVE operation requires a reason",
    )
  }
}

export function createInventoryOperationQueue(
  dependencies: QueueDependencies,
) {
  async function queueOperation(
    input: QueueOperationInput,
  ): Promise<string> {
    validatePositiveQuantity(input.quantity)
    validateOperationShape(input)

    // Fail closed using the synchronized membership, including offline. The
    // server independently rechecks the current role when this is uploaded.
    if (await dependencies.getRole(input.householdId, input.userId) !== "owner") {
      throw new Error("Only a household Owner can add, move, or remove bottles")
    }
    if (!await dependencies.isDeviceActive(input.householdId, input.userId, input.deviceId)) {
      throw new Error("This browser registration is not active. Review Devices before making bottle changes.")
    }

    const operationId =
      dependencies.createOperationId()

    const createdAtClient =
      dependencies.now().toISOString()

    if (
      input.operationType === "ADD" &&
      input.wineProducer !== null &&
      input.wineCuvee !== null
    ) {
      await dependencies.execute(
        `
          insert into inventory_operations (
            id,
            household_id,
            device_id,
            user_id,
            operation_type,
            wine_id,
            source_location_id,
            destination_location_id,
            quantity,
            remove_reason,
            wine_producer,
            wine_cuvee,
            wine_vintage,
            wine_color,
            wine_appellation,
            wine_area,
            wine_format_ml,
            wine_selection,
            status,
            created_at_client
          )
          values (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'PENDING', ?)
        `,
        [
          operationId,
          input.householdId,
          input.deviceId,
          input.userId,
          input.operationType,
          input.wineId,
          input.sourceLocationId,
          input.destinationLocationId,
          input.quantity,
          input.removeReason,
          input.wineProducer,
          input.wineCuvee,
          input.wineVintage,
          input.wineColor,
          input.wineAppellation,
          input.wineArea,
          input.wineFormatMl,
          input.selection ? JSON.stringify(input.selection) : null,
          createdAtClient,
        ],
      )

      return operationId
    }

    const sql = `
        insert into inventory_operations (
          id,
          household_id,
          device_id,
          user_id,
          operation_type,
          wine_id,
          source_location_id,
          destination_location_id,
          quantity,
          remove_reason,
          status,
          created_at_client
        )
        values (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'PENDING', ?)
      `
    const values = [
        operationId,
        input.householdId,
        input.deviceId,
        input.userId,
        input.operationType,
        input.wineId,
        input.sourceLocationId,
        input.destinationLocationId,
        input.quantity,
        input.removeReason,
        createdAtClient,
    ]
    if (input.operationType === "REMOVE" && input.expected) {
      if (!dependencies.checkedRemove) throw new Error("Missing local stock check")
      await dependencies.checkedRemove(input, sql, values)
    } else {
      await dependencies.execute(sql, values)
    }

    return operationId
  }

  return {
    async queueAdd(input: QueueAddInput): Promise<string> {
      const hasProducer =
        input.wineProducer !== undefined
      const hasCuvee =
        input.wineCuvee !== undefined
      const hasVintage =
        input.wineVintage !== undefined
      const hasColor =
        input.wineColor !== undefined
      const hasFormat =
        input.wineFormatMl !== undefined
      const hasOptionalMetadata =
        input.wineAppellation !== undefined ||
        input.wineArea !== undefined

      const hasAnyIdentity =
        input.selection !== undefined ||
        hasProducer ||
        hasCuvee ||
        hasVintage ||
        hasColor ||
        hasFormat ||
        hasOptionalMetadata

      if (
        hasAnyIdentity &&
        !(
          hasProducer &&
          hasCuvee &&
          hasVintage &&
          hasColor &&
          hasFormat
        )
      ) {
        throw new Error(
          "New-wine ADD details must include producer, cuvée, vintage/NV, color, and format together",
        )
      }

      return queueOperation({
        ...input,
        operationType: "ADD",
        sourceLocationId: null,
        removeReason: null,
        wineProducer: hasProducer
          ? cleanWineText(input.wineProducer ?? "")
          : null,
        wineCuvee: hasCuvee
          ? cleanWineText(input.wineCuvee ?? "")
          : null,
        wineVintage: hasVintage
          ? input.wineVintage ?? null
          : null,
        wineColor: hasColor
          ? cleanWineText(
              input.wineColor ?? "",
            ).toLowerCase()
          : null,
        wineAppellation: hasAnyIdentity
          ? cleanOptionalWineText(
              input.wineAppellation,
            )
          : null,
        wineArea: hasAnyIdentity
          ? cleanOptionalWineText(input.wineArea)
          : null,
        wineFormatMl: hasFormat
          ? input.wineFormatMl ?? null
          : null,
      })
    },

    queueMove(input: QueueMoveInput): Promise<string> {
      return queueOperation({
        ...input,
        operationType: "MOVE",
        removeReason: null,
        wineProducer: null,
        wineCuvee: null,
        wineVintage: null,
        wineColor: null,
        wineAppellation: null,
        wineArea: null,
        wineFormatMl: null,
      })
    },

    queueRemove(
      input: QueueRemoveInput,
    ): Promise<string> {
      return queueOperation({
        ...input,
        operationType: "REMOVE",
        destinationLocationId: null,
        wineProducer: null,
        wineCuvee: null,
        wineVintage: null,
        wineColor: null,
        wineAppellation: null,
        wineArea: null,
        wineFormatMl: null,
      })
    },
  }
}

// A second tab can consume the displayed bottle between opening the dialog
// and confirming. Serialize the last local check and the durable queue write.
// The existing server transaction remains authoritative across devices.
export const openingStockQuery = `
  select coalesce(h.id, 'optimistic:' || w.id || ':' || l.id) as id,
    w.producer, w.cuvee, w.vintage, w.color, w.format_ml, w.appellation, w.area, w.sweetness_category,
    l.code as location_code, c.id as cellar_id, c.name as cellar_name,
    coalesce(h.quantity, 0) as authoritative_quantity, coalesce(h.revision, 0) as revision,
    coalesce(h.quantity, 0) + coalesce(sum(case
      when o.source_location_id = l.id then -o.quantity
      when o.destination_location_id = l.id then o.quantity else 0 end), 0) as quantity,
    count(o.id) as pending
  from locations l
  join cellars c on c.id = l.cellar_id and c.household_id = l.household_id
  join wines w on w.household_id = l.household_id and w.id = ? and w.merged_into_wine_id is null
  left join holdings h on h.household_id = l.household_id and h.wine_id = w.id and h.location_id = l.id
  left join inventory_operations o on o.household_id = l.household_id and o.wine_id = w.id
    and o.status = 'PENDING' and (o.source_location_id = l.id or o.destination_location_id = l.id)
  where l.id = ? and l.household_id = ? and coalesce(l.is_active, 1) = 1 and coalesce(c.is_active, 1) = 1
    and exists (select 1 from household_members where household_id = l.household_id and user_id = ? and role = 'owner')
    and exists (select 1 from devices where household_id = l.household_id and user_id = ? and id = ? and revoked_at is null)
  group by l.id, h.revision, h.quantity
`

const inventoryOperationQueue =
  createInventoryOperationQueue({
    isDeviceActive: async (householdId, userId, deviceId) => !!await powerSyncDatabase.getOptional(
      "select id from devices where id = ? and household_id = ? and user_id = ? and revoked_at is null",
      [deviceId, householdId, userId],
    ),
    getRole: async (householdId, userId) => {
      const member = await powerSyncDatabase.getOptional<{ role: string }>(
        "select role from household_members where household_id = ? and user_id = ?",
        [householdId, userId],
      )
      return member?.role ?? null
    },
    checkedRemove: async (input, sql, values) => {
      await powerSyncDatabase.writeTransaction(async (tx) => {
        const current = await tx.getOptional<ExpectedStock>(openingStockQuery, [
          input.wineId, input.sourceLocationId, input.householdId, input.userId, input.userId, input.deviceId,
        ])
        const expected = input.expected
        if (!current || !expected ||
            (Object.keys(current) as (keyof ExpectedStock)[]).some((key) => current[key] !== expected[key]) ||
            current.quantity < input.quantity) throw new Error("Local stock or access changed")
        await tx.execute(sql, values)
      })
    },
    execute: (sql, parameters) =>
      powerSyncDatabase.execute(sql, parameters),
    createOperationId: () => crypto.randomUUID(),
    now: () => new Date(),
  })

export const queueAdd =
  inventoryOperationQueue.queueAdd

export const queueMove =
  inventoryOperationQueue.queueMove

export const queueRemove =
  inventoryOperationQueue.queueRemove
