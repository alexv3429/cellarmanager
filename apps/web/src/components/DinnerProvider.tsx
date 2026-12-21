import { useQuery } from "@powersync/react"
import { useEffect, useRef, useState, type ReactNode } from "react"
import { appearanceLabel, wineAppearance } from "../data/wineAppearance"
import { formatWineVolume } from "../data/wineCatalog"
import { useLanguage } from "../i18n/useLanguage"
import { Dinner, useSessionChoices, type Opening } from "./DinnerContext"
import { useCellarStock } from "./useCellarStock"

interface Scope {
  householdId: string
  userId: string
  canManageInventory?: boolean
}

type OpeningProps = { opening: Opening; setOpenings: ReturnType<typeof useSessionChoices>["setOpenings"] }
const refused = (item: Opening) => item.status === "REJECTED" || item.status === "STOPPED"

// Only the first activation time and opaque dismissed operation UUIDs are
// persisted. Keep account, location and wine details in the existing journal.
const dismissalKey = (id: string) => "cellarmanager:opening:seen:" + id
const startKey = "cellarmanager:opening:since"

export function DinnerProvider(props: Scope & { children: ReactNode }) {
  return <Session key={JSON.stringify([props.householdId, props.userId, props.canManageInventory])} {...props} />
}

function Session({ householdId, userId, canManageInventory, children }: Scope & { children: ReactNode }) {
  const dinner = useSessionChoices()
  const { openings, setOpenings } = dinner
  const dismissed = useRef(new Set<string>())
  const receipt = openings.find(refused) ?? openings.findLast((item) => !item.hidden)
  return <Dinner.Provider value={dinner}>
    {children}
    {canManageInventory && <OpeningHistory householdId={householdId} userId={userId}
      setOpenings={setOpenings} dismissed={dismissed} />}
    {canManageInventory !== false && openings.map((opening) => opening.status === "PENDING" &&
      <OpeningStatus key={opening.id} householdId={householdId} userId={userId}
        opening={opening} setOpenings={setOpenings} setLastOpening={dinner.setLastOpening} />)}
    {canManageInventory !== false && receipt && <OpeningReceipt key={receipt.id} householdId={householdId} latest={receipt.id === dinner.lastOpening?.id}
      opening={receipt} setOpenings={setOpenings} dismissed={dismissed} />}
  </Dinner.Provider>
}

type Dismissals = { dismissed: { current: Set<string> } }

// Reattach to outstanding removals on reload and recover refusals that arrived
// while away. A successful historical operation never reopens a notice.
function OpeningHistory({ householdId, userId, setOpenings, dismissed }: Scope & Dismissals &
  Pick<OpeningProps, "setOpenings">) {
  const [since] = useState(() => {
    try { return localStorage.getItem(startKey) ?? new Date().toISOString() }
    catch { return new Date().toISOString() }
  })
  useEffect(() => {
    try { localStorage.setItem(startKey, since) } catch { /* Session-only tracking. */ }
  }, [since])

  const { data } = useQuery<Opening>(`
    select o.id, o.wine_id as wineId, o.source_location_id as locationId, o.status,
      o.quantity, case when o.remove_reason = 'DRANK' then 0 else 1 end as otherRemoval,
      w.cuvee, w.producer, w.vintage, w.color, w.format_ml as formatMl,
      c.name || ' / ' || l.code as place
    from inventory_operations o
    join wines w on w.household_id = o.household_id and w.id = o.wine_id
    join locations l on l.household_id = o.household_id and l.id = o.source_location_id
    join cellars c on c.household_id = o.household_id and c.id = l.cellar_id
    where o.household_id = ? and o.user_id = ? and o.operation_type = 'REMOVE'
      and json_extract(o.movement, '$.allocation_id') is null
      and ((o.remove_reason = 'DRANK' and o.status = 'PENDING')
        or (o.status in ('REJECTED','STOPPED') and coalesce(o.error_code, '') <> 'USER_CANCELLED'
          and coalesce(julianday(o.received_at_server), julianday(o.created_at_client)) >= julianday(?)))
      and not exists (select 1 from inventory_upload_receipts r where r.id = o.id
        and r.household_id = o.household_id and r.user_id = o.user_id and r.status = 'STOPPED')
      and exists (select 1 from household_members m where m.household_id = o.household_id
        and m.user_id = o.user_id and m.role = 'owner')
    order by o.created_at_client, o.id
  `, [householdId, userId, since])

  useEffect(() => {
    const unseen = data.filter((item) => {
      if (!item.id || dismissed.current.has(item.id)) return false
      try { return !localStorage.getItem(dismissalKey(item.id)) } catch { return true }
    })
    if (!unseen.length) return
    setOpenings((all) => {
      const known = new Set(all.map(({ id }) => id))
      const fresh = unseen.filter(({ id }) => !known.has(id))
      return fresh.length ? [...all, ...fresh] : all
    })
  }, [data, dismissed, setOpenings])
  return null
}

