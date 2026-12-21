import { useQuery } from "@powersync/react"
import { useEffect, useId, useMemo, useRef, useState, type ReactNode } from "react"
import { type BottleAllocation, type ProjectedHolding } from "../data/inventoryProjection"
import { movementReceiptQuery, queueMovement, type QueueMovementInput, type RemoveReason } from "../data/powersync/inventoryOperations"
import { matchesSearch } from "../data/searchFilters"
import { formatWineVolume } from "../data/wineCatalog"
import { useLanguage } from "../i18n/useLanguage"
import { useDinner } from "./DinnerContext"
import { LocationQrScanner } from "./LocationQrScanner"
import { Quantity } from "./MovementQuantity"
import { OpenBottle } from "./OpenBottle"
import { RackCount } from "./RackCount"
import { WineIdentity } from "./WineIdentity"
import { useCellarStock, type InventoryLocationRow } from "./useCellarStock"
import {
  type Actor, type MovementStock, type Receipt, destinationLimit, expectedStock, occupancy, place, positionKey, positive,
  receiptLabel, recentDestination, unchanged,
} from "./movementModel"
import "./MovementSheet.css"

type PositionIntent = { mode: "prepare" | "move" | "exit"; row: ProjectedHolding; location: InventoryLocationRow }
export type MovementIntent = PositionIntent | { mode: "active"; wineId?: string } | { mode: "count"; locationId?: string }
interface Scope {
  householdId: string
  userId: string
  deviceId?: string
}
type Launch = (intent: MovementIntent) => void

export function PositionActions({ row, location, userId, deviceId, describedBy, launch, disabled, children }: {
  row: ProjectedHolding; location: InventoryLocationRow; userId: string; deviceId?: string
  describedBy: string; launch: Launch; disabled?: boolean; children?: ReactNode
}) {
  const { t } = useLanguage()
  const menu = useRef<HTMLDetailsElement>(null)
  function start(mode: PositionIntent["mode"] | "count") {
    if (menu.current) menu.current.open = false
    launch(mode === "count" ? { mode, locationId: row.location_id } : { mode, row, location })
  }
  const label = place(location)
  if (row.recheck_required) return <small role="status">{t("Wait for stock to refresh.")}</small>
  return <>
    {row.quantity > 0 && <div className="movement-actions">
      <OpenBottle holding={row} location={location} userId={userId} deviceId={deviceId} place={label}
        describedBy={describedBy} disabled={disabled} />
      <button type="button" className="movement-link" disabled={!deviceId || disabled} aria-describedby={describedBy}
        aria-label={t("Prepare from {place}", { place: label })} onClick={() => start("prepare")}>{t("Prepare")}</button>
    </div>}
    {children && <details className="dinner-manage" ref={menu}>
      <summary aria-label={t("Manage {place}", { place: label })}>•••</summary>
      <div className="inventory-action-picker">
        {row.quantity > 0 && <>
          <button type="button" disabled={!deviceId || disabled} onClick={() => start("move")}>{t("Move")}</button>
          <button type="button" disabled={!deviceId || disabled} onClick={() => start("exit")}>{t("Other exit")}</button>
        </>}
        <button type="button" disabled={disabled} onClick={() => start("count")}>{t("Count this rack")}</button>
        {children}
      </div>
    </details>}
  </>
}

export function MovementLinks({ allocations, launch, wineId, count, locationId }: {
  allocations?: BottleAllocation[]; launch: Launch; wineId?: string; count?: boolean; locationId?: string | null
}) {
  const { t } = useLanguage()
  const total = allocations?.reduce((sum, line) => sum + line.quantity, 0)
  return total || count ? <div className="movement-links">
    {!!total && <button className="movement-active" type="button" onClick={() => launch({ mode: "active", wineId })}>
      {t("Set aside & in transit")} · {total}
    </button>}
    {count && <button className="movement-link" type="button" onClick={() => launch({ mode: "count", locationId: locationId ?? undefined })}>
      {t("Count a rack")}
    </button>}
  </div> : null
}

