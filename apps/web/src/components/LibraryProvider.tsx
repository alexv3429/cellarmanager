import { useCallback, useContext, useEffect, useRef, useState, type ReactNode } from "react"
import { getReceipts, prepareDocument, sendDocument, type Receipt } from "../data/libraryDeposit"
import { acknowledgeDocument, enqueueDocuments, pendingDocuments } from "../data/libraryOutbox"
import { libraryRpc } from "../data/libraryDirectory"
import { SnapshotContext } from "./useMaturity"
import { emptyLibrary, LibraryContext, type LibraryState } from "./useLibrary"

function denied(error: unknown) {
  const reason = error instanceof Error && error.cause ? error.cause : error
  const code = typeof reason === "object" && reason && "code" in reason ? reason.code : undefined
  if (["42501", "28000", "PGRST301", "PGRST302", "PGRST303", "401", "403"].includes(String(code))) return true
  return error instanceof Error && /access denied|permission denied|not a member|membership is required|authentication is required|jwt expired|forbidden|unauthorized/i.test(error.message)
}

// Lives above navigation, within the account, role and household boundary.
// Keep drafts only until a durable acknowledgement. An uncertain reply can
// replay the exact same request because the server deduplicates by content.
export function LibraryProvider({ householdId, userId, isOnline, children }: {
  householdId: string; userId: string; isOnline: boolean; children: ReactNode
}) {
  const scope = JSON.stringify([userId, householdId])
  const snapshot = useContext(SnapshotContext)
  const forget = snapshot?.forgetWines
  const invalidate = snapshot?.invalidate
  const current = useRef(emptyLibrary)
  const [library, setLibrary] = useState(emptyLibrary)
  const [receipts, setReceipts] = useState<Receipt[]>([])
  const [pending, setPending] = useState(0)
  const [limited, setLimited] = useState(false)
  const [authorizationCurrent, setAuthorizationCurrent] = useState(false)
  const [retrying, setRetrying] = useState(false)
  const [failed, setFailed] = useState(false)
  const [revision, bump] = useState(0)
  const refresh = useCallback(() => { setAuthorizationCurrent(false); bump(n => n + 1) }, [])
  const mounted = useRef(false)
  useEffect(() => {
    mounted.current = true
    return () => { mounted.current = false }
  }, [])

  async function deposit(files: File[], correctionOf?: string) {
    setFailed(false)
    try {
      const items = []
      for (const file of files) items.push(await prepareDocument(file, scope, correctionOf))
      if (!mounted.current) return
      await enqueueDocuments(items)
      setPending(n => n + items.length)
      refresh()
    } catch { setFailed(true) }
  }

  useEffect(() => {
    let cancelled = false
    let timer: number
    let expiryTimer: number
    let failures = 0

    function replace(next: LibraryState) {
      const prior = current.current
      const changed = [...new Set([...Object.keys(prior.wines), ...Object.keys(next.wines),
        ...Object.keys(prior.maturity_versions ?? {}), ...Object.keys(next.maturity_versions ?? {})])]
        .filter(id => prior.wines[id]?.version !== next.wines[id]?.version ||
          prior.maturity_versions?.[id] !== next.maturity_versions?.[id])
      if (changed.length) forget?.(scope, changed)
      current.current = next
      setLibrary(next)
    }

    async function sync() {
      let retry = false
      try {
        const queue = typeof indexedDB === "undefined" ? [] : await pendingDocuments(scope)
        if (cancelled) return
        setPending(queue.length)
        if (!isOnline) { setAuthorizationCurrent(false); return }
        for (const item of queue) {
          if (cancelled) return
          try {
            await sendDocument(householdId, item)
            await acknowledgeDocument(item.id)
            if (!cancelled) setPending(n => Math.max(0, n - 1))
          } catch (error) {
            if (denied(error)) throw error
            retry = true
          }
        }
        if (cancelled) return
        const startedAt = performance.now()
        const update = await libraryRpc<LibraryState>("library_session", {
          p_household_id: householdId, p_since: current.current.version || null,
        })
        if (cancelled) return
        if (!update.version || (update.version !== current.current.version &&
            (!update.wines || Array.isArray(update.wines) ||
            Object.values(update.wines).some(row => !row?.version || !row.product_id || !row.traits) ||
            (update.maturity_versions !== undefined && (Array.isArray(update.maturity_versions) ||
              Object.values(update.maturity_versions).some(value => typeof value !== "string" || !value)))))) {
          throw new Error("Incomplete library refresh")
        }
        if (update.version !== current.current.version) replace(update)
        const deadline = typeof update.source_deadline === "string" ? Date.parse(update.source_deadline) : NaN
        const serverTime = typeof update.server_time === "string" ? Date.parse(update.server_time) : NaN
        const remaining = deadline - serverTime - (performance.now() - startedAt)
        window.clearTimeout(expiryTimer)
        if (Number.isFinite(remaining) && remaining > 0) {
          setAuthorizationCurrent(true)
          expiryTimer = window.setTimeout(() => { setAuthorizationCurrent(false); refresh() }, Math.min(remaining, 2147483647))
        } else setAuthorizationCurrent(false)
        const list = await getReceipts(householdId)
        if (cancelled) return
        if (!Array.isArray(list) || list.some(row => !row?.id || !row.created_at || !Array.isArray(row.conflicts))) throw new Error("Incomplete receipts")
        setReceipts(list)
        setLimited(false)
        setRetrying(retry)
        if (!retry) failures = 0
      } catch (error) {
        if (cancelled) return
        if (denied(error)) {
          replace(emptyLibrary)
          invalidate?.()
          setReceipts([])
        }
        setAuthorizationCurrent(false)
        setRetrying(true)
        setLimited(true)
        retry = true
      } finally {
        if (!cancelled && isOnline) {
          if (retry) failures++
          timer = window.setTimeout(sync, retry ? Math.min(30000, 1200 * 2 ** Math.min(5, failures)) : 30000)
        }
      }
    }
    function resume() { setAuthorizationCurrent(false); refresh() }
    function visible() { if (document.visibilityState === "visible") resume() }
    void sync()
    window.addEventListener("focus", resume)
    document.addEventListener("visibilitychange", visible)
    return () => {
      cancelled = true
      window.clearTimeout(timer)
      window.clearTimeout(expiryTimer)
      window.removeEventListener("focus", resume)
      document.removeEventListener("visibilitychange", visible)
    }
  }, [scope, householdId, isOnline, revision, forget, invalidate, refresh])

  return <LibraryContext.Provider value={{ ...library, online: isOnline, authorizationCurrent, receipts, pending, retrying, failed, limited, deposit, refresh }}>
    {children}
  </LibraryContext.Provider>
}
