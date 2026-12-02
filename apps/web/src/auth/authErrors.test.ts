import { describe, expect, it } from "vitest"
import { createClient } from "@supabase/supabase-js"

import { getAuthErrorMessage } from "./authErrors"

describe("authentication errors", () => {
  it("does not expose a non-JSON upstream response as a parser error", () => {
    expect(getAuthErrorMessage(new SyntaxError("Unexpected token 'U', Unauthorized is not valid JSON")))
      .toBe("The authentication service returned an unexpected response. Reload the page and try again.")
  })

  it("retains useful authentication errors", () => {
    expect(getAuthErrorMessage(new Error("Invalid login credentials")))
      .toBe("Invalid login credentials")
  })

  it("handles the actual Supabase error for a plain-text 401", async () => {
    const client = createClient("https://example.test", "test-key", {
      auth: { persistSession: false, autoRefreshToken: false },
      global: { fetch: async () => new Response("Unauthorized\n", { status: 401 }) },
    })
    const { error } = await client.auth.signInWithPassword({
      email: "test@example.test", password: "test-password",
    })
    expect(error?.name).toBe("AuthUnknownError")
    expect(getAuthErrorMessage(error)).toBe(
      "The authentication service returned an unexpected response. Reload the page and try again.",
    )
  })

  it("handles unknown errors", () => {
    expect(getAuthErrorMessage(null)).toBe("Unable to complete authentication")
  })
})
