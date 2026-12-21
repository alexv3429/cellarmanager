import Ajv2020, { type ValidateFunction } from "ajv/dist/2020.js"
import producer from "../../../../docs/schemas/producer_exchange_v1.schema.json"
import edition from "../../../../docs/schemas/producer_exchange_v1_2.schema.json"
import place from "../../../../docs/schemas/place_exchange_v1.schema.json"

// A file cannot grant its own rights. The server independently repeats the
// schema check, then checks source IDs, chronology, evidence and grants.
const ajv = new Ajv2020({ strict: false })
ajv.addFormat("uri", { type: "string", validate(value: string) {
  try { return new URL(value).protocol === "https:" } catch { return false }
} })
ajv.addFormat("date", { type: "string", validate(value: string) {
  const date = new Date(value)
  return Number.isFinite(date.getTime()) && date.toISOString().slice(0, 10) === value
} })
// The validators must be available before a file can be selected offline.
// Compile only on first use, outside the inventory startup path.
let accept: ValidateFunction[] | undefined
export function isLibraryDocument(value: unknown) {
  accept ??= [producer, edition, place].map(schema => ajv.compile(schema))
  return accept.some(validate => validate(value))
}
