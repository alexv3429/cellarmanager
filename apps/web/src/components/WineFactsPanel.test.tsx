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
