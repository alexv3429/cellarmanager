import { bindOfflineDishLeases } from '../data/offlineDishLease'
import { matchesDisplayedWine } from "../data/wineIdentityGuard"
import { placementStockUnsettled } from "../data/placementFreshness"
import { getWineDishReferences, type WineDishReference } from "../data/winePairing"
import { WineIdentity } from "./WineIdentity"
import { DocumentedPairingReasons } from "./DocumentedPairingReasons"
import { WineOverrideRecovery } from "./WineOverrideRecovery"
import { LibraryWineLink } from "./LibrarySearch"
import { WineMaturitySummary } from "./MaturityBadge"
import { useMaturityWines } from "./useMaturity"
import { useLibrary } from "./useLibrary"
import { useQuery } from "@powersync/react"
import {
  type FormEvent,
  useCallback,
  useEffect,
  useState,
} from "react"

import {
  parseInventoryActionQuantity,
  toggleInventoryHoldingAction,
  type ActiveInventoryHoldingAction,
  type InventoryHoldingAction,
} from "../data/inventoryActionForms"
import type { ProjectedHolding } from "../data/inventoryProjection"
import { useCellarStock, type InventoryLocationRow as WineDetailLocation } from "./useCellarStock"
import { useDinner } from "./DinnerContext"
import { MovementLinks, MovementSheet, PositionActions, type MovementIntent } from "./MovementSheet"
import { StockBreakdown } from "./StockBreakdown"
import { ownedQuantity, physicalQuantity } from "../data/inventoryProjection"
import { queueAdd, type QueueAddInput } from "../data/powersync/inventoryOperations"
import {
  formatWineVolume,
  type WineCatalogEntry,
} from "../data/wineCatalog"
import { prepareWineCatalogEdit } from "../data/wineCatalogEdit"
import { updateWineCatalog } from "../data/wineCatalogMutations"
import type { RegisteredDevicesState } from "../devices/useRegisteredDevices"
import type { AppView } from "../navigation/appNavigation"
import { Notice } from "./Notice"
import { WineAcquisitionsPanel } from "./WineAcquisitionsPanel"
import { WineAgeingGroupReviewPanel } from "./WineAgeingGroupReviewPanel"
import { WineFactsPanel } from "./WineFactsPanel"
import { WineLibraryKnowledge } from "./WineLibraryKnowledge"
import type { WineKnowledgeItem } from "../data/wineLibraryKnowledge"
import { WineIdentityReviewPanel } from "./WineIdentityReviewPanel"
import { WineReferenceMatchReview } from "./WineReferenceMatchReview"
import { WineMaturityPanel } from "./WineMaturityPanel"
import { SharedWindowCandidatePanel } from "./SharedWindowCandidatePanel"
import { WinePersonalGuidancePanel } from "./WinePersonalGuidancePanel"
import { useLanguage } from "../i18n/useLanguage"
import { formatLocalizedNumber } from "../i18n/formatting"

// Placement depends on every candidate destination, including bottles of
// other wines. Watch these inputs so a mounted or offline view cannot retain a
// stale recommendation after a capacity, format or occupancy change.
const PLACEMENT_INPUTS_QUERY = `
  select l.id, l.storage_purpose, l.hard_capacity, l.allowed_formats_ml,
    l.is_active, c.is_active as cellar_active,
    (select coalesce(sum(h.quantity),0) from holdings h where h.household_id=l.household_id and h.location_id=l.id) as placement_occupied,
    (select count(*) from inventory_operations o where o.household_id=l.household_id and o.status='PENDING') as placement_pending
  from locations l join cellars c on c.id=l.cellar_id and c.household_id=l.household_id
  where l.household_id=? order by l.id
`
interface PlacementInput {
  id: string
  storage_purpose: string | null
  hard_capacity: number | null
  allowed_formats_ml: string | null
  is_active: number | null
  cellar_active: number | null
  placement_occupied: number
  placement_pending: number
}

