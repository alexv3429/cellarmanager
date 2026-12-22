import { execFileSync, spawn } from 'node:child_process'
import { randomBytes } from 'node:crypto'
import { copyFileSync, cpSync, mkdirSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { dirname, join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = fileURLToPath(new URL('../../../', import.meta.url))
const source = resolve(root, 'scripts/inventory/transition-browser')
const dir = mkdtempSync(join(tmpdir(), 'cellarmanager-client-transition-'))
const project = `cm_transition_${randomBytes(6).toString('hex')}`
const container = `supabase_db_${project}`
const cli = join(root, 'node_modules/.bin/supabase')
const gitRevision = '755b2727939ba1674c4f877b717c2277198ebb1e'
const copy = (from, to) => { mkdirSync(dirname(join(dir, to)), { recursive: true }); copyFileSync(join(root, from), join(dir, to)) }
const old = (from, to) => { mkdirSync(dirname(join(dir, to)), { recursive: true }); writeFileSync(join(dir, to), execFileSync('git', ['show', `${gitRevision}:${from}`], { cwd: root })) }
let started = false
let child
function cleanup() {
  if (started) {
    try { execFileSync(cli, ['stop', '--workdir', dir, '--no-backup'], { stdio: 'ignore' }) } catch { console.error(`Remove disposable local project manually: ${project}`) }
  }
  rmSync(dir, { recursive: true, force: true })
}
try {
  const dockerHost = execFileSync('docker', ['context', 'inspect', '--format', '{{.Endpoints.docker.Host}}'], { encoding: 'utf8' }).trim()
  if (!dockerHost.startsWith('unix://') || (process.env.DOCKER_HOST && !process.env.DOCKER_HOST.startsWith('unix://'))) throw new Error('A local Docker socket is required')
  mkdirSync(join(dir, 'supabase'))
  cpSync(join(root, 'supabase/migrations'), join(dir, 'supabase/migrations'), { recursive: true })
  copyFileSync(join(root, 'supabase/seed.sql'), join(dir, 'supabase/seed.sql'))
  let config = readFileSync(join(root, 'supabase/config.toml'), 'utf8').split('# Hosted production overrides')[0]
  if (!/^cm_transition_[a-f0-9]{12}$/.test(project)) throw new Error('Invalid local project ID')
  for (const [a, b] of [[54320,60640],[54321,60641],[54322,60642],[54323,60643],[54324,60644],[54327,60647],[54329,60649],[8083,60638]]) config = config.replaceAll(String(a), String(b))
  config = config.replace(/project_id\s*=\s*"[^"]+"/, `project_id = "${project}"`)
  if (!config.includes(`project_id = "${project}"`) || config.includes('[remotes.')) throw new Error('Unsafe local configuration')
  writeFileSync(join(dir, 'supabase/config.toml'), config)
  started = true
  execFileSync(cli, ['db', 'start', '--workdir', dir], { stdio: 'inherit' })
  execFileSync('docker', ['exec', '-i', container, 'psql', '-X', '-q', '-v', 'ON_ERROR_STOP=1', '-U', 'postgres', '-d', 'postgres'], { input: readFileSync(join(root, 'scripts/inventory/populated_fixture.sql')), stdio: ['pipe', 'inherit', 'inherit'] })
  for (const name of ['index.html', 'main.ts', 'bridge.mjs']) copyFileSync(join(source, name), join(dir, name))
  old('apps/web/src/data/powersync/AppSchema.ts', 'phase2/schema.ts')
  old('apps/web/src/data/powersync/inventoryOperations.ts', 'phase2/data/powersync/inventoryOperations.ts')
  old('apps/web/src/data/wineCatalog.ts', 'phase2/data/wineCatalog.ts')
  old('apps/web/src/data/searchFilters.ts', 'phase2/data/searchFilters.ts')
  writeFileSync(join(dir, 'phase2/data/powersync/database.ts'), 'export const powerSyncDatabase = {} as any\n')
  copy('apps/web/src/data/powersync/AppSchema.ts', 'phase3/schema.ts')
  copy('apps/web/src/data/powersync/PowerSyncConnector.ts', 'phase3/data/powersync/PowerSyncConnector.ts')
  copy('apps/web/src/data/inventoryRecovery.ts', 'phase3/data/inventoryRecovery.ts')
  copy('apps/web/src/data/inventoryProjection.ts', 'phase3/data/inventoryProjection.ts')
  writeFileSync(join(dir, 'phase3/data/env.ts'), "export const environment = { powerSyncUrl: 'http://127.0.0.1' }\n")
  writeFileSync(join(dir, 'phase3/data/supabase.ts'), `export const supabase = { async rpc(name: string, args: any) { const response = await fetch('/__transition', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ action: 'rpc', name, args, wine: args.p_wine_id, id: args.p_operation_id }) }); if (!response.ok) throw new Error(await response.text()); const result = await response.json(); if (result.lost) throw new Error('Simulated lost committed response'); return result } }\n`)
  writeFileSync(join(dir, 'vite.config.mjs'), `import { defineConfig } from 'vite'; import { transitionBridge } from './bridge.mjs'; export default defineConfig({ plugins: [transitionBridge('${container}')] })\n`)
  symlinkSync(join(root, 'node_modules'), join(dir, 'node_modules'))
  console.log('Open http://127.0.0.1:61713/ in Chromium; Ctrl-C removes the disposable database. No hosted service is used.')
  child = spawn(join(root, 'node_modules/.bin/vite'), ['--host', '127.0.0.1', '--port', '61713', '--strictPort'], { cwd: dir, stdio: 'inherit' })
  process.on('SIGINT', () => child.kill('SIGINT'))
  process.on('SIGTERM', () => child.kill('SIGTERM'))
  child.on('exit', code => { cleanup(); process.exitCode = code ?? 0 })
} catch (error) { cleanup(); throw error }
