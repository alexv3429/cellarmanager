// @vitest-environment jsdom
import { act, useEffect } from "react"
import { createRoot, type Root } from "react-dom/client"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import {
  getHouseholdMaturityOverview, getWineMaturity, setWineMaturityOverride, type MaturityOverviewItem, type WineMaturity,
} from "../data/wineMaturity"
import { getDinnerPairings, getDishReferences, getPairingDishProfiles } from "../data/winePairing"
import { LibraryProvider } from "./LibraryProvider"
import { LibraryContext, emptyLibrary } from "./useLibrary"
import { MaturityBadge, MaturityScope, WineMaturitySummary } from "./MaturityBadge"
import { PairingView } from "./PairingView"
import { WineMaturityPanel } from "./WineMaturityPanel"
import { useCellarStock } from "./useCellarStock"
import { maturityLabel, useMaturityOverview, useMaturitySnapshot } from "./useMaturity"

const rpc = vi.hoisted(() => vi.fn())
vi.mock("../data/supabase", () => ({ supabase: { rpc } }))
vi.mock("./useCellarStock", () => ({ useCellarStock: vi.fn() }))
vi.mock("../data/powersync/inventoryOperations", () => ({ queueRemove: vi.fn() }))
vi.mock("../data/winePairing", async (original) => ({
  ...await original<typeof import("../data/winePairing")>(),
  getPairingDishProfiles: vi.fn(), getDinnerPairings: vi.fn(), getDishReferences: vi.fn(),
}))
vi.mock("../data/wineMaturity", async (original) => ({
  ...await original<typeof import("../data/wineMaturity")>(),
  getHouseholdMaturityOverview: vi.fn(), getWineMaturity: vi.fn(), setWineMaturityOverride: vi.fn(),
  supportsThreeMilestoneManualOverrides: async () => true,
}))
vi.mock("../data/profileReviews", () => ({
  getProfileReviewInbox: async () => ({ items: [] }),
  getWineProfileReviewTargets: async () => [],
}))

const date = new Date().toISOString().slice(0, 10)
const year = Number(date.slice(0, 4))
const identity = { householdId: "lagoon", userId: "iris" }
const wineId = "pebble"
const ready = {
  offlineAllowed: true, wineId, state: "ready", asOfDate: date, asOfYear: year, effectiveSource: "model_estimate",
  firstTrialYear: year - 2, bestStartYear: year - 1, bestEndYear: year + 3,
} as MaturityOverviewItem
const young: MaturityOverviewItem = {
  ...ready, state: "hold", firstTrialYear: year + 1, bestStartYear: year + 2,
}
const dish = {
  offlineAllowed: true, key: "salmon-lemon", name: "Salmon with lemon", description: "Grilled", confidence: 0.9, preference: null,
  attributes: { fat: 2, fish: 4, acidity: 4, intensity: 3, salt: 3, protein: 1, sweetness: 0, spice: 0, umami: 2 },
}
const place = { id: "n2", cellar_name: "North", cellar_id: "north", code: "N2", household_id: identity.householdId }
const wine = { producer: "Harbour", cuvee: "Pebble", vintage: year - 5, color: "white" }
type Result = Awaited<ReturnType<typeof getDinnerPairings>>
const pairing = {
  dish, status: "suggestions", totalCount: 1, unavailableProfiles: 0,
  suggestions: [{
    ...wine, offlineAllowed: true, wineId, maturity: ready, maturityState: ready.state, projectionId: "pairing",
    formatMl: 750, quantity: 1, reasons: ["The bottle is inside its likely drinking period.", "Freshness"], cautions: [], scoreLabel: "Strong match",
    locations: [{ cellarId: place.cellar_id, locationId: place.id, quantity: 1, revision: 1 }],
  }],
} as Result
const detail = (row: MaturityOverviewItem): WineMaturity => ({
  wineIdentityToken: "override", wineEditToken: "session", wineIdentity: [wine.producer, wine.cuvee, wine.vintage, 750, wine.color, null, null, null, null, null, null, null, null, null, null, null],
  wineId: row.wineId, effectiveMaturity: row, effectiveSource: row.effectiveSource,
  assessmentReason: null, calibration: null, demandStatus: null, feedback: null, override: null, projection: null,
})

