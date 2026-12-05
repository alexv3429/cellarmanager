import assert from "node:assert/strict"
import { readFile } from "node:fs/promises"
import test from "node:test"

const source = (name) => readFile(new URL(name, import.meta.url), "utf8")
const withoutComments = (sql) => sql.replace(/^\s*--.*$/gmu, "")

test("Gate 5 preflight is a read-only aggregate without household or wine rows", async () => {
  const sql = withoutComments(await source("./gate5_preflight.sql"))
  assert.doesNotMatch(sql, /\b(?:insert|update|delete|alter|drop|create|truncate|grant|revoke|call)\b/iu)
  assert.doesNotMatch(sql, /\b(?:public\.wines|public\.holdings|auth\.users)\b/iu)
  for (const expected of ["applied_recovery_migration", "runtime_enabled", "anon_execute", "service_only_expected"]) {
    assert.ok(sql.includes(expected), `preflight must report ${expected}`)
  }
})

test("Gate 5 emergency rollback is atomic and guarded by both function fingerprints", async () => {
  const sql = withoutComments(await source("./gate5_recovery_function_rollback.sql"))
  assert.match(sql, /\bbegin\s*;/iu)
  assert.match(sql, /\bcommit\s*;/iu)
  assert.match(sql, /97485dab2ea21cae13f01bd10a0f5890/u)
  assert.match(sql, /c1f9892feba8152aa686a64342f4c48f/u)
  assert.match(sql, /raise exception/iu)
  assert.doesNotMatch(sql, /\b(?:insert|update|delete|drop|truncate|grant|revoke)\b/iu)
})
