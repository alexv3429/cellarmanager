import { useQuery } from "@powersync/react"
import {
  type FormEvent,
  useEffect,
  useMemo,
  useState,
} from "react"

import { type InventoryReturn } from "../data/inventoryBrowsing"
import { maturitySourceLabel } from "../data/wineMaturity"
import { InventoryFilters } from "./InventoryFilters"
import { useInventoryBrowse } from "./useInventoryBrowse"
import { matchesSearch } from "../data/searchFilters"
import {
  parseInventoryActionQuantity,
  toggleInventoryHoldingAction,
  type ActiveInventoryHoldingAction,
  type InventoryHoldingAction,
} from "../data/inventoryActionForms"
import {
  type AuthoritativeHolding,
  type InventoryLocation,
  type InventoryOperation,
  type ProjectedHolding,
  projectHoldings,
} from "../data/inventoryProjection"
import {
  cleanWineText,
  findExactWine,
  findMatchingWines,
  formatWineVolume,
  getAppellationSuggestions,
  getAreaSuggestions,
  getCuveeSuggestions,
  getProducerSuggestions,
  getVintageSuggestions,
  parseWineFormatMl,
  parseWineVintage,
  type WineCatalogEntry,
} from "../data/wineCatalog"
import type {
  RegisteredDevicesState,
} from "../devices/useRegisteredDevices"
import {
  queueAdd,
  queueMove,
  queueRemove,
  type QueueAddInput,
  type QueueMoveInput,
  type QueueRemoveInput,
  type RemoveReason,
} from "../data/powersync/inventoryOperations"
import { InventoryActionPanel, InventoryConfirmation } from "./InventoryActionPanel"
import { Notice } from "./Notice"
import { CapturePhotosPanel } from "./CapturePhotosPanel"
import { LocationQrScanner } from "./LocationQrScanner"
import { WineBarcodePanel } from "./WineBarcodePanel"
import { useLanguage } from "../i18n/useLanguage"
import { formatLocalizedNumber } from "../i18n/formatting"

interface HoldingsViewProps {
  userId: string
  householdId: string
  isOnline: boolean
  canManageInventory: boolean
  deviceRegistration: RegisteredDevicesState
  returning?: InventoryReturn | null
  onOpenWine: (wineId: string, snapshot?: InventoryReturn) => void
}

type HoldingRow = ProjectedHolding

interface InventoryLocationRow extends InventoryLocation {
  cellar_id: string
  cellar_name: string
}

const HOLDINGS_QUERY = `
  select
    h.id,
    h.household_id,
    h.wine_id,
    h.location_id,
    w.producer,
    w.cuvee,
    w.vintage,
    w.color,
    w.appellation,
    w.area,
    w.format_ml,
    l.code as location_code,
    h.quantity,
    h.revision
  from holdings h
  join wines w on w.id = h.wine_id
  join locations l on l.id = h.location_id
  where h.household_id = ?
  order by
    w.producer,
    w.cuvee,
    w.vintage,
    l.code
`

const LOCATIONS_QUERY = `
  select
    l.id,
    l.household_id,
    l.cellar_id,
    l.code,
    c.name as cellar_name
  from locations l
  join cellars c on c.id = l.cellar_id
  where l.household_id = ?
    and coalesce(l.is_active, 1) = 1
    and coalesce(c.is_active, 1) = 1
  order by
    c.name,
    coalesce(l.display_order, 2147483647),
    l.code
`

const WINE_CATALOG_QUERY = `
  select
    id,
    household_id,
    producer,
    cuvee,
    vintage,
    color,
    appellation,
    area,
    format_ml
  from wines
  where household_id = ?
    and merged_into_wine_id is null
  order by producer, cuvee, vintage
`

const PENDING_OPERATIONS_QUERY = `
  select
    id,
    household_id,
    operation_type,
    wine_id,
    wine_producer,
    wine_cuvee,
    wine_vintage,
    wine_color,
    wine_appellation,
    wine_area,
    wine_format_ml,
    source_location_id,
    destination_location_id,
    quantity,
    status
  from inventory_operations
  where household_id = ?
    and status = 'PENDING'
    and operation_type in ('ADD', 'MOVE', 'REMOVE')
`

function locationLabel(
  location: InventoryLocationRow,
): string {
  return `${location.cellar_name} / ${location.code}`
}

