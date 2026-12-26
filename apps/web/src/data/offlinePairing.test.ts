import { expect, it } from 'vitest'
import { withoutDocumentaryEvidence } from './offlinePairing'
import type { PairingResult } from './winePairing'

it('retains independently authorized scores without hiding separate warnings or documentary details', () => {
  const value = { totalCount: 9, originDecision: { wineId: 'old' }, originGeneration: 'old', bestRejected: { wineId: 'bad' },
    suggestions: [
      { wineId: 'safe', offlineAllowed: true, reasons: ['Calculated reason'], structuredPairing: { polarity: 'positive', evidence: [{ reason: 'Private detail' }] },
        editorialPairing: [{ text: 'Private prose' }], libraryStructure: { sourceProfiles: ['Private source'] },
        maturity: { offlineAllowed: true, state: 'ready', windowOpinions: [{ claimId: 'private' }], profileInventory: { vintage: 'known' } } },
      { wineId: 'unlicensed', offlineAllowed: false },
      { wineId: 'conflict', offlineAllowed: true, structuredPairing: { polarity: 'conflict', evidence: [] } },
      { wineId: 'separate-warning', offlineAllowed: true },
      { wineId: 'unsafe-maturity', offlineAllowed: true, maturity: { offlineAllowed: false, state: 'ready' } },
    ] } as unknown as PairingResult & { totalCount: number }
  const result = withoutDocumentaryEvidence(value, new Set(['separate-warning']))
  expect(result.suggestions.map((item) => item.wineId)).toEqual(['safe', 'unsafe-maturity'])
  expect(result.totalCount).toBe(2)
  expect(result.originDecision).toBeNull()
  expect(result.bestRejected).toBeNull()
  expect(result.suggestions[0]).toEqual(expect.objectContaining({ reasons: ['Calculated reason'],
    structuredPairing: undefined, editorialPairing: [], libraryStructure: null,
    maturity: expect.objectContaining({ state: 'ready', windowOpinions: undefined, profileInventory: undefined }) }))
  expect(result.suggestions[1].maturity).toBeUndefined()
})
