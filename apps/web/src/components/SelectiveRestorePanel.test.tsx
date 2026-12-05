// @vitest-environment jsdom
import { act } from "react"
import { createRoot, type Root } from "react-dom/client"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { checkRestore, comparePublishedVersions, getPublicationHistory, getRestorePreview, prepareRestore, publishRestore } from "../data/selectiveReference"
import { SelectiveRestorePanel } from "./SelectiveRestorePanel"

vi.mock("../data/selectiveReference", () => ({ getPublicationHistory: vi.fn(), comparePublishedVersions: vi.fn(), getRestorePreview: vi.fn(), prepareRestore: vi.fn(), checkRestore: vi.fn(), publishRestore: vi.fn() }))
vi.mock("../i18n/useLanguage", () => ({ useLanguage: () => ({ t: (value: string) => value }) }))

let container: HTMLDivElement
let root: Root
const preview = { versionId: "restore", sha256: "a".repeat(64), issues: [],
  summary: { additions: 0, corrections: 1, removals: 1, unchanged: 8 },
  changes: [{ action: "remove" as const, identity: "Synthetic domaine · 2022", previous: { first: 2024, bestStart: 2026, bestEnd: 2030, vintage: 2022, formatMl: 750 }, target: null }] }
beforeEach(() => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  vi.mocked(getPublicationHistory).mockResolvedValue({ items: [{ id: "current", number: 2, status: "active", publishedAt: null, windowCount: 9 }],
    restores: [{ id: "restore", targetNumber: 1, reason: "Synthetic reason" }] })
  vi.mocked(getRestorePreview).mockResolvedValue(preview)
  vi.mocked(checkRestore).mockResolvedValue({ id: "check", issues: 0 })
  vi.mocked(publishRestore).mockResolvedValue()
  container = document.createElement("div"); document.body.append(container); root = createRoot(container)
})
afterEach(async () => { await act(async () => root.unmount()); container.remove(); vi.clearAllMocks(); vi.restoreAllMocks(); vi.unstubAllGlobals() })
describe("reference restoration", () => {
  it("shows the entire comparison and requires checks and confirmation", async () => {
    const confirm = vi.spyOn(window, "confirm").mockReturnValue(true)
    const onChanged = vi.fn().mockResolvedValue(undefined)
    await act(async () => root.render(<SelectiveRestorePanel isOnline onChanged={onChanged} />))
    await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent === "Review comparison")?.click())
    expect(container.textContent).toContain("1 removal")
    expect(container.textContent).toContain("Synthetic domaine · 2022")
    expect(container.textContent).not.toContain("Restore this reference")
    await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent === "Check this restoration")?.click())
    await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent === "Restore this reference")?.click())
    expect(confirm).toHaveBeenCalledOnce()
    expect(publishRestore).toHaveBeenCalledWith("restore", "a".repeat(64), "check")
    expect(onChanged).toHaveBeenCalledOnce()
  })
  it("compares a historical version without a reason or a restore draft", async () => {
    vi.mocked(getPublicationHistory).mockResolvedValue({ items: [
      { id: "current", number: 2, status: "active", publishedAt: null, windowCount: 9 },
      { id: "old", number: 1, status: "superseded", publishedAt: null, windowCount: 8 },
    ], restores: [] })
    vi.mocked(comparePublishedVersions).mockResolvedValue({ summary: preview.summary, changes: preview.changes,
      factSummary: { additions: 0, corrections: 0, removals: 0, unchanged: 0 }, factChanges: [] })
    await act(async () => root.render(<SelectiveRestorePanel isOnline onChanged={vi.fn()} />))
    await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent === "Compare versions")?.click())
    expect(container.textContent).toContain("Synthetic domaine · 2022")
    expect(container.querySelector("textarea")).toBeNull()
    expect(prepareRestore).not.toHaveBeenCalled()
    await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent === "Prepare restoration")?.click())
    expect(container.querySelector("textarea")).not.toBeNull()
    expect(prepareRestore).not.toHaveBeenCalled()
  })
  it("cannot restore when a check fails", async () => {
    vi.mocked(checkRestore).mockResolvedValue({ id: "check", issues: 1 })
    await act(async () => root.render(<SelectiveRestorePanel isOnline onChanged={vi.fn()} />))
    await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent === "Review comparison")?.click())
    await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent === "Check this restoration")?.click())
    expect(container.textContent).not.toContain("Restore this reference")
    expect(publishRestore).not.toHaveBeenCalled()
  })
  it("shows fact additions, corrections and removals before a combined restoration", async () => {
    vi.mocked(getRestorePreview).mockResolvedValue({ ...preview, factAware: true,
      factSummary: { additions: 0, corrections: 1, removals: 0, unchanged: 1 }, factChanges: [{ action: "modify", reason: null,
        previous: { id: "current-fact", subjectName: "Synthetic domain", origin: "editorial_estimate", firstVintage: null,
          lastVintage: null, color: null, values: [{ label: "History", value: "Current synthetic history" }], sources: [] },
        candidate: { id: "old-fact", subjectName: "Synthetic domain", origin: "editorial_estimate", firstVintage: null,
          lastVintage: null, color: null, values: [{ label: "History", value: "Earlier synthetic history" }], sources: [] } }] })
    await act(async () => root.render(<SelectiveRestorePanel isOnline onChanged={vi.fn()} />))
    await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent === "Review comparison")?.click())
    expect(container.textContent).toContain("Current synthetic history")
    expect(container.textContent).toContain("Earlier synthetic history")
    expect(container.textContent).toContain("information item unchanged")
    expect(publishRestore).not.toHaveBeenCalled()
  })
})
