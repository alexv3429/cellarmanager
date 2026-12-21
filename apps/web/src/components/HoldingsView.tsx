import { appearanceLabel, wineAppearance } from "../data/wineAppearance"
import { WineIdentity } from "./WineIdentity"
import { CellarPicker } from "./CellarPicker"
import { useDinner } from "./DinnerContext"
import { OpenBottle } from "./OpenBottle"
import { useCellarStock, type InventoryLocationRow } from "./useCellarStock"
import { MaturityBadge } from "./MaturityBadge"
import { useMaturityOverview } from "./useMaturity"
import {
  type FormEvent,
  useEffect,
  useMemo,
  useState,
} from "react"

import {
  groupStock, initialBrowse, inventoryPageSize, type InventoryBrowseState,
} from "../data/inventoryBrowsing"
import {
  parseInventoryActionQuantity,
  toggleInventoryHoldingAction,
  type ActiveInventoryHoldingAction,
  type InventoryHoldingAction,
} from "../data/inventoryActionForms"
import type { ProjectedHolding } from "../data/inventoryProjection"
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
} from "../data/wineCatalog"
import type {
  RegisteredDevicesState,
} from "../devices/useRegisteredDevices"
import {
  queueAdd,
  queueMove,
  queueRemove,
  type QueueMoveInput,
  type QueueRemoveInput,
  type RemoveReason,
} from "../data/powersync/inventoryOperations"
import { Notice } from "./Notice"
import { CapturePhotosPanel } from "./CapturePhotosPanel"
import { LocationQrScanner } from "./LocationQrScanner"
import { WineBarcodePanel } from "./WineBarcodePanel"
import { useLanguage } from "../i18n/useLanguage"
import { formatLocalizedNumber } from "../i18n/formatting"
import { defaultAddLocation, lastAddLocation } from "../data/bottleFinder"
import { AddReceipt, FindBottle, type AddReceiptData, type BottleRequest } from "./FindBottle"

interface HoldingsViewProps {
  userId: string
  householdId: string
  isOnline: boolean
  canManageInventory: boolean
  deviceRegistration: RegisteredDevicesState
  onOpenWine: (wineId: string) => void
}