interface WineDetailViewProps {
  canManageCellar: boolean
  canCurateSharedReference?: boolean
  deviceRegistration: RegisteredDevicesState
  householdId: string
  isOnline: boolean
  onBack: () => void
  onOpenMergedWine: (wineId: string) => void
  onOpenPairing?: () => void
  returnView: AppView
  userId: string
  wineId: string
}

const DETAIL_ADD_ACTION_ID = "wine-detail-add"

const WINE_QUERY = `
  select
    id,
    household_id,
    producer,
    cuvee,
    vintage,
    color,
    appellation,
    area,
    country,
    classification,
    vineyard,
    grape_composition,
    sweetness_category,
    alcohol_percent,
    certifications,
    wine_reference_id,
    wine_reference_type,
    merged_into_wine_id,
    format_ml
  from wines
  where household_id = ?
    and id = ?
`

function locationLabel(
  location: WineDetailLocation,
): string {
  return `${location.cellar_name} / ${location.code}`
}

function returnViewLabel(view: AppView): string {
  switch (view) {
    case "cellar":
      return "← Back to cellar"
    case "pairing":
      return "← Back to pairing"
    case "activity":
      return "← Back to activity"
    case "inventory":
      return "← Back to inventory"
    case "setup":
      return "← Back to cellar setup"
    default:
      return "← Back to catalog"
  }
}

