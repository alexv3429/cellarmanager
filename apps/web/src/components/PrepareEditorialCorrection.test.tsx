// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { afterEach, beforeEach, expect, it, vi } from "vitest"
import { getWindowRemoval, prepareEditorialCorrection } from "../data/selectiveReference"
import { PrepareEditorialCorrection } from "./PrepareEditorialCorrection"

vi.mock("../data/selectiveReference", () => ({ getWindowRemoval: vi.fn(), prepareEditorialCorrection: vi.fn() }))

let container: HTMLDivElement
let root: ReturnType<typeof createRoot>
beforeEach(() => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  vi.mocked(getWindowRemoval).mockResolvedValue({ id: "row", sha256: "a".repeat(64), first: 2025, bestStart: 2028, bestEnd: 2040 })
  vi.mocked(prepareEditorialCorrection).mockResolvedValue({ versionId: "draft", rowId: "new-row" })
  container = document.createElement("div"); document.body.append(container); root = createRoot(container)
})
afterEach(async () => { await act(async () => root.unmount()); container.remove(); vi.clearAllMocks(); vi.unstubAllGlobals() })

it("creates an unapproved draft only after an explicit preparation step", async () => {
  const onPrepared = vi.fn().mockResolvedValue(undefined)
  await act(async () => root.render(<PrepareEditorialCorrection rowId="row" versionId="active" isOnline onPrepared={onPrepared} />))
  expect(prepareEditorialCorrection).not.toHaveBeenCalled()
  await act(async () => container.querySelector("button")?.click())
  expect(container.textContent).toContain("2025 / 2028–2040")
  expect(container.textContent).toContain("Nothing is approved or published")
  await act(async () => [...container.querySelectorAll("button")].find((item) => item.textContent === "Create correction draft")?.click())
  expect(prepareEditorialCorrection).toHaveBeenCalledWith(expect.objectContaining({ id: "row" }), "active", expect.any(String))
  expect(onPrepared).toHaveBeenCalledWith("new-row")
  expect(container.textContent).toContain("Nothing has been approved or published")
})
