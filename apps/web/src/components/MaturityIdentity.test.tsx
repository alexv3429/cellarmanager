// @vitest-environment jsdom
import { act } from "react"
import { createRoot, type Root } from "react-dom/client"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { getHouseholdMaturityOverview, getWineMaturity, setWineMaturityOverride, type MaturityOverviewItem, type WineMaturity } from "../data/wineMaturity"
import { MaturityScope } from "./MaturityBadge"
import { WineDetailView } from "./WineDetailView"
import { MemberCellarView } from "./MemberCellarView"
import { LibraryContext, emptyLibrary } from "./useLibrary"

const env = vi.hoisted(() => ({
  wine: {
    id: "w1", household_id: "h", producer: "Domaine fictif", cuvee: "Estuaire",
    vintage: 2020, color: "white", format_ml: 750, appellation: null, area: null,
    sweetness_category: null, merged_into_wine_id: null,
  },
  rpc: vi.fn(),
}))

vi.mock("../data/supabase", () => ({ supabase: { rpc: env.rpc } }))
vi.mock("@powersync/react", () => ({
  useQuery(sql: string) {
    const place = { id: "casier", household_id: "h", cellar_id: "c", code: "B3", cellar_name: "Maison" }
    const balance = { ...env.wine, id: "stock", wine_id: "w1", location_id: "casier",
      location_code: "B3", quantity: 1, revision: 3, operation: null }
    const data = sql.includes("with holdings_by_origin") ? [{ ...balance, id: "w1", cellar_id: "c", cellar_name: "Maison" }] :
      sql.includes("from holdings h") ? [{ ...balance, kind: "holding", value: JSON.stringify(balance) }] : sql.includes("from locations l") ?
      [place] : sql.includes("from wines") ? [env.wine] : []
    return { data, isLoading: false, error: null }
  },
}))
vi.mock("../data/wineMaturity", async (original) => ({
  ...await original<typeof import("../data/wineMaturity")>(),
  getHouseholdMaturityOverview: vi.fn(), setWineMaturityOverride: vi.fn(), getWineMaturity: vi.fn(),
  supportsThreeMilestoneManualOverrides: async () => true,
}))
vi.mock("../data/profileReviews", () => ({
  getProfileReviewInbox: async () => ({ items: [] }), getWineProfileReviewTargets: async () => [],
}))
vi.mock("../data/powersync/inventoryOperations", () => ({ queueAdd: vi.fn(), queueMove: vi.fn(), queueRemove: vi.fn() }))

vi.mock("./WinePersonalGuidancePanel", () => ({ WinePersonalGuidancePanel: () => null }))
vi.mock("./WineAcquisitionsPanel", () => ({ WineAcquisitionsPanel: () => null }))
vi.mock("./WineReferenceMatchReview", () => ({ WineReferenceMatchReview: () => null }))
vi.mock("./WineIdentityReviewPanel", () => ({ WineIdentityReviewPanel: () => null }))
vi.mock("./WineAgeingGroupReviewPanel", () => ({ WineAgeingGroupReviewPanel: () => null }))
vi.mock("./SharedWindowCandidatePanel", () => ({ SharedWindowCandidatePanel: () => null }))

const asOfDate = new Date().toISOString().slice(0, 10)
const year = Number(asOfDate.slice(0, 4))
const oldWindow = (year - 1) + "–" + (year + 2)
const newWindow = (year + 3) + "–" + (year + 7)
function advice(changed: boolean): WineMaturity {
  const row = {
    wineIdentity: [env.wine.producer, env.wine.cuvee, env.wine.vintage, env.wine.format_ml, env.wine.color, env.wine.sweetness_category, env.wine.appellation, env.wine.area, null, null, null, null, null, null, null, null], wineEditToken: "session",
    offlineAllowed: true, wineId: "w1", asOfDate, asOfYear: year, effectiveSource: "model_estimate", state: changed ? "hold" : "ready",
    firstTrialYear: changed ? year + 2 : year - 2, bestStartYear: changed ? year + 3 : year - 1,
    bestEndYear: changed ? year + 7 : year + 2,
  } as MaturityOverviewItem
  return { wineIdentityToken: "override", wineEditToken: "session", wineIdentity: [env.wine.producer, env.wine.cuvee, env.wine.vintage, env.wine.format_ml, env.wine.color, env.wine.sweetness_category, env.wine.appellation, env.wine.area, null, null, null, null, null, null, null, null],
    wineId: "w1", effectiveSource: row.effectiveSource, effectiveMaturity: row,
    assessmentReason: null, calibration: null, demandStatus: null, feedback: null, override: null, projection: null }
}

