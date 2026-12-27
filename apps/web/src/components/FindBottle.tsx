import { useEffect, useMemo, useRef, useState, type FormEvent } from "react"
import { useQuery } from "@powersync/react"
import { searchLibrary, type DirectoryPage, type LibraryWine } from "../data/libraryDirectory"
import { bottleChoices, bottleIndex, bottleVariant, compatibleEdition, singleValue, type BottleChoice } from "../data/bottleFinder"
import { bottleLabelKey, cleanWineText, findMatchingWines, formatWineVolume, type WineCatalogEntry } from "../data/wineCatalog"
import { appearanceLabel, wineAppearance } from "../data/wineAppearance"
import type { QueueAddInput } from "../data/powersync/inventoryOperations"
import type { InventoryLocationRow } from "./useCellarStock"
import { useLanguage } from "../i18n/useLanguage"
import { useLibrary } from "./useLibrary"
import "./FindBottle.css"

type Entry = (BottleChoice & { incomplete?: boolean; generation?: string }) | { kind: "label"; text: string }
export type BottleRequest = Omit<QueueAddInput, "deviceId" | "householdId" | "userId">
interface Props {
  householdId: string
  online: boolean
  disabled: boolean
  wines: WineCatalogEntry[]
  locations: InventoryLocationRow[]
  locationId: string
  onLocation: (id: string) => void
  onStore: (request: BottleRequest) => Promise<boolean>
}

type Result = { key: object; page?: DirectoryPage; failed?: boolean }

// Never combine two editions of the directory, or display a late page under a new search.
// First results can render immediately. Absence and variant choice require a complete answer.
function useDirectory(householdId: string, query: string, online: boolean, vintage: number | null) {
  // Typing the same search after reconnecting starts a new reading too.
  const { version, authorizationCurrent, limited } = useLibrary()
  const available = online && authorizationCurrent !== false && !limited
  const [rightsSession, setRightsSession] = useState({ available, epoch: 0 })
  if (rightsSession.available !== available) {
    setRightsSession({ available, epoch: rightsSession.epoch + (available ? 1 : 0) })
  }
  const key = useMemo(() => ({ householdId, query, vintage, available, version, epoch: rightsSession.epoch }),
    [householdId, query, vintage, available, version, rightsSession.epoch])
  const [result, setResult] = useState<Result>()
  const [retry, setRetry] = useState(0)
  useEffect(() => {
    if (!available || query.length < 2) return
    let cancelled = false
    const timer = window.setTimeout(async () => {
      let page: DirectoryPage | undefined
      try {
        do {
          const next = await searchLibrary(householdId, query, vintage, page?.items.length, page?.version)
          if (cancelled) return
          page = page ? { ...next, items: [...page.items, ...next.items] } : next
          setResult({ key, page })
        } while (!page.complete)
      } catch {
        if (!cancelled) setResult({ key, page, failed: true })
      }
    }, 140)
    return () => { cancelled = true; window.clearTimeout(timer) }
  }, [key, householdId, query, available, vintage, retry])
  return {
    generation: available ? version : "",
    ...((result?.key === key && available) ? result : {}),
    again: () => { setResult(undefined); setRetry(current => current + 1) },
  }
}

function labelDetails(wine: LibraryWine | WineCatalogEntry, t: (key: string) => string) {
  return [wine.appellation, wine.classification, wine.area,
    (wine.color || "traits" in wine) && appearanceLabel(wineAppearance(wine,
      "traits" in wine ? wine.traits : undefined), t)].filter(Boolean).join(" · ")
}

