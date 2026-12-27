import type { StructuredPairingEvidence } from "../data/winePairing"
import { useLanguage } from "../i18n/useLanguage"

export function DocumentedPairingReasons({ pairing }: { pairing?: StructuredPairingEvidence }) {
  const { t, language } = useLanguage()
  if (!pairing || !pairing.evidence.length) return null
  return <div><h4>{t("Documented pairing evidence")}</h4><ul>
    {pairing.evidence.map((item, index) => <li key={index}>
      <strong>{t(item.strength)}</strong> · {item.reason}
      {item.language && !item.language.toLowerCase().startsWith(language.toLowerCase())
        ? ` ${t("No translation is available in your language. The original is shown.")}` : null}
      {item.sources.length ? <small> · {t("Sources")}: {item.sources.join(", ")}</small> : null}
      {item.scope && <small> · {t("Source scope")}: {t(item.scope.subject)} · {t(item.scope.kind)}
        {item.scope.wineColor ? ` · ${t(({ red: "Red", white: "White", rose: "Rosé", orange: "Orange" } as Record<string, string>)[item.scope.wineColor] ?? item.scope.wineColor)}` : ""}
        {item.scope.formatMl != null ? ` · ${item.scope.formatMl} ml` : ""}
        {item.scope.firstVintage != null ? ` · ${t("From {year}", { year: String(item.scope.firstVintage) })}` : ""}
        {item.scope.lastVintage != null ? ` · ${t("Until {year}", { year: String(item.scope.lastVintage) })}` : ""}
      </small>}
    </li>)}
  </ul></div>
}
