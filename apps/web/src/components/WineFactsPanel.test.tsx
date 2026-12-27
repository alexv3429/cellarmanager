// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { describe, expect, it, vi } from "vitest"
import { WineFactsPanel } from "./WineFactsPanel"

describe("wine facts with shared knowledge", () => {
  it("shows a documented grape without changing the cellar's fields", async () => {
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
    const container = document.createElement("div")
    const root = createRoot(container)
    await act(async () => root.render(<WineFactsPanel isOnline wine={{ id: "wine" }} referenceKnowledge={[{
      scope: "product", category: "grapes", text: "Gamay", language: "fr", published: false, reviewed: false,
      sources: [{ name: "Estate", url: "https://example.test/" }],
    }]} />))
    const grapes = Array.from(container.querySelectorAll("h3")).find((heading) => heading.textContent === "Grapes")?.parentElement
    expect(grapes?.textContent).toContain("Gamay")
    expect(grapes?.textContent).toContain("Unreviewed documentation")
    expect(grapes?.textContent).not.toContain("Not set")
    expect(grapes?.querySelector("details")?.open).toBe(false)
    await act(async () => root.unmount())
    vi.unstubAllGlobals()
  })
})

it("withholds source suggestions and their prefilled draft when authorization or generation changes", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  const { LibraryContext, emptyLibrary } = await import("./useLibrary")
  const get = vi.spyOn(await import("../data/wineFacts"), "getWineFactSuggestions")
  const suggestion = (name: string) => ({ status: "available" as const, reason: null,
    sources: [{ kind: "reviewed-web" as const, name: "Synthetic source", identifierScheme: null, identifierValue: null, url: null, reviewedAt: "2030-01-01" }],
    values: { country: null, region: null, subregion: null, classification: null, vineyard: null,
      grapeComposition: [{ name, percentage: null }], grapeNote: null, sweetnessCategory: null, alcoholPercent: null } })
  get.mockResolvedValue(suggestion("Synthetic variety"))
  const container = document.createElement("div")
  const root = createRoot(container)
  const show = (version: string, authorizationCurrent: boolean) => act(async () => root.render(<LibraryContext.Provider value={{
    ...emptyLibrary, version, authorizationCurrent, receipts: [], pending: 0, limited: false,
    retrying: false, failed: false, deposit: async () => {}, refresh: () => {},
  }}><WineFactsPanel canManageCellar isOnline wine={{ id: "wine" }} /></LibraryContext.Provider>))
  try {
    await show("v1", true)
    expect(container.textContent).toContain("Synthetic variety")
    await act(async () => [...container.querySelectorAll("button")].find(button => button.textContent === "Fill missing reviewed facts")!.click())
    const grape = container.querySelector<HTMLInputElement>('.wine-facts__form input[value="Synthetic variety"]')!
    expect(grape).toBeTruthy()
    await act(async () => {
      Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")!.set!.call(grape, "My own edited variety")
      grape.dispatchEvent(new Event("input", { bubbles: true }))
    })
    await show("v1", false)
    expect(container.textContent).not.toContain("Synthetic source")
    expect(container.querySelector(".wine-facts__form")).toBeNull()
    await show("v1", true)
    expect(container.querySelector<HTMLInputElement>('.wine-facts__form input[value="My own edited variety"]')).toBeTruthy()
    await show("v1", false)
    get.mockResolvedValue({ status: "unavailable", reason: null, sources: [], values: null })
    await show("v1", true)
    expect(container.querySelector(".wine-facts__form")).toBeNull()
    expect(container.querySelector<HTMLInputElement>('input[value="Synthetic variety"]')).toBeNull()
    await show("v2", true)
    expect(container.querySelector(".wine-facts__form")).toBeNull()
    expect(container.textContent).toContain("Documentary authorization needs to be refreshed.")
    expect(get).toHaveBeenCalled()
  } finally {
    await act(async () => root.unmount())
    get.mockRestore()
    vi.unstubAllGlobals()
  }
})
