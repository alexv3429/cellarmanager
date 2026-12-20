import { createContext, useContext, useMemo, useState } from "react"
import { initialBrowse } from "../data/inventoryBrowsing"

export interface Opening {
  id: string
  cuvee: string
  place: string
}

export function useSessionChoices() {
  const [cellarIds, setCellarIds] = useState<string[]>([])
  const [browse, setBrowse] = useState(initialBrowse)
  const [returnId, setReturnId] = useState<string | null>(null)
  const [opening, setOpening] = useState<Opening | null>(null)
  return useMemo(() => ({
    cellarIds, setCellarIds: (ids: string[]) => {
      setCellarIds(ids)
      setBrowse((current) => ({ ...current, locationId: null, limit: initialBrowse.limit }))
      setReturnId(null)
    },
    opening, setOpening, browse, setBrowse, returnId, setReturnId,
  }), [cellarIds, opening, browse, returnId])
}

export const Dinner = createContext<ReturnType<typeof useSessionChoices> | null>(null)

export function useDinner() {
  const local = useSessionChoices()
  return useContext(Dinner) ?? local
}
