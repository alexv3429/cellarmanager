import type { WineCatalogEntry } from "../data/wineCatalog"
import { matchesDisplayedWine } from "../data/wineIdentityGuard"
import { useEffect, useState } from "react"
import { libraryRpc } from "../data/libraryDirectory"
import { useLanguage } from "../i18n/useLanguage"
import { useLibrary } from "./useLibrary"
import { useMaturitySnapshot } from "./useMaturity"

type Kind = "maturity" | "serving"
type Saved = { confirmation_token: string; saved: Record<string, unknown> }
type Recovery = { wine_identity_token?: string; wine_identity?: unknown; maturity: Saved | null; serving: Saved | null }

// A historical household override has no reliable identity snapshot. Show it
// as preserved history and require an owner to reaffirm it for this bottle.
export function WineOverrideRecovery({ displayedWine, wineId, householdId, userId, identityKey, isOnline, canManageCellar }: {
  displayedWine?: WineCatalogEntry; wineId: string; householdId: string; userId?: string; identityKey: string | null; isOnline: boolean; canManageCellar: boolean
}) {
  const { t } = useLanguage()
  const library = useLibrary()
  const { invalidate } = useMaturitySnapshot(householdId, userId)
  const [revision, setRevision] = useState(0)
  const request = JSON.stringify([wineId, householdId, userId, identityKey, isOnline, canManageCellar, library.version, revision])
  const [reply, setReply] = useState<{ request: string; data: Recovery } | null>(null)
  const [error, setError] = useState(false)
  const [busy, setBusy] = useState<Kind | null>(null)
  const candidate = reply?.request === request ? reply.data : null
  const recovery = candidate && matchesDisplayedWine(displayedWine, candidate.wine_identity, candidate.wine_identity_token, library.identity_tokens?.[wineId]) ? candidate : null
  useEffect(() => {
    if (!isOnline || !canManageCellar || identityKey === null) return
    let cancelled = false
    void libraryRpc<Recovery>("get_wine_override_recovery", { p_wine: wineId }).then((data) => {
      if (!cancelled) { setReply({ request, data }); setError(false) }
    }).catch(() => { if (!cancelled) setError(true) })
    return () => { cancelled = true }
  }, [wineId, identityKey, isOnline, canManageCellar, request])

  async function confirm(kind: Kind, saved: Saved) {
    setBusy(kind); setError(false)
    try {
      await libraryRpc("reconfirm_wine_override", { p_wine: wineId, p_kind: kind, p_confirmation_token: saved.confirmation_token })
      invalidate(); library.refresh(); setRevision((value) => value + 1)
    } catch { setError(true); setRevision((value) => value + 1) }
    finally { setBusy(null) }
  }
  if (!isOnline || !canManageCellar || (!recovery?.maturity && !recovery?.serving && !error)) return null
  const text = (value: unknown) => typeof value === "string" || typeof value === "number" ? String(value) : "—"
  return <section className="wine-override-recovery" aria-label={t("Saved guidance to review")}>
    <h3>{t("Saved guidance to review")}</h3>
    <p>{t("This earlier household guidance is preserved but is not used until its bottle identity is confirmed.")}</p>
    {error && <p role="alert">{t("Unable to verify saved guidance. Please try again.")}</p>}
    {recovery?.maturity && <div>
      <p>{t("Saved maturity window")}: {text(recovery.maturity.saved.first_trial_year)} · {text(recovery.maturity.saved.best_start_year)}–{text(recovery.maturity.saved.best_end_year)} · {text(recovery.maturity.saved.drink_by_year)} · {text(recovery.maturity.saved.storage_purpose)}</p>
      {recovery.maturity.saved.note ? <p>{text(recovery.maturity.saved.note)}</p> : null}
      <button type="button" disabled={busy !== null} onClick={() => void confirm("maturity", recovery.maturity!)}>{t("Use this window for this bottle")}</button>
    </div>}
    {recovery?.serving && <div>
      <p>{t("Saved serving guidance")}: {text(recovery.serving.saved.temperature_min_c)}–{text(recovery.serving.saved.temperature_max_c)} °C · {text(recovery.serving.saved.aeration_min_minutes)}–{text(recovery.serving.saved.aeration_max_minutes)} min · {text(recovery.serving.saved.method)}</p>
      {recovery.serving.saved.note ? <p>{text(recovery.serving.saved.note)}</p> : null}
      <button type="button" disabled={busy !== null} onClick={() => void confirm("serving", recovery.serving!)}>{t("Use this serving guidance for this bottle")}</button>
    </div>}
  </section>
}
