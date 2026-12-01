// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { afterEach, describe, expect, it, vi } from "vitest"
import { getFactReviewFingerprint } from "../data/commonLibraryFacts"
import { prepareFactRevision } from "../data/commonLibraryFactRevisions"
import { PrepareFactRevision } from "./PrepareFactRevision"

vi.mock("../data/commonLibraryFacts", () => ({ getFactReviewFingerprint: vi.fn() }))
vi.mock("../data/commonLibraryFactRevisions", () => ({ prepareFactRevision: vi.fn() }))
vi.mock("../i18n/useLanguage", () => ({ useLanguage: () => ({ t: (value: string) => value }) }))
afterEach(() => { vi.clearAllMocks(); vi.unstubAllGlobals() })
describe("preparing a fact for publication", () => {
  it("requires a reason and stages only the selected reviewed fact", async () => {
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
    vi.mocked(getFactReviewFingerprint).mockResolvedValue("observed-hash"); vi.mocked(prepareFactRevision).mockResolvedValue("revision")
    const prepared = vi.fn(), container = document.createElement("div"), root = createRoot(container)
    document.body.append(container)
    await act(async () => root.render(<PrepareFactRevision factId="fact" isOnline onPrepared={prepared} />))
    await act(async () => container.querySelector("button")!.click())
    expect(container.querySelector<HTMLButtonElement>('button[type="submit"]')!.disabled).toBe(true)
    const reason = container.querySelector("textarea")!
    await act(async () => { Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, "value")?.set?.call(reason, "Synthetic publication reason")
      reason.dispatchEvent(new Event("input", { bubbles: true })) })
    await act(async () => container.querySelector("form")!.dispatchEvent(new Event("submit", { bubbles: true, cancelable: true })))
    expect(prepareFactRevision).toHaveBeenCalledWith(expect.any(String), "fact", "observed-hash", "Synthetic publication reason")
    expect(prepared).toHaveBeenCalledWith("revision")
    await act(async () => root.unmount()); container.remove()
  })
})
