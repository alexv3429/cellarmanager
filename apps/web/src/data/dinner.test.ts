import { describe, expect, it, vi } from "vitest"
import { groupStock, initialBrowse } from "./inventoryBrowsing"
import { livePairings } from "./livePairings"
import { getDinnerPairings } from "./winePairing"

const attributes = {
  fat: 4, fish: 1, salt: 3, spice: 0, umami: 2, acidity: 1,
  protein: 1, intensity: 3, sweetness: 0,
}
const position = {
  id: "p", location_id: "a", location_code: "D8", household_id: "h", wine_id: "w",
  producer: "Île Verte", cuvee: "Galet", vintage: 2017, color: "white",
  appellation: null, area: null, format_ml: 750, quantity: 1, revision: 8,
  authoritative_quantity: 1, pending_delta: 0, pending_operation_count: 0,
}
const elsewhere = { ...position, id: "q", location_id: "b", location_code: "P6", quantity: 2, authoritative_quantity: 2 }
const locations = new Map([
  ["a", { id: "a", code: "D8", cellar_name: "East", cellar_id: "east" }],
  ["b", { id: "b", code: "P6", cellar_name: "West", cellar_id: "west" }],
])
const wine = {
  producer: "Île Verte", cuvee: "Galet", vintage: 2017, color: "white", wine_id: "w",
  appellation: null, area: null, format_ml: 750, quantity: 1, quantity_elsewhere: 2,
  locations: [{ cellar: "East", location: "D8", location_id: "a", cellar_id: "east", revision: 8, quantity: 1 }],
  score_label: "Strong match", confidence_label: "medium", projection_id: "r", maturity_state: "ready",
  reasons: [], cautions: [], feedback_verdict: null,
  maturity: {
    as_of_date: "2032-05-01", as_of_year: 2032, best_start_year: 2030, first_trial_year: 2029,
    best_end_year: 2034, calculated_at: null, confidence: 0.8, confidence_label: "high",
    demand_status: null, drink_by_year: null, feedback_verdict: null, headline: null, wine_id: "w",
    assessment_reason: null, is_override: true, move_needed: false, move_message: null,
    projection_id: null, state: "ready", state_label: null, storage_purpose: null, urgency: null,
    urgency_score: 40, effective_source: "manual",
  },
}
const data = {
  dish: { key: "creamy-pasta", name: "Creamy pasta", attributes },
  assessed_candidates: 6, status: "suggestions", suggestions: [wine], best_rejected: null,
  preferred_style: null, preferred_colors: [], stock_wines: 7, total_count: 1, unavailable_profiles: 1,
}
function request(payload = data, limit = 3, cellars = ["east"]) {
  const rpc = vi.fn().mockResolvedValue({ data: payload, error: null })
  const result = getDinnerPairings("h", data.dish.key, attributes, [], null, cellars, limit, { rpc })
  return { result, rpc }
}

describe("dinner", () => {
  it("counts positions once by private wine ID, matching accent-free names, colour and place", () => {
    const rows = [position, elsewhere, { ...position, quantity: 0 }, { ...position, wine_id: "other" }]
    const grouped = (cellarIds: string[], search: string, ready = false) => groupStock(rows, locations,
      { ...initialBrowse, cellarIds, search, ready }, () => "blanc", (id) => id === "w", "fr")
    expect(grouped(["east"], "ile bla d8", true)).toMatchObject([{ quantity: 1, elsewhere: 2, positions: [position] }])
    expect(grouped(["east"], "p6")).toEqual([])
    expect(grouped(["east", "west"], "")).toMatchObject([
      { quantity: 3, elsewhere: 0, positions: [position, elsewhere] }, { quantity: 1, elsewhere: 0 },
    ])
    expect(grouped([], "2017", true)).toHaveLength(1)
  })

  it("sends the selected cellars and expanded limit to SQL, and retains the real total", async () => {
    const suggestions = Array.from({ length: 5 }, (_, i) => ({
      ...wine, wine_id: String(i), maturity: { ...wine.maturity, wine_id: String(i) },
    }))
    for (const limit of [3, 6]) {
      const { result, rpc } = request({ ...data, total_count: 5, suggestions: suggestions.slice(0, limit) }, limit)
      expect((await result).totalCount).toBe(5)
      expect((await result).suggestions).toHaveLength(Math.min(5, limit))
      expect(rpc).toHaveBeenCalledWith("get_dinner_pairing_suggestions", expect.objectContaining({
        p_cellar_ids: ["east"], p_limit: limit, p_dish_key: data.dish.key, p_dish_attributes: attributes,
      }))
    }
    const all = request(data, 3, [])
    await all.result
    expect(all.rpc).toHaveBeenCalledWith(expect.anything(), expect.objectContaining({ p_cellar_ids: null }))
  })

  it("hides stale positions without substitution and counts only local projected stock elsewhere", async () => {
    const { suggestions } = await request().result
    const live = (row: typeof position) => livePairings(suggestions, [row, elsewhere], locations, ["east"])
    expect(live(position)).toMatchObject([{ elsewhere: 2, positions: [{ place: "East / D8" }] }])
    expect(live({ ...position, quantity: 0, pending_delta: -1 })).toEqual([])
    expect(live({ ...position, revision: 9 })).toEqual([])
    expect(live({ ...position, format_ml: 1500 })).toEqual([])
    expect(live({ ...position, color: "red" })).toEqual([])
    expect(livePairings(suggestions, [elsewhere], locations, [])).toEqual([])
  })

  it.each([
    { ...data, total_count: 4 },
    { ...data, preferred_style: "fresh" },
    { ...data, preferred_colors: ["white"] },
    { ...data, dish: { ...data.dish, attributes: { ...attributes, umami: 0 } } },
    { ...data, total_count: 2, suggestions: [wine, wine] },
    { ...data, suggestions: [{ ...wine, maturity_state: "hold" }] },
    { ...data, suggestions: [{ ...wine, maturity: { ...wine.maturity, wine_id: "other" } }] },
    { ...data, suggestions: [{ ...wine, quantity: 3 }] },
    { ...data, suggestions: [{ ...wine, locations: [{ ...wine.locations[0], cellar_id: "west" }] }] },
  ])("rejects incomplete or inconsistent recommendation %#", async (value) => {
    await expect(request(value).result).rejects.toThrow("Incomplete pairing results")
  })
})
