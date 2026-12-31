import { readFileSync } from "node:fs"
import { basename } from "node:path"

export const databaseSql = readFileSync(new URL("./database.sql", import.meta.url), "utf8")

// Supabase CLI returns an array in a normal shell and a rows envelope
// in agent mode. Accept only one catalog result in either environment.
export function catalogRow(result) {
  const rows = Array.isArray(result) ? result : result?.rows
  if (!Array.isArray(rows) || rows.length !== 1 || !Array.isArray(rows[0]?.migrations)) {
    throw new Error("Could not verify the PostgreSQL catalog")
  }
  return rows[0]
}

// Review new cuts against a clean migrated local database, never against a
// production failure. The digest includes the bodies and named arguments used
// by PostgREST, including the private implementations behind public wrappers.
const contracts = {
  "20261218100000": { phase: 0, count: 242, definitionHash: "164d4dbbbc31a585f453ee1192c47a64c4515e823469e9ad7050339310bf8032" },
  "20261220190100": { phase: 1, count: 244, definitionHash: "e3fb85b6c86e6c91f2ef3ec416b5d828eac7a7b4739c05f514edd78e20150006" },
  "20261221150000": { phase: 2, count: 249, definitionHash: "00d45590040bbd3015b457da674107e9dc1e5af57b231b6df7282aa44965efda" },
  "20261222120000": { phase: 3, count: 252, definitionHash: "874f8078dcb83d2f3ad6015895f0cb3cdc19efc71523f326f699f53c4c636cfe" },
  "20261223131000": { phase: 3, count: 263, advice: true, definitionHash: "d5c9e254921f94393b042136919acf9271e1b199c7cb6baf692b39eacdb65c10" },
  "20261223140000": { phase: 3, count: 264, advice: true, dishes: true, dishDefinitionHash: "04c39919ead3849b1f0d6f8df7c697bac8163f3e5c48f0f5e1c4c32908a587f0", definitionHash: "0f955a629f942f15680651f8c8e443e04248911ed3208c897b5c16a0be960706" },
  "20261223150000": { phase: 3, count: 265, advice: true, dishes: true, imports: true, dishDefinitionHash: "445785a2bda7167d64a30b85fa6c54a24d30886b4b0527959263b7d697c7f14c", definitionHash: "64bfedad8a37683073f46070516bea2747433be8b15a2adecd9bc737e2646461" },
  "20261223153000": { phase: 3, count: 266, advice: true, dishes: true, imports: true, dishDefinitionHash: "445785a2bda7167d64a30b85fa6c54a24d30886b4b0527959263b7d697c7f14c", definitionHash: "124a1b09d7c6e9be17012ec62deb78a8c6527d82975f4da38b2bae58f3d7a787" },
  "20261223154500": { phase: 3, count: 267, advice: true, dishes: true, imports: true, dishDefinitionHash: "445785a2bda7167d64a30b85fa6c54a24d30886b4b0527959263b7d697c7f14c", definitionHash: "b13cc9b4a3bfaf9afde1321a0f297b754e37f5696aed58ca2e8a971428021f62" },
  "20261223160000": { phase: 3, count: 268, advice: true, dishes: true, imports: true, dishDefinitionHash: "445785a2bda7167d64a30b85fa6c54a24d30886b4b0527959263b7d697c7f14c", definitionHash: "50eb601c358cb14d52e3896d7cf8eb167a6289edbb8823ef0270d9db700ce3b2" },
  "20261228190000": { phase: 3, count: 269, advice: true, dishes: true, imports: true, dishDefinitionHash: "445785a2bda7167d64a30b85fa6c54a24d30886b4b0527959263b7d697c7f14c", definitionHash: "003172ebba7b67be74c6e39415735ad29faf8c62a03d1f360bc9fc1712e130df" },
  "20261229100000": { phase: 3, count: 270, advice: true, dishes: true, imports: true, dishDefinitionHash: "445785a2bda7167d64a30b85fa6c54a24d30886b4b0527959263b7d697c7f14c", definitionHash: "e18b73d6184745841b4fca3ab6b4f49d5cf8a36a07d4d42dde33dd90821f5d03" },
  "20261229120000": { phase: 3, count: 271, advice: true, dishes: true, imports: true, dishDefinitionHash: "445785a2bda7167d64a30b85fa6c54a24d30886b4b0527959263b7d697c7f14c", definitionHash: "75ed47b2d1a144d0e888de27daa4a1e695dda507f58b1e49226f2e3c1c59ca15" },
  "20261230100000": { phase: 3, count: 272, advice: true, dishes: true, imports: true, dishDefinitionHash: "445785a2bda7167d64a30b85fa6c54a24d30886b4b0527959263b7d697c7f14c", definitionHash: "4756c349573a23618af05a319022acec6757149317b301b058957c8516b8d426" },
  "20261230120000": { phase: 3, count: 273, advice: true, dishes: true, imports: true, dishDefinitionHash: "445785a2bda7167d64a30b85fa6c54a24d30886b4b0527959263b7d697c7f14c", definitionHash: "a3df8ed9c402461cdb95af089a8781a0f295eceaacc8b25b14adaf7e239ad51f" },
  "20261231100000": { phase: 3, count: 274, advice: true, dishes: true, imports: true, dishDefinitionHash: "445785a2bda7167d64a30b85fa6c54a24d30886b4b0527959263b7d697c7f14c", definitionHash: "a18d46519c8258652b452db32818bb14eef2bade4bdcb17c41f91505e7faeb00" },
  "20261231120000": { phase: 3, count: 275, advice: true, dishes: true, imports: true, dishDefinitionHash: "445785a2bda7167d64a30b85fa6c54a24d30886b4b0527959263b7d697c7f14c", definitionHash: "84894018b6c69732c28f91077126b225a48d535a13a842cfe5194687a45203d1" },
  "20261231200000": { phase: 3, count: 276, advice: true, dishes: true, imports: true, dishDefinitionHash: "445785a2bda7167d64a30b85fa6c54a24d30886b4b0527959263b7d697c7f14c", definitionHash: "2f30c6ceef82be7cc50cb90feea2b92e2a3a111c9465fd2b6e9880dc27588376" },
}

