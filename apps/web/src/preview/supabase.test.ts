import { describe, expect, it } from "vitest"
import { supabase } from "./supabase"
import { previewFullProfileExchange } from "../data/drinkingWindowProfileExchange"

describe("isolated UX preview", () => {
  it("returns synthetic profiles without a network connection", async () => {
    const result = await supabase.rpc("list_drinking_window_profile_exchanges", {})
    expect(result.error).toBeNull()
    expect(JSON.stringify(result.data)).toContain("fictif")
    const document = await supabase.rpc("export_drinking_window_profile_exchange", { p_id: "producer" })
    expect(previewFullProfileExchange(document.data).releaseCount).toBe(1)
  })

  it("refuses every write, including imports, staging and publication", async () => {
    for (const name of ["import_drinking_window_profile_exchange", "stage_selected_drinking_window_profile_exchange",
      "publish_reviewed_drinking_window_draft", "create_drinking_window_working_draft", "unknown_future_write"]) {
      const result = await supabase.rpc(name, {})
      expect(result.data).toBeNull()
      expect(result.error?.message).toContain("ne modifie aucune donnée")
    }
  })
})