function Dialog({ title, busy, close, children }: {
  title: string; busy: boolean; close: () => void; children: ReactNode
}) {
  const modal = useRef<HTMLDialogElement>(null)
  const id = useId()
  const { t } = useLanguage()
  useEffect(() => {
    const node = modal.current
    if (!node) return
    if (!node.open) node.showModal?.()
    // Native focus scrolling does not account for sticky controls or for a
    // software keyboard that shrinks only the visual viewport.
    const viewport = window.visualViewport
    function revealInput() {
      const field = document.activeElement
      if (!(field instanceof HTMLInputElement) || !node?.contains(field)) return
      const visibleTop = viewport?.offsetTop ?? 0
      const visibleBottom = visibleTop + (viewport?.height ?? window.innerHeight)
      const bounds = node.getBoundingClientRect()
      const top = Math.max(bounds.top, visibleTop, node.querySelector("header")?.getBoundingClientRect().bottom ?? 0) + 10
      const bottom = Math.min(bounds.bottom, visibleBottom, node.querySelector("footer")?.getBoundingClientRect().top ?? Infinity) - 10
      const input = field.getBoundingClientRect()
      if (input.bottom > bottom) node.scrollTop += input.bottom - bottom
      else if (input.top < top) node.scrollTop += input.top - top
    }
    node.addEventListener("focusin", revealInput)
    window.addEventListener("resize", revealInput)
    viewport?.addEventListener("resize", revealInput)
    return () => {
      node.removeEventListener("focusin", revealInput)
      window.removeEventListener("resize", revealInput)
      viewport?.removeEventListener("resize", revealInput)
      if (node.open) node.close?.()
    }
  }, [])
  return <dialog className="movement-sheet" ref={modal} aria-labelledby={id}
    onCancel={e => { e.preventDefault(); if (!busy) close() }}>
    <header>
      <h2 id={id}>{title}</h2>
      <button type="button" aria-label={t("Close")} disabled={busy} onClick={close}>
        <svg viewBox="0 0 16 16" width="14" height="14" aria-hidden="true">
          <path stroke="currentColor" strokeWidth="2" d="M2 2l12 12M2 14L14 2" />
        </svg>
      </button>
    </header>
    {children}
  </dialog>
}

interface Result { label: ReactNode; id?: string }
interface Request { input: QueueMovementInput; label: ReactNode }
type Submit = (requests: Request[]) => Promise<Result[]>
interface Workspace {
  actor: Actor
  stock: MovementStock
  receipts: Receipt[]
  submit: Submit
}

export function MovementSheet({ intent, close, householdId, userId, deviceId, canManage, isOnline }: Scope & {
  intent: MovementIntent; close: () => void; canManage: boolean; isOnline: boolean
}) {
  const { t } = useLanguage()
  const [results, setResults] = useState<Result[]>([])
  const [showActive, setShowActive] = useState(false)
  const lock = useRef(false)
  const [busy, setBusy] = useState(false)
  const stock = useCellarStock(householdId, canManage)
  const receipts = useQuery<Receipt>(movementReceiptQuery, [householdId, canManage ? userId : null])
  const title = canManage && results.length ? "Bottle movements" : showActive || intent.mode === "active" ? "Set aside & in transit" :
    intent.mode === "count" ? "Count a rack" : intent.mode === "move" ? "Move bottles" :
      intent.mode === "prepare" ? "Prepare bottles" : "Other exit"
  const actor = { userId, householdId, deviceId: canManage && deviceId ? deviceId : "" }
  async function submit(requests: Request[]) {
    if (!actor.deviceId || !requests.length || lock.current || stock.error || stock.isLoading) return []
    lock.current = true
    setBusy(true)
    const saved: Result[] = []
    try {
      for (const { input, label } of requests) {
        try {
          const id = await queueMovement(input)
          saved.push({ id, label })
        } catch {
          saved.push({ label })
        }
      }
      if (intent.mode !== "count") setResults(saved)
      return saved
    } finally {
      lock.current = false
      setBusy(false)
    }
  }
  const workspace = { stock, actor, receipts: receipts.data, submit }
  return <Dialog title={t(title)} close={close} busy={busy}>
    {stock.error || receipts.error ? <p role="alert">{t("Stock unavailable")}</p> :
      stock.isLoading || receipts.isLoading ? <p>{t("Loading…")}</p> :
      <fieldset disabled={busy}>
        {!isOnline && <small>{t("Offline · changes depend on stock when you reconnect.")}</small>}
        {canManage && !deviceId && <small>{t("Inventory actions will be available when device registration finishes.")}</small>}
        {canManage && results.length > 0 ? <>
          {results.map(({ label, id }, i) => <div role="status" key={id ?? i} className="movement-line">
            {label}
            <span>{id ? receiptLabel(receipts.data.find(r => r.id === id), t) :
              t("Not queued. Recheck stock, position and access.")}</span>
          </div>)}
          <footer>
            {stock.allocations.length > 0 && <button type="button" onClick={() => { setResults([]); setShowActive(true) }}>
              {t("Set aside & in transit")}
            </button>}
            <button type="button" className="dinner-primary" onClick={close}>{t("Done")}</button>
          </footer>
        </> : showActive || intent.mode === "active" ?
          <Allocations {...workspace} wineId={intent.mode === "active" ? intent.wineId : undefined} /> :
          !canManage ? <p>{t("Owner access required")}</p> :
            intent.mode === "count" ? <RackCount {...workspace} initialLocation={intent.locationId} /> :
              <FreeStock {...workspace} intent={intent} />}
      </fieldset>}
  </Dialog>
}

