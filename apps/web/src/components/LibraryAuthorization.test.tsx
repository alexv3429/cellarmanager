// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { afterEach, expect, it, vi } from "vitest"
import { LibraryProvider } from "./LibraryProvider"
import { useLibrary } from "./useLibrary"
import { libraryRpc } from "../data/libraryDirectory"
import { getReceipts } from "../data/libraryDeposit"
import { pendingDocuments } from "../data/libraryOutbox"

vi.mock("../data/libraryDirectory", () => ({ libraryRpc: vi.fn() }))
vi.mock("../data/libraryDeposit", () => ({ getReceipts: vi.fn(), prepareDocument: vi.fn(), sendDocument: vi.fn() }))
vi.mock("../data/libraryOutbox", () => ({ acknowledgeDocument: vi.fn(), enqueueDocuments: vi.fn(), pendingDocuments: vi.fn() }))

function AuthorizationProbe() {
  const library = useLibrary()
  return <><output>{library.authorizationCurrent ? "current" : "withheld"}</output>
    <button onClick={library.refresh} type="button">Refresh</button></>
}

afterEach(() => { vi.resetAllMocks(); vi.unstubAllGlobals(); vi.useRealTimers() })

it("withholds protected source labels at their known deadline and on a failed refresh", async () => {
  vi.useFakeTimers()
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  vi.mocked(pendingDocuments).mockResolvedValue([])
  vi.mocked(getReceipts).mockResolvedValue([])
  const pending = Promise.withResolvers<never>()
  vi.mocked(libraryRpc).mockResolvedValueOnce({ version: "v1", wines: {},
    server_time: "2031-02-01T10:00:00Z", source_deadline: "2031-02-01T10:00:01Z" })
    .mockReturnValueOnce(pending.promise)
    .mockRejectedValueOnce(new Error("synthetic network failure"))
  const target = document.createElement("div")
  const root = createRoot(target)
  try {
    await act(async () => root.render(<LibraryProvider householdId="h" userId="u" isOnline>
      <AuthorizationProbe />
    </LibraryProvider>))
    expect(target.querySelector("output")?.textContent).toBe("current")
    await act(async () => { await vi.advanceTimersByTimeAsync(1001) })
    expect(target.querySelector("output")?.textContent).toBe("withheld")
    await act(async () => pending.resolve({ version: "v2", wines: {},
      server_time: "2031-02-01T10:00:01Z", source_deadline: "2031-02-01T11:00:00Z" } as never))
    expect(target.querySelector("output")?.textContent).toBe("current")
    await act(async () => target.querySelector<HTMLButtonElement>("button")!.click())
    expect(target.querySelector("output")?.textContent).toBe("withheld")
  } finally { await act(async () => root.unmount()) }
})

it.each(["blocked queue", "failed queue", "failed receipts", "blocked receipts", "denied receipts"])(
  "isolates %s while respecting explicit revocation", async fault => {
    vi.useFakeTimers()
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
    vi.stubGlobal("indexedDB", {})
    const stalled = new Promise<never>(() => {})
    vi.mocked(pendingDocuments).mockResolvedValue([])
    vi.mocked(getReceipts).mockResolvedValue([])
    if (fault === "blocked queue") vi.mocked(pendingDocuments).mockReturnValue(stalled)
    if (fault === "failed queue") vi.mocked(pendingDocuments).mockRejectedValue(new Error("Local storage unavailable"))
    if (fault === "failed receipts") vi.mocked(getReceipts).mockRejectedValue(new Error("Temporary outage"))
    if (fault === "blocked receipts") vi.mocked(getReceipts).mockReturnValue(stalled)
    if (fault === "denied receipts") vi.mocked(getReceipts).mockRejectedValue(new Error("Denied", { cause: { code: "42501" } }))
    const lease = { server_time: "2031-02-01T10:00:00Z", source_deadline: "2031-02-01T11:00:00Z" }
    vi.mocked(libraryRpc).mockResolvedValueOnce({ ...lease, version: "v1", wines: {} })
      .mockResolvedValue({ ...lease, version: "v1" })
    const target = document.createElement("div")
    const root = createRoot(target)
    try {
      await act(async () => root.render(<LibraryProvider householdId="h" userId="u" isOnline>
        <AuthorizationProbe />
      </LibraryProvider>))
      const state = () => target.querySelector("output")?.textContent
      expect(state()).toBe(fault === "denied receipts" ? "withheld" : "current")
      if (fault === "denied receipts") return
      await act(async () => vi.advanceTimersByTimeAsync(30001))
      expect(state()).toBe("current")
      expect(libraryRpc).toHaveBeenCalledTimes(2)
      expect(libraryRpc).toHaveBeenLastCalledWith("library_session", { p_since: "v1", p_household_id: "h" })
    } finally { await act(async () => root.unmount()) }
  },
)

it("does not adopt an expired payload and recovers automatically without sending its version", async () => {
  vi.useFakeTimers()
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  vi.mocked(getReceipts).mockResolvedValue([])
  const server_time = "2031-02-01T10:00:00Z"
  vi.mocked(libraryRpc)
    .mockResolvedValueOnce({ version: "expired", wines: {}, server_time, source_deadline: server_time })
    .mockRejectedValueOnce(new Error("Temporary session outage"))
    .mockResolvedValueOnce({ version: "current", wines: {}, server_time, source_deadline: "2031-02-01T11:00:00Z" })
  const target = document.createElement("div")
  const root = createRoot(target)
  try {
    await act(async () => root.render(<LibraryProvider householdId="h" userId="u" isOnline>
      <AuthorizationProbe />
    </LibraryProvider>))
    expect(target.querySelector("output")?.textContent).toBe("withheld")
    await act(async () => vi.advanceTimersByTimeAsync(2400))
    expect(target.querySelector("output")?.textContent).toBe("withheld")
    await act(async () => vi.advanceTimersByTimeAsync(4800))
    expect(libraryRpc).toHaveBeenLastCalledWith("library_session", { p_since: null, p_household_id: "h" })
    expect(target.querySelector("output")?.textContent).toBe("current")
  } finally { await act(async () => root.unmount()) }
})

it("does not extend authorization when a refresh remains pending past the prior deadline", async () => {
  vi.useFakeTimers()
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  vi.mocked(pendingDocuments).mockResolvedValue([])
  vi.mocked(getReceipts).mockResolvedValue([])
  const pending = Promise.withResolvers<never>()
  vi.mocked(libraryRpc).mockResolvedValueOnce({ version: "v1", wines: {},
    server_time: "2031-02-01T10:00:00Z", source_deadline: "2031-02-01T10:00:00.280Z" })
    .mockReturnValueOnce(pending.promise)
  const target = document.createElement("div")
  const root = createRoot(target)
  try {
    await act(async () => root.render(<LibraryProvider householdId="h" userId="u" isOnline>
      <AuthorizationProbe />
    </LibraryProvider>))
    expect(target.querySelector("output")?.textContent).toBe("current")
    await act(async () => target.querySelector<HTMLButtonElement>("button")!.click())
    expect(target.querySelector("output")?.textContent).toBe("withheld")
    await act(async () => { await vi.advanceTimersByTimeAsync(500) })
    expect(target.querySelector("output")?.textContent).toBe("withheld")
  } finally { await act(async () => root.unmount()) }
})
