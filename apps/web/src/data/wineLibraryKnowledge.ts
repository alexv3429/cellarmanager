import { getCommonSubjectFacts, getPublishedCommonSubjectFacts, getSharedEditorialSubjectFacts, type CommonFact } from "./commonLibraryFacts"
import { getCommonLibrarySubject, searchCommonLibrary, type CommonPage, type CommonSubjectKind } from "./commonLibrary"
import { exportFullProfileExchange, getReviewedProfileMappings, listFullProfileExchanges } from "./drinkingWindowProfileExchange"
import { getWineMaturity } from "./wineMaturity"
import { getHouseholdProducerSources } from "./householdProducerPreferences"
import type { WineCatalogEntry } from "./wineCatalog"

export type KnowledgeScope = "region" | "appellation" | "producer" | "product" | "release"
export interface WineKnowledgeItem {
  scope: KnowledgeScope
  category: string
  text: string
  language: string | null
  published: boolean
  reviewed: boolean
  editorialShared?: boolean
  provisionalIdentity?: boolean
  window?: { firstTrialYear: number; bestStartYear: number; bestEndYear: number }
  service?: { temperatureMinC: number; temperatureMaxC: number; aerationMinMinutes: number | null; aerationMaxMinutes: number | null }
  dishKey?: string
  sources: { name: string; url: string | null }[]
}

type Subject = { kind: CommonSubjectKind; id: string; name: string }
type RecordValue = Record<string, unknown>
const object = (value: unknown): RecordValue => value && typeof value === "object" && !Array.isArray(value) ? value as RecordValue : {}
const records = (value: unknown): RecordValue[] => Array.isArray(value) ? value.map(object) : []
const valueText = (value: unknown): string => typeof value === "string" ? value.trim() : ""
const normalized = (value: string): string => value.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase().replace(/[^\p{L}\p{N}]+/gu, " ").trim()

function safeUrl(value: unknown): string | null {
  try { const url = new URL(valueText(value)); return url.protocol === "https:" ? url.href : null } catch { return null }
}

function sourcePointers(document: RecordValue, ids: unknown): WineKnowledgeItem["sources"] {
  if (!Array.isArray(ids)) return []
  const wanted = new Set(ids.filter((id): id is string => typeof id === "string"))
  return records(document.sources).filter((source) => wanted.has(valueText(source.id))).map((source) => ({
    name: valueText(source.title) || valueText(source.name) || valueText(source.id), url: safeUrl(source.url),
  })).filter((source) => source.name)
}

function factItems(subject: Subject, fact: CommonFact, wine: WineCatalogEntry): WineKnowledgeItem[] {
  if (fact.status === "rejected" || (fact.color && normalized(fact.color) !== normalized(wine.color))) return []
  if ((fact.firstVintage !== null || fact.lastVintage !== null) && (wine.vintage === null ||
      (fact.firstVintage !== null && wine.vintage < fact.firstVintage) ||
      (fact.lastVintage !== null && wine.vintage > fact.lastVintage))) return []
  if (subject.kind === "package") return []
  return fact.values.map((value) => ({ scope: subject.kind as KnowledgeScope, category: value.label,
    text: value.value, language: fact.language ?? null, published: fact.published, reviewed: fact.status === "reviewed", editorialShared: fact.status === "editorial",
    sources: fact.sources.map((source) => ({ name: source.name, url: safeUrl(source.url) })) }))
}

// A page boundary is not the end of the inventory. Keep the entries already
// read after an interruption, but do not infer uniqueness from a partial set.
async function readPages<T extends { id: string }>(read: (offset: number) => Promise<CommonPage<T>>): Promise<CommonPage<T>> {
  const items: T[] = []
  const seen = new Set<string>()
  for (;;) {
    let page: CommonPage<T>
    try { page = await read(items.length) } catch { return { items, hasMore: true } }
    if (!Array.isArray(page?.items) || typeof page.hasMore !== "boolean" ||
      (!page.items.length && (page.hasMore || items.length > 0))) return { items, hasMore: true }
    for (const item of page.items) {
      if (seen.has(item.id)) return { items, hasMore: true }
      seen.add(item.id)
      items.push(item)
    }
    if (!page.hasMore) return { items, hasMore: false }
  }
}

async function uniquePlace(kind: "region" | "appellation", query: string | null, parentId: string | null): Promise<Subject | null> {
  if (!query) return null
  const page = await readPages((offset) => searchCommonLibrary(kind, query, parentId, offset))
  if (page.hasMore) throw new Error("Incomplete place search")
  const matches = page.items.filter((item) => normalized(item.name) === normalized(query))
  return matches.length === 1 ? matches[0] : null
}

