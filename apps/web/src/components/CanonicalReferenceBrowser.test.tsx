// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { getCommonLibrarySubject, searchCommonLibrary } from "../data/commonLibrary"
import { CanonicalReferenceBrowser } from "./CanonicalReferenceBrowser"

vi.mock("../data/commonLibrary", () => ({ searchCommonLibrary: vi.fn(), getCommonLibrarySubject: vi.fn() }))
vi.mock("../i18n/useLanguage", () => ({ useLanguage: () => ({ t: (value: string) => value }) }))
vi.mock("./DraftRowCorrectionEditor", () => ({ DraftRowCorrectionEditor: ({ rowId }: { rowId: string }) => <div>Editing {rowId}</div> }))
vi.mock("./FallbackSubjectCorrectionEditor", () => ({ FallbackSubjectCorrectionEditor: () => <div>Fallback editor</div> }))
vi.mock("./CommonFactsPanel", () => ({ CommonFactsPanel: () => <div>Other common knowledge</div> }))

const producer = { id: "p", kind: "producer" as const, name: "Synthetic Domaine", detail: null, parentId: null }
const child = { id: "c", kind: "product" as const, name: "Synthetic cuvée", detail: "Synthetic Domaine", parentId: "p" }
const window = { id: "w", versionId: "v", versionNumber: 1, versionStatus: "active" as const, subjectHash: null, scope: "release",
  vintage: 2022, color: "red", formatMl: 750, producerName: "Synthetic Domaine", productName: "Synthetic cuvée",
  appellationName: "Synthetic appellation", regionName: "Synthetic region", firstTrialYear: 2025,
  bestStartYear: 2028, bestEndYear: 2035, rationale: "Synthetic rationale", sources: [] }
let container: HTMLDivElement
let root: ReturnType<typeof createRoot>
beforeEach(() => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  vi.mocked(searchCommonLibrary).mockResolvedValue({ items: [producer], hasMore: false })
  vi.mocked(getCommonLibrarySubject).mockResolvedValue({ subject: producer, aliases: ["Synthetic alias"],
    children: { items: [child], hasMore: false }, windows: { items: [window, { ...window, id: "draft", versionStatus: "draft", subjectHash: "a".repeat(64) }], hasMore: false, publishedCount: 1, draftCount: 1 } })
  container = document.createElement("div"); document.body.append(container); root = createRoot(container)
})
afterEach(async () => { await act(async () => root.unmount()); container.remove(); vi.clearAllMocks(); vi.unstubAllGlobals() })

describe("canonical reference browser", () => {
  it("opens canonical SQL subjects and separates published windows from pending changes", async () => {
    await act(async () => root.render(<CanonicalReferenceBrowser isOnline />))
    await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent === producer.name)?.click())
    expect(getCommonLibrarySubject).toHaveBeenCalledWith("producer", "p")
    expect(container.textContent).toContain("Synthetic alias")
    expect(container.textContent).toContain("Synthetic cuvée")
    expect(container.textContent).toContain("Published reference")
    expect(container.textContent).toContain("Changes in preparation")
    expect(container.textContent).toContain("2028–2035")
    const edit = [...container.querySelectorAll("button")].filter((button) => button.textContent === "Edit these draft dates")
    expect(edit).toHaveLength(1)
    await act(async () => edit[0].click())
    expect(container.textContent).toContain("Editing draft")
  })

  it("shows an error instead of calling a failed lookup a missing profile", async () => {
    vi.mocked(searchCommonLibrary).mockRejectedValue(new Error("Library unavailable"))
    await act(async () => root.render(<CanonicalReferenceBrowser isOnline />))
    expect(container.querySelector('[role="alert"]')?.textContent).toContain("Library unavailable")
    expect(container.textContent).not.toContain("No common identity matches")
  })
})
