import { createContext, useContext } from "react"
import type { Receipt } from "../data/libraryDeposit"
import type { WineTraits } from "../data/wineAppearance"

export type LibraryState = {
  version: string
  wines: Record<string, { version: string; product_id: string; traits: WineTraits }>
}
export const emptyLibrary: LibraryState = { version: "", wines: {} }
export const LibraryContext = createContext<LibraryState & {
  receipts: Receipt[]
  pending: number
  limited: boolean
  retrying: boolean
  failed: boolean
  deposit: (files: File[], correctionOf?: string) => Promise<void>
  refresh: () => void
}>({ ...emptyLibrary, receipts: [], pending: 0, limited: false, retrying: false, failed: false,
  deposit: async () => {}, refresh: () => {} })

export const useLibrary = () => useContext(LibraryContext)
