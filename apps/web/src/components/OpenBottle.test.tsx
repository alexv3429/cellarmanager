// @vitest-environment jsdom
import { DatabaseSync, type SQLInputValue } from "node:sqlite"
import { act } from "react"
import { createRoot } from "react-dom/client"
import { afterEach, beforeEach, expect, it, vi } from "vitest"
import { AppSchema } from "../data/powersync/AppSchema"
import { DinnerProvider } from "./DinnerProvider"
import { useDinner } from "./DinnerContext"
import { OpenBottle } from "./OpenBottle"
import { useCellarStock } from "./useCellarStock"

// Exercise the real read, projection and write SQL. Only the PowerSync adapter
// is replaced. A render below represents the notification of a SQLite change.
let db: DatabaseSync
let target: HTMLElement
let root: ReturnType<typeof createRoot>
const { showModal, close } = HTMLDialogElement.prototype
vi.mock("@powersync/react", () => ({
  useQuery: (sql: string, args: SQLInputValue[]) => ({ data: db.prepare(sql).all(...args) }),
}))
vi.mock("../data/powersync/database", () => ({
  powerSyncDatabase: {
    getOptional: async (sql: string, args: SQLInputValue[]) => db.prepare(sql).get(...args),
    writeTransaction: async (body: (tx: object) => Promise<void>) => {
      db.exec("begin immediate")
      try {
        await body({
          getOptional: async (sql: string, args: SQLInputValue[]) => db.prepare(sql).get(...args),
          execute: async (sql: string, args: SQLInputValue[]) => db.prepare(sql).run(...args),
        })
        db.exec("commit")
      } catch (error) {
        db.exec("rollback")
        throw error
      }
    },
  },
}))

function Positions() {
  const { holdings, locationsById } = useCellarStock("home", true)
  const { cellarIds, setCellarIds, setBrowse, lastOpening } = useDinner()
  return <>
    <button id="filter" onClick={() => setCellarIds(["north"])}>{cellarIds.join()}</button>
    <button id="browse" onClick={() => setBrowse((current) => ({ ...current, locationId: "a" }))}>A2</button>
    <span id="last">{lastOpening && lastOpening.wineId + " " + lastOpening.status}</span>
    {holdings.map((holding) => {
      const location = locationsById.get(holding.location_id)
      if (!location || (cellarIds.length && !cellarIds.includes(location.cellar_id))) return null
      return <div key={holding.id} id={holding.id}>
        <OpenBottle holding={holding} location={location} place={location.cellar_name + " / " + location.code}
          deviceId="phone" userId="author" />
      </div>
    })}
  </>
}

const render = (household = "home", user = "author", owner = true) => act(async () => root.render(
  <DinnerProvider householdId={household} userId={user} canManageInventory={owner}>
    {household === "home" && user === "author" && owner && <Positions />}
  </DinnerProvider>,
))
async function click(selector: string) {
  const button = document.querySelector<HTMLButtonElement>(selector)
  expect(button, selector).toBeTruthy()
  await act(async () => button!.click())
}
const confirm = () => click("dialog .dinner-open")
async function open(position: string) {
  await click("#" + position + " .dinner-open")
  await confirm()
}
function answer(wine: string, status: string) {
  db.prepare("update inventory_operations set status = ? where wine_id = ? and operation_type = 'REMOVE'").run(status, wine)
  if (status === "ACCEPTED") db.prepare("update holdings set quantity = 0 where id = ?").run(wine)
}
const alert = () => target.querySelector('[role="alert"]')?.textContent
const status = () => target.querySelector('[role="status"]')?.textContent
const dismiss = () => click(".opening-receipt button")
const last = () => target.querySelector("#last")?.textContent
const removals = () => db.prepare("select id from inventory_operations where operation_type = 'REMOVE'").all()

beforeEach(() => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  HTMLDialogElement.prototype.showModal = function () { this.open = true }
  HTMLDialogElement.prototype.close = function () { this.open = false }
  target = document.createElement("div")
  document.body.appendChild(target)
  root = createRoot(target)
  db = new DatabaseSync(":memory:")
  for (const table of AppSchema.tables) {
    const columns = table.columns.map((column) => column.name + " " + column.type)
    db.exec("create table " + table.name + " (id text primary key, " + columns.join(", ") + ")")
  }
  db.exec(`
    insert into household_members (id,household_id,user_id,role) values
      ('1','home','author','owner'),('2','home','other','owner'),('3','away','author','owner');
    insert into devices (id,household_id,user_id) values ('phone','home','author');
    insert into wines (id,household_id,producer,cuvee,vintage,color,format_ml) values
      ('first','home','Hill','Brook',2020,'red',750),('second','home','Hill','Moon',2022,'white',750);
    insert into cellars (id,household_id,name,is_active) values
      ('north','home','Garden',1),('south','home','Terrace',1),('hidden','home','Closed',0);
    insert into locations (id,household_id,cellar_id,code) values
      ('a','home','north','A2'),('b','home','north','B4'),('c','home','south','C3'),('d','home','hidden','D1');
    insert into holdings (id,household_id,wine_id,location_id,quantity,revision) values
      ('first','home','first','a',1,3),('second','home','second','b',1,3),
      ('third','home','first','c',3,2),('fourth','home','first','d',9,1);
  `)
})
afterEach(async () => {
  await act(async () => root.unmount())
  target.remove()
  db.close()
  localStorage.clear()
  HTMLDialogElement.prototype.showModal = showModal
  HTMLDialogElement.prototype.close = close
  vi.unstubAllGlobals()
})