type HoldingRow = ProjectedHolding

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
}: HoldingsViewProps) {

  const { language, t } = useLanguage()
  const { holdings, locations, locationsById, wines, winesLoading, winesError,
    pendingNewWineIds, pendingOperations, isLoading, error } = useCellarStock(householdId, canManageInventory)
  const { cellarIds, setCellarIds, browse, setBrowse, returnId, setReturnId, lastOpening } = useDinner()
  const { maturityByWineId, loading, error: maturityError, refresh } =
    useMaturityOverview(householdId, isOnline, userId, { wines, holdings, isLoading })
  const [showAdd, setShowAdd] = useState(false)
  const [showTools, setShowTools] = useState(false)
  function update(patch: Partial<InventoryBrowseState>) {
    setReturnId(null)
    setActiveHoldingAction(null)
    setBrowse((state) => ({ ...state, limit: inventoryPageSize, ...patch }))
  }
  const visible = useMemo(() => groupStock(holdings, locationsById, { ...browse, cellarIds },
    (row) => appearanceLabel(wineAppearance(row), t), (id) => maturityByWineId.get(id)?.state === "ready", language),
    [holdings, locationsById, browse, cellarIds, maturityByWineId, t, language])
  const bottleCount = visible.reduce((total, group) => total + group.quantity, 0)
  // Keep the search and selected cellars intact. Only the exact private
  // wine just removed may provide a separate, read-only balance.
  const opened = lastOpening && canManageInventory && !error && !isLoading &&
    !visible.some(({ wine }) => wine.wine_id === lastOpening.wineId)
    ? wines.find((wine) => wine.id === lastOpening.wineId && wine.household_id === householdId)
    : undefined
  const remaining = opened ? holdings.filter((row) => row.household_id === householdId &&
    row.wine_id === opened.id && row.quantity > 0 &&
    locationsById.get(row.location_id)?.household_id === householdId) : []
  const showOpening = opened && lastOpening && !remaining.some((row) => row.location_id === lastOpening.locationId)
  const waiting = isLoading || (browse.ready && loading)
  useEffect(() => {
    if (waiting || !returnId) return
    const frame = requestAnimationFrame(() => {
      const row = document.getElementById("inventory-wine-" + returnId)
      if (row && (document.activeElement === document.body || document.activeElement?.id === "main-content")) {
        row.focus({ preventScroll: true })
        row.scrollIntoView?.({ block: "center" })
      }
      setReturnId(null)
    })
    return () => cancelAnimationFrame(frame)
  }, [returnId, setReturnId, waiting])
  const [addLocationId, setAddLocationId] = useState("")
  const [scanningLocation, setScanningLocation] = useState(false)
  const [scanningMoveHoldingId, setScanningMoveHoldingId] = useState<string | null>(null)
  const [scannedLocationLabel, setScannedLocationLabel] = useState("")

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
  const [addEntryMode, setAddEntryMode] = useState<"choose" | "photo" | "manual" | "barcode">("choose")
  const [receipt, setReceipt] = useState<AddReceiptData>()
  const [previousLocation, setPreviousLocation] = useState(() => lastAddLocation(userId, householdId))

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

  const selectedAddLocationId = defaultAddLocation(locations, householdId, cellarIds,
    addLocationId || browse.locationId, previousLocation)

  const selectedAddLocation = locations.find(
    (location) => location.id === selectedAddLocationId,
  )

  const selectedAddHouseholdId =
    selectedAddLocation?.household_id ?? ""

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
    selectedAddLocation &&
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
          { appellation: addAppellation, area: addArea },
        )
      : []

  const matchingWine =
    matchingWineCandidates.length === 1
      ? findExactWine(
          wines,
          selectedAddHouseholdId,
          cleanedAddProducer,
          cleanedAddCuvee,
          parsedAddVintage,
          addColor,
          parsedAddFormatMl,
          { appellation: addAppellation, area: addArea },
        )
      : undefined

  const chosenCaptureWine = captureWineChoice?.kind === "existing"
    ? matchingWineCandidates.find((wine) => wine.id === captureWineChoice.wineId)
    : undefined
  const addWineIdentityReady = cleanedAddProducer.length > 0 && cleanedAddCuvee.length > 0
    && addColor.length > 0 && addVintageError === null && addFormatError === null
  const captureCreatesWine = captureWineChoice?.kind === "new" && addWineIdentityReady
    && matchingWineCandidates.length === 0
  const captureChoiceRequired = capturePrefillMessage.length > 0 || matchingWineCandidates.length > 1
  const captureChoiceUnresolved = captureChoiceRequired && !chosenCaptureWine && !captureCreatesWine
  const ambiguousWineIdentity =
    matchingWineCandidates.length > 1 && !chosenCaptureWine

  const producerSuggestions = getProducerSuggestions(
    wines,
    selectedAddHouseholdId,
  )

  const cuveeSuggestions = getCuveeSuggestions(
    wines,
    selectedAddHouseholdId,
    addProducer,
  )

  const vintageSuggestions = getVintageSuggestions(
    wines,
    selectedAddHouseholdId,
    addProducer,
    addCuvee,
  )

  const appellationSuggestions = getAppellationSuggestions(
    wines,
    selectedAddHouseholdId,
    addProducer,
    addCuvee,
  )

  const areaSuggestions = getAreaSuggestions(
    wines,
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
    defaultDestinationId = "",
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
      setMoveDestinationId(defaultDestinationId)
      setHoldingRemoveReason("DRANK")
    }
  }

  async function storeBottle(request: BottleRequest) {
    const location = locations.find(row => row.id === request.destinationLocationId && row.household_id === householdId)
    const deviceId = deviceRegistration.deviceIdByHousehold[householdId]
    if (!location || !deviceId || !canManageInventory || adding) return false
    setOperationError(null)
    setOperationMessage(null)
    setAdding(true)
    try {
      const id = await queueAdd({ ...request, householdId, deviceId, userId })
      setReceipt({ id, householdId, userId, title: [request.wineCuvee, request.wineVintage].filter(Boolean).join(" "),
        location: locationLabel(location), quantity: request.quantity })
      lastAddLocation(userId, householdId, location.id)
      setPreviousLocation(location.id)
      setAddLocationId(location.id)
      return true
    } catch (error) {
      setOperationError(error instanceof Error ? error.message : t("Unable to queue add"))
      return false
    } finally {
      setAdding(false)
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

    const deferred = (event.nativeEvent as SubmitEvent).submitter?.getAttribute("value") === "defer"
    if (captureChoiceUnresolved && !deferred) {
      setOperationError(t("Choose an existing wine or confirm a new one before adding bottles."))
      return
    }

    if (ambiguousWineIdentity && !deferred) {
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

    const existingWine = captureChoiceRequired ? chosenCaptureWine : matchingWine
    if (await storeBottle({
      wineId: !deferred && existingWine ? existingWine.id : crypto.randomUUID(),
      destinationLocationId: selectedAddLocation.id, quantity,
      selection: deferred ? { deferred: true } : undefined,
      wineProducer: cleanedAddProducer, wineCuvee: cleanedAddCuvee,
      wineVintage: parsedAddVintage, wineColor: addColor,
      wineAppellation: cleanWineText(addAppellation) || null,
      wineArea: cleanWineText(addArea) || null, wineFormatMl: parsedAddFormatMl,
    })) {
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
    }
  }

  async function handleAddMore(holding: HoldingRow, quantity: number) {
    setSubmittingHoldingAction("add")
    try {
      if (await storeBottle({
        wineId: holding.wine_id, destinationLocationId: holding.location_id, quantity,
        wineProducer: holding.producer, wineCuvee: holding.cuvee, wineVintage: holding.vintage,
        wineColor: holding.color, wineAppellation: holding.appellation, wineArea: holding.area,
        wineFormatMl: holding.format_ml,
      })) setHoldingActionQuantity("1")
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
      const operationId = await queueMove(move)
      setOperationMessage(
        `Move ${quantity} bottle${quantity === 1 ? "" : "s"} (${operationId.slice(0, 8)}) queued locally`,
      )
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
      const operationId = await queueRemove(remove)

      setOperationMessage(
        `Remove ${quantity} bottle${quantity === 1 ? "" : "s"} (${operationId.slice(0, 8)}) queued locally`,
      )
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

  const barcodePanel = (
      <WineBarcodePanel
        key={householdId}
        householdId={householdId}
        wines={wines}
        isOnline={isOnline}
        canManageInventory={canManageInventory}
        catalogueLoading={winesLoading}
        catalogueError={Boolean(winesError)}
        onOpenWine={onOpenWine}
        onUseWine={(wine) => {
          setAddProducer(wine.producer)
          setAddCuvee(wine.cuvee)
          setAddVintage(wine.vintage === null ? "" : String(wine.vintage))
          setAddColor(wine.color)
          setAddAppellation(wine.appellation ?? "")
          setAddArea(wine.area ?? "")
          setAddFormatMl(String(wine.format_ml))
          setCaptureWineChoice({ kind: "existing", wineId: wine.id })
          setCapturePrefillMessage(t("Barcode-linked wine selected. Review the bottle quantity and location before confirming."))
          setActiveCaptureSessionId(null)
          setAddEntryMode("manual")
          setShowAdd(true)
        }}
      />
  )

  return (
    <main className="inventory-view">
      <header className="dinner-heading">
        <h1>{t("My cellar")}</h1>
        {canManageInventory && <button className="dinner-primary" type="button" aria-expanded={showAdd}
          aria-controls="inventory-add" disabled={adding} onClick={() => {
            if (!showAdd && addEntryMode === "choose") setAddLocationId(browse.locationId ?? "")
            if (showAdd && addEntryMode !== "manual") setAddEntryMode("choose")
            setShowAdd(!showAdd)
          }}>{showAdd ? t("Close") : "+ " + t("Add")}</button>}
      </header>

      {isLoading ? (
        <Notice>{t("Opening local database…")}</Notice>
      ) : null}

      {error ? (
        <Notice role="alert" tone="error">
          {String(error)}
        </Notice>
      ) : null}

      {canManageInventory && receipt?.householdId === householdId && receipt.userId === userId && <AddReceipt receipt={receipt} />}
      {operationMessage && !activeHoldingAction ? (
        <Notice role="status" tone="success">
          {operationMessage}
        </Notice>
      ) : null}

      {operationError && !activeHoldingAction ? (
        <Notice role="alert" tone="error">
          {operationError}
        </Notice>
      ) : null}

      <div className="inventory-location-qr">
        {scannedLocationLabel ? (
          <Notice role="status" tone="success">
            {t("Location selected: {location}. It is preselected for adding bottles; no stock has changed.", { location: scannedLocationLabel })}
          </Notice>
        ) : null}
      </div>

      {scanningLocation ? (
        <LocationQrScanner
          householdId={householdId}
          locationIds={locations.map((location) => location.id)}
          onClose={() => setScanningLocation(false)}
          onScanned={(locationId) => {
            const location = locations.find((item) => item.id === locationId)
            if (!location) return
            setCellarIds([location.cellar_id])
            update({ ...initialBrowse, locationId: location.id })
            setShowTools(true)
            setAddLocationId(location.id)
            setScannedLocationLabel(locationLabel(location))
            setScanningLocation(false)
          }}
        />
      ) : null}

      <div id="inventory-add" hidden={!showAdd} className="inventory-add-panel">
        {addEntryMode === "choose" ? (
          <>
          {showAdd && canManageInventory && <FindBottle key={householdId} wines={wines}
            householdId={householdId} online={isOnline} locations={locations}
            disabled={adding || isLoading || Boolean(error) || !deviceRegistration.deviceIdByHousehold[householdId]}
            locationId={selectedAddLocationId} onLocation={setAddLocationId} onStore={storeBottle} />}
          <div className="inventory-add-methods" aria-label={t("Choose how to add bottles")}>
            <span className="visually-hidden">{t("Choose how to add bottles")}</span>
            <button type="button" onClick={() => setAddEntryMode("barcode")}>{t("Scan a barcode")}</button>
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
          </>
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

        {canManageInventory && addEntryMode === "barcode" && barcodePanel}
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

      {addEntryMode === "manual" ? <form className="add-bottles-form" onSubmit={(event) => void handleAdd(event)}>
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
            <option value="orange">{t("Orange")}</option>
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
            value={selectedAddLocationId}
          >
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

        {cleanedAddProducer.length > 0 &&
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
            ambiguousWineIdentity ||
            !deviceRegistration.deviceIdByHousehold[
              selectedAddHouseholdId
            ]
          }
          type="submit"
        >
          {adding ? t("Queuing…") : t("Add bottles")}
        </button>
        {captureChoiceUnresolved && addWineIdentityReady && <button type="submit"
          disabled={adding || !selectedAddLocation || isLoading || Boolean(error)}
          className="button-secondary" value="defer">{t("Store and identify later")}</button>}
      </form> : null}
      </div>

      <section className="inventory-filters dinner-filters" aria-label={t("Find bottles")}>
        <div className="dinner-search">
          <label>
            <span className="visually-hidden">{t("Search wines")}</span>
            <input type="search" value={browse.search} placeholder={t("Wine, producer, year, position…")}
              onChange={(event) => update({ search: event.target.value })} />
          </label>
          <button type="button" aria-expanded={showTools} onClick={() => setShowTools(!showTools)}>
            {t("Filters")}{browse.locationId || browse.color || browse.ready || browse.order !== "wine" ? " •" : ""}
          </button>
        </div>
        <CellarPicker locations={locations} onChange={() => { setScannedLocationLabel(""); setActiveHoldingAction(null) }} />
        <div hidden={!showTools} className="dinner-tools">
          <label>{t("Wine color")}<select value={browse.color} onChange={(e) => update({ color: e.target.value })}>
            <option value="">{t("All colors")}</option>
            {[...new Set(holdings.map((row) => row.color))].sort().map((color) => <option key={color} value={color}>{appearanceLabel(wineAppearance({ color }), t)}</option>)}
          </select></label>
          <label>{t("Sort by")}<select value={browse.order} onChange={(e) => update({ order: e.target.value as InventoryBrowseState["order"] })}>
            <option value="wine">{t("Producer")}</option>
            <option value="location">{t("Location")}</option>
            <option value="vintage">{t("Vintage")}</option>
            <option value="quantity">{t("Quantity")}</option>
          </select></label>
          <label>{t("Location")}<select value={browse.locationId ?? ""} onChange={(e) => update({ locationId: e.target.value || null })}>
            <option value="">{t("All locations")}</option>
            {locations.filter((row) => !cellarIds.length || cellarIds.includes(row.cellar_id))
              .map((row) => <option key={row.id} value={row.id}>{locationLabel(row)}</option>)}
          </select></label>
          <button type="button" onClick={() => { update(initialBrowse); setCellarIds([]); setScannedLocationLabel("") }}>{t("Reset filters")}</button>
        <button type="button" className="button-secondary" disabled={isLoading || locations.length === 0} onClick={() => setScanningLocation(true)}>
          {t("Scan a location QR code")}
        </button>
        </div>
      </section>
      {showTools && <div className="dinner-barcode">
      {addEntryMode !== "barcode" && barcodePanel}

      </div>}
      <div className="dinner-summary">
        <span aria-live="polite">
          {(cellarIds.length > 0 || browse.search || browse.color || browse.ready || browse.locationId) &&
            <small className="dinner-scope">{t("In this selection")}</small>}
          {formatLocalizedNumber(visible.length, language)} {visible.length === 1 ? t("wine") : t("wines")}
          {" · "}{formatLocalizedNumber(bottleCount, language)} {bottleCount === 1 ? t("bottle") : t("bottles")}
        </span>
        <button type="button" role="switch" aria-checked={browse.ready} disabled={!browse.ready && !maturityByWineId.size}
          onClick={() => update({ ready: !browse.ready })}>
          <span className="dinner-toggle" aria-hidden="true" />{t("At peak only")}
        </button>
      </div>
      {pendingOperations.length > 0 && !(showOpening && pendingOperations.length === 1 && pendingOperations[0].id === lastOpening.id) && <small role="status">{pendingOperations.length === 1 ? t("inventory.pendingOperationOne")
          : t("inventory.pendingOperationsMany", { count: formatLocalizedNumber(pendingOperations.length, language) })}</small>}
      {maturityError && isOnline && <button type="button" className="dinner-retry" onClick={refresh}>{t("Retry drinking advice")}</button>}
      {showOpening && <aside className="last-opening" role="status">
        <small>{t("Last removal")}</small>
        <button type="button" className="dinner-title" onClick={() => onOpenWine(opened.id)}>
          <WineIdentity wine={opened} />
        </button>
        <div className="dinner-position">
          <strong>{lastOpening.place}</strong>
          <span>{t("Last bottle removed")}</span>
        </div>
        <div className="last-opening__status" data-pending={lastOpening.status === "PENDING"}>
          {lastOpening.status === "PENDING" ? t("One bottle removed locally · awaiting sync") : t("Removal confirmed")}
        </div>
        {remaining.length > 0 && <div className="last-opening__others">
          <small>{t("Remaining elsewhere")}</small>
          {remaining.map((row) => <div key={row.id} className="dinner-position">
            <strong>{locationLabel(locationsById.get(row.location_id)!)}</strong>
            <span>{formatLocalizedNumber(row.quantity, language)} {t(row.quantity === 1 ? "bottle" : "bottles")}</span>
          </div>)}
        </div>}
      </aside>}
      {!showOpening && !waiting && !visible.length && !error && <p className="dinner-empty">{!holdings.length
        ? t("No bottles currently in stock.") : t("No wines match these filters.")}</p>}
      <div className="dinner-list">
        {visible.slice(0, browse.limit).map(({ wine, positions, elsewhere }) => {
          const pendingWine = pendingNewWineIds.has(wine.wine_id)
          return <article className="dinner-row" key={wine.wine_id} data-color={wine.color}>
            <div className="dinner-wine">
              <button type="button" className="dinner-title" disabled={pendingWine}
                id={"inventory-wine-" + wine.wine_id}
                onClick={() => { setReturnId(wine.wine_id); onOpenWine(wine.wine_id) }}>
                <WineIdentity wine={wine} />
              </button>
            </div>
            <MaturityBadge item={maturityByWineId.get(wine.wine_id)} isOnline={isOnline} loading={loading} error={Boolean(maturityError)} />
            <div className="dinner-positions">
            {positions.map((holding) => {
            const hasDestination = locations.length > (locationsById.has(holding.location_id) ? 1 : 0)
            const activeAction =
              activeHoldingAction?.holdingId ===
              holding.id
                ? activeHoldingAction.action
                : null

            const possibleDestinations = activeAction === "move"
              ? locations.filter((row) => row.id !== holding.location_id && row.household_id === holding.household_id)
              : []
            const destinationLocationId = possibleDestinations.some((row) => row.id === moveDestinationId) ? moveDestinationId : ""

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
              <div key={holding.id} className="dinner-position">
                <div className="dinner-place">
                  <strong>{currentLocationLabel}</strong>
                  <span>{holding.quantity} {holding.quantity === 1 ? t("bottle") : t("bottles")}
                  {holding.pending_operation_count > 0 && <> · {t("Pending")}</>}</span>
                </div>
                {canManageInventory && !isPendingNewWine && currentLocation && <OpenBottle describedBy={"inventory-wine-" + wine.wine_id} holding={holding} location={currentLocation} place={currentLocationLabel}
                  deviceId={deviceRegistration.deviceIdByHousehold[holding.household_id]} userId={userId} disabled={actionsBusy} />}
                {canManageInventory && <details className="dinner-manage">
                  <summary aria-label={t("Manage {place}", { place: currentLocationLabel })}>•••</summary>
                  <div className="inventory-action-cell-content">
                    <div
                      aria-label={`Actions for ${holding.producer} ${holding.cuvee}`}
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
                            ? "Wait for this new wine to synchronize before adding more"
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
                            "",
                          )
                        }
                        title={
                          !hasDestination
                            ? "Create another location before moving bottles"
                            : isPendingNewWine
                              ? "Wait for this new wine to synchronize before moving it"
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
                            ? "Wait for this new wine to synchronize before removing it"
                            : undefined
                        }
                        type="button"
                      >{t("Consume/remove")}</button>
                    </div>

                    {activeAction ? (
                      <div
                        className="inventory-action-panel"
                        id={actionPanelId}
                      >
                        <strong>
                          {activeAction === "add"
                            ? `Add bottles to ${currentLocationLabel}`
                            : activeAction === "move"
                              ? `Move bottles from ${currentLocationLabel}`
                              : `Consume or remove from ${currentLocationLabel}`}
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
                              ? "Enter a positive whole number."
                              : `Up to ${holding.quantity} bottle${holding.quantity === 1 ? "" : "s"} available.`}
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
                                ? "Queuing…"
                                : activeAction === "add"
                                  ? "Queue add"
                                  : activeAction === "move"
                                    ? "Queue move"
                                    : "Queue removal"}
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

                        {operationMessage ? (
                          <p
                            className="inventory-action-feedback inventory-action-feedback--success"
                            role="status"
                          >
                            {operationMessage}
                          </p>
                        ) : null}

                        {operationError ? (
                          <p
                            className="inventory-action-feedback inventory-action-feedback--error"
                            role="alert"
                          >
                            {operationError}
                          </p>
                        ) : null}
                      </div>
                    ) : null}
                  </div>
                </details>}
              </div>
            )
          })}
            {elsewhere > 0 && <small className="dinner-elsewhere">{t("{count} elsewhere", { count: String(elsewhere) })}</small>}
            </div>
          </article>
        })}
      </div>
      {visible.length > browse.limit && <button type="button" className="dinner-more"
        onClick={() => setBrowse((state) => ({ ...state, limit: state.limit + inventoryPageSize }))}>{t("Show more wines")}</button>}
    </main>
  )
}