let root: Root
let target: HTMLElement
beforeEach(() => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  target = document.createElement("div")
  document.body.append(target)
  root = createRoot(target)
  env.wine = { ...env.wine, vintage: 2020, format_ml: 750 }
  env.rpc.mockImplementation(async (name: string) => ({ data: name === "update_wine_catalog" ? "w1" : null, error: null }))
  vi.mocked(getWineMaturity).mockImplementation(async () => advice(env.wine.vintage === 2024 || env.wine.format_ml === 1500))
})
afterEach(async () => {
  await act(async () => root.unmount())
  target.remove()
  vi.resetAllMocks()
  vi.unstubAllGlobals()
})

async function show(online: boolean, route = "detail") {
  await act(async () => root.render(<LibraryContext.Provider value={{ ...emptyLibrary, identity_tokens: { w1: "session" }, receipts: [], pending: 0, limited: false, retrying: false, failed: false, deposit: async () => {}, refresh: () => {} }}><MaturityScope>
    {route === "cellar" && <MemberCellarView householdId="h" userId="u" isOnline={online} onOpenWine={vi.fn()} />}
    {route === "detail" && <WineDetailView key="h:owner:w1" householdId="h" wineId="w1" userId="u"
      isOnline={online} canManageCellar deviceRegistration={{ deviceIdByHousehold: { h: "d" } } as never}
      onBack={() => undefined} onOpenMergedWine={() => undefined} returnView="inventory" />}
  </MaturityScope></LibraryContext.Provider>))
}

function read() {
  const hero = target.querySelector(".wine-detail-hero")!
  return {
    title: hero.querySelector("h1")!.textContent,
    meta: hero.querySelector(".wine-meta")!.textContent,
    state: hero.querySelector(".wine-maturity-summary .maturity-dot")?.className,
    summary: hero.querySelector(".wine-maturity-summary")!.textContent,
  }
}

async function start() {
  await show(true)
  expect(read().summary).toContain(oldWindow)
  expect(read().state).toContain("maturity-dot--ready")
  expect(target.querySelector(".wine-detail-stock")?.textContent).toContain("B3")
}

async function saveNewVintage() {
  const advanced = target.querySelector<HTMLDetailsElement>(".wine-detail-advanced")!
  advanced.open = true
  await act(async () => advanced.querySelector<HTMLButtonElement>(".wine-detail-reference button")!.click())
  const form = advanced.querySelector<HTMLFormElement>("form.wine-detail-edit-form")!
  const vintage = form.querySelector<HTMLInputElement>('input[inputmode="numeric"]:not([type="number"])')!
  await act(async () => {
    Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")!.set!.call(vintage, "2024")
    vintage.dispatchEvent(new Event("input", { bubbles: true }))
  })
  await act(async () => { form.dispatchEvent(new Event("submit", { bubbles: true, cancelable: true })) })
  expect(env.rpc).toHaveBeenCalledWith("update_wine_catalog", expect.objectContaining({
    p_wine_id: "w1", p_vintage: 2024, p_format_ml: 750,
  }))
  // The new local row arrives from sync after the edit, without a stock move.
  env.wine = { ...env.wine, vintage: 2024 }
  await show(true)
  expect(read().title).toContain("2024")
  expect(read().meta).toContain("75 cl")
}

function expectCurrent() {
  expect(read().summary).toContain(newWindow)
  expect(read().state).toContain("maturity-dot--hold")
  expect(target.querySelector(".wine-maturity .maturity-dot--hold")).toBeTruthy()
  expect(target.querySelector(".wine-maturity .maturity-dot--ready")).toBeNull()
  expect(read().summary).not.toContain(oldWindow)
}

