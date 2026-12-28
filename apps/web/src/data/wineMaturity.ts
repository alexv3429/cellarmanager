import type { LocationStoragePurpose } from "./cellarSetup"
import { parseEditorialInformation, type EditorialInformation } from "./drinkingWindowEditorialText"

export type MaturityState =
  | "hold"
  | "assess"
  | "ready"
  | "priority"
  | "assess-now"

export type MaturityVerdict =
  | "useful"
  | "questionable"
  | "wrong"

export type MaturityAssessmentReason =
  | "wine-not-found"
  | "missing-vintage"
  | "appellation-color-conflict"
  | "unsupported-place-profile"

export interface MaturityOverviewItem {
  offlineAllowed?: boolean
  wineIdentity?: unknown
  wineEditToken?: string
  asOfDate?: string
  asOfYear?: number
  decisionVersion?: string
  windowConflict?: boolean
  windowOpinions?: WindowOpinion[]
  optimumOnly?: boolean
  otherFormats?: boolean
  assessmentReason: MaturityAssessmentReason | null
  bestEndYear: number | null
  bestStartYear: number | null
  calculatedAt: string | null
  confidence: number | null
  confidenceLabel: string | null
  demandStatus: string | null
  drinkByYear: number | null
  feedbackVerdict: MaturityVerdict | null
  firstTrialYear: number | null
  headline: string | null
  isOverride: boolean
  isPersonalized: boolean
  moveMessage: string | null
  moveNeeded: boolean
  personalYearShift: number
  profileLayers: string[]
  profileInventory?: Record<"vintage" | "producer" | "cuvee", "known" | "absent" | "unknown">
  profileWarnings: string[]
  projectionId: string | null
  specificity: string | null
  state: MaturityState | null
  stateLabel: string | null
  storagePurpose: string | null
  urgency: string | null
  urgencyScore: number
  wineId: string
  effectiveSource?: DrinkingWindowSource
}

export interface WindowOpinion {
  claimId: string
  version: string
  vintage: number
  formatMl: number
  firstTrialYear: number | null
  bestStartYear: number
  bestEndYear: number
  sources: { title: string; url?: string }[]
}

export type DrinkingWindowSource =
  | "manual"
  | "cellar_producer"
  | "reviewed_reference"
  | "editorial_estimate"
  | "model_estimate"
  | "unavailable"

export interface WineMaturityReference {
  bestEndYear: number
  bestStartYear: number
  firstTrialYear: number
  matchedScope: string
  rationale: string
  editorial?: EditorialInformation | null
  evidenceLinkCount?: number
  sourceRecordCount?: number
  referenceRowId: string
  versionNumber: number
  personalYearShift?: number
  effectiveBestEndYear?: number
  effectiveBestStartYear?: number
  effectiveFirstTrialYear?: number
}

export interface WineEditorialWindow {
  firstTrialYear: number
  bestStartYear: number
  bestEndYear: number
  matchedScope: string
  referenceRowId: string
  personalYearShift: number
  effectiveFirstTrialYear: number
  effectiveBestStartYear: number
  effectiveBestEndYear: number
  largeModelDifference: boolean
  sourceProfiles: { name: string; documentSha256Prefix: string }[]
}

export type HouseholdProducerWindowScope =
  | "product"
  | "producer_appellation"
  | "producer_region"

export interface HouseholdProducerWindowRule {
  id: string
  scope: HouseholdProducerWindowScope
  firstTrialYear: number
  bestStartYear: number
  bestEndYear: number
  note: string
  updatedAt: string
}

export interface HouseholdProducerWindowRules {
  status: string
  context: {
    producerId?: string | null
    productId?: string | null
    appellationId?: string | null
    regionId?: string | null
    producerName?: string
    productName?: string | null
    appellationName?: string | null
    regionName?: string
    vintageYear?: number
  }
  applicable: HouseholdProducerWindowRule[]
  selected: HouseholdProducerWindowRule | null
}

export interface MaturityRecommendation {
  asOfYear: number
  bestEndYear: number
  bestStartYear: number
  confidenceLabel: string
  contributions: MaturityContribution[]
  drinkByYear: number
  firstTrialYear: number
  headline: string
  message: string
  reasons: string[]
  state: MaturityState
  stateLabel: string
  urgency: string
  urgencyScore: number
  warnings: string[]
}

export interface MaturityContribution {
  label: string
  layer: string
  profileId: string | null
  rationale: string
}

export interface StorageRecommendation {
  agingBottles: number
  message: string
  move: {
    message: string
    needed: boolean
    possible: boolean
    quantity: number
    toPurpose: string | null
  }
  purpose: string
  serviceBottles: number
  totalBottles: number
}

export interface WineMaturityProjection {
  calculatedAt: string
  confidence: number
  id: string
  maturity: MaturityRecommendation
  method: string
  specificity: string
  storage: StorageRecommendation | null
  validUntil: string | null
}

export interface WineMaturityOverride {
  bestEndYear: number
  bestStartYear: number
  drinkByYear: number | null
  firstTrialYear: number
  note: string | null
  storagePurpose: LocationStoragePurpose | null
  updatedAt: string
}

export interface WineMaturityFeedback {
  note: string | null
  updatedAt: string
  verdict: MaturityVerdict
}