function ExitReason({ reason, setReason, trip }: { trip?: boolean; reason: RemoveReason; setReason: (value: RemoveReason) => void }) {
  const { t } = useLanguage()
  return <label>{t("Reason")}<select value={reason} onChange={e => setReason(e.target.value as RemoveReason)}>
    {!trip && <option value="GIFTED">{t("Gifted")}</option>}
    <option value="BROKEN">{t("Broken")}</option>
    <option value="LOST">{t("Lost")}</option>
    {!trip && <option value="OTHER">{t("Other")}</option>}
  </select></label>
}

function Toggle({ first, second, value, change }: {
  first: string; second: string; value: boolean; change: (value: boolean) => void
}) {
  const { t } = useLanguage()
  return <div className="movement-toggle">
    <button type="button" aria-pressed={!value} onClick={() => change(false)}>{t(first)}</button>
    <button type="button" aria-pressed={value} onClick={() => change(true)}>{t(second)}</button>
  </div>
}

function useDestinations(stock: MovementStock, omit: Set<string>, wines: Pick<ProjectedHolding, "wine_id" | "format_ml">[], quantity: number) {
  const used = useMemo(() => occupancy(stock.holdings), [stock.holdings])
  if (!quantity) return []
  const formats = wines.map(wine => wine.format_ml)
  const ids = new Set(wines.map(wine => wine.wine_id))
  const stale = new Set(stock.allRows.filter(row => row.recheck_required && ids.has(row.wine_id)).map(row => row.location_id))
  return stock.locations.filter(l => !omit.has(l.id)).map(location => {
    const current = used.get(location.id) ?? 0
    if (stale.has(location.id)) return { location, current, blocked: true, reason: "Wait for stock to refresh." }
    return { location, current, ...destinationLimit(location, current, formats, quantity) }
  })
}

