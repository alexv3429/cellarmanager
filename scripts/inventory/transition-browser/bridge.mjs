import { spawnSync } from "node:child_process"

const prefix = "cb8a0000-5527-4e00-b203-"
const ref = n => prefix + String(n).padStart(12, "0")
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i
const timestamp = /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z$/

// Only the randomly named local fixture container is accepted. No URL,
// credentials or database name are supplied by the browser.
export function transitionBridge(container) {
  if (!/^supabase_db_cm_transition_[a-f0-9]{12}$/.test(container)) throw new Error("Invalid synthetic container")
  const attempts = new Map()
  let streamFixture = null
  let checkpointRequests = 0
  let waitingStreams = []
  const flushStreams = () => { const send = waitingStreams; waitingStreams = []; for (const fn of send) fn() }
  const query = sql => {
    const result = spawnSync("docker", ["exec", "-i", container, "psql", "-X", "-qAt", "-v", "ON_ERROR_STOP=1", "-U", "postgres", "-d", "postgres", "-f", "-"], {
      input: `begin; set local role authenticated; set local request.jwt.claim.sub='${ref(1)}'; ${sql}; commit;`,
      encoding: "utf8", timeout: 20000,
    })
    if (result.status !== 0) throw new Error(`Local test query failed: ${result.stderr}`)
    return JSON.parse(result.stdout.trim())
  }
  const state = (wine, id) => query(`select jsonb_build_object(
    'holding',(select to_jsonb(h) from public.holdings h where h.household_id='${ref(10)}' and h.wine_id='${wine}' and h.location_id='${ref(30)}'),
    'quantity',(select quantity from public.holdings where household_id='${ref(10)}' and wine_id='${wine}' and location_id='${ref(30)}'),
    'held',(select held_quantity from public.holdings where household_id='${ref(10)}' and wine_id='${wine}' and location_id='${ref(30)}'),
    'receipts',(select count(*) from public.inventory_operations where household_id='${ref(10)}' and id='${id}'),
    'receipt',(select to_jsonb(o) from public.inventory_operations o where household_id='${ref(10)}' and id='${id}'))`)

  return {
    name: "synthetic-transition-bridge",
    configureServer(server) {
      server.middlewares.use('/write-checkpoint2.json', (req, res) => {
        if (req.method !== 'GET' || !streamFixture) { res.statusCode = 400; res.end(); return }
        checkpointRequests++
        res.setHeader('content-type', 'application/json')
        res.end(JSON.stringify({ data: { write_checkpoint: '2' } }))
        flushStreams()
      })
      server.middlewares.use('/sync/stream', (req, res) => {
        if (req.method !== 'POST' || !streamFixture) { res.statusCode = 400; res.end(); return }
        const { holding, receipt } = streamFixture
        const payload = row => JSON.stringify(Object.fromEntries(Object.entries(row).map(([k, v]) => [k, v !== null && typeof v === 'object' ? JSON.stringify(v) : v])))
        const lines = [
          { checkpoint: { last_op_id: '2', write_checkpoint: '2', buckets: [{ bucket: 'synthetic', checksum: 0, count: 2 }] } },
          { data: { bucket: 'synthetic', data: [
            { op_id: '1', op: 'PUT', object_type: 'holdings', object_id: holding.id, checksum: 0, data: payload(holding) },
            { op_id: '2', op: 'PUT', object_type: 'inventory_operations', object_id: receipt.id, checksum: 0, data: payload(receipt) },
          ] } },
          { checkpoint_complete: { last_op_id: '2' } },
        ]
        res.writeHead(200, { 'content-type': 'application/x-ndjson' })
        res.flushHeaders()
        const send = () => res.write(lines.map(line => JSON.stringify(line)).join('\n') + '\n')
        if (checkpointRequests > 0) send(); else waitingStreams.push(send)
        req.on('close', () => res.end())
      })
      server.middlewares.use("/__transition", async (req, res) => {
        res.setHeader("content-type", "application/json")
        try {
          if (req.method !== "POST") throw new Error("POST required")
          let text = ""
          for await (const chunk of req) {
            text += chunk
            if (text.length > 16384) throw new Error("Request too large")
          }
          const input = JSON.parse(text)
          const { action, wine, id } = input
          if (![ref(41), ref(43)].includes(wine) || !uuid.test(id)) throw new Error("Invalid synthetic fixture")
          if (action === "reserve") {
            if (wine !== ref(43)) throw new Error("Unexpected reservation target")
            const request = { id, user_id: ref(1), household_id: ref(10), device_id: ref(11), operation_type: "HOLD",
              wine_id: wine, source_location_id: ref(30), destination_location_id: null, quantity: 1,
              created_at_client: "2026-03-17T17:25:00.000Z", movement: { source_revision: 1 }, remove_reason: null }
            const result = query(`select jsonb_agg(to_jsonb(o)) from public.apply_bottle_movement('${JSON.stringify(request)}'::jsonb) o`)
            res.end(JSON.stringify(result)); return
          }
          if (action === "state") {
            if (streamFixture?.receipt?.id !== id) checkpointRequests = 0
            streamFixture = state(wine, id)
            res.end(JSON.stringify({ ...streamFixture, checkpointRequests, attempts: attempts.get(id) ?? [] })); return
          }
          if (action !== "rpc" || input.name !== "apply_inventory_operation") throw new Error("Unexpected test request")
          const a = input.args
          if (a.p_operation_id !== id || a.p_household_id !== ref(10) || a.p_device_id !== ref(11) ||
              a.p_wine_id !== wine || a.p_source_location_id !== ref(30) || a.p_destination_location_id !== null ||
              a.p_operation_type !== "REMOVE" || a.p_quantity !== 1 || a.p_remove_reason !== "DRANK" ||
              !timestamp.test(a.p_created_at_client)) throw new Error("Unexpected inventory payload")
          const result = query(`select jsonb_agg(to_jsonb(o)) from public.apply_inventory_operation(
            '${id}'::uuid,'${ref(10)}'::uuid,'${ref(11)}'::uuid,'REMOVE','${wine}'::uuid,
            '${ref(30)}'::uuid,null,1,'${a.p_created_at_client}'::timestamptz,'DRANK') o`)
          const history = attempts.get(id) ?? []
          history.push({ args: a, result })
          attempts.set(id, history)
          // The database committed; the first response is intentionally lost.
          if (history.length === 1) { res.end(JSON.stringify({ lost: true })); return }
          res.end(JSON.stringify({ data: result, error: null }))
        } catch (error) {
          res.statusCode = 500
          res.end(JSON.stringify({ error: String(error) }))
        }
      })
    },
  }
}