export interface MemberMaturityCalibration {
  updatedAt: string
  yearShift: number
}

export interface WineMaturityCalibration extends MemberMaturityCalibration {
  active: boolean
  maturity: MaturityRecommendation | null
}

export interface WineMaturity {
  wineIdentityToken?: string
  wineEditToken?: string
  wineIdentity?: unknown
  effectiveMaturity?: MaturityOverviewItem
  assessmentReason: MaturityAssessmentReason | null
  calibration: WineMaturityCalibration | null
  demandStatus: string | null
  feedback: WineMaturityFeedback | null
  override: WineMaturityOverride | null
  projection: WineMaturityProjection | null
  wineId: string
  effectiveSource?: DrinkingWindowSource
  reference?: WineMaturityReference | null
  editorialReference?: WineEditorialWindow | null
  effectiveStorage?: StorageRecommendation | null
  referenceStatus?: { reason: string; status: string } | null
  producerRules?: HouseholdProducerWindowRules | null
}

interface RpcClient {
  rpc: (
    functionName: string,
    parameters: Record<string, unknown>,
  ) => PromiseLike<{
    data: unknown
    error: { message: string } | null
  }>
}

async function defaultClient(): Promise<RpcClient> {
  const { supabase } = await import("./supabase")
  return supabase
}

function record(value: unknown, field: string): Record<string, unknown> {
  if (typeof value !== "object" || value === null || Array.isArray(value)) {
    throw new Error(`Invalid maturity response: ${field}`)
  }

  return value as Record<string, unknown>
}

function text(value: unknown, field: string): string {
  if (typeof value !== "string" || value.length === 0) {
    throw new Error(`Invalid maturity response: ${field}`)
  }

  return value
}

function optionalText(value: unknown, field: string): string | null {
  return value === null ? null : text(value, field)
}

function number(value: unknown, field: string): number {
  if (typeof value !== "number" || !Number.isFinite(value)) {
    throw new Error(`Invalid maturity response: ${field}`)
  }

  return value
}

function integer(value: unknown, field: string): number {
  const parsed = number(value, field)

  if (!Number.isInteger(parsed)) {
    throw new Error(`Invalid maturity response: ${field}`)
  }

  return parsed
}

function optionalInteger(value: unknown, field: string): number | null {
  return value === null ? null : integer(value, field)
}

function boolean(value: unknown, field: string): boolean {
  if (typeof value !== "boolean") {
    throw new Error(`Invalid maturity response: ${field}`)
  }

  return value
}

function maturityState(value: unknown): MaturityState {
  if (
    value !== "hold" &&
    value !== "assess" &&
    value !== "ready" &&
    value !== "priority" &&
    value !== "assess-now"
  ) {
    throw new Error("Invalid maturity response: state")
  }

  return value
}

function optionalMaturityState(value: unknown): MaturityState | null {
  return value === null ? null : maturityState(value)
}

function verdict(value: unknown): MaturityVerdict {
  if (
    value !== "useful" &&
    value !== "questionable" &&
    value !== "wrong"
  ) {
    throw new Error("Invalid maturity response: verdict")
  }

  return value
}

function optionalVerdict(value: unknown): MaturityVerdict | null {
  return value === null ? null : verdict(value)
}

function parseDrinkingWindowSource(value: unknown): DrinkingWindowSource {
  if (
    value !== "manual" &&
    value !== "cellar_producer" &&
    value !== "reviewed_reference" &&
    value !== "editorial_estimate" &&
    value !== "model_estimate" &&
    value !== "unavailable"
  ) {
    throw new Error("Invalid maturity response: effective source")
  }
  return value
}

function parseHouseholdProducerWindowRule(value: unknown): HouseholdProducerWindowRule {
  const item = record(value, "cellar producer rule")
  const scope = item.scope
  if (scope !== "product" && scope !== "producer_appellation" && scope !== "producer_region") {
    throw new Error("Invalid maturity response: producer rule scope")
  }
  return {
    id: text(item.id, "producer rule ID"),
    scope,
    firstTrialYear: integer(item.first_trial_year, "producer rule first year"),
    bestStartYear: integer(item.best_start_year, "producer rule best start"),
    bestEndYear: integer(item.best_end_year, "producer rule best end"),
    note: text(item.note, "producer rule note"),
    updatedAt: text(item.updated_at, "producer rule updated time"),
  }
}

function parseHouseholdProducerWindowRules(value: unknown): HouseholdProducerWindowRules | null {
  if (value === null || value === undefined) return null
  const item = record(value, "cellar producer rules")
  const rawContext = record(item.context, "producer rule context")
  if (!Array.isArray(item.applicable)) {
    throw new Error("Invalid maturity response: applicable producer rules")
  }
  return {
    status: text(item.status, "producer rule status"),
    context: {
      ...(rawContext.producer_id === undefined ? {} : { producerId: optionalText(rawContext.producer_id, "producer id") }),
      ...(rawContext.product_id === undefined ? {} : { productId: optionalText(rawContext.product_id, "product id") }),
      ...(rawContext.appellation_id === undefined ? {} : { appellationId: optionalText(rawContext.appellation_id, "appellation id") }),
      ...(rawContext.region_id === undefined ? {} : { regionId: optionalText(rawContext.region_id, "region id") }),
      producerName: rawContext.producer_name === undefined ? undefined : text(rawContext.producer_name, "producer name"),
      productName: rawContext.product_name === undefined ? undefined : optionalText(rawContext.product_name, "product name"),
      appellationName: rawContext.appellation_name === undefined ? undefined : optionalText(rawContext.appellation_name, "appellation name"),
      regionName: rawContext.region_name === undefined ? undefined : text(rawContext.region_name, "region name"),
      vintageYear: rawContext.vintage_year === undefined ? undefined : integer(rawContext.vintage_year, "vintage year"),
    },
    applicable: item.applicable.map(parseHouseholdProducerWindowRule),
    selected: item.selected === null ? null : parseHouseholdProducerWindowRule(item.selected),
  }
}