let target: HTMLElement
let root: Root
beforeEach(() => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  target = document.createElement("div")
  document.body.append(target)
  root = createRoot(target)
  vi.mocked(useCellarStock).mockReturnValue({
    holdings: [{ ...wine, wine_id: wineId, format_ml: 750, id: "balance", location_id: place.id,
      revision: 1, quantity: 1, authoritative_quantity: 1 }],
    locations: [place], locationsById: new Map([[place.id, place]]),
  } as ReturnType<typeof useCellarStock>)
  vi.mocked(getDishReferences).mockResolvedValue([])
  vi.mocked(getPairingDishProfiles).mockResolvedValue([dish])
  vi.mocked(getDinnerPairings).mockResolvedValue(pairing)
  vi.mocked(getHouseholdMaturityOverview).mockResolvedValue([young])
  vi.mocked(getWineMaturity).mockResolvedValue(detail(young))
})
afterEach(async () => {
  await act(async () => root.unmount())
  target.remove()
  vi.resetAllMocks()
  vi.unstubAllGlobals()
})

function Overview({ online }: { online: boolean }) {
  const { maturityByWineId } = useMaturityOverview(identity.householdId, online, identity.userId)
  return <aside>{[...maturityByWineId].map(([id, item]) =>
    <div key={id} data-wine={id}><MaturityBadge item={item} isOnline={online} /></div>)}</aside>
}

function render(online: boolean, view: "menu" | "detail", overview = false) {
  return act(async () => root.render(<MaturityScope>
    {overview && <Overview online={online} />}
    <PairingView {...identity} active={view === "menu"} isOnline={online}
      canManageInventory={false} onOpenWine={vi.fn()} />
    {view === "detail" && <>
      <WineMaturitySummary {...identity} wineId={wineId} isOnline={online} />
      <details><summary>More</summary>
        <WineMaturityPanel {...identity} wineId={wineId} isOnline={online} />
      </details>
    </>}
  </MaturityScope>))
}

async function choose() {
  await act(async () => target.querySelector<HTMLInputElement>('[role="combobox"]')!.focus())
  await act(async () => target.querySelector<HTMLButtonElement>('[role="option"]')!.click())
}

