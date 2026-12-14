// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { MaturityTimeline } from "./MaturityTimeline"

let container: HTMLDivElement
let root: ReturnType<typeof createRoot>
beforeEach(() => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  container = document.createElement("div")
  document.body.append(container)
  root = createRoot(container)
})
afterEach(async () => { await act(async () => root.unmount()); container.remove(); vi.unstubAllGlobals() })

describe("drinking timeline", () => {
  it("uses proportional calendar intervals, including the complete final year", async () => {
    await act(async () => root.render(<MaturityTimeline today={new Date(2026, 0, 1)} years={{
      firstTrialYear: 2025, bestStartYear: 2028, bestEndYear: 2040 }} />))
    const waiting = container.querySelector('[data-segment="waiting"]') as HTMLElement
    const tasting = container.querySelector('[data-segment="tasting"]') as HTMLElement
    const optimal = container.querySelector('[data-segment="optimal"]') as HTMLElement
    expect(parseFloat(tasting.style.width) / parseFloat(waiting.style.width)).toBeCloseTo(3)
    expect(parseFloat(optimal.style.width) / parseFloat(waiting.style.width)).toBeCloseTo(13)
    expect(parseFloat((container.querySelector(".maturity-timeline__today") as HTMLElement).style.left)).toBeCloseTo(100 * 2 / 18)
    expect([...container.querySelectorAll("dd")].map((item) => item.textContent)).toEqual(["2025", "2028", "2040"])
    expect(container.textContent).toContain("Today · 2026")
  })

  it("keeps today visible after the optimum without extending the green period", async () => {
    await act(async () => root.render(<MaturityTimeline today={new Date(2050, 0, 1)} years={{
      firstTrialYear: 2025, bestStartYear: 2028, bestEndYear: 2040 }} />))
    const optimal = container.querySelector('[data-segment="optimal"]') as HTMLElement
    const today = container.querySelector(".maturity-timeline__today") as HTMLElement
    expect(parseFloat(optimal.style.left) + parseFloat(optimal.style.width)).toBeLessThan(parseFloat(today.style.left))
    expect(container.textContent).toContain("Today · 2050")
  })

  it("shows only periods supported by known dates", async () => {
    await act(async () => root.render(<MaturityTimeline today={new Date(2026, 0, 1)} years={{
      firstTrialYear: 2025, bestStartYear: 2028, bestEndYear: null }} />))
    expect(container.querySelector('[data-segment="waiting"]')).not.toBeNull()
    expect(container.querySelector('[data-segment="tasting"]')).not.toBeNull()
    expect(container.querySelector('[data-segment="optimal"]')).toBeNull()
    expect(container.textContent).toContain("Some dates are missing")
    expect([...container.querySelectorAll("dd")].map((item) => item.textContent)).toEqual(["2025", "2028", "—"])
  })

  it("does not draw a misleading timeline for inconsistent dates", async () => {
    await act(async () => root.render(<MaturityTimeline years={{ firstTrialYear: 2030, bestStartYear: 2028, bestEndYear: 2040 }} />))
    expect(container.querySelector(".maturity-timeline__track")).toBeNull()
    expect(container.textContent).toContain("These dates are inconsistent")
  })
})
