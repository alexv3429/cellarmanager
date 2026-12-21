// @vitest-environment jsdom
import { DatabaseSync, type SQLInputValue } from "node:sqlite"
import { act, useState } from "react"
import { createRoot } from "react-dom/client"
import { afterEach, beforeEach, expect, it, vi } from "vitest"
import { AppSchema } from "../data/powersync/AppSchema"
import { MovementLinks, MovementSheet, type MovementIntent, PositionActions, UndoMovement } from "./MovementSheet"
import { StockBreakdown } from "./StockBreakdown"
import { useCellarStock } from "./useCellarStock"

// Use real queries, projections, local draft storage and queue writes. A
// rerender represents a PowerSync notification, without a network service.
let db: DatabaseSync
let host: HTMLElement
let root: ReturnType<typeof createRoot>
vi.mock("@powersync/react", () => ({
  useQuery: (sql: string, args: SQLInputValue[]) => ({ data: db.prepare(sql).all(...args) }),
}))
vi.mock("../data/powersync/database", () => ({
  powerSyncDatabase: {
    execute: async (sql: string, args: SQLInputValue[]) => db.prepare(sql).run(...args),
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

const actor = { userId: "owner", householdId: "h", deviceId: "phone" }

function Stock({ userId = actor.userId, owner = true }: { userId?: string; owner?: boolean }) {
  const { allocations, holdings, locationsById } = useCellarStock("h", owner)
  const [intent, launch] = useState<MovementIntent>()
  const session = { ...actor, userId }
  return <>
    <MovementLinks allocations={allocations} launch={launch} count={owner} locationId="north" />
    {owner && holdings.map(row => <div data-row={row.id} key={row.id}>
      <StockBreakdown row={row} />
      <PositionActions row={row} location={locationsById.get(row.location_id)!} {...session}
        describedBy="name" launch={launch}><span /></PositionActions>
    </div>)}
    {intent && <MovementSheet intent={intent} close={() => launch(undefined)}
      {...session} canManage={owner} isOnline={false} />}
  </>
}
const render = (userId?: string, owner?: boolean) => act(async () => root.render(<Stock key={userId} userId={userId} owner={owner} />))
const close = () => act(async () => host.querySelector<HTMLButtonElement>("dialog header button")!.click())
const actions = () => db.prepare("select * from inventory_operations order by rowid").all()
// The server refused an older device write. Its replacement snapshot is still in flight.
function stalePosition(locationId = "north") {
  const request = db.prepare(`insert into inventory_operations
    (id,household_id,user_id,device_id,wine_id,operation_type,source_location_id,quantity,remove_reason,status,created_at_client)
    values ('waiting','h','owner','phone','a','REMOVE',?,1,'GIFTED','PENDING','2027-05-01') returning *`).get(locationId)
  db.prepare(`insert into inventory_upload_receipts (id,household_id,user_id,device_id,status,error_code,request)
    values ('waiting','h','owner','phone','REJECTED','INSUFFICIENT_STOCK',?)`).run(JSON.stringify(request))
}
function button(text: string, scope = "dialog") {
  const b = [...host.querySelectorAll<HTMLButtonElement>(scope + " button")].find(b => b.textContent!.includes(text))
  expect(b, text).toBeTruthy()
  return b!
}
async function click(text: string, scope?: string, twice = false) {
  const b = button(text, scope)
  expect(b.disabled, text).toBe(false)
  await act(async () => { b.click(); if (twice) b.click() })
}
const text = () => host.querySelector("dialog")?.textContent
const field = (kind: string, index = 0) => host.querySelectorAll<HTMLInputElement | HTMLSelectElement>("dialog " + kind)[index]
async function edit(kind: string, value: string, index = 0) {
  const el = field(kind, index)
  await act(async () => {
    Object.getOwnPropertyDescriptor(Object.getPrototypeOf(el), "value")!.set!.call(el, value)
    el.dispatchEvent(new Event(kind === "select" ? "change" : "input", { bubbles: true }))
  })
}

beforeEach(async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  host = document.createElement("section")
  document.body.appendChild(host)
  root = createRoot(host)
  db = new DatabaseSync(":memory:")
  for (const table of AppSchema.tables) {
    const columns = table.columns.map((column) => column.name + " " + column.type)
    db.exec("create table " + table.name + " (id text primary key, " + columns.join(", ") + ")")
  }
  db.exec(`
    insert into household_members (id,household_id,user_id,role) values
      ('member1','h','owner','owner'),('member2','h','guest','member'),('member3','h','second','owner');
    insert into devices (id,household_id,user_id) values ('phone','h','owner');
    insert into wines (id,household_id,producer,cuvee,vintage,color,format_ml) values
      ('a','h','Grey Hill','Evening',2018,'red',500),('b','h','Cove','Mist',null,'white',750),
      ('c','h','Station','Token',2025,'rose',375);
    insert into cellars (id,household_id,name,is_active) values
      ('n','h','Garden',1),('s','h','Valley',1);
    insert into locations (id,household_id,cellar_id,code,is_active,hard_capacity,capacity,allowed_formats_ml) values
      ('north','h','n','R6',1,5,null,null),('south','h','s','R6',1,null,1,null),
      ('small','h','s','T9',1,null,null,'[375]'),('full','h','s','Q5',1,1,null,null);
    insert into holdings (id,household_id,wine_id,location_id,quantity,revision) values
      ('one','h','a','north',1,3),('two','h','b','north',2,1),
      ('three','h','a','south',1,4),('four','h','b','full',1,1);
  `)
  await render()
})
afterEach(async () => {
  await act(async () => root.unmount())
  host.remove()
  db.close()
  vi.unstubAllGlobals()
})

it("previews two wines, then queues one take-out per selected source on double tap", async () => {
  await click("Prepare", "[data-row=one]")
  await click("+ Another bottle")
  await click("Garden / R6", ".movement-picker")
  expect(text()).toContain("Evening")
  expect(text()).toContain("Mist")
  await close()
  expect(actions()).toHaveLength(0)
  await click("Prepare", "[data-row=one]")
  await click("+ Another bottle")
  await click("Garden / R6", ".movement-picker")
  await click("Take out · 2", "dialog", true)
  expect(actions().map(r => [r.operation_type, r.wine_id, r.source_location_id, r.quantity]))
    .toEqual([["TAKE_OUT", "a", "north", 1], ["TAKE_OUT", "b", "north", 1]])
  await render()
  await click("Done")
  await render("guest", false)
  expect(host.querySelector(".movement-links")).toBeNull()
  await render()
  await click("Set aside & in transit", ".movement-links")
  const opening = [...host.querySelectorAll("dialog .movement-line")].find(line => line.textContent?.includes("Evening"))
  await act(async () => opening!.querySelector("button")!.click())
  await click("Confirm opening")
  await render()
  await click("Set aside & in transit")
  await click("Open or put back")
  await click("Put back")
  expect(field("select").value).toBe("north")
  await click("Confirm return")
  const [first, second, opened, returned] = actions()
  expect(opened).toMatchObject({ operation_type: "REMOVE", remove_reason: "DRANK", quantity: 1 })
  expect(JSON.parse(String(opened.movement))).toMatchObject({ allocation_id: first.id, allocation_revision: 1 })
  expect(returned).toMatchObject({ operation_type: "RETURN", destination_location_id: "north" })
  expect(JSON.parse(String(returned.movement))).toMatchObject({ allocation_id: second.id })
})

it("keeps unavailable bottles visible to a reader without a stock action", async () => {
  db.exec(`insert into bottle_allocations(id,household_id,wine_id,source_location_id,destination_location_id,kind,quantity,revision)
    values('trip','h','a','north','south','DEPART',2,1)`)
  await render("guest", false)
  await click("Set aside & in transit", ".movement-links")
  expect(text()).toContain("Garden / R6 → Valley / R6")
  expect(host.querySelector("dialog fieldset button")).toBeNull()
})

it("blocks a stale destination for this wine only, even after a destination was selected", async () => {
  await click("Move", "[data-row=one]")
  await edit("select", "south")
  stalePosition("south")
  await render()
  expect(text()).toContain("Wait for stock to refresh.")
  expect(button("Confirm move").disabled).toBe(true)
  await close()
  await click("Move", "[data-row=two]")
  await edit("select", "south")
  expect(button("Confirm move").disabled).toBe(false)
  expect(actions()).toHaveLength(1)
})

it("blocks a selected allocation when its original position becomes stale, and respects a demotion", async () => {
  db.exec(`insert into bottle_allocations(id,household_id,wine_id,source_location_id,kind,quantity,revision)
    values('away','h','a','north','TAKE_OUT',1,1)`)
  await render()
  await click("Set aside & in transit", ".movement-links")
  await click("Open or put back")
  expect(button("Confirm opening").disabled).toBe(false)
  expect(host.querySelector("[data-row=one]")!.textContent).toContain("Available · 1")
  stalePosition()
  await render()
  expect(host.querySelector("[data-row=one]")!.textContent).not.toContain("Available · 1")
  expect(host.querySelector("[data-row=one]")!.textContent).toContain("Taken out · 1")
  expect(text()).not.toContain("Confirm opening")
  await click("Back to all bottles")
  expect(text()).toContain("Wait for stock to refresh.")
  expect(text()).not.toContain("Open or put back")
  db.exec("update inventory_operations set status='REJECTED'; update household_members set role='member' where user_id='owner'")
  await render(undefined, false)
  expect(text()).toContain("Taken out")
  expect(host.querySelector("dialog fieldset button")).toBeNull()
  expect(actions()).toHaveLength(1)
})

it("protects open count forms and count transfers while a stock checkpoint is missing", async () => {
  await click("Count a rack", ".movement-links")
  await edit("input", "0")
  await click("Found elsewhere")
  await edit("select", "south", 1)
  stalePosition("south")
  await render()
  expect(button("Confirm move").disabled).toBe(true)
  await edit("select", "south")
  expect(field("input").disabled).toBe(true)
  expect(text()).toContain("Wait for stock to refresh.")
  db.exec("update inventory_operations set status='REJECTED'")
  await render()
  expect(field("input").disabled).toBe(false)
  expect(actions()).toHaveLength(1)
})

it("blocks a reversal when the destination becomes stale after opening its confirmation", async () => {
  const show = () => act(async () => root.render(<UndoMovement {...actor} operationId="original" summary="A misplaced bottle"
    operation={{ wine_id: "a", source_location_id: "north", destination_location_id: "south", quantity: 1 }} />))
  await show()
  await click("Undo", "section")
  stalePosition("south")
  await show()
  expect(text()).toContain("Wait for stock to refresh.")
  expect(button("Confirm reversal").disabled).toBe(true)
  expect(actions()).toHaveLength(1)
})

it("checks actual format and hard limits while keeping advisory slots reachable", async () => {
  await click("Move", "[data-row=one]")
  await edit("select", "full")
  expect(button("Confirm move").disabled).toBe(true)
  expect(text()).toContain("Not enough space")
  await edit("select", "small")
  expect(button("Confirm move").disabled).toBe(true)
  expect(text()).toContain("Format not allowed")
  await edit("select", "south")
  expect(button("Confirm move").disabled).toBe(false)
  expect(text()).toContain("Above suggested capacity")
  await click("Start a trip")
  expect(actions()).toHaveLength(0)
  await click("Confirm departure")
  await render()
  await click("Set aside & in transit")
  await click("Receive or return")
  await click("Other exit")
  expect([...host.querySelectorAll("dialog select option")].map(o => o.textContent)).toEqual(["Broken", "Lost"])
  await click("Receive or return")
  await edit("select", "north")
  await click("Confirm return")
  expect(actions().map(r => [r.operation_type, r.source_location_id, r.destination_location_id]))
    .toEqual([["DEPART", "north", "south"], ["ARRIVE", "north", "north"]])
})

it("makes an exact, paired move from saved shortages and surpluses", async () => {
  await click("Count a rack", ".movement-links")
  expect(field("input").value).toBe("")
  await edit("input", "0")
  expect(text()).toContain("Difference · -1")
  await edit("select", "south")
  await edit("input", "2")
  expect(text()).toContain("Matching shortage")
  await close()
  await render("second")
  await click("Count a rack", ".movement-links")
  expect(field("input").value).toBe("")
  await render()
  await click("Count a rack", ".movement-links")
  expect(field("input").value).toBe("0")
  expect(field("input", 1).value).toBe("")
  await click("Found elsewhere")
  await click("Confirm move")
  expect(actions()).toHaveLength(1)
  expect(actions()[0]).toMatchObject({
    operation_type: "MOVE", source_location_id: "north", destination_location_id: "south", quantity: 1,
  })
  expect(JSON.parse(String(actions()[0].movement))).toMatchObject({ source_revision: 3, destination_revision: 4,
    reviewed_identity: ["Grey Hill", "Evening", 2018, "red", 500, null, null] })
  await edit("select", "south")
  expect(text()).toContain("Pending sync")
  expect(text()).not.toContain("Confirm adjustment")
})

it("blocks a stale count despite an unchanged total and protects in-place holds", async () => {
  await click("Count a rack", ".movement-links")
  await edit("input", "0")
  db.exec("update holdings set held_quantity=1, revision=revision+1 where id='one'")
  await render()
  expect(text()).toContain("Stock changed")
  expect(field("input").value).toBe("0")
  await click("Count again")
  await edit("input", "0")
  expect(text()).toContain("Resolve the bottles reserved here first.")
  expect(actions()).toHaveLength(0)
})

it("keeps the original count and requires a fresh observation only for the edited wine", async () => {
  await click("Count a rack", ".movement-links")
  await edit("input", "0")
  await click("Found another wine")
  await click("Token", ".movement-picker")
  await edit("input", "2", 2)
  await close()
  db.exec("update wines set vintage=2016, color='white', format_ml=750 where id='c'")
  await click("Count a rack", ".movement-links")
  expect(text()).toContain("Wine changed. Recheck this bottle.")
  expect(text()).toContain("2025")
  expect(text()).toContain("2016")
  expect(field("input", 2).value).toBe("2")
  expect(field("input", 2).disabled).toBe(true)
  expect(field("input").value).toBe("0")
  await click("Confirm adjustment")
  expect(actions().map(row => row.wine_id)).toEqual(["a"])
  await click("Count again")
  expect(field("input", 2).value).toBe("")
  expect(text()).not.toContain("Wine changed")
  await edit("input", "1", 2)
  await click("Confirm adjustment")
  expect(actions().map(row => row.wine_id)).toEqual(["a", "c"])
  expect(JSON.parse(String(actions()[1].movement))).toMatchObject({
    source_revision: 0, expected: 0, observed: 1, reviewed_identity: ["Station", "Token", 2016, "white", 750, null, null],
  })
  db.exec("update inventory_operations set status='REJECTED',error_code='WINE_CHANGED' where wine_id='c'")
  await close()
  await click("Count a rack", ".movement-links")
  expect(text()).toContain("Wine changed. Recheck this bottle.")
  expect(field("input", 2).value).toBe("1")
  expect(field("input", 2).disabled).toBe(true)
  expect(text()).toContain("Pending sync")
})

it("keeps observations from an older draft but never stamps them from the current wine", async () => {
  await click("Count a rack", ".movement-links")
  await edit("input", "0")
  await close()
  db.exec("update rack_count_drafts set content=json_remove(content,'$.entries[0].reviewedIdentity')")
  await click("Count a rack", ".movement-links")
  expect(text()).toContain("Recheck the wine for this older count.")
  expect(field("input").value).toBe("0")
  expect(text()).not.toContain("Confirm adjustment")
  await click("Count again")
  expect(field("input").value).toBe("")
  expect(actions()).toHaveLength(0)
})

it("counts a new private label without inventing a purchase", async () => {
  await click("Count a rack", ".movement-links")
  await click("Found another wine")
  await edit("input[type=search]", "Unknown Hillside")
  await click("Keep as private label")
  await edit("input", "1", 2)
  await click("Confirm adjustment")
  expect(actions()).toHaveLength(1)
  expect(actions()[0]).toMatchObject({ operation_type: "COUNT", quantity: 1 })
  expect(JSON.parse(String(actions()[0].movement))).toMatchObject({
    expected: 0, observed: 1, reason: "unknown", label: "Unknown Hillside",
  })
})

it("retains a verified zero after rejection and requires a fresh observation", async () => {
  await click("Count a rack", ".movement-links")
  await edit("input", "0")
  await click("Confirm adjustment")
  expect(text()).toContain("Pending sync")
  db.exec("update inventory_operations set status='REJECTED',error_code='STALE_REVISION'")
  await render()
  expect(text()).toContain("Refused")
  expect(field("input").value).toBe("0")
  expect(field("input").disabled).toBe(true)
  await click("Count again")
  expect(field("input").value).toBe("")
  expect(actions()).toHaveLength(1)
})

it("queues a compensating event with a distinct ID", async () => {
  await act(async () => root.render(<UndoMovement {...actor} operationId="original" summary="A misplaced bottle"
    operation={{ wine_id: "a", source_location_id: "north", destination_location_id: "south", quantity: 1 }} />))
  await click("Undo", "section")
  await click("Confirm reversal", "dialog", true)
  expect(actions()).toHaveLength(1)
  expect(actions()[0].operation_type).toBe("UNDO")
  expect(actions()[0].id).not.toBe("original")
  expect(JSON.parse(String(actions()[0].movement))).toMatchObject({ undo_of: "original" })
})

it("links a provisional wine to its preparation and return after a restart", async () => {
  db.exec(`insert into inventory_operations
    (id,household_id,user_id,device_id,wine_id,wine_producer,wine_cuvee,wine_format_ml,wine_color,
      operation_type,quantity,destination_location_id,status,created_at_client)
    values ('draft-add','h','owner','phone','future','Cairn','Circuit',375,'red','ADD',1,'small','PENDING','2026-01-01')`)
  await render()
  await click("Prepare", "[data-row^=optimistic]")
  expect(text()).toContain("Circuit")
  await click("Take out · 1")
  await render("second")
  await render()
  await click("Set aside & in transit", ".movement-links")
  expect(text()).toContain("Circuit")
  await click("Open or put back")
  await click("Put back")
  await click("Confirm return")
  const [add, prep, back] = actions()
  expect(prep).toMatchObject({ wine_id: "future", operation_type: "TAKE_OUT", source_location_id: "small" })
  expect(JSON.parse(String(prep.movement))).toMatchObject({ add_id: add.id, dependencies: [add.id] })
  expect(back).toMatchObject({ wine_id: "future", operation_type: "RETURN", destination_location_id: "small" })
  expect(JSON.parse(String(back.movement))).toMatchObject({
    allocation_id: prep.id, add_id: add.id, dependencies: expect.arrayContaining([add.id, prep.id]),
  })
  db.exec("update inventory_operations set status='REJECTED' where id='draft-add'")
  await render()
  await click("Done")
  expect(host.querySelector("[data-row^=optimistic]")).toBeNull()
  expect(host.textContent).not.toContain("Set aside & in transit")
})

it("takes a hold out, then returns elsewhere when the origin fills up", async () => {
  await click("Prepare", "[data-row=one]")
  await click("Leave in rack")
  await click("Reserve in place · 1")
  await render()
  await click("Set aside & in transit")
  await click("Open or put back")
  await click("Take out")
  await click("Confirm pickup")
  db.exec("update holdings set quantity=5, revision=2 where id='two'")
  await render()
  await click("Set aside & in transit")
  await click("Open or put back")
  await click("Put back")
  expect(button("Confirm return").disabled).toBe(true)
  expect(text()).toContain("Not enough space")
  await edit("select", "south")
  await click("Confirm return")
  const [held, pickup, returned] = actions()
  expect(held.operation_type).toBe("HOLD")
  expect(pickup.operation_type).toBe("PICK_UP")
  expect(JSON.parse(String(pickup.movement))).toMatchObject({ allocation_id: held.id })
  expect(returned).toMatchObject({ operation_type: "RETURN", source_location_id: "north", destination_location_id: "south" })
  expect(JSON.parse(String(returned.movement))).toMatchObject({ allocation_id: pickup.id })
})

it("shows a separate result when a source identity changes between review and the write lock", async () => {
  await click("Move", "[data-row=one]")
  await click("+ Another bottle")
  await click("Garden / R6", ".movement-picker")
  await edit("select", "south")
  db.exec("update wines set vintage=1997 where id='b'")
  await click("Confirm move · 2")
  expect(actions()).toHaveLength(1)
  expect(actions()[0]).toMatchObject({ operation_type: "MOVE", source_location_id: "north", destination_location_id: "south", wine_id: "a" })
  const results = [...host.querySelectorAll('dialog [role="status"]')].map(element => element.textContent)
  expect(results[0]).toContain("Evening")
  expect(results[0]).toContain("Pending sync")
  expect(results[1]).toContain("Mist")
  expect(results[1]).toContain("Not queued")
  await click("Done")
  await render()
  await click("Move", "[data-row=two]")
  expect(field("select").value).toBe("south")
})

it("resumes a count of a known zero balance without posting unchanged positions", async () => {
  db.exec(`insert into holdings (id,household_id,wine_id,location_id,quantity,revision)
    values ('zero','h','c','north',0,8)`)
  await render()
  await click("Count a rack", ".movement-links")
  await edit("input", "1")
  expect(text()).toContain("Difference · 0")
  expect(text()).not.toContain("Confirm adjustment")
  await click("Found another wine")
  await click("Token", ".movement-picker")
  await edit("input", "2", 2)
  await close()
  await click("Count a rack", ".movement-links")
  expect(text()).toContain("Token")
  expect(text()).toContain("Difference · +2")
  await click("Confirm adjustment")
  expect(actions()).toHaveLength(1)
  expect(actions()[0]).toMatchObject({ operation_type: "COUNT", quantity: 2, wine_id: "c" })
  expect(JSON.parse(String(actions()[0].movement))).toMatchObject({ source_revision: 8, expected: 0, observed: 2 })
})

it("keeps a focused field fully above the sticky confirmation after a keyboard resize", async () => {
  await click("Prepare", "[data-row=one]")
  const dialog = host.querySelector("dialog")!
  const input = field("input")
  dialog.open = true
  input.focus()
  expect(document.activeElement).toBe(input)
  Object.defineProperty(dialog, "scrollTop", { writable: true, value: 0 })
  vi.spyOn(dialog, "getBoundingClientRect").mockReturnValue(new DOMRect(0, 50, 360, 450))
  vi.spyOn(dialog.querySelector("header")!, "getBoundingClientRect").mockReturnValue(new DOMRect(0, 50, 360, 96))
  vi.spyOn(dialog.querySelector("footer")!, "getBoundingClientRect").mockReturnValue(new DOMRect(0, 428, 360, 72))
  vi.spyOn(input, "getBoundingClientRect").mockReturnValue(new DOMRect(100, 391, 80, 46))
  window.dispatchEvent(new Event("resize"))
  expect(dialog.scrollTop).toBeGreaterThan(391 + 46 - 428)
  expect(document.activeElement).toBe(input)
})

it("does not add the same surplus again if that destination count was already submitted", async () => {
  await click("Count a rack", ".movement-links")
  await edit("select", "south")
  await edit("input", "2")
  await click("Confirm adjustment")
  db.exec(`update holdings set quantity=2, revision=5 where id='three';
    update inventory_operations set status='ACCEPTED'`)
  await render()
  await edit("select", "north")
  await edit("input", "0")
  await click("Found elsewhere")
  await edit("select", "south", 1)
  expect(button("Confirm move").disabled).toBe(true)
  expect(text()).toContain("Check the count at the destination")
  expect(actions()).toHaveLength(1)
})
