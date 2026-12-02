import { useState } from "react"

import { confirmProfileIdentityDecision, previewProfileIdentityDecision,
  type ProfileIdentityDecisionPreview, type ProfileIdentityMap } from "../data/drinkingWindowProfileExchange"
import { useLanguage } from "../i18n/useLanguage"
import { Notice } from "./Notice"

export function ConfirmProfileIdentities({ profileId, profileName, mapping, disabled }: {
  profileId: string; profileName: string; mapping: ProfileIdentityMap; disabled: boolean
}) {
  const { t } = useLanguage()
  const [preview, setPreview] = useState<ProfileIdentityDecisionPreview | null>(null)
  const [reason, setReason] = useState("")
  const [confirmed, setConfirmed] = useState(false)
  const [busy, setBusy] = useState(false)
  const [message, setMessage] = useState("")
  async function inspect() {
    setBusy(true); setMessage(""); setConfirmed(false)
    try { setPreview(await previewProfileIdentityDecision(profileId, mapping)) }
    catch (error) { setPreview(null); setMessage(error instanceof Error ? error.message : t("Unable to preview identities")) }
    finally { setBusy(false) }
  }
  async function save() {
    if (!preview) return
    setBusy(true); setMessage("")
    try {
      await confirmProfileIdentityDecision(profileId, mapping, preview.previewSha256, reason, confirmed)
      setPreview(null); setConfirmed(false); setMessage(t("Shared identities confirmed. No vintage or drinking date was created."))
    } catch (error) { setPreview(null); setMessage(error instanceof Error ? error.message : t("Unable to confirm identities")) }
    finally { setBusy(false) }
  }
  return <section>
    <p>{t("Confirm known producer and cuvée identities even when no vintage is listed. No cellar data is changed.")}</p>
    <button type="button" disabled={disabled || busy || !mapping.producer_id} onClick={() => void inspect()}>{t("Check shared identities")}</button>
    {preview ? <div>
      {preview.status === "ready" ? <>
        <p>{profileName} → {preview.producerName}</p>
        {preview.cuvees.length ? <ul>{preview.cuvees.map((item, index) => <li key={`${item.profileName}:${index}`}>
          {item.profileName} → {item.sharedName}
        </li>)}</ul> : <p>{t("Only the producer will be confirmed.")}</p>}
        <label>{t("Why are these identities the same?")}<textarea value={reason} maxLength={1000} disabled={busy}
          onChange={(event) => setReason(event.target.value)} /></label>
        <label className="drinking-window-profile-identity-confirm"><input type="checkbox" checked={confirmed} disabled={busy}
          onChange={(event) => setConfirmed(event.target.checked)} />{t("I checked these shared identities.")}</label>
        <button type="button" disabled={disabled || busy || !confirmed || reason.trim().length < 20}
          onClick={() => void save()}>{t("Confirm these shared identities")}</button>
      </> : <Notice role="alert" tone="warning">{t("These identities conflict with existing decisions or the selected producer. Review the mappings first.")}</Notice>}
    </div> : null}
    {message ? <Notice role="status">{t(message)}</Notice> : null}
  </section>
}
