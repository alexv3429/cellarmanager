// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { afterEach, expect, it, vi } from "vitest"
import { getFactRemoval, prepareFactRemoval } from "../data/commonLibraryFactRevisions"
import { PrepareFactRemoval } from "./PrepareFactRemoval"

vi.mock("../data/commonLibraryFactRevisions", () => ({ getFactRemoval: vi.fn(), prepareFactRemoval: vi.fn() }))
vi.mock("../i18n/useLanguage", () => ({ useLanguage: () => ({ t: (value: string) => value }) }))
afterEach(() => { vi.clearAllMocks(); vi.unstubAllGlobals() })
it("requires a reason and prepares, but does not publish, a fact removal", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  vi.mocked(getFactRemoval).mockResolvedValue({ id: "fact", fingerprint: "hash" })
  vi.mocked(prepareFactRemoval).mockResolvedValue("revision")
  const container = document.createElement("div"), root = createRoot(container), onPrepared = vi.fn()
  document.body.append(container)
  await act(async () => root.render(<PrepareFactRemoval factId="fact" isOnline onPrepared={onPrepared} />))
  await act(async () => container.querySelector("button")!.click())
  expect(container.textContent).toContain("Nothing is removed until publication")
  expect(container.querySelector<HTMLButtonElement>('button[type="submit"]')!.disabled).toBe(true)
  expect(prepareFactRemoval).not.toHaveBeenCalled()
  const area = container.querySelector("textarea")!
  await act(async () => { Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, "value")?.set?.call(area, "Incorrect synthetic information")
    area.dispatchEvent(new Event("input", { bubbles: true })) })
  await act(async () => container.querySelector("form")!.dispatchEvent(new Event("submit", { bubbles: true, cancelable: true })))
  expect(prepareFactRemoval).toHaveBeenCalledWith({ id: "fact", fingerprint: "hash" }, "Incorrect synthetic information", expect.any(String))
  expect(container.textContent).toContain("Nothing has been published")
  await act(async () => Array.from(container.querySelectorAll("button")).find((button) => button.textContent === "Review the publication")!.click())
  expect(onPrepared).toHaveBeenCalledWith("revision")
  await act(async () => root.unmount()); container.remove()
})