// Each in-flight request keeps its own subscription, even if a newer receipt
// is visible or the local notice has been closed. Resolve it by operation ID.
function OpeningStatus({ householdId, userId, opening, setOpenings, setLastOpening }: Scope & OpeningProps &
  Pick<ReturnType<typeof useSessionChoices>, "setLastOpening">) {
  const { data } = useQuery<{ status: Opening["status"] | "CANCELLED" }>(`
    select case when status = 'STOPPED' then 'CANCELLED' else status end as status from inventory_upload_receipts
      where household_id = ? and user_id = ? and id = ? and status in ('STOPPED','REJECTED')
    union all
    select case when error_code = 'USER_CANCELLED' then 'CANCELLED' else status end
      from inventory_operations where household_id = ? and user_id = ? and id = ?
    limit 1`,
    [householdId, userId, opening.id, householdId, userId, opening.id],
  )
  const status = data[0]?.status
  useEffect(() => {
    if (!status || status === "PENDING") return
    setLastOpening((last) => {
      if (last?.id !== opening.id) return last
      return status === "ACCEPTED" ? { ...last, status } : null
    })
    setOpenings((all) => all.flatMap((item) => {
      if (item.id !== opening.id) return [item]
      if (status === "CANCELLED" || (item.hidden && status === "ACCEPTED")) return []
      return [{ ...item, status, hidden: false }]
    }))
  }, [opening.id, status, setOpenings, setLastOpening])
  return null
}

function OpeningReceipt({ householdId, opening, setOpenings, dismissed, latest }: OpeningProps & Dismissals & {
  householdId: string; latest: boolean
}) {
  const { t } = useLanguage()
  const accepted = opening.status === "ACCEPTED"
  const failed = refused(opening)
  const { id } = opening
  const stock = useCellarStock(householdId, true, opening.wineId)
  const balances = stock.holdings.filter((item) => item.household_id === householdId &&
    item.wine_id === opening.wineId && item.quantity > 0 && !item.recheck_required &&
    stock.locationsById.get(item.location_id)?.household_id === householdId)
  const elsewhere = failed || stock.error || stock.isLoading || balances.some((item) => item.location_id === opening.locationId)
    ? 0 : balances.reduce((sum, item) => sum + item.quantity, 0)
  useEffect(() => {
    if (!accepted) return
    const timer = window.setTimeout(() => setOpenings((all) => all.filter((item) => item.id !== id)), 4200)
    return () => window.clearTimeout(timer)
  }, [accepted, id, setOpenings])

  function dismiss() {
    if (failed) {
      dismissed.current.add(id)
      try { localStorage.setItem(dismissalKey(id), "1") } catch { /* Session-only dismissal. */ }
    }
    setOpenings((all) => opening.status === "PENDING"
      ? all.map((item) => item.id === id ? { ...item, hidden: true } : item)
      : all.filter((item) => item.id !== id))
  }

  return <div className={"opening-receipt" + (failed ? " opening-receipt--error" : "")}
    data-latest={latest} role={failed ? "alert" : "status"}>
    <span><strong>{opening.cuvee} {opening.vintage ?? t("NV")} · {opening.place}</strong>
      {failed && <strong>{[opening.producer, appearanceLabel(wineAppearance({ color: opening.color }), t),
        opening.formatMl && formatWineVolume(opening.formatMl)].filter(Boolean).join(" · ")}</strong>}
      {failed ? t(opening.otherRemoval
        ? "Removal refused. Check the stock and activity before trying again."
        : "Opening refused. Check the stock and activity before trying again.")
        : opening.quantity && opening.quantity > 1
          ? t(accepted ? "{count} bottles opened" : "{count} bottles removed locally · awaiting sync",
              { count: String(opening.quantity) })
          : accepted ? t("One bottle opened") : t("One bottle removed locally · awaiting sync")}
      {elsewhere > 0 && <strong>{t(elsewhere === 1 ? "{count} bottle elsewhere" : "{count} bottles elsewhere",
        { count: String(elsewhere) })}</strong>}</span>
    <button type="button" aria-label={t("Close")} onClick={dismiss}><svg viewBox="0 0 16 16" width="14" height="14" aria-hidden="true"><path stroke="currentColor" strokeWidth="2" d="M2 2l12 12M2 14L14 2" /></svg></button>
  </div>
}
