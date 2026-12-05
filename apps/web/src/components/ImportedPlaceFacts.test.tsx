// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { afterEach, describe, expect, it, vi } from "vitest"
import { previewImportedPlaceFact, stageImportedPlaceFact } from "../data/drinkingWindowProfileExchange"
import { ImportedPlaceFacts } from "./ImportedPlaceFacts"

vi.mock("../data/drinkingWindowProfileExchange", () => ({ previewImportedPlaceFact: vi.fn(), stageImportedPlaceFact: vi.fn() }))
vi.mock("../i18n/useLanguage", () => ({ useLanguage: () => ({ t: (value: string) => value }) }))
afterEach(() => { vi.resetAllMocks(); vi.unstubAllGlobals() })

describe("preparing imported place information", () => {
  it("previews one selected fact and prepares only that fact", async () => {
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
    vi.mocked(previewImportedPlaceFact).mockResolvedValueOnce({ text: "Synthetic history", sourceIds: ["source"], status: "ready", previewSha256: "hash" })
      .mockResolvedValueOnce({ text: "Synthetic history", sourceIds: ["source"], status: "already_staged", previewSha256: "next" })
    vi.mocked(stageImportedPlaceFact).mockResolvedValue()
    const container = document.createElement("div"), root = createRoot(container)
    document.body.append(container)
    await act(async () => root.render(<ImportedPlaceFacts profileId="place" document={{
      facts: [{ kind: "history" }, { kind: "grapes" }], sources: [{ id: "source", title: "Synthetic source" }],
    }} isOnline />))
    await act(async () => container.querySelector("button")!.click())
    expect(container.textContent).toContain("Synthetic source")
    expect(container.textContent).toContain("not yet checked")
    await act(async () => Array.from(container.querySelectorAll("button")).find((item) => item.textContent === "Save this information for review")!.click())
    expect(stageImportedPlaceFact).toHaveBeenCalledWith("place", 0, "hash")
    expect(container.textContent).toContain("nothing has been published")
    await act(async () => root.unmount()); container.remove()
  })
  it("keeps unsupported details in the file without offering a lossy import", async () => {
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
    vi.mocked(previewImportedPlaceFact).mockResolvedValue({ text: "Grape list", sourceIds: [], status: "unsupported", previewSha256: "hash" })
    const container = document.createElement("div"), root = createRoot(container)
    document.body.append(container)
    await act(async () => root.render(<ImportedPlaceFacts profileId="place" document={{ facts: [{ kind: "grapes" }] }} isOnline />))
    await act(async () => container.querySelector("button")!.click())
    expect(container.textContent).toContain("importing it is not yet supported")
    expect(container.querySelectorAll("button")).toHaveLength(1)
    expect(stageImportedPlaceFact).not.toHaveBeenCalled()
    await act(async () => root.unmount()); container.remove()
  })
})
