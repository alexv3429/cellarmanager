// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { afterEach, describe, expect, it, vi } from "vitest"
import { reviewFact } from "../data/commonLibraryFacts"
import { CommonFactReview } from "./CommonFactReview"

vi.mock("../data/commonLibraryFacts", () => ({ reviewFact: vi.fn() }))
vi.mock("../i18n/useLanguage", () => ({ useLanguage: () => ({ t: (value: string) => value }) }))
afterEach(() => { vi.clearAllMocks(); vi.unstubAllGlobals() })

describe("common fact review", () => {
  it("requires a reason and confirmation, and approves the displayed fingerprint only", async () => {
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
    vi.mocked(reviewFact).mockResolvedValue()
    const saved = vi.fn(), container = document.createElement("div"), root = createRoot(container)
    document.body.append(container)
    await act(async () => root.render(<CommonFactReview revisionId="draft" fingerprint="observed" onSaved={saved} />))
    await act(async () => container.querySelector("button")!.click())
    expect(container.querySelector<HTMLButtonElement>('button[type="submit"]')!.disabled).toBe(true)
    const reason = container.querySelector("textarea")!, checkbox = container.querySelector('input[type="checkbox"]') as HTMLInputElement
    await act(async () => {
      Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, "value")?.set?.call(reason, "Checked this source carefully")
      reason.dispatchEvent(new Event("input", { bubbles: true })); checkbox.click()
    })
    expect(container.querySelector<HTMLButtonElement>('button[type="submit"]')!.disabled).toBe(false)
    await act(async () => container.querySelector("form")!.dispatchEvent(new Event("submit", { bubbles: true, cancelable: true })))
    expect(reviewFact).toHaveBeenCalledWith("draft", "observed", "Checked this source carefully")
    expect(saved).toHaveBeenCalledOnce()
    await act(async () => root.unmount()); container.remove()
  })
})
