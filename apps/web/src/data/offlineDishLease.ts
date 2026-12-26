import { matchesDisplayedWine } from './wineIdentityGuard'
import type { WineCatalogEntry } from './wineCatalog'

// A server-issued entitlement permits one source label and one wine relation.
// This object is never persisted. The request start, not response arrival,
// bounds the lease so network delays can only shorten it.
export interface OfflineDishLabel {
  text: string
  language: string
  userId: string
  householdId: string
  wineId: string
  wineIdentity: unknown
  wineEditToken: string
  serverTime: string
  expiresAt: string
}

export interface OfflineDishLease extends OfflineDishLabel {
  dishId: string
  startedWall: number
  startedMonotonic: number
  durationMs: number
  connectionEpoch: number
  authorizationGeneration: string
}

export function bindOfflineDishLease(label: OfflineDishLabel | undefined, dishId: string,
  scope: { userId: string; householdId: string; wineId: string; wine: WineCatalogEntry | undefined; sessionToken?: string },
  started: { wall: number; monotonic: number }, connectionEpoch: number, authorizationGeneration: string): OfflineDishLease | null {
  if (!label || !dishId || !authorizationGeneration || label.userId !== scope.userId || label.householdId !== scope.householdId || label.wineId !== scope.wineId ||
      !label.text.trim() || !['en', 'fr'].includes(label.language) ||
      !matchesDisplayedWine(scope.wine, label.wineIdentity, label.wineEditToken, scope.sessionToken)) return null
  const durationMs = Date.parse(label.expiresAt) - Date.parse(label.serverTime)
  if (!Number.isFinite(durationMs) || durationMs <= 0 || durationMs > 60 * 60 * 1000 ||
      !Number.isFinite(started.wall) || !Number.isFinite(started.monotonic)) return null
  return { ...label, dishId, startedWall: started.wall, startedMonotonic: started.monotonic, durationMs, connectionEpoch, authorizationGeneration }
}

export function bindOfflineDishLeases(labels: OfflineDishLabel[] | undefined, dishId: string,
  scope: Parameters<typeof bindOfflineDishLease>[2], started: Parameters<typeof bindOfflineDishLease>[3],
  connectionEpoch: number, authorizationGeneration: string,
  now = { wall: Date.now(), monotonic: performance.now() }): OfflineDishLease[] {
  return (labels ?? []).map((label) => bindOfflineDishLease(label, dishId, scope, started, connectionEpoch, authorizationGeneration))
    .filter((lease): lease is OfflineDishLease => lease !== null && offlineDishLeaseCurrent(lease, { ...scope, connectionEpoch, authorizationGeneration }, now))
}

export function offlineDishLeaseCurrent(lease: OfflineDishLease | null,
  scope: { userId: string; householdId: string; wineId: string | null; wine: WineCatalogEntry | undefined; sessionToken?: string; connectionEpoch: number; authorizationGeneration: string },
  now = { wall: Date.now(), monotonic: performance.now() }): boolean {
  if (!lease || lease.userId !== scope.userId || lease.householdId !== scope.householdId || lease.wineId !== scope.wineId ||
      lease.connectionEpoch !== scope.connectionEpoch || lease.authorizationGeneration !== scope.authorizationGeneration || !Number.isFinite(now.wall) || !Number.isFinite(now.monotonic) ||
      !matchesDisplayedWine(scope.wine, lease.wineIdentity, lease.wineEditToken, scope.sessionToken)) return false
  const wallElapsed = now.wall - lease.startedWall
  const monotonicElapsed = now.monotonic - lease.startedMonotonic
  // Fail closed on clock reversal, suspension disagreement or a clock reset.
  return wallElapsed >= 0 && monotonicElapsed >= 0 && Math.abs(wallElapsed - monotonicElapsed) <= 1000 &&
    wallElapsed < lease.durationMs && monotonicElapsed < lease.durationMs
}
