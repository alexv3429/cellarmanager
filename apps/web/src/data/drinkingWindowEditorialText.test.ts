import { describe, expect, it } from "vitest"
import { mayContainWorkflowStatus, parseEditorialInformation, resolveEditorialText } from "./drinkingWindowEditorialText"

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

describe("revision-bound translations", () => {
  const editorial = parseEditorialInformation({ source_language: "fr", source_current: true,
    translations: [{ language: "en", text: "A reviewed English explanation.", current: true }] })

  it("uses only the selected language when the source and translation are current", () => {
    expect(resolveEditorialText("Explication française.", editorial, "fr"))
      .toEqual({ text: "Explication française.", state: "current" })
    expect(resolveEditorialText("Explication française.", editorial, "en"))
      .toEqual({ text: "A reviewed English explanation.", state: "current" })
  })

  it("never silently reuses a stale or missing translation", () => {
    expect(resolveEditorialText("Texte modifié.", { ...editorial!, sourceCurrent: false }, "en"))
      .toEqual({ text: "Texte modifié.", state: "stale" })
    expect(resolveEditorialText("Texte modifié.", { ...editorial!, translations: [] }, "en"))
      .toEqual({ text: "Texte modifié.", state: "missing" })
    expect(resolveEditorialText("Texte modifié.", { ...editorial!, translations: [{ language: "en", text: "Outdated", current: false }] }, "en"))
      .toEqual({ text: "Texte modifié.", state: "stale" })
    expect(resolveEditorialText("Old text", null, "fr").state).toBe("unknown")
  })

  it("rejects malformed metadata instead of guessing", () => {
    expect(() => parseEditorialInformation({ source_language: "xx", source_current: true, translations: [] })).toThrow()
    expect(() => parseEditorialInformation({ source_language: "fr", source_current: true,
      translations: [{ language: "en", text: "hello", current: "yes" }] })).toThrow()
  })
})
