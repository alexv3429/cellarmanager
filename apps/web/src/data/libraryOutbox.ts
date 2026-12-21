// Only schema-checked research drafts go in this queue. Never queue cellar
// imports, credentials or unsupported raw data. Supabase owns the receipts.
export type PendingDocument = {
  id: string
  scope: string
  filename: string
  document: unknown
  /** Private receipt selected by the depositor, never derived from a filename. */
  correctionOf?: string
  queuedAt?: number
}

const name = "cellarmanager-library-outbox"
async function transaction<T>(mode: IDBTransactionMode, action: (store: IDBObjectStore) => IDBRequest<T>): Promise<T> {
  const db = await new Promise<IDBDatabase>((resolve, reject) => {
    const opening = indexedDB.open(name, 1)
    opening.onupgradeneeded = () => {
      opening.result.createObjectStore("upload", { keyPath: "id" }).createIndex("scope", "scope")
    }
    opening.onerror = () => reject(opening.error)
    opening.onsuccess = () => resolve(opening.result)
  })
  try {
    return await new Promise<T>((resolve, reject) => {
      const tx = db.transaction("upload", mode)
      const result = action(tx.objectStore("upload"))
      tx.oncomplete = () => resolve(result.result)
      tx.onabort = () => reject(tx.error)
    })
  } finally { db.close() }
}

export async function pendingDocuments(scope: string): Promise<PendingDocument[]> {
  const rows: PendingDocument[] = await transaction("readonly", store => store.index("scope").getAll(scope))
  return rows.sort((a, b) => (a.queuedAt ?? 0) - (b.queuedAt ?? 0))
}
export const acknowledgeDocument = (id: string) => transaction("readwrite", store => store.delete(id))
export async function clearPendingDocuments() {
  if (typeof indexedDB !== "undefined") await transaction("readwrite", store => store.clear())
}
export async function enqueueDocuments(items: PendingDocument[]) {
  if (items.length) await transaction("readwrite", store => {
    for (const item of items) store.put(item)
    return store.count()
  })
}
