// @vitest-environment jsdom
import { act } from "react"
import { createRoot, type Root } from "react-dom/client"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { getWineLibraryKnowledge } from "../data/wineLibraryKnowledge"
import { LanguageContext } from "../i18n/LanguageContext"
import { translate } from "../i18n/messages"
import { WineLibraryKnowledge } from "./WineLibraryKnowledge"
import type { WineCatalogEntry } from "../data/wineCatalog"

vi.mock("../data/wineLibraryKnowledge", () => ({ getWineLibraryKnowledge: vi.fn() }))
const wine: WineCatalogEntry = { id: "wine", household_id: "household", producer: "Example", cuvee: "Hill",
  vintage: 2022, color: "red", appellation: "Example", area: "Region", format_ml: 750 }
let root: Root
let container: HTMLDivElement
beforeEach(() => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  container = document.createElement("div"); document.body.append(container); root = createRoot(container)
})
afterEach(async () => { await act(async () => root.unmount()); container.remove(); vi.unstubAllGlobals(); vi.clearAllMocks() })

describe("wine card shared knowledge", () => {
  it("clearly labels a French draft and its source without treating it as advice", async () => {
    vi.mocked(getWineLibraryKnowledge).mockResolvedValue({ items: [{ scope: "product", category: "terroir", text: "Schistes",
      language: "fr", published: false, reviewed: false, sources: [{ name: "Domaine", url: "https://example.test/" }] }], partial: false })
    await act(async () => root.render(<LanguageContext.Provider value={{ language: "fr", preference: "fr",
      setSavedPreference: () => undefined, t: (key, values) => translate("fr", key, values) }}>
      <WineLibraryKnowledge wine={wine} isOnline canCurate /></LanguageContext.Provider>))
    expect(container.textContent).toContain("Documentation non publiée")
    expect(container.textContent).toContain("ne constituent pas une recommandation validée")
    expect(container.textContent).toContain("Schistes")
    expect(container.querySelector("a")?.getAttribute("href")).toBe("https://example.test/")
    expect(getWineLibraryKnowledge).toHaveBeenCalledWith(wine, true, false)
  })

  it("marks an unavailable translation instead of pretending the original is English", async () => {
    vi.mocked(getWineLibraryKnowledge).mockResolvedValue({ items: [{ scope: "region", category: "history", text: "Histoire française",
      language: "fr", published: false, reviewed: false, sources: [] }], partial: false })
    await act(async () => root.render(<WineLibraryKnowledge wine={wine} isOnline canCurate />))
    expect(container.textContent).toContain("Some information is shown in its original language because no translation is available.")
    expect(container.textContent).toContain("Histoire française")
  })

  it("does not request shared data while offline", async () => {
    await act(async () => root.render(<WineLibraryKnowledge wine={wine} isOnline={false} canCurate />))
    expect(getWineLibraryKnowledge).not.toHaveBeenCalled()
    expect(container.textContent).toContain("Connect to see shared wine knowledge.")
  })

  it("offers a read-only retry after a truncated response and clears the warning on recovery", async () => {
    const relay = vi.fn()
    vi.mocked(getWineLibraryKnowledge).mockResolvedValueOnce({ items: [{
      scope: "product", category: "editorial-service", text: "8–11 °C", language: "en", reviewed: false,
      published: false, sources: [], service: { temperatureMinC: 8, temperatureMaxC: 11,
        aerationMinMinutes: null, aerationMaxMinutes: null },
    }], partial: true })
      .mockResolvedValueOnce({ items: [{ scope: "producer", category: "history", text: "Recovered note",
        language: "en", reviewed: true, published: true, sources: [] }], partial: false })
    await act(async () => root.render(<WineLibraryKnowledge wine={wine} isOnline canCurate={false} onItems={relay} />))
    expect(relay).toHaveBeenLastCalledWith([])
    expect(container.textContent).toContain("Some shared wine knowledge could not be loaded.")
    await act(async () => container.querySelector("button")!.click())
    expect(container.textContent).toContain("Recovered note")
    expect(container.querySelector("[role=status]")).toBeNull()
  })

  it("keeps documented serving and pairing visible without repeating the warning", async () => {
    vi.mocked(getWineLibraryKnowledge).mockResolvedValue({ items: [
      { scope: "appellation", category: "Serving", text: "15–17 °C", language: "en", published: false, reviewed: false, sources: [] },
      { scope: "appellation", category: "Pairing advice", text: "Roast meat", language: "en", published: false, reviewed: false, sources: [] },
    ], partial: false })
    await act(async () => root.render(<WineLibraryKnowledge wine={wine} isOnline canCurate />))
    expect(container.textContent).toContain("Serving and food pairing")
    expect(container.textContent).toContain("15–17 °C")
    expect(container.textContent).toContain("Roast meat")
    expect(container.textContent?.match(/not an approved recommendation/g)).toHaveLength(1)
  })
})
