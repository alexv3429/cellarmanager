// @vitest-environment jsdom
import { act } from "react"
import { createRoot, type Root } from "react-dom/client"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import example from "../../../../docs/examples/producer-research-1.2.json"
import { prepareDocument, type Receipt } from "../data/libraryDeposit"
import { readLibraryLink, searchLibrary } from "../data/libraryDirectory"
import { acknowledgeDocument, enqueueDocuments, pendingDocuments, type PendingDocument } from "../data/libraryOutbox"
import { supabase } from "../data/supabase"
import { appearanceLabel, wineAppearance } from "../data/wineAppearance"
import { LibraryProvider } from "./LibraryProvider"
import { LibraryView } from "./LibraryView"
import { useLibrary } from "./useLibrary"

vi.mock("../data/supabase", () => ({ supabase: { rpc: vi.fn() } }))
vi.mock("../data/libraryOutbox", () => ({
  acknowledgeDocument: vi.fn(), pendingDocuments: vi.fn(), enqueueDocuments: vi.fn(),
}))
const rpc = vi.mocked(supabase.rpc)
const scope = JSON.stringify(["account", "house"])
const title = "Château du Colombier"
const opinion = { product_id: "one", product: "Petit Matin", vintage: 2017, format_ml: 750, color: "red",
  opinions: [2019, 2029].map(y => ({ payload: { best_start_year: y, best_end_year: y + 3 },
    sources: [{ title: "Journal " + y, url: "https://example.invalid/" + y }] })) }
const receipt: Receipt = { id: "doc", title, filename: "file.json", created_at: "2026-03-19", shared_count: 2,
  status: "shared", conflicts: [opinion], issue: null }
const invalid: Receipt = { ...receipt, id: "bad", status: "invalid", filename: "secret-id.json",
  shared_count: 0, conflicts: [], issue: { open: true, aside: false, code: "missing_source", subject: "Cuvée E" } }
const lease = { server_time: "2030-01-01T10:00:00Z", source_deadline: "2030-01-01T11:00:00Z" }
const session = { ...lease, version: "one", wines: { a: { product_id: "1", version: "active", traits: { color: "red" } } } }
let host: HTMLDivElement
let root: Root
function response(data: unknown, error: unknown = null) {
  return Promise.resolve({ data, error }) as unknown as ReturnType<typeof supabase.rpc>
}
function Probe() {
  const { wines } = useLibrary()
  return <output>{wines.a?.version ?? "empty"}</output>
}
async function render(online = true) {
  await act(async () => root.render(<LibraryProvider householdId="house" userId="account" isOnline={online}>
    <Probe /><LibraryView householdId="house" isOnline={online} /></LibraryProvider>))
}
const focus = async () => { await act(async () => { window.dispatchEvent(new Event("focus")) }) }
beforeEach(() => {
  vi.useFakeTimers()
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  vi.stubGlobal("indexedDB", {})
  vi.mocked(pendingDocuments).mockResolvedValue([])
  rpc.mockImplementation(name => response(name === "library_session" ? session : [receipt]))
  host = document.createElement("div")
  document.body.appendChild(host)
  root = createRoot(host)
})
afterEach(async () => {
  await act(async () => root.unmount())
  host.remove()
  vi.resetAllMocks()
  vi.unstubAllGlobals()
  vi.useRealTimers()
})

