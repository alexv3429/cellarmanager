import { useEffect, useState } from "react"
import { createRoot } from "react-dom/client"
import { LoginForm } from "../components/LoginForm"
import { SharedReferenceAdminView } from "../components/SharedReferenceAdminView"
import { supabase } from "../data/supabase"
import { environment } from "../data/env"
import { getReleaseWorkspace } from "../data/drinkingWindowReleaseWorkflow"
import { LanguageContext } from "../i18n/LanguageContext"
import { translate } from "../i18n/messages"
import "../index.css"
import "../App.css"

if (!import.meta.env.DEV || location.hostname !== "127.0.0.1" || environment.supabaseUrl !== "http://127.0.0.1:56421") {
  throw new Error("This local acceptance harness only works with its isolated test database")
}
export function LocalAcceptance() {
  const [user, setUser] = useState<string | null>(null)
  const [permission, setPermission] = useState<{ user: string; canCurate: boolean } | null>(null)
  useEffect(() => {
    const { data: { subscription } } = supabase.auth.onAuthStateChange((_event, session) => setUser(session?.user.id ?? null))
    return () => subscription.unsubscribe()
  }, [])
  useEffect(() => {
    if (!user) return
    let active = true
    void getReleaseWorkspace().then((workspace) => { if (active) setPermission({ user, canCurate: workspace.canPublish }) })
      .catch(() => { if (active) setPermission({ user, canCurate: false }) })
    return () => { active = false }
  }, [user])
  return <LanguageContext.Provider value={{ language: "fr", preference: "fr", setSavedPreference: () => undefined,
    t: (key, values) => translate("fr", key, values) }}>
    <div role="status" style={{ padding: "1rem", background: "#ffde9a", color: "#261b00" }}>
      {translate("fr", "Isolated local acceptance: no real cellar data; actions affect only the test database.")}
    </div>
    {user ? <div className="app-shell"><div className="app-shell__content"><SharedReferenceAdminView
      accessChecked={permission?.user === user} canCurate={permission?.user === user && permission.canCurate} householdId="f50a0000-0000-4000-8000-000000000001" isOnline onBackToCatalog={() => undefined} /></div></div> : <LoginForm />}
  </LanguageContext.Provider>
}
const root = document.getElementById("root")
if (!root) throw new Error("Local acceptance root is missing")
createRoot(root).render(<LocalAcceptance />)
