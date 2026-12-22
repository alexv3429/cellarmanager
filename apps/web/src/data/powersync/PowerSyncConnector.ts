import {
  UpdateType,
  type AbstractPowerSyncDatabase,
  type PowerSyncBackendConnector,
  type PowerSyncCredentials,
} from "@powersync/web"

import { environment } from "../env"
import { supabase } from "../supabase"
import { INVENTORY_REQUEST_FIELDS, matchesReviewedInventoryRequest } from "../inventoryRecovery"
import { bottleActions, parseMovement, type BottleAction } from "../inventoryProjection"

function uploadError(prefix: string, error: { code?: string; message: string }): Error {
  if (error.code === "42501" && error.message === "Device registration is no longer active") {
    return new Error("This device registration was revoked. The blocked request remains queued. Open Activity to review this browser’s queue and stop a request explicitly. Earlier requests in the batch may already be accepted; registrations are never silently replaced.")
  }
  if (error.code === "42501" && error.message === "Household owner permission is required") {
    return new Error("Only an Owner can upload bottle changes. The blocked request remains queued. Ask an Owner to review your access, or open Activity to stop your request explicitly. Earlier requests in the batch may already be accepted.")
  }
  return new Error(`${prefix}: ${error.message}`)
}

function requireString(
  data: Record<string, unknown>,
  field: string,
): string {
  const value = data[field]

  if (typeof value !== "string" || value.length === 0) {
    throw new Error(`Invalid inventory operation field: ${field}`)
  }

  return value
}

function optionalString(
  data: Record<string, unknown>,
  field: string,
): string | null {
  const value = data[field]

  if (value === null || value === undefined) {
    return null
  }

  if (typeof value !== "string") {
    throw new Error(`Invalid inventory operation field: ${field}`)
  }

  return value
}

function optionalInteger(
  data: Record<string, unknown>,
  field: string,
): number | null {
  const value = data[field]

  if (value === null || value === undefined) {
    return null
  }

  if (
    typeof value !== "number" ||
    !Number.isInteger(value)
  ) {
    throw new Error(`Invalid inventory operation field: ${field}`)
  }

  return value
}

function requirePositiveInteger(
  data: Record<string, unknown>,
  field: string,
): number {
  const value = data[field]

  if (
    typeof value !== "number" ||
    !Number.isInteger(value) ||
    value <= 0
  ) {
    throw new Error(`Invalid inventory operation field: ${field}`)
  }

  return value
}

async function confirmInventoryUpload(
  database: AbstractPowerSyncDatabase,
  id: string,
  data: Record<string, unknown>,
  result: unknown,
): Promise<void> {
  const receipt = Array.isArray(result) && result.length === 1 ? result[0] : null
  if (receipt?.operation_id !== id || !["ACCEPTED", "REJECTED"].includes(receipt.operation_status)) {
    throw new Error("Unconfirmed inventory operation. The original request remains queued.")
  }
  if (receipt.operation_status === "ACCEPTED") return

  // A refusal ends the provisional projection before the next checkpoint.
  // Preserve the original serialized fields for exact matching on restart.
  const request = Object.fromEntries(INVENTORY_REQUEST_FIELDS.map(field => [field, data[field] ?? null]))
  const code = optionalString(receipt, "operation_error_code")
  await database.execute(`insert or replace into inventory_upload_receipts
    (id, household_id, user_id, device_id, status, error_code, request, recorded_at)
    values (?, ?, ?, ?, ?, ?, ?, ?)`, [
    id, data.household_id, requireString(data, "user_id"), data.device_id,
    code === "USER_CANCELLED" ? "STOPPED" : "REJECTED", code,
    JSON.stringify({ id, ...request }), new Date().toISOString(),
  ])
}

export class PowerSyncConnector implements PowerSyncBackendConnector {
  async fetchCredentials(): Promise<PowerSyncCredentials | null> {
    const {
      data: { session },
      error,
    } = await supabase.auth.getSession()

    if (error) {
      throw new Error(
        `Unable to retrieve Supabase session: ${error.message}`,
      )
    }

    if (!session) {
      return null
    }

    return {
      endpoint: environment.powerSyncUrl,
      token: session.access_token,
      expiresAt: session.expires_at
        ? new Date(session.expires_at * 1000)
        : undefined,
    }
  }

