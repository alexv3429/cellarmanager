import { createRoot } from "react-dom/client"
import { SharedReferenceAdminView } from "../components/SharedReferenceAdminView"
import { LanguageContext } from "../i18n/LanguageContext"
import { translate } from "../i18n/messages"
import "../index.css"
import "../App.css"

const root = document.getElementById("root")
if (!root) throw new Error("Preview root is missing")

createRoot(root).render(<LanguageContext.Provider value={{
  language: "fr", preference: "fr", setSavedPreference: () => undefined,
  t: (key, values) => translate("fr", key, values),
}}>
  <div role="status" style={{ padding: "1rem", background: "#ffde9a", color: "#261b00" }}>
    {translate("fr", "Isolated UX preview · Fictional data · No changes or publication possible")}
  </div>
  <div className="app-shell"><div className="app-shell__content">
    <SharedReferenceAdminView accessChecked canCurate householdId="preview" isOnline onBackToCatalog={() => undefined} />
  </div></div>
</LanguageContext.Provider>)
