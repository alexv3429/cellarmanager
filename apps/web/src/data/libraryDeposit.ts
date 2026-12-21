import type { PendingDocument } from "./libraryOutbox"
import { isLibraryDocument } from "./librarySchema"
import { libraryRpc } from "./libraryDirectory"

export interface Conflict {
  product_id: string
  product: string
  vintage: number
  format_ml: number
  color: string | null
  opinions: { payload: { first_trial_year?: number; best_start_year: number; best_end_year: number }
    sources: { title: string; url: string }[] }[]
}
export interface Receipt {
  id: string
  correction_of?: string | null
  title: string
  filename: string
  status: "shared" | "private" | "partial" | "invalid" | "pending"
  created_at: string
  shared_count: number
  issue: { open: boolean; aside: boolean; replaced?: boolean; code: string; subject: string } | null
  conflicts: Conflict[]
}

export function openDisputes(receipts: Receipt[]) {
  const unique = new Map<string, Conflict>()
  for (const entry of receipts) for (const d of entry.conflicts) {
    unique.set(JSON.stringify([d.product_id, d.vintage, d.format_ml, d.color]), d)
  }
  return [...unique.values()]
}

export function getReceipts(householdId: string) {
  return libraryRpc<Receipt[]>("library_deposit_receipts", { p_household_id: householdId })
}
export function setAside(householdId: string, receipt: Receipt, aside: boolean) {
  return libraryRpc<Receipt>("set_library_deposit_aside", {
    p_household_id: householdId, p_receipt_id: receipt.id, p_aside: aside,
  })
}

export async function prepareDocument(file: File, scope: string, correctionOf?: string): Promise<PendingDocument> {
  let document: unknown = null
  if (file.size <= 8 * 1024 * 1024) {
    try {
      const parsed = JSON.parse((await file.text()).replace(/^\uFEFF/, ""))
      if (isLibraryDocument(parsed)) document = parsed
    } catch { /* An unreadable file gets a private rejection, never its raw bytes. */ }
  }
  return { id: crypto.randomUUID(), filename: file.name, scope, document, correctionOf, queuedAt: Date.now() }
}

export async function sendDocument(householdId: string, item: PendingDocument) {
  const args = { p_household_id: householdId, p_filename: item.filename, p_document: item.document }
  // A null document has no content fingerprint. Keep the same attempt and
  // correction target across a lost response, navigation or offline replay.
  const receipt = item.document === null || item.correctionOf
    ? await libraryRpc<Receipt>("submit_library_attempt", {
        ...args, p_attempt_id: item.id, p_correction_of: item.correctionOf ?? null,
      })
    : await libraryRpc<Receipt>("deposit_library_document", args)
  if (!receipt?.id || !receipt.status) throw new Error("Missing deposit receipt")
  return receipt
}