function assessmentReason(value: unknown): MaturityAssessmentReason {
  if (
    value !== "wine-not-found" &&
    value !== "missing-vintage" &&
    value !== "appellation-color-conflict" &&
    value !== "unsupported-place-profile"
  ) {
    throw new Error("Invalid maturity response: assessment reason")
  }

  return value
}

function optionalAssessmentReason(
  value: unknown,
): MaturityAssessmentReason | null {
  return value === null ? null : assessmentReason(value)
}

export function maturityAssessmentReasonLabel(
  reason: MaturityAssessmentReason,
): string {
  switch (reason) {
    case "missing-vintage":
      return "Needs a vintage"
    case "appellation-color-conflict":
      return "Check appellation or color"
    case "unsupported-place-profile":
      return "Profile not available"
    case "wine-not-found":
      return "Wine unavailable"
  }
}

export function maturityAssessmentReasonMessage(
  reason: MaturityAssessmentReason,
): string {
  switch (reason) {
    case "missing-vintage":
      return "Not assessed: this wine needs a vintage or another safe date anchor before a calendar window can be calculated."
    case "appellation-color-conflict":
      return "Not assessed: the stored color does not match the reviewed profile for this appellation. Check the wine details before retrying."
    case "unsupported-place-profile":
      return "Not assessed: the library has no exact reviewed profile for this appellation and color yet. No regional fallback was guessed."
    case "wine-not-found":
      return "Not assessed: the wine was no longer available when calculation ran."
  }
}

export function maturityCalibrationLabel(yearShift: number): string {
  if (yearShift === 0) {
    return "Canonical timing"
  }

  const years = Math.abs(yearShift)
  return `${years} ${years === 1 ? "year" : "years"} ${
    yearShift < 0 ? "younger" : "later"
  }`
}

function stringArray(value: unknown, field: string): string[] {
  if (!Array.isArray(value)) {
    throw new Error(`Invalid maturity response: ${field}`)
  }

  return value.map((item) => text(item, field))
}

function optionalStringArray(value: unknown, field: string): string[] {
  return value === undefined || value === null ? [] : stringArray(value, field)
}

function parseContributions(value: unknown): MaturityContribution[] {
  if (value === undefined) {
    return []
  }
  if (!Array.isArray(value)) {
    throw new Error("Invalid maturity response: contributions")
  }

  return value.map((rawContribution) => {
    const contribution = record(rawContribution, "contribution")

    return {
      label: text(contribution.label, "contribution label"),
      layer: text(contribution.layer, "contribution layer"),
      profileId:
        contribution.profile_id === undefined
          ? null
          : optionalText(contribution.profile_id, "contribution profile ID"),
      rationale: text(contribution.rationale, "contribution rationale"),
    }
  })
}

function parseRecommendation(value: unknown): MaturityRecommendation {
  const item = record(value, "maturity recommendation")

  return {
    asOfYear: integer(item.as_of_year, "as-of year"),
    bestEndYear: integer(item.best_end_year, "best end year"),
    bestStartYear: integer(item.best_start_year, "best start year"),
    confidenceLabel: text(item.confidence_label, "confidence label"),
    contributions: parseContributions(item.contributions),
    drinkByYear: integer(item.drink_by_year, "drink-by year"),
    firstTrialYear: integer(item.first_trial_year, "first trial year"),
    headline: text(item.headline, "headline"),
    message: text(item.message, "message"),
    reasons: stringArray(item.reasons, "reasons"),
    state: maturityState(item.state),
    stateLabel: text(item.state_label, "state label"),
    urgency: text(item.urgency, "urgency"),
    urgencyScore: integer(item.urgency_score, "urgency score"),
    warnings: stringArray(item.warnings, "warnings"),
  }
}

function parseStorage(value: unknown): StorageRecommendation | null {
  if (value === null) {
    return null
  }

  const item = record(value, "storage recommendation")
  const current = record(item.current, "current storage")
  const move = record(item.move, "storage move")

  return {
    agingBottles: integer(current.aging_bottles, "aging bottles"),
    message: text(item.message, "storage message"),
    move: {
      message: text(move.message, "move message"),
      needed: boolean(move.needed, "move needed"),
      possible: boolean(move.possible, "move possible"),
      quantity: integer(move.quantity, "move quantity"),
      toPurpose: optionalText(move.to_purpose, "move purpose"),
    },
    purpose: text(item.purpose, "storage purpose"),
    serviceBottles: integer(current.service_bottles, "service bottles"),
    totalBottles: integer(current.total_bottles, "total bottles"),
  }
}

