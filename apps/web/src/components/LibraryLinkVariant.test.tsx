// @vitest-environment jsdom
import { act } from "react"
import { createRoot, type Root } from "react-dom/client"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { supabase } from "../data/supabase"
import type { LibraryWine } from "../data/libraryDirectory"
import { LibraryWineLink } from "./LibrarySearch"
import { LibraryContext } from "./useLibrary"
import { WineIdentity } from "./WineIdentity"

vi.mock("../data/supabase", () => ({ supabase: { rpc: vi.fn() } }))
const rpc = vi.mocked(supabase.rpc)
const sample: LibraryWine = {
  producer_id: "winery", product_id: "single-product", version: "version",
  producer: "Ferme des Oliviers", cuvee: "Le Passage", color: "red", classification: null,
  appellation: "Rives", area: null, vintage: 2015, format_ml: 500, status: "produced", traits: {},
}
let host: HTMLDivElement
let root: Root
function response(data: unknown, error: unknown = null) {
  return Promise.resolve({ data, error }) as unknown as ReturnType<typeof supabase.rpc>
}

beforeEach(() => {
  vi.useFakeTimers()
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  rpc.mockReset()
  host = document.createElement("div")
  document.body.appendChild(host)
  root = createRoot(host)
})
afterEach(async () => {
  await act(async () => root.unmount())
  host.remove()
  vi.unstubAllGlobals()
  vi.useRealTimers()
})

async function find(rows: LibraryWine[], color = "other", vintage: number | null = null) {
  rpc.mockImplementationOnce(() => response({ status: "deferred", token: "private-version", facts: [] }))
    .mockImplementationOnce(() => response({ items: rows, version: "directory", complete: true, places: [] }))
  await act(async () => root.render(<LibraryWineLink householdId="home" wineId="bottle" vintage={vintage}
    color={color} formatMl={500} canLink onChanged={() => {}} />))
  await act(async () => {
    const input = host.querySelector("input")!
    Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")!.set!.call(input, "Pass")
    input.dispatchEvent(new Event("input", { bubbles: true }))
  })
  await act(async () => vi.advanceTimersByTimeAsync(150))
  return [...host.querySelectorAll(".library-line")]
}

describe("private bottle and selected library variant", () => {
  it.each([
    { color: "white", vintage: 2015, reverse: true },
    { color: "red", vintage: 2015, reverse: false },
    { color: "white", vintage: 2014, reverse: false },
    { color: "white", vintage: 2015, reverse: false },
  ])("sends the visible variant and detaches without a variant: %j", async ({ color, vintage, reverse }) => {
    const choices = [sample, { ...sample, color: "white" }, { ...sample, color: "white", vintage: 2014 }]
    const lines = await find(reverse ? choices.reverse() : choices)
    const line = lines.find(row => row.textContent?.includes(color) && row.textContent.includes(String(vintage)))!
    rpc.mockImplementationOnce(() => response({
      status: "linked", token: "next", product: { ...sample, color, vintage }, facts: [],
    }))
    await act(async () => line.querySelector("button")!.click())
    expect(rpc).toHaveBeenLastCalledWith("set_library_link", {
      p_action: "link", p_wine_id: "bottle", p_expected: "private-version", p_version: "version",
      p_product_id: "single-product", p_non_vintage: false,
      p_variant: { vintage, color, format_ml: 500, status: "produced" },
    })
    expect(host.querySelector(".library-line")!.textContent).toContain(String(vintage))
    rpc.mockImplementationOnce(() => response({ status: "deferred", token: "after", facts: [] }))
    await act(async () => host.querySelector("button")!.click())
    expect(rpc).toHaveBeenLastCalledWith("set_library_link", expect.objectContaining({
      p_action: "detach", p_variant: null, p_product_id: null, p_non_vintage: false, p_expected: "next",
    }))
  })

  it("does not offer a variant contradicting a known bottle and reports a late server conflict", async () => {
    const white = { ...sample, color: "white" }
    const lines = await find([sample, { ...white, vintage: 2014 }, { ...white, format_ml: 375 }, white], "white", 2015)
    expect(lines.map(line => !!line.querySelector("button"))).toEqual([false, false, false, true])
    expect(lines[0].textContent).toContain("Different color")
    rpc.mockImplementationOnce(() => response(null, { code: "22023", message: "incompatible" }))
    await act(async () => lines[3].querySelector("button")!.click())
    expect(host.querySelector('[role="alert"]')?.textContent).toContain("does not match")
  })

  it("keeps explicitly non-vintage separate from an unknown year", async () => {
    const [row] = await find([{ ...sample, vintage: null, status: "non_vintage" }])
    rpc.mockImplementationOnce(() => response({ status: "linked", product: sample, token: "next", facts: [] }))
    await act(async () => row.querySelector("button")!.click())
    expect(rpc).toHaveBeenLastCalledWith("set_library_link", expect.objectContaining({
      p_non_vintage: true, p_variant: { vintage: null, color: "red", format_ml: 500, status: "non_vintage" },
    }))
  })

  it("renders a selected year without rewriting the private label, then forgets it on detachment", async () => {
    const wine = { ...sample, id: "original", vintage: null, color: "other", format_ml: 500 }
    await act(async () => root.render(<LibraryContext.Provider value={{
      version: "selected", wines: { original: { version: "v", product_id: "single-product", traits: { vintage: 2014 } } },
      receipts: [], pending: 0, limited: false, retrying: false, failed: false,
      deposit: async () => {}, refresh: () => {},
    }}><WineIdentity wine={wine} /></LibraryContext.Provider>))
    expect(host.querySelector(".wine-name")?.textContent).toContain("2014")
    expect(wine.vintage).toBeNull()
    await act(async () => root.render(<WineIdentity wine={wine} />))
    expect(host.querySelector(".wine-name")?.textContent).toContain("Vintage not documented")
  })
})
