// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { afterEach, expect, it, vi } from "vitest"
import { getWindowRemoval, prepareWindowRemoval } from "../data/selectiveReference"
import { PrepareWindowRemoval } from "./PrepareWindowRemoval"

vi.mock("../data/selectiveReference", () => ({ getWindowRemoval: vi.fn(), prepareWindowRemoval: vi.fn() }))
vi.mock("../i18n/useLanguage", () => ({ useLanguage: () => ({ t: (value: string) => value }) }))
afterEach(() => { vi.clearAllMocks(); vi.unstubAllGlobals() })
it("requires a reason and only prepares the selected removal", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  vi.mocked(getWindowRemoval).mockResolvedValue({ id: "row", sha256: "hash", first: 2025, bestStart: 2028, bestEnd: 2040 })
  vi.mocked(prepareWindowRemoval).mockResolvedValue("revision")
  const container = document.createElement("div"), root = createRoot(container), onPrepared = vi.fn()
  document.body.append(container)
  await act(async () => root.render(<PrepareWindowRemoval rowId="row" isOnline onPrepared={onPrepared} />))
  await act(async () => container.querySelector("button")!.click())
  expect(container.textContent).toContain("2025 / 2028–2040")
  expect(container.textContent).toContain("Nothing is removed until publication")
  expect(container.querySelector<HTMLButtonElement>('button[type="submit"]')!.disabled).toBe(true)
  expect(prepareWindowRemoval).not.toHaveBeenCalled()
  const area = container.querySelector("textarea")!
  await act(async () => { Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, "value")?.set?.call(area, "Incorrect synthetic window")
    area.dispatchEvent(new Event("input", { bubbles: true })) })
  await act(async () => container.querySelector("form")!.dispatchEvent(new Event("submit", { bubbles: true, cancelable: true })))
  expect(prepareWindowRemoval).toHaveBeenCalledWith(expect.objectContaining({ id: "row", sha256: "hash" }), "Incorrect synthetic window", expect.any(String))
  expect(container.textContent).toContain("Nothing has been published")
  await act(async () => Array.from(container.querySelectorAll("button")).find((button) => button.textContent === "Review the publication")!.click())
  expect(onPrepared).toHaveBeenCalledWith("revision")
  await act(async () => root.unmount()); container.remove()
})
