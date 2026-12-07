// @vitest-environment jsdom
import { act } from "react"
import { createRoot, type Root } from "react-dom/client"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"

import { getDrinkingWindowReviewWorkspace, saveDrinkingWindowCandidateReview,
  stageDrinkingWindowCandidateAsDraft } from "../data/drinkingWindowReview"
import { getReferenceDrafts } from "../data/drinkingWindowReferenceDrafts"
import { getReleaseWorkspace } from "../data/drinkingWindowReleaseWorkflow"
import { getCommonLibraryWork } from "../data/commonLibraryWork"
import { listSelectiveVersions } from "../data/selectiveReference"
import { DrinkingWindowReviewWorkspace } from "./DrinkingWindowReviewWorkspace"

vi.mock("../data/drinkingWindowReview", () => ({
  getDrinkingWindowReviewWorkspace: vi.fn(),
  saveDrinkingWindowCandidateReview: vi.fn(),
  stageDrinkingWindowCandidateAsDraft: vi.fn(),
}))
vi.mock("../data/drinkingWindowReferenceDrafts", () => ({ getReferenceDrafts: vi.fn() }))
vi.mock("../data/drinkingWindowReleaseWorkflow", () => ({ getReleaseWorkspace: vi.fn() }))
vi.mock("../data/commonLibraryWork", () => ({ getCommonLibraryWork: vi.fn() }))
vi.mock("../data/selectiveReference", () => ({ listSelectiveVersions: vi.fn() }))
vi.mock("./ReferenceDraftReview", () => ({ ReferenceDraftReview: () => <div>Reference drafts</div> }))
vi.mock("./DrinkingWindowReleasePanel", () => ({ DrinkingWindowReleasePanel: ({ preferredVersionId }: {
  preferredVersionId?: string
}) => <div>Publication controls {preferredVersionId}</div> }))
vi.mock("./SelectiveRevisionPanel", () => ({ SelectiveRevisionPanel: () => <div>Selective publication</div> }))
vi.mock("./SelectiveRestorePanel", () => ({ SelectiveRestorePanel: () => <div>Selective history</div> }))
vi.mock("./ProfileGovernanceInbox", () => ({ ProfileGovernanceInbox: () => <div>Profile governance</div> }))
vi.mock("./FullProfileExchangePanel", () => ({ FullProfileExchangePanel: ({ onStaged }: {
  onStaged: (versionId: string) => void
}) => <button type="button" onClick={() => onStaged("staged-version")}>Complete profiles</button> }))
vi.mock("./ProducerProfileImportPanel", () => ({ ProducerProfileImportPanel: () => <div>Producer profiles</div> }))
vi.mock("./SharedProfileLibrary", () => ({ SharedProfileLibrary: ({ onReview, initialTask }: { onReview: (id: string) => void; initialTask?: { subjectName: string } }) =>
  <><button type="button" onClick={() => onReview("profile")}>Open a profile</button>{initialTask ? <div>Task: {initialTask.subjectName}</div> : null}</>,
  ImportedProfileContributions: () => <div>Imported contributions</div> }))

const workspace = {
  eligible: true,
  identityRequests: [{ id: "request", requestedAt: "2026-10-16", producer: "Barraud",
    cuvee: "En France", vintage: 2019, color: "white", appellation: "Pouilly-Fuissé",
    region: "Bourgogne", sourceChanged: false }],
  candidates: [{ id: "candidate", sourceLocator: "Barraud!A2:F2",
    sourceIdentity: { producer: "Barraud", cuvee: "En France" },
    candidateScope: "release", reviewReason: null, wineColor: "white",
    vintageYear: 2019, firstTrialYear: null, bestStartYear: 2024, bestEndYear: 2031,
    review: null }],
}

let root: Root
let container: HTMLDivElement

beforeEach(() => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  vi.mocked(getDrinkingWindowReviewWorkspace).mockReset().mockResolvedValue(workspace)
  vi.mocked(saveDrinkingWindowCandidateReview).mockReset().mockResolvedValue("review")
  vi.mocked(stageDrinkingWindowCandidateAsDraft).mockReset().mockResolvedValue({
    versionId: "new-version", versionNumber: 3, rowId: "new-row", alreadyStaged: false,
  })
  vi.mocked(getReferenceDrafts).mockReset().mockResolvedValue({ eligible: true, drafts: [{
    versionId: "base-version", versionNumber: 2, subjects: [],
  }] })
  vi.mocked(getReleaseWorkspace).mockReset().mockResolvedValue({ canPublish: true, versions: [] })
  vi.mocked(getCommonLibraryWork).mockReset().mockResolvedValue({ total: 1, withoutSupport: 1, hasMore: false,
    items: [{ id: "f", kind: "producer", subjectId: "p", subjectName: "Synthetic producer", family: "narrative", hasSupport: false }] })
  vi.mocked(listSelectiveVersions).mockReset().mockResolvedValue([])
  container = document.createElement("div")
  document.body.append(container)
  root = createRoot(container)
})

