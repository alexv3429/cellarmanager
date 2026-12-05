// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { afterEach, describe, expect, it, vi } from "vitest"
import { correctModelledStructure, createGrapeDraft, createModelledStructure, createNarrativeDraft, createStructureDraft } from "../data/commonLibraryFacts"
import { CommonFactDraftEditor } from "./CommonFactDraftEditor"

vi.mock("../data/commonLibraryFacts", () => ({ createNarrativeDraft: vi.fn(), createGrapeDraft: vi.fn(), createStructureDraft: vi.fn(), correctModelledStructure: vi.fn(), createModelledStructure: vi.fn(), getFactReviewFingerprint: vi.fn().mockResolvedValue("fingerprint") }))
vi.mock("./CommonFactSourcePicker", () => ({ CommonFactSourcePicker: ({ revisionId }: { revisionId: string }) => <div>Choose a source for {revisionId}</div> }))
vi.mock("../i18n/useLanguage", () => ({ useLanguage: () => ({ t: (value: string) => value }) }))
afterEach(() => { vi.clearAllMocks(); vi.unstubAllGlobals() })

describe("common fact editor", () => {
  it("prepares a correction while preserving its scope and language", async () => {
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
    vi.mocked(createNarrativeDraft).mockResolvedValue("new")
    const saved = vi.fn(), container = document.createElement("div"), root = createRoot(container)
    document.body.append(container)
    await act(async () => root.render(<CommonFactDraftEditor
      subject={{ id: "p", kind: "producer", name: "Producer", detail: null, parentId: null }}
      predecessor={{ id: "old", family: "narrative", origin: "producer_statement", status: "reviewed", published: true,
        predecessorId: null, firstVintage: 2020, lastVintage: 2022, color: "red", language: "en", confidence: 0.8,
        values: [{ label: "History", value: "Old history" }], sources: [] }} onSaved={saved} onCancel={() => {}} />))
    const area = container.querySelector("textarea")!
    await act(async () => {
      Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, "value")?.set?.call(area, "Corrected history")
      area.dispatchEvent(new Event("input", { bubbles: true }))
    })
    await act(async () => container.querySelector("form")!.dispatchEvent(new Event("submit", { bubbles: true, cancelable: true })))
    expect(createNarrativeDraft).toHaveBeenCalledWith(expect.objectContaining({ subjectId: "p", predecessorId: "old",
      firstVintage: 2020, lastVintage: 2022, color: "red", confidence: 0.8, language: "en", content: "Corrected history" }))
    expect(container.textContent).toContain("Choose a source for new")
    expect(saved).not.toHaveBeenCalled()
    await act(async () => Array.from(container.querySelectorAll("button")).find((button) => button.textContent === "Finish and return to the profile")!.click())
    expect(saved).toHaveBeenCalledOnce()
    await act(async () => root.unmount()); container.remove()
  })
  it("prepares a grape correction without changing its identity", async () => {
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
    vi.mocked(createGrapeDraft).mockResolvedValue("new")
    const saved = vi.fn(), container = document.createElement("div"), root = createRoot(container)
    document.body.append(container)
    await act(async () => root.render(<CommonFactDraftEditor
      subject={{ id: "p", kind: "product", name: "Product", detail: null, parentId: null }}
      predecessor={{ id: "old", family: "grape", origin: "documented_fact", status: "reviewed", published: true,
        predecessorId: null, firstVintage: null, lastVintage: null, color: null,
        values: [{ label: "Grape", value: "Synthetic grape" }, { label: "Proportion", value: "40 %" }], sources: [] }}
      onSaved={saved} onCancel={() => {}} />))
    expect(container.querySelector<HTMLInputElement>('input:not([type="number"])')!.disabled).toBe(true)
    await act(async () => container.querySelector("form")!.dispatchEvent(new Event("submit", { bubbles: true, cancelable: true })))
    expect(createGrapeDraft).toHaveBeenCalledWith(expect.objectContaining({ grape: "Synthetic grape", percentage: 40, predecessorId: "old" }))
    expect(createStructureDraft).not.toHaveBeenCalled()
    await act(async () => root.unmount()); container.remove()
  })
  it("preserves modelled structure details in a correction", async () => {
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
    vi.mocked(correctModelledStructure).mockResolvedValue("new")
    const container = document.createElement("div"), root = createRoot(container)
    document.body.append(container)
    await act(async () => root.render(<CommonFactDraftEditor
      subject={{ id: "p", kind: "product", name: "Product", detail: null, parentId: null }}
      predecessor={{ id: "old", family: "structure", origin: "editorial_estimate", status: "reviewed", published: true,
        predecessorId: null, firstVintage: null, lastVintage: null, color: "red",
        values: [{ label: "Body", value: "3 / 5" }], modelledStructure: { concentration: 4, aromas: ["fruits", "épices"], confidence: "low" }, sources: [] }}
      onSaved={() => {}} onCancel={() => {}} />))
    expect(container.textContent).toContain("modelled hypothesis")
    await act(async () => container.querySelector("form")!.dispatchEvent(new Event("submit", { bubbles: true, cancelable: true })))
    expect(correctModelledStructure).toHaveBeenCalledWith(expect.objectContaining({ predecessorId: "old", concentration: 4, aromas: ["fruits", "épices"], dimensions: { body: 3 } }))
    expect(createStructureDraft).not.toHaveBeenCalled()
    await act(async () => root.unmount()); container.remove()
  })
  it("creates a modelled structure as an unpublished editorial estimate", async () => {
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
    vi.mocked(createModelledStructure).mockResolvedValue("new")
    const container = document.createElement("div"), root = createRoot(container)
    document.body.append(container)
    await act(async () => root.render(<CommonFactDraftEditor
      subject={{ id: "p", kind: "product", name: "Product", detail: null, parentId: null }} onSaved={() => {}} onCancel={() => {}} />))
    const category = container.querySelector("select")!
    await act(async () => { category.value = "structure"; category.dispatchEvent(new Event("change", { bubbles: true })) })
    await act(async () => container.querySelector<HTMLInputElement>('input[type="checkbox"]')!.click())
    const body = container.querySelector<HTMLInputElement>('input[type="number"]')!
    await act(async () => { Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")?.set?.call(body, "3"); body.dispatchEvent(new Event("input", { bubbles: true })) })
    await act(async () => container.querySelector("form")!.dispatchEvent(new Event("submit", { bubbles: true, cancelable: true })))
    expect(createModelledStructure).toHaveBeenCalledWith(expect.objectContaining({ origin: "editorial_estimate", dimensions: { body: 3 }, aromas: [] }))
    expect(createStructureDraft).not.toHaveBeenCalled()
    await act(async () => root.unmount()); container.remove()
  })
})