function Destination({ householdId, options, value, onChange, quantity, planning }: {
  householdId: string; options: ReturnType<typeof useDestinations>; value: string
  onChange: (choice: string) => void; quantity: number; planning: boolean
}) {
  const { t } = useLanguage()
  const [scan, setScan] = useState(false)
  const selected = options.find(o => o.location.id === value)
  return <>
    <label>{t(planning ? "Planned destination" : "Destination")}
      <select value={selected ? value : ""} onChange={e => onChange(e.target.value)} required>
        <option value="">{t("Select a destination location")}</option>
        {options.map(({ location, blocked, reason }) => <option value={location.id} key={location.id} disabled={blocked}>
          {place(location)}{reason ? " · " + t(reason) : ""}
        </option>)}
      </select>
    </label>
    {selected && !planning && <small>{t("Rack occupancy")} · {selected.current} → {selected.current + quantity}</small>}
    {selected?.reason && <p role="alert">{t(selected.reason)}</p>}
    {!selected && value && <p role="alert">{t("Choose another destination.")}</p>}
    {!options.some(o => !o.blocked) && <p role="alert">{t("No eligible destination for these bottles.")}</p>}
    {scan ? <LocationQrScanner householdId={householdId} locationIds={options.filter(o => !o.blocked).map(o => o.location.id)}
      onScanned={location => { onChange(location); setScan(false) }} onClose={() => setScan(false)} /> :
      <button className="movement-link" type="button" onClick={() => setScan(true)}>{t("Scan destination QR")}</button>}
  </>
}

interface Line {
  row: ProjectedHolding
  location: InventoryLocationRow
  amount: string
}