function parseProjection(value: unknown): WineMaturityProjection | null {
  if (value === null) {
    return null
  }

  const item = record(value, "projection")

  return {
    calculatedAt: text(item.calculated_at, "calculated time"),
    confidence: number(item.confidence, "confidence"),
    id: text(item.id, "projection id"),
    maturity: parseRecommendation(item.maturity),
    method: text(item.method, "method"),
    specificity: text(item.specificity, "specificity"),
    storage: parseStorage(item.storage),
    validUntil: optionalText(item.valid_until, "valid-until time"),
  }
}

function parseStoragePurpose(value: unknown): LocationStoragePurpose | null {
  if (value === null) {
    return null
  }

  if (
    value !== "aging" &&
    value !== "service" &&
    value !== "overflow" &&
    value !== "mixed"
  ) {
    throw new Error("Invalid maturity response: storage purpose")
  }

  return value
}

function decisionDate(value: unknown) {
  const date = text(value, "decision date")
  if (!/^\d{4}-\d{2}-\d{2}$/.test(date) || !Number.isFinite(Date.parse(date)) ||
    new Date(date).toISOString().slice(0, 10) !== date) {
    throw new Error("Invalid maturity response: decision date")
  }
  return date
}

function parseWindowOpinions(value: unknown): WindowOpinion[] {
  if (!Array.isArray(value) || !value.length) throw new Error("Invalid maturity response: opinions")
  return value.map((raw) => {
    const item = record(raw, "opinion")
    const firstTrialYear = optionalInteger(item.first_trial_year, "first trial")
    const bestStartYear = integer(item.best_start_year, "optimum start")
    const bestEndYear = integer(item.best_end_year, "optimum end")
    if (item.kind !== (firstTrialYear === null ? "explicit_optimum" : "estimate") ||
      (firstTrialYear !== null && firstTrialYear > bestStartYear) || bestStartYear > bestEndYear ||
      !Array.isArray(item.sources) || !item.sources.length) {
      throw new Error("Invalid maturity response: incomplete opinion")
    }
    return {
      claimId: text(item.claim_id, "claim ID"), version: text(item.version, "claim version"),
      vintage: integer(item.vintage, "vintage"), formatMl: integer(item.format_ml, "format"),
      firstTrialYear, bestStartYear, bestEndYear,
      sources: item.sources.map((entry) => {
        const source = record(entry, "opinion source")
        return { title: text(source.title ?? source.name, "source title"),
          url: typeof source.url === "string" && source.url.startsWith("https://") ? source.url : undefined }
      }),
    }
  })
}

function checkOpinions(row: MaturityOverviewItem) {
  const opinions = row.windowOpinions
  if (!opinions) {
    if (row.windowConflict || row.optimumOnly) throw new Error("Invalid maturity response: missing opinions")
    return
  }
  const first = opinions.find((opinion) => opinion.firstTrialYear !== null)?.firstTrialYear ?? null
  const { bestStartYear: start, bestEndYear: end, vintage, formatMl } = opinions[0]
  const conflict = opinions.some((opinion) => opinion.bestStartYear !== start || opinion.bestEndYear !== end ||
    (opinion.firstTrialYear !== null && opinion.firstTrialYear !== first))
  const shift = row.personalYearShift
  if (!row.decisionVersion || !row.asOfDate || row.drinkByYear !== null ||
    new Set(opinions.map((o) => o.claimId)).size !== opinions.length ||
    opinions.some((opinion) => opinion.formatMl !== formatMl || opinion.vintage !== vintage) ||
    conflict !== Boolean(row.windowConflict) || (conflict
      ? row.effectiveSource !== "unavailable" || row.state !== null || row.optimumOnly
      : row.effectiveSource !== "editorial_estimate" || Boolean(row.optimumOnly) !== (first === null) ||
        row.firstTrialYear !== (first === null ? null : first + shift) ||
        row.bestStartYear !== start + shift || row.bestEndYear !== end + shift)) {
    throw new Error("Invalid maturity response: inconsistent opinions")
  }
}

function profileInventory(value: unknown): MaturityOverviewItem["profileInventory"] {
  if (value === undefined) return undefined
  const entry = (key: string) => {
    const status = value && typeof value === "object" ? (value as Record<string, unknown>)[key] : null
    return status === "known" || status === "absent" ? status : "unknown"
  }
  return { producer: entry("producer"), cuvee: entry("cuvee"), vintage: entry("vintage") }
}

