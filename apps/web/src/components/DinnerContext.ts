import type { OfflineDishLease } from '../data/offlineDishLease'
import { createContext, useContext, useMemo, useState, type SetStateAction } from "react"
import { initialBrowse } from "../data/inventoryBrowsing"

export interface Opening {
  id: string
  wineId: string
  locationId: string
  producer: string
  cuvee: string
  vintage: number | null
  color: string | null
  formatMl: number | null
  place: string
  status: "PENDING" | "ACCEPTED" | "REJECTED" | "STOPPED"
  quantity?: number
  otherRemoval?: number
  hidden?: boolean
}

export function useSessionChoices() {
  const [cellarIds, setCellarIds] = useState<string[]>([])
  const [browse, setBrowse] = useState(initialBrowse)
  const [returnId, setReturnId] = useState<string | null>(null)
  const [openings, setOpenings] = useState<Opening[]>([])
  const [lastOpening, setLastOpening] = useState<Opening | null>(null)
  const [pairingRequest, setPairingRequest] = useState<{ dishId: string; wineId: string; offlineLeases?: OfflineDishLease[] } | null>(null)
  return useMemo(() => ({
    cellarIds, setCellarIds: (ids: string[]) => {
      setLastOpening(null)
      setCellarIds(ids)
      setBrowse((current) => ({ ...current, locationId: null, limit: initialBrowse.limit }))
      setReturnId(null)
    },
    browse, setBrowse: (next: SetStateAction<typeof browse>) => {
      setLastOpening(null)
      setBrowse(next)
    },
    openings, setOpenings, lastOpening, setLastOpening, returnId, setReturnId, pairingRequest, setPairingRequest,
  }), [cellarIds, openings, lastOpening, browse, returnId, pairingRequest])
}

export const Dinner = createContext<ReturnType<typeof useSessionChoices> | null>(null)

export function useDinner() {
  const local = useSessionChoices()
  return useContext(Dinner) ?? local
}
