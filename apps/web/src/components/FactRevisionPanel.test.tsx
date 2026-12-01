// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { afterEach, describe, expect, it, vi } from "vitest"
import { checkFactRevision, getFactRevisionPreview, publishFactRevision } from "../data/commonLibraryFactRevisions"
import { FactRevisionPanel } from "./FactRevisionPanel"

vi.mock("../data/commonLibraryFactRevisions", () => ({ getFactRevisionPreview: vi.fn(), checkFactRevision: vi.fn(), publishFactRevision: vi.fn() }))
vi.mock("../i18n/useLanguage", () => ({ useLanguage: () => ({ t: (value: string) => value }) }))
afterEach(() => { vi.clearAllMocks(); vi.restoreAllMocks(); vi.unstubAllGlobals() })
describe("common information publication", () => {
  it("shows the change and requires checks and confirmation", async () => {
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
    vi.mocked(getFactRevisionPreview).mockResolvedValue({ versionId: "v", sha256: "a".repeat(64), issues: [],
      summary: { additions: 1, corrections: 0, removals: 0, unchanged: 2 }, unchangedWindows: 3, changes: [{
      action: "add", reason: "Synthetic reason", previous: null, candidate: { id: "f", subjectName: "Synthetic domain", origin: "editorial_estimate",
        firstVintage: null, lastVintage: null, color: null, values: [{ label: "History", value: "Synthetic history" }], sources: [] } }] })
    vi.mocked(checkFactRevision).mockResolvedValue({ id: "check", issues: 0 }); vi.mocked(publishFactRevision).mockResolvedValue()
    vi.spyOn(window, "confirm").mockReturnValue(true)
    const changed = vi.fn().mockResolvedValue(undefined), container = document.createElement("div"), root = createRoot(container)
    document.body.append(container)
    await act(async () => root.render(<FactRevisionPanel versionId="v" name="Synthetic domain" isOnline onBack={() => {}} onPublished={changed} />))
    expect(container.textContent).toContain("Synthetic history")
    expect(container.textContent).not.toContain("Publish these changes")
    await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent === "Check these changes")?.click())
    await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent === "Publish these changes")?.click())
    expect(publishFactRevision).toHaveBeenCalledWith("v", "a".repeat(64), "check")
    expect(changed).toHaveBeenCalledOnce()
    await act(async () => root.unmount()); container.remove()
  })
  it("does not offer publication if the comparison changes during checks", async () => {
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
    const preview = { versionId: "v", sha256: "a".repeat(64), issues: [],
      summary: { additions: 1, corrections: 0, removals: 0, unchanged: 0 }, unchangedWindows: 0, changes: [] }
    vi.mocked(getFactRevisionPreview).mockResolvedValueOnce(preview).mockResolvedValueOnce({ ...preview, sha256: "b".repeat(64) })
    vi.mocked(checkFactRevision).mockResolvedValue({ id: "check", issues: 0 })
    const container = document.createElement("div"), root = createRoot(container); document.body.append(container)
    await act(async () => root.render(<FactRevisionPanel versionId="v" name="Synthetic domain" isOnline onBack={() => {}} onPublished={vi.fn()} />))
    await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent === "Check these changes")?.click())
    expect(container.textContent).toContain("Something changed since this comparison")
    expect(container.textContent).not.toContain("Publish these changes")
    expect(publishFactRevision).not.toHaveBeenCalled()
    await act(async () => root.unmount()); container.remove()
  })
})