function FreeStock({ stock, intent, actor, receipts, submit }: Workspace & { intent: PositionIntent }) {
  const { t } = useLanguage()
  const { cellarIds } = useDinner()
  const [lines, setLines] = useState<Line[]>([{ row: intent.row, location: intent.location, amount: "1" }])
  const [search, setSearch] = useState("")
  const [limit, setLimit] = useState(20)
  const [adding, setAdding] = useState(false)
  const [alternative, setAlternative] = useState(false)
  const [reason, setReason] = useState<RemoveReason>("GIFTED")
  const preparing = intent.mode === "prepare"
  const moving = intent.mode === "move"
  const operationType = preparing ? (alternative ? "HOLD" : "TAKE_OUT") : moving ?
    (alternative ? "DEPART" : "MOVE") : "REMOVE"
  const rows = new Map(stock.holdings.map(row => [positionKey(row), row]))
  const picked = new Set(lines.map(({ row }) => positionKey(row)))
  const total = lines.reduce((n, line) => n + (positive(line.amount) ? Number(line.amount) : 0), 0)
  const options = useDestinations(stock, new Set(lines.map(line => line.location.id)), lines.map(line => line.row), moving ? total : 0)
  const [destination, setDestination] = useState(() => recentDestination(receipts,
    options.filter(o => !o.blocked).map(o => o.location.id)))
  const available = (location?: InventoryLocationRow) => location?.household_id === actor.householdId &&
    (!cellarIds.length || cellarIds.includes(location.cellar_id))
  function stale(line: Line) {
    const location = stock.locationsById.get(line.row.location_id)
    return rows.get(positionKey(line.row))?.recheck_required || !available(location) || !location || place(location) !== place(line.location) ||
      !unchanged(line.row, rows.get(positionKey(line.row)))
  }
  const eligible = actor.deviceId && total > 0 && lines.length > 0 &&
    lines.every(line => !stale(line) && positive(line.amount, line.row.quantity)) &&
    (!moving || options.some(o => o.location.id === destination && !o.blocked))
  const candidates = adding ? stock.holdings.filter(row => {
    const location = stock.locationsById.get(row.location_id)
    return row.quantity > 0 && !row.recheck_required && !picked.has(positionKey(row)) && available(location) &&
      matchesSearch([row.producer, row.cuvee, row.vintage, row.appellation, row.color, formatWineVolume(row.format_ml),
        location?.cellar_name, row.location_code], search)
  }) : []
  const action = preparing ? (alternative ? "Reserve in place" : "Take out") :
    moving ? (alternative ? "Confirm departure" : "Confirm move") : "Confirm exit"
  return <>
    {preparing && <Toggle first="Take out" second="Leave in rack" value={alternative} change={setAlternative} />}
    {moving && <Toggle first="Already moved" second="Start a trip" value={alternative} change={setAlternative} />}
    {preparing && <small>{t(alternative ? "Still in its slot, unavailable for suggestions." :
      "Still yours, off the rack and unavailable for suggestions.")}</small>}
    {moving && alternative && <small>{t("Confirm arrival later, once the bottles are put away.")}</small>}
    {lines.map(line => {
      const { row, amount, location } = line
      const next = rows.get(positionKey(row))
      const latestLocation = stock.locationsById.get(row.location_id)
      return <div key={positionKey(row)} className="movement-line">
        <WineIdentity wine={row} />
        <div className="movement-balance"><strong>{place(location)}</strong>
          <span>{t("Available")} · {row.quantity} {positive(amount, row.quantity) && "→ " + (row.quantity - Number(amount))}</span>
        </div>
        <div className="movement-balance">
          <Quantity amount={amount} max={row.quantity} setAmount={value =>
            setLines(lines.map(item => item === line ? { ...line, amount: value } : item))} />
          {(lines.length > 1 || (intent.mode !== "exit" && stale(line))) && <button className="movement-link" type="button"
            onClick={() => setLines(lines.filter(item => item !== line))}>{t("Deselect")}</button>}
        </div>
        {stale(line) && <div role="alert">
          {t(next?.recheck_required ? "Wait for stock to refresh." : "Stock changed. Recheck this position.")}
          {next && !next.recheck_required && next.quantity > 0 && latestLocation && available(latestLocation) &&
            <button type="button" onClick={() => setLines(lines.map(item => item === line ?
              { row: next, location: latestLocation, amount: "1" } : item))}>{t("Review")}</button>}
        </div>}
      </div>
    })}
    {intent.mode !== "exit" && <button className="movement-link" type="button" aria-expanded={adding}
      onClick={() => setAdding(!adding)}>{t(adding ? "Hide selection" : "+ Another bottle")}</button>}
    {adding && <div className="movement-picker">
      <input type="search" aria-label={t("Search wines")} value={search} placeholder={t("Wine, producer, year, position…")}
        onChange={e => { setSearch(e.target.value); setLimit(20) }} />
      {!candidates.length && <small>{t("No other available bottles in this selection.")}</small>}
      {candidates.slice(0, limit).map(row => {
        const location = stock.locationsById.get(row.location_id)!
        return <button type="button" key={positionKey(row)} onClick={() => {
          setLines([...lines, { row, location, amount: "1" }])
          setSearch("")
          setAdding(false)
        }}><WineIdentity wine={row} /><span>{place(location)} · {row.quantity}</span></button>
      })}
      {candidates.length > limit && <button type="button" onClick={() => setLimit(limit + 20)}>{t("Show more wines")}</button>}
    </div>}
    {moving && <div className="inventory-action-form">
      <Destination householdId={actor.householdId} options={options} value={destination}
        onChange={setDestination} quantity={total} planning={alternative} />
    </div>}
    {intent.mode === "exit" && <ExitReason reason={reason} setReason={setReason} />}
    <footer>
      <button type="button" className="dinner-primary" disabled={!eligible}
        onClick={() => void submit(lines.map(({ row, location, amount }) => ({
          label: <><WineIdentity wine={row} />
            <strong>{amount} · {place(location)}{moving && " → " + place(stock.locationsById.get(destination)!)}</strong></>,
          input: { ...actor, operationType, wineId: row.wine_id, sourceLocationId: row.location_id,
            sourceRevision: row.projected_revision ?? row.revision, quantity: Number(amount), expected: expectedStock(row, location),
            destinationLocationId: moving ? destination : undefined, removeReason: intent.mode === "exit" ? reason : undefined },
        })))}>
        {t(action)} · {total}
      </button>
    </footer>
  </>
}

