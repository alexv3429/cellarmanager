#!/usr/bin/env node
import { readFile } from 'node:fs/promises'
import { pathToFileURL } from 'node:url'
import { validateDishReference } from './dish_reference_manifest.mjs'

// Only a service operator can publish an already reviewed reference. The
// manifest is data; do not store credentials alongside it or in the repository.
export async function importDishReference(manifest, { url, serviceKey, fetchImpl = fetch }) {
  const validated = validateDishReference(manifest)
  if (!url || !serviceKey) throw new Error('Set SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY')
  const endpoint = new URL(url)
  if (endpoint.protocol !== 'https:' && !(endpoint.protocol === 'http:' && ['localhost', '127.0.0.1', '::1'].includes(endpoint.hostname))) {
    throw new Error('Supabase URL must use HTTPS except on an isolated local instance')
  }
  endpoint.pathname = `${endpoint.pathname.replace(/\/$/u, '')}/rest/v1/rpc/import_reviewed_dish_reference`
  endpoint.search = ''
  endpoint.hash = ''
  const response = await fetchImpl(endpoint, {
    method: 'POST', headers: { apikey: serviceKey, Authorization: `Bearer ${serviceKey}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ p_manifest: validated }), signal: AbortSignal.timeout(60000),
  })
  const result = await response.json().catch(() => null)
  if (!response.ok) throw new Error(`Reference import rejected (HTTP ${response.status}): ${result?.message ?? 'unknown error'}`)
  if (!result || result.reference !== validated.reference || result.version !== validated.version || !['imported','already_imported'].includes(result.status)) {
    throw new Error('Reference import returned an unexpected result')
  }
  return result
}

export async function listDishSourceItems(householdId, { url, serviceKey, fetchImpl = fetch }) {
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/iu.test(householdId ?? '')) throw new Error('Invalid household ID')
  if (!url || !serviceKey) throw new Error('Set SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY')
  const endpoint = new URL(url)
  if (endpoint.protocol !== 'https:' && !(endpoint.protocol === 'http:' && ['localhost', '127.0.0.1', '::1'].includes(endpoint.hostname))) throw new Error('Supabase URL must use HTTPS except on an isolated local instance')
  endpoint.pathname = `${endpoint.pathname.replace(/\/$/u, '')}/rest/v1/rpc/list_reviewed_dish_source_items`
  endpoint.search = ''; endpoint.hash = ''
  const response = await fetchImpl(endpoint, {
    method:'POST', headers:{ apikey:serviceKey, Authorization:`Bearer ${serviceKey}`, 'Content-Type':'application/json' },
    body:JSON.stringify({p_household_id:householdId}), signal:AbortSignal.timeout(60000),
  })
  const result = await response.json().catch(() => null)
  if (!response.ok || !Array.isArray(result)) throw new Error(`Source item listing rejected (HTTP ${response.status})`)
  return result
}

async function main() {
  const credentials = { url: process.env.SUPABASE_URL, serviceKey: process.env.SUPABASE_SERVICE_ROLE_KEY }
  let result
  if (process.argv.length === 4 && process.argv[2] === '--list') result = await listDishSourceItems(process.argv[3], credentials)
  else if (process.argv.length === 3) result = await importDishReference(JSON.parse(await readFile(process.argv[2], 'utf8')), credentials)
  else throw new Error('Usage: node scripts/enrichment/import_dish_reference.mjs <reviewed-manifest.json> | --list <household-uuid>')
  process.stdout.write(`${JSON.stringify(result)}\n`)
}
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main().catch(error => { process.stderr.write(`${error.message}\n`); process.exitCode = 1 })
}
