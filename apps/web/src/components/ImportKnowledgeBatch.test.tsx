// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { describe, expect, it, vi } from "vitest"
import { previewImportedCuveeFact, stageImportedCuveeFact } from "../data/drinkingWindowProfileExchange"
import { ImportKnowledgeBatch } from "./ImportKnowledgeBatch"
vi.mock("../i18n/useLanguage", () => ({ useLanguage: () => ({ t: (key: string, values?: Record<string, string>) =>
  Object.entries(values ?? {}).reduce((text, [name, value]) => text.replace(`{${name}}`, value), key) }) }))
vi.mock("../data/drinkingWindowProfileExchange", () => ({ previewImportedProducerStyle: vi.fn(), stageImportedProducerStyle: vi.fn(),
  previewImportedPlaceFact: vi.fn(), stageImportedPlaceFact: vi.fn(), previewImportedCuveeFact: vi.fn(),
  stageImportedCuveeFact: vi.fn(), previewImportedCuveeStructure: vi.fn(), stageImportedCuveeStructure: vi.fn() }))
describe("bulk preparation of imported knowledge", () => {
  it("prepares only individually checked compatible entries and leaves conflicts untouched", async () => {
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
    vi.mocked(previewImportedCuveeFact).mockImplementation(async (_id, _cuvee, field) => ({ status: field === "grape" ? "ready" : "conflict", previewSha256: "a".repeat(64), text: "Synthetic", sourceIds: [] }))
    vi.mocked(stageImportedCuveeFact).mockResolvedValue()
    const container = document.createElement("div"), root = createRoot(container)
    document.body.append(container)
    await act(async () => root.render(<ImportKnowledgeBatch profileId="fiction" kind="producer" isOnline
      document={{ cuvees: [{ id: "c", name: "Synthetic", grape: "Gamay", style_summary: "Example" }] }} />))
    await act(async () => container.querySelector("button")!.click())
    expect(container.textContent).toContain("1 ready or reusable")
    expect(container.textContent).toContain("1 need attention")
    await act(async () => Array.from(container.querySelectorAll("button")).find((button) => button.textContent === "Prepare compatible information for review")!.click())
    expect(stageImportedCuveeFact).toHaveBeenCalledTimes(1)
    expect(stageImportedCuveeFact).toHaveBeenCalledWith("fiction", "c", "grape", "a".repeat(64))
    expect(container.textContent).toContain("Nothing was approved or published")
    await act(async () => root.unmount()); container.remove(); vi.unstubAllGlobals()
  })
})