function profileItems(document: RecordValue, scope: "region" | "appellation", wine: WineCatalogEntry): WineKnowledgeItem[] {
  const language = valueText(document.language) || null
  const facts: WineKnowledgeItem[] = records(document.facts).flatMap((entry) => {
    // A geographic profile can contain observations with a narrower scope.
    // Do not attribute them to this wine without an explicit match.
    if (entry.vintage != null && entry.vintage !== wine.vintage) return []
    if (entry.color != null && normalized(valueText(entry.color)) !== normalized(wine.color)) return []
    if (["cuvee_id", "product_id", "producer_id", "lieu_dit"].some((key) => entry[key] != null)) return []
    const category = valueText(entry.kind)
    const text = valueText(entry.text)
    if (!text || !["history", "style", "grapes", "terroir", "structure", "vinification", "acidity"].includes(category)) return []
    return [{ scope, category, text, language, published: false, reviewed: false, sources: sourcePointers(document, entry.source_ids) }]
  })
  const placeName = valueText(object(document.place).name)
  const applicable = records(document.ageing_groups).flatMap((group) => {
    if (wine.format_ml !== 750 || !wine.vintage || normalized(valueText(group.color)) !== normalized(wine.color) ||
      !records(group.members).some((member) => member.kind === "place" && normalized(valueText(member.name)) === normalized(placeName))) return []
    return records(group.windows).filter((entry) => entry.vintage === wine.vintage).map((entry) => ({ entry, group }))
  })
  if (applicable.length === 1) {
    const { entry } = applicable[0]
    const first = entry.first_trial_year, start = entry.best_start_year, end = entry.best_end_year
    if (entry.date_origin === "curator_model_estimate_not_source_fact" && typeof first === "number" && typeof start === "number" &&
      typeof end === "number" && [first, start, end].every(Number.isInteger) && first >= (wine.vintage ?? 1800) && first <= start && start <= end && end <= 2200 && valueText(entry.rationale)) {
      facts.push({ scope, category: "drinking-window-candidate", text: valueText(entry.rationale), language, published: false, reviewed: false,
        window: { firstTrialYear: first, bestStartYear: start, bestEndYear: end }, sources: sourcePointers(document, entry.source_ids) })
    }
  }
  return facts
}

function wineSpecificObservation(value: unknown, selected: RecordValue, cuvees: RecordValue[]): string {
  const selectedNames = [selected.name, ...((Array.isArray(selected.aliases) ? selected.aliases : []))]
    .map(valueText).map(normalized).filter(Boolean)
  const otherNames = cuvees.filter((entry) => entry !== selected).flatMap((entry) =>
    [entry.name, ...((Array.isArray(entry.aliases) ? entry.aliases : []))])
    .map(valueText).map(normalized).filter((name) => name.length >= 4 &&
      !selectedNames.some((own) => own === name || own.includes(name)))
  // Profiles sometimes combine several cuvées in one observation. Keep only
  // clauses that do not explicitly name a different cuvée.
  return valueText(value).split(";").map((part) => part.trim()).filter((part) => {
    const text = ` ${normalized(part)} `
    return !otherNames.some((name) => text.includes(` ${name} `))
  }).join(" ; ")
}

function exactDocumentCuvee(document: RecordValue, wine: WineCatalogEntry): string | undefined {
  if (!wine.appellation || !wine.vintage) return undefined
  const matches = records(document.cuvees).filter((entry) => {
    if (normalized(valueText(entry.appellation)) !== normalized(wine.appellation ?? "") ||
        normalized(valueText(entry.color)) !== normalized(wine.color) ||
        (typeof entry.format_constraint_ml === "number" && entry.format_constraint_ml !== wine.format_ml)) return false
    const names = [entry.name, ...(Array.isArray(entry.aliases) ? entry.aliases : [])].map(valueText).map(normalized)
    if (!names.includes(normalized(wine.cuvee))) return false
    const history = records(entry.name_history)
    if (!history.length) return true
    const dated = history.filter((name) => normalized(valueText(name.name)) === normalized(wine.cuvee))
    return dated.length === 1 && (typeof dated[0].from_vintage !== "number" || wine.vintage! >= dated[0].from_vintage) &&
      (typeof dated[0].through_vintage !== "number" || wine.vintage! <= dated[0].through_vintage)
  })
  return matches.length === 1 ? valueText(matches[0].id) || undefined : undefined
}