export function HoldingsView({
  userId,
  householdId,
  isOnline,
  canManageInventory,
  deviceRegistration,
  onOpenWine,
  returning,
}: HoldingsViewProps) {

  const { language, t } = useLanguage()
  const {
    data: authoritativeHoldings,
    error: holdingsError,
    isLoading: holdingsLoading,
    isFetching,
  } = useQuery<AuthoritativeHolding>(
    HOLDINGS_QUERY,
    [householdId],
  )

  const {
    data: locations,
    error: locationsError,
    isLoading: locationsLoading,
  } = useQuery<InventoryLocationRow>(
    LOCATIONS_QUERY,
    [householdId],
  )

  const {
    data: wines,
    error: winesError,
    isLoading: winesLoading,
  } = useQuery<WineCatalogEntry>(
    WINE_CATALOG_QUERY,
    [householdId],
  )

  const {
    data: pendingOperations,
    error: pendingOperationsError,
    isLoading: pendingOperationsLoading,
  } = useQuery<InventoryOperation>(
    PENDING_OPERATIONS_QUERY,
    [householdId],
  )

  const holdings = useMemo(
    () =>
      projectHoldings({
        holdings: authoritativeHoldings,
        locations,
        operations: pendingOperations,
        wines,
      }),
    [
      authoritativeHoldings,
      locations,
      pendingOperations,
      wines,
    ],
  )

  const locationsById = useMemo(
    () =>
      new Map(
        locations.map((location) => [
          location.id,
          location,
        ]),
      ),
    [locations],
  )

  const pendingNewWineIds = useMemo(
    () =>
      new Set(
        pendingOperations
          .filter(
            (operation) =>
              operation.operation_type === "ADD" &&
              operation.status === "PENDING" &&
              Boolean(operation.wine_producer) &&
              Boolean(operation.wine_cuvee),
          )
          .map((operation) => operation.wine_id),
      ),
    [pendingOperations],
  )

  const error =
    holdingsError ??
    locationsError ??
    winesError ??
    pendingOperationsError

  const isLoading =
    holdingsLoading ||
    locationsLoading ||
    winesLoading ||
    pendingOperationsLoading

  const { browse, update, visible: visibleHoldings, overview, waiting, failed, more } =
    useInventoryBrowse(householdId, holdings, locationsById, isOnline, isLoading, returning)
  const [showAdd, setShowAdd] = useState(false)
  const [savedSearch, setSavedSearch] = useState("")
  const colors = useMemo(() => [...new Set(holdings.map((row) => row.color))].sort(), [holdings])
  const [addLocationId, setAddLocationId] = useState("")
  const [scanningLocation, setScanningLocation] = useState(false)
  const [scanningMoveHoldingId, setScanningMoveHoldingId] = useState<string | null>(null)
  const [scannedLocationLabel, setScannedLocationLabel] = useState("")

  useEffect(() => {
    setAddLocationId("")
    setScannedLocationLabel("")
    setScanningLocation(false)
    setScanningMoveHoldingId(null)
  }, [householdId])

  const visibleBottleCount = visibleHoldings.reduce((sum, row) => sum + row.quantity, 0)
  const visibleWineCount = new Set(visibleHoldings.filter((row) => row.quantity > 0).map((row) => row.wine_id)).size
  const savedMatches = useMemo(() => savedSearch.trim() ? wines.filter((wine) =>
    wine.household_id === householdId && !wine.merged_into_wine_id &&
    matchesSearch([wine.producer, wine.cuvee, wine.appellation, wine.area, wine.vintage ?? "NV",
      t(wine.color), wine.color, formatWineVolume(wine.format_ml)], savedSearch)) : [],
    [householdId, savedSearch, t, wines])

  const [addProducer, setAddProducer] = useState("")
  const [addCuvee, setAddCuvee] = useState("")
  const [addVintage, setAddVintage] = useState("")
  const [addColor, setAddColor] = useState("")
  const [addAppellation, setAddAppellation] = useState("")
  const [addArea, setAddArea] = useState("")
  const [addFormatMl, setAddFormatMl] = useState("750")
  const [addQuantity, setAddQuantity] = useState("1")
  const [adding, setAdding] = useState(false)
  const [capturePrefillMessage, setCapturePrefillMessage] = useState("")
  const [captureWineChoice, setCaptureWineChoice] = useState<{ kind: "existing"; wineId: string } | { kind: "new" } | null>(null)
  const [activeCaptureSessionId, setActiveCaptureSessionId] = useState<string | null>(null)
  const [completedCaptureSessionIds, setCompletedCaptureSessionIds] = useState<string[]>([])
  const [batchQueuedCount, setBatchQueuedCount] = useState(0)
  const [addEntryMode, setAddEntryMode] = useState<"choose" | "photo" | "manual" | "saved">("choose")

  function chooseSavedWine(wine: WineCatalogEntry) {
    if (!showAdd) setAddLocationId(browse.locationId ?? "")
    setAddProducer(wine.producer)
    setAddCuvee(wine.cuvee)
    setAddVintage(wine.vintage === null ? "" : String(wine.vintage))
    setAddColor(wine.color)
    setAddAppellation(wine.appellation ?? "")
    setAddArea(wine.area ?? "")
    setAddFormatMl(String(wine.format_ml))
    setCaptureWineChoice({ kind: "existing", wineId: wine.id })
    setCapturePrefillMessage("")
    setActiveCaptureSessionId(null)
    setAddEntryMode("saved")
    setShowAdd(true)
    setActiveHoldingAction(null)
    setAddQuantity("1")
    setSavedSearch("")
    window.requestAnimationFrame(() => {
      document.querySelector(".inventory-add-panel .add-bottles-form")?.scrollIntoView?.({ block: "nearest" })
    })
  }

  const applyCapturePrefill = (details: {
    captureSessionId: string
    wineId?: string
    producer: string
    cuvee: string
    vintage: number | null
    color: string
    appellation: string
    area: string
    formatMl: number | null
  }) => {
    setAddProducer(details.producer)
    setAddCuvee(details.cuvee)
    setAddVintage(details.vintage === null ? "" : String(details.vintage))
    setAddColor(details.color)
    setAddAppellation(details.appellation)
    setAddArea(details.area)
    setAddFormatMl(details.formatMl === null ? "" : String(details.formatMl))
    setAddEntryMode("manual")
    setActiveCaptureSessionId(details.captureSessionId)
    setCaptureWineChoice(details.wineId ? { kind: "existing", wineId: details.wineId } : null)
    setCapturePrefillMessage(t("Reviewed wine details were copied into the bottle form. Nothing has been added yet."))
    window.setTimeout(() => {
      document.querySelector<HTMLInputElement>(".add-bottles-form input")?.focus({ preventScroll: true })
      document.querySelector(".add-bottles-form")?.scrollIntoView?.({ behavior: "smooth", block: "nearest" })
    }, 0)
  }

  const selectedAddLocationId = addLocationId || (locations.length === 1 ? locations[0].id : "")

  const selectedAddLocation = locations.find(
    (location) => location.id === selectedAddLocationId,
  )

  const selectedAddHouseholdId = householdId

  const cleanedAddProducer = cleanWineText(addProducer)
  const cleanedAddCuvee = cleanWineText(addCuvee)

  let parsedAddVintage: number | null = null
  let addVintageError: string | null = null

  try {
    parsedAddVintage = parseWineVintage(addVintage)
  } catch (caughtError: unknown) {
    addVintageError =
      caughtError instanceof Error
        ? caughtError.message
        : "Invalid vintage"
  }

  let parsedAddFormatMl = 750
  let addFormatError: string | null = null

  try {
    parsedAddFormatMl = parseWineFormatMl(addFormatMl)
  } catch (caughtError: unknown) {
    addFormatError =
      caughtError instanceof Error
        ? caughtError.message
        : "Invalid bottle format"
  }

  const matchingWineCandidates =
    cleanedAddProducer.length > 0 &&
    cleanedAddCuvee.length > 0 &&
    addColor.length > 0 &&
    addVintageError === null &&
    addFormatError === null
      ? findMatchingWines(
          wines,
          selectedAddHouseholdId,
          cleanedAddProducer,
          cleanedAddCuvee,
          parsedAddVintage,
          addColor,
          parsedAddFormatMl,
        )
      : []

  const matchingWine = matchingWineCandidates.length === 1 ? matchingWineCandidates[0] : undefined

  const chosenCaptureWine = captureWineChoice?.kind === "existing"
    ? matchingWineCandidates.find((wine) => wine.id === captureWineChoice.wineId)
    : undefined
  const addWineIdentityReady = cleanedAddProducer.length > 0 && cleanedAddCuvee.length > 0
    && addColor.length > 0 && addVintageError === null && addFormatError === null
  const captureCreatesWine = captureWineChoice?.kind === "new" && addWineIdentityReady
    && matchingWineCandidates.length === 0
  const captureChoiceRequired = addEntryMode === "saved" || capturePrefillMessage.length > 0 || matchingWineCandidates.length > 1
  const captureChoiceUnresolved = captureChoiceRequired && !chosenCaptureWine && !captureCreatesWine
  const ambiguousWineIdentity =
    matchingWineCandidates.length > 1 && !chosenCaptureWine

  const suggestionWines = addEntryMode === "manual" ? wines : []
  const producerSuggestions = getProducerSuggestions(
    suggestionWines,
    selectedAddHouseholdId,
  )

  const cuveeSuggestions = getCuveeSuggestions(
    suggestionWines,
    selectedAddHouseholdId,
    addProducer,
  )

  const vintageSuggestions = getVintageSuggestions(
    suggestionWines,
    selectedAddHouseholdId,
    addProducer,
    addCuvee,
  )

  const appellationSuggestions = getAppellationSuggestions(
    suggestionWines,
    selectedAddHouseholdId,
    addProducer,
    addCuvee,
  )

  const areaSuggestions = getAreaSuggestions(
    suggestionWines,
    selectedAddHouseholdId,
    addProducer,
    addCuvee,
  )

  const [activeHoldingAction, setActiveHoldingAction] =
    useState<ActiveInventoryHoldingAction | null>(null)

  const [holdingActionQuantity, setHoldingActionQuantity] =
    useState("1")

  const [moveDestinationId, setMoveDestinationId] =
    useState("")

  const [holdingRemoveReason, setHoldingRemoveReason] =
    useState<RemoveReason>("DRANK")

  const [submittingHoldingAction, setSubmittingHoldingAction] =
    useState<InventoryHoldingAction | null>(null)

  const [operationMessage, setOperationMessage] =
    useState<string | null>(null)

  const [operationError, setOperationError] =
    useState<string | null>(null)

  useEffect(() => {
    setActiveHoldingAction(null)
    setHoldingActionQuantity("1")
    setMoveDestinationId("")
    setHoldingRemoveReason("DRANK")
    setSubmittingHoldingAction(null)
  }, [householdId])

  function selectHoldingAction(
    holdingId: string,
    action: InventoryHoldingAction,
  ) {
    const nextAction = toggleInventoryHoldingAction(
      activeHoldingAction,
      holdingId,
      action,
    )

    setActiveHoldingAction(nextAction)
    setScanningMoveHoldingId(null)

    if (nextAction) {
      setOperationMessage(null)
      setOperationError(null)
      setHoldingActionQuantity("1")
      setMoveDestinationId("")
      setHoldingRemoveReason("DRANK")
    }
  }

  async function handleAdd(
    event: FormEvent<HTMLFormElement>,
  ) {
    event.preventDefault()
    setOperationMessage(null)
    setOperationError(null)

    if (!selectedAddLocation) {
      setOperationError(t("Select a destination location"))
      return
    }

    if (
      cleanedAddProducer.length === 0 ||
      cleanedAddCuvee.length === 0
    ) {
      setOperationError(
        t("Producer and cuvée are required"),
      )
      return
    }

    if (addVintageError !== null) {
      setOperationError(addVintageError)
      return
    }

    if (addColor.length === 0) {
      setOperationError(t("Select a wine color"))
      return
    }

    if (addFormatError !== null) {
      setOperationError(addFormatError)
      return
    }

    if (captureChoiceUnresolved || (addEntryMode === "saved" && !chosenCaptureWine)) {
      setOperationError(t("Choose an existing wine or confirm a new one before adding bottles."))
      return
    }

    if (ambiguousWineIdentity) {
      setOperationError(
        t("Multiple catalog wines share this identity. Select the existing reference explicitly before adding stock."),
      )
      return
    }

    const quantity = Number(addQuantity)

    if (
      !Number.isInteger(quantity) ||
      quantity <= 0
    ) {
      setOperationError(
        t("Quantity must be a positive integer"),
      )
      return
    }

    const deviceId =
      deviceRegistration.deviceIdByHousehold[
        selectedAddLocation.household_id
      ]

    if (!deviceId) {
      setOperationError(
        t("This browser is not registered for this household yet"),
      )
      return
    }

    const existingWine = captureChoiceRequired ? chosenCaptureWine : findExactWine(
      wines,
      selectedAddLocation.household_id,
      cleanedAddProducer,
      cleanedAddCuvee,
      parsedAddVintage,
      addColor,
      parsedAddFormatMl,
    )

    const add: QueueAddInput = existingWine
      ? {
          householdId: selectedAddLocation.household_id,
          deviceId,
          userId,
          wineId: existingWine.id,
          destinationLocationId: selectedAddLocation.id,
          quantity,
        }
      : {
          householdId: selectedAddLocation.household_id,
          deviceId,
          userId,
          wineId: crypto.randomUUID(),
          destinationLocationId: selectedAddLocation.id,
          quantity,
          wineProducer: cleanedAddProducer,
          wineCuvee: cleanedAddCuvee,
          wineVintage: parsedAddVintage,
          wineColor: addColor,
          wineAppellation:
            cleanWineText(addAppellation) || null,
          wineArea: cleanWineText(addArea) || null,
          wineFormatMl: parsedAddFormatMl,
        }

    setAdding(true)

    try {
      await queueAdd(add)
      setOperationMessage(t("Addition saved locally · {count} · {wine}", {
        count: String(quantity), wine: cleanedAddProducer + " · " + cleanedAddCuvee,
      }))

      setSavedSearch("")
      if (!activeCaptureSessionId) {
        setAddEntryMode("choose")
        setShowAdd(false)
      }
      setAddProducer("")
      setAddCuvee("")
      setAddVintage("")
      setAddColor("")
      setAddAppellation("")
      setAddArea("")
      setAddFormatMl("750")
      setAddQuantity("1")
      setCaptureWineChoice(null)
      setCapturePrefillMessage("")
      if (captureChoiceRequired && activeCaptureSessionId) {
        setCompletedCaptureSessionIds((current) => current.includes(activeCaptureSessionId)
          ? current : [...current, activeCaptureSessionId])
        setActiveCaptureSessionId(null)
        setBatchQueuedCount((current) => current + 1)
        setAddEntryMode("photo")
      }
    } catch (caughtError: unknown) {
      setOperationError(
        caughtError instanceof Error
          ? caughtError.message
          : "Unable to queue add",
      )
    } finally {
      setAdding(false)
    }
  }

  async function handleAddMore(
    holding: HoldingRow,
    quantity: number,
  ) {
    setOperationMessage(null)
    setOperationError(null)

    const deviceId =
      deviceRegistration.deviceIdByHousehold[
        holding.household_id
      ]

    if (!deviceId) {
      setOperationError(
        t("This browser is not registered for this household yet"),
      )
      return
    }

    const add: QueueAddInput = {
      householdId: holding.household_id,
      deviceId,
      userId,
      wineId: holding.wine_id,
      destinationLocationId: holding.location_id,
      quantity,
    }

    setSubmittingHoldingAction("add")

    try {
      await queueAdd(add)
      setActiveHoldingAction(null)
      setOperationMessage(t("Addition saved locally · {count} · {wine}", {
        count: String(quantity), wine: holding.cuvee,
      }))
      setHoldingActionQuantity("1")
    } catch (caughtError: unknown) {
      setOperationError(
        caughtError instanceof Error
          ? caughtError.message
          : "Unable to queue add",
      )
    } finally {
      setSubmittingHoldingAction(null)
    }
  }

  async function handleMove(
    holding: HoldingRow,
    quantity: number,
    destinationLocationId: string,
  ) {
    setOperationMessage(null)
    setOperationError(null)

    const destination = locations.find(
      (location) =>
        location.household_id === holding.household_id &&
        location.id !== holding.location_id &&
        location.id === destinationLocationId,
    )

    const deviceId =
      deviceRegistration.deviceIdByHousehold[
        holding.household_id
      ]

    if (!destination) {
      setOperationError(t("Select a destination location"))
      return
    }

    if (!deviceId) {
      setOperationError(
        t("This browser is not registered for this household yet"),
      )
      return
    }

    const move: QueueMoveInput = {
      householdId: holding.household_id,
      deviceId,
      userId,
      wineId: holding.wine_id,
      sourceLocationId: holding.location_id,
      destinationLocationId,
      quantity,
    }

    setSubmittingHoldingAction("move")

    try {
      await queueMove(move)
      setActiveHoldingAction(null)
      setOperationMessage(t("Move saved locally · {count} · {wine}", {
        count: String(quantity), wine: holding.cuvee,
      }))
      setHoldingActionQuantity("1")
    } catch (caughtError: unknown) {
      setOperationError(
        caughtError instanceof Error
          ? caughtError.message
          : "Unable to queue move",
      )
    } finally {
      setSubmittingHoldingAction(null)
    }
  }

  async function handleRemove(
    holding: HoldingRow,
    quantity: number,
    removeReason: RemoveReason,
  ) {
    setOperationMessage(null)
    setOperationError(null)

    const deviceId =
      deviceRegistration.deviceIdByHousehold[
        holding.household_id
      ]

    if (!deviceId) {
      setOperationError(
        t("This browser is not registered for this household yet"),
      )
      return
    }

    const remove: QueueRemoveInput = {
      householdId: holding.household_id,
      deviceId,
      userId,
      wineId: holding.wine_id,
      sourceLocationId: holding.location_id,
      quantity,
      removeReason,
    }

    setSubmittingHoldingAction("remove")

    try {
      await queueRemove(remove)
      setActiveHoldingAction(null)
      setOperationMessage(t("Removal saved locally · {count} · {wine}", {
        count: String(quantity), wine: holding.cuvee,
      }))
      setHoldingActionQuantity("1")
    } catch (caughtError: unknown) {
      setOperationError(
        caughtError instanceof Error
          ? caughtError.message
          : "Unable to queue removal",
      )
    } finally {
      setSubmittingHoldingAction(null)
    }
  }

  return (
    <main className="inventory-view">
      <header className="inventory-heading">
        <h1>{t("My cellar")}</h1>
        <button type="button" className="inventory-add-toggle" aria-expanded={showAdd}
          aria-controls="inventory-add" disabled={adding || submittingHoldingAction !== null} onClick={() => {
            if (showAdd && addEntryMode === "photo") setAddEntryMode("choose")
            setShowAdd(!showAdd)
            if (!showAdd) {
              setActiveHoldingAction(null)
              setOperationMessage(null)
              setOperationError(null)
              if (addEntryMode === "choose") setAddLocationId(browse.locationId ?? "")
            }
          }}>
          {showAdd ? t("Close") : "+ " + t("Add")}
        </button>
      </header>

      {isLoading ? (
        <Notice>{t("Opening local database…")}</Notice>
      ) : null}

      {isFetching && !isLoading ? (
        <Notice>{t("Refreshing holdings…")}</Notice>
      ) : null}

      {error ? (
        <Notice role="alert" tone="error">
          {String(error)}
        </Notice>
      ) : null}

      {operationMessage && !activeHoldingAction ? (
        <InventoryConfirmation message={operationMessage} dismiss={setOperationMessage} />
      ) : null}

      {operationError && !activeHoldingAction ? (
        <Notice role="alert" tone="error">
          {operationError}
        </Notice>
      ) : null}

      {scannedLocationLabel ? (
        <Notice role="status" tone="success">
          {t("Location selected: {location}. It is preselected for adding bottles; no stock has changed.", { location: scannedLocationLabel })}
        </Notice>
      ) : null}

      {scanningLocation ? (
        <LocationQrScanner
          householdId={householdId}
          locationIds={locations.map((location) => location.id)}
          onClose={() => setScanningLocation(false)}
          onScanned={(locationId) => {
            const location = locations.find((item) => item.id === locationId)
            if (!location) return
            setActiveHoldingAction(null)
            update({ search: "", cellarIds: [location.cellar_id], locationId: location.id, color: "", ready: false })
            setAddLocationId(location.id)
            setScannedLocationLabel(locationLabel(location))
            setScanningLocation(false)
          }}
        />
      ) : null}

      <div id="inventory-add" className="inventory-add-panel" hidden={!showAdd}>
        {addEntryMode === "choose" ? (
          <div className="inventory-add-methods" aria-label={t("Choose how to add bottles")}>
            <h3>{t("Choose how to add bottles")}</h3>
            <div className="inventory-saved-search">
              <label>{t("Add a wine from your catalog")}
                <input type="search" value={savedSearch} placeholder={t("Producer, cuvée, vintage…")}
                  onChange={(event) => setSavedSearch(event.target.value)} />
              </label>
              {savedMatches.slice(0, 6).map((wine) => (
                <button type="button" key={wine.id}
                  onClick={() => chooseSavedWine(wine)}>
                  {wine.producer} · {wine.cuvee} · {wine.vintage ?? t("NV")}
                  <small>{[wine.appellation, t(wine.color), formatWineVolume(wine.format_ml)].filter(Boolean).join(" · ")}</small>
                </button>
              ))}
              {savedMatches.length > 6 ? <small>{t("Refine your search to see other wines.")}</small> : null}
              {savedSearch.trim() && !savedMatches.length && !winesLoading ? <small>{t("No matching wine. Use a photo or enter it below.")}</small> : null}
            </div>
            {canManageInventory ? (
              <button type="button" onClick={() => setAddEntryMode("photo")}>
                {t("Use a label photo")}
              </button>
            ) : null}
            <button type="button" className="button-secondary" onClick={() => {
              setAddEntryMode("manual")
              setActiveCaptureSessionId(null)
              setCapturePrefillMessage("")
              setCaptureWineChoice(null)
            }}>
              {t("Enter details manually")}
            </button>
          </div>
        ) : (
          <button type="button" className="button-secondary inventory-add-method-back" onClick={() => {
            setAddEntryMode("choose")
            setBatchQueuedCount(0)
            setActiveCaptureSessionId(null)
            setCapturePrefillMessage("")
            setCaptureWineChoice(null)
          }}>
            {t("Change entry method")}
          </button>
        )}

        {canManageInventory && addEntryMode === "photo" && batchQueuedCount > 0 ? (
          <div className="inventory-batch-progress" role="status">
            <p>{t("Additions queued in this batch: {count}. Photograph the next bottle, or finish for now.", { count: String(batchQueuedCount) })}</p>
            <button type="button" className="button-secondary" onClick={() => {
              setBatchQueuedCount(0)
              setAddEntryMode("choose")
            }}>{t("Finish for now")}</button>
          </div>
        ) : null}

        {canManageInventory && addEntryMode === "photo" ? (
          <CapturePhotosPanel
            householdId={householdId}
            isOnline={isOnline}
            userId={userId}
            wines={wines}
            completedSessionIds={completedCaptureSessionIds}
            onUseReviewedDetails={applyCapturePrefill}
          />
        ) : null}

        {addEntryMode === "manual" && capturePrefillMessage ? <Notice role="status" tone="success">{capturePrefillMessage}</Notice> : null}

      {addEntryMode === "manual" || addEntryMode === "saved" ? <form className="add-bottles-form" onSubmit={(event) => void handleAdd(event)}>
        {addEntryMode === "saved" ? <p>
          <strong>{addProducer} · {addCuvee} · {addVintage || t("NV")}</strong>
          <br />{[addAppellation, t(addColor), formatWineVolume(parsedAddFormatMl)].filter(Boolean).join(" · ")}
          {!chosenCaptureWine ? <span role="alert">{t("Select the wine again. Its catalog entry has changed.")}</span> : null}
        </p> : <>
        <label>{t("Producer / winery")}<input
            list="add-producer-suggestions"
            onChange={(event) =>
              setAddProducer(event.target.value)
            }
            required
            value={addProducer}
          />
        </label>

        <datalist id="add-producer-suggestions">
          {producerSuggestions.map((producer) => (
            <option key={producer} value={producer} />
          ))}
        </datalist>

        <label>{t("Cuvée")}<input
            list="add-cuvee-suggestions"
            onChange={(event) =>
              setAddCuvee(event.target.value)
            }
            required
            value={addCuvee}
          />
        </label>

        <datalist id="add-cuvee-suggestions">
          {cuveeSuggestions.map((cuvee) => (
            <option key={cuvee} value={cuvee} />
          ))}
        </datalist>

        <label>{t("Vintage")}<input
            inputMode="numeric"
            list="add-vintage-suggestions"
            onChange={(event) =>
              setAddVintage(event.target.value)
            }
            placeholder={t("NV")}
            value={addVintage}
          />
        </label>

        <datalist id="add-vintage-suggestions">
          {vintageSuggestions.map((vintage) => (
            <option
              key={vintage}
              value={String(vintage)}
            />
          ))}
        </datalist>

        <label>{t("Color")}<select
            onChange={(event) =>
              setAddColor(event.target.value)
            }
            required
            value={addColor}
          >
            <option value="">{t("Select color…")}</option>
            <option value="red">{t("Red")}</option>
            <option value="white">{t("White")}</option>
            <option value="rose">{t("Rosé")}</option>
            <option value="sparkling">{t("Sparkling")}</option>
            <option value="other">{t("Other")}</option>
          </select>
        </label>

        <label>{t("Appellation")}<input
            list="add-appellation-suggestions"
            onChange={(event) =>
              setAddAppellation(event.target.value)
            }
            placeholder={t("Optional")}
            value={addAppellation}
          />
        </label>

        <datalist id="add-appellation-suggestions">
          {appellationSuggestions.map((appellation) => (
            <option
              key={appellation}
              value={appellation}
            />
          ))}
        </datalist>

        <label>{t("Area / region")}<input
            list="add-area-suggestions"
            onChange={(event) =>
              setAddArea(event.target.value)
            }
            placeholder={t("Optional")}
            value={addArea}
          />
        </label>

        <datalist id="add-area-suggestions">
          {areaSuggestions.map((area) => (
            <option key={area} value={area} />
          ))}
        </datalist>

        <label>{t("Bottle format (ml)")}<input
            inputMode="numeric"
            list="add-format-suggestions"
            min="1"
            onChange={(event) =>
              setAddFormatMl(event.target.value)
            }
            required
            step="1"
            type="number"
            value={addFormatMl}
          />
        </label>

        <datalist id="add-format-suggestions">
          <option value="500">{t("50 cl")}</option>
          <option value="750">{t("75 cl")}</option>
          <option value="1500">{t("150 cl / magnum")}</option>
        </datalist>

        {captureChoiceRequired ? (
          <fieldset className="capture-wine-target">
            <legend>{t("Choose the wine for these bottles")}</legend>
            {matchingWineCandidates.length > 0 ? (
              <>
                <p>{t("Choose the exact wine already in your catalogue. Its saved details will not be changed by adding stock.")}</p>
                {matchingWineCandidates.map((wine) => (
                  <label className="capture-wine-target__choice" key={wine.id}>
                    <input
                      type="radio"
                      name="capture-wine-target"
                      checked={chosenCaptureWine?.id === wine.id}
                      onChange={() => setCaptureWineChoice({ kind: "existing", wineId: wine.id })}
                    />
                    <span>
                      <strong>{wine.producer} — {wine.cuvee} · {wine.vintage ?? t("NV")} · {formatWineVolume(wine.format_ml)}</strong>
                      <small>{[wine.appellation, wine.area].filter(Boolean).join(" · ")}</small>
                    </span>
                  </label>
                ))}
              </>
            ) : addWineIdentityReady ? (
              <label className="capture-wine-target__choice">
                <input
                  type="radio"
                  name="capture-wine-target"
                  checked={captureCreatesWine}
                  onChange={() => setCaptureWineChoice({ kind: "new" })}
                />
                <span><strong>{t("Create a new catalogue wine")}</strong><small>{t("The new wine is created only when the add operation synchronizes.")}</small></span>
              </label>
            ) : (
              <p>{t("Complete the wine details above to choose an existing wine or create a new one.")}</p>
            )}
          </fieldset>
        ) : null}

        </>}

        <label>{t("Quantity")}<input
            min="1"
            onChange={(event) =>
              setAddQuantity(event.target.value)
            }
            required
            step="1"
            type="number"
            value={addQuantity}
          />
        </label>

        <label>{t("Location")}<select
            onChange={(event) =>
              setAddLocationId(event.target.value)
            }
            required
            value={selectedAddLocationId}
          >
            <option value="">{t("Select a destination location")}</option>
            {locations.map((location) => (
              <option key={location.id} value={location.id}>
                {locationLabel(location)}
              </option>
            ))}
          </select>
        </label>

        {addVintageError ? (
          <p role="alert">{addVintageError}</p>
        ) : null}

        {addFormatError ? (
          <p role="alert">{addFormatError}</p>
        ) : null}

        {addEntryMode === "manual" && cleanedAddProducer.length > 0 &&
        cleanedAddCuvee.length > 0 &&
        addColor.length > 0 &&
        addVintageError === null &&
        addFormatError === null ? (
          <p>
            {captureChoiceRequired && !chosenCaptureWine && !captureCreatesWine
              ? t("Choose the wine above before adding stock.")
              : ambiguousWineIdentity
              ? t("Multiple catalog wines share this producer, cuvée, vintage, color, and format. Stock will not be added until the reference is selected explicitly.")
              : chosenCaptureWine || matchingWine
                ? t("Existing wine — stock will be increased.")
                : t("New wine — the catalog entry will be created when this operation synchronizes.")}
          </p>
        ) : null}

        <button
          disabled={
            adding ||
            !selectedAddLocation ||
            addVintageError !== null ||
            addFormatError !== null ||
            !addWineIdentityReady ||
            addColor.length === 0 ||
            isLoading ||
            Boolean(error) ||
            captureChoiceUnresolved ||
            (addEntryMode === "saved" && !chosenCaptureWine) ||
            ambiguousWineIdentity ||
            !deviceRegistration.deviceIdByHousehold[
              selectedAddHouseholdId
            ]
          }
          type="submit"
        >
          {adding ? t("Queuing…") : t("Add bottles")}
        </button>
      </form> : null}
      </div>

      <InventoryFilters filters={browse} colors={colors} locations={locations}
        loading={isLoading} isOnline={isOnline} onScan={() => setScanningLocation(true)}
        update={(patch) => {
          update(patch)
          setActiveHoldingAction(null)
          setScanningMoveHoldingId(null)
          if (patch.cellarIds || patch.locationId !== undefined) setScannedLocationLabel("")
        }} />
      <WineBarcodePanel
        key={householdId}
        householdId={householdId}
        wines={wines}
        isOnline={isOnline}
        canManageInventory={canManageInventory}
        catalogueLoading={winesLoading}
        catalogueError={Boolean(winesError)}
        onOpenWine={onOpenWine}
        onUseWine={chooseSavedWine}
      />

      {failed ? <Notice role="alert" tone="warning">{t("Maturity unavailable. Showing stock without the maturity filter.")}</Notice> : null}
      <div className="inventory-results-summary" aria-live="polite">
        {waiting ? t("Looking for bottles to open…") : <>
          <strong>{formatLocalizedNumber(visibleBottleCount, language)} {visibleBottleCount === 1 ? t("bottle") : t("bottles")}</strong>
          <span>{formatLocalizedNumber(visibleWineCount, language)} {visibleWineCount === 1 ? t("wine") : t("wines")}</span>
        </>}
        {pendingOperations.length ? <span>{pendingOperations.length === 1 ? t("inventory.pendingOperationOne")
          : t("inventory.pendingOperationsMany", { count: formatLocalizedNumber(pendingOperations.length, language) })}</span> : null}
      </div>

      {overview ? <small>{t("Ready to drink or worth checking now")}</small> : null}

      {!isLoading && holdings.length === 0 ? (
        <p>{t("No synchronized holdings found.")}</p>
      ) : null}

      {!isLoading && !waiting &&
      holdings.length > 0 &&
      visibleHoldings.length === 0 ? (
        <p>{t("No holdings match the current filters.")}</p>
      ) : null}

      {!waiting && visibleHoldings.length > 0 ? <table className="inventory-table">
        <caption className="visually-hidden">{t("Filtered cellar inventory")}</caption>
        <thead>
          <tr>
            <th scope="col">{t("Wine")}</th>
            <th scope="col">{t("Holding")}</th>
            <th scope="col">{t("Actions")}</th>
          </tr>
        </thead>

        <tbody>
          {visibleHoldings.slice(0, browse.limit).map((holding) => {
            const maturity = overview?.get(holding.wine_id)
            const hasDestination = locations.length > (locationsById.has(holding.location_id) ? 1 : 0)
            const activeAction =
              activeHoldingAction?.holdingId ===
              holding.id
                ? activeHoldingAction.action
                : null

            const possibleDestinations = activeAction === "move"
              ? locations.filter((item) => item.household_id === holding.household_id && item.id !== holding.location_id)
              : []
            const destinationLocationId = possibleDestinations.some((item) => item.id === moveDestinationId)
              ? moveDestinationId : ""

            const actionQuantity =
              parseInventoryActionQuantity(
                holdingActionQuantity,
                activeAction === "add"
                  ? null
                  : holding.quantity,
              )

            const hasRegisteredDevice = Boolean(
              deviceRegistration.deviceIdByHousehold[
                holding.household_id
              ],
            )

            const isPendingNewWine =
              pendingNewWineIds.has(holding.wine_id)

            const currentLocation =
              locationsById.get(holding.location_id)

            const currentLocationLabel = currentLocation
              ? locationLabel(currentLocation)
              : holding.location_code

            const actionPanelId =
              `holding-actions-${holding.id}`

            const actionsBusy =
              submittingHoldingAction !== null

            return (
              <tr key={holding.id}>
                <td className="inventory-wine" data-label={t("Wine")}>
                  {isPendingNewWine ? (
                    <div>
                      <strong>{holding.vintage ?? t("NV")}</strong> {holding.producer} — {holding.cuvee}
                    </div>
                  ) : (
                    <button
                      className="wine-detail-link"
                      id={"inventory-wine-" + holding.id}
                      onClick={() => onOpenWine(holding.wine_id, { browse, holdingId: holding.id })}
                      type="button"
                    >
                      <strong>{holding.vintage ?? t("NV")}</strong> {holding.producer} — {holding.cuvee}
                    </button>
                  )}
                  <small>
                    {[
                      holding.appellation,
                      holding.area,
                      t(holding.color),
                      formatWineVolume(holding.format_ml),
                    ]
                      .filter(Boolean)
                      .join(" · ")}
                  </small>
                  {maturity?.state ? <span className={"maturity-badge maturity-badge--" + maturity.state}>
                    {t(maturity.stateLabel ?? "Drink now")}
                    {maturity.bestStartYear && maturity.bestEndYear ? " · " + maturity.bestStartYear + "–" + maturity.bestEndYear : ""}
                    {maturitySourceLabel(maturity.effectiveSource) ? " · " + t(maturitySourceLabel(maturity.effectiveSource)) : ""}
                    {maturity.isPersonalized ? " · " + t("for you") : ""}
                  </span> : null}
                </td>
                <td className="inventory-holding" data-label={t("Holding")}>
                  <strong>{formatLocalizedNumber(holding.quantity, language)} {holding.quantity === 1 ? t("bottle") : t("bottles")}</strong>
                  <span>{currentLocationLabel}</span>
                  {holding.pending_operation_count > 0 ? <small>
                    {holding.pending_delta > 0 ? "+" : ""}{formatLocalizedNumber(holding.pending_delta, language)} {t("pending")}
                  </small> : null}
                </td>
                <td
                  className="inventory-actions"
                  data-label={t("Actions")}
                >
                  <div className="inventory-action-cell-content">
                    <div
                      aria-label={t("Actions for {wine}", { wine: [holding.producer, holding.cuvee, holding.vintage, currentLocationLabel].join(" ") })}
                      className="inventory-action-picker"
                      role="group"
                    >
                      <button
                        aria-controls={actionPanelId}
                        aria-expanded={activeAction === "add"}
                        disabled={
                          isPendingNewWine ||
                          !hasRegisteredDevice ||
                          actionsBusy
                        }
                        onClick={() =>
                          selectHoldingAction(
                            holding.id,
                            "add",
                          )
                        }
                        title={
                          isPendingNewWine
                            ? t("Wait for this new wine to synchronize before adding more")
                            : undefined
                        }
                        type="button"
                      >{t("Add more")}</button>

                      <button
                        aria-controls={actionPanelId}
                        aria-expanded={activeAction === "move"}
                        disabled={
                          holding.quantity < 1 ||
                          isPendingNewWine ||
                          !hasRegisteredDevice ||
                          !hasDestination ||
                          actionsBusy
                        }
                        onClick={() =>
                          selectHoldingAction(
                            holding.id,
                            "move",
                          )
                        }
                        title={
                          !hasDestination
                            ? t("Create another location before moving bottles")
                            : isPendingNewWine
                              ? t("Wait for this new wine to synchronize before moving it")
                              : undefined
                        }
                        type="button"
                      >{t("Move")}</button>

                      <button
                        aria-controls={actionPanelId}
                        aria-expanded={activeAction === "remove"}
                        disabled={
                          holding.quantity < 1 ||
                          isPendingNewWine ||
                          !hasRegisteredDevice ||
                          actionsBusy
                        }
                        onClick={() =>
                          selectHoldingAction(
                            holding.id,
                            "remove",
                          )
                        }
                        title={
                          isPendingNewWine
                            ? t("Wait for this new wine to synchronize before removing it")
                            : undefined
                        }
                        type="button"
                      >{t("Consume/remove")}</button>
                    </div>

                    {activeAction ? (
                      <InventoryActionPanel key={activeAction} id={actionPanelId} error={operationError}>
                        <strong>
                          {activeAction === "add"
                            ? t("Add bottles to {value1}", { value1: currentLocationLabel })
                            : activeAction === "move"
                              ? t("Move bottles from {value1}", { value1: currentLocationLabel })
                              : t("Consume or remove from {value1}", { value1: currentLocationLabel })}
                        </strong>

                        <form
                          className="inventory-action-form"
                          onSubmit={(event) => {
                            event.preventDefault()

                            if (actionQuantity === null) {
                              return
                            }

                            if (activeAction === "add") {
                              void handleAddMore(
                                holding,
                                actionQuantity,
                              )
                            } else if (
                              activeAction === "move"
                            ) {
                              void handleMove(
                                holding,
                                actionQuantity,
                                destinationLocationId,
                              )
                            } else {
                              void handleRemove(
                                holding,
                                actionQuantity,
                                holdingRemoveReason,
                              )
                            }
                          }}
                        >
                          <label>{t("Quantity")}<input
                              aria-describedby={`${actionPanelId}-quantity-help`}
                              disabled={actionsBusy}
                              inputMode="numeric"
                              max={
                                activeAction === "add"
                                  ? undefined
                                  : holding.quantity
                              }
                              min="1"
                              onChange={(event) =>
                                setHoldingActionQuantity(
                                  event.target.value,
                                )
                              }
                              required
                              step="1"
                              type="number"
                              value={holdingActionQuantity}
                            />
                          </label>

                          {activeAction === "move" ? (
                            <label>{t("Destination")}<select
                                disabled={actionsBusy}
                                onChange={(event) =>
                                  setMoveDestinationId(
                                    event.target.value,
                                  )
                                }
                                required
                                value={destinationLocationId}
                              >
                                <option value="">{t("Select a destination location")}</option>
                                {possibleDestinations.map(
                                  (location) => (
                                    <option
                                      key={location.id}
                                      value={location.id}
                                    >
                                      {locationLabel(location)}
                                    </option>
                                  ),
                                )}
                              </select>
                            </label>
                          ) : null}

                          {activeAction === "move" ? (
                            <div className="inventory-action-form__qr">
                              <button type="button" className="button-secondary" disabled={actionsBusy} onClick={() => setScanningMoveHoldingId(holding.id)}>
                                {t("Scan destination QR")}
                              </button>
                              {scanningMoveHoldingId === holding.id ? (
                                <LocationQrScanner
                                  householdId={householdId}
                                  locationIds={possibleDestinations.map((location) => location.id)}
                                  onClose={() => setScanningMoveHoldingId(null)}
                                  onScanned={(locationId) => {
                                    setMoveDestinationId(locationId)
                                    setScanningMoveHoldingId(null)
                                  }}
                                />
                              ) : null}
                            </div>
                          ) : null}

                          {activeAction === "remove" ? (
                            <label>{t("Reason")}<select
                                disabled={actionsBusy}
                                onChange={(event) =>
                                  setHoldingRemoveReason(
                                    event.target
                                      .value as RemoveReason,
                                  )
                                }
                                value={holdingRemoveReason}
                              >
                                <option value="DRANK">{t("Drank")}</option>
                                <option value="GIFTED">{t("Gifted")}</option>
                                <option value="BROKEN">{t("Broken")}</option>
                                <option value="LOST">{t("Lost")}</option>
                                <option value="OTHER">{t("Other")}</option>
                              </select>
                            </label>
                          ) : null}

                          <small id={`${actionPanelId}-quantity-help`}>
                            {activeAction === "add"
                              ? t("Enter a positive whole number.")
                              : t("Up to {value1} bottle{value2} available.", { value1: String(holding.quantity), value2: holding.quantity === 1 ? "" : "s" })}
                          </small>

                          <div className="inventory-action-form__buttons">
                            <button
                              disabled={
                                actionQuantity === null ||
                                (activeAction === "move" &&
                                  destinationLocationId.length ===
                                    0) ||
                                actionsBusy
                              }
                              type="submit"
                            >
                              {submittingHoldingAction ===
                              activeAction
                                ? t("Queuing…")
                                : activeAction === "add"
                                  ? t("Queue add")
                                  : activeAction === "move"
                                    ? t("Queue move")
                                    : t("Queue removal")}
                            </button>

                            <button
                              disabled={actionsBusy}
                              onClick={() =>
                                setActiveHoldingAction(null)
                              }
                              type="button"
                            >{t("Close")}</button>
                          </div>
                        </form>
                      </InventoryActionPanel>
                    ) : null}
                  </div>
                </td>
              </tr>
            )
          })}
        </tbody>
      </table> : null}
      {!waiting && visibleHoldings.length > browse.limit ? (
        <button type="button" className="inventory-more" onClick={more}>
          {t("Show more positions ({count} left)", { count: formatLocalizedNumber(visibleHoldings.length - browse.limit, language) })}
        </button>
      ) : null}

    </main>
  )
}