function expectPending() {
  expect(read().state).toContain("maturity-dot--pending")
  expect(read().summary).not.toContain(oldWindow)
  expect(target.querySelector(".wine-maturity-summary time, .wine-maturity .maturity-dot")).toBeNull()
  expect(target.querySelector(".wine-maturity")?.textContent).not.toContain(oldWindow)
}

describe("Maturity after an edit with the same wine ID and stock revision", () => {
  it("keeps an unchanged bottle's dated decision offline", async () => {
    await start()
    env.wine = { ...env.wine }
    await show(false)
    expect(read().summary).toContain(oldWindow)
    expect(target.querySelector("time")?.dateTime).toBe(asOfDate)
  })

  it("refreshes the open sheet after the owner edits only the vintage", async () => {
    await start()
    await saveNewVintage()
    expectCurrent()
    await show(false)
    expectCurrent()
    await show(true, "away")
    await show(true)
    expectCurrent()
  })

  it("refreshes both panels after a synchronized volume change", async () => {
    await start()
    env.wine = { ...env.wine, format_ml: 1500 }
    await show(true)
    expect(read().meta).toContain("150 cl")
    expectCurrent()
    await show(false)
    expectCurrent()
  })

  it("rejects a late answer for the original vintage", async () => {
    const delayed = Promise.withResolvers<WineMaturity>()
    vi.mocked(getWineMaturity).mockImplementation(() =>
      env.wine.vintage === 2020 ? delayed.promise : Promise.resolve(advice(true)))
    await show(true)
    expect(getWineMaturity).toHaveBeenCalled()
    env.wine = { ...env.wine, vintage: 2024 }
    await show(true)
    await act(async () => delayed.resolve(advice(false)))
    expect(read().title).toContain("2024")
    expectCurrent()
  })

  it("keeps a neutral sheet offline and while waiting on reconnect, including after a failed read", async () => {
    await start()
    env.wine = { ...env.wine, vintage: 2024 }
    await show(false)
    expectPending()
    const delayed = Promise.withResolvers<WineMaturity>()
    vi.mocked(getWineMaturity).mockReturnValue(delayed.promise)
    await show(true)
    expectPending()
    await act(async () => delayed.reject(new TypeError("Disconnected")))
    await show(false)
    expectPending()
    vi.mocked(getWineMaturity).mockResolvedValue(advice(true))
    await show(true)
    expectCurrent()
  })

  it("does not retag an override response after the panel changes identity", async () => {
    const delayed = Promise.withResolvers<WineMaturity>()
    vi.mocked(setWineMaturityOverride).mockReturnValueOnce(delayed.promise)
    await start()
    const form = target.querySelector<HTMLInputElement>('input[name="firstTrialYear"]')!.form!
    await act(async () => { form.dispatchEvent(new Event("submit", { bubbles: true, cancelable: true })) })
    expect(setWineMaturityOverride).toHaveBeenCalledOnce()
    env.wine = { ...env.wine, vintage: 2024 }
    await show(true)
    await act(async () => delayed.resolve(advice(false)))
    expectCurrent()
  })

  it("invalidates from the cellar, then shares the refreshed decision with the sheet offline", async () => {
    const overview = vi.mocked(getHouseholdMaturityOverview)
    overview.mockResolvedValueOnce([advice(false).effectiveMaturity!])
    await show(true, "cellar")
    expect(target.querySelector(".member-cellar .maturity-dot--ready")).toBeTruthy()
    env.wine = { ...env.wine, format_ml: 1500 }
    await show(false, "cellar")
    expect(target.querySelector(".member-cellar .maturity-dot--pending")).toBeTruthy()
    await show(false)
    expectPending()
    overview.mockResolvedValueOnce([advice(true).effectiveMaturity!])
    await show(true, "cellar")
    expect(target.querySelector(".member-cellar .maturity-dot--hold")).toBeTruthy()
    await show(false)
    expectCurrent()
  })
})
