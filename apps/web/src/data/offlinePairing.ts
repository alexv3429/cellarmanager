import type { PairingResult } from './winePairing'

// Retain independently offline-authorized calculated advice without retaining
// separately sourced documentary text or a wine-specific editorial relation.
export function withoutDocumentaryEvidence<T extends PairingResult>(value: T, warnedWines: ReadonlySet<string> = new Set()): T {
  // A warning that cannot be shown offline must not become an apparently
  // unqualified recommendation. Other independently authorized scores remain.
  const suggestions = value.suggestions.filter((suggestion) => suggestion.offlineAllowed === true && !warnedWines.has(suggestion.wineId) &&
    (!suggestion.structuredPairing || !["avoid", "conflict"].includes(suggestion.structuredPairing.polarity)))
    .map((suggestion) => ({ ...suggestion, structuredPairing: undefined, editorialPairing: [], libraryStructure: null,
      maturity: suggestion.maturity?.offlineAllowed === true
        ? { ...suggestion.maturity, windowOpinions: undefined, profileInventory: undefined } : undefined }))
  return { ...value, originDecision: null, originGeneration: undefined, bestRejected: null, suggestions,
    ...("totalCount" in value ? { totalCount: suggestions.length } : {}) }
}
