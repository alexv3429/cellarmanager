// @vitest-environment jsdom
import { renderToStaticMarkup } from "react-dom/server"
import { describe, expect, it } from "vitest"
import { LanguageContext, type LanguageContextValue } from "../i18n/LanguageContext"
import { translate } from "../i18n/messages"
import { WineIdentity } from "./WineIdentity"

const french: LanguageContextValue = {
  language: "fr", preference: "fr", setSavedPreference: () => undefined,
  t: (key, values) => translate("fr", key, values),
}

function render(color: string, sweetness_category: string | null = null) {
  const wine = {
    cuvee: "Les Oranges du Rosé", producer: "Château Liquoreux",
    color, sweetness_category, vintage: 2019, format_ml: 750, appellation: null, area: null,
  }
  const container = document.createElement("div")
  container.innerHTML = renderToStaticMarkup(
    <LanguageContext.Provider value={french}>
      <button><WineIdentity wine={wine} /></button>
    </LanguageContext.Provider>,
  )
  return container
}

describe("wine identity", () => {
  it.each([
    ["red", null, "red", false, 0, "rouge"],
    ["white", "off-dry", "white", false, 0, "blanc · Demi-sec"],
    ["rose", "medium-sweet", "rose", false, 1, "rosé · Moelleux"],
    ["orange", null, "orange", false, 0, "orange"],
    ["sparkling", null, "neutral", true, 0, "effervescent"],
    ["rosé effervescent", "medium-sweet", "rose", true, 1, "rosé · effervescent · Moelleux"],
    ["sweet", null, "neutral", false, 0, "Doux"],
    ["white", "sweet", "white", false, 0, "blanc · Doux"],
    ["liquoreux", null, "neutral", false, 2, "Liquoreux"],
    ["blanc liquoreux", "sweet", "white", false, 2, "blanc · Liquoreux"],
    ["fortified", "sweet", "neutral", false, 0, "Doux · Fortifié"],
    ["rouge muté", null, "red", false, 0, "rouge · Muté"],
    ["muté", null, "neutral", false, 0, "Muté"],
    ["other", null, "neutral", false, 0, "Autre"],
    ["", null, "neutral", false, 0, "Type non renseigné"],
    ["blanc ou rouge", null, "neutral", false, 0, "blanc ou rouge"],
    ["liquoreux", "dry", "neutral", false, 0, "liquoreux"],
  ] as const)("represents only explicit attributes for %s / %s", (color, sugar, tint, bubbles, drops, wording) => {
    const view = render(color, sugar)
    const glass = view.querySelector(".wine-glass")!
    expect(glass.getAttribute("aria-hidden")).toBe("true")
    expect(glass.getAttribute("focusable")).toBe("false")
    expect(glass.getAttribute("data-tint")).toBe(tint)
    expect(Boolean(glass.querySelector(".wine-glass__bubbles"))).toBe(bubbles)
    expect(glass.querySelectorAll(".wine-glass__drop")).toHaveLength(drops)
    expect(view.querySelector(".wine-meta")!.textContent).toBe(wording + " · 75 cl")
    expect(view.querySelectorAll(".wine-glass")).toHaveLength(1)
    expect(view.querySelector(".wine-name")!.textContent).toBe("Les Oranges du Rosé 2019")
    expect(view.querySelectorAll("[aria-label], title, .maturity-dot")).toHaveLength(0)
  })

  it("distinguishes same-name and same-vintage bottles in the actual button text", () => {
    const red = render("red").querySelector("button")!
    const white = render("white").querySelector("button")!
    expect(red.textContent?.match(/rouge/g)).toHaveLength(1)
    expect(white.textContent?.match(/blanc/g)).toHaveLength(1)
    expect(red.textContent).not.toBe(white.textContent)
  })
})
