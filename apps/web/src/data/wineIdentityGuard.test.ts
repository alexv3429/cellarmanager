import { describe, expect, it } from "vitest"
import { matchesDisplayedWine } from "./wineIdentityGuard"

const wine = { id: "one", household_id: "home", producer: "Synthetic Estate", cuvee: "Cliff", vintage: 2020,
  format_ml: 750, color: "white", sweetness_category: "dry", appellation: null, area: null,
  grape_composition: '{"alpha":70,"beta":30}' }
const identity = ["Synthetic Estate", "Cliff", 2020, 750, "white", "dry", null, null, null, null, null, null, null,
  { beta: 30, alpha: 70 }, null, null]
describe("identity proof for household guidance", () => {
  it("accepts equivalent replicated fields and the independent session token", () => {
    expect(matchesDisplayedWine(wine, identity, "v1", "v1")).toBe(true)
  })
  it("rejects a server edition that arrived before the displayed row", () => {
    const newer = [...identity]; newer[2] = 2024
    expect(matchesDisplayedWine(wine, newer, "v2", "v2")).toBe(false)
  })
  it("rejects stale and absent session tokens even if the labels match", () => {
    expect(matchesDisplayedWine(wine, identity, "v2", "v1")).toBe(false)
    expect(matchesDisplayedWine(wine, identity, "v1", undefined)).toBe(false)
  })
})
