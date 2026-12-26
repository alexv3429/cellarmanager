// @vitest-environment jsdom
import { act } from "react"
import { createRoot } from "react-dom/client"
import { expect, it, vi } from "vitest"
import { DishSearch, type DishSearchOption } from "./DishSearch"
import { LanguageContext } from "../i18n/LanguageContext"
import { translate } from "../i18n/messages"

it.each([
  ["en", "Several preparations share this name"],
  ["fr", "Plusieurs préparations portent ce nom"],
] as const)("does not offer indistinguishable identities as interchangeable options in %s", async (language, message) => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  const selected = vi.fn()
  const dishes: DishSearchOption[] = [
    { id: "source-a", key: "a", name: "Roast courgette", searchTerms: [] },
    { id: "source-b", key: "b", name: "Roast courgette!", searchTerms: [] },
    { id: "source-c", key: "c", name: "Roast courgette with herbs", searchTerms: [] },
  ]
  const target = document.createElement("div")
  document.body.appendChild(target)
  const root = createRoot(target)
  try {
    await act(async () => root.render(<LanguageContext.Provider value={{ language, preference: language, setSavedPreference: vi.fn(),
      t: (key, values) => translate(language, key, values) }}><DishSearch groups={[{ label: "test", dishes }]} selected={null} onSelect={selected}
      query="Roast courgette" onQueryChange={vi.fn()} disabled={false} /></LanguageContext.Provider>))
    const input = target.querySelector<HTMLInputElement>("input")!
    await act(async () => input.focus())
    const options = [...target.querySelectorAll<HTMLButtonElement>('[role="option"]')]
    expect(options).toHaveLength(2)
    expect(options[0].disabled).toBe(true)
    expect(options[0].textContent).toContain(message)
    await act(async () => options[0].click())
    expect(selected).not.toHaveBeenCalled()
    await act(async () => input.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowDown", bubbles: true })))
    await act(async () => input.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", bubbles: true })))
    expect(selected).toHaveBeenCalledWith(dishes[2])
  } finally { await act(async () => root.unmount()); target.remove(); vi.unstubAllGlobals() }
})

it("keeps meaningful punctuation available to distinguish preparations", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  const dishes: DishSearchOption[] = [
    { id: "one", key: "one", name: "Roots / leaves", searchTerms: [] },
    { id: "two", key: "two", name: "Roots leaves", searchTerms: [] },
  ]
  const target = document.createElement("div")
  const root = createRoot(target)
  try {
    await act(async () => root.render(<DishSearch groups={[{ label: "test", dishes }]} selected={null} onSelect={vi.fn()}
      query="roots" onQueryChange={vi.fn()} disabled={false} />))
    const options = [...target.querySelectorAll<HTMLButtonElement>('[role="option"]')]
    expect(options.map((option) => option.textContent)).toEqual(["Roots / leaves", "Roots leaves"])
    expect(options.every((option) => !option.disabled)).toBe(true)
  } finally { await act(async () => root.unmount()); vi.unstubAllGlobals() }
})

it("allows a unique alias to distinguish otherwise identical displayed names", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  const dishes: DishSearchOption[] = [
    { id: "almond", key: "almond", name: "Tart", searchTerms: ["Almond tart"] },
    { id: "lemon", key: "lemon", name: "Tart", searchTerms: ["Lemon tart"] },
  ]
  const onSelect = vi.fn()
  const target = document.createElement("div")
  const root = createRoot(target)
  try {
    await act(async () => root.render(<DishSearch groups={[{ label: "test", dishes }]} selected={null} onSelect={onSelect}
      query="almond" onQueryChange={vi.fn()} disabled={false} />))
    const options = [...target.querySelectorAll<HTMLButtonElement>('[role="option"]')]
    expect(options).toHaveLength(1)
    expect(options[0].disabled).toBe(false)
    await act(async () => options[0].click())
    expect(onSelect).toHaveBeenCalledWith(dishes[0])
  } finally { await act(async () => root.unmount()); vi.unstubAllGlobals() }
})

it("does not switch the active keyboard identity when suggestions refresh", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  const dishes: DishSearchOption[] = [
    { id: "first", key: "first", name: "First dish", searchTerms: [] },
    { id: "second", key: "second", name: "Second dish", searchTerms: [] },
  ]
  const onSelect = vi.fn()
  const target = document.createElement("div")
  document.body.appendChild(target)
  const root = createRoot(target)
  const render = (items: DishSearchOption[]) => <DishSearch groups={[{ label: "test", dishes: items }]} selected={null}
    onSelect={onSelect} query="" onQueryChange={vi.fn()} disabled={false} />
  try {
    await act(async () => root.render(render(dishes)))
    const input = target.querySelector<HTMLInputElement>("input")!
    await act(async () => input.focus())
    await act(async () => input.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowDown", bubbles: true })))
    await act(async () => root.render(render([dishes[1]])))
    await act(async () => input.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", bubbles: true })))
    expect(onSelect).not.toHaveBeenCalled()
    await act(async () => input.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowDown", bubbles: true })))
    await act(async () => input.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", bubbles: true })))
    expect(onSelect).toHaveBeenCalledWith(dishes[1])
  } finally { await act(async () => root.unmount()); target.remove(); vi.unstubAllGlobals() }
})

it("does not match query words against opaque reference identifiers", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  const dishes: DishSearchOption[] = [
    { id: "00000000-0000-4000-8000-000000000001", key: "00000000-0000-4000-8000-000000000001", name: "Roasted roots plot 15", searchTerms: [] },
    { id: "00000000-0000-4000-8000-000000001500", key: "00000000-0000-4000-8000-000000001500", name: "Roasted roots plot 78", searchTerms: [] },
  ]
  const target = document.createElement("div")
  const root = createRoot(target)
  try {
    await act(async () => root.render(<DishSearch groups={[{ label: "test", dishes }]} selected={null} onSelect={vi.fn()}
      query="roasted roots plot 15" onQueryChange={vi.fn()} disabled={false} />))
    expect([...target.querySelectorAll('[role="option"]')].map((option) => option.textContent)).toEqual(["Roasted roots plot 15"])
  } finally { await act(async () => root.unmount()); vi.unstubAllGlobals() }
})

it("does not translate an exact licensed source label that resembles an application message", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true)
  const target = document.createElement("div"); const root = createRoot(target)
  try {
    await act(async () => root.render(<LanguageContext.Provider value={{ language: "fr", preference: "fr", setSavedPreference: vi.fn(),
      t: (key, values) => translate("fr", key, values) }}><DishSearch groups={[]} selected={{ id: "source", key: "source", name: "Red", searchTerms: [], literal: true }}
      onSelect={vi.fn()} query="" onQueryChange={vi.fn()} disabled={false} /></LanguageContext.Provider>))
    expect(target.querySelector<HTMLInputElement>("input")?.value).toBe("Red")
  } finally { await act(async () => root.unmount()); vi.unstubAllGlobals() }
})