it.each([
  ["vintage", "update wines set vintage=2022", "2022"],
  ["format", "update wines set format_ml=1500", "150 cl"],
  ["color", "update wines set color='white'", "white"],
  ["cellar", "update cellars set name='Attic'", "Attic / A2"],
  ["code", "update locations set code='F9'", "Garden / F9"],
] as const)("replaces an obsolete %s before allowing a fresh confirmation", async (_, edit, label) => {
  await render()
  await click("#first .dinner-open")
  expect(document.querySelector("dialog")?.textContent).toContain("2020")
  db.exec(edit)
  await render()
  expect(document.querySelector("dialog")?.textContent?.toLowerCase()).toContain(label.toLowerCase())
  expect(document.querySelector('dialog [role="alert"]')).toBeTruthy()
  await confirm()
  expect(removals()).toHaveLength(0)
  await confirm()
  expect(removals()).toHaveLength(1)
})

it("blocks an already open confirmation and excludes an unverified position from remaining bottles", async () => {
  await render()
  await click("#third .dinner-open")
  const request = db.prepare(`insert into inventory_operations
    (id,household_id,user_id,device_id,wine_id,source_location_id,operation_type,quantity,remove_reason,status,created_at_client)
    values ('waiting','home','author','phone','first','c','REMOVE',3,'GIFTED','PENDING','2027-05-01') returning *`).get()
  db.prepare(`insert into inventory_upload_receipts (id,household_id,user_id,device_id,status,error_code,request)
    values ('waiting','home','author','phone','REJECTED','INSUFFICIENT_STOCK',?)`).run(JSON.stringify(request))
  await render()
  expect(document.querySelector<HTMLButtonElement>("dialog .dinner-open")?.disabled).toBe(true)
  expect(document.querySelector("dialog")?.textContent).toContain("Wait for stock to refresh.")
  expect(target.querySelector<HTMLButtonElement>("#third .dinner-open")?.disabled).toBe(true)
  await act(async () => { document.querySelector("dialog")!.dispatchEvent(new Event("close")) })
  await open("first")
  expect(status()).toContain("awaiting sync")
  expect(status()).not.toContain("elsewhere")
  expect(removals()).toHaveLength(2)
})

it("preserves the filter and counts only accessible projected stock elsewhere after the last local bottle", async () => {
  db.exec(`insert into inventory_operations (id,household_id,wine_id,operation_type,quantity,source_location_id,status)
    values ('already-queued','home','first','REMOVE',1,'c','PENDING')`)
  await render()
  await click("#filter")
  await open("first")
  expect(status()).toContain("awaiting sync")
  expect(last()).toBe("first PENDING")
  expect(status()).toContain("2 bottles elsewhere")
  expect(target.querySelector("#filter")?.textContent).toBe("north")
  expect(target.querySelector("#third")).toBeNull()
  answer("first", "ACCEPTED")
  await render()
  expect(status()).toContain("One bottle opened")
  expect(target.querySelector("#filter")?.textContent).toBe("north")
  await dismiss()
  expect(last()).toBe("first ACCEPTED")
  await click("#browse")
  expect(last()).toBe("")
})

it.each([true, false])("preserves a refusal when a second opening succeeds (rejection first = %s)", async (first) => {
  await render()
  await open("first")
  await open("second")
  if (first) answer("first", "REJECTED")
  else answer("second", "ACCEPTED")
  await render()
  if (first) expect(alert()).toContain("Brook")
  else expect(status()).toContain("Moon")
  if (first) answer("second", "ACCEPTED")
  else answer("first", "REJECTED")
  await render()
  expect(alert()).toContain("Brook 2020")
  expect(alert()).toContain("Garden / A2")
  expect(alert()).not.toContain("elsewhere")
  expect(status()).toBeUndefined()
  expect(last()).toBe("second ACCEPTED")
  await dismiss()
  expect(status()).toContain("Moon")
})

