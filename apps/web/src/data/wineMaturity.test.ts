import { describe, expect, it, vi } from "vitest"
import { parsePairingResult } from "./winePairing"

import {
  clearHouseholdProducerWindowRule,
  clearMemberMaturityCalibration,
  getMemberMaturityCalibration,
  getHouseholdMaturityOverview,
  maturityAssessmentReasonLabel,
  maturityAssessmentReasonMessage,
  parseWineMaturity,
  reviewWineMaturity,
  setMemberMaturityCalibration,
  setHouseholdProducerWindowRule,
  setWineMaturityOverride,
  supportsThreeMilestoneManualOverrides,
} from "./wineMaturity"

function maturityResponse() {
  return {
    assessment_reason: null,
    calibration: null,
    demand_status: "completed",
    feedback: null,
    override: null,
    projection: {
      calculated_at: "2026-08-21T10:00:00Z",
      confidence: 0.42,
      id: "projection-1",
      maturity: {
        as_of_year: 2026,
        best_end_year: 2031,
        best_start_year: 2025,
        confidence_label: "low",
        contributions: [
          {
            adjustment: {
              best_end: 0,
              best_start: 0,
              drink_by: 0,
              first: 0,
            },
            label: "Languedoc red",
            layer: "region",
            profile_id: "profile-region",
            rationale: "Reviewed regional baseline.",
          },
          {
            adjustment: {
              best_end: 2,
              best_start: 1,
              drink_by: 3,
              first: 2,
            },
            label: "Terrasses du Larzac",
            layer: "appellation",
            rationale: "Reviewed appellation adjustment.",
          },
        ],
        drink_by_year: 2037,
        first_trial_year: 2022,
        headline: "Likely ready",
        message: "This wine is inside its likely best period.",
        reasons: ["Reviewed Pic Saint-Loup baseline."],
        state: "ready",
        state_label: "Likely ready",
        urgency: "ready",
        urgency_score: 55,
        warnings: ["No reviewed producer-era profile was available."],
      },
      method: "curated-inference",
      specificity: "comparable-profile",
      storage: {
        current: {
          aging_bottles: 5,
          service_bottles: 0,
          total_bottles: 5,
        },
        message: "Move 1 bottle to service storage.",
        move: {
          message: "Move 1 bottle to service storage.",
          needed: true,
          possible: true,
          quantity: 1,
          to_purpose: "service",
        },
        purpose: "split-service-and-aging",
        schema_version: 1,
      },
      valid_until: "2027-01-01T00:00:00Z",
    },
    wine_id: "wine-1",
  }
}

