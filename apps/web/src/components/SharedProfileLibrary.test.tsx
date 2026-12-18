// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"

import { exportFullProfileExchange, getProducerContributionStatus, inspectArchivedProfileExchange, listFullProfileExchanges } from "../data/drinkingWindowProfileExchange"
import { ImportedProfileContributions } from "./SharedProfileLibrary"

vi.mock("../data/drinkingWindowProfileExchange", () => ({
  listFullProfileExchanges: vi.fn(), exportFullProfileExchange: vi.fn(), inspectArchivedProfileExchange: vi.fn(), getProducerContributionStatus: vi.fn(),
}))
vi.mock("../i18n/useLanguage", () => ({ useLanguage: () => ({
  t: (key: string, values?: Record<string, string>) => Object.entries(values || {})
    .reduce((text, [name, value]) => text.replaceAll(`{${name}}`, value), key),
}) }))
vi.mock("./CanonicalReferenceBrowser", () => ({ CanonicalReferenceBrowser: () => <div>Common identities</div> }))

let container: HTMLDivElement
let root: ReturnType<typeof createRoot>
beforeEach(() => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  vi.mocked(listFullProfileExchanges).mockResolvedValue([
    { id: "one", documentSha256: "one", kind: "producer", name: "Domaine Étoile", datasetVersion: "1.0.0", schemaVersion: "1.1.0", releaseCount: 2, submittedAt: "2026-01-01" },
    { id: "two", documentSha256: "two", kind: "region", name: "Bourgogne", datasetVersion: "1.0.0", schemaVersion: "1.0.0", releaseCount: 3, submittedAt: "2026-01-01" },
  ])
  vi.mocked(exportFullProfileExchange).mockResolvedValue({})
  vi.mocked(getProducerContributionStatus).mockResolvedValue({ cuvees: [], windows: [] })
  vi.mocked(inspectArchivedProfileExchange).mockReturnValue({ preview: { kind: "producer", name: "Domaine Étoile", datasetVersion: "1.0.0", releaseCount: 2, factCount: 1, sourceCount: 1, document: {} }, validationWarning: null })
  container = document.createElement("div")
  document.body.append(container)
  root = createRoot(container)
})
afterEach(async () => { await act(async () => root.unmount()); container.remove(); vi.unstubAllGlobals(); vi.clearAllMocks() })

describe("shared profile library", () => {
  it("filters by type and accent-insensitive name and opens only the selected document", async () => {
    const review = vi.fn()
    await act(async () => root.render(<ImportedProfileContributions isOnline onImport={vi.fn()} onReview={review} />))
    const search = container.querySelector("input")!
    await act(async () => {
      Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")?.set?.call(search, "etoile")
      search.dispatchEvent(new Event("input", { bubbles: true }))
    })
    expect(container.textContent).toContain("Domaine Étoile")
    expect(container.textContent).not.toContain("Bourgogne")
    await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent === "Domaine Étoile")?.click())
    expect(exportFullProfileExchange).toHaveBeenCalledWith("one")
    expect(container.textContent).toContain("published reference are separate")
    await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent === "Review and prepare changes")?.click())
    expect(review).toHaveBeenCalledWith("one")
  })

  it("ignores an archive response after navigating to another profile", async () => {
    let resolveFirst!: (value: Awaited<ReturnType<typeof exportFullProfileExchange>>) => void
    vi.mocked(exportFullProfileExchange).mockImplementationOnce(() => new Promise((resolve) => { resolveFirst = resolve }))
    await act(async () => root.render(<ImportedProfileContributions isOnline onImport={vi.fn()} onReview={vi.fn()} />))
    const click = async (label: string) => { await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent === label)?.click()) }
    await click("Domaine Étoile")
    await click("Back to profiles")
    await click("Bourgogne")
    await act(async () => resolveFirst({}))
    expect(inspectArchivedProfileExchange).toHaveBeenCalledTimes(1)
    expect(getProducerContributionStatus).not.toHaveBeenCalled()
    expect(container.textContent).toContain("Bourgogne")
  })

  it("displays an older invalid archive without enabling its preparation", async () => {
    vi.mocked(getProducerContributionStatus).mockResolvedValue({ cuvees: [
      { id: "one", status: "not_integrated", reason: "Identity unresolved, conflicting or insufficiently documented" },
    ], windows: [] })
    vi.mocked(inspectArchivedProfileExchange).mockReturnValue({ preview: {
      kind: "producer", name: "Domaine Étoile", datasetVersion: "1.0.0", releaseCount: 1,
      factCount: 1, sourceCount: 0, document: { cuvees: [{ id: "one", name: "Cuvée", identity_status: "candidate" }],
        exact_release_calibrations: [{ cuvee_id: "one", vintage: 2021,
          proposal: { first_trial_year: 2025, best_start_year: 2028, best_end_year: 2040 } }] },
    }, validationWarning: "Release existence status is invalid" })
    await act(async () => root.render(<ImportedProfileContributions isOnline onImport={vi.fn()} onReview={vi.fn()} />))
    await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent === "Domaine Étoile")?.click())
    expect(container.textContent).toContain("can be consulted")
    expect(container.textContent).toContain("2025 / 2028–2040")
    expect(container.textContent).toContain("Identity to verify")
    expect(container.textContent).not.toContain("Review and prepare changes")
  })
})
