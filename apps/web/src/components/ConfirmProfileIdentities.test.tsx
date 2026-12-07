// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { afterEach, describe, expect, it, vi } from "vitest"
import { confirmProfileIdentityDecision, previewProfileIdentityDecision } from "../data/drinkingWindowProfileExchange"
import { ConfirmProfileIdentities } from "./ConfirmProfileIdentities"

vi.mock("../data/drinkingWindowProfileExchange", () => ({ previewProfileIdentityDecision: vi.fn(), confirmProfileIdentityDecision: vi.fn() }))
vi.mock("../i18n/useLanguage", () => ({ useLanguage: () => ({ t: (value: string) => value }) }))
afterEach(() => { vi.resetAllMocks(); vi.unstubAllGlobals() })

describe("confirming profile identities without vintages", () => {
  it("shows both names and requires explicit confirmation", async () => {
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
    const mapping = { producer_id: "producer", cuvees: { source: "product" } }
    vi.mocked(previewProfileIdentityDecision).mockResolvedValue({ status: "ready", producerName: "Shared producer",
      cuvees: [{ profileName: "Profile cuvée", sharedName: "Shared cuvée" }], previewSha256: "hash" })
    vi.mocked(confirmProfileIdentityDecision).mockResolvedValue()
    const container = document.createElement("div"), root = createRoot(container)
    document.body.append(container)
    await act(async () => root.render(<ConfirmProfileIdentities profileId="profile" profileName="Profile producer" mapping={mapping} disabled={false} />))
    await act(async () => container.querySelector("button")!.click())
    expect(container.textContent).toContain("Profile producer → Shared producer")
    expect(container.textContent).toContain("Profile cuvée → Shared cuvée")
    const button = Array.from(container.querySelectorAll("button")).find((item) => item.textContent === "Confirm these shared identities")!
    expect(button.disabled).toBe(true)
    const textarea = container.querySelector("textarea")!
    await act(async () => { Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, "value")!.set!.call(textarea, "Checked both synthetic identity names.")
      textarea.dispatchEvent(new Event("input", { bubbles: true })) })
    await act(async () => container.querySelector<HTMLInputElement>('input[type="checkbox"]')!.click())
    await act(async () => button.click())
    expect(confirmProfileIdentityDecision).toHaveBeenCalledWith("profile", mapping, "hash", "Checked both synthetic identity names.", true)
    expect(container.textContent).toContain("No vintage or drinking date was created")
    await act(async () => root.unmount()); container.remove()
  })
  it("does not offer to save conflicting identities", async () => {
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
    vi.mocked(previewProfileIdentityDecision).mockResolvedValue({ status: "conflict", producerName: "Shared producer", cuvees: [], previewSha256: "hash" })
    const container = document.createElement("div"), root = createRoot(container)
    document.body.append(container)
    await act(async () => root.render(<ConfirmProfileIdentities profileId="profile" profileName="Profile producer" mapping={{ producer_id: "producer" }} disabled={false} />))
    await act(async () => container.querySelector("button")!.click())
    expect(container.textContent).toContain("conflict with existing decisions")
    expect(container.querySelector('input[type="checkbox"]')).toBeNull()
    expect(confirmProfileIdentityDecision).not.toHaveBeenCalled()
    await act(async () => root.unmount()); container.remove()
  })
})
