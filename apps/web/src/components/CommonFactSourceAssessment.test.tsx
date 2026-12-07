// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { afterEach, describe, expect, it, vi } from "vitest"
import { assessFactSource, getFactSourceLeads, searchFactSourceCatalog } from "../data/commonLibraryFacts"
import { CommonFactSourceAssessment } from "./CommonFactSourceAssessment"

vi.mock("../data/commonLibraryFacts", () => ({ assessFactSource: vi.fn(), getFactSourceLeads: vi.fn(), searchFactSourceCatalog: vi.fn() }))
vi.mock("../i18n/useLanguage", () => ({ useLanguage: () => ({ t: (value: string) => value }) }))
afterEach(() => { vi.resetAllMocks(); vi.unstubAllGlobals() })

describe("common source assessment", () => {
  it("explains when a source search has no result and clears the message for a new search", async () => {
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
    vi.mocked(getFactSourceLeads).mockResolvedValue([])
    vi.mocked(searchFactSourceCatalog).mockResolvedValue([])
    const container = document.createElement("div"), root = createRoot(container)
    document.body.append(container)
    await act(async () => root.render(<CommonFactSourceAssessment revisionId="fact" fingerprint="hash" onSaved={() => undefined} />))
    await act(async () => container.querySelector("button")!.click())
    const name = container.querySelector<HTMLInputElement>('input:not([type="url"])')!
    async function setName(value: string) {
      await act(async () => { Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")!.set!.call(name, value)
        name.dispatchEvent(new Event("input", { bubbles: true })) })
    }
    await setName("Unknown source")
    await act(async () => Array.from(container.querySelectorAll("button")).find((item) => item.textContent === "Find an existing source")!.click())
    expect(container.textContent).toContain("No existing source found. You can describe a new source below.")
    await setName("Another source")
    expect(container.textContent).not.toContain("No existing source found.")
    await act(async () => root.unmount()); container.remove()
  })
  it("requires explicit review and preserves the request key on retry", async () => {
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
    vi.mocked(getFactSourceLeads).mockResolvedValue([{ name: "Synthetic reference", url: "https://example.test/article" }])
    vi.mocked(assessFactSource).mockRejectedValueOnce(new Error("Temporary failure")).mockResolvedValueOnce()
    const saved = vi.fn(), container = document.createElement("div"), root = createRoot(container)
    document.body.append(container)
    await act(async () => root.render(<CommonFactSourceAssessment revisionId="fact" fingerprint="hash" onSaved={saved} />))
    expect(container.textContent).toContain("Sources proposed by the import — not yet verified:")
    expect(container.textContent).toContain("Synthetic reference")
    expect(assessFactSource).not.toHaveBeenCalled()
    await act(async () => container.querySelector("button")!.click())
    expect(container.textContent).toContain("Synthetic reference")
    await act(async () => Array.from(container.querySelectorAll("button")).find((item) => item.textContent === "Synthetic reference")!.click())
    async function setField(element: HTMLInputElement | HTMLTextAreaElement, value: string) {
      await act(async () => {
        const prototype = element instanceof HTMLTextAreaElement ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype
        Object.getOwnPropertyDescriptor(prototype, "value")!.set!.call(element, value)
        element.dispatchEvent(new Event("input", { bubbles: true }))
      })
    }
    await act(async () => Array.from(container.querySelectorAll("button")).find((item) => item.textContent === "Continue")!.click())
    await setField(container.querySelector("textarea")!, "This source supports the synthetic information.")
    const continueButton = Array.from(container.querySelectorAll("button")).find((item) => item.textContent === "Continue")!
    expect(continueButton.disabled).toBe(true)
    await act(async () => container.querySelector<HTMLInputElement>('input[type="checkbox"]')!.click())
    await act(async () => continueButton.click())
    await setField(container.querySelector<HTMLInputElement>('input[type="url"]')!, "https://example.test/terms")
    await setField(container.querySelector("textarea")!, "These terms allow retention and reuse of the reference.")
    const save = Array.from(container.querySelectorAll("button")).find((item) => item.textContent === "Save this source assessment")!
    expect(save.disabled).toBe(true)
    await act(async () => container.querySelector<HTMLInputElement>('input[type="checkbox"]')!.click())
    expect(save.disabled).toBe(false)
    await act(async () => save.click())
    expect(saved).not.toHaveBeenCalled()
    expect(container.textContent).toContain("Temporary failure")
    await act(async () => save.click())
    expect(saved).toHaveBeenCalledOnce()
    const first = vi.mocked(assessFactSource).mock.calls[0][0], second = vi.mocked(assessFactSource).mock.calls[1][0]
    expect(first.requestId).toBe(second.requestId)
    expect(second).toMatchObject({ revisionId: "fact", fingerprint: "hash", sourceUrl: "https://example.test/article", claimChecked: true, rightsChecked: true })
    expect(searchFactSourceCatalog).not.toHaveBeenCalled()
    await act(async () => Array.from(container.querySelectorAll("button")).find((item) => item.textContent === "Back")!.click())
    await act(async () => Array.from(container.querySelectorAll("button")).find((item) => item.textContent === "Back")!.click())
    await setField(container.querySelector<HTMLInputElement>('input[type="url"]')!, "https://example.test/other")
    await act(async () => Array.from(container.querySelectorAll("button")).find((item) => item.textContent === "Continue")!.click())
    expect(container.querySelector<HTMLInputElement>('input[type="checkbox"]')!.checked).toBe(false)
    await act(async () => root.unmount()); container.remove()
  })
})
