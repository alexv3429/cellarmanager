// @vitest-environment jsdom
import { act } from "react"
import { createRoot, type Root } from "react-dom/client"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"

import { clearWineMaturityOverride, getWineMaturity, setHouseholdProducerWindowRule, setWineMaturityOverride, supportsThreeMilestoneManualOverrides, type WineMaturity } from "../data/wineMaturity"
import { getProfileReviewInbox, getWineProfileReviewTargets } from "../data/profileReviews"
import { LanguageContext } from "../i18n/LanguageContext"
import { translate } from "../i18n/messages"
import { WineMaturityPanel } from "./WineMaturityPanel"
import { LibraryContext, emptyLibrary } from "./useLibrary"

const shownWine = { id: "wine-1", household_id: "household-1", producer: "Synthetic", cuvee: "Cliff", vintage: 2020, color: "white", format_ml: 750, appellation: null, area: null }
const shownIdentity = ["Synthetic", "Cliff", 2020, 750, "white", null, null, null, null, null, null, null, null, null, null, null]
const testLibrary = { ...emptyLibrary, identity_tokens: { "wine-1": "session" }, receipts: [], pending: 0, limited: false, retrying: false, failed: false, deposit: async () => {}, refresh: () => {} }

vi.mock("../data/wineMaturity", async (importOriginal) => ({
  ...await importOriginal<typeof import("../data/wineMaturity")>(),
  getWineMaturity: vi.fn(),
  clearWineMaturityOverride: vi.fn(),
  setWineMaturityOverride: vi.fn(),
  setHouseholdProducerWindowRule: vi.fn(),
  supportsThreeMilestoneManualOverrides: vi.fn(),
}))
vi.mock("../data/profileReviews", async (importOriginal) => ({
  ...await importOriginal<typeof import("../data/profileReviews")>(),
  getProfileReviewInbox: vi.fn(),
  getWineProfileReviewTargets: vi.fn(),
}))

function maturity(drinkByYear: number | null, hasOverride: boolean): WineMaturity {
  return {
    wineIdentityToken: "override", wineEditToken: "session", wineIdentity: shownIdentity,
    assessmentReason: null,
    calibration: null,
    demandStatus: null,
    effectiveSource: hasOverride ? "manual" : "reviewed_reference",
    feedback: null,
    override: hasOverride ? {
      bestEndYear: 2035,
      bestStartYear: 2028,
      drinkByYear,
      firstTrialYear: 2025,
      note: null,
      storagePurpose: null,
      updatedAt: "2026-10-23T10:00:00Z",
    } : null,
    projection: null,
    reference: {
      bestEndYear: 2035,
      bestStartYear: 2028,
      firstTrialYear: 2025,
      matchedScope: "release",
      rationale: "Owner-reviewed estimate",
      referenceRowId: "reference-row",
      versionNumber: 1,
    },
    referenceStatus: null,
    wineId: "wine-1",
  }
}

let root: Root
let container: HTMLDivElement

beforeEach(() => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  vi.mocked(getProfileReviewInbox).mockResolvedValue({ items: [] } as Awaited<ReturnType<typeof getProfileReviewInbox>>)
  vi.mocked(getWineProfileReviewTargets).mockResolvedValue([])
  vi.mocked(setWineMaturityOverride).mockResolvedValue(maturity(null, true))
  vi.mocked(supportsThreeMilestoneManualOverrides).mockResolvedValue(true)
  container = document.createElement("div")
  document.body.append(container)
  root = createRoot(container)
})

afterEach(async () => {
  await act(async () => root.unmount())
  container.remove()
  vi.unstubAllGlobals()
  vi.clearAllMocks()
})

