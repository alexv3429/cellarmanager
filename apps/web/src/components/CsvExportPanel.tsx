import { useMemo, useState } from "react"

import {
  buildPortableCsvExport,
  createCsvExportRecords,
  getCsvExportFilename,
  getPortableExportFilename,
} from "../data/csvExport"
import { ownedQuantity } from "../data/inventoryProjection"
import { useCellarStock } from "./useCellarStock"
import { getHouseholdMaturityOverview } from "../data/wineMaturity"
import { Notice } from "./Notice"
import { useLanguage } from "../i18n/useLanguage"
import { formatLocalizedNumber } from "../i18n/formatting"

function errorMessage(error: unknown): string {
  return error instanceof Error ? error.message : String(error)
}

function downloadFile(
  contents: BlobPart,
  filename: string,
  type: string,
): void {
  const blob = new Blob([contents], {
    type,
  })
  const url = URL.createObjectURL(blob)
  const link = document.createElement("a")
  link.download = filename
  link.href = url
  link.style.display = "none"
  document.body.append(link)
  link.click()
  link.remove()
  window.setTimeout(() => URL.revokeObjectURL(url), 0)
}

export function CsvExportPanel({
  householdId,
  isOnline,
}: {
  householdId: string
  isOnline: boolean
}) {
  const { language, t } = useLanguage()
  const { holdings, allLocations, catalog, pendingOperations, isLoading, error: queryError } =
    useCellarStock(householdId, true)
  const [includeZeroStockWines, setIncludeZeroStockWines] =
    useState(false)
  const [exportError, setExportError] = useState<string | null>(null)
  const [exportMessage, setExportMessage] = useState<string | null>(null)
  const [isExportingXlsx, setIsExportingXlsx] = useState(false)

  const records = useMemo(
    () => createCsvExportRecords(
      catalog,
      holdings.map((row) => ({ ...row, quantity: ownedQuantity(row) })),
      allLocations,
      includeZeroStockWines,
    ),
    [allLocations, catalog, holdings, includeZeroStockWines],
  )
  const hasAway = holdings.some((row) => row.away_quantity || row.transit_quantity)

  const bottleCount = records.reduce(
    (total, record) => total + record.quantity,
    0,
  )
  const positionCount = records.filter(
    (record) => record.quantity > 0,
  ).length
  const wineCount = new Set(
    records.map((record) => record.wine.id),
  ).size
  function exportCsv() {
    setExportError(null)
    setExportMessage(null)

    try {
      const snapshot = buildPortableCsvExport(records)
      const filename = getCsvExportFilename()
      downloadFile(
        snapshot.csv,
        filename,
        "text/csv;charset=utf-8",
      )
      setExportMessage(
        `${filename} downloaded · ${formatLocalizedNumber(snapshot.wineCount, language)} wines · ${formatLocalizedNumber(snapshot.bottleCount, language)} bottles`,
      )
    } catch (caughtError: unknown) {
      setExportError(
        caughtError instanceof Error
          ? caughtError.message
          : "Unable to create the CSV export",
      )
    }
  }

  async function exportXlsx() {
    setExportError(null)
    setExportMessage(null)
    setIsExportingXlsx(true)

    try {
      const { buildPortableXlsxExport, XLSX_MIME_TYPE } =
        await import("../data/xlsxTransfer")
      const maturityOverview = isOnline
        ? await getHouseholdMaturityOverview(householdId)
        : null
      const contents = await buildPortableXlsxExport(
        records,
        maturityOverview,
      )
      const filename = getPortableExportFilename("xlsx")
      downloadFile(contents, filename, XLSX_MIME_TYPE)
      setExportMessage(
        `${filename} downloaded · ${formatLocalizedNumber(wineCount, language)} wines · ${formatLocalizedNumber(bottleCount, language)} bottles${maturityOverview ? " · drinking windows included" : " · drinking windows omitted offline"}`,
      )
    } catch (caughtError: unknown) {
      setExportError(
        caughtError instanceof Error
          ? caughtError.message
          : "Unable to create the Excel export",
      )
    } finally {
      setIsExportingXlsx(false)
    }
  }

  return (
    <section
      aria-labelledby="csv-export-heading"
      className="csv-export-panel"
    >
      <div className="csv-export-panel__heading">
        <div>
          <h2 id="csv-export-heading">{t("Export cellar")}</h2>
          <p>{t("Download a readable Excel workbook of your wines, bottle quantities, and storage locations. CSV remains available when you need it.")}</p>
        </div>
      </div>

      {queryError ? (
        <Notice role="alert" tone="error">{t("Unable to prepare the export:")}{errorMessage(queryError)}
        </Notice>
      ) : null}

      <dl className="csv-export-panel__summary">
        <div>
          <dt>{t("Wines")}</dt>
          <dd>{isLoading ? "…" : formatLocalizedNumber(wineCount, language)}</dd>
        </div>
        <div>
          <dt>{t("Bottles")}</dt>
          <dd>{isLoading ? "…" : formatLocalizedNumber(bottleCount, language)}</dd>
        </div>
        <div>
          <dt>{t("Positions")}</dt>
          <dd>{isLoading ? "…" : formatLocalizedNumber(positionCount, language)}</dd>
        </div>
        <div>
          <dt>{t("Queued changes")}</dt>
          <dd>{isLoading ? "…" : formatLocalizedNumber(pendingOperations.length, language)}</dd>
        </div>
      </dl>

      {hasAway && <p className="csv-export-panel__note">
        {t("Exports count all owned bottles. Bottles taken out or in transit stay under their original location.")}
      </p>}

      <div className="csv-export-panel__controls">
        <label>
          <input
            checked={includeZeroStockWines}
            disabled={isLoading || Boolean(queryError)}
            onChange={(event) => {
              setIncludeZeroStockWines(event.target.checked)
              setExportMessage(null)
              setExportError(null)
            }}
            type="checkbox"
          />
          <span>
            <strong>{t("Include wines with no bottles")}</strong>
            <small>{t("Useful for a complete catalog copy. These wines can be imported again as catalog entries without adding bottles.")}</small>
          </span>
        </label>

        <div className="csv-export-panel__actions">
          <button
            disabled={
              isLoading ||
              isExportingXlsx ||
              Boolean(queryError) ||
              records.length === 0
            }
            onClick={() => void exportXlsx()}
            type="button"
          >
            {isLoading || isExportingXlsx
              ? t("Preparing Excel file…")
              : t("Download Excel file")}
          </button>
          <button
            disabled={
              isLoading ||
              isExportingXlsx ||
              Boolean(queryError) ||
              records.length === 0
            }
            onClick={exportCsv}
            type="button"
          >{t("Download CSV instead")}</button>
        </div>
      </div>

      <p className="csv-export-panel__note">{t("The file can be created offline from the latest synchronized cellar, including queued changes. When connected, the Excel workbook also includes a dated snapshot of your current drinking windows. Rich wine details and confirmed reference IDs are retained as well.")}</p>

      {includeZeroStockWines ? (
        <Notice tone="warning">{t("Wines with no bottles are included for catalog reference. They cannot be added by the spreadsheet importer until they have a positive quantity.")}</Notice>
      ) : null}

      {exportMessage ? (
        <Notice role="status" tone="success">
          {exportMessage}
        </Notice>
      ) : null}

      {exportError ? (
        <Notice role="alert" tone="error">
          {exportError}
        </Notice>
      ) : null}
    </section>
  )
}