// These Worker calls run under service_role in every reviewed release.
// Check the effective permissions separately from the end-user RPC grants.
const workerRoutines = [
  "claim_capture_cleanup(integer)",
  "complete_capture_cleanup(uuid)",
  "complete_capture_preprocessing(uuid)",
  "fail_capture_preprocessing(uuid)",
  "claim_household_invitation_email(uuid, uuid, text)",
  "complete_household_invitation_email(uuid, text)",
  "publish_approved_enrichment_profile_revisions(integer)",
  "publish_reviewed_enrichment_research_drafts(integer)",
  "claim_enrichment_research_cases(text, integer, integer)",
  "complete_enrichment_research_case(uuid, uuid, text, jsonb, timestamp with time zone)",
  "record_discovered_enrichment_research_sources(uuid, uuid, jsonb)",
  "accept_enrichment_research_source_suggestion(uuid, uuid, uuid, text, text, text)",
  "reject_enrichment_research_source_suggestion(uuid, uuid, uuid, text)",
]

// Report missing entry points separately from a changed implementation.
// These signatures are cumulative: installations can reconnect several
// releases later with a saved request using either ADD overload.
const routinesByPhase = [
  [
    "apply_add_inventory_operation(uuid, uuid, uuid, uuid, text, text, integer, uuid, integer, timestamp with time zone)",
    "apply_add_inventory_operation(uuid, uuid, uuid, uuid, text, text, integer, text, text, text, integer, uuid, integer, timestamp with time zone)",
    "apply_inventory_operation(uuid, uuid, uuid, text, uuid, uuid, uuid, integer, timestamp with time zone, text)",
    "stop_inventory_upload(uuid, jsonb)",
    "get_stopped_inventory_uploads(uuid)",
    "get_household_wine_identity_status(uuid)",
    "manage_household_wine_identity(uuid, text, uuid, text, uuid)",
    "get_wine_maturity(uuid)",
    "get_household_maturity_overview(uuid)",
    "get_household_maturity_overview_page(uuid, uuid, integer)",
    "get_pairing_suggestions(uuid, text, jsonb, text[], text, integer)",
    "review_wine_pairing_projection(uuid, text, text)",
    "request_enrichment_profile_review(uuid, uuid, uuid, text, text, text)",
  ],
  ["get_dinner_pairing_suggestions(uuid, text, jsonb, text[], text, uuid[], integer)"],
  [
    "apply_contextual_inventory_add(uuid, uuid, uuid, uuid, text, text, integer, text, text, text, integer, uuid, integer, timestamp with time zone, jsonb)",
    "deposit_library_document(uuid, text, jsonb)",
    "get_library_link(uuid)",
    "library_deposit_receipts(uuid)",
    "library_session(uuid, text)",
    "search_library_directory(uuid, text, integer, integer, text)",
    "set_library_deposit_aside(uuid, uuid, boolean)",
    "set_library_link(uuid, uuid, text, text, text, boolean, jsonb)",
    "submit_library_attempt(uuid, text, jsonb, uuid, uuid)",
  ],
  ["apply_bottle_movement(jsonb)", "set_bottle_limits(uuid, integer, integer[])"],
]

const currentAdviceRoutines = [
  "clear_wine_maturity_override_checked(uuid, text)",
  "clear_wine_serving_override_checked(uuid, text)",
  "get_wine_override_recovery(uuid)",
  "get_wine_personal_guidance(uuid)",
  "is_current_model_projection(uuid)",
  "reconfirm_wine_override(uuid, text, text)",
  "set_wine_maturity_override_checked(uuid, text, integer, integer, integer, integer, text, text)",
  "set_wine_serving_override_checked(uuid, text, numeric, numeric, integer, integer, text, text)",
  "wine_override_applicable(uuid, text)",
]