export function parseMaturityOverview(value: unknown): MaturityOverviewItem[] {
  if (!Array.isArray(value)) {
    throw new Error("Invalid maturity overview response")
  }

  return value.map((rawItem) => {
    const item = record(rawItem, "overview item")
    const dated = item.as_of_date !== undefined || item.as_of_year !== undefined
    const row: MaturityOverviewItem = {
      offlineAllowed: item.offline_allowed === true,
      wineIdentity: item.wine_identity,
      wineEditToken: item.wine_edit_token === undefined ? undefined : text(item.wine_edit_token, "wine edit token"),
      asOfDate: dated ? decisionDate(item.as_of_date) : undefined,
      asOfYear: dated ? integer(item.as_of_year, "decision year") : undefined,
      decisionVersion: item.decision_version === undefined ? undefined : text(item.decision_version, "decision version"),
      windowConflict: item.window_conflict === true,
      optimumOnly: item.optimum_only === true,
      windowOpinions: item.window_opinions === undefined ? undefined : parseWindowOpinions(item.window_opinions),
      otherFormats: item.other_formats === true,
      assessmentReason: optionalAssessmentReason(item.assessment_reason),
      bestEndYear: optionalInteger(item.best_end_year, "best end year"),
      bestStartYear: optionalInteger(item.best_start_year, "best start year"),
      calculatedAt: optionalText(item.calculated_at, "calculated time"),
      confidence:
        item.confidence === null ? null : number(item.confidence, "confidence"),
      confidenceLabel: optionalText(item.confidence_label, "confidence label"),
      demandStatus: optionalText(item.demand_status, "demand status"),
      drinkByYear: optionalInteger(item.drink_by_year, "drink-by year"),
      feedbackVerdict: optionalVerdict(item.feedback_verdict),
      firstTrialYear: optionalInteger(item.first_trial_year, "first trial year"),
      headline: optionalText(item.headline, "headline"),
      isOverride: boolean(item.is_override, "override flag"),
      isPersonalized:
        item.is_personalized === undefined
          ? false
          : boolean(item.is_personalized, "personalized flag"),
      moveMessage: optionalText(item.move_message, "move message"),
      moveNeeded: boolean(item.move_needed, "move-needed flag"),
      personalYearShift:
        item.personal_year_shift === undefined
          ? 0
          : integer(item.personal_year_shift, "personal year shift"),
      profileLayers: optionalStringArray(item.profile_layers, "profile layers"),
      profileInventory: profileInventory(item.profile_inventory),
      profileWarnings: optionalStringArray(
        item.profile_warnings,
        "profile warnings",
      ),
      projectionId: optionalText(item.projection_id, "projection id"),
      specificity:
        item.specificity === undefined
          ? null
          : optionalText(item.specificity, "specificity"),
      state: optionalMaturityState(item.state),
      stateLabel: optionalText(item.state_label, "state label"),
      storagePurpose: optionalText(item.storage_purpose, "storage purpose"),
      urgency: optionalText(item.urgency, "urgency"),
      urgencyScore: integer(item.urgency_score, "urgency score"),
      wineId: text(item.wine_id, "wine id"),
      effectiveSource:
        item.effective_source === undefined
          ? undefined
          : parseDrinkingWindowSource(item.effective_source),
    }
    checkOpinions(row)
    if (row.decisionVersion) {
      const ids = row.windowOpinions?.map((opinion) => opinion.claimId) ?? []
      if (!Array.isArray(item.claim_ids) || item.claim_ids.length !== ids.length ||
        item.claim_ids.some((id, i) => id !== ids[i])) {
        throw new Error("Invalid maturity response: incomplete sources")
      }
    }
    if (dated) {
      const { firstTrialYear: first, bestStartYear: start, bestEndYear: end, asOfYear: year } = row
      if (!year || Number(row.asOfDate?.slice(0, 4)) !== year || row.effectiveSource === undefined ||
        (row.optimumOnly
          ? start === null || end === null || row.state !== (year < start ? null : year <= end ? "ready" : "assess-now")
          : row.state === null
          ? first !== null || start !== null || end !== null
          : first === null || start === null || end === null || first > start || start > end ||
            row.effectiveSource === "unavailable" ||
            row.state !== (year < first ? "hold" : year < start ? "assess" : year <= end ? "ready" : "assess-now"))) {
        throw new Error("Invalid maturity response: inconsistent decision")
      }
    }
    return row
  })
}