describe("wine maturity manual window", () => {
  it("keeps the selected model authoritative when a curator supplies a different document", async () => {
    const data = { ...maturity(null, false), effectiveSource: "model_estimate", reference: null,
      projection: { specificity: "region", calculatedAt: "2030-12-01", maturity: { firstTrialYear: 2032, bestStartYear: 2035, bestEndYear: 2045,
        state: "hold", stateLabel: "Wait", headline: "Wait", message: "Old model", confidenceLabel: "medium",
        contributions: [], reasons: [], warnings: [], drinkByYear: 2047 }, storage: null } } as unknown as WineMaturity
    vi.mocked(getWineMaturity).mockResolvedValue(data)
    await act(async () => root.render(<WineMaturityPanel householdId="household-1" isOnline wineId="wine-1" referenceKnowledge={[{
      scope: "release", category: "drinking-window-candidate", text: "Documentary estimate", language: "en", published: false, reviewed: false,
      window: { firstTrialYear: 2025, bestStartYear: 2028, bestEndYear: 2040 }, sources: [],
    }]} />))
    expect([...container.querySelectorAll(".wine-maturity__window dd")].map((item) => item.textContent)).toEqual(["2032", "2035", "2045"])
    expect(container.querySelector(".wine-maturity__badge")?.textContent).toBe("Model estimate")
    expect(container.querySelector(".wine-maturity__summary")?.textContent).not.toContain("Documentary estimate")
    expect(container.textContent).toContain("Unapproved documentary drinking estimate")
  })

  it("keeps unavailable guidance unavailable despite a privately shifted documentary candidate", async () => {
    const empty = { ...maturity(null, false), effectiveSource: "unavailable", reference: null,
      calibration: { active: true, maturity: null, updatedAt: "2026-10-29T10:00:00Z", yearShift: 2 } } as WineMaturity
    vi.mocked(getWineMaturity).mockResolvedValue(empty)
    await act(async () => root.render(<WineMaturityPanel householdId="household-1" isOnline wineId="wine-1" referenceKnowledge={[{
      scope: "release", category: "drinking-window-candidate", text: "Documentary estimate", language: "en", published: false, reviewed: false,
      window: { firstTrialYear: 2025, bestStartYear: 2028, bestEndYear: 2040 }, sources: [],
    }]} />))
    expect(container.querySelector(".wine-maturity__window")).toBeNull()
    expect(container.textContent).not.toContain("2042")
    expect(container.textContent).toContain("Unapproved documentary drinking estimate")
  })

  it("preserves both candidate scopes without electing one in React", async () => {
    vi.mocked(getWineMaturity).mockResolvedValue({ ...maturity(null, false), effectiveSource: "unavailable", reference: null })
    const item = { category: "drinking-window-candidate", text: "Estimate", language: "en", published: false, reviewed: false, sources: [] }
    await act(async () => root.render(<WineMaturityPanel householdId="household-1" isOnline wineId="wine-1" referenceKnowledge={[
      { ...item, scope: "region", window: { firstTrialYear: 2024, bestStartYear: 2026, bestEndYear: 2030 } },
      { ...item, scope: "release", window: { firstTrialYear: 2025, bestStartYear: 2028, bestEndYear: 2040 } },
    ]} />))
    expect(container.querySelector(".wine-maturity__window")).toBeNull()
    expect(container.textContent).toContain("2024 / 2026–2030")
    expect(container.textContent).toContain("2025 / 2028–2040")
  })

  it("never derives a placement instruction from a documentary candidate", async () => {
    vi.mocked(getWineMaturity).mockResolvedValue({ ...maturity(null, false), effectiveSource: "unavailable", reference: null })
    const year = new Date().getFullYear()
    await act(async () => root.render(<WineMaturityPanel householdId="household-1" isOnline wineId="wine-1" bottleCount={2} referenceKnowledge={[{
      scope: "appellation", category: "drinking-window-candidate", text: "Estimate", language: "en", published: false, reviewed: false,
      window: { firstTrialYear: year + 1, bestStartYear: year + 2, bestEndYear: year + 5 }, sources: [],
    }]} />))
    expect(container.querySelector(".wine-maturity__storage")).toBeNull()
    expect(container.textContent).toContain("Unapproved documentary drinking estimate")
  })

  it("keeps published dates in force while showing an unapproved documentary alternative", async () => {
    vi.mocked(getWineMaturity).mockResolvedValue(maturity(null, false))
    await act(async () => root.render(<WineMaturityPanel householdId="household-1" isOnline wineId="wine-1" referenceKnowledge={[{
      scope: "release", category: "drinking-window-candidate", text: "Unreviewed source", language: "en", published: false, reviewed: false,
      window: { firstTrialYear: 2026, bestStartYear: 2030, bestEndYear: 2040 }, sources: [],
    }]} />))
    expect([...container.querySelectorAll(".wine-maturity__window dd")].map((item) => item.textContent)).toEqual(["2025", "2028", "2035"])
    expect(container.textContent).toContain("Unapproved documentary drinking estimate")
    expect(container.textContent).toContain("Private and published dates remain unchanged")
  })

  it("shows a repeated placement and move instruction only once", async () => {
    const reviewed = maturity(null, false)
    reviewed.projection = { maturity: null, storage: { purpose: "aging", message: "Move 1 bottle to aging storage.",
      move: { needed: true, possible: true, message: "Move 1 bottle to aging storage." } } } as never
    vi.mocked(getWineMaturity).mockResolvedValue(reviewed)
    await act(async () => root.render(<WineMaturityPanel householdId="household-1" isOnline wineId="wine-1" />))
    expect(container.querySelector(".wine-maturity__storage")?.textContent?.match(/Move 1 bottle to aging storage\./g)).toHaveLength(1)
  })

  it("renders the split service and aging instruction in French", async () => {
    const reviewed = maturity(null, false)
    reviewed.projection = { maturity: null, storage: { purpose: "split-service-and-aging",
      message: "Keep one assessment bottle in service and the remaining bottles in aging storage.",
      move: { needed: false, possible: true, message: "" } } } as never
    vi.mocked(getWineMaturity).mockResolvedValue(reviewed)
    await act(async () => root.render(<LanguageContext.Provider value={{ language: "fr", preference: "fr", setSavedPreference: () => {},
      t: (key, values) => translate("fr", key, values) }}><WineMaturityPanel householdId="household-1" isOnline wineId="wine-1" /></LanguageContext.Provider>))
    expect(container.querySelector(".wine-maturity__storage")?.textContent)
      .toContain("Conservez une bouteille de dégustation en service et les autres en cave de garde.")
  })

  it("shows three required milestones without inventing a fourth date", async () => {
    vi.mocked(getWineMaturity).mockResolvedValue(maturity(null, false))
    await act(async () => root.render(<LibraryContext.Provider value={testLibrary}><WineMaturityPanel displayedWine={shownWine} canManageCellar householdId="household-1" isOnline wineId="wine-1" /></LibraryContext.Provider>))

    const window = container.querySelector(".wine-maturity__window")
    expect(window?.querySelectorAll("dd")).toHaveLength(3)
    expect(window?.textContent).toContain("Start tasting")
    expect(window?.textContent).toContain("Probable optimal period starts")
    expect(window?.textContent).toContain("Probable optimal period ends")
    expect(container.querySelector('input[name="drinkByYear"]')).toBeNull()
  })

  it("keeps the everyday status and source visible while details and adjustment are optional", async () => {
    const reviewed = maturity(null, false)
    const year = new Date().getFullYear()
    reviewed.reference = {
      ...reviewed.reference!, firstTrialYear: year - 2,
      bestStartYear: year - 1, bestEndYear: year + 2,
      rationale: "A longer synthetic explanation of these dates.",
    }
    vi.mocked(getWineMaturity).mockResolvedValue(reviewed)
    await act(async () => root.render(<WineMaturityPanel householdId="household-1" isOnline wineId="wine-1" />))

    expect(container.querySelector('.wine-maturity__summary h3')?.textContent).toBe('At its best')
    expect(container.querySelector('.wine-maturity__badge')?.textContent).toBe('Reviewed reference')
    expect(container.querySelectorAll('.wine-maturity__window dd')).toHaveLength(3)
    const explanation = container.querySelector('details.wine-maturity__explanation') as HTMLDetailsElement
    expect(explanation.open).toBe(false)
    expect(explanation.textContent).toContain('A longer synthetic explanation')
    expect((container.querySelector('details.wine-maturity__calibration') as HTMLDetailsElement).open).toBe(false)
    expect(container.querySelector('.wine-maturity__producer-rule')).toBeNull()
  })

  it("preserves historical workflow wording while identifying the current status separately", async () => {
    const reviewed = maturity(null, false)
    reviewed.reference = { ...reviewed.reference!, rationale: "Requires curator and cellar-owner review before publication." }
    vi.mocked(getWineMaturity).mockResolvedValue(reviewed)
    await act(async () => root.render(<LanguageContext.Provider value={{
      language: "fr", preference: "fr", setSavedPreference: () => undefined,
      t: (key, values) => translate("fr", key, values),
    }}><WineMaturityPanel householdId="household-1" isOnline wineId="wine-1" /></LanguageContext.Provider>))
    const explanation = container.querySelector("details.wine-maturity__explanation")
    expect(explanation?.textContent).toContain("ancienne étape de révision")
    expect(explanation?.textContent).toContain("Requires curator and cellar-owner review before publication.")
    expect(explanation?.textContent).toContain("une traduction peut être indisponible")
    expect(container.textContent).toContain("Référence vérifiée")
  })

  it("shows the approved French translation and distinguishes sources from evidence links", async () => {
    const reviewed = maturity(null, false)
    reviewed.reference = { ...reviewed.reference!, rationale: "An editorial estimate.", evidenceLinkCount: 2, sourceRecordCount: 1,
      editorial: { sourceLanguage: "en", sourceCurrent: true,
        translations: [{ language: "fr", text: "Une estimation éditoriale.", current: true }] } }
    vi.mocked(getWineMaturity).mockResolvedValue(reviewed)
    await act(async () => root.render(<LanguageContext.Provider value={{
      language: "fr", preference: "fr", setSavedPreference: () => undefined,
      t: (key, values) => translate("fr", key, values),
    }}><WineMaturityPanel householdId="household-1" isOnline wineId="wine-1" /></LanguageContext.Provider>))
    const explanation = container.querySelector("details.wine-maturity__explanation")
    expect(explanation?.textContent).toContain("Une estimation éditoriale.")
    expect(explanation?.textContent).toContain("Liens de preuve directs : 2 ; sources enregistrées distinctes : 1")
    expect(explanation?.textContent).toContain("Leur indépendance n’a pas été établie")
    expect(explanation?.textContent).not.toContain("An editorial estimate.")
  })

  it("does not describe a wine beyond the optimum as expired", async () => {
    const reviewed = maturity(null, false)
    const year = new Date().getFullYear()
    reviewed.reference = { ...reviewed.reference!, firstTrialYear: year - 4, bestStartYear: year - 3, bestEndYear: year - 1 }
    vi.mocked(getWineMaturity).mockResolvedValue(reviewed)
    await act(async () => root.render(<WineMaturityPanel householdId="household-1" isOnline wineId="wine-1" />))
    expect(container.querySelector('.wine-maturity__summary h3')?.textContent).toBe('Past estimated optimum')
  })

  it("shows an honest unavailable state instead of implying an assessment is underway", async () => {
    vi.mocked(getWineMaturity).mockResolvedValue({ ...maturity(null, false),
      effectiveSource: 'unavailable', reference: null, demandStatus: null })
    await act(async () => root.render(<WineMaturityPanel householdId="household-1" isOnline wineId="wine-1" />))
    expect(container.textContent).toContain('Not assessed: no reviewed profile safely matches this wine yet')
    expect(container.textContent).not.toContain('Assessment is being prepared')
    expect(container.querySelector('.wine-maturity__window')).toBeNull()
  })

  it("retains only user-edited window and producer fields across a source refresh", async () => {
    const data = maturity(null, true)
    data.producerRules = { status: "ok", context: { producerName: "Synthetic", productName: "Cliff", appellationName: "Hills", regionName: "North", vintageYear: 2020 }, applicable: [], selected: null }
    vi.mocked(getWineMaturity).mockResolvedValue(data)
    const show = (authorizationCurrent: boolean) => act(async () => root.render(<LibraryContext.Provider value={{ ...testLibrary, authorizationCurrent }}><WineMaturityPanel displayedWine={shownWine} userId="user" canManageCellar householdId="household-1" isOnline wineId="wine-1" /></LibraryContext.Provider>))
    const edit = async (selector: string, value: string) => {
      const input = container.querySelector<HTMLInputElement>(selector)!
      await act(async () => {
        Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")!.set!.call(input, value)
        input.dispatchEvent(new Event("input", { bubbles: true }))
      })
    }
    await show(true)
    await edit('.wine-maturity__override input[name="bestStartYear"]', "2031")
    await edit('.wine-maturity__producer-rule input[name="note"]', "Personal draft")
    await show(false)
    await show(true)
    expect(container.querySelector<HTMLInputElement>('.wine-maturity__override input[name="bestStartYear"]')?.value).toBe("2031")
    expect(container.querySelector<HTMLInputElement>('.wine-maturity__override input[name="bestEndYear"]')?.value).toBe("2035")
    expect(container.querySelector<HTMLInputElement>('.wine-maturity__producer-rule input[name="note"]')?.value).toBe("Personal draft")
  })

  it("does not publish an old clear response after the authorization generation changes", async () => {
    const current = maturity(null, true)
    const stale = maturity(null, false)
    stale.reference = { ...stale.reference!, firstTrialYear: 2043, bestStartYear: 2045, bestEndYear: 2049 }
    vi.mocked(getWineMaturity).mockResolvedValue(current)
    let finish!: (value: WineMaturity) => void
    vi.mocked(clearWineMaturityOverride).mockReturnValue(new Promise(resolve => { finish = resolve }))
    const refresh = vi.fn()
    const show = (authorizationCurrent: boolean) => act(async () => root.render(<LibraryContext.Provider value={{ ...testLibrary, authorizationCurrent, refresh }}><WineMaturityPanel displayedWine={shownWine} userId="user" canManageCellar householdId="household-1" isOnline wineId="wine-1" /></LibraryContext.Provider>))
    await show(true)
    const clear = [...container.querySelectorAll<HTMLButtonElement>("button")].find(button => button.textContent?.includes("Use shared guidance"))!
    expect(clear).toBeTruthy()
    await act(async () => clear.click())
    await show(false)
    await show(true)
    await act(async () => finish(stale))
    expect(container.textContent).not.toContain("2049")
    expect(refresh).toHaveBeenCalled()
  })

  it("keeps a legacy personal fourth year visible and explicitly clearable", async () => {
    vi.mocked(getWineMaturity).mockResolvedValue(maturity(2040, true))
    await act(async () => root.render(<LibraryContext.Provider value={testLibrary}><WineMaturityPanel displayedWine={shownWine} canManageCellar householdId="household-1" isOnline wineId="wine-1" /></LibraryContext.Provider>))

    expect(container.textContent).toContain("Previously recorded personal drink-by year: 2040")
    const legacyInput = container.querySelector('input[name="drinkByYear"]') as HTMLInputElement
    expect(legacyInput.value).toBe("2040")
    expect(container.querySelectorAll(".wine-maturity__window dd")).toHaveLength(3)

    legacyInput.value = ""
    const form = legacyInput.closest("form") as HTMLFormElement
    await act(async () => { form.dispatchEvent(new Event("submit", { bubbles: true, cancelable: true })) })
    expect(setWineMaturityOverride).toHaveBeenCalledWith(
      "wine-1",
      { firstTrialYear: 2025, bestStartYear: 2028, bestEndYear: 2035, drinkByYear: null },
      null,
      "",
      undefined,
      "override",
    )
  })

  it("keeps the required fourth field on a database that has not migrated", async () => {
    vi.mocked(supportsThreeMilestoneManualOverrides).mockResolvedValue(false)
    vi.mocked(getWineMaturity).mockResolvedValue(maturity(2040, true))
    await act(async () => root.render(<LibraryContext.Provider value={testLibrary}><WineMaturityPanel displayedWine={shownWine} canManageCellar householdId="household-1" isOnline wineId="wine-1" /></LibraryContext.Provider>))

    const legacyInput = container.querySelector('input[name="drinkByYear"]') as HTMLInputElement
    expect(legacyInput.required).toBe(true)
    expect(legacyInput.value).toBe("2040")
    expect(container.textContent).toContain("The three-date editor is not active in this cellar yet")

    const form = legacyInput.closest("form") as HTMLFormElement
    await act(async () => { form.dispatchEvent(new Event("submit", { bubbles: true, cancelable: true })) })
    expect(setWineMaturityOverride).toHaveBeenCalledWith(
      "wine-1",
      { firstTrialYear: 2025, bestStartYear: 2028, bestEndYear: 2035, drinkByYear: 2040 },
      null,
      "",
      undefined,
      "override",
    )
  })

  it("shows personal reviewed dates but pre-fills a cellar-wide rule from unshifted shared dates", async () => {
    const reviewed = maturity(null, false)
    reviewed.calibration = { active: true, maturity: null, updatedAt: "2026-10-29T10:00:00Z", yearShift: 2 }
    reviewed.reference = {
      ...reviewed.reference!, personalYearShift: 2,
      effectiveFirstTrialYear: 2027, effectiveBestStartYear: 2030, effectiveBestEndYear: 2037,
    }
    reviewed.producerRules = {
      status: "ok",
      context: { producerName: "Burgaud", productName: "Côte du Py", appellationName: "Morgon", regionName: "Beaujolais", vintageYear: 2022 },
      applicable: [], selected: null,
    }
    vi.mocked(getWineMaturity).mockResolvedValue(reviewed)
    await act(async () => root.render(<LibraryContext.Provider value={testLibrary}><WineMaturityPanel displayedWine={shownWine} canManageCellar householdId="household-1" isOnline wineId="wine-1" /></LibraryContext.Provider>))

    expect([...container.querySelectorAll(".wine-maturity__window dd")].map((item) => item.textContent))
      .toEqual(["2027", "2030", "2037"])
    const producerRuleForm = container.querySelector(".wine-maturity__producer-rule form") as HTMLFormElement
    expect((producerRuleForm.querySelector('input[name="firstTrialYear"]') as HTMLInputElement).value).toBe("2025")
    expect((producerRuleForm.querySelector('input[name="bestStartYear"]') as HTMLInputElement).value).toBe("2028")
    expect((producerRuleForm.querySelector('input[name="bestEndYear"]') as HTMLInputElement).value).toBe("2035")

    const note = producerRuleForm.querySelector('input[name="note"]') as HTMLInputElement
    note.value = "Our cellar's preference"
    await act(async () => producerRuleForm.dispatchEvent(new Event("submit", { bubbles: true, cancelable: true })))
    expect(setHouseholdProducerWindowRule).toHaveBeenCalledWith(
      "wine-1", "product", { firstTrialYear: 2025, bestStartYear: 2028, bestEndYear: 2035 }, "Our cellar's preference",
    )
  })

  it("offers a producer-appellation rule when the wine has no shared product", async () => {
    const reviewed = maturity(null, false)
    reviewed.producerRules = {
      status: "ok",
      context: { producerName: "Jacques Carillon", productName: null,
        appellationName: "Puligny-Montrachet Premier Cru", regionName: "Bourgogne", vintageYear: 2022 },
      applicable: [], selected: null,
    }
    vi.mocked(getWineMaturity).mockResolvedValue(reviewed)
    await act(async () => root.render(<LibraryContext.Provider value={testLibrary}><WineMaturityPanel displayedWine={shownWine} canManageCellar householdId="household-1" isOnline wineId="wine-1" /></LibraryContext.Provider>))
    const select = container.querySelector('.wine-maturity__producer-rule select[name="scope"]') as HTMLSelectElement
    expect(select.value).toBe("producer_appellation")
    expect(select.querySelector('option[value="product"]')).toBeNull()
    expect(select.querySelector('option[value="producer_region"]')).not.toBeNull()
  })
})

