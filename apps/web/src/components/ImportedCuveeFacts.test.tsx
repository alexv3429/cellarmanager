// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { afterEach, describe, expect, it, vi } from "vitest"
import { previewImportedCuveeFact, stageImportedCuveeFact } from "../data/drinkingWindowProfileExchange"
import { ImportedCuveeFacts } from "./ImportedCuveeFacts"

vi.mock("../data/drinkingWindowProfileExchange", () => ({ previewImportedCuveeFact: vi.fn(), stageImportedCuveeFact: vi.fn() }))
vi.mock("../i18n/useLanguage", () => ({ useLanguage: () => ({ t: (value: string) => value }) }))
afterEach(() => { vi.resetAllMocks(); vi.unstubAllGlobals() })

describe("preparing cuvée information", () => {
  it("only prepares the selected cuvée and field after preview", async () => {
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
    vi.mocked(previewImportedCuveeFact).mockResolvedValueOnce({ text: "Gamay", sourceIds: ["source"], status: "ready", previewSha256: "hash" })
      .mockResolvedValueOnce({ text: "Gamay", sourceIds: ["source"], status: "already_staged", previewSha256: "next" })
    vi.mocked(stageImportedCuveeFact).mockResolvedValue()
    const container = document.createElement("div"), root = createRoot(container)
    document.body.append(container)
    await act(async () => root.render(<ImportedCuveeFacts profileId="profile" document={{ cuvees: [
      { id: "cuvee", name: "Synthetic cuvée", grape: "Gamay", style_summary: "Synthetic style" },
    ], sources: [{ id: "source", title: "Synthetic source" }] }} isOnline />))
    const select = container.querySelector<HTMLSelectElement>("select")!
    await act(async () => { select.value = "cuvee"; select.dispatchEvent(new Event("change", { bubbles: true })) })
    await act(async () => Array.from(container.querySelectorAll("button")).find((item) => item.textContent === "Examine this information")!.click())
    expect(container.textContent).toContain("Synthetic source")
    expect(previewImportedCuveeFact).toHaveBeenCalledWith("profile", "cuvee", "grape")
    await act(async () => Array.from(container.querySelectorAll("button")).find((item) => item.textContent === "Save this information for review")!.click())
    expect(stageImportedCuveeFact).toHaveBeenCalledWith("profile", "cuvee", "grape", "hash")
    expect(container.textContent).toContain("nothing has been published")
    await act(async () => root.unmount()); container.remove()
  })
  it("does not offer a lossy import of a blend", async () => {
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
    vi.mocked(previewImportedCuveeFact).mockResolvedValue({ text: "Grenache, Syrah", sourceIds: [], status: "unsupported", previewSha256: "hash" })
    const container = document.createElement("div"), root = createRoot(container)
    document.body.append(container)
    await act(async () => root.render(<ImportedCuveeFacts profileId="profile" document={{ cuvees: [
      { id: "cuvee", name: "Synthetic cuvée", grape: "Grenache, Syrah" },
    ] }} isOnline />))
    const select = container.querySelector<HTMLSelectElement>("select")!
    await act(async () => { select.value = "cuvee"; select.dispatchEvent(new Event("change", { bubbles: true })) })
    await act(async () => container.querySelector("button")!.click())
    expect(container.textContent).toContain("needs review before import")
    expect(stageImportedCuveeFact).not.toHaveBeenCalled()
    await act(async () => root.unmount()); container.remove()
  })
})