const dishRoutines = [
  "get_dinner_pairing_with_origin(uuid, text, jsonb, text[], text, uuid[], integer, uuid)",
  "get_dish_editorial_suggestions(uuid, uuid, uuid[], text[], uuid, integer)",
  "get_pairing_dish_references(uuid)",
  "get_wine_dish_references(uuid)",
]

export function databaseRequirements(migrationFilenames) {
  const migrations = migrationFilenames.map(file => {
    const match = /^(\d{14})_[\w-]+\.sql$/.exec(basename(file))
    if (!match) throw new Error(`Invalid migration filename: ${file}`)
    return match[1]
  }).sort()
  const cut = contracts[migrations.at(-1)]
  if (!cut || cut.count !== migrations.length || new Set(migrations).size !== migrations.length) {
    throw new Error("Unreviewed or incomplete candidate migration set. Verify the isolated upgrade and database contract")
  }
  return {
    migrations,
    phase: cut.phase,
    definitionHash: cut.definitionHash,
    dishDefinitionHash: cut.dishDefinitionHash,
    restrictedDishTables: cut.dishes ? [
      "dish_reference_identities", "dish_reference_aliases", "dish_reference_mappings",
      ...(cut.imports ? ["dish_reference_import_versions", "dish_reference_import_heads", "dish_reference_import_keys",
        "dish_reference_import_entries", "dish_reference_import_aliases", "dish_reference_import_unresolved",
        "dish_reference_import_profile_links", "dish_reference_import_items", "dish_reference_import_item_ownership"] : []),
    ] : [],
    routines: [...routinesByPhase.slice(0, cut.phase + 1).flat(), ...(cut.advice ? currentAdviceRoutines : []), ...(cut.dishes ? dishRoutines : [])],
    workerRoutines: [...workerRoutines, ...(cut.imports ? ["import_reviewed_dish_reference(jsonb)", "list_reviewed_dish_source_items(uuid)"] : [])],
    extensions: {
      pgcrypto: "extensions/1.3",
      unaccent: "extensions/1.1",
      pg_trgm: "extensions/1.6",
      pg_cron: "pg_catalog/1.6.4",
      ...(cut.phase >= 2 ? { pg_jsonschema: "extensions/0.3.3" } : {}),
    },
  }
}

export function databaseIssues(actual, required) {
  const issues = []
  const ledger = actual?.migrations
  if (!Array.isArray(ledger)) {
    issues.push("Missing database migration ledger")
  } else {
    const first = required.migrations.findIndex((id, i) => ledger[i] !== id)
    if (first >= 0 || ledger.length !== required.migrations.length) {
      const index = first >= 0 ? first : required.migrations.length
      issues.push(`Migration mismatch at position ${index + 1}: expected ${required.migrations[index] ?? "end"}, found ${ledger[index] ?? "end"}`)
    }
  }
  for (const [name, value] of Object.entries(required.extensions)) {
    if (actual?.extensions?.[name] !== value) {
      issues.push(`Missing or incompatible PostgreSQL extension ${name} (expected ${value})`)
    }
  }
  const callable = new Set(Array.isArray(actual?.routines) ? actual.routines : [])
  for (const signature of required.routines) {
    if (!callable.has(signature)) issues.push(`Missing or incorrectly granted RPC public.${signature}`)
  }
  const worker = new Set(Array.isArray(actual?.workerRoutines) ? actual.workerRoutines : [])
  for (const signature of required.workerRoutines) {
    if (!worker.has(signature)) issues.push(`Missing or incorrectly granted Worker RPC public.${signature} for service_role`)
  }
  if (required.restrictedDishTables?.length) {
    const acl = actual?.dishReferenceAcl
    const roles = new Set(Array.isArray(acl?.roles) ? acl.roles : [])
    const tables = new Set(Array.isArray(acl?.tables) ? acl.tables : [])
    if (["anon", "authenticated", "service_role", "powersync_role"].some(role => !roles.has(role))
      || required.restrictedDishTables.some(table => !tables.has(table))
      || !Array.isArray(acl?.violations)) {
      issues.push("Could not verify private dish reference table privileges")
    } else if (acl.violations.length) {
      issues.push(`Unexpected private dish reference table privileges: ${JSON.stringify(acl.violations)}`)
    }
  }
  if (required.dishDefinitionHash && actual?.dishDefinitionHash !== required.dishDefinitionHash) {
    issues.push("Dish reference constraints or indexes differ from the reviewed upgrade")
  }
  if (actual?.definitionHash !== required.definitionHash) {
    issues.push("Database definitions or privileges differ from the reviewed upgrade. Compare application functions, triggers, columns, views and policies")
  }
  return issues
}