describe("same dated decision on the wine and its placement", () => {
  function withPlacement(): WineMaturity {
    const wine = maturity(null, false)
    const storage = {
      agingBottles: 1, serviceBottles: 1, totalBottles: 2, purpose: "split-service-and-aging",
      message: "Synthetic placement", move: {
        needed: false, possible: false, quantity: 0, toPurpose: null, message: "No move",
      },
    }
    return {
      ...wine,
      effectiveMaturity: {
        wineId: wine.wineId, effectiveSource: "reviewed_reference", state: "ready",
        firstTrialYear: 2027, bestStartYear: 2030, bestEndYear: 2037,
        asOfDate: "2031-02-01", asOfYear: 2031, isPersonalized: true, personalYearShift: 2,
      } as NonNullable<WineMaturity["effectiveMaturity"]>,
      effectiveStorage: storage,
      projection: { ...wine.projection, storage: { ...storage, message: "Stale move" } } as WineMaturity["projection"],
    }
  }

  it("shows two conflicting sources without a timeline, a placement or a forced choice", async () => {
    const wine = withPlacement()
    const conflict = { ...wine.effectiveMaturity!, effectiveSource: "unavailable" as const, windowConflict: true,
      firstTrialYear: null, bestStartYear: null, bestEndYear: null, state: null, decisionVersion: "conflict",
      windowOpinions: [2031, 2034].map((start) => ({ claimId: String(start), version: String(start),
        vintage: 2018, formatMl: 375, firstTrialYear: start - 1, bestStartYear: start, bestEndYear: start + 3,
        sources: [{ title: "Test " + start, url: "https://example.invalid/" + start }] })) }
    vi.mocked(getWineMaturity).mockResolvedValue({ ...wine, effectiveSource: "unavailable",
      effectiveMaturity: conflict, effectiveStorage: null })
    await act(async () => root.render(<WineMaturityPanel householdId="household-1" isOnline wineId="wine-1" />))
    expect(container.textContent).toContain("Diverging opinions")
    expect(container.textContent).toContain("No action required")
    expect(container.textContent).toContain("2031–2034")
    expect(container.textContent).toContain("2034–2037")
    expect([...container.querySelectorAll("a")].map((a) => a.textContent)).toEqual(["Test 2031", "Test 2034"])
    expect(container.querySelector(".wine-maturity__window")).toBeNull()
    expect(container.querySelector(".wine-maturity__storage")).toBeNull()
    expect(container.textContent).not.toContain("At its best")
  })

  it("displays only the documented optimum without an invented first tasting or waiting period", async () => {
    const wine = withPlacement()
    const partial = { ...wine.effectiveMaturity!, effectiveSource: "editorial_estimate" as const,
      firstTrialYear: null, optimumOnly: true, isPersonalized: false, personalYearShift: 0,
      windowOpinions: [{ claimId: "partial", version: "partial", vintage: 2020, formatMl: 750,
        firstTrialYear: null, bestStartYear: 2030, bestEndYear: 2037, sources: [{ title: "Partial review" }] }] }
    vi.mocked(getWineMaturity).mockResolvedValue({ ...wine, effectiveSource: "editorial_estimate", effectiveMaturity: partial })
    await act(async () => root.render(<WineMaturityPanel householdId="household-1" isOnline wineId="wine-1" />))
    expect(container.textContent).toContain("First tasting unknown")
    expect([...container.querySelectorAll(".wine-maturity__window dd")].map((item) => item.textContent))
      .toEqual(["—", "2030", "2037"])
    expect(container.querySelector('[data-segment="waiting"]')).toBeNull()
    expect(container.querySelector('[data-segment="tasting"]')).toBeNull()
    expect(container.querySelector('[data-segment="optimal"]')).not.toBeNull()
  })

  it("uses SQL dates and placement despite a delayed documentary candidate, then hides advice for an outdated balance", async () => {
    vi.mocked(getWineMaturity).mockResolvedValue(withPlacement())
    const props = { userId: "member", householdId: "household-1", isOnline: true, wineId: "wine-1", stockVersion: "v2" }
    await act(async () => root.render(<WineMaturityPanel {...props} bottleCount={2} />))
    const summary = () => container.querySelector(".wine-maturity__summary")
    const placement = () => container.querySelector(".wine-maturity__storage")
    expect(summary()?.querySelector(".maturity-dot")?.getAttribute("data-as-of")).toBe("2031-02-01")
    expect(summary()?.textContent).toContain("At its best")
    expect(placement()?.getAttribute("data-source")).toBe("reviewed_reference")
    expect(placement()?.getAttribute("data-state")).toBe("ready")
    expect(placement()?.textContent).toContain("Synthetic placement")
    expect(placement()?.textContent).not.toContain("Stale move")
    expect(container.querySelector(".wine-maturity__override")).toBeNull()
    await act(async () => root.render(<WineMaturityPanel {...props} bottleCount={2} referenceKnowledge={[{
      scope: "release", category: "drinking-window-candidate", text: "Secondary", language: "en", reviewed: false,
      published: false, window: { firstTrialYear: 2038, bestStartYear: 2039, bestEndYear: 2042 }, sources: [],
    }]} />))
    expect(summary()?.textContent).toContain("At its best")
    expect([...container.querySelectorAll(".wine-maturity__window dd")].map((element) => element.textContent))
      .toEqual(["2027", "2030", "2037"])
    expect(getWineMaturity).toHaveBeenCalledTimes(1)
    await act(async () => root.render(<WineMaturityPanel {...props} stockPending bottleCount={2} />))
    expect(placement()).toBeNull()
    await act(async () => root.render(<WineMaturityPanel {...props} stockVersion="v3" bottleCount={1} />))
    expect(getWineMaturity).toHaveBeenCalledTimes(2)
    expect(placement()).toBeNull()
    expect(summary()?.textContent).toContain("At its best")
  })

  it("hides unsettled placement and ignores an older response after destination constraints change", async () => {
    const earlier = withPlacement()
    const delayed = Promise.withResolvers<WineMaturity>()
    const message = "Check available locations, space and bottle format before moving."
    const blocked = { ...withPlacement(), effectiveStorage: { ...withPlacement().effectiveStorage!, message,
      move: { needed: false, possible: false, quantity: 1, toPurpose: "service", message } } }
    vi.mocked(getWineMaturity).mockResolvedValueOnce(earlier).mockReturnValueOnce(delayed.promise).mockResolvedValueOnce(blocked)
    const props = { userId: "member", householdId: "household-1", isOnline: true, wineId: "wine-1", bottleCount: 2 }
    await act(async () => root.render(<WineMaturityPanel {...props} stockVersion="before" />))
    expect(container.querySelector(".wine-maturity__storage")?.textContent).toContain("Synthetic placement")
    await act(async () => root.render(<WineMaturityPanel {...props} stockVersion="pending" stockPending />))
    expect(container.querySelector(".wine-maturity__storage")).toBeNull()
    await act(async () => root.render(<WineMaturityPanel {...props} stockVersion="after" />))
    expect(container.querySelector(".wine-maturity__storage")?.textContent).toContain(message)
    await act(async () => delayed.resolve(earlier))
    expect(container.querySelector(".wine-maturity__storage")?.textContent).toContain(message)
    expect(container.querySelector(".wine-maturity__storage")?.textContent).not.toContain("Synthetic placement")
  })

  it("keeps an explicit cellar placement when no movement is suggested", async () => {
    const wine = maturity(null, true)
    wine.override!.storagePurpose = "aging"
    vi.mocked(getWineMaturity).mockResolvedValue(wine)
    await act(async () => root.render(<WineMaturityPanel householdId="household-1" isOnline wineId="wine-1" bottleCount={1} />))
    expect(container.querySelector(".wine-maturity__storage")?.textContent).toContain("Aging")
    expect(container.querySelector(".wine-maturity__move")).toBeNull()
  })
})