function Allocations({ stock, actor, wineId, submit }: Workspace & { wineId?: string }) {
  const { t } = useLanguage()
  const [selected, setSelected] = useState<BottleAllocation>()
  const rows = stock.allocations.filter(row => !wineId || row.wine_id === wineId)
  const staleOrigins = new Set(stock.allRows.filter(row => row.recheck_required).map(positionKey))
  const blocked = (row: BottleAllocation) => row.recheck_required ||
    staleOrigins.has(positionKey({ wine_id: row.wine_id, location_id: row.source_location_id }))
  const current = rows.find(row => row.id === selected?.id)
  const stale = !!selected && (!current || blocked(current) || current.quantity !== selected.quantity || current.revision !== selected.revision)
  return <>
    {selected && <button type="button" className="movement-link" onClick={() => setSelected(undefined)}>{t("Back to all bottles")}</button>}
    {stale && <p role="alert">{t("Stock changed. Recheck this position.")}</p>}
    {!selected && !rows.length && <p>{t("Nothing set aside or in transit.")}</p>}
    {(selected && !stale ? [selected] : selected ? [] : rows).map(row => {
      const origin = stock.allLocationsById.get(row.source_location_id)
      const intended = stock.allLocationsById.get(row.destination_location_id ?? "")
      const wine = stock.wines.find(item => item.id === row.wine_id)
      const waiting = row.kind === "HOLD"
      const traveling = row.kind === "DEPART"
      return <div className="movement-line" key={row.id}>
        {wine ? <WineIdentity wine={wine} /> : <small>{t("Wine unavailable")}</small>}
        <strong>{row.quantity} · {t(waiting ? "Reserved in place" : traveling ? "In transit" : "Taken out")}
          {row.pending && " · " + t("Pending")}</strong>
        <span>{t(waiting ? "Rack" : "Origin")} · {origin ? place(origin) : t("Unavailable location")}
          {traveling && " → " + (intended ? place(intended) : t("Unavailable location"))}</span>
        {blocked(row) && <small role="status">{t("Wait for stock to refresh.")}</small>}
        {!blocked(row) && !selected && actor.deviceId && wine && <button type="button" onClick={() => setSelected(row)}>
          {t(traveling ? "Receive or return" : "Open or put back")}
        </button>}
      </div>
    })}
    {selected && !stale && actor.deviceId && <ResolveAllocation actor={actor} stock={stock} row={selected} submit={submit} />}
  </>
}

function ResolveAllocation({ actor, stock, row, submit }: Pick<Workspace, "actor" | "stock" | "submit"> & { row: BottleAllocation }) {
  const { t } = useLanguage()
  const [amount, setAmount] = useState("1")
  const [reason, setReason] = useState<RemoveReason>("BROKEN")
  const waiting = row.kind === "HOLD"
  const traveling = row.kind === "DEPART"
  type Action = "ARRIVE" | "OPEN" | "PICK_UP" | "RELEASE" | "RETURN" | "REMOVE"
  const [action, setAction] = useState<Action>(traveling ? "ARRIVE" : "OPEN")
  const [destination, setDestination] = useState(row.destination_location_id ?? row.source_location_id)
  const wine = stock.wines.find(item => item.id === row.wine_id)
  const valid = positive(amount, row.quantity)
  const puttingBack = action === "ARRIVE" || action === "RETURN"
  const options = useDestinations(stock, new Set(), wine ? [{ wine_id: row.wine_id, format_ml: wine.format_ml }] : [],
    valid && puttingBack ? Number(amount) : 0)
  const allowed = !!wine && valid && (!puttingBack || options.some(o => o.location.id === destination && !o.blocked))
  const actions: [Action, string][] = traveling ? [["ARRIVE", "Receive or return"]] : [["OPEN", "Open bottle"]]
  if (waiting) actions.push(["PICK_UP", "Take out"], ["RELEASE", "Release in place"])
  else if (!traveling) actions.push(["RETURN", "Put back"])
  actions.push(["REMOVE", "Other exit"])
  return <>
    <Quantity amount={amount} max={row.quantity} setAmount={setAmount} />
    <div className="movement-toggle">
      {actions.map(([key, title]) => <button key={key} type="button" aria-pressed={action === key}
        onClick={() => setAction(key)}>{t(title)}</button>)}
    </div>
    {puttingBack && <Destination householdId={actor.householdId} options={options}
      value={destination} onChange={setDestination} quantity={valid ? Number(amount) : 0} planning={false} />}
    {action === "REMOVE" && <ExitReason trip={traveling} reason={reason} setReason={setReason} />}
    <footer>
      <button className="dinner-primary" type="button" disabled={!allowed} onClick={() => {
        if (!allowed) return
        void submit([{
          label: <><WineIdentity wine={wine} /><strong>{amount} · {stock.allLocationsById.has(row.source_location_id)
            ? place(stock.allLocationsById.get(row.source_location_id)!) : t("Unavailable location")}
            {puttingBack && " → " + place(stock.locationsById.get(destination)!)}</strong></>,
          input: { ...actor, wineId: row.wine_id, sourceLocationId: row.source_location_id, quantity: Number(amount),
            operationType: action === "OPEN" ? "REMOVE" : action,
            allocationId: row.id, allocationRevision: row.revision,
            destinationLocationId: puttingBack ? destination : undefined,
            removeReason: action === "OPEN" ? "DRANK" : action === "REMOVE" ? reason : undefined },
        }])
      }}>{t(action === "OPEN" ? "Confirm opening" : action === "REMOVE" ? "Confirm exit" :
        action === "ARRIVE" && destination !== row.source_location_id ? "Confirm arrival" :
          puttingBack ? "Confirm return" : action === "PICK_UP" ? "Confirm pickup" : "Confirm release")} · {amount}</button>
    </footer>
  </>
}

