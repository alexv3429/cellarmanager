import { describe, expect, it } from "vitest"
import { mayContainWorkflowStatus } from "./drinkingWindowEditorialText"

describe("editorial workflow advisory", () => {
  it.each([
    "Requires curator and cellar-owner review before publication.",
    "Les trois jalons restent une synthèse éditoriale non validée.",
    "Trois jalons toujours candidats.",
    "À vérifier avant publication.",
  ])("flags possible temporary workflow wording: %s", (text) => {
    expect(mayContainWorkflowStatus(text)).toBe(true)
  })

  it("does not mistake ordinary scientific caveats for a review decision", () => {
    expect(mayContainWorkflowStatus("La présence du millésime ne garantit pas la vérification des dates.")).toBe(false)
    expect(mayContainWorkflowStatus("An editorial estimate, not a producer-published optimum.")).toBe(false)
  })
})