export function parseWineMaturity(value: unknown): WineMaturity {
  const item = record(value, "wine maturity")
  const rawCalibration = item.calibration
  const rawOverride = item.override
  const rawFeedback = item.feedback

  let calibration: WineMaturityCalibration | null = null
  if (rawCalibration !== null && rawCalibration !== undefined) {
    const parsed = record(rawCalibration, "calibration")
    calibration = {
      active: boolean(parsed.active, "calibration active flag"),
      maturity:
        parsed.maturity === null
          ? null
          : parseRecommendation(parsed.maturity),
      updatedAt: text(parsed.updated_at, "calibration updated time"),
      yearShift: integer(parsed.year_shift, "calibration year shift"),
    }
  }

  let override: WineMaturityOverride | null = null
  if (rawOverride !== null) {
    const parsed = record(rawOverride, "override")
    override = {
      bestEndYear: integer(parsed.best_end_year, "override best end year"),
      bestStartYear: integer(parsed.best_start_year, "override best start year"),
      drinkByYear: optionalInteger(parsed.drink_by_year, "override drink-by year"),
      firstTrialYear: integer(parsed.first_trial_year, "override first trial year"),
      note: optionalText(parsed.note, "override note"),
      storagePurpose: parseStoragePurpose(parsed.storage_purpose),
      updatedAt: text(parsed.updated_at, "override updated time"),
    }
  }

  let feedback: WineMaturityFeedback | null = null
  if (rawFeedback !== null) {
    const parsed = record(rawFeedback, "feedback")
    feedback = {
      note: optionalText(parsed.note, "feedback note"),
      updatedAt: text(parsed.updated_at, "feedback updated time"),
      verdict: verdict(parsed.verdict),
    }
  }

  const rawReference = item.reference
  let reference: WineMaturityReference | null = null
  if (rawReference !== undefined && rawReference !== null) {
    const parsed = record(rawReference, "reviewed reference")
    reference = {
      bestEndYear: integer(parsed.best_end_year, "reference best end year"),
      bestStartYear: integer(parsed.best_start_year, "reference best start year"),
      firstTrialYear: integer(parsed.first_trial_year, "reference first trial year"),
      matchedScope: text(parsed.matched_scope, "reference scope"),
      rationale: text(parsed.rationale, "reference rationale"),
      ...(parsed.editorial == null ? {} : { editorial: parseEditorialInformation(parsed.editorial) }),
      ...(parsed.evidence_link_count === undefined ? {} : { evidenceLinkCount: integer(parsed.evidence_link_count, "evidence link count") }),
      ...(parsed.source_record_count === undefined ? {} : { sourceRecordCount: integer(parsed.source_record_count, "source record count") }),
      referenceRowId: text(parsed.reference_row_id, "reference row ID"),
      versionNumber: integer(parsed.version_number, "reference version number"),
      personalYearShift: parsed.personal_year_shift === undefined
        ? undefined : integer(parsed.personal_year_shift, "reference personal shift"),
      effectiveFirstTrialYear: parsed.effective_first_trial_year === undefined
        ? undefined : integer(parsed.effective_first_trial_year, "reference effective first year"),
      effectiveBestStartYear: parsed.effective_best_start_year === undefined
        ? undefined : integer(parsed.effective_best_start_year, "reference effective best start"),
      effectiveBestEndYear: parsed.effective_best_end_year === undefined
        ? undefined : integer(parsed.effective_best_end_year, "reference effective best end"),
    }
  }

  let editorialReference: WineEditorialWindow | null = null
  if (item.editorial_reference != null) {
    const parsed = record(item.editorial_reference, "editorial reference")
    editorialReference = {
      firstTrialYear: integer(parsed.first_trial_year, "editorial first year"),
      bestStartYear: integer(parsed.best_start_year, "editorial best start year"),
      bestEndYear: integer(parsed.best_end_year, "editorial best end year"),
      matchedScope: text(parsed.matched_scope, "editorial scope"),
      referenceRowId: text(parsed.reference_row_id, "editorial row ID"),
      personalYearShift: integer(parsed.personal_year_shift, "editorial personal shift"),
      effectiveFirstTrialYear: integer(parsed.effective_first_trial_year, "editorial effective first year"),
      effectiveBestStartYear: integer(parsed.effective_best_start_year, "editorial effective best start"),
      effectiveBestEndYear: integer(parsed.effective_best_end_year, "editorial effective best end"),
      largeModelDifference: parsed.large_model_difference === true,
      sourceProfiles: Array.isArray(parsed.source_profiles) ? parsed.source_profiles.map((source) => {
        const item = record(source, "editorial profile")
        return { name: text(item.name, "editorial profile name"),
          documentSha256Prefix: text(item.document_sha256_prefix, "editorial profile fingerprint") }
      }) : [],
    }
  }

  let referenceStatus: WineMaturity["referenceStatus"] = null
  if (item.reference_status !== undefined && item.reference_status !== null) {
    const parsed = record(item.reference_status, "reference status")
    referenceStatus = {
      reason: text(parsed.reason, "reference status reason"),
      status: text(parsed.status, "reference status"),
    }
  }

  const effectiveMaturity = item.effective_maturity === undefined
    ? undefined : parseMaturityOverview([item.effective_maturity])[0]
  if (effectiveMaturity && (effectiveMaturity.wineId !== item.wine_id || !effectiveMaturity.asOfDate ||
    effectiveMaturity.effectiveSource !== item.effective_source)) {
    throw new Error("Invalid maturity response: mismatched wine decision")
  }
  if (effectiveMaturity?.decisionVersion && item.effective_storage != null) {
    const placement = record(record(item.effective_storage, "effective storage").decision, "placement input")
    const decision = record(item.effective_maturity, "placement decision")
    if (["decision_version", "wine_id", "state", "as_of_date", "as_of_year", "effective_source", "first_trial_year",
      "best_start_year", "best_end_year"].some((key) => placement[key] !== decision[key]) ||
      JSON.stringify(placement.claim_ids) !== JSON.stringify(decision.claim_ids)) {
      throw new Error("Invalid maturity response: stale placement")
    }
  }
  return {
    effectiveMaturity,
    wineIdentity: item.wine_identity,
    wineEditToken: item.wine_edit_token === undefined ? undefined : text(item.wine_edit_token, "wine edit token"),
    wineIdentityToken: item.wine_identity_token === undefined ? undefined : text(item.wine_identity_token, "wine identity token"),
    assessmentReason: optionalAssessmentReason(item.assessment_reason),
    calibration,
    demandStatus: optionalText(item.demand_status, "demand status"),
    feedback,
    override,
    projection: parseProjection(item.projection),
    wineId: text(item.wine_id, "wine id"),
    effectiveSource:
      item.effective_source === undefined
        ? undefined
        : parseDrinkingWindowSource(item.effective_source),
    reference,
    editorialReference,
    effectiveStorage: item.effective_storage == null ? null : parseStorage(item.effective_storage),
    referenceStatus,
    producerRules: parseHouseholdProducerWindowRules(item.producer_rules),
  }
}

