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

async function main() {
  if (process.argv.length !== 3) throw new Error('Usage: node scripts/enrichment/import_dish_reference.mjs <reviewed-manifest.json>')
  const manifest = JSON.parse(await readFile(process.argv[2], 'utf8'))
  const result = await importDishReference(manifest, { url: process.env.SUPABASE_URL, serviceKey: process.env.SUPABASE_SERVICE_ROLE_KEY })
  process.stdout.write(`${JSON.stringify(result)}\n`)
}
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main().catch(error => { process.stderr.write(`${error.message}\n`); process.exitCode = 1 })
}