describe("one session decision across dinner, detail and inventory", () => {
  it.each(["link", "advice"])("refreshes both live views after a %s change, withdrawal and slow reconnect", async (source) => {
    let active = ready
    rpc.mockImplementation(async (name: string) => ({
      data: name === "library_session" ? {
        version: active.state,
        server_time: "2031-02-01T10:00:00Z", source_deadline: "2031-02-02T00:00:00Z",
        wines: { [wineId]: { version: source === "link" ? active.state : "unchanged", product_id: "foam", traits: { color: wine.color } } },
        maturity_versions: { [wineId]: source === "advice" ? active.state : "unchanged" },
      } : [],
      error: null,
    }))
    let pause: Promise<void> | undefined
    vi.mocked(getHouseholdMaturityOverview).mockImplementation(async () => {
      const row = active
      await pause
      return [row]
    })
    vi.mocked(getDinnerPairings).mockImplementation(async () => {
      const row = active
      await pause
      return { ...pairing, suggestions: pairing.suggestions.map(s => ({ ...s, maturity: row, maturityState: row.state })) }
    })
    function List({ online }: { online: boolean }) {
      const stock = useCellarStock(identity.householdId, false)
      const { maturityByWineId } = useMaturityOverview(identity.householdId, online, identity.userId, stock)
      return <aside><MaturityBadge item={maturityByWineId.get(wineId)} isOnline={online} /></aside>
    }
    const show = (online: boolean) => act(async () => root.render(<MaturityScope>
      <LibraryProvider {...identity} isOnline={online}>
        <List online={online} />
        <PairingView {...identity} active isOnline={online} canManageInventory={false} onOpenWine={vi.fn()} />
      </LibraryProvider>
    </MaturityScope>))
    const change = (row: MaturityOverviewItem) => act(async () => {
      active = row
      window.dispatchEvent(new Event("focus"))
    })
    function check(state: string) {
      expect(target.querySelector(`aside .maturity-dot--${state}`)).toBeTruthy()
      expect(target.querySelector(`.dinner-match .maturity-dot--${state}`)).toBeTruthy()
    }
    await show(true)
    await choose()
    check("ready")
    await change(young)
    check("hold")
    await change(ready)
    check("ready")
    const late = Promise.withResolvers<void>()
    pause = late.promise
    await change(young)
    expect(target.querySelector("aside .maturity-dot--pending")).toBeTruthy()
    expect(target.querySelector(".dinner-match .maturity-dot--ready")).toBeNull()
    pause = undefined
    await change(ready)
    await act(async () => late.resolve())
    check("ready")
    await show(false)
    expect(target.querySelector("aside .maturity-dot time")?.getAttribute("datetime")).toBe(date)
    const reconnect = Promise.withResolvers<void>()
    pause = reconnect.promise
    await show(true)
    expect(target.querySelector("aside .maturity-dot--pending")).toBeTruthy()
    expect(target.querySelector(".dinner-match .maturity-dot--ready")).toBeNull()
    await act(async () => reconnect.resolve())
    check("ready")
  })

  it.each([false, true])("opens a pairing offline, including over an older decision (prior overview: %s)", async (prior) => {
    await render(true, "menu", prior)
    await choose()
    expect(target.querySelector(".dinner-match .maturity-dot--ready")).toBeTruthy()
    await render(false, "detail", prior)
    expect(target.querySelector(".wine-maturity-summary .maturity-dot--ready time")?.getAttribute("datetime")).toBe(date)
    expect(target.querySelector(".wine-maturity-summary")?.textContent)
      .toContain(`Estimated optimum ${year - 1}–${year + 3}`)
    expect(target.querySelector(".wine-maturity .maturity-dot--ready")).toBeTruthy()
    if (prior) expect(target.querySelector("aside .maturity-dot--ready")).toBeTruthy()
    expect(getWineMaturity).not.toHaveBeenCalled()
  })

  it("uses the newer detail on returning to a saved pairing offline without reranking or fetching twice", async () => {
    await render(true, "menu")
    await choose()
    await render(true, "detail")
    expect(target.querySelector(".wine-maturity-summary .maturity-dot--hold")).toBeTruthy()
    expect(target.querySelector(".wine-maturity .maturity-dot--hold")).toBeTruthy()
    await render(false, "menu")
    expect(target.querySelector(".dinner-match .maturity-dot--hold time")?.getAttribute("datetime")).toBe(date)
    expect(target.querySelector(".dinner-match .maturity-dot--ready")).toBeNull()
    expect(target.querySelector(".dinner-explanation")?.textContent).not.toContain("inside its likely drinking period")
    expect(target.querySelector(".dinner-explanation")?.textContent).toContain("Freshness")
    expect(getWineMaturity).toHaveBeenCalledOnce()
    expect(getDinnerPairings).toHaveBeenCalledOnce()
  })

  it("merges a delayed overview by wine without undoing a later dinner read on the same day", async () => {
    const later = Promise.withResolvers<MaturityOverviewItem[]>()
    vi.mocked(getHouseholdMaturityOverview).mockReturnValueOnce(later.promise)
    await render(true, "menu", true)
    await choose()
    await act(async () => later.resolve([young, { ...young, wineId: "sand" }]))
    expect(target.querySelector('[data-wine="pebble"] .maturity-dot--ready')).toBeTruthy()
    expect(target.querySelector('[data-wine="sand"] .maturity-dot--hold')).toBeTruthy()
    await render(false, "detail", true)
    expect(target.querySelector(".wine-maturity .maturity-dot--ready")).toBeTruthy()
  })

  it("discards conflicting details if a newer request for that wine finished first", async () => {
    const later = Promise.withResolvers<WineMaturity>()
    vi.mocked(getWineMaturity).mockReturnValueOnce(later.promise)
    vi.mocked(getHouseholdMaturityOverview).mockResolvedValueOnce([ready])
    await act(async () => root.render(<MaturityScope>
      <WineMaturityPanel {...identity} wineId={wineId} isOnline />
      <Overview online />
    </MaturityScope>))
    await act(async () => later.resolve(detail(young)))
    expect(target.querySelector(".wine-maturity .maturity-dot--ready")).toBeTruthy()
    expect(target.querySelector(".maturity-dot--hold")).toBeNull()
    expect(target.querySelector(".wine-maturity__window")).toBeNull()
  })

  it("shares the replacement decision after an owner edit with no second detail read", async () => {
    const next = { ...ready, effectiveSource: "manual" as const }
    vi.mocked(setWineMaturityOverride).mockResolvedValueOnce(detail(next))
    const shownWine = { ...wine, id: wineId, household_id: identity.householdId, format_ml: 750, appellation: null, area: null }
    const testLibrary = { ...emptyLibrary, identity_tokens: { [wineId]: "session" }, receipts: [], pending: 0, limited: false, retrying: false, failed: false, deposit: async () => {}, refresh: () => {} }
    const show = (online: boolean) => act(async () => root.render(<LibraryContext.Provider value={testLibrary}><MaturityScope>
      <WineMaturitySummary {...identity} wineId={wineId} isOnline={online} />
      <WineMaturityPanel {...identity} displayedWine={shownWine} wineId={wineId} isOnline={online} canManageCellar />
    </MaturityScope></LibraryContext.Provider>))
    await show(true)
    const input = target.querySelector<HTMLInputElement>('input[name="firstTrialYear"]')!
    input.value = String(ready.firstTrialYear)
    input.form!.querySelector<HTMLInputElement>('input[name="bestStartYear"]')!.value = String(ready.bestStartYear)
    await act(async () => { input.form!.dispatchEvent(new Event("submit", { bubbles: true, cancelable: true })) })
    expect(setWineMaturityOverride).toHaveBeenCalledOnce()
    expect(target.querySelector(".wine-maturity-summary .maturity-dot--ready")).toBeTruthy()
    await show(false)
    expect(target.querySelector(".wine-maturity .maturity-dot--ready")?.getAttribute("data-source")).toBe("manual")
    expect(getWineMaturity).toHaveBeenCalledOnce()
  })

  it("keeps an authorized decision after a failed network read but clears one after a denied read", async () => {
    vi.mocked(getWineMaturity).mockRejectedValueOnce(new TypeError("Failed to fetch"))
      .mockRejectedValueOnce(new Error("Unavailable", { cause: { code: "42501" } }))
    await render(true, "menu")
    await choose()
    await render(true, "detail")
    await render(false, "detail")
    expect(target.querySelector(".wine-maturity .maturity-dot--ready")).toBeTruthy()
    await render(true, "detail")
    await render(false, "detail")
    expect(target.querySelector(".wine-maturity-summary .maturity-dot--pending")).toBeTruthy()
    expect(target.querySelector(".wine-maturity time")).toBeNull()
    await render(false, "menu")
    expect(target.querySelector(".dinner-match .maturity-dot--ready")).toBeNull()
  })
})

