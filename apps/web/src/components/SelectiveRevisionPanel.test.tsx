// @vitest-environment jsdom
import { act } from "react"
import { createRoot, type Root } from "react-dom/client"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { checkSelectiveRevision, getSelectiveImpact, getSelectivePreview, listSelectiveVersions, publishSelectiveRevision } from "../data/selectiveReference"
import { SelectiveRevisionPanel } from "./SelectiveRevisionPanel"

vi.mock("../data/selectiveReference", () => ({ checkSelectiveRevision: vi.fn(), getSelectiveImpact: vi.fn(),
  getSelectivePreview: vi.fn(), listSelectiveVersions: vi.fn(), publishSelectiveRevision: vi.fn() }))
vi.mock("../i18n/useLanguage", () => ({ useLanguage: () => ({ t: (value: string) => value }) }))
vi.mock("./FactRevisionPanel", () => ({ FactRevisionPanel: () => <div>Fact comparison</div> }))
vi.mock("./EditorialEstimateNote", () => ({ EditorialEstimateNote: ({ evidenceId }: { evidenceId: string }) => <div>Local estimate {evidenceId}</div> }))
vi.mock("./EditorialContextNote", () => ({ EditorialContextNote: ({ evidenceId }: { evidenceId: string }) => <div>Local assessment {evidenceId}</div> }))

let container: HTMLDivElement
let root: Root
const version = { id: "v", number: 2, kind: "producer", profileId: "p", name: "Synthetic Domaine", changeCount: 1 }
const preview = { versionId: "v", sha256: "a".repeat(64), issues: [], changes: [{ id: "change", action: "modify" as const,
  producer: "Synthetic Domaine", product: "Synthetic cuvée", appellation: null, region: "Synthetic region", reason: "Reviewed source",
  previous: { first: 2024, bestStart: 2026, bestEnd: 2030, vintage: 2022, formatMl: 750 },
  candidate: { first: 2025, bestStart: 2028, bestEnd: 2035, vintage: 2022, formatMl: 750 }, sources: [] }] }

beforeEach(() => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  vi.mocked(listSelectiveVersions).mockResolvedValue([version])
  vi.mocked(getSelectivePreview).mockResolvedValue(preview)
  vi.mocked(checkSelectiveRevision).mockResolvedValue(0)
  vi.mocked(getSelectiveImpact).mockResolvedValue({ additions: 0, corrections: 1, removals: 0, unchanged: 8 })
  vi.mocked(publishSelectiveRevision).mockResolvedValue()
  container = document.createElement("div"); document.body.append(container); root = createRoot(container)
})
afterEach(async () => { await act(async () => root.unmount()); container.remove(); vi.clearAllMocks(); vi.restoreAllMocks(); vi.unstubAllGlobals() })

describe("selective publication", () => {
  it("shows both explanations and the translated text for an editorial-only correction", async () => {
    vi.mocked(getSelectivePreview).mockResolvedValue({ ...preview, changes: [{ ...preview.changes[0],
      previousRationale: "Original explanation.", candidateRationale: "Corrected explanation.",
      candidateEditorial: { sourceLanguage: "en", sourceCurrent: true,
        translations: [{ language: "fr", text: "Explication corrigée.", current: true }] },
    }] })
    await act(async () => root.render(<SelectiveRevisionPanel isOnline onPublished={vi.fn()} />))
    await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent === version.name)?.click())
    expect(container.textContent).toContain("Original explanation.")
    expect(container.textContent).toContain("Corrected explanation.")
    expect(container.textContent).toContain("FR: Explication corrigée.")
    expect(publishSelectiveRevision).not.toHaveBeenCalled()
  })
  it("requires checks, an impact review and explicit confirmation before publication", async () => {
    const onPublished = vi.fn().mockResolvedValue(undefined)
    const confirm = vi.spyOn(window, "confirm").mockReturnValue(true)
    await act(async () => root.render(<SelectiveRevisionPanel isOnline onPublished={onPublished} />))
    await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent === version.name)?.click())
    expect(container.textContent).toContain("2024 / 2026–2030")
    expect(container.textContent).toContain("2025 / 2028–2035")
    expect(container.textContent).not.toContain("Publish these changes")
    await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent === "Check these changes")?.click())
    expect(container.textContent).not.toContain("Publish these changes")
    await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent === "Review publication impact")?.click())
    expect(container.textContent).toContain("8 existing windows unchanged")
    expect(publishSelectiveRevision).not.toHaveBeenCalled()
    await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent === "Publish these changes")?.click())
    expect(confirm).toHaveBeenCalledOnce()
    expect(publishSelectiveRevision).toHaveBeenCalledWith("v", "a".repeat(64))
    expect(onPublished).toHaveBeenCalledOnce()
  })

  it("does not offer publication when checks report an issue", async () => {
    vi.mocked(getSelectivePreview).mockResolvedValue({ ...preview, issues: [{ check: "review", code: "missing_current_approval" }] })
    vi.mocked(checkSelectiveRevision).mockResolvedValue(1)
    await act(async () => root.render(<SelectiveRevisionPanel isOnline onPublished={vi.fn()} />))
    await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent === version.name)?.click())
    expect(container.textContent).toContain("Review and approve the selected dates and their sources")
    await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent === "Check these changes")?.click())
    expect(container.textContent).not.toContain("Review publication impact")
    expect(publishSelectiveRevision).not.toHaveBeenCalled()
  })
  it("opens fact changes in their own comparison instead of the window-only workflow", async () => {
    vi.mocked(listSelectiveVersions).mockResolvedValue([{ ...version, revisionType: "fact" }])
    await act(async () => root.render(<SelectiveRevisionPanel isOnline onPublished={vi.fn()} />))
    await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent === version.name)?.click())
    expect(container.textContent).toContain("Fact comparison")
    expect(getSelectivePreview).not.toHaveBeenCalled()
  })
  it("opens editorial evidence in the current environment, never at the official app URL", async () => {
    const id = "f50a0000-0000-4000-8000-000000000001"
    vi.mocked(getSelectivePreview).mockResolvedValue({ ...preview, changes: [{ ...preview.changes[0], sources: [{
      name: "Editorial estimate", url: `https://cellarmanager.cellarcloud.workers.dev/catalog?editorial-evidence=${id}`,
      part: "window", reviewStatus: "reviewed", reuseRight: "reuse-allowed",
    }] }] })
    await act(async () => root.render(<SelectiveRevisionPanel isOnline onPublished={vi.fn()} />))
    await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent === version.name)?.click())
    expect(container.textContent).toContain(`Local estimate ${id}`)
    expect(container.querySelector('a[href*="cellarmanager.cellarcloud.workers.dev"]')).toBeNull()
  })
})