function parseMemberMaturityCalibration(
  value: unknown,
): MemberMaturityCalibration | null {
  if (value === null) {
    return null
  }

  const item = record(value, "member maturity calibration")
  const yearShift = integer(item.year_shift, "calibration year shift")

  if (yearShift < -3 || yearShift > 3 || yearShift === 0) {
    throw new Error("Invalid maturity response: calibration year shift")
  }

  return {
    updatedAt: text(item.updated_at, "calibration updated time"),
    yearShift,
  }
}

async function rpcResult(
  functionName: string,
  parameters: Record<string, unknown>,
  rpcClient?: RpcClient,
): Promise<unknown> {
  const client = rpcClient ?? (await defaultClient())
  const { data, error } = await client.rpc(functionName, parameters)

  if (error) {
    throw new Error(error.message, { cause: error })
  }

  return data
}

export async function getHouseholdMaturityOverview(
  householdId: string,
  rpcClient?: RpcClient,
  progress?: { cancelled: () => boolean; show: (rows: MaturityOverviewItem[]) => void },
): Promise<MaturityOverviewItem[]> {
  const items: MaturityOverviewItem[] = []
  const seenWines = new Set<string>()
  let cursor: string | null = null
  let pageCursors: string[] | null = null
  let snapshot: { version: string; date: string; total: number } | null | undefined

  function append(page: Record<string, unknown>, rows: MaturityOverviewItem[]) {
    const hasManifest = ["expected_wine_ids", "total_count", "snapshot_version", "as_of_date"]
      .some((key) => key in page)
    if (hasManifest) {
      const version = text(page.snapshot_version, "snapshot version")
      const date = decisionDate(page.as_of_date)
      const total = integer(page.total_count, "total count")
      if (!Array.isArray(page.expected_wine_ids) || total < 0 ||
        snapshot === null || (snapshot && (snapshot.version !== version ||
          snapshot.date !== date || snapshot.total !== total))) {
        throw new Error("Invalid maturity response: changed or incomplete snapshot")
      }
      const expected = new Set(page.expected_wine_ids)
      if (page.expected_wine_ids.length !== rows.length || expected.size !== rows.length ||
        rows.some((row) => row.asOfDate !== date || !expected.has(row.wineId))) {
        throw new Error("Invalid maturity response: incomplete page")
      }
      snapshot = { version, date, total }
    } else {
      // Only a fully legacy response can omit the manifest.
      if (snapshot || rows.some((row) => row.asOfDate !== undefined)) {
        throw new Error("Invalid maturity response: missing manifest")
      }
      snapshot = null
    }
    for (const row of rows) {
      if (seenWines.has(row.wineId)) throw new Error("Invalid maturity response: duplicate overview wine")
      seenWines.add(row.wineId)
      items.push(row)
    }
  }

  do {
    const page = record(await rpcResult(
      "get_household_maturity_overview_page",
      { p_household_id: householdId, p_after: cursor, p_limit: 40 },
      rpcClient,
    ), "overview page")
    const current = parseMaturityOverview(page.items)
    const next = optionalText(page.next_cursor, "overview cursor")
    if (current.length > 40 || (next !== null && (current.length === 0 || (cursor !== null && next <= cursor)))) {
      throw new Error("Invalid maturity response: overview pagination")
    }
    append(page, current)
    if (cursor === null && page.page_cursors != null) {
      if (!Array.isArray(page.page_cursors)) throw new Error("Invalid maturity response: overview pagination")
      pageCursors = page.page_cursors.map((value) => text(value, "overview cursor"))
      if ((pageCursors[0] ?? null) !== next || pageCursors.some((value, index) => index > 0 && value <= pageCursors![index - 1])) {
        throw new Error("Invalid maturity response: overview pagination")
      }
      break
    }
    cursor = next
  } while (cursor !== null)

  if (pageCursors) {
    // Bound parallelism: the server supplies a stable page manifest and each
    // request still enforces the household's normal authorisation.
    for (let offset = 0; offset < pageCursors.length; offset += 4) {
      if (progress?.cancelled()) throw new Error("Maturity request superseded")
      // Only expose complete, manifest-checked pages. The consumer keeps them
      // request-local until the whole snapshot has passed the final count.
      if (snapshot && items.length < snapshot.total) progress?.show([...items])
      const slice = pageCursors.slice(offset, offset + 4)
      const pages = await Promise.all(slice.map(async (after) => record(await rpcResult(
        "get_household_maturity_overview_page",
        { p_household_id: householdId, p_after: after, p_limit: 40 },
        rpcClient,
      ), "overview page")))
      for (let index = 0; index < pages.length; index += 1) {
        const page = pages[index]
        const current = parseMaturityOverview(page.items)
        const next = optionalText(page.next_cursor, "overview cursor")
        if (current.length === 0 || current.length > 40 || next !== (pageCursors[offset + index + 1] ?? null)) {
          throw new Error("Invalid maturity response: overview pagination")
        }
        append(page, current)
      }
    }
  }
  if (snapshot && snapshot.total !== items.length) {
    throw new Error("Invalid maturity response: incomplete snapshot")
  }
  return items
}

