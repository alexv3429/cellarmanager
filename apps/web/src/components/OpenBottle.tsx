import { useEffect, useId, useRef, useState } from "react"
import { createPortal } from "react-dom"
import { queueRemove, type ExpectedStock } from "../data/powersync/inventoryOperations"
import type { ProjectedHolding } from "../data/inventoryProjection"
import { useLanguage } from "../i18n/useLanguage"
import { useDinner, type Opening } from "./DinnerContext"
import type { InventoryLocationRow } from "./useCellarStock"
import { WineIdentity } from "./WineIdentity"

export function OpenBottle({ holding: preview, describedBy, place, location, deviceId, userId, disabled }: {
  describedBy?: string; holding: ProjectedHolding; place: string; location: InventoryLocationRow | undefined
  deviceId?: string; userId: string; disabled?: boolean
}) {
  const { t } = useLanguage()
  const { setOpenings, setLastOpening } = useDinner()
  const [reviewed, setReviewed] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState(false)
  const lock = useRef(false)
  const modal = useRef<HTMLDialogElement>(null)
  const title = useId()

  // Show live details, but authorize only the exact snapshot the user reviewed.
  const expected: ExpectedStock = {
    id: preview.id, producer: preview.producer, cuvee: preview.cuvee, vintage: preview.vintage,
    color: preview.color, format_ml: preview.format_ml, appellation: preview.appellation, area: preview.area,
    sweetness_category: preview.sweetness_category ?? null,
    location_code: preview.location_code, cellar_id: location?.cellar_id ?? "", cellar_name: location?.cellar_name ?? "",
    revision: preview.revision, quantity: preview.quantity, authoritative_quantity: preview.authoritative_quantity,
    pending: preview.pending_operation_count,
  }
  const snapshot = JSON.stringify([userId, deviceId, preview.household_id, preview.wine_id,
    preview.location_id, location?.id, location?.code, place, expected])
  const changed = reviewed !== null && reviewed !== snapshot
  const unavailable = disabled || !deviceId || preview.quantity < 1 || busy ||
    (location && (location.household_id !== preview.household_id || location.id !== preview.location_id ||
      location.code !== preview.location_code))

  useEffect(() => {
    if (reviewed && !modal.current?.open) modal.current?.showModal()
  }, [reviewed])

  function review() {
    setError(false)
    setReviewed(snapshot)
  }

  async function confirm() {
    if (!reviewed || !deviceId || unavailable || changed || error || lock.current) return
    lock.current = true
    setBusy(true)
    try {
      const id = await queueRemove({
        userId, deviceId, householdId: preview.household_id,
        wineId: preview.wine_id, sourceLocationId: preview.location_id,
        removeReason: "DRANK", quantity: 1, expected,
      })
      const opening: Opening = {
        id, wineId: preview.wine_id, locationId: preview.location_id, producer: preview.producer,
        cuvee: preview.cuvee, vintage: preview.vintage, color: preview.color, formatMl: preview.format_ml,
        place, status: "PENDING",
      }
      setLastOpening(opening)
      setOpenings((all) => [...all.filter((item) => item.id !== id), opening])
      modal.current?.close()
      setReviewed(null)
    } catch {
      setError(true)
    } finally {
      lock.current = false
      setBusy(false)
    }
  }

  return <>
    <button className="dinner-open" type="button" disabled={unavailable}
      title={!deviceId ? t("This browser is not registered for this household yet") : place}
      aria-label={t("Open one bottle at {place}", { place })} aria-describedby={describedBy}
      onClick={review}>{t("Open bottle")}</button>
    {reviewed && createPortal(<dialog className="opening-dialog" aria-labelledby={title} ref={modal}
      onCancel={(event) => { if (busy) event.preventDefault() }}
      onClose={() => setReviewed(null)}>
      <h2 id={title}>{t("Open one bottle?")}</h2>
      <WineIdentity wine={preview} />
      <p className="opening-dialog__place"><strong>{place}</strong>
        <span>{preview.quantity} → {Math.max(0, preview.quantity - 1)}</span></p>
      {!busy && (unavailable || error || changed) && <p role="alert">{t(changed
        ? "Bottle or location changed. Check the updated details and confirm again."
        : "Stock or access changed. Check this position before trying again.")}</p>}
      <div>
        <button type="button" disabled={busy} onClick={() => modal.current?.close()}>{t("Cancel")}</button>
        <button className="dinner-open" type="button" disabled={unavailable || (error && !changed)}
          onClick={changed ? review : () => void confirm()}>
          {changed ? t("Review") : t("Open at {code}", { code: preview.location_code })}
        </button>
      </div>
    </dialog>, document.body)}
  </>
}
