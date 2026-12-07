// @vitest-environment jsdom
import { act } from "react"
import { createRoot, type Root } from "react-dom/client"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { getSelectiveCandidate, listSelectiveVersions, prepareSelectiveCandidate } from "../data/selectiveReference"
import { PrepareSelectiveWindow } from "./PrepareSelectiveWindow"

vi.mock("../data/selectiveReference", () => ({ getSelectiveCandidate: vi.fn(), listSelectiveVersions: vi.fn(), prepareSelectiveCandidate: vi.fn() }))
vi.mock("../i18n/useLanguage", () => ({ useLanguage: () => ({ t: (value: string) => value }) }))
const candidate = { id: "row", sha256: "a".repeat(64), profileKind: "producer", profileId: "producer",
  previousId: "old", previousSha256: "b".repeat(64), unchanged: false,
  first: 2025, bestStart: 2028, bestEnd: 2035, previousFirst: 2024, previousBestStart: 2026, previousBestEnd: 2030 }
let container: HTMLDivElement
let root: Root
beforeEach(() => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  vi.mocked(getSelectiveCandidate).mockResolvedValue(candidate)
  vi.mocked(listSelectiveVersions).mockResolvedValue([])
  vi.mocked(prepareSelectiveCandidate).mockResolvedValue("revision")
  container = document.createElement("div"); document.body.append(container); root = createRoot(container)
})
afterEach(async () => { await act(async () => root.unmount()); container.remove(); vi.clearAllMocks(); vi.unstubAllGlobals() })

describe("preparing one window", () => {
  it("shows both sets of dates and requires an explanation before preparing", async () => {
    const onPrepared = vi.fn()
    await act(async () => root.render(<PrepareSelectiveWindow rowId="row" isOnline onPrepared={onPrepared} />))
    await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent === "Prepare these dates for publication")?.click())
    expect(container.textContent).toContain("2024 / 2026–2030")
    expect(container.textContent).toContain("2025 / 2028–2035")
    const submit = container.querySelector<HTMLButtonElement>('button[type="submit"]')!
    expect(submit.disabled).toBe(true)
    const input = container.querySelector("textarea")!
    await act(async () => {
      Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, "value")?.set?.call(input, "The sources were reviewed.")
      input.dispatchEvent(new Event("input", { bubbles: true }))
    })
    await act(async () => submit.click())
    expect(prepareSelectiveCandidate).toHaveBeenCalledWith(candidate, "The sources were reviewed.", null, expect.any(String))
    expect(container.textContent).toContain("Nothing has been published")
    await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent === "Review the publication")?.click())
    expect(onPrepared).toHaveBeenCalledWith("revision")
  })

  it("does not offer an identical published window for preparation", async () => {
    vi.mocked(getSelectiveCandidate).mockResolvedValue({ ...candidate, unchanged: true })
    await act(async () => root.render(<PrepareSelectiveWindow rowId="row" isOnline onPrepared={vi.fn()} />))
    await act(async () => [...container.querySelectorAll("button")].find((button) => button.textContent === "Prepare these dates for publication")?.click())
    expect(container.textContent).toContain("already match the published reference")
    expect(container.querySelector('button[type="submit"]')).toBeNull()
  })
})