it("recovers both refusals after a session change, without cross-account disclosure or repeats", async () => {
  await render()
  await open("first")
  await dismiss()
  await open("second")
  await render("away")
  answer("first", "REJECTED")
  answer("second", "STOPPED")
  await render("away")
  expect(alert()).toBeUndefined()
  await render("home", "other")
  expect(alert()).toBeUndefined()
  await render("home", "author", false)
  expect(alert()).toBeUndefined()
  await render()
  const labels = [alert()]
  await dismiss()
  labels.push(alert())
  expect(labels.join()).toContain("Garden / A2")
  expect(labels.join()).toContain("Garden / B4")
  await dismiss()
  await render("away")
  await render()
  expect(alert()).toBeUndefined()
  expect(removals()).toHaveLength(2)
  expect(JSON.stringify(localStorage)).not.toMatch(/Hill|Brook|Moon|Garden|author/)
})

it("keeps watching a dismissed pending opening and reports its later refusal exactly once", async () => {
  await render()
  await open("first")
  await dismiss()
  expect(status()).toBeUndefined()
  answer("first", "REJECTED")
  await render()
  expect(alert()).toContain("Garden / A2")
  expect(last()).toBe("")
  await dismiss()
  await render()
  expect(alert()).toBeUndefined()
})

it("clears the last position on a cellar selection and reattaches to a pending opening on resume", async () => {
  await render()
  await open("second")
  await click("#filter")
  expect(last()).toBe("")
  await render("away")
  await render()
  expect(status()).toContain("Moon")
  expect(last()).toBe("")
  answer("second", "REJECTED")
  await render()
  expect(alert()).toContain("Garden / B4")
  db.exec("update household_members set role='member' where user_id='author' and household_id='home'")
  await render("away")
  await render()
  expect(alert()).toBeUndefined()
})

it("ignores historical refusals and successful gifts but reports a new rejected bulk removal", async () => {
  db.exec(`insert into inventory_operations
    (id,household_id,user_id,wine_id,source_location_id,operation_type,quantity,remove_reason,status,created_at_client)
    values ('old','home','author','first','a','REMOVE',1,'DRANK','REJECTED','2020-03-15T16:30:00.000Z')`)
  await render()
  expect(alert()).toBeUndefined()
  const insert = db.prepare(`insert into inventory_operations
    (id,household_id,user_id,wine_id,source_location_id,operation_type,quantity,remove_reason,status,received_at_server)
    values (?, 'home','author','first','c','REMOVE',2,'GIFTED',?,?)`)
  insert.run("gift-ok", "ACCEPTED", new Date().toISOString())
  await render()
  expect(status()).toBeUndefined()
  insert.run("gift-failed", "REJECTED", new Date().toISOString())
  await render()
  expect(alert()).toContain("Removal refused")
  expect(alert()).toContain("Terrace / C3")
  await dismiss()
  expect(alert()).toBeUndefined()
})

it("does not revive a deliberately stopped upload from activity", async () => {
  await render()
  await open("second")
  db.exec(`insert into inventory_upload_receipts (id,household_id,user_id,status)
    select id,household_id,user_id,'STOPPED' from inventory_operations`)
  await render()
  expect(last()).toBe("")
  expect(status()).toBeUndefined()
  await render("away")
  await render()
  expect(status()).toBeUndefined()
  expect(alert()).toBeUndefined()
})

it("reports a refused upload even after the local pending row disappears", async () => {
  await render()
  await open("second")
  db.exec(`insert into inventory_upload_receipts (id, household_id, user_id, status)
    select id, household_id, user_id, 'REJECTED' from inventory_operations where operation_type = 'REMOVE';
    delete from inventory_operations where operation_type = 'REMOVE'`)
  await render()
  expect(alert()).toContain("Opening refused")
  expect(last()).toBe("")
})

it("leaves allocated removals to movement activity when reopening the app", async () => {
  db.exec(`insert into inventory_operations
    (id,household_id,user_id,wine_id,source_location_id,operation_type,quantity,remove_reason,status,movement)
    values ('out','home','author','first','a','REMOVE',1,'DRANK','PENDING','{"allocation_id":"away"}')`)
  await render()
  expect(status()).toBeUndefined()
  answer("first", "REJECTED")
  await render()
  expect(alert()).toBeUndefined()
})

it("opens a reviewed quantity from one position and shows the right balance", async () => {
  await render()
  await click("#third .dinner-open")
  const input = document.querySelector<HTMLInputElement>("dialog input")!
  expect(input.value).toBe("1")
  async function edit(value: string) {
    await act(async () => {
      Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")!.set!.call(input, value)
      input.dispatchEvent(new Event("input", { bubbles: true }))
    })
  }
  await edit("4")
  await confirm()
  expect(removals()).toHaveLength(0)
  await edit("2")
  expect(document.querySelector("dialog")?.textContent).toContain("3 → 1")
  await confirm()
  expect(db.prepare("select * from inventory_operations").get()).toMatchObject({
    quantity: 2, operation_type: "REMOVE", remove_reason: "DRANK", source_location_id: "c",
  })
  expect(status()).toContain("2 bottles removed locally")
  answer("first", "ACCEPTED")
  await render()
  expect(status()).toContain("2 bottles opened")
})