describe("maturity RPC boundary", () => {
  it("keeps legacy drink-by dates but accepts a three-milestone manual window", () => {
    const oldWindow = {
      ...maturityResponse(),
      override: {
        first_trial_year: 2028,
        best_start_year: 2030,
        best_end_year: 2034,
        drink_by_year: 2040,
        storage_purpose: null,
        note: null,
        updated_at: "2026-10-23T10:00:00Z",
      },
    }

    expect(parseWineMaturity(oldWindow).override?.drinkByYear).toBe(2040)
    expect(parseWineMaturity({
      ...oldWindow,
      override: { ...oldWindow.override, drink_by_year: null },
    }).override?.drinkByYear).toBeNull()
  })

  it("parses explainable maturity and storage advice", () => {
    const result = parseWineMaturity(maturityResponse())

    expect(result.projection?.maturity).toMatchObject({
      bestEndYear: 2031,
      bestStartYear: 2025,
      drinkByYear: 2037,
      firstTrialYear: 2022,
      state: "ready",
    })
    expect(result.projection?.maturity.contributions).toEqual([
      {
        label: "Languedoc red",
        layer: "region",
        profileId: "profile-region",
        rationale: "Reviewed regional baseline.",
      },
      {
        label: "Terrasses du Larzac",
        layer: "appellation",
        profileId: null,
        rationale: "Reviewed appellation adjustment.",
      },
    ])
    expect(result.projection?.storage?.move).toEqual({
      message: "Move 1 bottle to service storage.",
      needed: true,
      possible: true,
      quantity: 1,
      toPurpose: "service",
    })
  })

  it("keeps a published three-date reference separate from the model", () => {
    const result = parseWineMaturity({
      ...maturityResponse(),
      effective_source: "reviewed_reference",
      reference: {
        status: "match", version_number: 3,
        reference_row_id: "reference-1", matched_scope: "region",
        first_trial_year: 2024, best_start_year: 2026,
        best_end_year: 2032, rationale: "Reviewed regional evidence.",
      },
    })
    expect(result.effectiveSource).toBe("reviewed_reference")
    expect(result.reference).toMatchObject({
      firstTrialYear: 2024, bestStartYear: 2026,
      bestEndYear: 2032, versionNumber: 3,
    })
    expect(result.projection?.maturity.bestEndYear).toBe(2031)
  })

  it("keeps shared editorial dates, personal offsets and provenance distinct from the old model", () => {
    const result = parseWineMaturity({ ...maturityResponse(), effective_source: "editorial_estimate",
      editorial_reference: { matched_scope: "region", reference_row_id: "row-1", first_trial_year: 2025,
        best_start_year: 2028, best_end_year: 2038, personal_year_shift: 2, effective_first_trial_year: 2027,
        effective_best_start_year: 2030, effective_best_end_year: 2040, large_model_difference: true,
        source_profiles: [{ name: "Region profile", document_sha256_prefix: "abcd" }] } })
    expect(result.effectiveSource).toBe("editorial_estimate")
    expect(result.editorialReference).toMatchObject({ firstTrialYear: 2025, effectiveFirstTrialYear: 2027,
      bestStartYear: 2028, effectiveBestStartYear: 2030, largeModelDifference: true,
      sourceProfiles: [{ name: "Region profile", documentSha256Prefix: "abcd" }] })
    expect(result.projection?.maturity.bestEndYear).toBe(2031)
  })

  it("parses the underlying shared years and a separately adjusted personal view", () => {
    const result = parseWineMaturity({
      ...maturityResponse(),
      effective_source: "reviewed_reference",
      reference: {
        version_number: 4, reference_row_id: "reference-1", matched_scope: "release",
        first_trial_year: 2025, best_start_year: 2028, best_end_year: 2040,
        effective_first_trial_year: 2027, effective_best_start_year: 2030,
        effective_best_end_year: 2042, personal_year_shift: 2,
        rationale: "Reviewed exact release.",
      },
    })
    expect(result.reference).toMatchObject({
      firstTrialYear: 2025, bestStartYear: 2028, bestEndYear: 2040,
      effectiveFirstTrialYear: 2027, effectiveBestStartYear: 2030,
      effectiveBestEndYear: 2042, personalYearShift: 2,
    })
  })

  it("parses cellar-only producer rules without treating them as shared evidence", () => {
    const rule = {
      id: "rule-1", scope: "product", first_trial_year: 2026,
      best_start_year: 2030, best_end_year: 2041,
      note: "My cellar timing", updated_at: "2026-10-30T00:00:00Z",
    }
    const result = parseWineMaturity({
      ...maturityResponse(), effective_source: "cellar_producer",
      producer_rules: {
        status: "ok", context: {
          producer_name: "Jean-Marc Burgaud", product_name: "Côte du Py",
          appellation_name: "Morgon", region_name: "Beaujolais", vintage_year: 2022,
        },
        applicable: [rule], selected: rule,
      },
    })
    expect(result.producerRules?.selected).toMatchObject({
      scope: "product", firstTrialYear: 2026, bestStartYear: 2030, bestEndYear: 2041,
    })
  })

  it("keeps maturity advice readable when a producer is linked but its product is not", () => {
    const result = parseWineMaturity({
      ...maturityResponse(),
      producer_rules: {
        status: "ok", context: {
          producer_name: "Jacques Carillon", product_name: null,
          appellation_name: "Puligny-Montrachet Premier Cru", region_name: "Bourgogne", vintage_year: 2022,
        },
        applicable: [], selected: null,
      },
    })
    expect(result.producerRules?.context.productName).toBeNull()
    expect(result.projection).not.toBeNull()
  })

  it("saves and removes a cellar producer rule through narrow RPCs", async () => {
    const rpc = vi.fn().mockResolvedValueOnce({ data: { status: "saved", rule_id: "rule-1" }, error: null })
      .mockResolvedValueOnce({ data: true, error: null })
    const client = { rpc }
    await setHouseholdProducerWindowRule("wine-1", "product", {
      firstTrialYear: 2025, bestStartYear: 2028, bestEndYear: 2040,
    }, "My cellar timing", client)
    await clearHouseholdProducerWindowRule("rule-1", client)
    expect(rpc).toHaveBeenNthCalledWith(1, "set_household_producer_window_rule", {
      p_wine_id: "wine-1", p_scope: "product", p_first_trial_year: 2025,
      p_best_start_year: 2028, p_best_end_year: 2040, p_note: "My cellar timing",
    })
    expect(rpc).toHaveBeenNthCalledWith(2, "clear_household_producer_window_rule", {
      p_rule_id: "rule-1",
    })
  })

  it("keeps v1/v2 recommendations compatible when no hierarchy trace exists", () => {
    const response = maturityResponse()
    Reflect.deleteProperty(response.projection.maturity, "contributions")

    expect(
      parseWineMaturity(response).projection?.maturity.contributions,
    ).toEqual([])
  })

  it("keeps canonical and private calibrated guidance separate", () => {
    const response = maturityResponse()
    const result = parseWineMaturity({
      ...response,
      calibration: {
        active: true,
        maturity: {
          ...response.projection.maturity,
          best_end_year: 2029,
          best_start_year: 2023,
          drink_by_year: 2035,
          first_trial_year: 2020,
          headline: "Your timing: Likely ready",
          message: "Your private timing preference places this wine inside its likely best period.",
        },
        updated_at: "2026-08-31T12:00:00Z",
        year_shift: -2,
      },
    })

    expect(result.projection?.maturity.firstTrialYear).toBe(2022)
    expect(result.calibration).toMatchObject({
      active: true,
      maturity: {
        drinkByYear: 2035,
        firstTrialYear: 2020,
      },
      yearShift: -2,
    })
  })

  it("loads the compact household overview", async () => {
    const rpc = vi.fn().mockResolvedValue({
      data: { next_cursor: null, items: [
        {
          assessment_reason: null,
          best_end_year: 2031,
          best_start_year: 2025,
          calculated_at: "2026-08-21T10:00:00Z",
          confidence: 0.42,
          confidence_label: "low",
          demand_status: "completed",
          drink_by_year: 2037,
          feedback_verdict: null,
          first_trial_year: 2022,
          headline: "Likely ready",
          is_override: false,
          move_message: "Move 1 bottle to service storage.",
          move_needed: true,
          profile_layers: ["region", "vintage", "producer-era"],
          profile_warnings: ["No confirmed cuvee or climat profile was used."],
          projection_id: "projection-1",
          specificity: "producer-era",
          state: "ready",
          state_label: "Likely ready",
          storage_purpose: "split-service-and-aging",
          urgency: "ready",
          urgency_score: 55,
          wine_id: "wine-1",
        },
      ] },
      error: null,
    })

    await expect(
      getHouseholdMaturityOverview("household-1", { rpc }),
    ).resolves.toMatchObject([
      {
        moveNeeded: true,
        profileLayers: ["region", "vintage", "producer-era"],
        specificity: "producer-era",
        state: "ready",
        wineId: "wine-1",
      },
    ])
    expect(rpc).toHaveBeenCalledWith(
      "get_household_maturity_overview_page",
      { p_household_id: "household-1", p_after: null, p_limit: 40 },
    )
  })

  it("loads every overview page and rejects repeated cursors", async () => {
    const item = (wineId: string) => ({
      assessment_reason: null, best_end_year: null, best_start_year: null,
      calculated_at: null, confidence: null, confidence_label: null,
      demand_status: null, drink_by_year: null, feedback_verdict: null,
      first_trial_year: null, headline: null, is_override: false,
      move_message: null, move_needed: false, profile_layers: [], profile_warnings: [],
      projection_id: null, specificity: null, state: null, state_label: null,
      storage_purpose: null, urgency: null, urgency_score: 0, wine_id: wineId,
    })
    const rpc = vi.fn()
      .mockResolvedValueOnce({ data: { items: [item("wine-1")], next_cursor: "cursor-1" }, error: null })
      .mockResolvedValueOnce({ data: { items: [item("wine-2")], next_cursor: null }, error: null })
    await expect(getHouseholdMaturityOverview("household-1", { rpc })).resolves.toMatchObject([
      { wineId: "wine-1" }, { wineId: "wine-2" },
    ])
    expect(rpc).toHaveBeenNthCalledWith(2, "get_household_maturity_overview_page", {
      p_household_id: "household-1", p_after: "cursor-1", p_limit: 40,
    })

    const repeated = vi.fn()
      .mockResolvedValueOnce({ data: { items: [item("wine-1")], next_cursor: "cursor-1" }, error: null })
      .mockResolvedValueOnce({ data: { items: [item("wine-2")], next_cursor: "cursor-1" }, error: null })
    await expect(getHouseholdMaturityOverview("household-1", { rpc: repeated }))
      .rejects.toThrow("overview pagination")
  })

  it("loads a server page manifest concurrently without reordering or skipping wines", async () => {
    const item = (wineId: string) => ({
      assessment_reason: null, best_end_year: null, best_start_year: null,
      calculated_at: null, confidence: null, confidence_label: null,
      demand_status: null, drink_by_year: null, feedback_verdict: null,
      first_trial_year: null, headline: null, is_override: false,
      move_message: null, move_needed: false, profile_layers: [], profile_warnings: [],
      projection_id: null, specificity: null, state: null, state_label: null,
      storage_purpose: null, urgency: null, urgency_score: 0, wine_id: wineId,
    })
    const rpc = vi.fn(async (_name: string, args: { p_after: string | null }) => {
      if (args.p_after === null) return { data: { items: [item("wine-1")], next_cursor: "cursor-1", page_cursors: ["cursor-1", "cursor-2"] }, error: null }
      if (args.p_after === "cursor-1") return { data: { items: [item("wine-2")], next_cursor: "cursor-2" }, error: null }
      return { data: { items: [item("wine-3")], next_cursor: null }, error: null }
    })
    await expect(getHouseholdMaturityOverview("household-1", { rpc })).resolves.toMatchObject([
      { wineId: "wine-1" }, { wineId: "wine-2" }, { wineId: "wine-3" },
    ])
    expect(rpc).toHaveBeenCalledTimes(3)
    const invalid = vi.fn().mockResolvedValue({ data: { items: [item("wine-1")], next_cursor: "cursor-1", page_cursors: ["cursor-2"] }, error: null })
    await expect(getHouseholdMaturityOverview("household-1", { rpc: invalid })).rejects.toThrow("overview pagination")
  })

  it("keeps a precise explanation when a range was not calculated", () => {
    const result = parseWineMaturity({
      assessment_reason: "appellation-color-conflict",
      demand_status: "needs-review",
      feedback: null,
      override: null,
      projection: null,
      wine_id: "wine-2",
    })

    expect(result.assessmentReason).toBe("appellation-color-conflict")
    expect(
      maturityAssessmentReasonLabel(result.assessmentReason!),
    ).toBe("Check appellation or color")
    expect(
      maturityAssessmentReasonMessage(result.assessmentReason!),
    ).toContain("stored color")
  })

  it("sends projection feedback without changing the wine", async () => {
    const rpc = vi.fn().mockResolvedValue({
      data: {
        ...maturityResponse(),
        feedback: {
          note: null,
          updated_at: "2026-08-21T10:05:00Z",
          verdict: "useful",
        },
      },
      error: null,
    })

    await expect(
      reviewWineMaturity("projection-1", "useful", "", { rpc }),
    ).resolves.toMatchObject({
      feedback: { verdict: "useful" },
    })
    expect(rpc).toHaveBeenCalledWith(
      "review_wine_maturity_projection",
      {
        p_note: null,
        p_projection_id: "projection-1",
        p_verdict: "useful",
      },
    )
  })

  it("saves, reads, and resets the private account calibration", async () => {
    const rpc = vi
      .fn()
      .mockResolvedValueOnce({
        data: {
          updated_at: "2026-08-31T12:00:00Z",
          year_shift: -2,
        },
        error: null,
      })
      .mockResolvedValueOnce({
        data: {
          updated_at: "2026-08-31T12:00:00Z",
          year_shift: -2,
        },
        error: null,
      })
      .mockResolvedValueOnce({ data: null, error: null })

    await expect(
      setMemberMaturityCalibration(-2, { rpc }),
    ).resolves.toMatchObject({ yearShift: -2 })
    await expect(
      getMemberMaturityCalibration({ rpc }),
    ).resolves.toMatchObject({ yearShift: -2 })
    await expect(
      clearMemberMaturityCalibration({ rpc }),
    ).resolves.toBeNull()

    expect(rpc).toHaveBeenNthCalledWith(
      1,
      "set_member_maturity_calibration",
      { p_year_shift: -2 },
    )
    expect(rpc).toHaveBeenNthCalledWith(
      2,
      "get_member_maturity_calibration",
      {},
    )
    expect(rpc).toHaveBeenNthCalledWith(
      3,
      "clear_member_maturity_calibration",
      {},
    )
  })

  it("rejects an out-of-range personal calibration before calling the server", async () => {
    const rpc = vi.fn()

    await expect(
      setMemberMaturityCalibration(4, { rpc }),
    ).rejects.toThrow("between 3 years younger and 3 years later")
    expect(rpc).not.toHaveBeenCalled()
  })

  it("rejects an impossible manual window before calling the server", async () => {
    const rpc = vi.fn()

    await expect(
      setWineMaturityOverride(
        "wine-1",
        {
          bestEndYear: 2035,
          bestStartYear: 2030,
          drinkByYear: 2034,
          firstTrialYear: 2028,
        },
        "aging",
        "",
        { rpc },
      ),
    ).rejects.toThrow("chronological order")
    expect(rpc).not.toHaveBeenCalled()
  })

  it("sends a three-milestone manual window without inventing a drink-by date", async () => {
    const rpc = vi.fn().mockResolvedValue({
      data: {
        ...maturityResponse(),
        override: {
          first_trial_year: 2028,
          best_start_year: 2030,
          best_end_year: 2034,
          drink_by_year: null,
          storage_purpose: null,
          note: null,
          updated_at: "2026-10-23T10:00:00Z",
        },
      },
      error: null,
    })

    await expect(setWineMaturityOverride(
      "wine-1",
      { firstTrialYear: 2028, bestStartYear: 2030, bestEndYear: 2034, drinkByYear: null },
      null,
      "",
      { rpc },
    )).resolves.toMatchObject({ override: { drinkByYear: null } })

    expect(rpc).toHaveBeenCalledWith("set_wine_maturity_override", {
      p_best_end_year: 2034,
      p_best_start_year: 2030,
      p_drink_by_year: null,
      p_first_trial_year: 2028,
      p_note: null,
      p_storage_purpose: null,
      p_wine_id: "wine-1",
    })
  })

  it("keeps the old editor until the database confirms three-date support", async () => {
    const missingRpc = vi.fn().mockResolvedValue({ data: null, error: { message: "Function not found" } })
    const supportedRpc = vi.fn().mockResolvedValue({ data: true, error: null })
    const failedRpc = vi.fn().mockRejectedValue(new Error("Network unavailable"))

    await expect(supportsThreeMilestoneManualOverrides({ rpc: missingRpc })).resolves.toBe(false)
    await expect(supportsThreeMilestoneManualOverrides({ rpc: failedRpc })).resolves.toBe(false)
    await expect(supportsThreeMilestoneManualOverrides({ rpc: supportedRpc })).resolves.toBe(true)
    expect(supportedRpc).toHaveBeenCalledWith("supports_three_milestone_manual_overrides", {})
  })
})

