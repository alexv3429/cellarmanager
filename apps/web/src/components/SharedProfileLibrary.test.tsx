// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"

import { exportFullProfileExchange, listFullProfileExchanges, previewFullProfileExchange } from "../data/drinkingWindowProfileExchange"
import { ImportedProfileContributions } from "./SharedProfileLibrary"

vi.mock("../data/drinkingWindowProfileExchange", () => ({
  listFullProfileExchanges: vi.fn(), exportFullProfileExchange: vi.fn(), previewFullProfileExchange: vi.fn(),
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
  vi.mocked(previewFullProfileExchange).mockReturnValue({ kind: "producer", name: "Domaine Étoile", datasetVersion: "1.0.0", releaseCount: 2, factCount: 1, sourceCount: 1, document: {} })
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
})