function producerProfileItems(document: RecordValue, mappedCuvee: string | undefined, wine: WineCatalogEntry, provisional = false): WineKnowledgeItem[] {
  const language = valueText(document.language) || null
  const producer = object(document.producer)
  const items: WineKnowledgeItem[] = []
  const add = (scope: KnowledgeScope, category: string, value: unknown, ids: unknown) => {
    const text = valueText(value)
    if (text) items.push({ scope, category, text, language, published: false, reviewed: false,
      ...(provisional && scope !== "producer" ? { provisionalIdentity: true } : {}), sources: sourcePointers(document, ids) })
  }
  add("producer", "style", producer.general_style, producer.source_ids)
  const allCuvees = records(document.cuvees)
  const cuvees = allCuvees.filter((entry) => valueText(entry.id) === mappedCuvee)
  if (cuvees.length !== 1) return items
  const cuvee = cuvees[0]
  if ((cuvee.color && normalized(valueText(cuvee.color)) !== normalized(wine.color)) ||
      (typeof cuvee.format_constraint_ml === "number" && cuvee.format_constraint_ml !== wine.format_ml)) return items
  // A reviewed product mapping is necessary; never infer a cuvée from a fuzzy name.
  add("product", "style", cuvee.style_summary, cuvee.source_ids)
  add("product", "terroir", cuvee.site_description, cuvee.source_ids)
  add("product", "grapes", cuvee.grape, cuvee.source_ids)
  if (!provisional) for (const pairing of records(document.pairing_profiles)) {
    if (pairing.cuvee_id !== mappedCuvee || pairing.scope !== "general_cuvee_not_release" ||
        pairing.hypothesis_basis !== "structural_inference_not_directly_tasted") continue
    const service = object(pairing.service)
    const temp = Array.isArray(service.temperature_c) ? service.temperature_c : []
    const aeration = Array.isArray(service.young_aeration_minutes) ? service.young_aeration_minutes : []
    if (temp.length === 2 && temp.every((value) => typeof value === "number" && Number.isFinite(value) && value >= 0 && value <= 40) && temp[0] <= temp[1]) {
      const validAeration = aeration.length === 2 && aeration.every((value) => typeof value === "number" && Number.isInteger(value) && value >= 0 && value <= 1440) && aeration[0] <= aeration[1]
      items.push({ scope: "product", category: "editorial-service", text: `${temp[0]}–${temp[1]} °C`, language, published: false, reviewed: false,
        service: { temperatureMinC: temp[0], temperatureMaxC: temp[1], aerationMinMinutes: validAeration ? aeration[0] : null,
          aerationMaxMinutes: validAeration ? aeration[1] : null }, sources: sourcePointers(document, pairing.source_ids) })
    }
    for (const match of records(pairing.pairings)) {
      if (match.evidence_basis !== "structural_inference_not_directly_tasted" || !/^[a-z][a-z0-9_]{1,60}$/.test(valueText(match.dish_key)) || !valueText(match.rationale)) continue
      items.push({ scope: "product", category: "editorial-pairing", text: valueText(match.rationale), language, published: false, reviewed: false,
        dishKey: valueText(match.dish_key), sources: sourcePointers(document, match.source_ids) })
    }
  }
  if (!provisional) for (const calibration of records(document.exact_release_calibrations)) {
    const proposal = object(calibration.proposal)
    const existence = object(calibration.release_existence)
    const first = proposal.first_trial_year, start = proposal.best_start_year, end = proposal.best_end_year
    if (calibration.cuvee_id !== mappedCuvee || calibration.vintage !== wine.vintage || calibration.format_ml !== wine.format_ml ||
        proposal.date_origin !== "curator_model_estimate_not_source_fact" ||
        valueText(existence.status) !== "confirmed_by_named_vintage_source" ||
        typeof first !== "number" || typeof start !== "number" || typeof end !== "number" ||
        ![first, start, end].every(Number.isInteger) || first < (wine.vintage ?? 1800) || first > start || start > end || end > 2200) continue
    const rationale = valueText(proposal.rationale)
    if (!rationale) continue
    items.push({ scope: "release", category: "drinking-window-candidate", text: rationale, language, published: false, reviewed: false,
      window: { firstTrialYear: first, bestStartYear: start, bestEndYear: end },
      sources: sourcePointers(document, proposal.supporting_source_ids) })
  }
  for (const effect of records(document.vintage_effects)) {
    if (!Number.isInteger(wine.vintage) || effect.vintage !== wine.vintage || normalized(valueText(effect.color)) !== normalized(wine.color) ||
        !Array.isArray(effect.applies_to_cuvee_ids) || !effect.applies_to_cuvee_ids.includes(mappedCuvee)) continue
    add("release", "vintage", wineSpecificObservation(effect.producer_specific_observation, cuvee, allCuvees), effect.source_ids)
  }
  return items
}

