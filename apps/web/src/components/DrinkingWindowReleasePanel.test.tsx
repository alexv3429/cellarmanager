// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { describe, expect, it, vi } from "vitest"
import { DrinkingWindowReleasePanel } from "./DrinkingWindowReleasePanel"
import { createWorkingDraft, getReleaseWorkspace } from "../data/drinkingWindowReleaseWorkflow"

vi.mock("../data/drinkingWindowReleaseWorkflow", () => ({
  getReleaseWorkspace: vi.fn(), createWorkingDraft: vi.fn(),
  checkWorkingDraft: vi.fn(), previewPublicationImpact: vi.fn(),
  publishReviewedDraft: vi.fn(), requestWorkingDraftPilot: vi.fn(),
}))
vi.mock("./FallbackProfileEditor", () => ({ FallbackProfileEditor: () => null }))
vi.mock("./ExactReleaseDraftEditor", () => ({ ExactReleaseDraftEditor: () => null }))

describe("previous shared reference", () => {
  it("separates the working draft from history and warns about the entire publication scope", async () => {
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
    vi.mocked(getReleaseWorkspace).mockResolvedValue({ canPublish: true, versions: [
      { versionId: "draft", versionNumber: 2, status: "draft", rowCount: 281, latestPreflight: null },
      { versionId: "active", versionNumber: 1, status: "active", rowCount: 4, latestPreflight: null },
    ] })
    const container = document.createElement("div")
    document.body.append(container)
    const root = createRoot(container)
    await act(async () => root.render(<DrinkingWindowReleasePanel householdId="home" isOnline view="publication" onChanged={async () => {}} />))
    expect(container.textContent).toContain("entire selected version: 281 windows")
    expect([...container.querySelectorAll("option")].map((option) => option.value)).toEqual(["draft"])
    await act(async () => root.render(<DrinkingWindowReleasePanel householdId="home" isOnline view="history" onChanged={async () => {}} />))
    expect([...container.querySelectorAll("option")].map((option) => option.value)).toEqual(["active"])
    expect(container.textContent).not.toContain("Publish reviewed version")
    await act(async () => root.unmount())
    container.remove()
    vi.unstubAllGlobals()
    vi.clearAllMocks()
  })

  it("offers a copy for review, not direct republication", async () => {
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
    vi.mocked(getReleaseWorkspace).mockResolvedValue({ canPublish: true, versions: [
      { versionId: "old", versionNumber: 1, status: "superseded", rowCount: 3, latestPreflight: null },
    ] })
    vi.mocked(createWorkingDraft).mockResolvedValue({ versionId: "draft", versionNumber: 3 })
    const container = document.createElement("div")
    document.body.append(container)
    const root = createRoot(container)
    await act(async () => root.render(<DrinkingWindowReleasePanel householdId="home" isOnline onChanged={async () => {}} />))
    expect(container.textContent).toContain("Previous reference")
    expect(container.textContent).toContain("review it before publishing")
    expect(container.textContent).not.toContain("Publish reviewed version")
    const copy = [...container.querySelectorAll("button")].find((button) => button.textContent === "Copy into a new working version")!
    await act(async () => copy.click())
    expect(createWorkingDraft).toHaveBeenCalledWith("old")
    await act(async () => root.unmount())
    container.remove()
    vi.unstubAllGlobals()
    vi.clearAllMocks()
  })
})
