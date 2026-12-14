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
    expect(container.textContent).toContain("Documentation non vérifiée")
    expect(container.textContent).toContain("ne constituent pas une recommandation validée")
    expect(container.textContent).toContain("Schistes")
    expect(container.querySelector("a")?.getAttribute("href")).toBe("https://example.test/")
    expect(getWineLibraryKnowledge).toHaveBeenCalledWith(wine, true)
  })

  it("marks an unavailable translation instead of pretending the original is English", async () => {
    vi.mocked(getWineLibraryKnowledge).mockResolvedValue({ items: [{ scope: "region", category: "history", text: "Histoire française",
      language: "fr", published: false, reviewed: false, sources: [] }], partial: false })
    await act(async () => root.render(<WineLibraryKnowledge wine={wine} isOnline canCurate />))
    expect(container.textContent).toContain("No translation is available in your language. The original is shown.")
    expect(container.textContent).toContain("Histoire française")
  })

  it("does not request shared data while offline", async () => {
    await act(async () => root.render(<WineLibraryKnowledge wine={wine} isOnline={false} canCurate />))
    expect(getWineLibraryKnowledge).not.toHaveBeenCalled()
    expect(container.textContent).toContain("Connect to see shared wine knowledge.")
  })
})
