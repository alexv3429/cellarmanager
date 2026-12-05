import { useEffect, useState } from "react"
import { getReviewedPlaceIdentity, getReviewedProfileMappings, listFullProfileExchanges, suggestProfileIdentities,
  type FullProfileImport } from "../data/drinkingWindowProfileExchange"
import { useLanguage } from "../i18n/useLanguage"
import { Notice } from "./Notice"

type Task = { profile: FullProfileImport; producer: boolean; ambiguous: number; place: boolean }
export function ImportedIdentityTasks({ isOnline, onOpen }: { isOnline: boolean; onOpen: (profileId: string) => void }) {
  const { t } = useLanguage()
  const [tasks, setTasks] = useState<Task[] | null>(null)
  const [failed, setFailed] = useState(0)
  useEffect(() => {
    if (!isOnline) return
    let cancelled = false
    void (async () => {
      try {
        const profiles = await listFullProfileExchanges(), found: Task[] = []
        let failures = 0
        for (let offset = 0; offset < profiles.length; offset += 5) {
          const batch = await Promise.all(profiles.slice(offset, offset + 5).map(async (profile) => {
            try {
              if (profile.kind !== "producer") {
                const place = await getReviewedPlaceIdentity(profile.id)
                return place.status === "none" || place.status === "conflict" ? { profile, producer: false, ambiguous: 0, place: true } : null
              }
              const [reviewed, suggestions] = await Promise.all([getReviewedProfileMappings(profile), suggestProfileIdentities(profile)])
              const ambiguous = suggestions.ambiguousCuvees.filter((key) => !reviewed.cuvees?.[key]).length
              return !reviewed.producer_id || ambiguous ? { profile, producer: !reviewed.producer_id, ambiguous, place: false } : null
            } catch { failures++; return null }
          }))
          found.push(...batch.filter((item): item is Task => item !== null))
          if (cancelled) return
        }
        if (!cancelled) { setTasks(found); setFailed(failures) }
      } catch { if (!cancelled) { setTasks([]); setFailed(1) } }
    })()
    return () => { cancelled = true }
  }, [isOnline])
  return <section><h4>{t("Imported identities to check")}</h4>
    <p>{t("These profiles have unconfirmed identities or possible ambiguities. Other missing matches may appear when examining each profile.")}</p>
    {tasks === null ? <p role="status">{t("Checking imported identities…")}</p> : <>
      {tasks.length ? <ul className="drinking-window-review-list">{tasks.map((task) => <li key={task.profile.id}>
        <button type="button" onClick={() => onOpen(task.profile.id)}>{task.profile.name} · {task.profile.datasetVersion}</button>
        <span>{[task.producer ? t("Producer identity to check") : "", task.place ? t("Place identity to check") : "",
          task.ambiguous ? t("{count} ambiguous cuvées", { count: String(task.ambiguous) }) : ""].filter(Boolean).join(" · ")}</span>
      </li>)}</ul> : !failed ? <p>{t("No imported identity checks found.")}</p> : null}
      {failed ? <Notice role="alert" tone="warning">{t("Some imported profiles could not be checked; the list may be incomplete.")}</Notice> : null}
    </>}
  </section>
}
