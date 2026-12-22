import { PowerSyncDatabase, WASQLiteVFS } from '@powersync/web'
import { AppSchema as oldSchema } from './phase2'
import { AppSchema as newSchema } from './phase3'

const out=document.querySelector('#result')!
const results:string[]=[]
const assert=(condition:unknown, label:string) => { if (!condition) throw new Error(label); results.push('PASS '+label) }
const filename='synthetic-transition-'+crypto.randomUUID()+'.db'
const make=(schema:any) => new PowerSyncDatabase({ schema, database: { dbFilename: filename, vfs: WASQLiteVFS.OPFSCoopSyncVFS } })
let db:PowerSyncDatabase | undefined
try {
  db=make(oldSchema); await db.init()
  await db.execute(`insert into inventory_operations(id,household_id,user_id,device_id,operation_type,wine_id,source_location_id,quantity,status,created_at_client) values(?,?,?,?,?,?,?,?,?,?)`,
    ['synthetic-op-0001','household','person','device','REMOVE','wine','rack',1,'PENDING','2026-01-01T00:00:00Z'])
  let tx=await db.getNextCrudTransaction()
  assert(tx?.crud.some(x=>x.id==='synthetic-op-0001'), 'Phase 2 local queue stores the original operation ID')
  await db.close(); db=undefined
  db=make(newSchema); await db.init()
  const rows=await db.getAll<any>('select id, status, movement from inventory_operations where id = ?', ['synthetic-op-0001'])
  assert(rows.length===1 && rows[0].status==='PENDING' && rows[0].movement===null, 'Phase 3 restart preserves the old pending row')
  tx=await db.getNextCrudTransaction()
  assert(tx?.crud.some(x=>x.id==='synthetic-op-0001'), 'Phase 3 restart preserves the same queued operation ID')
  const tables=await db.getAll<any>("select name from sqlite_master where name = 'bottle_allocations'")
  assert(tables.length===1, 'Phase 3 schema creates the allocation view')
  await db.close();db=undefined
  out.textContent=results.join('\n')
} catch (error) { out.textContent=results.join('\n')+'\nFAIL '+String(error); if(db) await db.close() }