function uniqueKnowledge(items: WineKnowledgeItem[]): WineKnowledgeItem[] {
  const unique = new Map<string, WineKnowledgeItem>()
  for (const item of items) {
    const key = `${item.scope}|${item.category}|${item.dishKey ?? ""}|${normalized(item.text)}|${item.service ? JSON.stringify(item.service) : ""}|${item.window ? `${item.window.firstTrialYear}-${item.window.bestStartYear}-${item.window.bestEndYear}` : ""}`
    const old = unique.get(key)
    if (!old || (!old.published && item.published)) unique.set(key, item)
    else if (!old.published && !item.published) {
      const sources = new Map([...old.sources, ...item.sources].map((source) => [`${source.name}|${source.url}`, source]))
      unique.set(key, { ...old, reviewed: old.reviewed || item.reviewed, editorialShared: old.editorialShared || item.editorialShared, sources: [...sources.values()] })
    }
  }
  return [...unique.values()]
}

/** Read only: private drafts are requested only for a curator. */
export async function getWineLibraryKnowledge(wine: WineCatalogEntry, canCurate: boolean, canManageCellar = false): Promise<{ items: WineKnowledgeItem[]; partial: boolean }> {
  let partial = false
  const attempt = async <T>(request: Promise<T>, fallback: T): Promise<T> => {
    try { return await request } catch { partial = true; return fallback }
  }
  const maturity = await attempt(getWineMaturity(wine.id), null)
  const context = maturity?.producerRules?.context
  const subjects: Subject[] = []
  const add = (kind: CommonSubjectKind, id: string | null | undefined, name: string | null | undefined) => {
    if (id) subjects.push({ kind, id, name: name ?? "" })
  }
  add("region", context?.regionId, context?.regionName)
  add("appellation", context?.appellationId, context?.appellationName)
  add("producer", context?.producerId, context?.producerName)
  add("product", context?.productId, context?.productName)
  if (!context?.regionId || !context?.producerId || (!context?.appellationId && !!wine.appellation) ||
      (!context?.productId && !!wine.cuvee) || (wine.vintage !== null && wine.wine_reference_type !== "release")) {
    const identity = await attempt((async () => {
      const { supabase } = await import("./supabase")
      const result = await supabase.rpc("get_wine_editorial_identity", { p_wine_id: wine.id })
      if (result.error) throw new Error(result.error.message)
      const identity = object(result.data)
      if (["producer_id", "product_id", "release_id", "region_id", "appellation_id"].some((key) =>
        !(key in identity) || (identity[key] !== null && !valueText(identity[key])))) {
        throw new Error("Incomplete wine identity")
      }
      return identity
    })(), {})
    for (const [kind, field] of [["region", "region"], ["appellation", "appellation"], ["producer", "producer"], ["product", "product"]] as const) {
      if (!subjects.some((item) => item.kind === kind)) add(kind, valueText(identity[`${field}_id`]), valueText(identity[`${field}_name`]))
    }
    if (!subjects.some((item) => item.kind === "release")) add("release", valueText(identity.release_id), String(wine.vintage ?? ""))
  }
  if (wine.wine_reference_type === "release" && context?.productId && wine.wine_reference_id) add("release", wine.wine_reference_id, String(wine.vintage ?? ""))

  // The maturity resolver requires a complete identity. A linked product can
  // still be described independently when a place or vintage is missing.
  if (canCurate && !context?.producerId && wine.wine_reference_id &&
      (wine.wine_reference_type === "product" || wine.wine_reference_type === "release")) {
    const linked = await attempt(getCommonLibrarySubject(wine.wine_reference_type, wine.wine_reference_id), null)
    const productId = wine.wine_reference_type === "product" ? linked?.subject.id : linked?.subject.parentId
    const product = productId ? await attempt(getCommonLibrarySubject("product", productId), null) : null
    const producer = product?.subject.parentId ? await attempt(getCommonLibrarySubject("producer", product.subject.parentId), null) : null
    if (product && producer) {
      add("producer", producer.subject.id, producer.subject.name)
      add("product", product.subject.id, product.subject.name)
    }
  }
  if (canCurate && canManageCellar && !subjects.some((item) => item.kind === "producer")) {
    const sources = await attempt(getHouseholdProducerSources(wine.household_id), [])
    const matches = sources.filter((source) => normalized(source.sourceText) === normalized(wine.producer) && source.producerId)
    if (matches.length === 1) add("producer", matches[0].producerId, matches[0].canonicalName)
  }

  // For a curator, an unlinked wine can still use uniquely identified place context.
  if (canCurate && !subjects.some((item) => item.kind === "region")) {
    const region = await attempt(uniquePlace("region", wine.area, null), null)
    if (region) subjects.push(region)
  }
  if (canCurate && !subjects.some((item) => item.kind === "appellation")) {
    const region = subjects.find((item) => item.kind === "region")
    if (region) { const appellation = await attempt(uniquePlace("appellation", wine.appellation, region.id), null); if (appellation) subjects.push(appellation) }
  }

  // The curator reader can also return published rows whose rights have since
  // expired. Only the public reader determines what may be called published.
  const fetchFacts = async (reader: typeof getPublishedCommonSubjectFacts) => {
    const pages = await Promise.all(subjects.map(({ kind, id }) =>
      readPages((offset) => reader(kind, id, offset))))
    if (pages.some((page) => page.hasMore)) partial = true
    return pages
  }
  const [pages, editorialPages] = await Promise.all([
    fetchFacts(getPublishedCommonSubjectFacts), fetchFacts(getSharedEditorialSubjectFacts),
  ])
  const items = pages.flatMap((page, index) => page.items.flatMap((fact) => factItems(subjects[index], fact, wine)))
  items.push(...editorialPages.flatMap((page, index) => page.items.flatMap((fact) => factItems(subjects[index], fact, wine))))
  if (!canCurate) return { items: uniqueKnowledge(items), partial }

  const draftPages = await fetchFacts(getCommonSubjectFacts)
  items.push(...draftPages.flatMap((page, index) => page.items.filter((fact) => !fact.published)
    .flatMap((fact) => factItems(subjects[index], fact, wine))))

  const profiles = await attempt(listFullProfileExchanges(), [])
  const placeSubjects = subjects.filter((item) => item.kind === "region" || item.kind === "appellation")
  const placeProfiles = profiles.filter((profile) => placeSubjects.some((subject) => subject.kind === profile.kind &&
    normalized(subject.name) === normalized(profile.name)))
  const regionSubject = subjects.find((item) => item.kind === "region")
  const appellationSubject = subjects.find((item) => item.kind === "appellation")
  const [verifiedRegion, verifiedAppellation] = await Promise.all([
    attempt(uniquePlace("region", regionSubject?.name ?? null, null), null),
    regionSubject ? attempt(uniquePlace("appellation", appellationSubject?.name ?? null, regionSubject.id), null) : Promise.resolve(null),
  ])
  const producer = subjects.find((item) => item.kind === "producer")
  const product = subjects.find((item) => item.kind === "product")
  // The persisted mapping, not a spelling heuristic, is the source of truth.
  const producerProfiles = producer ? profiles.filter((profile) => profile.kind === "producer") : []
  const documents = await Promise.all(placeProfiles.map((profile) => attempt((async () => {
    const doc = await exportFullProfileExchange(profile.id)
    const place = object(doc.place)
    const region = subjects.find((item) => item.kind === "region")
    const subject = placeSubjects.find((item) => item.kind === profile.kind)
    if (!subject || (profile.kind === "region" ? verifiedRegion?.id !== subject.id : verifiedAppellation?.id !== subject.id)) return []
    // The parent must agree; the same appellation name may exist elsewhere.
    if (profile.kind === "appellation" && (!region || normalized(valueText(place.region)) !== normalized(region.name))) return []
    if (normalized(valueText(place.name)) !== normalized(profile.name)) return []
    return profileItems(doc, profile.kind as "region" | "appellation", wine)
  })(), [])))
  const producerDocuments = await Promise.all(producerProfiles.map((profile) => attempt((async () => {
    const mapping = await getReviewedProfileMappings(profile)
    if (!producer || mapping.producer_id !== producer.id) return []
    const mapped = Object.entries(mapping.cuvees ?? {}).filter(([, id]) => id === product?.id)
    const doc = await exportFullProfileExchange(profile.id)
    const inferred = !product ? exactDocumentCuvee(doc, wine) : undefined
    return producerProfileItems(doc, mapped.length === 1 ? mapped[0][0] : inferred, wine, Boolean(inferred))
  })(), [])))
  return { items: uniqueKnowledge([...items, ...documents.flat(), ...producerDocuments.flat()]), partial }
}
