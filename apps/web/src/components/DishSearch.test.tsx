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
