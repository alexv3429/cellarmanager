import { useMemo, useRef, useState } from "react"
import { useQuery } from "@powersync/react"
import { countIdentity, matchesCountIdentity, type CountIdentity } from "../data/countIdentity"
import { physicalQuantity, type ProjectedHolding } from "../data/inventoryProjection"
import { saveRackCountDraft, type QueueMovementInput } from "../data/powersync/inventoryOperations"
import { matchesSearch } from "../data/searchFilters"
import { cleanWineText, formatWineVolume, type WineCatalogEntry } from "../data/wineCatalog"
import { useLanguage } from "../i18n/useLanguage"
import { WineIdentity } from "./WineIdentity"
import { type Actor, type MovementStock, type Receipt, destinationLimit, occupancy, place, receiptLabel } from "./movementModel"

interface CountProps {
  actor: Actor
  stock: MovementStock
  initialLocation?: string
  receipts: Receipt[]
  submit: (requests: { input: QueueMovementInput; label: string }[]) => Promise<{ id?: string }[]>
}
interface Observation {
  locationId: string
  wineId: string
  revision: number
  expected: number
  reviewedIdentity?: CountIdentity
  value: string
  label?: string
  requestId?: string
  reason?: string
}
interface SavedDraft { locationId: string; entries: Observation[] }
interface RecordRow { membership: string; content: string | null }

export function RackCount(props: CountProps) {
  const { t } = useLanguage()
  const { householdId, userId } = props.actor
  const draft = useQuery<RecordRow>(`
    select m.id as membership, d.content from household_members m
    left join rack_count_drafts d on d.membership_id=m.id and d.household_id=m.household_id and d.user_id=m.user_id
    where m.household_id=? and m.user_id=? and m.role='owner'
  `, [householdId, userId])
  if (draft.isLoading) return <p>{t("Loading…")}</p>
  if (draft.error || !draft.data[0]?.membership) return <p role="alert">{t("Owner access required")}</p>
  const saved = draft.data[0]
  let initial: SavedDraft
  try {
    initial = saved.content ? JSON.parse(saved.content) : { locationId: "", entries: [] }
    if (!Array.isArray(initial.entries)) throw Error()
  } catch {
    return <p role="alert">{t("Could not read the draft on this device.")}</p>
  }
  return <Editor {...props} key={saved.membership} membership={saved.membership} initial={initial} />
}

function observation(wineId: string, locationId: string, wine?: WineCatalogEntry, row?: ProjectedHolding): Observation {
  return {
    wineId, locationId, revision: row?.revision ?? 0, expected: row ? physicalQuantity(row) : 0, value: "",
    reviewedIdentity: wine && countIdentity(wine),
  }
}

function ReviewedWine({ identity }: { identity: CountIdentity }) {
  const { t } = useLanguage()
  const [producer, cuvee, vintage, color, format_ml, appellation, area] = identity
  return <details>
    <summary>{t("Wine at the time of the count")}</summary>
    <WineIdentity wine={{ producer, cuvee, vintage, color, format_ml, appellation, area }} />
  </details>
}

function delta(entry: Observation) {
  const n = Number(entry.value)
  return entry.value !== "" && Number.isInteger(n) && n >= 0 && n <= 2147483647 ? n - entry.expected : null
}

