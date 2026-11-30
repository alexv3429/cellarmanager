// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { afterEach, describe, expect, it, vi } from "vitest"
import { attachFactSource, getFactSources } from "../data/commonLibraryFacts"
import { CommonFactSourcePicker } from "./CommonFactSourcePicker"

vi.mock("../data/commonLibraryFacts", () => ({ attachFactSource: vi.fn(), getFactSources: vi.fn() }))
vi.mock("../i18n/useLanguage", () => ({ useLanguage: () => ({ t: (value: string) => value }) }))
afterEach(() => { vi.clearAllMocks(); vi.unstubAllGlobals() })

describe("common fact source picker", () => {
  it("links only a source explicitly selected for the draft", async () => {
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
    vi.mocked(getFactSources).mockResolvedValue({ items: [{ id: "source", name: "Synthetic source", url: null }], hasMore: false })
    vi.mocked(attachFactSource).mockResolvedValue()
    const saved = vi.fn(), container = document.createElement("div"), root = createRoot(container)
    document.body.append(container)
    await act(async () => root.render(<CommonFactSourcePicker revisionId="draft" onSaved={saved} />))
    await act(async () => container.querySelector("button")!.click())
    expect(getFactSources).toHaveBeenCalledWith("draft")
    const select = container.querySelector("select")!
    await act(async () => { select.value = "source"; select.dispatchEvent(new Event("change", { bubbles: true })) })
    const button = Array.from(container.querySelectorAll("button")).find((item) => item.textContent === "Attach this source")!
    await act(async () => button.click())
    expect(attachFactSource).toHaveBeenCalledWith("draft", "source")
    expect(saved).toHaveBeenCalledOnce()
    await act(async () => root.unmount()); container.remove()
  })
})
