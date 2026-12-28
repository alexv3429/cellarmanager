import type { WineTraits } from "./wineAppearance"

export interface LibraryWine {
  product_id: string
  producer_id: string
  producer: string
  cuvee: string
  color: string | null
  appellation: string | null
  area: string | null
  classification: string | null
  vintage: number | null
  format_ml: number | null
  format_constraint_ml?: number | null
  status: "produced" | "not_produced" | "unknown" | "non_vintage"
  version: string
  traits: WineTraits
  /** Values applicable to this cuvée and year without evidence from a particular bottle size. */
  base?: Pick<LibraryWine, "producer" | "cuvee" | "classification" | "status" | "color" | "traits"> & { format_ml?: null }
}
export interface LibraryFact {
  kind: string
  text: string
  sources: { title: string; url: string }[]
}
export interface DirectoryPage {
  items: LibraryWine[]
  places: LibraryFact[]
  complete: boolean
  version: string
}
export interface LibraryLink {
  status: "linked" | "absent" | "deferred" | "unavailable"
  product: LibraryWine | null
  facts: LibraryFact[]
  token: string
  traits: WineTraits
}

let client: Promise<typeof import("./supabase")> | undefined

export async function libraryRpc<T>(name: string, args: Record<string, unknown>): Promise<T> {
  client ??= import("./supabase").catch(error => { client = undefined; throw error })
  const { supabase } = await client
  const { data, error } = await supabase.rpc(name, args)
  if (error || data == null) throw new Error("Library unavailable", { cause: error })
  return data as T
}

export async function searchLibrary(householdId: string, query: string, vintage?: number | null,
  offset = 0, version?: string): Promise<DirectoryPage> {
  const page = await libraryRpc<DirectoryPage>("search_library_directory", {
    p_household_id: householdId, p_query: query.trim(), p_vintage: vintage ?? null,
    p_offset: offset, p_version: version ?? null,
  })
  if (!Array.isArray(page.items) || !Array.isArray(page.places) || typeof page.complete !== "boolean" ||
    !page.version || (version && page.version !== version) || (!page.complete && !page.items.length) ||
    page.items.some(item => !item.product_id || !item.producer_id || !item.version || !item.cuvee || !item.producer)) {
    throw new Error("Incomplete directory response")
  }
  return page
}

export async function readLibraryLink(wineId: string) {
  const link = await libraryRpc<LibraryLink>("get_library_link", { p_wine_id: wineId })
  if (!link.token || !["linked", "absent", "deferred", "unavailable"].includes(link.status) ||
    (link.status === "linked" && !link.product?.product_id) || !Array.isArray(link.facts)) {
    throw new Error("Incomplete link response")
  }
  return link
}

export function changeLibraryLink(wineId: string, token: string, item: LibraryWine | null) {
  return libraryRpc<LibraryLink>("set_library_link", { p_wine_id: wineId,
    p_action: item ? "link" : "detach", p_product_id: item?.product_id ?? null,
    p_variant: item ? { vintage: item.vintage, color: item.color, format_ml: item.format_ml, status: item.status } : null,
    p_version: item?.version ?? null, p_expected: token, p_non_vintage: item?.status === "non_vintage" })
}
