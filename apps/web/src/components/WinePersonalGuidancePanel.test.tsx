// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { expect, it, vi } from "vitest"
import { getWinePersonalGuidance, type WinePersonalGuidance } from "../data/winePersonalGuidance"
import { WinePersonalGuidancePanel } from "./WinePersonalGuidancePanel"

const library = { version: "global-1", pairing_version: "pairing-1", wines: { white: { version: "first" } }, authorizationCurrent: true, limited: false, refresh: () => {} }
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

it("hides source-derived service when authorization expires without discarding a private draft", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  const container = document.createElement("div")
  const root = createRoot(container)
  let finish!: (value: WinePersonalGuidance) => void
  vi.mocked(getWinePersonalGuidance).mockReset().mockResolvedValueOnce(serving(10, ["Synthetic licensed source"]))
    .mockReturnValueOnce(new Promise((resolve) => { finish = resolve }))
  const show = () => act(async () => root.render(<WinePersonalGuidancePanel wineId="white" isOnline />))
  try {
    library.authorizationCurrent = true
    await show()
    expect(container.textContent).toContain("Synthetic licensed source")
    await act(async () => container.querySelector<HTMLButtonElement>(".wine-observations button")!.click())
    const note = () => container.querySelector<HTMLTextAreaElement>(".wine-observations textarea")
    note()!.value = "Private draft"
    library.authorizationCurrent = false
    await show()
    expect(container.textContent).not.toContain("Synthetic licensed source")
    expect(container.textContent).not.toContain("10–13")
    expect(note()?.value).toBe("Private draft")
    library.authorizationCurrent = true
    await show()
    expect(container.textContent).not.toContain("Synthetic licensed source")
    await act(async () => finish(serving(8)))
    expect(container.textContent).toContain("8–11")
    expect(note()?.value).toBe("Private draft")
  } finally {
    library.authorizationCurrent = true
    await act(async () => root.unmount())
    vi.unstubAllGlobals()
  }
})

it("refreshes untouched serving fields while retaining only explicit edits after rights change", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  const container = document.createElement("div")
  const root = createRoot(container)
  let finish!: (value: WinePersonalGuidance) => void
  const first = serving(7)
  first.serving.model = { ...first.serving.model!, aerationMinMinutes: 25, aerationMaxMinutes: 50, method: "decant" }
  vi.mocked(getWinePersonalGuidance).mockReset().mockResolvedValueOnce(first)
    .mockReturnValueOnce(new Promise((resolve) => { finish = resolve }))
  const show = () => act(async () => root.render(<WinePersonalGuidancePanel wineId="white" canManageCellar isOnline />))
  const input = (name: string) => container.querySelector<HTMLInputElement>(`.wine-serving__override [name="${name}"]`)!
  try {
    library.authorizationCurrent = true
    await show()
    expect(input("temperatureMaxC").value).toBe("10")
    expect(container.querySelector<HTMLSelectElement>('[name="method"]')?.value).toBe("decant")
    await act(async () => {
      Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")!.set!.call(input("temperatureMinC"), "9")
      input("temperatureMinC").dispatchEvent(new Event("input", { bubbles: true }))
    })
    library.authorizationCurrent = false
    await show()
    expect(input("temperatureMinC").value).toBe("9")
    expect(input("temperatureMaxC").value).toBe("16")
    expect(input("aerationMaxMinutes").value).toBe("15")
    expect(container.querySelector<HTMLSelectElement>('[name="method"]')?.value).toBe("none")
    expect(container.querySelector<HTMLButtonElement>('.wine-serving__override [type="submit"]')?.disabled).toBe(true)
    library.authorizationCurrent = true
    await show()
    await act(async () => finish(serving(17)))
    expect(input("temperatureMinC").value).toBe("9")
    expect(input("temperatureMaxC").value).toBe("20")
    expect(container.querySelector<HTMLSelectElement>('[name="method"]')?.value).toBe("none")
  } finally {
    library.authorizationCurrent = true
    await act(async () => root.unmount())
    vi.unstubAllGlobals()
  }
})

it("invalidates an archived narrative when only shared source generation changes", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  const container = document.createElement("div")
  const root = createRoot(container)
  let finish!: (value: WinePersonalGuidance) => void
  const first = serving(10)
  first.editorialGuidance = { service: [], pairing: [{ text: "Synthetic archived pairing", scope: "product",
    language: "en", published: false, sources: [] }] }
  vi.mocked(getWinePersonalGuidance).mockReset().mockResolvedValueOnce(first)
    .mockReturnValueOnce(new Promise((resolve) => { finish = resolve }))
  const show = () => act(async () => root.render(<WinePersonalGuidancePanel wineId="white" isOnline />))
  try {
    library.version = "generation-one"
    await show()
    expect(container.textContent).toContain("Synthetic archived pairing")
    await act(async () => container.querySelector<HTMLButtonElement>(".wine-observations button")!.click())
    const note = () => container.querySelector<HTMLTextAreaElement>(".wine-observations textarea")
    note()!.value = "Private draft"
    library.version = "generation-two"
    await show()
    expect(container.textContent).not.toContain("Synthetic archived pairing")
    expect(note()?.value).toBe("Private draft")
    await act(async () => finish(serving(8)))
    expect(container.textContent).not.toContain("Synthetic archived pairing")
    expect(note()?.value).toBe("Private draft")
  } finally {
    library.version = "global-1"
    await act(async () => root.unmount())
    vi.unstubAllGlobals()
  }
})
