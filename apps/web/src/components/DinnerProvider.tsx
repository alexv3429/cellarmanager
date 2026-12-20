import { useQuery } from "@powersync/react"
import { useEffect, type ReactNode } from "react"
import { useLanguage } from "../i18n/useLanguage"
import { Dinner, useSessionChoices, type Opening } from "./DinnerContext"

// This scope is keyed by account, household and role in App. Never persist
// a previous account's choice or wine names in shared browser storage.
export function DinnerProvider({ householdId, userId, children }: {
  householdId: string; userId: string; children: ReactNode
}) {
  const dinner = useSessionChoices()
  return <Dinner.Provider value={dinner}>
    {children}
    {dinner.opening && <OpeningReceipt key={dinner.opening.id} householdId={householdId}
      userId={userId} opening={dinner.opening} dismiss={dinner.setOpening} />}
  </Dinner.Provider>
}

function OpeningReceipt({ householdId, userId, opening, dismiss }: {
  householdId: string; userId: string; opening: Opening; dismiss: (value: null) => void
}) {
  const { t } = useLanguage()
  const { data } = useQuery<{ status: string }>(
    "select status from inventory_operations where household_id = ? and user_id = ? and id = ?",
    [householdId, userId, opening.id],
  )
  const status = data[0]?.status
  const refused = status === "REJECTED" || status === "STOPPED"
  const accepted = status === "ACCEPTED"
  useEffect(() => {
    if (!accepted) return
    const timer = window.setTimeout(() => dismiss(null), 4200)
    return () => window.clearTimeout(timer)
  }, [accepted, dismiss])
  return <div className={"opening-receipt" + (refused ? " opening-receipt--error" : "")}
    role={refused ? "alert" : "status"}>
    <span><strong>{opening.cuvee} · {opening.place}</strong>
      {refused ? t("Opening refused. Check the stock and activity before trying again.")
        : accepted ? t("One bottle opened") : t("One bottle removed locally · awaiting sync")}</span>
    <button type="button" aria-label={t("Close")} onClick={() => dismiss(null)}><svg viewBox="0 0 16 16" width="14" height="14" aria-hidden="true"><path stroke="currentColor" strokeWidth="2" d="M2 2l12 12M2 14L14 2" /></svg></button>
  </div>
}
