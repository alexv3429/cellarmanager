import { useId, useState } from "react"
import { matchesSearch } from "../data/searchFilters"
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
  const [expanded, setExpanded] = useState(false)
  const [index, setIndex] = useState(-1)
  const normalizeDish = (value: string) => value.replace(/œ/gi, "oe").replace(/[-_]+/g, " ")
  const options = groups.flatMap(({ dishes }) => dishes).filter((dish) =>
    matchesSearch([t(dish.name), dish.key, aliases[dish.key], ...dish.searchTerms].filter((value): value is string => Boolean(value)).map(normalizeDish),
      normalizeDish(selected ? t(selected.name) : query)))
  const close = () => { setExpanded(false); setIndex(-1) }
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
      value={selected ? t(selected.name) : query}
      onFocus={(event) => {
        if (selected) event.currentTarget.select()
        setExpanded(true)
      }}
      onClick={() => setExpanded(true)}
      onChange={(event) => {
        onQueryChange(event.target.value)
        if (selected) onSelect(null)
        setIndex(-1)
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
          const next = Math.min(options.length - 1, Math.max(0, index + (event.key === "ArrowDown" ? 1 : -1)))
          setIndex(next)
          document.getElementById(id + "-" + next)?.scrollIntoView?.({ block: "nearest" })
        } else if (event.key === "Enter") {
          event.preventDefault()
          const option = options[index] ?? (!incomplete && options.length === 1 ? options[0] : null)
          if (expanded && option) {
            choose(option)
            event.currentTarget.blur()
          }
        }
      }}
    />
    <div id={id + "-options"} hidden={!expanded} role="listbox" aria-label={t("What are you serving?")}>
      {options.map((dish, n) => <button key={dish.id} id={id + "-" + n} type="button" role="option"
        aria-selected={n === index} tabIndex={-1}
        onMouseDown={(event) => event.preventDefault()}
        onClick={() => {
          choose(dish)
          document.getElementById(id)?.blur()
        }}>{t(dish.name)}</button>)}
    </div>
    {query.trim() && !selected && options.length > 1 && <small role="status">{t("Choose a preparation.")}</small>}
    {query.trim() && !options.length && !incomplete && <small role="status">{t("No known dish. Try another ingredient.")}</small>}
  </div>
}