afterEach(async () => {
  await act(async () => root.unmount())
  container.remove()
  vi.unstubAllGlobals()
})

describe("curator drinking-window review workspace", () => {
  it("shows reliable pending knowledge counts and opens the selected task", async () => {
    await act(async () => root.render(<DrinkingWindowReviewWorkspace householdId="home" isOnline />))
    expect(container.textContent).toContain("1 information entries to review")
    await act(async () => [...container.querySelectorAll("nav button")].find((button) => button.textContent === "To review")?.click())
    await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent === "Synthetic producer")?.click())
    expect(container.textContent).toContain("Task: Synthetic producer")
  })
  it("starts with a dashboard and separates daily tasks and history", async () => {
    await act(async () => root.render(<DrinkingWindowReviewWorkspace householdId="home" isOnline />))
    expect(container.textContent).toContain("At a glance")
    expect(container.textContent).toContain("Review publications")
    expect(container.textContent).not.toContain("working versions")
    expect(container.textContent).not.toContain("Publication controls")
    const tabs = [...container.querySelectorAll("nav button")]
    expect(tabs.map((button) => button.textContent)).toEqual(["Dashboard", "Profile library", "Import a profile", "Imported contributions", "To review", "Publication", "History and restore"])
    await act(async () => tabs[1].click())
    expect(container.textContent).toContain("Open a profile")
    expect(container.textContent).not.toContain("Reference candidates")
    await act(async () => tabs[5].click())
    expect(container.textContent).toContain("Selective publication")
    expect(container.textContent).not.toContain("Publication controls")
    expect(container.textContent).toContain("Reference drafts")
    expect(container.textContent).not.toContain("Profile governance")
    await act(async () => tabs[6].click())
    expect(container.textContent).toContain("Selective history")
    expect(container.textContent).not.toContain("Publication controls")
    await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent === "Open the older whole-version workflow")?.click())
    expect(container.textContent).toContain("Publication controls")
    expect(container.textContent).not.toContain("Selective publication")
    await act(async () => tabs[4].click())
    expect(container.textContent).toContain("Profile governance")
    expect(container.textContent).toContain("Reference candidates")
  })
  it("returns to the library to select dates after preparing an imported profile", async () => {
    await act(async () => root.render(<DrinkingWindowReviewWorkspace householdId="home" isOnline />))
    const profiles = [...container.querySelectorAll("nav button")]
      .find((button) => button.textContent === "Profile library")
    await act(async () => profiles?.click())
    await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent === "Open a profile")?.click())
    const stage = [...container.querySelectorAll("button")]
      .find((button) => button.textContent === "Complete profiles")
    await act(async () => stage?.click())
    expect(container.textContent).toContain("Open a profile")
    expect(container.textContent).toContain("Find the profile below and choose which dates to publish")
    expect(container.textContent).not.toContain("Publication controls staged-version")
  })
  it("stays invisible without a curator grant", async () => {
    vi.mocked(getDrinkingWindowReviewWorkspace).mockResolvedValue({ eligible: false, candidates: [], identityRequests: [] })
    await act(async () => root.render(<DrinkingWindowReviewWorkspace isOnline />))
    expect(container.querySelector("details")).toBeNull()
  })

  it("shows identity requests and keeps candidate review separate from published advice", async () => {
    await act(async () => root.render(<DrinkingWindowReviewWorkspace isOnline />))
    await act(async () => [...container.querySelectorAll("nav button")].find((button) => button.textContent === "To review")?.click())
    expect(container.textContent).toContain("Missing shared wine identities")
    expect(container.textContent).toContain("Barraud · En France · 2019")
    const choose = [...container.querySelectorAll("button")].find((button) => button.textContent?.includes("Barraud · En France · 2019"))
    expect(choose).toBeTruthy()
    await act(async () => choose?.click())
    expect(container.textContent).toContain("Original dates")
    expect(container.textContent).toContain("Saving a draft does not publish")
    expect(saveDrinkingWindowCandidateReview).not.toHaveBeenCalled()
  })

  it("limits the suggestion list and returns to it after opening an item", async () => {
    vi.mocked(getDrinkingWindowReviewWorkspace).mockResolvedValue({ ...workspace, candidates: Array.from({ length: 14 }, (_, index) => ({
      ...workspace.candidates[0], id: `item-${index}`, sourceIdentity: { producer: "Example", cuvee: `Wine ${index}` },
    })) })
    await act(async () => root.render(<DrinkingWindowReviewWorkspace householdId="home" isOnline />))
    await act(async () => [...container.querySelectorAll("nav button")].find((button) => button.textContent === "To review")?.click())
    expect(container.textContent).not.toContain("Example · Wine 13")
    const more = [...container.querySelectorAll("button")].find((button) => button.textContent === "Show more suggestions")
    await act(async () => more?.click())
    expect(container.textContent).toContain("Example · Wine 13")
    await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent?.includes("Example · Wine 13"))?.click())
    expect((container.querySelector(".drinking-window-review-layout > div") as HTMLDivElement).hidden).toBe(true)
    await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent === "Back to suggestions")?.click())
    expect(container.textContent).toContain("Example · Wine 13")
  })

  it("shows an owner suggestion with its three dates and unverified source material", async () => {
    vi.mocked(getDrinkingWindowReviewWorkspace).mockResolvedValue({
      eligible: true, identityRequests: [], candidates: [{
        ...workspace.candidates[0], sourceLocator: "cellar-owner-proposal:opaque-id",
        firstTrialYear: 2026, bestStartYear: 2029, bestEndYear: 2040,
        vintageYear: 2023,
        sourceIdentity: { origin: "cellar-owner-proposal", producer: "Jean-Marc Burgaud",
          cuvee: "Côte du Py", format_ml: 750,
          rationale: "The proposed years reflect this release's structure.",
          evidence_urls: ["https://example.org/release"] },
      }],
    })
    await act(async () => root.render(<DrinkingWindowReviewWorkspace isOnline />))
    await act(async () => [...container.querySelectorAll("nav button")].find((button) => button.textContent === "To review")?.click())
    const choose = [...container.querySelectorAll("button")].find((button) => button.textContent?.includes("Burgaud · Côte du Py · 2023"))
    await act(async () => choose?.click())
    expect(container.textContent).toContain("Cellar owner suggestion")
    expect(container.textContent).toContain("2026 / 2029–2040")
    expect((container.querySelector('textarea[maxlength="2000"]') as HTMLTextAreaElement).value)
      .toContain("proposed years reflect")
    expect(saveDrinkingWindowCandidateReview).not.toHaveBeenCalled()
  })

  it("stages only a saved exact-release proposal into a new unpublished draft", async () => {
    vi.mocked(getDrinkingWindowReviewWorkspace).mockResolvedValue({
      eligible: true, identityRequests: [], candidates: [{
        ...workspace.candidates[0],
        sourceIdentity: { origin: "cellar-owner-proposal", producer: "Burgaud",
          cuvee: "James", format_ml: 750, region: "Beaujolais", appellation: "Morgon" },
        review: { id: "review", proposedScope: "release", firstTrialYear: 2026,
          bestStartYear: 2032, bestEndYear: 2042, ageingGroupNote: "",
          rationale: "Reviewed exact-release proposal.", evidenceUrls: ["https://example.org/source"],
          rightsStatus: "reuse-allowed", disposition: "propose", createdAt: "2026-10-28" },
      }],
    })
    await act(async () => root.render(<DrinkingWindowReviewWorkspace isOnline />))
    await act(async () => [...container.querySelectorAll("nav button")].find((button) => button.textContent === "To review")?.click())
    const choose = [...container.querySelectorAll("button")].find((button) => button.textContent?.includes("Burgaud · James"))
    await act(async () => choose?.click())
    const base = [...container.querySelectorAll("select")].find((select) => select.querySelector('option[value="base-version"]'))
    expect(base).toBeTruthy()
    await act(async () => {
      if (base) {
        base.value = "base-version"
        base.dispatchEvent(new Event("change", { bubbles: true }))
      }
    })
    const stage = [...container.querySelectorAll("button")].find((button) => button.textContent?.includes("Create a new unpublished draft"))
    await act(async () => stage?.click())
    expect(stageDrinkingWindowCandidateAsDraft).toHaveBeenCalledWith({
      candidateId: "candidate", expectedReviewId: "review", baseVersionId: "base-version",
    })
    expect(container.textContent).toContain("Dates are not published")
  })
})
