/** Detect possible workflow language without changing or interpreting the recorded text.
 * This is an advisory only: a match can be a false positive, and a missing match
 * does not prove that the wording is suitable for publication.
 */
export function mayContainWorkflowStatus(value: string): boolean {
  return /(?:toujours\s+candidats?|non\s+validé(?:e|s|es)?|à\s+(?:vérifier|valider|approuver)|avant.{0,50}(?:publi|valid|approb)|before.{0,50}(?:publi|approv)|requires?\s+.{0,80}(?:review|approv)|pending.{0,40}(?:review|approv)|not\s+(?:reviewed|approved))/iu.test(value)
}

export interface EditorialTranslation {
  language: "en" | "fr"
  text: string
  current: boolean
}

export interface EditorialInformation {
  sourceLanguage: "en" | "fr"
  sourceCurrent: boolean
  translations: EditorialTranslation[]
}

export function parseEditorialInformation(value: unknown): EditorialInformation | null {
  if (value === undefined || value === null) return null
  if (typeof value !== "object" || Array.isArray(value)) throw new Error("Invalid editorial information")
  const record = value as Record<string, unknown>
  if ((record.source_language !== "en" && record.source_language !== "fr") ||
      typeof record.source_current !== "boolean" || !Array.isArray(record.translations)) {
    throw new Error("Invalid editorial information")
  }
  return {
    sourceLanguage: record.source_language,
    sourceCurrent: record.source_current,
    translations: record.translations.map((entry) => {
      if (!entry || typeof entry !== "object" || Array.isArray(entry)) throw new Error("Invalid editorial translation")
      const item = entry as Record<string, unknown>
      if ((item.language !== "en" && item.language !== "fr") || typeof item.text !== "string" ||
          !item.text.trim() || typeof item.current !== "boolean") throw new Error("Invalid editorial translation")
      return { language: item.language, text: item.text, current: item.current }
    }),
  }
}

export function resolveEditorialText(source: string, editorial: EditorialInformation | null,
  language: "en" | "fr"): { text: string; state: "current" | "missing" | "stale" | "unknown" } {
  if (!editorial) return { text: source, state: "unknown" }
  if (!editorial.sourceCurrent) return { text: source, state: "stale" }
  if (editorial.sourceLanguage === language) return { text: source, state: "current" }
  const translation = editorial.translations.find((item) => item.language === language)
  if (!translation) return { text: source, state: "missing" }
  if (!translation.current) return { text: source, state: "stale" }
  return { text: translation.text, state: "current" }
}
