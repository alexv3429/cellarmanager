// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { afterEach, describe, expect, it, vi } from "vitest"
import { previewImportedProducerStyle, stageImportedProducerStyle } from "../data/drinkingWindowProfileExchange"
import { ImportedProducerStyle } from "./ImportedProducerStyle"

vi.mock("../data/drinkingWindowProfileExchange", () => ({ previewImportedProducerStyle: vi.fn(), stageImportedProducerStyle: vi.fn() }))
vi.mock("../i18n/useLanguage", () => ({ useLanguage: () => ({ t: (value: string) => value }) }))
afterEach(() => { vi.clearAllMocks(); vi.unstubAllGlobals() })

describe("preparing imported producer knowledge", () => {
  it("shows source leads and saves only after an explicit review of the preview", async () => {
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
    vi.mocked(previewImportedProducerStyle).mockResolvedValueOnce({ text: "Synthetic style", sourceIds: ["source"], status: "ready", previewSha256: "hash" })
      .mockResolvedValueOnce({ text: "Synthetic style", sourceIds: ["source"], status: "already_staged", previewSha256: "new-hash" })
    vi.mocked(stageImportedProducerStyle).mockResolvedValue()
    const container = document.createElement("div"), root = createRoot(container)
    document.body.append(container)
    await act(async () => root.render(<ImportedProducerStyle profileId="profile" document={{ language: "fr", sources: [{ id: "source", title: "Synthetic reference" }] }} isOnline />))
    expect(stageImportedProducerStyle).not.toHaveBeenCalled()
    await act(async () => container.querySelector("button")!.click())
    expect(container.textContent).toContain("Synthetic style")
    expect(container.textContent).toContain("Synthetic reference")
    expect(container.textContent).toContain("not yet checked")
    const save = Array.from(container.querySelectorAll("button")).find((item) => item.textContent === "Save this information for review")!
    await act(async () => save.click())
    expect(stageImportedProducerStyle).toHaveBeenCalledWith("profile", "fr", "hash")
    expect(container.textContent).toContain("nothing has been published")
    expect(container.textContent).toContain("already in the library")
    await act(async () => root.unmount()); container.remove()
  })
  it("does not offer to save an ambiguous identity or conflicting information", async () => {
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
    vi.mocked(previewImportedProducerStyle).mockResolvedValue({ text: "Changed", sourceIds: [], status: "conflict", previewSha256: "hash" })
    const container = document.createElement("div"), root = createRoot(container)
    document.body.append(container)
    await act(async () => root.render(<ImportedProducerStyle profileId="profile" document={{ language: "fr" }} isOnline />))
    await act(async () => container.querySelector("button")!.click())
    expect(container.textContent).toContain("prepare a correction")
    expect(container.querySelectorAll("button")).toHaveLength(1)
    expect(stageImportedProducerStyle).not.toHaveBeenCalled()
    await act(async () => root.unmount()); container.remove()
  })
  it("uses the contribution language and does not assume French when it is missing", async () => {
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
    vi.mocked(previewImportedProducerStyle).mockResolvedValue({ text: "English text", sourceIds: [], status: "ready", previewSha256: "hash" })
    const container = document.createElement("div"), root = createRoot(container)
    document.body.append(container)
    await act(async () => root.render(<ImportedProducerStyle profileId="english" document={{ language: "en" }} isOnline />))
    await act(async () => container.querySelector("button")!.click())
    expect(previewImportedProducerStyle).toHaveBeenCalledWith("english", "en")
    await act(async () => root.render(<ImportedProducerStyle key="missing" profileId="missing" document={{}} isOnline />))
    expect(container.querySelector("button")!.disabled).toBe(true)
    await act(async () => root.unmount()); container.remove()
  })
})
