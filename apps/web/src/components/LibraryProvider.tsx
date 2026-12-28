import { useCallback, useContext, useEffect, useRef, useState, type ReactNode } from "react"
import { getReceipts, prepareDocument, sendDocument, type Receipt } from "../data/libraryDeposit"
import { acknowledgeDocument, enqueueDocuments, pendingDocuments } from "../data/libraryOutbox"
import { libraryRpc } from "../data/libraryDirectory"
import { accessDenied, SnapshotContext } from "./useMaturity"
import { emptyLibrary, LibraryContext, type LibraryState } from "./useLibrary"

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
    let depositTimer: number
    let sessionRead = 0
    let revocations = 0

    function revoke() {
      revocations++
      sessionRead++
      replace(emptyLibrary)
      invalidate?.()
      setReceipts([])
      setAuthorizationCurrent(false)
      setLimited(true)
      window.clearTimeout(timer)
      timer = window.setTimeout(sync, 2400)
    }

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

    // A blocked IndexedDB open or receipt request must not hold the session
    // lease hostage. Only an explicit access denial crosses this boundary.
    async function deposits(attempt = 0) {
      let retry = false
      let changed = false
      const epoch = revocations
      try {
        try {
          const queue = typeof indexedDB === "undefined" ? [] : await pendingDocuments(scope)
          if (cancelled || epoch !== revocations) return
          setPending(queue.length)
          if (!isOnline) return
          for (const item of queue) {
            if (cancelled || epoch !== revocations) return
            try {
              await sendDocument(householdId, item)
              changed = true
              await acknowledgeDocument(item.id)
              if (!cancelled) setPending(n => Math.max(0, n - 1))
            } catch (error) {
              if (accessDenied(error)) throw error
              retry = true
            }
          }
        } catch (error) {
          if (accessDenied(error)) throw error
          retry = true
        }
        if (cancelled || !isOnline || epoch !== revocations) return
        if (changed) {
          setAuthorizationCurrent(false)
          void sync()
        }
        const list = await getReceipts(householdId)
        if (cancelled || epoch !== revocations) return
        if (!Array.isArray(list) || list.some(row => !row?.id || !row.created_at || !Array.isArray(row.conflicts))) throw new Error("Incomplete receipts")
        setReceipts(list)
      } catch (error) {
        if (cancelled) return
        if (accessDenied(error)) revoke()
        retry = true
      } finally {
        if (!cancelled && isOnline) {
          setRetrying(retry)
          depositTimer = window.setTimeout(() => void deposits(retry ? attempt + 1 : 0),
            retry ? Math.min(30000, 2400 * 2 ** Math.min(4, attempt)) : 30000)
        }
      }
    }

    async function sync() {
      if (!isOnline) { setAuthorizationCurrent(false); return }
      const read = ++sessionRead
      window.clearTimeout(timer)
      try {
        const startedAt = performance.now()
        const update = await libraryRpc<LibraryState>("library_session", {
          p_household_id: householdId, p_since: current.current.version || null,
        })
        if (cancelled || read !== sessionRead) return
        if (typeof update?.version !== "string" || !update.version || (update.version !== current.current.version &&
            (!update.wines || typeof update.wines !== "object" || Array.isArray(update.wines) ||
            Object.values(update.wines).some(row => !row?.version || !row.product_id || !row.traits) ||
            (update.maturity_versions !== undefined && (!update.maturity_versions || typeof update.maturity_versions !== "object" || Array.isArray(update.maturity_versions) ||
              Object.values(update.maturity_versions).some(value => typeof value !== "string" || !value)))))) {
          throw new Error("Incomplete library refresh")
        }
        const deadline = typeof update.source_deadline === "string" ? Date.parse(update.source_deadline) : NaN
        const serverTime = typeof update.server_time === "string" ? Date.parse(update.server_time) : NaN
        const remaining = deadline - serverTime - (performance.now() - startedAt)
        window.clearTimeout(expiryTimer)
        if (Number.isFinite(remaining) && remaining > 0) {
          if (update.version !== current.current.version) replace(update)
          setAuthorizationCurrent(true)
          expiryTimer = window.setTimeout(() => { setAuthorizationCurrent(false); refresh() }, Math.min(remaining, 2147483647))
        } else {
          throw new Error("Invalid or expired library authorization")
        }
        setLimited(false)
        failures = 0
      } catch (error) {
        if (cancelled || read !== sessionRead) return
        if (accessDenied(error)) { revoke(); return }
        setAuthorizationCurrent(false)
        setLimited(true)
        failures++
      } finally {
        if (!cancelled && read === sessionRead) {
          timer = window.setTimeout(sync, failures ? Math.min(30000, 1200 * 2 ** Math.min(5, failures)) : 30000)
        }
      }
    }
    function resume() { setAuthorizationCurrent(false); refresh() }
    function visible() { if (document.visibilityState === "visible") resume() }
    void sync()
    void deposits()
    window.addEventListener("focus", resume)
    document.addEventListener("visibilitychange", visible)
    return () => {
      cancelled = true
      window.clearTimeout(depositTimer)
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
