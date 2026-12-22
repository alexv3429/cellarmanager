// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { expect, it, vi } from "vitest"
import { getWinePersonalGuidance, type WinePersonalGuidance } from "../data/winePersonalGuidance"
import { WinePersonalGuidancePanel } from "./WinePersonalGuidancePanel"

const library = { wines: { white: { version: "first" } }, refresh: () => {} }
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


it("withdraws serving advice immediately when bottle identity changes and ignores a late reply", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  const container = document.createElement("div")
  const root = createRoot(container)
  const render = async (identityKey: string | null) => {
    await act(async () => root.render(<WinePersonalGuidancePanel wineId="white" identityKey={identityKey} isOnline />))
  }
  try {
    let late!: (value: WinePersonalGuidance) => void
    let fresh!: (value: WinePersonalGuidance) => void
    vi.mocked(getWinePersonalGuidance).mockReset()
      .mockResolvedValueOnce(serving(10))
      .mockReturnValueOnce(new Promise((resolve) => { late = resolve }))
      .mockReturnValueOnce(new Promise((resolve) => { fresh = resolve }))
    await render("vintage-one")
    expect(container.textContent).toContain("10–13")
    await render("vintage-two")
    expect(container.textContent).not.toContain("10–13")
    await render("vintage-three")
    await act(async () => late(serving(6)))
    expect(container.textContent).not.toContain("6–9")
    await act(async () => fresh(serving(8)))
    expect(container.textContent).toContain("8–11")
    await render(null)
    expect(container.textContent).not.toContain("8–11")
  } finally {
    await act(async () => root.unmount())
    vi.unstubAllGlobals()
  }
})


it("retains a private observation draft and its visibility during same-wine refresh", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  const container = document.createElement("div")
  const root = createRoot(container)
  let finish!: (value: WinePersonalGuidance) => void
  vi.mocked(getWinePersonalGuidance).mockReset().mockResolvedValueOnce(serving(10))
    .mockReturnValueOnce(new Promise((resolve) => { finish = resolve }))
  const show = (key: string) => act(async () => root.render(<WinePersonalGuidancePanel wineId="white" identityKey={key} isOnline />))
  try {
    await show("a")
    await act(async () => container.querySelector<HTMLButtonElement>(".wine-observations button")!.click())
    const note = container.querySelector<HTMLTextAreaElement>('textarea[name="note"]')!
    const visibility = container.querySelector<HTMLSelectElement>('select[name="visibility"]')!
    await act(async () => {
      Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, "value")!.set!.call(note, "Private draft")
      note.dispatchEvent(new Event("input", { bubbles: true }))
      visibility.value = "personal"
      visibility.dispatchEvent(new Event("change", { bubbles: true }))
    })
    await show("b")
    expect(container.querySelector('textarea[name="note"]')).toBeNull()
    await act(async () => finish(serving(8)))
    expect(container.querySelector<HTMLTextAreaElement>('textarea[name="note"]')?.value).toBe("Private draft")
    expect(container.querySelector<HTMLSelectElement>('select[name="visibility"]')?.value).toBe("personal")
  } finally {
    await act(async () => root.unmount())
    vi.unstubAllGlobals()
  }
})

it("clears private guidance on a coded denial and does not restore a late response", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  const container = document.createElement("div")
  const root = createRoot(container)
  let finish!: (value: WinePersonalGuidance) => void
  vi.mocked(getWinePersonalGuidance).mockReset().mockResolvedValueOnce(serving(10, ["Private source"]))
    .mockReturnValueOnce(new Promise((resolve) => { finish = resolve }))
    .mockRejectedValue(new Error("Request rejected", { cause: { code: "42501" } }))
  const show = (key: string) => act(async () => root.render(<WinePersonalGuidancePanel wineId="white" identityKey={key} isOnline />))
  try {
    await show("a")
    expect(container.textContent).toContain("Private source")
    await show("b")
    await show("c")
    expect(container.textContent).not.toContain("Private source")
    await act(async () => finish(serving(6, ["Revoked response"])))
    expect(container.textContent).not.toContain("Revoked response")
    expect(container.textContent).not.toContain("Private source")
  } finally {
    await act(async () => root.unmount())
    vi.unstubAllGlobals()
  }
})
