import { describe, expect, it } from 'vitest'
import { bindOfflineDishLease, bindOfflineDishLeases, offlineDishLeaseCurrent, type OfflineDishLabel } from './offlineDishLease'

const wine = { id: 'one', household_id: 'home', producer: 'Synthetic Estate', cuvee: 'Cliff', vintage: 2020,
  format_ml: 750, color: 'white', sweetness_category: 'dry', appellation: null, area: null, grape_composition: '{"alpha":70,"beta":30}' }
const identity = ['Synthetic Estate', 'Cliff', 2020, 750, 'white', 'dry', null, null, null, null, null, null, null, { beta: 30, alpha: 70 }, null, null]
const label: OfflineDishLabel = { text: 'Licensed source preparation', language: 'en', userId: 'user', householdId: 'home',
  wineId: 'one', wineIdentity: identity, wineEditToken: 'v1', serverTime: '2026-01-01T10:00:00Z', expiresAt: '2026-01-01T10:05:00Z' }
const scope = { userId: 'user', householdId: 'home', wineId: 'one', wine, sessionToken: 'v1' }
const start = { wall: 10000, monotonic: 2000 }
const lease = () => bindOfflineDishLease(label, 'dish', scope, start, 3, 'generation-1')
const validate = (input = lease(), changes: Partial<typeof scope & { connectionEpoch: number; authorizationGeneration: string }> = {}, now = { wall: 11000, monotonic: 3000 }) =>
  offlineDishLeaseCurrent(input, { ...scope, connectionEpoch: 3, authorizationGeneration: 'generation-1', ...changes }, now)

describe('reviewed offline dish label lease', () => {
  it('accepts a specifically licensed source label and wine relationship for their bounded lease', () => {
    expect(validate()).toBe(true)
    expect(validate(lease(), {}, { wall: 310000, monotonic: 302000 })).toBe(false)
  })
  it('fails closed without both a complete entitlement and exact account and wine proof', () => {
    expect(bindOfflineDishLease(undefined, 'dish', scope, start, 3, 'generation-1')).toBeNull()
    expect(bindOfflineDishLease({ ...label, expiresAt: '2026-01-01T11:00:01Z' }, 'dish', scope, start, 3, 'generation-1')).toBeNull()
    expect(bindOfflineDishLease({ ...label, expiresAt: 'invalid' }, 'dish', scope, start, 3, 'generation-1')).toBeNull()
    expect(bindOfflineDishLease({ ...label, userId: 'other' }, 'dish', scope, start, 3, 'generation-1')).toBeNull()
    expect(bindOfflineDishLease({ ...label, wineEditToken: 'old' }, 'dish', scope, start, 3, 'generation-1')).toBeNull()
    expect(validate(lease(), { userId: 'other' })).toBe(false)
    expect(validate(lease(), { householdId: 'other' })).toBe(false)
    expect(validate(lease(), { wineId: 'other' })).toBe(false)
    expect(validate(lease(), { wine: { ...wine, vintage: 2021 } })).toBe(false)
    expect(validate(lease(), { sessionToken: undefined })).toBe(false)
    expect(validate(lease(), { connectionEpoch: 4 })).toBe(false)
    expect(validate(lease(), { authorizationGeneration: 'generation-2' })).toBe(false)
  })
  it('retains only separately licensed, currently valid labels without inventing a translation', () => {
    const french = { ...label, language: 'fr', text: 'Préparation autorisée' }
    const retain = (labels: OfflineDishLabel[]) => bindOfflineDishLeases(labels, 'dish', scope, start, 3, 'generation-1', { wall: 11000, monotonic: 3000 })
    expect(retain([label, french]).map((item) => item.text)).toEqual([label.text, french.text])
    expect(retain([{ ...french, userId: 'other' }, label]).map((item) => item.text)).toEqual([label.text])
    expect(retain([])).toEqual([])
    expect(bindOfflineDishLeases([label], 'dish', scope, start, 3, 'generation-1', { wall: 310001, monotonic: 302001 })).toEqual([])
  })
  it('rejects uncertain or reversed clocks and counts time from request start', () => {
    expect(validate(lease(), {}, { wall: 9000, monotonic: 3000 })).toBe(false)
    expect(validate(lease(), {}, { wall: 11000, monotonic: 1000 })).toBe(false)
    expect(validate(lease(), {}, { wall: 11000, monotonic: 6000 })).toBe(false)
    expect(validate(lease(), {}, { wall: 310001, monotonic: 302001 })).toBe(false)
  })
})