export function FindBottle(props: Props) {
  const { t } = useLanguage()
  const { householdId, wines, online } = props
  const [text, setText] = useState("")
  const query = cleanWineText(text)
  const [limit, setLimit] = useState(8)
  const [entry, setEntry] = useState<Entry>()
  const [quantity, setQuantity] = useState("1")
  const search = useRef<HTMLInputElement>(null)
  useEffect(() => { if (!entry) search.current?.focus() }, [entry])
  const index = useMemo(() => bottleIndex(wines, householdId), [wines, householdId])
  const directory = useDirectory(householdId, query, online, null)
  const results = useMemo(() => bottleLabelKey(query).length >= 2
    ? bottleChoices(index, query, directory.page?.items ?? []) : [],
    [index, query, directory.page])
  // A background update can verify the exact same selection, never replace it
  // with a new product version without another deliberate selection.
  const recheck = entry?.kind === "product" && (entry.incomplete || entry.generation !== directory.generation)
  const verified = recheck && directory.page?.complete && results.find(item =>
    item.kind === "product" && item.wine.product_id === entry.wine.product_id &&
    item.wine.version === entry.wine.version)
  const current: Entry | undefined = recheck
    ? verified || (entry.incomplete && entry.generation === directory.generation && !directory.page?.complete
      ? entry : { kind: "label", text: "" })
    : entry
  if (current) return <BottleEntry {...props} key={current.kind} entry={current} query={query}
    quantity={quantity} setQuantity={setQuantity}
    onBack={() => setEntry(undefined)} onDone={() => { setEntry(undefined); setText(""); setQuantity("1") }} />
  const incomplete = !directory.page?.complete
  return <div className="bottle-finder">
    <input type="search" ref={search} value={text} autoComplete="off" maxLength={120}
      aria-label={t("Find a bottle to add")} placeholder={t("Producer, cuvée or appellation…")}
      onChange={event => { setText(event.target.value); setLimit(8) }} />
    {query.length >= 2 && <>
      <div className="bottle-results">
        {results.slice(0, limit).map(choice => {
          const common = choice.kind === "product"
          const item = choice.wine
          const variants = common ? choice.variants : [choice.wine]
          const alias = common ? choice.aliases.find(wine => wine.cuvee !== item.cuvee || wine.producer !== item.producer) : null
          return <button type="button" className="button-secondary"
            key={common ? choice.wine.product_id : choice.wine.id}
            onClick={() => setEntry({ ...choice, generation: directory.generation, incomplete: common && incomplete })}>
            <strong>{item.cuvee} {singleValue(variants.map(row => row.vintage))}</strong>
            <span>{item.producer}</span>
            <small>{[singleValue(variants.map(row => labelDetails(row, t))) ?? item.appellation,
              common && variants.every(row => "status" in row && row.status === "non_vintage") && t("Non-vintage"),
              !common && formatWineVolume(choice.wine.format_ml),
              alias && [alias.producer, alias.cuvee].join(" · "),
              (!common || choice.aliases.length > 0) && t("My cellar")].filter(Boolean).join(" · ")}</small>
          </button>
        })}
      </div>
      {results.length > limit && <button className="button-secondary" type="button"
        onClick={() => setLimit(limit + 8)}>{t("Show more")}</button>}
      <small role="status">{!online ? t("Offline · only wines on this device are shown.")
        : directory.failed ? t("Library incomplete. You can still store a private label.")
        : incomplete ? t("Looking in the library…") : !results.length ? t("No matching wine.") : null}</small>
      {directory.failed && <button type="button" onClick={directory.again}>{t("Retry")}</button>}
      {bottleLabelKey(query) && <button className="button-secondary" type="button"
        onClick={() => setEntry({ kind: "label", text: query })}>{t("Use my label")} · {query}</button>}
    </>}
  </div>
}

