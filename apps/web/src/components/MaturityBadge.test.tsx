// @vitest-environment jsdom
import { act } from "react"
import { createRoot, type Root } from "react-dom/client"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { getHouseholdMaturityOverview, type MaturityOverviewItem } from "../data/wineMaturity"
import { translate } from "../i18n/messages"
import { MaturityBadge, MaturityScope } from "./MaturityBadge"
import { LibraryContext, emptyLibrary } from "./useLibrary"
import { maturityLabel, useMaturityOverview, useMaturityRevision, useMaturitySnapshot } from "./useMaturity"

vi.mock("../data/wineMaturity", () => ({ getHouseholdMaturityOverview: vi.fn() }))

const decision = {
  offlineAllowed: true, wineId: "cinder", asOfDate: "2030-01-03", asOfYear: 2030, state: "ready", effectiveSource: "reviewed_reference",
  firstTrialYear: 2027, bestStartYear: 2029, bestEndYear: 2033, drinkByYear: 2039,
} as MaturityOverviewItem
const load = vi.mocked(getHouseholdMaturityOverview)
let root: Root
let container: HTMLDivElement

function Summary({ account, family, online }: { account: string; family: string; online: boolean }) {
  const { maturityByWineId, loading, error } = useMaturityOverview(family, online, account)
  const { invalidate } = useMaturitySnapshot(family, account)
  const revision = useMaturityRevision()
  return <>
    <MaturityBadge item={maturityByWineId.get("cinder")} isOnline={online} loading={loading} error={error} />
    <button type="button" onClick={invalidate}>{revision}</button>
  </>
}

async function render(online: boolean, account = "orca", family = "lagoon") {
  await act(async () => root.render(<MaturityScope>
    <Summary account={account} family={family} online={online} />
  </MaturityScope>))
}

beforeEach(() => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  load.mockReset()
  container = document.createElement("div")
  document.body.append(container)
  root = createRoot(container)
})

afterEach(async () => {
  await act(async () => root.unmount())
  container.remove()
  vi.unstubAllGlobals()
})

describe("one maturity label", () => {
  it.each([
    ["hold", 2026, "À attendre"],
    ["assess", 2027, "À essayer"],
    ["ready", 2029, "À point"],
    ["ready", 2033, "Fin de fenêtre"],
    ["assess-now", 2034, "Optimum estimé dépassé"],
    [null, 2034, "À préciser"],
  ] as const)("shows %s at the boundary in %d", (state, asOfYear, expected) => {
    expect(translate("fr", maturityLabel({ ...decision, state, asOfYear }))).toBe(expected)
  })

  it("distinguishes a one-year optimum from a missing response", () => {
    expect(translate("fr", maturityLabel({ ...decision, firstTrialYear: 2030, bestStartYear: 2030, bestEndYear: 2030 })))
      .toBe("À point cette année")
    expect(translate("fr", maturityLabel(undefined))).toBe("En attente")
  })

  it("retains a dated result offline in this account and household only", async () => {
    load.mockResolvedValue([decision])
    await render(true)
    const badge = container.querySelector(".maturity-dot")
    expect(badge?.textContent).toBe("At its best")
    expect(badge?.getAttribute("title")).toContain("Reviewed reference · 2027 · 2029–2033")
    expect(badge?.textContent).not.toContain("2039")
    await render(false)
    expect(container.querySelector("time")?.dateTime).toBe(decision.asOfDate)
    await render(false, "visitor")
    expect(container.querySelector(".maturity-dot")?.textContent).toBe("Guidance pending")
    await render(false, "orca", "elsewhere")
    expect(container.querySelector(".maturity-dot")?.textContent).toBe("Guidance pending")
    expect(load).toHaveBeenCalledTimes(1)
  })

  it("withholds a dated result offline when the source has no offline permission", async () => {
    load.mockResolvedValue([{ ...decision, offlineAllowed: false }])
    await render(true)
    expect(container.textContent).toContain("At its best")
    await render(false)
    expect(container.textContent).toContain("Guidance pending")
    expect(container.querySelector("time")).toBeNull()
  })

  it("ignores an older response after a household switch and forgets failures on revoked access", async () => {
    let finish!: (value: MaturityOverviewItem[]) => void
    load.mockReturnValueOnce(new Promise((resolve) => { finish = resolve }))
      .mockResolvedValueOnce([{ ...decision, state: "hold" }])
      .mockRejectedValueOnce(new Error("Access denied"))
    await render(true)
    await render(true, "orca", "other")
    await act(async () => finish([decision]))
    expect(container.textContent).toContain("Wait to open")
    await render(false, "orca", "other")
    expect(container.textContent).toContain("Wait to open")
    await render(true, "orca", "other")
    await render(false, "orca", "other")
    expect(container.textContent).toContain("Guidance pending")
    expect(container.querySelector("time")).toBeNull()
  })

  it("withdraws the previous decision at a UTC date change while the new read is pending", async () => {
    vi.useFakeTimers()
    vi.setSystemTime(new Date("2030-01-03T23:59:00Z"))
    let next!: (value: MaturityOverviewItem[]) => void
    load.mockResolvedValueOnce([decision]).mockReturnValue(new Promise((resolve) => { next = resolve }))
    try {
      await render(true)
      expect(container.textContent).toContain("At its best")
      vi.setSystemTime(new Date("2030-01-04T00:01:00Z"))
      await act(async () => window.dispatchEvent(new Event("focus")))
      expect(container.textContent).not.toContain("At its best")
      await act(async () => next([{ ...decision, asOfDate: "2030-01-04", state: "assess-now" }]))
      expect(container.textContent).toContain("Past estimated optimum")
    } finally { vi.useRealTimers() }
  })

  it("refreshes for personal or household changes without recursively refreshing on reads", async () => {
    load.mockResolvedValueOnce([decision]).mockResolvedValueOnce([{ ...decision, state: "assess" }])
    await render(true)
    await act(async () => container.querySelector("button")!.click())
    expect(container.textContent).toContain("Worth trying")
    expect(container.querySelector("button")?.textContent).toBe("1")
    expect(load).toHaveBeenCalledTimes(2)
  })
})

it("withholds source-dependent maturity during an authorization outage and dates allowed offline advice", async () => {
  const library = { ...emptyLibrary, authorizationCurrent: false, limited: true, receipts: [], pending: 0,
    retrying: true, failed: false, deposit: async () => {}, refresh: () => {} }
  await act(async () => root.render(<LibraryContext.Provider value={library}>
    <MaturityBadge item={{ ...decision, offlineAllowed: false }} isOnline />
  </LibraryContext.Provider>))
  expect(container.textContent).toContain("Guidance unavailable")
  await act(async () => root.render(<LibraryContext.Provider value={library}>
    <MaturityBadge item={decision} isOnline />
  </LibraryContext.Provider>))
  expect(container.querySelector("time")?.dateTime).toBe(decision.asOfDate)
})
