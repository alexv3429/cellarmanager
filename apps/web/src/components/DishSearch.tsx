import { useId, useState } from "react"
import { matchesSearch, normalizeSearchText } from "../data/searchFilters"
import { useLanguage } from "../i18n/useLanguage"

// Each alias leads to one or more reviewed preparations, never a guessed recipe.
const aliases: Record<string, string> = {
  "tomato-pasta": "pates pasta spaghetti penne tomate napolitaine",
  "creamy-pasta": "pates pasta spaghetti penne tagliatelles creme",
  "chicken-cream": "volaille poulet creme",
  "roast-chicken-mushrooms": "volaille poulet roti champignons",
  "duck-cherry": "volaille canard cerise",
  "grilled-beef": "boeuf steak entrecote grillade",
  "beef-stew": "boeuf mijote bourguignon",
  "oysters-shellfish": "huitres coquillages fruits de mer",
  "salmon-lemon": "poisson saumon citron",
  "sushi-sashimi": "poisson cru",
  "white-fish-butter": "poisson blanc beurre",
}

export interface DishSearchOption {
  id: string
  key: string
  name: string
  searchTerms: string[]
  literal?: boolean
}

export function DishSearch({ groups, selected, onSelect, disabled, query, onQueryChange, incomplete }: {
  incomplete?: boolean
  query: string
  onQueryChange: (value: string) => void
  groups: { label: string; dishes: DishSearchOption[] }[]
  selected: DishSearchOption | null
  onSelect: (dish: DishSearchOption | null) => void
  disabled: boolean
}) {
  const { t } = useLanguage()
  const id = useId()
  // Licensed source labels are exact text, never application translation keys.
  const displayName = (dish: DishSearchOption) => dish.literal ? dish.name : t(dish.name)
  const [expanded, setExpanded] = useState(false)
  const [activeId, setActiveId] = useState<string | null>(null)
  const normalizeDish = (value: string) => value.replace(/œ/gi, "oe")
    .replace(/[\p{P}]/gu, (character) => character === "/" ? "/" : " ")
  // Identical labels do not establish identity. Keep every reference intact,
  // but do not ask people to choose between visually identical options.
  const byLabel = new Map<string, DishSearchOption[]>()
  for (const dish of groups.flatMap(({ dishes }) => dishes)) {
    const label = normalizeSearchText(normalizeDish(displayName(dish)))
    const existing = byLabel.get(label) ?? []
    if (!existing.some((item) => item.id === dish.id)) existing.push(dish)
    byLabel.set(label, existing)
  }
  const searchableKey = (key: string) => /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i.test(key) ? undefined : key
  const options = [...byLabel.values()].map((items) => items.filter((dish) =>
    matchesSearch([displayName(dish), searchableKey(dish.key), aliases[dish.key], ...dish.searchTerms].filter((value): value is string => Boolean(value)).map(normalizeDish),
      normalizeDish(selected ? displayName(selected) : query))))
    .filter((items) => items.length > 0)
    .map((items) => ({ dish: items[0], ambiguous: items.length > 1 }))
  const index = options.findIndex((option) => !option.ambiguous && option.dish.id === activeId)
  const close = () => { setExpanded(false); setActiveId(null) }
  const choose = (dish: DishSearchOption) => {
    close()
    onSelect(dish)
  }

  return <div className="pairing-builder__dish">
    <label htmlFor={id}>{t("What are you serving?")}</label>
    <input id={id} role="combobox" type="search" autoComplete="off" disabled={disabled}
      aria-expanded={expanded} aria-autocomplete="list" aria-controls={id + "-options"}
      aria-activedescendant={index >= 0 ? id + "-" + index : undefined}
      placeholder={t("Search a dish, e.g. pasta…")}
      value={selected ? displayName(selected) : query}
      onFocus={(event) => {
        if (selected) event.currentTarget.select()
        setExpanded(true)
      }}
      onClick={() => setExpanded(true)}
      onChange={(event) => {
        onQueryChange(event.target.value)
        if (selected) onSelect(null)
        setActiveId(null)
        setExpanded(true)
      }}
      onBlur={close}
      onKeyDown={(event) => {
        if (event.nativeEvent.isComposing) return
        if (event.key === "Escape") {
          event.preventDefault()
          close()
        } else if (event.key === "ArrowDown" || event.key === "ArrowUp") {
          event.preventDefault()
          setExpanded(true)
          const direction = event.key === "ArrowDown" ? 1 : -1
          let next = index < 0 && direction < 0 ? options.length : index
          do { next += direction } while (next >= 0 && next < options.length && options[next].ambiguous)
          if (next >= 0 && next < options.length) {
            setActiveId(options[next].dish.id)
            document.getElementById(id + "-" + next)?.scrollIntoView?.({ block: "nearest" })
          }
        } else if (event.key === "Enter") {
          event.preventDefault()
          const option = options[index] ?? (activeId === null && !incomplete && options.length === 1 ? options[0] : null)
          if (expanded && option && !option.ambiguous) {
            choose(option.dish)
            event.currentTarget.blur()
          }
        }
      }}
    />
    <div id={id + "-options"} hidden={!expanded} role="listbox" aria-label={t("What are you serving?")}>
      {options.map(({ dish, ambiguous }, n) => <button key={dish.id} id={id + "-" + n} type="button" role="option"
        aria-selected={n === index} disabled={ambiguous} tabIndex={-1}
        onMouseDown={(event) => event.preventDefault()}
        onClick={() => {
          choose(dish)
          document.getElementById(id)?.blur()
        }}>{displayName(dish)}{ambiguous && <> — {t("Several preparations share this name")}</>}</button>)}
    </div>
    {query.trim() && !selected && options.length > 1 && <small role="status">{t("Choose a preparation.")}</small>}
    {query.trim() && !options.length && !incomplete && <small role="status">{t("No known dish. Try another ingredient.")}</small>}
  </div>
}
