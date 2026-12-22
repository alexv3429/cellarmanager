import { PowerSyncDatabase, WASQLiteVFS } from '@powersync/web'
import { AppSchema as oldSchema } from './phase2/schema'
import { AppSchema as newSchema } from './phase3/schema'
import { createInventoryOperationQueue } from './phase2/data/powersync/inventoryOperations'
import { PowerSyncConnector } from './phase3/data/powersync/PowerSyncConnector'
import { matchesReviewedInventoryRequest } from './phase3/data/inventoryRecovery'

const output = document.querySelector('#result')!
const results: string[] = []
const assert = (condition: unknown, label: string) => { if (!condition) throw new Error(label); results.push(`PASS ${label}`) }
const same = (a: unknown, b: unknown) => JSON.stringify(a) === JSON.stringify(b)
const snapshot = (entry: any) => entry && ({ id: entry.id, table: entry.table, op: entry.op, opData: entry.opData })
const ref = (n: number) => `cb8a0000-5527-4e00-b203-${String(n).padStart(12, '0')}`
const post = async (value: object) => { const r = await fetch('/__transition', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(value) }); if (!r.ok) throw new Error(await r.text()); return r.json() }
let db: PowerSyncDatabase | undefined
async function run(wine: string, conflict: boolean) {
  const filename = `transition-${crypto.randomUUID()}.db`
  const make = (schema: any) => new PowerSyncDatabase({ schema, database: { dbFilename: filename, vfs: WASQLiteVFS.OPFSCoopSyncVFS } })
  db = make(oldSchema); await db.init()
  const queue = createInventoryOperationQueue({
    getRole: async () => 'owner', isDeviceActive: async () => true,
    execute: (sql, params) => db!.execute(sql, params),
    createOperationId: () => crypto.randomUUID(), now: () => new Date('2026-03-17T17:26:00Z'),
  })
  const id = await queue.queueRemove({ householdId: ref(10), userId: ref(1), deviceId: ref(11), wineId: wine, sourceLocationId: ref(30), quantity: 1, removeReason: 'DRANK' })
  const queued = await db.getNextCrudTransaction()
  const original = snapshot(queued?.crud[0])
  assert(/^[0-9a-f]{8}-[0-9a-f-]{27}$/.test(id) && original?.id === id && original.opData.remove_reason === 'DRANK', `${conflict ? 'conflict' : 'success'}: Phase 2 queue creates a valid complete removal`)
  await db.close(); db = undefined
  db = make(newSchema); await db.init()
  let transaction = await db.getNextCrudTransaction()
  assert(same(original, snapshot(transaction?.crud[0])), 'Phase 3 reopening preserves the complete queued request')
  if (conflict) {
    const reservation = await post({ action: 'reserve', wine, id: crypto.randomUUID() })
    assert(reservation?.[0]?.operation_status === 'ACCEPTED', 'Intervening reservation is accepted by the database')
  }
  const connector = new PowerSyncConnector()
  let lost = false
  try { await connector.uploadData(db) } catch { lost = true }
  let state = await post({ action: 'state', wine, id })
  assert(lost, `The first committed response is lost (attempts=${state.attempts.length}, receipt=${state.receipt?.status ?? 'none'})`)
  assert(Number(state.receipts) === 1 && state.receipt?.status === (conflict ? 'REJECTED' : 'ACCEPTED'), 'Exactly one authoritative receipt has the expected outcome')
  assert(Number(state.quantity) === 1 && Number(state.held) === (conflict ? 1 : 0), 'Authoritative stock reflects one debit or no invalid debit')
  transaction = await db.getNextCrudTransaction()
  assert(same(original, snapshot(transaction?.crud[0])), 'Lost response preserves the complete original request')
  await db.close(); db = undefined
  db = make(newSchema); await db.init()
  assert(same(original, snapshot((await db.getNextCrudTransaction())?.crud[0])), 'Restart retains the original request before retry')
  await connector.uploadData(db)
  state = await post({ action: 'state', wine, id })
  assert(state.attempts.length === 2 && same(state.attempts[0], state.attempts[1]), 'Retry uses the identical payload and receives the same result')
  assert(Number(state.receipts) === 1 && Number(state.quantity) === 1 && Number(state.held) === (conflict ? 1 : 0), 'Retry creates no duplicate receipt or stock debit')
  assert(await db.getNextCrudTransaction() === null, 'Confirmed request leaves the outbound queue')
  // The local stream represents only the database rows returned by the test bridge.
  // It exercises the SDK checkpoint and download path, not a hosted PowerSync deployment.
  await db.connect({ fetchCredentials: async () => ({ endpoint: location.origin, token: 'synthetic' }), uploadData: async () => {} })
  await Promise.race([db.waitForFirstSync(), new Promise((_, reject) => setTimeout(() => reject(new Error('Synthetic stream checkpoint timed out')), 15000))])
  const syncedHolding = await db.getOptional<any>('select quantity, held_quantity, revision from holdings where id = ?', [state.holding.id])
  const syncedReceipt = await db.getOptional<any>('select status, received_at_server from inventory_operations where id = ?', [id])
  assert(syncedHolding?.quantity === state.quantity && syncedHolding?.held_quantity === state.held && syncedHolding?.revision === state.holding.revision && syncedReceipt?.status === state.receipt.status && !!syncedReceipt?.received_at_server && !db.currentStatus.downloadError && !db.currentStatus.uploadError, 'A complete SDK checkpoint converges the local holding and operation to the server')
  assert((await post({ action: 'state', wine, id })).checkpointRequests > 0, 'SDK obtains a bounded write checkpoint before applying the stream')
  await db.disconnect()
  if (conflict) {
    const receipt = await db.getOptional<any>('select * from inventory_upload_receipts where id = ?', [id])
    assert(receipt?.status === 'REJECTED' && matchesReviewedInventoryRequest(receipt.request, id, original.opData), 'Refusal retains the complete original request')
  }
  await db.close(); db = undefined
  db = make(newSchema); await db.init()
  assert(await db.getNextCrudTransaction() === null, 'Queue remains settled after reopening')
  const reopenedHolding = await db.getOptional<any>('select quantity, held_quantity, revision from holdings where id = ?', [state.holding.id])
  const reopenedOperation = await db.getOptional<any>('select status, received_at_server from inventory_operations where id = ?', [id])
  assert(reopenedHolding?.quantity === state.quantity && reopenedHolding?.held_quantity === state.held && reopenedHolding?.revision === state.holding.revision && reopenedOperation?.status === state.receipt.status && !!reopenedOperation?.received_at_server, 'Downloaded stock and operation remain converged after reopening')
  if (conflict) assert((await db.getOptional<any>('select status from inventory_upload_receipts where id = ?', [id]))?.status === 'REJECTED', 'Refusal survives reopening')
  state = await post({ action: 'state', wine, id })
  assert(Number(state.receipts) === 1 && Number(state.quantity) === 1, 'Server receipt and stock remain stable after reopening')
  await db.close(); db = undefined
}
try {
  await run(ref(41), false)
  await run(ref(43), true)
  output.textContent = results.join('\n')
  ;(window as any).__transitionResult = { ok: true, results }
} catch (error) {
  output.textContent = `${results.join('\n')}\nFAIL ${String(error)}`
  ;(window as any).__transitionResult = { ok: false, results, error: String(error) }
  if (db) await db.close()
}
