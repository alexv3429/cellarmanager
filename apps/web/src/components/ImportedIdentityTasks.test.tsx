// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { describe, expect, it, vi } from "vitest"
import { getReviewedPlaceIdentity, getReviewedProfileMappings, listFullProfileExchanges, suggestProfileIdentities,
  suggestProfilePlaces, exportFullProfileExchange, previewFullProfileExchange } from "../data/drinkingWindowProfileExchange"
import { ImportedIdentityTasks } from "./ImportedIdentityTasks"
vi.mock("../i18n/useLanguage", () => ({ useLanguage: () => ({ t: (key: string, values?: Record<string, string>) =>
  Object.entries(values ?? {}).reduce((text, [name, value]) => text.replace(`{${name}}`, value), key) }) }))
vi.mock("../data/drinkingWindowProfileExchange", () => ({ listFullProfileExchanges: vi.fn(), getReviewedPlaceIdentity: vi.fn(),
  getReviewedProfileMappings: vi.fn(), suggestProfileIdentities: vi.fn(), suggestProfilePlaces: vi.fn(),
  exportFullProfileExchange: vi.fn(), previewFullProfileExchange: vi.fn() }))
describe("imported identity work", () => {
  it("offers direct access to ambiguous profiles and omits confirmed correspondences", async () => {
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
    const base = { documentSha256: "hash", schemaVersion: "1", datasetVersion: "1.0", releaseCount: 1, submittedAt: "2026-01-01" }
    vi.mocked(listFullProfileExchanges).mockResolvedValue([{ ...base, id: "p", kind: "producer", name: "Synthetic producer" },
      { ...base, id: "r", kind: "region", name: "Synthetic region" }])
    vi.mocked(getReviewedProfileMappings).mockResolvedValue({ producer_id: "known", cuvees: { accepted: "known" } })
    vi.mocked(suggestProfileIdentities).mockResolvedValue({ map: {}, producerMatches: 1, ambiguousCuvees: ["accepted", "unresolved"] })
    vi.mocked(suggestProfilePlaces).mockResolvedValue({ regions: [], appellations: [] })
    vi.mocked(exportFullProfileExchange).mockResolvedValue({})
    vi.mocked(previewFullProfileExchange).mockReturnValue({ kind: "producer", name: "Synthetic producer", datasetVersion: "1.0",
      releaseCount: 1, factCount: 0, sourceCount: 0, document: { cuvees: [{ id: "accepted" }, { id: "unresolved" }, { id: "missing", region: "Missing region" }] } })
    vi.mocked(getReviewedPlaceIdentity).mockResolvedValue({ status: "confirmed", regionName: "Region", placeName: "Region" })
    const open = vi.fn(), container = document.createElement("div"), root = createRoot(container)
    document.body.append(container)
    await act(async () => root.render(<ImportedIdentityTasks isOnline onOpen={open} />))
    expect(container.textContent).toContain("1 ambiguous cuvées")
    expect(container.textContent).toContain("1 cuvées without a match")
    expect(container.textContent).toContain("1 places to check")
    expect(container.textContent).not.toContain("Synthetic region")
    await act(async () => container.querySelector("button")!.click())
    expect(open).toHaveBeenCalledWith("p")
    await act(async () => root.unmount()); container.remove(); vi.unstubAllGlobals()
  })
})