describe("shared dated drinking decisions", () => {
  function row(wine_id: string) {
    return {
      wine_id, as_of_date: "2031-02-01", as_of_year: 2031, effective_source: "model_estimate",
      assessment_reason: null, best_end_year: 2031, best_start_year: 2028,
      calculated_at: null, confidence: null, confidence_label: null,
      demand_status: null, drink_by_year: 2039, feedback_verdict: null,
      first_trial_year: 2024, headline: null, is_override: false,
      move_message: null, move_needed: false, profile_layers: [], profile_warnings: [],
      projection_id: null, specificity: null, state: "ready", state_label: null,
      storage_purpose: null, urgency: null, urgency_score: 0,
    }
  }

  const page = (ids: string[], next: string | null = null) => ({
    as_of_date: "2031-02-01", snapshot_version: "v21", total_count: 3,
    expected_wine_ids: ids, items: ids.map(row), next_cursor: next,
  })

  const opinion = {
    claim_id: "one", version: "v1", vintage: 2020, format_ml: 375, kind: "explicit_optimum",
    first_trial_year: null, best_start_year: 2028, best_end_year: 2031,
    sources: [{ title: "Winemaker", url: "https://example.invalid/cellarmanager/test" }],
  }
  const partial = { ...row("gold"), effective_source: "editorial_estimate", first_trial_year: null,
    drink_by_year: null, decision_version: "selection", claim_ids: ["one"], window_opinions: [opinion], optimum_only: true }
  const conflict = { ...row("gold"), state: null, effective_source: "unavailable", first_trial_year: null,
    best_start_year: null, best_end_year: null, drink_by_year: null, decision_version: "uncertain",
    claim_ids: ["one", "two"], window_conflict: true,
    window_opinions: [opinion, { ...opinion, claim_id: "two", best_end_year: 2033 }] }
  const detail = (decision: typeof partial | typeof conflict) => parseWineMaturity({
    ...maturityResponse(), wine_id: "gold", effective_source: decision.effective_source, effective_maturity: decision,
  }).effectiveMaturity

  it("uses a chosen vintage only for an undated label and keeps the pairing tied to its exact format", () => {
    const read = (vintage: number | null, selected: number | null, ml = 375) => parsePairingResult({
      assessed_candidates: 1, best_rejected: null, stock_wines: 1, unavailable_profiles: 0,
      preferred_colors: [], preferred_style: null, status: "suggestions",
      dish: { name: "Pear", key: "pear", attributes: {
        acidity: 2, fat: 1, fish: 0, intensity: 1, protein: 0, salt: 0, spice: 0, sweetness: 3, umami: 0,
      } },
      suggestions: [{
        wine_id: partial.wine_id, vintage, format_ml: ml, producer: "Fjord", cuvee: "Gold", color: "other",
        characteristics: { vintage: selected }, maturity: partial, maturity_version: partial.decision_version,
        maturity_state: partial.state, quantity: 1, reasons: [], cautions: [], locations: [], feedback_verdict: null,
        appellation: null, area: null, projection_id: "pair", confidence_label: "medium", score_label: "Strong match",
      }],
    }).suggestions[0]
    expect(read(null, 2020)).toMatchObject({ vintage: null, maturity: { decisionVersion: "selection" } })
    expect(() => read(null, null)).toThrow("mismatched maturity")
    expect(() => read(null, 2019)).toThrow("mismatched maturity")
    expect(() => read(2019, 2020)).toThrow("mismatched maturity")
    expect(() => read(null, 2020, 750)).toThrow("mismatched maturity")
  })

  it("keeps a linked profile visible while treating a truncated inventory as unknown", () => {
    const row = detail({ ...partial, profile_inventory: { producer: "known", cuvee: "known" } } as typeof partial)
    expect(row?.profileLayers).toEqual([])
    expect(row?.profileInventory).toEqual({ producer: "known", cuvee: "known", vintage: "unknown" })
  })

  it("uses an explicitly sourced optimum without deriving a trial or expiry date", () => {
    expect(detail(partial)).toMatchObject({ firstTrialYear: null, state: "ready", drinkByYear: null,
      windowOpinions: [{ claimId: "one", formatMl: 375, sources: [{ title: "Winemaker" }] }] })
    expect(detail({ ...partial, as_of_year: 2027, as_of_date: "2027-01-15", state: null })?.state).toBeNull()
    expect(detail({ ...partial, as_of_year: 2032, as_of_date: "2032-01-15", state: "assess-now" })?.state).toBe("assess-now")
    expect(() => detail({ ...partial, first_trial_year: 2028 })).toThrow("inconsistent opinions")
    expect(() => detail({ ...partial, window_opinions: [{ ...opinion, kind: "drinking_range" }] })).toThrow("opinion")
  })

  it("rejects stale, truncated or mismatched opinions instead of showing an old consensus", () => {
    expect(detail(conflict)).toMatchObject({ state: null, windowConflict: true, decisionVersion: "uncertain" })
    expect(() => detail({ ...conflict, window_opinions: [opinion] })).toThrow("inconsistent opinions")
    expect(() => detail({ ...conflict, window_conflict: false })).toThrow("inconsistent opinions")
    expect(() => detail({ ...partial, claim_ids: ["one", "two"] })).toThrow("incomplete sources")
    expect(() => detail({ ...partial, window_opinions: [{ ...opinion, sources: [] }] })).toThrow("incomplete opinion")
    expect(() => parseWineMaturity({ ...maturityResponse(), wine_id: "gold", effective_source: partial.effective_source,
      effective_maturity: partial, effective_storage: { decision: { decision_version: "prior" } } })).toThrow("stale placement")
    expect(() => parseWineMaturity({ ...maturityResponse(), wine_id: "gold", effective_source: partial.effective_source,
      effective_maturity: partial, effective_storage: { decision: { ...partial, best_end_year: 2034 } } })).toThrow("stale placement")
  })

  it("uses the same complete, dated row on the wine and in the overview regardless of page order", async () => {
    const rpc = vi.fn()
      .mockResolvedValueOnce({ data: { ...page(["blue"], "after1"), page_cursors: ["after1"] }, error: null })
      .mockResolvedValueOnce({ data: { ...page(["violet", "white"]), items: [row("white"), row("violet")] }, error: null })
    const rows = await getHouseholdMaturityOverview("family", { rpc })
    expect(rows).toHaveLength(3)
    const wine = parseWineMaturity({
      ...maturityResponse(), wine_id: "white", effective_source: "model_estimate", effective_maturity: row("white"),
    })
    expect(wine.effectiveMaturity).toEqual(rows[1])
    expect(wine.effectiveMaturity).toMatchObject({
      asOfYear: 2031, state: "ready", bestEndYear: 2031, drinkByYear: 2039,
    })
  })

  it.each([
    { items: [row("ruby"), row("amber")] },
    { items: [row("red")] },
    { items: [row("ruby"), row("ruby")] },
    { snapshot_version: "a different membership, wine, setting or holding" },
    { as_of_date: "2032-01-01" },
    { total_count: 4 },
    { expected_wine_ids: null },
    { expected_wine_ids: ["ruby", "ruby"] },
    { items: [row("ruby"), { ...row("red"), state: "assess-now" }] },
    { items: [row("ruby"), { ...row("red"), first_trial_year: null }] },
    { items: [row("ruby"), { ...row("red"), as_of_date: "2031-02-31" }] },
  ])("rejects omitted keys and mixed contexts %#", async (changes) => {
    const rpc = vi.fn()
      .mockResolvedValueOnce({ data: { ...page(["blue"], "after1"), page_cursors: ["after1"] }, error: null })
      .mockResolvedValueOnce({ data: { ...page(["ruby", "red"]), ...changes }, error: null })
    await expect(getHouseholdMaturityOverview("family", { rpc })).rejects.toThrow("Invalid maturity response")
  })

  it("shows a verified first page while the rest is in flight, but never accepts a mixed snapshot", async () => {
    const next = Promise.withResolvers<unknown>()
    const rpc = vi.fn()
      .mockResolvedValueOnce({ data: { ...page(["blue"], "after1"), page_cursors: ["after1"] }, error: null })
      .mockReturnValueOnce(next.promise)
    const show = vi.fn()
    const result = getHouseholdMaturityOverview("family", { rpc }, { show, cancelled: () => false })
    await vi.waitFor(() => expect(show).toHaveBeenCalledWith([expect.objectContaining({ wineId: "blue" })]))
    next.resolve({ data: { ...page(["ruby", "red"]), snapshot_version: "changed" }, error: null })
    await expect(result).rejects.toThrow("changed or incomplete snapshot")
    expect(show).toHaveBeenCalledTimes(1)
  })

  it("rejects a truncated full response and any decision from a different wine or source", async () => {
    const rpc = vi.fn().mockResolvedValue({ data: page(["alpha", "gamma"]), error: null })
    await expect(getHouseholdMaturityOverview("family", { rpc })).rejects.toThrow("incomplete snapshot")
    const data = { ...maturityResponse(), wine_id: "blue", effective_source: "model_estimate" }
    expect(() => parseWineMaturity({ ...data, effective_maturity: row("red") })).toThrow("mismatched")
    expect(() => parseWineMaturity({
      ...data, effective_maturity: { ...row("blue"), effective_source: "manual" },
    })).toThrow("mismatched")
  })
})
