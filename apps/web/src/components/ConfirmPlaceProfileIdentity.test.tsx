// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { afterEach, expect, it, vi } from "vitest"
import { confirmPlaceIdentity, getReviewedPlaceIdentity, previewPlaceIdentity } from "../data/drinkingWindowProfileExchange"
import { searchCurationTargets } from "../data/drinkingWindowFallbackAuthoring"
import { ConfirmPlaceProfileIdentity } from "./FullProfileExchangePanel"

vi.mock("../data/drinkingWindowProfileExchange", () => ({ getReviewedPlaceIdentity: vi.fn(), previewPlaceIdentity: vi.fn(), confirmPlaceIdentity: vi.fn() }))
vi.mock("../data/drinkingWindowFallbackAuthoring", () => ({ searchCurationTargets: vi.fn() }))
vi.mock("../i18n/useLanguage", () => ({ useLanguage: () => ({ t: (value: string) => value }) }))
afterEach(() => { vi.clearAllMocks(); vi.unstubAllGlobals() })
it("shows a reused place correspondence without asking for confirmation again", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  vi.mocked(getReviewedPlaceIdentity).mockResolvedValue({ status: "inherited", regionName: "Region", placeName: "Appellation" })
  const container = document.createElement("div"), root = createRoot(container)
  document.body.append(container)
  await act(async () => root.render(<ConfirmPlaceProfileIdentity profileId="profile" kind="appellation"
    place={{ name: "Profile name", region: "Region" }} disabled={false} />))
  expect(container.textContent).toContain("Correspondence reused from an earlier profile: Profile name → Appellation")
  expect(previewPlaceIdentity).not.toHaveBeenCalled()
  expect(container.querySelector("input")).toBeNull()
  await act(async () => root.unmount()); container.remove()
})
it("requires a reviewed canonical place, explanation and confirmation", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  vi.mocked(getReviewedPlaceIdentity).mockResolvedValueOnce({ status: "none", regionName: null, placeName: null })
    .mockResolvedValueOnce({ status: "confirmed", regionName: "Canonical region", placeName: "Canonical region" })
  vi.mocked(searchCurationTargets).mockResolvedValue([{ id: "region", label: "Canonical region", detail: "France" }])
  vi.mocked(previewPlaceIdentity).mockResolvedValue({ status: "ready", profileName: "Profile region", regionName: "Canonical region",
    placeName: "Canonical region", previousPlace: null, previousRegion: null, fingerprint: "hash" })
  vi.mocked(confirmPlaceIdentity).mockResolvedValue()
  const container = document.createElement("div"), root = createRoot(container)
  document.body.append(container)
  await act(async () => root.render(<ConfirmPlaceProfileIdentity profileId="profile" kind="region" place={{ name: "Profile region" }} disabled={false} />))
  await act(async () => [...container.querySelectorAll("button")].find((item) => item.textContent === "Search canonical identities")!.click())
  await act(async () => [...container.querySelectorAll("button")].find((item) => item.textContent === "Canonical region · France")!.click())
  await act(async () => [...container.querySelectorAll("button")].find((item) => item.textContent === "Check shared identities")!.click())
  expect(container.textContent).toContain("Profile region → Canonical region")
  expect(confirmPlaceIdentity).not.toHaveBeenCalled()
  const textarea = container.querySelector("textarea")!
  await act(async () => { Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, "value")?.set?.call(textarea, "These are the same synthetic region.")
    textarea.dispatchEvent(new Event("input", { bubbles: true })) })
  await act(async () => container.querySelector<HTMLInputElement>('input[type="checkbox"]')!.click())
  await act(async () => [...container.querySelectorAll("button")].find((item) => item.textContent === "Confirm these shared identities")!.click())
  expect(confirmPlaceIdentity).toHaveBeenCalledWith("profile", "region", "region", "hash", "These are the same synthetic region.")
  expect(container.textContent).toContain("Correspondence confirmed")
  await act(async () => root.unmount()); container.remove()
})
it("makes an explicit replacement visible before confirmation", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  vi.mocked(getReviewedPlaceIdentity).mockResolvedValue({ status: "confirmed", regionName: "Old region", placeName: "Old region" })
  vi.mocked(searchCurationTargets).mockResolvedValue([{ id: "new", label: "New region", detail: "France" }])
  vi.mocked(previewPlaceIdentity).mockResolvedValue({ status: "replacement", profileName: "Profile region", regionName: "New region",
    placeName: "New region", previousPlace: "Old region", previousRegion: "Old region", fingerprint: "hash" })
  const container = document.createElement("div"), root = createRoot(container)
  document.body.append(container)
  await act(async () => root.render(<ConfirmPlaceProfileIdentity profileId="profile" kind="region" place={{ name: "Profile region" }} disabled={false} />))
  await act(async () => [...container.querySelectorAll("button")].find((item) => item.textContent === "Change this correspondence")!.click())
  await act(async () => [...container.querySelectorAll("button")].find((item) => item.textContent === "Search canonical identities")!.click())
  await act(async () => [...container.querySelectorAll("button")].find((item) => item.textContent === "New region · France")!.click())
  await act(async () => [...container.querySelectorAll("button")].find((item) => item.textContent === "Check shared identities")!.click())
  expect(container.textContent).toContain("Previous correspondence: Old region")
  expect(container.textContent).toContain("replaces an earlier correspondence")
  expect(confirmPlaceIdentity).not.toHaveBeenCalled()
  await act(async () => root.unmount()); container.remove()
})
