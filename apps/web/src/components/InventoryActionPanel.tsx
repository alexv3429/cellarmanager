import { useEffect, type ReactNode } from "react"
import { useLanguage } from "../i18n/useLanguage"

function revealPanel(panel: HTMLDivElement | null) {
  // A form can open just below the bottom edge of a phone screen.
  panel?.scrollIntoView?.({ block: "nearest" })
}

export function InventoryActionPanel({ id, error, children }: {
  id: string
  error: string | null
  children: ReactNode
}) {
  return (
    <div className="inventory-action-panel" id={id} ref={revealPanel}>
      {children}
      {error ? <p className="inventory-action-feedback inventory-action-feedback--error" role="alert">
        {error}
      </p> : null}
    </div>
  )
}

export function InventoryConfirmation({ message, dismiss }: {
  message: string
  dismiss: (message: null) => void
}) {
  const { t } = useLanguage()
  useEffect(() => {
    const timeout = window.setTimeout(() => dismiss(null), 4500)
    return () => window.clearTimeout(timeout)
  }, [message, dismiss])

  return <div className="inventory-confirmation" role="status">
    <span>{message}</span>
    <button type="button" onClick={() => dismiss(null)}>{t("Close")}</button>
  </div>
}
