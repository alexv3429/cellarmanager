import { describe, expect, it, vi } from "vitest"

import {
  getPairingDishProfiles,
  getPairingSuggestions,
  parsePairingDishProfiles,
  parsePairingResult,
} from "./winePairing"

const attributes = {
  acidity: 4,
  fat: 1,
  fish: 0,
  intensity: 2,
  protein: 0,
  salt: 2,
  spice: 0,
  sweetness: 0,
  umami: 1,
}

it("parses reviewed dishes and personal defaults", () => {
  expect(
    parsePairingDishProfiles([
      {
        attributes,
        confidence: 0.72,
        description: "Acidic light salad",
        key: "salad-vinaigrette",
        name: "Green salad with vinaigrette",
        preference: {
          preferred_colors: ["white", "sparkling"],
          preferred_style: "fresh",
          updated_at: "2026-08-25T10:00:00Z",
        },
      },
    ]),
  ).toEqual([
    expect.objectContaining({
      key: "salad-vinaigrette",
      preference: expect.objectContaining({
        preferredColors: ["white", "sparkling"],
        preferredStyle: "fresh",
      }),
    }),
  ])
})

it("parses in-stock suggestions and their locations", () => {
  const result = parsePairingResult({
    assessed_candidates: 12,
    best_rejected: null,
    dish: {
      attributes,
      key: "salad-vinaigrette",
      name: "Green salad with vinaigrette",
    },
    preferred_colors: ["white"],
    preferred_style: "fresh",
    status: "suggestions",
    stock_wines: 20,
    suggestions: [
      {
        appellation: "Puligny-Montrachet",
        area: "Bourgogne",
        cautions: [],
        color: "white",
        confidence_label: "medium",
        cuvee: "Les Folatières",
        feedback_verdict: null,
        format_ml: 750,
        locations: [
          { cellar: "Service", location: "A2", quantity: 1 },
        ],
        maturity_state: "ready",
        producer: "Domaine Test",
        projection_id: "projection-1",
        quantity: 2,
        reasons: ["Its acidity can stand up to the dish."],
        structured_pairing: { polarity: "conflict", evidence: [
          { strength: "strong", reason: "Synthetic positive.", sources: [{ name: "One" }] },
          { strength: "avoid", reason: "Synthetic caution.", sources: [{ name: "Two" }] },
        ] },
        editorial_pairing: [{ scope: "producer", language: "fr", text: "Avec des champignons." }],
        library_structure: { scope: "product", status: "editorial_estimate", source_profiles: ["Domaine Test"] },
        score_label: "Strong match",
        vintage: 2020,
        wine_id: "wine-1",
      },
    ],
    unavailable_profiles: 8,
  })

  expect(result.suggestions[0]).toEqual(
    expect.objectContaining({
      projectionId: "projection-1",
      quantity: 2,
      structuredPairing: { polarity: "conflict", evidence: [
        { strength: "strong", reason: "Synthetic positive.", sources: ["One"] },
        { strength: "avoid", reason: "Synthetic caution.", sources: ["Two"] },
      ] },
      editorialPairing: [{ scope: "producer", language: "fr", text: "Avec des champignons.", published: false, sources: [] }],
      libraryStructure: { scope: "product", published: false, sourceProfiles: ["Domaine Test"], conflictingFields: [] },
      locations: [
        { cellar: "Service", location: "A2", quantity: 1 },
      ],
    }),
  )
})

describe("pairing RPC", () => {
  it("waits through a short future-issued JWT timing skew", async () => {
    vi.useFakeTimers()
    const rpc = vi
      .fn()
      .mockResolvedValueOnce({
        data: null,
        error: { message: "JWT issued at future" },
      })
      .mockResolvedValueOnce({ data: [], error: null })

    try {
      const request = getPairingDishProfiles(
        "household-1",
        { rpc },
      )

      await vi.runAllTimersAsync()

      await expect(request).resolves.toEqual([])
      expect(rpc).toHaveBeenCalledTimes(2)
    } finally {
      vi.useRealTimers()
    }
  })

  it("sends bounded dish constraints and parses the response", async () => {
    const rpc = vi.fn().mockResolvedValue({
      data: {
        assessed_candidates: 0,
        best_rejected: null,
        dish: {
          attributes,
          key: "salad-vinaigrette",
          name: "Green salad with vinaigrette",
        },
        preferred_colors: [],
        preferred_style: null,
        status: "preparing",
        stock_wines: 5,
        suggestions: [],
        unavailable_profiles: 5,
      },
      error: null,
    })

    await expect(
      getPairingSuggestions(
        "household-1",
        "salad-vinaigrette",
        attributes,
        [],
        null,
        { rpc },
      ),
    ).resolves.toEqual(
      expect.objectContaining({ status: "preparing" }),
    )

    expect(rpc).toHaveBeenCalledWith(
      "get_pairing_suggestions",
      expect.objectContaining({
        p_dish_key: "salad-vinaigrette",
        p_limit: 5,
      }),
    )
  })
})

it("rejects malformed server payloads", () => {
  expect(() =>
    parsePairingResult({
      assessed_candidates: 0,
      best_rejected: null,
      dish: { attributes: { ...attributes, acidity: 9 }, key: "x", name: "X" },
      preferred_colors: [],
      preferred_style: null,
      status: "suggestions",
      stock_wines: 0,
      suggestions: [],
      unavailable_profiles: 0,
    }),
  ).toThrow(/dish acidity/u)
})

