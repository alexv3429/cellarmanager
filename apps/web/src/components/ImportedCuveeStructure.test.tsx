// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { afterEach, expect, it, vi } from "vitest"
import { previewImportedCuveeStructure, stageImportedCuveeStructure } from "../data/drinkingWindowProfileExchange"
import { ImportedCuveeStructure } from "./ImportedCuveeStructure"

vi.mock("../data/drinkingWindowProfileExchange", () => ({ previewImportedCuveeStructure: vi.fn(), stageImportedCuveeStructure: vi.fn() }))
vi.mock("../i18n/useLanguage", () => ({ useLanguage: () => ({ t: (value: string) => value }) }))
afterEach(() => { vi.clearAllMocks(); vi.unstubAllGlobals() })
it("shows modelled values and unreviewed sources before explicit preparation", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  vi.mocked(previewImportedCuveeStructure).mockResolvedValueOnce({ status: "ready", previewSha256: "hash", confidence: "low",
    traits: { body: 3, concentration: 4 }, aromas: ["fruit"], sourceIds: ["source"] })
    .mockResolvedValueOnce({ status: "already_staged", previewSha256: "next", confidence: "low", traits: {}, aromas: [], sourceIds: [] })
  vi.mocked(stageImportedCuveeStructure).mockResolvedValue()
  const container = document.createElement("div"), root = createRoot(container)
  document.body.append(container)
  await act(async () => root.render(<ImportedCuveeStructure profileId="profile" document={{
    structure_profiles: [{ cuvee_id: "cuvee" }], cuvees: [{ id: "cuvee", name: "Synthetic cuvée" }],
    sources: [{ id: "source", title: "Synthetic source" }],
  }} isOnline />))
  expect(container.textContent).toContain("editorial hypotheses")
  const select = container.querySelector<HTMLSelectElement>("select")!
  await act(async () => { select.value = "0"; select.dispatchEvent(new Event("change", { bubbles: true })) })
  await act(async () => container.querySelector("button")!.click())
  expect(container.textContent).toContain("Concentration: 4 / 5")
  expect(container.textContent).toContain("Synthetic source")
  expect(stageImportedCuveeStructure).not.toHaveBeenCalled()
  await act(async () => Array.from(container.querySelectorAll("button")).find((item) => item.textContent === "Save this information for review")!.click())
  expect(stageImportedCuveeStructure).toHaveBeenCalledWith("profile", 0, "hash")
  expect(container.textContent).toContain("nothing has been published")
  await act(async () => root.unmount()); container.remove()
})