interface UndoTarget {
  wine_id: string; source_location_id: string; destination_location_id: string | null; quantity: number
}

// Subscribe only for the open dialog, never once per activity entry.
function UndoConfirmation({ householdId, operation, disabled, undo }: {
  householdId: string; operation: UndoTarget; disabled: boolean; undo: () => void
}) {
  const { t } = useLanguage()
  const stock = useCellarStock(householdId, true, operation.wine_id)
  const stale = stock.allRows.some(row => row.recheck_required &&
    (row.location_id === operation.source_location_id || row.location_id === operation.destination_location_id))
  return <>
    {(stock.error || stale) && <p role="alert">{t(stock.error ? "Stock unavailable" : "Wait for stock to refresh.")}</p>}
    <footer><button className="dinner-primary" type="button" disabled={disabled || stock.isLoading || !!stock.error || stale}
      onClick={undo}>{t("Confirm reversal")}</button></footer>
  </>
}

export function UndoMovement({ householdId, userId, deviceId, operationId, summary, operation }: Scope & {
  operationId: string; summary: string; operation: UndoTarget
}) {
  const { t } = useLanguage()
  const [open, setOpen] = useState(false)
  const [submitted, setSubmitted] = useState<string>()
  const [busy, setBusy] = useState(false)
  const [failed, setFailed] = useState(false)
  const lock = useRef(false)
  async function undo() {
    if (!deviceId || lock.current || submitted) return
    lock.current = true
    setBusy(true)
    try {
      setSubmitted(await queueMovement({
        householdId, userId, deviceId, undoOf: operationId, operationType: "UNDO", wineId: operation.wine_id,
        quantity: operation.quantity, sourceLocationId: operation.source_location_id,
        destinationLocationId: operation.destination_location_id,
      }))
      setOpen(false)
    } catch { setFailed(true) }
    finally { lock.current = false; setBusy(false) }
  }
  return submitted ? <UndoResult householdId={householdId} userId={userId} id={submitted} /> : <>
    <button className="movement-link" type="button" disabled={!deviceId} onClick={() => { setOpen(true); setFailed(false) }}>
      {t("Undo")}
    </button>
    {open && <Dialog title={t("Undo this movement?")} close={() => setOpen(false)} busy={busy}>
      <p>{summary}</p>
      <small>{t("The original stays in activity. The reversal requires unchanged stock and access.")}</small>
      {failed && <p role="alert">{t("Not queued. Recheck stock, position and access.")}</p>}
      <UndoConfirmation householdId={householdId} operation={operation} disabled={busy || failed || !deviceId} undo={() => void undo()} />
    </Dialog>}
  </>
}

function UndoResult({ householdId, userId, id }: Scope & { id: string }) {
  const { t } = useLanguage()
  const receipts = useQuery<Receipt>(movementReceiptQuery, [householdId, userId])
  return <small role="status">{receiptLabel(receipts.data.find(row => row.id === id), t)}</small>
}