export function WineDetailView({
  canManageCellar,
  canCurateSharedReference = false,
  deviceRegistration,
  householdId,
  isOnline,
  onBack,
  onOpenMergedWine,
  onOpenPairing,
  returnView,
  userId,
  wineId,
}: WineDetailViewProps) {
  const [knowledgeSnapshot, setKnowledgeSnapshot] = useState<{ key: string; items: WineKnowledgeItem[] } | null>(null)
  const library = useLibrary()
  const libraryVersion = library.version
  const { language, t } = useLanguage()
  const {
    data: wines,
    error: wineError,
    isLoading: wineLoading,
  } = useQuery<WineCatalogEntry>(
    WINE_QUERY,
    [householdId, wineId],
  )

  const { holdings, locations, locationsById, allLocationsById, allocations, isLoading: stockLoading, error: stockError, pendingOperations } =
    useCellarStock(householdId, canManageCellar, wineId)
  const placementStock = useCellarStock(householdId, canManageCellar)
  const { data: placementInputs, isLoading: placementLoading, error: placementError } =
    useQuery<PlacementInput>(PLACEMENT_INPUTS_QUERY, [householdId])
  const { cellarIds, setPairingRequest } = useDinner()
  const inScope = (row: ProjectedHolding) => !cellarIds.length || cellarIds.includes(allLocationsById.get(row.location_id)?.cellar_id ?? "")
  const [movement, launch] = useState<MovementIntent>()
  const positions = holdings.filter((row) => ownedQuantity(row) > 0)
    .sort((a, b) => Number(inScope(b)) - Number(inScope(a)))
  const elsewhere = positions.filter((row) => !inScope(row)).reduce((count, row) => count + ownedQuantity(row), 0)
  const occupied = positions.filter(row => physicalQuantity(row) > 0).length
  const wine = wines[0]
  const { inputs, forgetWine } = useMaturityWines(householdId, userId, { wines, holdings }, isOnline)
  const maturityKey = inputs.get(wineId)

  useEffect(() => {
    if (wine?.merged_into_wine_id) {
      onOpenMergedWine(wine.merged_into_wine_id)
    }
  }, [onOpenMergedWine, wine?.merged_into_wine_id])

  const totalBottles = holdings.reduce(
    (sum, holding) => sum + ownedQuantity(holding),
    0,
  )

  const error = wineError ?? stockError
  const isLoading = wineLoading || stockLoading

  const deviceId =
    deviceRegistration.deviceIdByHousehold[householdId]

  const [isEditing, setIsEditing] = useState(false)
  const [identityRevision, setIdentityRevision] = useState(0)

  const [dishSnapshot, setDishSnapshot] = useState<{ key: string; items: WineDishReference[]; started: { wall: number; monotonic: number } } | null>(null)
  const [dishConnection, setDishConnection] = useState({ online: isOnline, epoch: 0 })
  if (dishConnection.online !== isOnline) {
    setDishConnection({ online: isOnline, epoch: dishConnection.epoch + (isOnline ? 1 : 0) })
  }
  const evidenceAvailable = isOnline && library.authorizationCurrent !== false && !library.limited
  const [evidenceSession, setEvidenceSession] = useState({ available: evidenceAvailable, epoch: 0 })
  if (evidenceSession.available !== evidenceAvailable) {
    setEvidenceSession({ available: evidenceAvailable, epoch: evidenceSession.epoch + (evidenceAvailable ? 1 : 0) })
  }
  const knowledgeKey = JSON.stringify([userId, householdId, wineId, maturityKey, identityRevision, isOnline,
    canCurateSharedReference, libraryVersion, evidenceSession.epoch])
  const dishKey = JSON.stringify([knowledgeKey, library.pairing_version, library.identity_tokens?.[wineId], dishConnection.epoch, evidenceAvailable, evidenceSession.epoch])
  useEffect(() => {
    if (!evidenceAvailable) {
      setDishSnapshot(null)
      setKnowledgeSnapshot(null)
    }
  }, [evidenceAvailable, householdId, userId, wineId])
  useEffect(() => {
    if (!evidenceAvailable || maturityKey == null || !onOpenPairing) return
    let cancelled = false
    const started = { wall: Date.now(), monotonic: performance.now() }
    void getWineDishReferences(wineId).then((items) => {
      if (!cancelled) setDishSnapshot({ key: dishKey, items, started })
    }).catch(() => { if (!cancelled) setDishSnapshot(null) })
    return () => { cancelled = true }
  }, [wineId, evidenceAvailable, maturityKey, dishKey, onOpenPairing])
  const wineDishes = evidenceAvailable && maturityKey != null && dishSnapshot?.key === dishKey
    ? dishSnapshot.items.filter((item) => matchesDisplayedWine(wine, item.wineIdentity, item.wineEditToken, library.identity_tokens?.[wineId])) : []
  const knowledgeItems = evidenceAvailable && maturityKey != null && knowledgeSnapshot?.key === knowledgeKey ? knowledgeSnapshot.items : []
  const acceptKnowledge = useCallback((items: WineKnowledgeItem[]) => setKnowledgeSnapshot({ key: knowledgeKey, items }), [knowledgeKey])
  function identityChanged() {
    forgetWine(wineId)
    setIdentityRevision((current) => current + 1)
  }
  const [editProducer, setEditProducer] = useState("")
  const [editCuvee, setEditCuvee] = useState("")
  const [editVintage, setEditVintage] = useState("")
  const [editColor, setEditColor] = useState("")
  const [editAppellation, setEditAppellation] =
    useState("")
  const [editFormatMl, setEditFormatMl] = useState("")
  const [isSaving, setIsSaving] = useState(false)
  const [editMessage, setEditMessage] =
    useState<string | null>(null)
  const [editError, setEditError] =
    useState<string | null>(null)

  const [activeAction, setActiveAction] =
    useState<ActiveInventoryHoldingAction | null>(null)
  const [actionQuantity, setActionQuantity] = useState("1")
  const [actionDestinationId, setActionDestinationId] =
    useState("")
  const [submittingAction, setSubmittingAction] =
    useState<InventoryHoldingAction | null>(null)
  const [operationMessage, setOperationMessage] =
    useState<string | null>(null)
  const [operationError, setOperationError] =
    useState<string | null>(null)

  useEffect(() => {
    setIsEditing(false)
    setIsSaving(false)
    setEditMessage(null)
    setEditError(null)
    setActiveAction(null)
    setActionQuantity("1")
    setActionDestinationId("")
    setSubmittingAction(null)
    setOperationMessage(null)
    setOperationError(null)
  }, [householdId, wineId])

  useEffect(() => {
    if (
      activeAction &&
      activeAction.holdingId !== DETAIL_ADD_ACTION_ID &&
      !holdings.some(
        (holding) =>
          holding.id === activeAction.holdingId,
      )
    ) {
      setActiveAction(null)
    }
  }, [activeAction, holdings])

  function startEditing() {
    if (!canManageCellar || !wine) {
      return
    }

    setEditMessage(null)
    setEditError(null)
    setEditProducer(wine.producer)
    setEditCuvee(wine.cuvee)
    setEditVintage(
      wine.vintage === null ? "" : String(wine.vintage),
    )
    setEditColor(wine.color)
    setEditAppellation(wine.appellation ?? "")
    setEditFormatMl(String(wine.format_ml))
    setIsEditing(true)
  }

  async function saveWine(
    event: FormEvent<HTMLFormElement>,
  ) {
    event.preventDefault()
    if (!canManageCellar) return
    setEditMessage(null)
    setEditError(null)

    if (!wine || !isOnline) {
      setEditError(
        "Reconnect before editing this catalog wine.",
      )
      return
    }

    setIsSaving(true)

    try {
      const edit = prepareWineCatalogEdit(
        editProducer,
        editCuvee,
        editVintage,
        editColor,
        editAppellation,
        wine.area ?? "",
        editFormatMl,
      )

      await updateWineCatalog(wine.id, edit)

      setIsEditing(false)
      setEditMessage(
        "Wine saved. Waiting for synchronization.",
      )
    } catch (caughtError: unknown) {
      setEditError(
        caughtError instanceof Error
          ? caughtError.message
          : "Unable to save wine",
      )
    } finally {
      setIsSaving(false)
    }
  }

  function selectAction(
    holdingId: string,
    action: InventoryHoldingAction,
    defaultDestinationId: string,
  ) {
    if (!canManageCellar) return
    const nextAction = toggleInventoryHoldingAction(
      activeAction,
      holdingId,
      action,
    )

    setActiveAction(nextAction)

    if (nextAction) {
      setOperationMessage(null)
      setOperationError(null)
      setActionQuantity("1")
      setActionDestinationId(defaultDestinationId)
    }
  }

  async function handleAdd(
    quantity: number,
    destinationLocationId: string,
  ) {
    if (!canManageCellar) return
    setOperationMessage(null)
    setOperationError(null)

    const destination = locations.find(
      (location) =>
        location.id === destinationLocationId &&
        location.household_id === householdId,
    )

    if (!wine || !destination) {
      setOperationError(t("Select a destination location"))
      return
    }

    if (!deviceId) {
      setOperationError(
        t("This browser is not registered for this household yet"),
      )
      return
    }

    const add: QueueAddInput = {
      householdId,
      deviceId,
      userId,
      wineId: wine.id,
      wineProducer: wine.producer,
      wineCuvee: wine.cuvee,
      wineVintage: wine.vintage,
      wineColor: wine.color,
      wineAppellation: wine.appellation,
      wineArea: wine.area,
      wineFormatMl: wine.format_ml,
      destinationLocationId: destination.id,
      quantity,
    }

    setSubmittingAction("add")

    try {
      await queueAdd(add)
      setOperationMessage(t("Addition pending sync"))
      setActionQuantity("1")
      setActiveAction(null)
    } catch (caughtError: unknown) {
      setOperationError(
        caughtError instanceof Error
          ? caughtError.message
          : "Unable to queue add",
      )
    } finally {
      setSubmittingAction(null)
    }
  }

  function renderActionPanel(actionOwnerId: string, holding?: ProjectedHolding) {
    if (activeAction?.holdingId !== actionOwnerId || !canManageCellar) return null
    const quantity = parseInventoryActionQuantity(actionQuantity)
    const destination = holding?.location_id ?? actionDestinationId
    const busy = submittingAction !== null
    return <form id={`wine-action-${actionOwnerId}`} className="inventory-action-form"
      onSubmit={event => {
        event.preventDefault()
        if (quantity && !busy) void handleAdd(quantity, destination)
      }}>
      <label>{t("Quantity")}<input type="number" step={1} min={1} value={actionQuantity} required
        onChange={event => setActionQuantity(event.target.value)} /></label>
      {!holding && <label>{t("Location")}<select value={destination} required
        onChange={event => setActionDestinationId(event.target.value)}>
        <option value="">{t("Select a destination location")}</option>
        {locations.map(location => <option key={location.id} value={location.id}>{locationLabel(location)}</option>)}
      </select></label>}
      <button type="submit" disabled={busy || !quantity || !deviceId || !locationsById.has(destination)}>
        {t("Add bottles")}
      </button>
      {operationError && <p role="alert">{t(operationError)}</p>}
    </form>
  }

  if (isLoading) {
    return (
      <main className="wine-detail-view">
        <button
          className="wine-detail-view__back"
          onClick={onBack}
          type="button"
        >{t(returnViewLabel(returnView))}
        </button>
        <Notice>{t("Opening wine details…")}</Notice>
      </main>
    )
  }

  if (error) {
    return (
      <main className="wine-detail-view">
        <button
          className="wine-detail-view__back"
          onClick={onBack}
          type="button"
        >{t(returnViewLabel(returnView))}
        </button>
        <Notice role="alert" tone="error">
          {String(error)}
        </Notice>
      </main>
    )
  }

  if (!wine) {
    return (
      <main className="wine-detail-view">
        <button
          className="wine-detail-view__back"
          onClick={onBack}
          type="button"
        >{t(returnViewLabel(returnView))}
        </button>
        <h1>{t("Wine not found")}</h1>
        <Notice role="alert" tone="warning">{t("This wine is not available in the active household.")}</Notice>
      </main>
    )
  }

  if (wine.merged_into_wine_id) {
    return (
      <main className="wine-detail-view">
        <Notice>{t("This catalog entry was merged. Opening the active wine…")}</Notice>
      </main>
    )
  }

  return (
    <main className="wine-detail-view">
      <button
        className="wine-detail-view__back"
        onClick={onBack}
        type="button"
      >{t(returnViewLabel(returnView))}
      </button>

      {movement && <MovementSheet key={JSON.stringify([householdId, userId, wineId])} intent={movement} close={() => launch(undefined)}
        householdId={householdId} userId={userId} deviceId={deviceId} canManage={canManageCellar} isOnline={isOnline} />}
      <header className="wine-detail-hero">
        <div id="current-wine"><WineIdentity wine={wine} heading="h1" /></div>
        <WineMaturitySummary householdId={householdId} userId={userId} wineId={wine.id} isOnline={isOnline} />
      </header>

      <details className="window-details">
        <summary>{t("Understand these dates")}</summary>
        {maturityKey != null && <WineMaturityPanel
          displayedWine={wine}
          stockVersion={JSON.stringify([holdings.map((row) => [row.location_id, row.quantity, row.revision, row.pending_delta]),
            placementInputs, placementStock.holdings.map((row) => [row.wine_id, row.location_id, row.quantity,
              row.authoritative_quantity, row.held_quantity, row.revision, row.pending_delta, row.recheck_required])])}
          stockPending={Boolean(placementLoading || placementError || placementStock.isLoading || placementStock.error ||
            placementInputs.some(row => row.placement_pending > 0)) || placementStockUnsettled(placementStock) ||
            pendingOperations.length > 0 || holdings.some(row => row.recheck_required)}
          userId={userId}
          canManageCellar={canManageCellar}
          bottleCount={holdings.reduce((n, row) => n + row.quantity, 0)}
          referenceKnowledge={knowledgeItems}
          householdId={householdId}
          isOnline={isOnline}
          key={`${wine.id}:${identityRevision}:${maturityKey}`}
          wineId={wine.id}
        />}
      </details>

      {!isOnline ? (
        <Notice tone="warning">{t("Offline · inventory actions remain available, but wine reference editing is disabled.")}</Notice>
      ) : null}

      {editMessage ? (
        <Notice role="status" tone="success">
          {editMessage}
        </Notice>
      ) : null}

      {editError ? (
        <Notice role="alert" tone="error">
          {editError}
        </Notice>
      ) : null}

      {operationMessage && !activeAction ? (
        <Notice role="status" tone="success">
          {operationMessage}
        </Notice>
      ) : null}

      {operationError && !activeAction ? (
        <Notice role="alert" tone="error">
          {operationError}
        </Notice>
      ) : null}

      <section
        aria-labelledby="wine-stock-heading"
        className="wine-detail-stock"
      >
        <div className="wine-detail-section-heading">
          <div>
            <h2 id="wine-stock-heading" aria-live="polite">
              {formatLocalizedNumber(totalBottles, language)} {t(totalBottles === 1 ? "bottle" : "bottles")} {t("in stock")}
            </h2>
            {pendingOperations.length > 0 && <small>{t("Pending")} · {pendingOperations.length}</small>}
            {!canManageCellar && <p>{t("Synchronized bottle quantities and storage locations. Only an Owner can add, move, or remove bottles.")}</p>}
            {elsewhere > 0 && <small>{t("{count} here", { count: String(totalBottles - elsewhere) })} · {t("{count} elsewhere", { count: String(elsewhere) })}</small>}
          </div>
          <small>{formatLocalizedNumber(occupied, language)} {t(occupied === 1 ? "physical position" : "physical positions")}</small>
        </div>

        {canManageCellar && !deviceId && locations.length > 0 ? (
          <Notice tone="warning">{t("Inventory actions will be available when device registration finishes.")}</Notice>
        ) : null}

        {canManageCellar && locations.length === 0 ? (
          <Notice tone="warning">{t("Create a cellar location before adding bottles.")}</Notice>
        ) : null}

        <MovementLinks allocations={allocations} launch={launch} wineId={wineId} />
        {positions.length === 0 ? (
          <p>{t("No bottles are currently held for this wine.")}</p>
        ) : (
          <div className="wine-detail-positions">
            {positions.map(holding => {
              const location = locationsById.get(holding.location_id)
              const amount = ownedQuantity(holding)
              const away = holding.away_quantity || holding.transit_quantity
              return <article className="wine-detail-position" key={holding.id}>
                <div className="wine-detail-position__summary">
                  <div>
                    <h3>{!!away && t("Origin") + " · "}{allLocationsById.has(holding.location_id) ? locationLabel(allLocationsById.get(holding.location_id)!) : holding.location_code}</h3>
                    {!inScope(holding) && <small>{t("Outside selected cellars")}</small>}
                  </div>
                  <div className="wine-detail-position__quantity">
                    <strong>{formatLocalizedNumber(amount, language)}</strong>
                    <span>{t(amount === 1 ? "bottle" : "bottles")}</span>
                    {holding.pending_operation_count > 0 && <small>{t("Pending")}</small>}
                  </div>
                  <StockBreakdown row={holding} />
                </div>
                {canManageCellar && inScope(holding) && location && <PositionActions row={holding} location={location}
                  describedBy="current-wine" userId={userId} deviceId={deviceId} disabled={submittingAction !== null}
                  launch={launch}>
                  <button type="button" disabled={!deviceId || submittingAction !== null}
                    aria-expanded={activeAction?.holdingId === holding.id}
                    onClick={() => selectAction(holding.id, "add", holding.location_id)}>{t("Add more")}</button>
                  {renderActionPanel(holding.id, holding)}
                </PositionActions>}
              </article>
            })}
          </div>
        )}
        {canManageCellar ? <button className="wine-detail-add"
            aria-controls={`wine-action-${DETAIL_ADD_ACTION_ID}`}
            aria-expanded={
              activeAction?.holdingId ===
                DETAIL_ADD_ACTION_ID &&
              activeAction.action === "add"
            }
            disabled={
              locations.length === 0 ||
              !deviceId ||
              submittingAction !== null
            }
            onClick={() =>
              selectAction(
                DETAIL_ADD_ACTION_ID,
                "add",
                locations[0]?.id ?? "",
              )
            }
            type="button"
          >＋ {t("Add bottles")}</button> : null}
        {renderActionPanel(DETAIL_ADD_ACTION_ID)}
      </section>

      {evidenceAvailable && <LibraryWineLink key={maturityKey} householdId={householdId} wineId={wine.id}
        vintage={wine.vintage} color={wine.color} formatMl={wine.format_ml}
        canLink={canManageCellar} onChanged={identityChanged} />}
      <details className="wine-detail-facts">
        <summary>{t("Wine facts")}</summary>
        <WineFactsPanel canManageCellar={canManageCellar} isOnline={isOnline} wine={wine} referenceKnowledge={knowledgeItems}
          knowledge={evidenceAvailable ? <WineLibraryKnowledge key={knowledgeKey} wine={wine} isOnline={isOnline} canCurate={canCurateSharedReference} canManageCellar={canManageCellar} onItems={acceptKnowledge} /> : undefined} />
      </details>

      <WineOverrideRecovery displayedWine={wine} wineId={wine.id} householdId={householdId} userId={userId} identityKey={maturityKey ?? null} isOnline={isOnline} canManageCellar={canManageCellar} />
      {isOnline && !evidenceAvailable && <Notice role="status" tone="warning">
        {t("Documentary authorization needs to be refreshed.")}
        <button type="button" onClick={library.refresh}>{t("Retry")}</button>
      </Notice>}
      {wineDishes.length > 0 && <section className="wine-detail-facts" aria-label={t("Documented pairings")}>
        <h2>{t("Documented pairings")}</h2>
        <ul>{wineDishes.map((item, index) => {
          const name = item.names[language] ?? item.sourceNames.find((label) => label.language === language)?.text ??
            Object.values(item.names)[0] ?? item.sourceNames[0]?.text
          if (!name) return null
          return <li key={item.id ?? index}>
            {item.id && onOpenPairing ? <button type="button" onClick={() => {
              const offlineLeases = dishSnapshot ? bindOfflineDishLeases(item.offlineLabels, item.id!,
                { userId, householdId, wineId, wine, sessionToken: library.identity_tokens?.[wineId] }, dishSnapshot.started, dishConnection.epoch,
                library.version ? JSON.stringify([library.version, library.pairing_version]) : "") : []
              setPairingRequest({ dishId: item.id!, wineId, offlineLeases })
              onOpenPairing()
            }}>{name}</button> : <span>{name}</span>}
            {item.pairing.polarity === "avoid" || item.pairing.polarity === "conflict" ?
              <small> · {t(item.pairing.polarity === "avoid" ? "Pairing discouraged" : "Conflicting pairing evidence")}</small> : null}
            {item.pairing.polarity === "unresolved" && <small> · {t("Preparation not identified")}</small>}
            <details><summary>{t("Why this pairing?")}</summary><DocumentedPairingReasons pairing={item.pairing} /></details>
          </li>
        })}</ul>
      </section>}
      <WinePersonalGuidancePanel householdId={householdId} userId={userId} displayedWine={wine} canManageCellar={canManageCellar} isOnline={isOnline} wineId={wine.id} identityKey={maturityKey ?? null} referenceKnowledge={knowledgeItems} />

      <details className="wine-detail-advanced">
        <summary>{t("Detailed information and changes")}</summary>
      <section
        aria-labelledby="wine-reference-heading"
        className="wine-detail-reference"
      >
        <div className="wine-detail-section-heading">
          <div>
            <h2 id="wine-reference-heading">{t("Wine reference")}</h2>
            <p>{t("Identity and metadata synchronized for this wine.")}</p>
          </div>

          {canManageCellar && !isEditing ? (
            <button
              disabled={!isOnline}
              onClick={startEditing}
              title={
                isOnline
                  ? undefined
                  : "Reconnect before editing"
              }
              type="button"
            >{t("Edit wine")}</button>
          ) : null}
        </div>

        {canManageCellar && isEditing ? (
          <form
            className="wine-detail-edit-form"
            onSubmit={(event) => void saveWine(event)}
          >
            <label>{t("Producer / winery")}<input
                disabled={isSaving}
                onChange={(event) =>
                  setEditProducer(event.target.value)
                }
                required
                value={editProducer}
              />
            </label>

            <label>{t("Cuvée")}<input
                disabled={isSaving}
                onChange={(event) =>
                  setEditCuvee(event.target.value)
                }
                required
                value={editCuvee}
              />
            </label>

            <label>{t("Vintage")}<input
                disabled={isSaving}
                inputMode="numeric"
                onChange={(event) =>
                  setEditVintage(event.target.value)
                }
                placeholder={t("NV")}
                value={editVintage}
              />
            </label>

            <label>{t("Color")}<input
                disabled={isSaving}
                onChange={(event) =>
                  setEditColor(event.target.value)
                }
                required
                value={editColor}
              />
            </label>

            <label>{t("Appellation")}<input
                disabled={isSaving}
                onChange={(event) =>
                  setEditAppellation(event.target.value)
                }
                placeholder={t("Optional")}
                value={editAppellation}
              />
            </label>

            <label>{t("Bottle format (ml)")}<input
                disabled={isSaving}
                inputMode="numeric"
                min="1"
                onChange={(event) =>
                  setEditFormatMl(event.target.value)
                }
                required
                step="1"
                type="number"
                value={editFormatMl}
              />
            </label>

            <div className="wine-detail-edit-form__buttons">
              <button
                disabled={!isOnline || isSaving}
                type="submit"
              >
                {isSaving ? "Saving…" : "Save wine"}
              </button>

              <button
                disabled={isSaving}
                onClick={() => {
                  setIsEditing(false)
                  setEditError(null)
                }}
                type="button"
              >{t("Cancel")}</button>
            </div>
          </form>
        ) : (
          <dl className="wine-detail-metadata">
            <div>
              <dt>{t("Producer")}</dt>
              <dd>{wine.producer}</dd>
            </div>
            <div>
              <dt>{t("Cuvée")}</dt>
              <dd>{wine.cuvee}</dd>
            </div>
            <div>
              <dt>{t("Vintage")}</dt>
              <dd>{wine.vintage ?? t("NV")}</dd>
            </div>
            <div>
              <dt>{t("Color")}</dt>
              <dd>{t(wine.color)}</dd>
            </div>
            <div>
              <dt>{t("Appellation")}</dt>
              <dd>{wine.appellation ?? "—"}</dd>
            </div>
            <div>
              <dt>{t("Format")}</dt>
              <dd>{formatWineVolume(wine.format_ml)}</dd>
            </div>
          </dl>
        )}

        {canManageCellar && !isEditing ? (
          <details className="wine-detail-identity-tools"><summary>{t("Identity and ageing group")}</summary><WineReferenceMatchReview
            isOnline={isOnline}
            key={`${wine.id}:${identityRevision}`}
            wine={wine}
          />
          <WineIdentityReviewPanel
            compact
            initialWineId={wine.id}
            isOnline={isOnline}
            key={`identity:${wine.id}`}
            onChanged={identityChanged}
            wines={[wine]}
          />
          <WineAgeingGroupReviewPanel
            isOnline={isOnline}
            key={`ageing:${wine.id}`}
            onChanged={identityChanged}
            revision={identityRevision}
            wineId={wine.id}
          /></details>
        ) : null}
      </section>

      {canManageCellar ? <WineAcquisitionsPanel householdId={householdId} isOnline={isOnline} key={wine.id} wineId={wine.id} /> : null}

      {canManageCellar && wine.wine_reference_type === "release" && wine.vintage !== null
        && wine.format_ml > 0 ? <SharedWindowCandidatePanel
          formatMl={wine.format_ml}
          isOnline={isOnline}
          key={`${wine.id}:${identityRevision}:candidate`}
          vintage={wine.vintage}
          wineId={wine.id}
        /> : null}

      </details>
    </main>
  )
}