describe("maturity session boundaries", () => {
  let session: ReturnType<typeof useMaturitySnapshot>
  function Probe() {
    const current = useMaturitySnapshot(identity.householdId, identity.userId)
    useEffect(() => { session = current }, [current])
    return <WineMaturitySummary {...identity} wineId={wineId} isOnline={false} />
  }
  const mount = (key = "owner") => act(async () => root.render(<MaturityScope key={key}><Probe /></MaturityScope>))

  const bottle = { ...wine, id: wineId, format_ml: 750, appellation: null, area: null }
  const other = { ...bottle, id: "sand", cuvee: "Sand" }
  function List({ entry, online, balance }: {
    entry: typeof bottle; online: boolean; balance?: typeof bottle
  }) {
    const { maturityByWineId } = useMaturityOverview(identity.householdId, online, identity.userId, {
      wines: [entry, other],
      holdings: balance && [{ ...balance, wine_id: wineId, authoritative_quantity: 1 }] as never,
    })
    return <aside>{[wineId, other.id].map((id) =>
      <div key={id} data-wine={id}><MaturityBadge item={maturityByWineId.get(id)} isOnline={online} /></div>)}</aside>
  }
  const tokens = { ...emptyLibrary, identity_tokens: { [wineId]: "session", [other.id]: "session" }, receipts: [], pending: 0, limited: false, retrying: false, failed: false, deposit: async () => {}, refresh: () => {} }
  const withIdentity = (row: MaturityOverviewItem, w: typeof bottle) => ({ ...row, wineIdentity: [w.producer, w.cuvee, w.vintage, w.format_ml, w.color, null, w.appellation, w.area, null, null, null, null, null, null, null, null], wineEditToken: "session" })
  const list = (entry: typeof bottle, online: boolean, balance?: typeof bottle) => act(async () =>
    root.render(<LibraryContext.Provider value={tokens}><MaturityScope><List entry={entry} online={online} balance={balance} /><Probe /></MaturityScope></LibraryContext.Provider>))

  it.each([
    { producer: "Harbour North" }, { cuvee: "Pebbles" }, { color: "red" }, { vintage: null },
    { format_ml: 375 }, { appellation: "South" }, { area: "Coast" }, { sweetness_category: "off-dry" },
    { classification: "Premier cru" }, { wine_reference_id: "new" }, { wine_reference_type: "product" },
  ])("blocks a pre-edit ticket only for the changed wine %j", async (change) => {
    await list(bottle, false)
    await act(async () => session.remember([ready, { ...ready, wineId: other.id }], session.beginRead()))
    const ticket = session.beginRead()
    await list({ ...bottle, ...change }, false)
    expect(target.querySelector('[data-wine="sand"] .maturity-dot--ready time')).toBeTruthy()
    await act(async () => session.remember([young, { ...young, wineId: other.id }], ticket))
    expect(target.querySelector('[data-wine="pebble"] .maturity-dot--pending')).toBeTruthy()
    expect(target.querySelector(".wine-maturity-summary time")).toBeNull()
    expect(target.querySelector('[data-wine="sand"] .maturity-dot--hold time')).toBeTruthy()
    expect(getHouseholdMaturityOverview).not.toHaveBeenCalled()
  })

  it.each([true, false])("refreshes once the two local reads agree (catalogue first: %s)", async (catalogFirst) => {
    const changed = { ...bottle, format_ml: 1500 }
    const delayed = Promise.withResolvers<MaturityOverviewItem[]>()
    const load = vi.mocked(getHouseholdMaturityOverview)
    load.mockResolvedValueOnce([withIdentity(ready, bottle), withIdentity({ ...ready, wineId: other.id }, other)]).mockReturnValueOnce(delayed.promise)
    await list(bottle, true, bottle)
    await list(catalogFirst ? changed : bottle, true, catalogFirst ? bottle : changed)
    expect(load).toHaveBeenCalledOnce()
    expect(target.querySelector('[data-wine="pebble"] .maturity-dot--pending')).toBeTruthy()
    await list(changed, true, changed)
    expect(target.querySelector('[data-wine="sand"] .maturity-dot--ready')).toBeTruthy()
    expect(target.querySelector(".wine-maturity-summary .maturity-dot--pending")).toBeTruthy()
    await act(async () => delayed.resolve([withIdentity(young, changed)]))
    expect(load).toHaveBeenCalledTimes(2)
    expect(target.querySelector('[data-wine="pebble"] .maturity-dot--hold')).toBeTruthy()
    expect(target.querySelector(".wine-maturity-summary .maturity-dot--hold")).toBeTruthy()
  })

  it("evicts a mismatched decision on the first page, even if a later page fails", async () => {
    vi.useFakeTimers()
    try {
      await list(bottle, false)
      await act(async () => session.remember([ready, { ...ready, wineId: other.id }], session.beginRead()))
      const olderRead = session.beginRead()
      const remaining = Promise.withResolvers<MaturityOverviewItem[]>()
      const retry = Promise.withResolvers<MaturityOverviewItem[]>()
      const load = vi.mocked(getHouseholdMaturityOverview)
      load.mockImplementationOnce((_household, _client, progress) => {
        progress!.show([{ ...withIdentity(young, bottle), wineEditToken: "changed" }])
        return remaining.promise
      }).mockReturnValueOnce(retry.promise)
      const expectInvalidated = () => {
        expect(target.querySelector('[data-wine="pebble"] .maturity-dot--pending')).toBeTruthy()
        expect(target.querySelector(".wine-maturity-summary time")).toBeNull()
        expect(session.cached.get(other.id)).toMatchObject({ state: "ready" })
      }

      await list(bottle, true)
      expectInvalidated()
      expect(target.querySelector('[data-wine="sand"] .maturity-dot--ready')).toBeTruthy()
      await act(async () => remaining.reject(new TypeError("Connection lost")))
      await act(async () => session.rememberWine(ready, olderRead))
      expectInvalidated()
      await act(async () => vi.advanceTimersByTimeAsync(10_000))
      expect(load).toHaveBeenCalledTimes(2)
      expectInvalidated()
      await list(bottle, false)
      await act(async () => retry.resolve([withIdentity(ready, bottle)]))
      expectInvalidated()
      expect(target.querySelector('[data-wine="sand"] .maturity-dot--ready')).toBeTruthy()
    } finally {
      vi.useRealTimers()
    }
  })

  it("keeps a newer decision when an old overview reports a mismatched identity", async () => {
    const remaining = Promise.withResolvers<MaturityOverviewItem[]>()
    vi.mocked(getHouseholdMaturityOverview).mockReturnValueOnce(remaining.promise)
    await list(bottle, true)
    await act(async () => session.rememberWine(withIdentity(ready, bottle)))
    const mismatch = withIdentity(young, { ...bottle, vintage: bottle.vintage + 1 })
    const progress = vi.mocked(getHouseholdMaturityOverview).mock.calls[0][2]!
    await act(async () => progress.show([mismatch]))
    expect(target.querySelector('[data-wine="pebble"] .maturity-dot--ready')).toBeTruthy()
    await act(async () => remaining.resolve([mismatch]))
    await list(bottle, false)
    expect(target.querySelector('[data-wine="pebble"] .maturity-dot--ready')).toBeTruthy()
  })

  it("withholds a server edition that arrives before the synchronized local label", async () => {
    await list(bottle, false)
    await act(async () => session.remember([ready, { ...ready, wineId: other.id }], session.beginRead()))
    const newer = { ...bottle, vintage: bottle.vintage + 1 }
    vi.mocked(getHouseholdMaturityOverview).mockResolvedValueOnce([
      withIdentity(young, newer), withIdentity({ ...ready, wineId: other.id }, other),
    ])
    await list(bottle, true)
    expect(target.querySelector('[data-wine="pebble"] .maturity-dot--pending')).toBeTruthy()
    expect(target.querySelector('[data-wine="sand"] .maturity-dot--ready')).toBeTruthy()
    expect(target.querySelector('.wine-maturity-summary time')).toBeNull()
  })

  it("rejects older days, undated values and in-flight reads after a timing change or role switch", async () => {
    await mount()
    await act(async () => session.rememberWine(ready))
    await act(async () => {
      session.rememberWine({ ...young, asOfDate: undefined })
      session.rememberWine({ ...young, asOfDate: `${year - 1}-12-31`, asOfYear: year - 1 })
    })
    expect(target.querySelector(".maturity-dot--ready")).toBeTruthy()
    const pending = session.beginRead()
    await act(async () => { session.invalidate() })
    await act(async () => session.rememberWine(young, pending))
    expect(target.querySelector(".maturity-dot--pending")).toBeTruthy()
    const former = session
    await act(async () => session.rememberWine(ready))
    await mount("member")
    await act(async () => former.rememberWine(young))
    expect(target.querySelector(".maturity-dot--pending")).toBeTruthy()
    expect(target.querySelector("time")).toBeNull()
  })

  it("shows a single manual year and suppresses the period for a newer unknown decision", async () => {
    await mount()
    await act(async () => session.rememberWine({ ...ready, firstTrialYear: year, bestStartYear: year,
      bestEndYear: year, effectiveSource: "manual" }))
    expect(target.textContent).toContain(`Manual optimum ${year}`)
    expect(target.textContent).not.toContain("–")
    await act(async () => session.rememberWine({ ...ready, firstTrialYear: null, bestStartYear: null,
      bestEndYear: null, state: null, effectiveSource: "unavailable" }))
    expect(target.querySelector(".maturity-dot--unknown")).toBeTruthy()
    expect(target.textContent).not.toContain("optimum")
  })

  it("keeps the end-of-window distinction when wording a dinner recommendation", () => {
    expect(maturityLabel(ready, true)).toBe("At its best tonight")
    expect(maturityLabel({ ...ready, state: "assess" }, true)).toBe("Worth trying now")
    expect(maturityLabel({ ...ready, bestEndYear: year }, true)).toBe("End of window")
    expect(maturityLabel({ ...ready, bestEndYear: year, bestStartYear: year, firstTrialYear: year }, true))
      .toBe("At its best this year")
    expect(maturityLabel(young, true)).toBe("Wait to open")
  })
})