describe("Documentary research and private stock", () => {
  it("isolates unexpected fields and unreadable bytes before queuing, including an offline selection", async () => {
    const file = (text: string) => ({ name: "x.json", size: text.length, text: async () => text }) as File
    const accepted = await prepareDocument(file("\uFEFF" + JSON.stringify(example)), scope)
    expect(accepted.document).toEqual(example)
    expect(accepted.scope).toBe(scope)
    for (const bad of ["{", "bottles,location\n10,A3", JSON.stringify({ ...example, price: 42 }),
      JSON.stringify({ ...example, editions: [{ ...example.editions[0], status: "non_vintage" }] })]) {
      expect((await prepareDocument(file(bad), scope)).document).toBeNull()
    }
    expect(rpc).not.toHaveBeenCalled()
  })

  it("composes independent characteristics without promoting sweet or inventing a colour", () => {
    const merged = wineAppearance({ color: "orange" }, { sparkling: true, sweetness: "sweet", fortification: "muted" })
    expect(merged).toMatchObject({ tint: "orange", method: "mutage", sweetness: "sweet", sparkling: true })
    expect(appearanceLabel(merged, s => s)).not.toContain("Lusciously")
    expect(wineAppearance({ color: "other" }, { sparkling: false, sweetness: null }).tint).toBeUndefined()
    expect(wineAppearance({ color: "white" }, { sweetness: "liquoreux" }).sweetness).toBe("liquoreux")
  })

  it("distinguishes no reference, a link with no summary, and an interrupted read", async () => {
    rpc.mockImplementationOnce(() => response({ status: "absent", token: "one", facts: [] }))
    expect((await readLibraryLink("wine")).status).toBe("absent")
    rpc.mockImplementationOnce(() => response({ status: "linked", token: "two", product: { product_id: "one" }, facts: [] }))
    expect((await readLibraryLink("wine")).status).toBe("linked")
    rpc.mockImplementationOnce(() => response({ status: "linked", token: "partial" }))
    await expect(readLibraryLink("wine")).rejects.toThrow("Incomplete")
    rpc.mockImplementationOnce(() => response({ items: [], places: [], complete: false, version: "old" }))
    await expect(searchLibrary("house", "query")).rejects.toThrow("Incomplete")
    rpc.mockImplementationOnce(() => response({ items: [], places: [], complete: true, version: "new" }))
    await expect(searchLibrary("house", "query", null, 30, "old")).rejects.toThrow("Incomplete")
  })

  it("only requests information for the unresolved file and deduplicates disputes by scope", async () => {
    rpc.mockImplementation(name => response(name === "library_session" ? session :
      [invalid, receipt, { ...receipt, id: "duplicate" }]))
    await render()
    expect(host.querySelectorAll(".library-issue")).toHaveLength(1)
    expect(host.querySelectorAll(".library-history")).toHaveLength(2)
    expect(host.textContent).toContain("No action required")
    expect(host.textContent).toContain("Journal 2019")
    expect(host.textContent).toContain("Journal 2029")
    const button = host.querySelectorAll<HTMLButtonElement>(".library-issue button")[1]
    await act(async () => button.click())
    const request = host.querySelector("textarea")!.value
    expect(request).toContain("Never invent a source")
    expect(request).toContain("Cuvée E")
    expect(request).not.toContain(invalid.filename)
    expect(rpc).toHaveBeenCalledTimes(2)
  })

  it("continues after an uncertain receipt and retries the same intent on reconnect", async () => {
    const queue = [1, 2].map(n => ({ id: String(n), scope, document: example, filename: n + ".json" }))
    vi.mocked(pendingDocuments).mockResolvedValueOnce(queue).mockResolvedValueOnce(queue).mockResolvedValue([queue[0]])
    let calls = 0
    rpc.mockImplementation(name => {
      if (name === "deposit_library_document") return ++calls === 1 ? response(null, { code: "fetch" }) : response(receipt)
      return response(name === "library_session" ? session : [receipt])
    })
    await render(false)
    expect(rpc).not.toHaveBeenCalled()
    await render()
    expect(acknowledgeDocument).toHaveBeenCalledExactlyOnceWith("2")
    expect(host.textContent).toContain("Retrying automatically")
    await act(async () => vi.advanceTimersByTimeAsync(2500))
    expect(acknowledgeDocument).toHaveBeenLastCalledWith("1")
    const requests = rpc.mock.calls.filter(([name]) => name === "deposit_library_document")
    expect(requests[2]).toEqual(requests[0])
    expect(pendingDocuments).toHaveBeenCalledWith(scope)
  })

  it("carries a specific correction through offline replay, without retaining unreadable bytes", async () => {
    const queue: PendingDocument[] = []
    vi.mocked(pendingDocuments).mockImplementation(async context => queue.filter(item => item.scope === context))
    vi.mocked(enqueueDocuments).mockImplementation(async batch => { queue.push(...batch) })
    vi.mocked(acknowledgeDocument).mockImplementation(async id => { queue.splice(queue.findIndex(x => x.id === id), 1) })
    const other = { ...invalid, id: "independent", issue: { ...invalid.issue!, subject: "Unrelated wine" } }
    const retry = { ...invalid, id: "truncated", correction_of: invalid.id,
      issue: { ...invalid.issue!, code: "invalid_document" } }
    const archived: Receipt = { ...invalid, id: "archived", status: "private", issue: null, correction_of: retry.id }
    const old = { ...invalid, issue: { ...invalid.issue!, open: false, replaced: true } }
    let records = [invalid, other]
    let attempts = 0
    rpc.mockImplementation(name => {
      if (name === "submit_library_attempt") {
        if (++attempts === 1) return response(null, { code: "fetch" })
        if (attempts === 2) {
          records = [retry, old, other]
          return response(retry)
        }
        records = [archived, { ...retry, issue: { ...retry.issue, open: false } },
          { ...old, issue: { ...old.issue, replaced: false } }, other]
        return response(archived)
      }
      return response(name === "library_session" ? session : records)
    })
    async function selectReplacement(filename: string, text: string) {
      const input = host.querySelector<HTMLInputElement>("article.library-issue input")!
      expect(input.multiple).toBe(false)
      const open = vi.spyOn(input, "click")
      host.querySelector<HTMLButtonElement>("article.library-issue button")!.click()
      expect(open).toHaveBeenCalledOnce()
      Object.defineProperty(input, "files", { configurable: true, value: [
        { name: filename, size: text.length, text: async () => text },
      ] })
      await act(async () => { input.dispatchEvent(new Event("change", { bubbles: true })) })
    }
    await render()
    await render(false)
    await selectReplacement(invalid.filename, '{"private-sentinel"')
    expect(queue).toHaveLength(1)
    expect(queue[0]).toMatchObject({ scope, document: null, correctionOf: invalid.id })
    expect(JSON.stringify(queue)).not.toContain("private-sentinel")
    const intent = queue[0].id
    expect(attempts).toBe(0)
    await render()
    expect(host.textContent).toContain("Retrying automatically")
    await act(async () => vi.advanceTimersByTimeAsync(2500))
    expect(host.querySelectorAll("article.library-issue")).toHaveLength(2)
    expect(host.textContent).toContain("Replaced by a later attempt")
    await selectReplacement("corrected.json", JSON.stringify(example))
    expect(queue).toEqual([])
    const calls = rpc.mock.calls.filter(([name]) => name === "submit_library_attempt")
    expect(calls[0][1]).toEqual({ p_attempt_id: intent, p_document: null, p_correction_of: invalid.id,
      p_household_id: "house", p_filename: invalid.filename })
    expect(calls[1]).toEqual(calls[0])
    expect(calls[2][1]).toMatchObject({ p_correction_of: retry.id, p_filename: "corrected.json", p_document: example })
    expect(host.querySelectorAll("article.library-issue")).toHaveLength(1)
    expect(host.querySelector("article.library-issue")?.textContent).toContain("Unrelated wine")
    expect(host.querySelectorAll(".library-record")).toHaveLength(4)
    expect(host.textContent).toContain("Sharing requires verified sources")
    expect(JSON.stringify(rpc.mock.calls)).not.toContain("private-sentinel")
  })

  it("fences an old session result behind a withdrawal and drops all receipts on denial", async () => {
    await render()
    expect(host.querySelector("output")!.value).toBe("active")
    let resume!: () => void
    rpc.mockImplementationOnce(() => new Promise(resolve => {
      resume = () => resolve({ data: { ...session, version: "delayed" }, error: null })
    }) as unknown as ReturnType<typeof supabase.rpc>)
    await focus()
    rpc.mockImplementationOnce(() => response({ ...lease, version: "withdrawn", wines: {} }))
    await focus()
    await act(async () => resume())
    expect(host.querySelector("output")!.value).toBe("empty")
    expect(host.textContent).toContain(title)
    rpc.mockImplementationOnce(() => response(null, { code: "42501" }))
    await focus()
    expect(host.textContent).not.toContain(title)
  })
})
