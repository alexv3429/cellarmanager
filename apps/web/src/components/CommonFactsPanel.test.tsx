// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { getCommonSubjectFacts, getSharedEditorialSubjectFacts } from "../data/commonLibraryFacts"
import { CommonFactsPanel } from "./CommonFactsPanel"

vi.mock("../data/commonLibraryFacts", () => ({ getCommonSubjectFacts: vi.fn(), getSharedEditorialSubjectFacts: vi.fn() }))
vi.mock("../i18n/useLanguage", () => ({ useLanguage: () => ({ t: (value: string) => value }) }))
let container: HTMLDivElement
let root: ReturnType<typeof createRoot>
const subject = { id: "p", kind: "producer" as const, name: "Synthetic producer", detail: null, parentId: null }
beforeEach(() => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  vi.mocked(getSharedEditorialSubjectFacts).mockResolvedValue({ hasMore: false, items: [] })
  vi.mocked(getCommonSubjectFacts).mockResolvedValue({ hasMore: false, items: [
    { id: "one", family: "narrative", origin: "producer_statement", status: "reviewed", published: true,
      predecessorId: null, firstVintage: null, lastVintage: null, color: null,
      values: [{ label: "History", value: "Published synthetic history" }], sources: [] },
    { id: "two", family: "narrative", origin: "recommendation", status: "draft", published: false,
      predecessorId: "one", firstVintage: null, lastVintage: null, color: null,
      values: [{ label: "History", value: "Draft synthetic history" }], sources: [] },
  ] })
  container = document.createElement("div"); document.body.append(container); root = createRoot(container)
})
afterEach(async () => { await act(async () => root.unmount()); container.remove(); vi.clearAllMocks(); vi.unstubAllGlobals() })
describe("common knowledge panel", () => {
  it("separates published knowledge from a pending revision", async () => {
    await act(async () => root.render(<CommonFactsPanel subject={subject} isOnline />))
    expect(container.textContent).toContain("Published reference")
    expect(container.textContent).toContain("Published synthetic history")
    expect(container.textContent).toContain("Changes in preparation")
    expect(container.textContent).toContain("Draft synthetic history")
    expect(container.textContent).toContain("Revision of published information")
  })
  it("shows a loading error rather than saying no knowledge exists", async () => {
    vi.mocked(getCommonSubjectFacts).mockRejectedValue(new Error("Synthetic unavailable"))
    await act(async () => root.render(<CommonFactsPanel subject={subject} isOnline />))
    expect(container.querySelector('[role="alert"]')?.textContent).toContain("Synthetic unavailable")
    expect(container.textContent).not.toContain("No common knowledge is recorded")
  })
  it("renders facts available only from the shared reader", async () => {
    vi.mocked(getCommonSubjectFacts).mockResolvedValue({ hasMore: false, items: [] })
    vi.mocked(getSharedEditorialSubjectFacts).mockResolvedValue({ hasMore: false, items: [{
      id: "shared-only", family: "narrative", origin: "editorial_estimate", status: "editorial", published: false,
      predecessorId: null, firstVintage: null, lastVintage: null, color: null,
      values: [{ label: "History", value: "Shared-only history" }], sources: [],
    }] })
    await act(async () => root.render(<CommonFactsPanel subject={subject} isOnline />))
    expect(container.textContent).toContain("Shared-only history")
    expect(container.textContent).toContain("Shared editorial estimates")
    expect(container.textContent).not.toContain("No common knowledge is recorded")
  })
  it("identifies shared editorial facts and retains their profile provenance", async () => {
    vi.mocked(getSharedEditorialSubjectFacts).mockResolvedValue({ hasMore: false, items: [{
      id: "two", family: "narrative", origin: "editorial_estimate", status: "editorial", published: false,
      predecessorId: null, firstVintage: null, lastVintage: null, color: null,
      values: [{ label: "History", value: "Shared history" }],
      sources: [{ name: "Synthetic editorial profile", url: null, role: "context", status: "unreviewed", rights: "owned_editorial" }],
    }] })
    await act(async () => root.render(<CommonFactsPanel subject={subject} isOnline />))
    expect(container.textContent).toContain("Shared editorial estimates")
    expect(container.textContent).toContain("Synthetic editorial profile")
    expect(container.querySelectorAll('[id="common-fact-two"]')).toHaveLength(1)
  })
})