export async function getWineMaturity(
  wineId: string,
  rpcClient?: RpcClient,
): Promise<WineMaturity> {
  return parseWineMaturity(
    await rpcResult("get_wine_maturity", { p_wine_id: wineId }, rpcClient),
  )
}

export async function getMemberMaturityCalibration(
  rpcClient?: RpcClient,
): Promise<MemberMaturityCalibration | null> {
  return parseMemberMaturityCalibration(
    await rpcResult("get_member_maturity_calibration", {}, rpcClient),
  )
}

export async function setMemberMaturityCalibration(
  yearShift: number,
  rpcClient?: RpcClient,
): Promise<MemberMaturityCalibration | null> {
  if (!Number.isInteger(yearShift) || yearShift < -3 || yearShift > 3) {
    throw new Error(
      "Personal maturity timing must be between 3 years younger and 3 years later",
    )
  }

  return parseMemberMaturityCalibration(
    await rpcResult(
      "set_member_maturity_calibration",
      { p_year_shift: yearShift },
      rpcClient,
    ),
  )
}

export async function clearMemberMaturityCalibration(
  rpcClient?: RpcClient,
): Promise<null> {
  const result = await rpcResult(
    "clear_member_maturity_calibration",
    {},
    rpcClient,
  )

  if (result !== null) {
    throw new Error("Invalid maturity response: cleared calibration")
  }

  return null
}

export async function reviewWineMaturity(
  projectionId: string,
  verdictValue: MaturityVerdict,
  note: string,
  rpcClient?: RpcClient,
): Promise<WineMaturity> {
  return parseWineMaturity(
    await rpcResult(
      "review_wine_maturity_projection",
      {
        p_note: note.trim() || null,
        p_projection_id: projectionId,
        p_verdict: verdictValue,
      },
      rpcClient,
    ),
  )
}

export async function setWineMaturityOverride(
  wineId: string,
  years: {
    bestEndYear: number
    bestStartYear: number
    drinkByYear: number | null
    firstTrialYear: number
  },
  storagePurpose: LocationStoragePurpose | null,
  note: string,
  rpcClient?: RpcClient,
  identityToken?: string,
): Promise<WineMaturity> {
  if (
    years.firstTrialYear > years.bestStartYear ||
    years.bestStartYear > years.bestEndYear ||
    (years.drinkByYear !== null && years.bestEndYear > years.drinkByYear)
  ) {
    throw new Error("Maturity years must stay in chronological order")
  }

  return parseWineMaturity(
    await rpcResult(
      identityToken ? "set_wine_maturity_override_checked" : "set_wine_maturity_override",
      {
        ...(identityToken ? { p_identity_token: identityToken } : {}),
        p_best_end_year: years.bestEndYear,
        p_best_start_year: years.bestStartYear,
        p_drink_by_year: years.drinkByYear,
        p_first_trial_year: years.firstTrialYear,
        p_note: note.trim() || null,
        p_storage_purpose: storagePurpose,
        p_wine_id: wineId,
      },
      rpcClient,
    ),
  )
}

/** Keep the legacy editor when the database has not yet gained three-date saves. */
export async function supportsThreeMilestoneManualOverrides(
  rpcClient?: RpcClient,
): Promise<boolean> {
  try {
    const client = rpcClient ?? await defaultClient()
    const { data, error } = await client.rpc("supports_three_milestone_manual_overrides", {})
    return error === null && data === true
  } catch {
    return false
  }
}

export async function clearWineMaturityOverride(
  wineId: string,
  rpcClient?: RpcClient,
  identityToken?: string,
): Promise<WineMaturity> {
  return parseWineMaturity(
    await rpcResult(
      identityToken ? "clear_wine_maturity_override_checked" : "clear_wine_maturity_override",
      { p_wine_id: wineId, ...(identityToken ? { p_identity_token: identityToken } : {}) },
      rpcClient,
    ),
  )
}

export async function setHouseholdProducerWindowRule(
  wineId: string,
  scope: HouseholdProducerWindowScope,
  years: { firstTrialYear: number; bestStartYear: number; bestEndYear: number },
  note: string,
  rpcClient?: RpcClient,
): Promise<void> {
  if (years.firstTrialYear > years.bestStartYear || years.bestStartYear > years.bestEndYear ||
      !note.trim()) {
    throw new Error("Enter three ordered years and a short reason")
  }
  await rpcResult("set_household_producer_window_rule", {
    p_wine_id: wineId,
    p_scope: scope,
    p_first_trial_year: years.firstTrialYear,
    p_best_start_year: years.bestStartYear,
    p_best_end_year: years.bestEndYear,
    p_note: note.trim(),
  }, rpcClient)
}

export async function clearHouseholdProducerWindowRule(
  ruleId: string,
  rpcClient?: RpcClient,
): Promise<void> {
  const result = await rpcResult("clear_household_producer_window_rule", {
    p_rule_id: ruleId,
  }, rpcClient)
  if (result !== true) throw new Error("Unable to remove the producer rule")
}