  async uploadData(
    database: AbstractPowerSyncDatabase,
  ): Promise<void> {
    const transaction = await database.getNextCrudTransaction()

    if (!transaction) {
      return
    }

    for (const operation of transaction.crud) {
      if (
        operation.table !== "inventory_operations" ||
        operation.op !== UpdateType.PUT
      ) {
        throw new Error(
          `Unsupported local write: ${operation.op} ${operation.table}`,
        )
      }

      const data: Record<string, unknown> =
        operation.opData ?? {}

      // A narrowly verified server receipt lets a reviewed request leave the
      // queue even if the author lost Owner access since it was accepted.
      // The record may also be a refusal saved during an interrupted batch.
      const reviewed = await database.getOptional<{ status: string; request: string }>(
        `select status, request from inventory_upload_receipts where id = ? and household_id = ? and user_id = ? and device_id = ?`,
        [operation.id, data.household_id, data.user_id, data.device_id],
      )
      if (reviewed && ["ACCEPTED", "REJECTED", "STOPPED"].includes(reviewed.status) &&
        matchesReviewedInventoryRequest(reviewed.request, operation.id, data)) continue

      const operationType = requireString(
        data,
        "operation_type",
      )

      const householdId = requireString(
        data,
        "household_id",
      )

      const deviceId = requireString(
        data,
        "device_id",
      )

      const wineId = requireString(
        data,
        "wine_id",
      )

      const quantity = requirePositiveInteger(
        data,
        "quantity",
      )

      const createdAtClient = requireString(
        data,
        "created_at_client",
      )

      const wineProducer = optionalString(
        data,
        "wine_producer",
      )

      const wineCuvee = optionalString(
        data,
        "wine_cuvee",
      )

      const options = optionalString(data, "movement")
      if (options !== null) {
        const movement = parseMovement(options)
        if (!movement || !bottleActions.includes(operationType as BottleAction)) {
          throw new Error("Invalid inventory movement")
        }
        const userId = requireString(data, "user_id")
        const request = {
          id: operation.id, household_id: householdId, device_id: deviceId, user_id: userId,
          wine_id: wineId, operation_type: operationType, quantity, created_at_client: createdAtClient,
          source_location_id: requireString(data, "source_location_id"),
          destination_location_id: optionalString(data, "destination_location_id"),
          remove_reason: optionalString(data, "remove_reason"), movement,
        }
        const { data: result, error } = await supabase.rpc("apply_bottle_movement", { p_request: request })
        if (error) throw uploadError("Inventory movement upload failed", error)
        await confirmInventoryUpload(database, operation.id, data, result)
        continue
      }

      if (!["ADD", "MOVE", "REMOVE"].includes(operationType)) throw new Error("Missing inventory movement details")
      if (
        operationType === "ADD" &&
        (wineProducer !== null || wineCuvee !== null)
      ) {
        if (wineProducer === null || wineCuvee === null) {
          throw new Error(
            "Invalid new-wine ADD identity",
          )
        }

        const wineColor = requireString(
          data,
          "wine_color",
        )

        const wineFormatMl = requirePositiveInteger(
          data,
          "wine_format_ml",
        )

        const selection = optionalString(data, "wine_selection")
        const { data: result, error } = await supabase.rpc(
          selection === null ? "apply_add_inventory_operation" : "apply_contextual_inventory_add",
          {
            ...(selection === null ? {} : { p_selection: JSON.parse(selection) }),
            p_operation_id: operation.id,
            p_household_id: householdId,
            p_device_id: deviceId,
            p_requested_wine_id: wineId,
            p_wine_producer: wineProducer,
            p_wine_cuvee: wineCuvee,
            p_wine_vintage: optionalInteger(
              data,
              "wine_vintage",
            ),
            p_wine_color: wineColor,
            p_wine_appellation: optionalString(
              data,
              "wine_appellation",
            ),
            p_wine_area: optionalString(
              data,
              "wine_area",
            ),
            p_wine_format_ml: wineFormatMl,
            p_destination_location_id: requireString(
              data,
              "destination_location_id",
            ),
            p_quantity: quantity,
            p_created_at_client: createdAtClient,
          },
        )

        if (error) {
          throw uploadError("Inventory ADD upload failed", error)
        }

        await confirmInventoryUpload(database, operation.id, data, result)
        continue
      }

      const { data: result, error } = await supabase.rpc(
        "apply_inventory_operation",
        {
          p_operation_id: operation.id,
          p_household_id: householdId,
          p_device_id: deviceId,
          p_operation_type: operationType,
          p_wine_id: wineId,
          p_source_location_id: optionalString(
            data,
            "source_location_id",
          ),
          p_destination_location_id: optionalString(
            data,
            "destination_location_id",
          ),
          p_quantity: quantity,
          p_created_at_client: createdAtClient,
          p_remove_reason: optionalString(
            data,
            "remove_reason",
          ),
        },
      )

      if (error) {
        throw uploadError("Inventory operation upload failed", error)
      }
      await confirmInventoryUpload(database, operation.id, data, result)
    }

    await transaction.complete()
  }
}