function Editor({ actor, stock, initialLocation, receipts, submit, membership, initial }: CountProps & {
  membership: string; initial: SavedDraft
}) {
  const { t } = useLanguage()
  const [draft, setDraft] = useState<SavedDraft>(() => ({
    ...initial, locationId: initialLocation || initial.locationId ||
      (stock.locations.length === 1 ? stock.locations[0].id : ""),
  }))
  const [saveError, setSaveError] = useState(false)
  const [saving, setSaving] = useState(false)
  const writes = useRef(Promise.resolve())
  const [search, setSearch] = useState("")
  const [limit, setLimit] = useState(20)
  const [adding, setAdding] = useState(false)
  const [failure, setFailure] = useState<string>()
  const [found, setFound] = useState<{ wineId: string; locationId: string; revision: number }>()
  const { locationId, entries } = draft
  const location = stock.locationsById.get(locationId)
  const wines = useMemo(() => new Map(stock.wines.map(w => [w.id, w])), [stock.wines])
  const used = useMemo(() => occupancy(stock.holdings), [stock.holdings])
  const rows = useMemo(() => new Map(stock.allRows.map(row => [row.location_id + "/" + row.wine_id, row])), [stock.allRows])
  const rowAt = (wine: string, rack = locationId) => rows.get(rack + "/" + wine)
  const here = entries.filter(entry => entry.locationId === locationId)
  const selected = new Map(here.map(entry => [entry.wineId, entry]))
  const ids = new Set(stock.allRows.filter(row => row.location_id === locationId && physicalQuantity(row) > 0)
    .map(row => row.wine_id))
  for (const wineId of selected.keys()) ids.add(wineId)

  function save(next: SavedDraft) {
    setDraft(next)
    setSaving(true)
    const write = writes.current.then(() => saveRackCountDraft(actor, membership, JSON.stringify(next)))
      .then(() => setSaveError(false), () => setSaveError(true))
    writes.current = write
    void write.then(() => { if (writes.current === write) setSaving(false) })
  }
  function change(...modified: Observation[]) {
    setFailure(undefined)
    const kept = entries.filter(item => !modified.some(next => next.locationId === item.locationId && next.wineId === item.wineId))
    save({ locationId, entries: [...kept, ...modified] })
  }
  function switchRack(id: string) {
    setAdding(false)
    setFound(undefined)
    setFailure(undefined)
    save({ ...draft, locationId: id })
  }
  function add(wine?: WineCatalogEntry) {
    const id = wine?.id ?? crypto.randomUUID()
    const line = observation(id, locationId, wine, rowAt(id))
    change(wine ? line : { ...line, label: cleanWineText(search) })
    setSearch("")
    setAdding(false)
    setLimit(20)
  }
  function check(entry: Observation) {
    const row = rowAt(entry.wineId, entry.locationId)
    const wine = wines.get(entry.wineId)
    if (!stock.locationsById.has(entry.locationId) || (!entry.label && !wine)) return "Unavailable position"
    if (row?.recheck_required) return "Wait for stock to refresh."
    if (wine && !entry.label && !entry.reviewedIdentity) return "Recheck the wine for this older count."
    if (wine && !entry.label && !matchesCountIdentity(wine, entry.reviewedIdentity)) {
      return "Wine changed. Recheck this bottle."
    }
    if (row?.pending_operation_count || stock.pendingNewWineIds.has(entry.wineId)) return "Wait for pending movements before counting."
    if ((row?.revision ?? 0) !== entry.revision || (row ? physicalQuantity(row) : 0) !== entry.expected) {
      return "Stock changed. Recheck this position."
    }
    if (entry.value && Number(entry.value) < (row?.held_quantity ?? 0)) return "Resolve the bottles reserved here first."
    return null
  }
  async function send(entry: Observation, input: QueueMovementInput, paired?: Observation) {
    const [result] = await submit([{ input, label: place(location!) }])
    if (!result?.id) { setFailure(entry.wineId); return }
    change(...(paired ? [entry, paired] : [entry]).map(line => ({ ...line, requestId: result.id })))
    setFound(undefined)
  }
  function renderRow(wineId: string) {
    const wine = wines.get(wineId)
    const row = rowAt(wineId)
    const current = observation(wineId, locationId, wine, row)
    const item = selected.get(wineId) ?? current
    const changeBy = delta(item)
    const receipt = item.requestId && receipts.find(r => r.id === item.requestId)
    const settled = receipt && receipt.status === "ACCEPTED"
    const checking = !!item.requestId && (!receipt || receipt.status === "PENDING")
    const issue = receipt && receipt.error_code === "WINE_CHANGED" ? "Wine changed. Recheck this bottle." : check(item)
    const changed = issue === "Wine changed. Recheck this bottle." || issue === "Recheck the wine for this older count."
    const recheck = !settled && (item.requestId || changed || issue === "Stock changed. Recheck this position.")
    const count = row ? physicalQuantity(row) : 0
    const signed = changeBy === null ? "" : (changeBy > 0 ? "+" : "") + changeBy
    const limited = location && changeBy && changeBy > 0 ?
      destinationLimit(location, used.get(locationId) ?? 0, [wine?.format_ml ?? 750], changeBy) : null
    const peers = entries.filter(other => other.wineId === wineId && other.locationId !== locationId && !other.requestId)
    const pairs = peers.filter(other => changeBy && delta(other) === -changeBy)
    const moving = found?.wineId === wineId
    const target = moving ? stock.locationsById.get(found.locationId) : undefined
    // A surplus already confirmed on its own cannot be reused as a transfer.
    const other = entries.find(peer => peer.wineId === wineId && peer.locationId === target?.id && peer.value !== "")
    const targetRow = target && rowAt(wineId, target.id)
    const blockedTarget = target && (targetRow?.recheck_required || (targetRow?.revision ?? 0) !== found?.revision || targetRow?.pending_operation_count ||
      (other && (other.requestId || delta(other) !== -(changeBy ?? 0) || check(other))))
    const blocked = !actor.deviceId || !!issue || checking || !!item.requestId || !changeBy || !!limited?.blocked
    const request = { ...actor, wineId, sourceLocationId: locationId, sourceRevision: item.revision,
      reviewedIdentity: item.reviewedIdentity, quantity: Math.abs(changeBy ?? 0) }
    return <div key={wineId} className="movement-line">
      {wine ? <WineIdentity wine={wine} /> : <strong>{item.label ?? t("Wine unavailable")}</strong>}
      {(changed || !wine) && item.reviewedIdentity && <ReviewedWine identity={item.reviewedIdentity} />}
      {!wine && item.label && <small>{t("Private label · 75 cl · identify later")}</small>}
      <div className="movement-balance">
        <span>{t("In rack")} · {count}{!!row?.held_quantity && " · " + t("Reserved here · {count}", { count: String(row.held_quantity) })}</span>
        <label className="movement-quantity">{t("Counted")}
          <input type="number" step={1} min={0} max={2147483647} inputMode="numeric"
            disabled={!!item.requestId || !!recheck || row?.recheck_required} value={item.value} placeholder="—"
            onChange={event => {
              setFound(undefined)
              change({ ...item, value: event.target.value })
            }} />
        </label>
      </div>
      {changeBy != null && !item.requestId && <strong>{t("Difference")} · {signed}</strong>}
      {item.requestId && <span role="status">{receiptLabel(receipt || undefined, t)}</span>}
      {!settled && !checking && issue && <p role="alert">{t(issue)}</p>}
      {failure === wineId && <p role="alert">{t("Not queued. Recheck stock, position and access.")}</p>}
      {(recheck || settled) && !checking && <button type="button" className="movement-link"
        disabled={row?.recheck_required || !!row?.pending_operation_count || !wine && !item.label}
        onClick={() => change({ ...current, label: wine ? undefined : item.label })}>{t("Count again")}</button>}
      {!item.requestId && !issue && !!changeBy && <>
        {!!limited?.reason && <p role="alert">{t(limited.reason)}</p>}
        {changeBy < 0 && !moving && <button type="button" onClick={() => {
          const id = pairs.length === 1 ? pairs[0].locationId : ""
          setFound({ wineId, locationId: id, revision: rowAt(wineId, id)?.revision ?? 0 })
        }}>{t("Found elsewhere")}</button>}
        {pairs.length > 0 && changeBy > 0 && <>
          <small>{t("Matching shortage · check for a move first.")}</small>
          {pairs.map(pair => {
            const origin = stock.locationsById.get(pair.locationId)
            return origin && <button type="button" key={pair.locationId} onClick={() => {
              switchRack(pair.locationId)
              setFound({ wineId, locationId, revision: item.revision })
            }}>{t("Review move from {place}", { place: place(origin) })}</button>
          })}
        </>}
        {moving && changeBy < 0 ? <>
          <label>{t("Destination")}<select value={target?.id ?? ""} onChange={e => setFound({
            wineId, locationId: e.target.value, revision: rowAt(wineId, e.target.value)?.revision ?? 0,
          })}>
            <option value="">{t("Select a destination location")}</option>
            {stock.locations.filter(otherRack => otherRack.id !== locationId).map(rack => {
              const limit = destinationLimit(rack, used.get(rack.id) ?? 0, [wine?.format_ml ?? 750], -changeBy)
              const stale = rowAt(wineId, rack.id)?.recheck_required
              return <option key={rack.id} value={rack.id} disabled={stale || limit.blocked}>
                {place(rack)}{stale ? " · " + t("Wait for stock to refresh.") : limit.reason && " · " + t(limit.reason)}
              </option>
            })}
          </select></label>
          {target && <span>{place(target)} · {targetRow ? physicalQuantity(targetRow) : 0} → {(targetRow ? physicalQuantity(targetRow) : 0) - changeBy}</span>}
          {!!blockedTarget && <p role="alert">{t("Check the count at the destination before moving.")}</p>}
          <div className="movement-balance">
            <button type="button" className="movement-link" onClick={() => setFound(undefined)}>{t("Cancel")}</button>
            <button type="button" disabled={blocked || !target || !!blockedTarget || destinationLimit(target, used.get(target.id) ?? 0,
              [wine?.format_ml ?? 750], -changeBy).blocked} className="dinner-primary" onClick={() => {
              if (target) void send(item, { ...request, operationType: "MOVE", destinationLocationId: target.id,
                destinationRevision: found.revision }, other)
            }}>{t("Confirm move")} · {-changeBy}</button>
          </div>
        </> : !pairs.length && <>
          <label>{t("Reason")}<select value={item.reason ?? "unknown"} onChange={e => change({ ...item, reason: e.target.value })}>
            <option value="unknown">{t("Unknown cause")}</option>
            <option value="recount">{t("Recount")}</option>
          </select></label>
          <button type="button" className="dinner-primary" disabled={blocked} onClick={() => void send(item, {
            ...request, operationType: "COUNT", label: item.label, reason: item.reason ?? "unknown",
            expectedQuantity: item.expected, observed: Number(item.value),
          })}>{t("Confirm adjustment")} · {signed}</button>
        </>}
      </>}
      {selected.has(wineId) && !checking && <button type="button" className="movement-link" onClick={() => {
        setFound(undefined)
        save({ locationId, entries: entries.filter(line => line !== item) })
      }}>{t(settled ? "Clear verified count" : "Clear observation")}</button>}
    </div>
  }
  const eligible = adding && stock.wines.filter(w => !ids.has(w.id) && !rowAt(w.id)?.recheck_required && !stock.pendingNewWineIds.has(w.id) &&
    matchesSearch([w.producer, w.cuvee, w.vintage, w.color, w.appellation, formatWineVolume(w.format_ml)], search))
  return <>
    <label>{t("Rack")}<select value={location ? locationId : ""} onChange={e => switchRack(e.target.value)}>
      <option value="">{t("Choose a rack")}</option>
      {stock.locations.map(item => <option key={item.id} value={item.id}>
        {place(item)}{entries.some(entry => entry.locationId === item.id) && " · " + t("Draft")}
      </option>)}
    </select></label>
    {saveError ? <p role="alert">{t("Could not save this draft on this device.")}</p> :
      <small>{t(saving ? "Saving…" : "Draft on this device")}</small>}
    {!!locationId && !location && <p role="alert">{t("Unavailable location")}</p>}
    {location && <>
      <small>{t("Count reserved bottles in the rack. Leave unchecked lines blank.")}</small>
      <strong>{place(location)} · {used.get(locationId) ?? 0} {t("in rack")}</strong>
      {Array.from(ids, renderRow)}
      {!ids.size && <small>{t("No bottles here.")}</small>}
      <button type="button" aria-expanded={adding} className="movement-link" onClick={() => setAdding(!adding)}>
        {t("Found another wine")}
      </button>
      {eligible && <div className="movement-picker">
        <input type="search" aria-label={t("Search wines")} value={search} placeholder={t("Wine, producer, year, position…")}
          onChange={e => { setSearch(e.target.value); setLimit(20) }} />
        {eligible.slice(0, limit).map(wine => <button key={wine.id} type="button" onClick={() => add(wine)}>
          <WineIdentity wine={wine} />
        </button>)}
        {eligible.length > limit && <button type="button" onClick={() => setLimit(limit + 20)}>{t("Show more wines")}</button>}
        {cleanWineText(search) && cleanWineText(search).length <= 256 &&
          <button type="button" onClick={() => add()}>{t("Keep as private label")}</button>}
      </div>}
    </>}
  </>
}
