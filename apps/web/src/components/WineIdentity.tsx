import { appearanceLabel, wineAppearance, type WineAppearance } from "../data/wineAppearance"
import { formatWineVolume, type WineCatalogEntry } from "../data/wineCatalog"
import { useLanguage } from "../i18n/useLanguage"
import { useLibrary } from "./useLibrary"
import "./WineIdentity.css"

type Wine = Pick<WineCatalogEntry, "cuvee" | "producer" | "vintage" | "format_ml" | "color" |
  "sweetness_category" | "appellation" | "area"> & { id?: string; wine_id?: string }

function Glass({ type }: { type: WineAppearance }) {
  const drops = type.sweetness === "liquoreux" ? 2 : type.sweetness === "medium-sweet" ? 1 : 0
  return <svg className="wine-glass" viewBox="0 0 24 26" fill="none" focusable="false"
    aria-hidden="true" data-tint={type.tint ?? "neutral"}>
    <path className="wine-glass__liquid"
      d="M3.3 10Q6.5 8.6 10 9.6T16.7 9.4C17 14 14 17 10 17S3 14 3.3 10Z" />
    {type.sparkling && <g className="wine-glass__bubbles" fill="currentColor">
      <circle cx="7.5" cy="7" r="1.1"/><circle cx="11" cy="4.3" r="1"/>
      <circle cx="13" cy="7.2" r=".8"/>
    </g>}
    <path d="M4.6 1.5H15.4L16.95 9C17.9 13.4 14.2 17 10 17S2.1 13.4 3.05 9Z M10 17V24M5.9 24H14.1"
      stroke="currentColor" strokeWidth="1.35" strokeLinejoin="round" strokeLinecap="round" />
    {Array.from({ length: drops }, (_, i) =>
      <path key={i} className="wine-glass__drop" fill="currentColor"
        transform={i ? "translate(0 -8)" : undefined} d="M21 15Q16.6 21.7 21 21.7Q25.4 21.7 21 15Z" />)}
  </svg>
}

export function WineIdentity({ wine, heading }: { wine: Wine; heading?: "h1" | "h2" }) {
  const { t } = useLanguage()
  const { wines, online, authorizationCurrent, limited } = useLibrary()
  // Imported traits have no per-field offline licence in the current library
  // response. Keep the household's own label while disconnected.
  const traits = online === false || authorizationCurrent === false || limited ? undefined : wines[wine.wine_id ?? wine.id ?? ""]?.traits
  const type = wineAppearance(wine, traits)
  const Container = heading ? "div" : "span"
  const Name = heading ?? "span"
  return <Container className="wine-identity">
    <Glass type={type} />
    <Name className="wine-name">{wine.cuvee} <b>{wine.vintage ?? traits?.vintage ??
      (traits?.non_vintage ? t("NV") : t("Vintage not documented"))}</b></Name>
    <span className="wine-producer">{wine.producer}</span>
    <span className="wine-meta">{[wine.appellation ?? wine.area, appearanceLabel(type, t),
      formatWineVolume(wine.format_ml)].filter(Boolean).join(" · ")}</span>
  </Container>
}
