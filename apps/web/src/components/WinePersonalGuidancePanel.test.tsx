// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { expect, it, vi } from "vitest"
import { getWinePersonalGuidance, type WinePersonalGuidance } from "../data/winePersonalGuidance"
import { WinePersonalGuidancePanel } from "./WinePersonalGuidancePanel"

const library = { wines: { white: { version: "first" } } }
vi.mock("./useLibrary", () => ({ useLibrary: () => library }))
vi.mock("../data/winePersonalGuidance", () => ({ getWinePersonalGuidance: vi.fn() }))

function serving(temperatureMinC: number, sources: string[] = []): WinePersonalGuidance {
  return {
    wineId: "white", observations: [],
    serving: {
      assessmentReason: null, demandStatus: "complete", override: null, structureSources: sources,
      model: { method: "none", confidence: 0.5, confidenceLabel: "medium", specificity: "cuvee",
        calculatedAt: "2026-10-10", temperatureMinC, temperatureMaxC: temperatureMinC + 3,
        aerationMinMinutes: 0, aerationMaxMinutes: 0, warnings: [], reasons: [] },
    },
  }
}

it("keeps a private draft while invalidating a withdrawn source and ignoring late guidance", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  const container = document.createElement("div")
  const root = createRoot(container)
  const render = async (version: string) => {
    library.wines.white.version = version
    await act(async () => root.render(<WinePersonalGuidancePanel wineId="white" isOnline />))
  }
  try {
    let finish!: (value: WinePersonalGuidance) => void
    vi.mocked(getWinePersonalGuidance)
      .mockResolvedValueOnce(serving(10, ["First source"]))
      .mockReturnValueOnce(new Promise((resolve) => { finish = resolve }))
      .mockResolvedValueOnce(serving(8))
    await render("shared")
    expect(container.textContent).toContain("First source")
    expect(container.textContent).toContain("10–13")
    await act(async () => container.querySelector<HTMLButtonElement>(".wine-observations button")!.click())
    const note = () => container.querySelector<HTMLTextAreaElement>(".wine-observations textarea")
    note()!.value = "Unfinished personal note"
    await render("slow")
    expect(container.textContent).not.toContain("First source")
    expect(container.textContent).not.toContain("10–13")
    await render("withdrawn")
    await act(async () => finish(serving(6, ["Old answer"])))
    expect(container.textContent).not.toContain("Old answer")
    expect(container.textContent).toContain("8–11")
    expect(note()?.value).toBe("Unfinished personal note")
  } finally {
    await act(async () => root.unmount())
    vi.unstubAllGlobals()
  }
})
