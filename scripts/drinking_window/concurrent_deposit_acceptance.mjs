import assert from "node:assert/strict"
import { randomUUID } from "node:crypto"
import { readFile } from "node:fs/promises"
import { createLocalDatabase } from "../inventory/local_database.mjs"

assert.equal(process.argv.length, 2, "Deposit acceptance takes no arguments or database targets")
const db = await createLocalDatabase()
const household = randomUUID()
const member = randomUUID()
const place = {
  format: "cellarmanager.place_profile", profile_kind: "region", language: "fr",
  schema_version: "1.0.0", dataset_version: "1.0.0", generated_on: "2025-03-03",
  status: "draft_for_curator_review", place: { name: "Arches du Midi", country_code: "FR", source_ids: ["atlas"] },
  ageing_groups: [], facts: [{ kind: "history", text: "Les terrasses ont été restaurées en 1930.", source_ids: ["atlas"] }],
  sources: [{ id: "atlas", title: "Atlas des Arches", url: "https://example.invalid/arches", checked_on: "2025-03-02",
    reuse: { status: "rights_not_reviewed", store_raw_content: false, pointer_candidate_only: true } }],
}
const checked = '{"atlas":"https://example.invalid/arches"}'
const json = (input) => `'${JSON.stringify(input).replaceAll("'", "''")}'::jsonb`
const barrier = (doc) => db.query(`SELECT substr(private.library_document_hash(${json(doc)}),1,32)::uuid`)
const deposit = (doc, filename) => `BEGIN; SET LOCAL ROLE authenticated;
  SET LOCAL request.jwt.claim.sub = '${member}';
  SELECT jsonb_build_object('pid',pg_backend_pid(),'receipt',
    public.deposit_library_document('${household}', '${filename}', ${json(doc)})); COMMIT;`
const authorize = (doc) => `SELECT private.allow_library_document(${json(doc)},'${household}',
  array['identity','fact'],'${checked}','Isolated synthetic policy');`
const reverse = (doc) => Object.fromEntries(Object.entries(doc).reverse())
const concurrent = async (doc, actions) => {
  const results = await db.concurrently(await barrier(doc), actions)
  return results.map((response) => {
    if (response.status === "rejected") throw response.reason
    return response.value
  })
}

try {
  const document = async (path) => JSON.parse(await readFile(new URL("../../docs/" + path, import.meta.url), "utf8"))
  for (const name of ["producer_exchange_v1", "producer_exchange_v1_2", "place_exchange_v1"]) {
    const schema = await document("schemas/" + name + ".schema.json")
    const envelope = { format: schema.properties.format.const, schema_version: schema.properties.schema_version.const }
    const contract = await db.query(`SELECT private.library_exchange_schema(${json(envelope)})`)
    assert.deepEqual(JSON.parse(contract), schema, name + " drifted between web and PostgreSQL")
  }
  const example = await document("examples/producer-research-1.2.json")
  assert.equal(await db.query(`SELECT private.library_document_error(${json(example)}) IS NULL`), "t")
  console.log("PASS: the three document contracts match and PostgreSQL accepts the 1.2 author example.")

  await db.query(`BEGIN;
    INSERT INTO auth.users(id,email) VALUES ('${member}', '${member}@example.test');
    INSERT INTO public.households(id,name) VALUES ('${household}', 'Document receipts');
    INSERT INTO public.household_members(household_id,user_id,role) VALUES ('${household}', '${member}', 'owner');
    ${authorize(place)}
    COMMIT;`)
  const pair = (await concurrent(place, [deposit(place, "original.json"), deposit(reverse(place), "renamed.json")]))
    .map((x) => JSON.parse(x))
  assert.notEqual(pair[0].pid, pair[1].pid)
  assert.equal(pair[0].receipt.id, pair[1].receipt.id)
  assert.equal(pair[0].receipt.status, "shared")
  assert.equal(pair[1].receipt.shared_count, 2)
  assert.equal(await db.query("SELECT count(*) FROM private.library_deposits"), "1")
  assert.equal(await db.query("SELECT count(*) FROM private.library_claims"), "2")
  console.log("PASS: simultaneous renamed and reordered deposits return the same admitted receipt.")

  const update = { ...place, dataset_version: "1.1.0",
    facts: [{ ...place.facts[0], text: "Un deuxième secteur est planté en 1934." }] }
  await concurrent(update, [deposit(update, "revision.json"), authorize(update)])
  const retry = JSON.parse(await db.query(deposit(update, "retry.json")))
  assert.equal(retry.receipt.status, "shared")
  assert.equal(await db.query("SELECT count(*) FROM private.library_documents"), "2")
  assert.equal(await db.query("SELECT count(*) FROM private.library_deposits"), "2")
  assert.equal(await db.query(`SELECT count(*) FROM private.library_admitted_claims('${household}')`), "3")
  assert.equal(await db.query("SELECT count(*) FROM public.inventory_operations"), "0")
  console.log("PASS: racing authorization and upload converge, retaining both facts without any inventory event.")

  const channel = [{ kind: "region", name: "Arches du Midi", country: "FR", schema: "1.0.0",
    title: "Atlas des Arches", url: "https://example.invalid/arches" }]
  const rule = await db.query(`SELECT private.register_library_editor_rule(
    '${household}', '${member}', ${json(channel)}, array['identity','fact'], array[]::text[],
    'Isolated atlas delegate', 'Isolated editorial clearance', now()+interval '1 day')`)
  // Neither the revision nor its digest existed when the channel was registered.
  const fresh = { ...place, dataset_version: "1.2.0",
    facts: [{ ...place.facts[0], text: "La première récolte collective date de 1937." }] }
  const batch = await concurrent(fresh, [deposit(fresh, "new.json"), deposit(reverse(fresh), "copy.json")])
  const [first, second] = batch.map((x) => JSON.parse(x).receipt)
  assert.equal(first.id, second.id)
  assert.equal(first.status, "shared")
  assert.equal(await db.query(`SELECT count(*) FROM private.library_document_grants WHERE rule_id='${rule}'`), "1")
  assert.equal(await db.query(`SELECT count(*) FROM private.library_admitted_claims('${household}')`), "4")
  await db.query(`SELECT private.revoke_library_editor_rule('${rule}','End of test')`)
  assert.equal(await db.query(`SELECT count(*) FROM private.library_admitted_claims('${household}')`), "3")
  assert.equal(JSON.parse(await db.query(deposit(fresh, "again.json"))).receipt.status, "private")
  console.log("PASS: one fresh editorial decision under concurrent retries. Withdrawal preserves independent grants.")
} finally {
  await db.close()
}
