import { useEffect, useId, useRef, useState } from "react"
import { createPortal } from "react-dom"
import { queueRemove } from "../data/powersync/inventoryOperations"
import type { ProjectedHolding } from "../data/inventoryProjection"
import { formatWineVolume } from "../data/wineCatalog"
import { useLanguage } from "../i18n/useLanguage"
import { useDinner } from "./DinnerContext"

export function OpenBottle({ holding, place, deviceId, userId, disabled }: {
  holding: ProjectedHolding; place: string; deviceId?: string; userId: string; disabled?: boolean
}) {
  const { t } = useLanguage()
  const { setOpening } = useDinner()
  const [preview, setPreview] = useState<ProjectedHolding | null>(null)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState(false)
  const lock = useRef(false)
  const modal = useRef<HTMLDialogElement>(null)
  const title = useId()
  const changed = preview && (preview.id !== holding.id || preview.location_id !== holding.location_id ||
    preview.wine_id !== holding.wine_id || preview.revision !== holding.revision ||
    preview.quantity !== holding.quantity || preview.pending_operation_count !== holding.pending_operation_count)
  useEffect(() => {
    if (preview) modal.current?.showModal()
  }, [preview])

  async function confirm() {
    if (!preview || !deviceId || disabled || changed || lock.current || holding.quantity < 1) return
    lock.current = true
    setBusy(true)
    try {
      const id = await queueRemove({
        userId, deviceId, householdId: preview.household_id,
        wineId: preview.wine_id, sourceLocationId: preview.location_id,
        removeReason: "DRANK", quantity: 1,
        expected: { revision: preview.revision, quantity: preview.quantity, pending: preview.pending_operation_count },
      })
      setOpening({ id, cuvee: preview.cuvee, place })
      modal.current?.close()
      setPreview(null)
    } catch {
      setError(true)
    } finally {
      lock.current = false
      setBusy(false)
    }
  }

  return <>
    <button className="dinner-open" type="button" disabled={disabled || !deviceId || holding.quantity < 1 || busy}
      title={!deviceId ? t("This browser is not registered for this household yet") : place}
      aria-label={t("Open one bottle at {place}", { place })}
      onClick={() => { setError(false); setPreview(holding) }}>{t("Open bottle")}</button>
    {preview && createPortal(<dialog className="opening-dialog" aria-labelledby={title} ref={modal}
      onCancel={(event) => { if (busy) event.preventDefault() }}
      onClose={() => setPreview(null)}>
      <h2 id={title}>{t("Open one bottle?")}</h2>
      <strong>{preview.cuvee} · {preview.vintage ?? t("NV")}</strong>
      <p>{preview.producer} · {formatWineVolume(preview.format_ml)}</p>
      <p className="opening-dialog__place"><strong>{place}</strong><span>{preview.quantity} → {preview.quantity - 1}</span></p>
      {(changed || error || !deviceId || disabled) && <p role="alert">{t("Stock or access changed. Check this position before trying again.")}</p>}
      <div>
        <button type="button" disabled={busy} onClick={() => modal.current?.close()}>{t("Cancel")}</button>
        <button className="dinner-open" type="button" disabled={busy || Boolean(changed) || error || !deviceId || disabled}
          onClick={() => void confirm()}>{t("Open at {code}", { code: preview.location_code })}</button>
      </div>
    </dialog>, document.body)}
  </>
}