it("retains opaque shared dish identities and authorized structured evidence", async () => {
  const { getDishReferences, getWineDishReferences } = await import("./winePairing")
  const rpc = vi.fn().mockResolvedValueOnce({ data: [{ id: "dish-opaque", names: { fr: "Racines rôties", en: "Roasted roots" },
    aliases: [{ language: "en", text: "Oven roots" }], source_names: [], has_editorial: true, has_reference: true, redirect_ids: ["prior-dish"], profile: null }], error: null })
    .mockResolvedValueOnce({ data: [{ id: "dish-opaque", names: { fr: "Racines rôties" },
      source_names: [{ language: "en", text: "Roasted roots" }], profile_key: null, polarity: "avoid",
      evidence: [{ strength: "avoid", reason: "Synthetic reason", sources: [{ name: "Synthetic source" }] }] }], error: null })
  const [dishReference] = await getDishReferences("household", { rpc })
  const [wineReference] = await getWineDishReferences("wine", { rpc })
  expect(dishReference.hasEditorial).toBe(true)
  expect(dishReference.hasReference).toBe(true)
  expect(dishReference.redirectIds).toEqual(["prior-dish"])
  expect(dishReference.id).toBe(wineReference.id)
  expect(dishReference.aliases[0].text).toBe("Oven roots")
  expect(wineReference.pairing).toEqual({ polarity: "avoid", evidence: [
    { strength: "avoid", reason: "Synthetic reason", sources: ["Synthetic source"] },
  ] })
  expect(rpc.mock.calls.map(([name]) => name)).toEqual(["get_pairing_dish_references", "get_wine_dish_references"])
})

it("validates unscored stock before presenting a documented suggestion", async () => {
  const { getUnscoredDishSuggestions } = await import("./winePairing")
  const row = { wine_id: "wine", producer: "Synthetic estate", cuvee: "Cliff", vintage: 2020, color: "white",
    format_ml: 750, appellation: null, area: null, quantity: 1, quantity_elsewhere: 2, score: null,
    locations: [{ cellar: "Home", cellar_id: "home", location: "A1", location_id: "position", quantity: 1, revision: 3 }],
    maturity: null, evidence: [{ strength: "strong", reason: "Synthetic reason", sources: [{ name: "Synthetic source" }] }] }
  const response = { status: "unscored", score: null, suggestions: [row], warnings: [], total_count: 1, origin_reason: null, advice_generation: "g1" }
  const rpc = vi.fn().mockResolvedValue({ data: response, error: null })
  const result = await getUnscoredDishSuggestions("h", "dish", ["home"], [], null, 3, { rpc })
  expect(result.suggestions[0]).toEqual(expect.objectContaining({ wineId: "wine", quantity: 1, quantityElsewhere: 2 }))
  const wrongCellar = { ...row, locations: [{ ...row.locations[0], cellar_id: "outside" }] }
  rpc.mockResolvedValue({ data: { ...response, suggestions: [wrongCellar] }, error: null })
  await expect(getUnscoredDishSuggestions("h", "dish", ["home"], [], null, 3, { rpc })).rejects.toThrow("unscored stock")
  const warning = { wine_id: "other", producer: "Synthetic estate", cuvee: "Other", polarity: "avoid", maturity: null,
    evidence: [{ strength: "avoid", reason: "Synthetic reason", sources: [{ name: "Synthetic source" }] }] }
  for (const invalid of [
    { ...response, suggestions: [{ ...row, locations: [row.locations[0], row.locations[0]], quantity: 2 }] },
    { ...response, suggestions: [{ ...row, locations: [{ ...row.locations[0], revision: undefined }] }] },
    { ...response, suggestions: [{ ...row, locations: [{ ...row.locations[0], quantity: -1 }, { ...row.locations[0], location_id: "another", quantity: 2 }] }] },
    { ...response, suggestions: [{ ...row, quantity_elsewhere: -1 }] },
    { ...response, warnings: [{ ...warning, wine_id: "wine" }] },
    { ...response, warnings: [warning, warning] },
  ]) {
    rpc.mockResolvedValue({ data: invalid, error: null })
    await expect(getUnscoredDishSuggestions("h", "dish", ["home"], [], null, 3, { rpc })).rejects.toThrow("unscored stock")
  }
})

it('accepts only a well-formed optional offline source-label entitlement', async () => {
  const { getWineDishReferences } = await import('./winePairing')
  const base = { id: 'dish', names: {}, source_names: [], profile_key: null, polarity: 'positive',
    evidence: [{ strength: 'strong', reason: 'Synthetic evidence', sources: [{ name: 'Source' }] }] }
  const licensed = { text: 'Licensed source label', language: 'en', user_id: 'user', household_id: 'home', wine_id: 'wine',
    wine_identity: [], wine_edit_token: 'v1', server_time: '2026-01-01T10:00:00Z', expires_at: '2026-01-01T10:30:00Z' }
  const rpc = vi.fn().mockResolvedValue({ data: [{ ...base, offline_labels: [licensed, { ...licensed, language: 'fr', text: 'Préparation autorisée' }] },
    { ...base, offline_labels: [{ ...licensed, user_id: null }] }, base], error: null })
  const rows = await getWineDishReferences('wine', { rpc })
  expect(rows[0].offlineLabels[0]).toEqual({ text: licensed.text, language: 'en', userId: 'user', householdId: 'home', wineId: 'wine',
    wineIdentity: [], wineEditToken: 'v1', serverTime: licensed.server_time, expiresAt: licensed.expires_at })
  expect(rows[0].offlineLabels[1]).toEqual(expect.objectContaining({ language: 'fr', text: 'Préparation autorisée' }))
  expect(rows[1].offlineLabels).toEqual([])
  expect(rows[2].offlineLabels).toEqual([])
})