function BottleEntry({ entry, query, onBack, onDone, wines, householdId, online, disabled,
  locations, locationId, onLocation, onStore, quantity, setQuantity }: Props & { entry: Entry; query: string; onBack: () => void; onDone: () => void; quantity: string; setQuantity: (value: string) => void }) {
  const { t } = useLanguage()
  const product = entry.kind === "product" ? entry : null
  const personal = entry.kind === "private" ? entry.wine : null
  const years = [...new Set(product?.variants.map(item => item.vintage).filter(year => year !== null) ?? [])]
  const offersNonVintage = product?.variants.some(item => item.status === "non_vintage")
  const [nonVintage, setNonVintage] = useState(product?.variants.every(item => item.status === "non_vintage"))
  const [year, setYear] = useState(String(personal?.vintage ?? (product &&
    singleValue(product.variants.map(item => item.vintage))) ?? ""))
  const vintage = year ? Number(year) : null
  const validYear = !year || (/^\d{4}$/u.test(year) && Number(year) >= 1800 && Number(year) <= 2200)
  const [privateLabel, setPrivateLabel] = useState(entry.kind === "label" ? entry.text : "")
  const [volume, setVolume] = useState<string>()
  const [color, setColor] = useState("")
  const [target, setTarget] = useState("")
  const busy = useRef(false)
  const needsDate = !!product && !year && !nonVintage && (years.length > 0 || offersNonVintage)
  const refresh = !!product && validYear && !needsDate && vintage !== null && !years.includes(vintage)
  const dated = useDirectory(householdId, refresh ? query : "", online, vintage)
  const editions = !product || !validYear || needsDate ? [] : refresh
    ? dated.page?.items.filter(item => item.product_id === product.wine.product_id) ?? []
    : product.variants.filter(item => item.vintage === vintage && (!nonVintage || item.status === "non_vintage"))
  const unavailable = product?.incomplete || (refresh && (!online || dated.failed || !dated.page?.complete || !editions.length))
  const suggestedFormat = personal?.format_ml ?? singleValue(editions.map(row => row.format_ml)) ?? 750
  const format = volume ?? String(suggestedFormat / 10)
  const formatMl = Math.round(Number(format) * 10)
  const { edition, colors, color: tint, undocumented, nonProduced } = bottleVariant(editions, formatMl, color)
  const samePrivate = personal && personal.vintage === vintage && personal.format_ml === formatMl
  const label = entry.kind === "label" ? privateLabel.trim() : entry.wine.cuvee
  const base = product?.wine ?? personal
  // Never carry historical classification, producer name, colour or region across a year change.
  const source = edition ?? (samePrivate ? personal : null)
  const producer = source?.producer ?? base?.producer ?? t("To identify")
  const cuvee = source?.cuvee ?? label
  const wineColor = tint ?? (samePrivate ? personal.color : "other")
  const context = { appellation: source?.appellation ?? base?.appellation ?? null, area: source?.area ?? base?.area ?? null }
  const exact = findMatchingWines(wines, householdId, producer, cuvee, vintage, wineColor, formatMl, context)
  const aliases = edition && product ? product.aliases.filter(wine => compatibleEdition(wine, edition) &&
    wine.vintage === vintage && wine.format_ml === formatMl && !exact.some(row => row.id === wine.id)) : []
  const matches = [...exact, ...aliases]
  const existing = samePrivate ? exact.find(wine => wine.id === personal.id)
    : matches.length === 1 ? matches[0] : matches.find(wine => wine.id === target)
  const conflict = product && existing?.wine_reference_type === "product" && existing.wine_reference_id !== product.wine.product_id
  const uncertain = entry.kind === "label" || !!unavailable || nonProduced || needsDate || !!conflict ||
    (!!product && (!edition || (colors.length > 1 && !tint))) || (matches.length > 1 && !existing) ||
    (!!personal && (!samePrivate || !existing))
  const valid = !disabled && !!label && validYear && formatMl > 0 && formatMl <= 2147483647 && !!locationId &&
    Number.isInteger(Number(quantity)) && Number(quantity) > 0 && Number(quantity) <= 2147483647
  async function submit(event: FormEvent) {
    event.preventDefault()
    if (!valid || busy.current) return
    busy.current = true
    try {
      // A linked local alias retains the household's exact spelling. Send any geographic
      // evidence from the original selection, even when an existing ID was chosen.
      const aliased = existing && aliases.includes(existing)
      const ok = await onStore({
        destinationLocationId: locationId, quantity: Number(quantity),
        wineId: !uncertain && existing ? existing.id : crypto.randomUUID(),
        wineProducer: aliased ? existing.producer : producer, wineCuvee: aliased ? existing.cuvee : cuvee,
        wineVintage: vintage, wineColor, wineFormatMl: formatMl,
        wineAppellation: context.appellation ?? existing?.appellation ?? null,
        wineArea: context.area ?? existing?.area ?? null,
        selection: uncertain ? { deferred: true } : edition ? {
          product_id: edition.product_id, version: edition.version,
          ...(nonVintage && vintage === null && edition.status === "non_vintage" ? { non_vintage: true } : {}),
        } : undefined,
      })
      if (ok) onDone()
    } finally { busy.current = false }
  }
  return <form className="bottle-entry" onSubmit={event => void submit(event)}>
    <div className="bottle-heading"><div><strong>{cuvee}</strong>
      {base && <span>{producer}</span>}
      {source && !unavailable && <small>{labelDetails(source, t)}</small>}</div>
      <button type="button" className="button-secondary" onClick={onBack}>{t("Change")}</button>
    </div>
    <div className="bottle-fields">
      {entry.kind === "label" && !entry.text && <label>{t("Wine name")}<input name="privateLabel" required value={privateLabel}
        onChange={event => setPrivateLabel(event.target.value)} /></label>}
      <label>{t("Vintage")}<input name="vintage" inputMode="numeric" placeholder={t("Optional")}
        value={year} list="bottle-years" onChange={event => {
          setYear(event.target.value); setColor(""); setTarget(""); setNonVintage(false)
        }} /></label>
      <datalist id="bottle-years">{years.map(value => <option key={value} value={value} />)}</datalist>
      {colors.length > 1 && <label>{t("Color")}<select name="color" value={color}
        onChange={event => { setColor(event.target.value); setTarget("") }}>
        <option value="">{t("Select color…")}</option>
        {colors.map(value => <option key={value} value={value}>{appearanceLabel(wineAppearance({ color: value }), t)}</option>)}
      </select></label>}
      <label>{t("Format (cl)")}<input type="number" step="0.1" min="0.1" required name="format" list="bottle-formats"
        value={format} onChange={event => { setVolume(event.target.value); setTarget(""); setColor("") }} /></label>
      <datalist id="bottle-formats">{[...new Set([37.5, 75, 150,
        ...editions.flatMap(row => row.format_ml ? [row.format_ml / 10] : [])])].map(value =>
          <option key={value} value={value} />)}</datalist>
      <label>{t("Quantity")}<input type="number" name="quantity" min="1" step="1" required inputMode="numeric"
        value={quantity} onChange={event => setQuantity(event.target.value)} /></label>
      <label className="bottle-location">{t("Location")}<select name="location" value={locationId}
        required onChange={event => onLocation(event.target.value)}>
        {locations.map(row => <option key={row.id} value={row.id}>{row.cellar_name} / {row.code}</option>)}
      </select></label>
    </div>
    {offersNonVintage && !nonVintage && <button type="button" className="button-secondary"
      onClick={() => { setYear(""); setNonVintage(true); setColor(""); setTarget("") }}>{t("Non-vintage")}</button>}
    {matches.length > 1 && !samePrivate && <label>{t("Choose the wine for these bottles")}
      <select value={target} onChange={event => setTarget(event.target.value)}>
        <option value="">{t("To identify")}</option>
        {matches.map(wine => <option key={wine.id} value={wine.id}>{[wine.producer, wine.cuvee,
          wine.appellation, wine.area, formatWineVolume(wine.format_ml)].filter(Boolean).join(" · ")}</option>)}
      </select></label>}
    <small role="status">{!validYear ? t("Vintage must be between 1800 and 2200")
      : needsDate ? t("Which vintage is on the label?")
      : nonProduced ? t("Not produced that year. Check the label.")
      : unavailable ? (refresh && online && !dated.failed && !dated.page?.complete ? t("Looking in the library…")
        : t("Library incomplete. You can still store a private label."))
      : undocumented ? t("This format has no documented edition.")
      : edition?.status === "non_vintage" ? t("Non-vintage")
      : uncertain ? t("Private label · cuvée advice awaits identification.")
      : edition?.status === "unknown" ? t("Vintage not documented.") : null}</small>
    {dated.failed && refresh && <button type="button" onClick={dated.again}>{t("Retry")}</button>}
    {!locationId && <small>{t("Select a destination location")}</small>}
    <button className="dinner-primary" type="submit" disabled={!valid}>
      {uncertain ? t("Store and identify later") : t("Store bottle")}
    </button>
  </form>
}

export interface AddReceiptData {
  id: string
  householdId: string
  userId: string
  title: string
  location: string
  quantity: number
}

export function AddReceipt({ receipt }: { receipt: AddReceiptData }) {
  const { t } = useLanguage()
  const { id, householdId, userId } = receipt
  const { data } = useQuery<{ status: string }>(`
    select status from inventory_upload_receipts where id = ? and household_id = ? and user_id = ?
    union all
    select status from inventory_operations where id = ? and household_id = ? and user_id = ?
    limit 1
  `, [id, householdId, userId, id, householdId, userId])
  const status = data[0]?.status
  return <div className="bottle-receipt" role="status">
    <strong>{t("{count} × {wine}", { count: String(receipt.quantity), wine: receipt.title })} · {receipt.location}</strong>
    <small>{status === "ACCEPTED" ? t("Stored") : status === "REJECTED" || status === "STOPPED"
      ? t("Not stored · see Activity.") : t("Saved here · waiting to sync.")} · {id.slice(0, 8)}</small>
  </div>
}
