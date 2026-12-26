import { type FormEvent, type ReactNode, useEffect, useState } from "react"

import {
  getWineFactSuggestions,
  parseWineFacts,
  prepareWineFacts,
  SWEETNESS_CATEGORIES,
  sweetnessLabel,
  updateWineFacts,
  type WineFactsSource,
  type WineFactSuggestions,
  type WineGrapeDraft,
} from "../data/wineFacts"
import { Notice } from "./Notice"
import { useLibrary } from "./useLibrary"
import { useLanguage } from "../i18n/useLanguage"
import { formatLocalizedNumber } from "../i18n/formatting"
import type { WineKnowledgeItem } from "../data/wineLibraryKnowledge"

interface WineFactsPanelProps {
  canManageCellar?: boolean
  isOnline: boolean
  knowledge?: ReactNode
  referenceKnowledge?: WineKnowledgeItem[]
  wine: WineFactsSource & {
    id: string
    wine_reference_id?: string | null
  }
}

const EMPTY_GRAPE: WineGrapeDraft = {
  name: "",
  percentage: "",
}

function alcoholLabel(value: number, language: "en" | "fr"): string {
  return `${formatLocalizedNumber(value, language, {
    maximumFractionDigits: 2,
    minimumFractionDigits: 0,
  })}%`
}

export function WineFactsPanel({
  canManageCellar = false,
  isOnline,
  knowledge,
  referenceKnowledge = [],
  wine,
}: WineFactsPanelProps) {
  const { language, t } = useLanguage()
  const library = useLibrary()
  const sourceAllowed = isOnline && library.authorizationCurrent !== false && !library.limited
  const [sourceSession, setSourceSession] = useState({ allowed: sourceAllowed, epoch: 0 })
  if (sourceSession.allowed !== sourceAllowed) {
    setSourceSession({ allowed: sourceAllowed, epoch: sourceSession.epoch + (sourceAllowed ? 1 : 0) })
  }
  const sourceScope = JSON.stringify([wine, library.version, library.pairing_version])
  const sourceKey = JSON.stringify([sourceScope, sourceSession.epoch])
  const parsed = (() => {
    try {
      return { facts: parseWineFacts(wine), error: null }
    } catch (caughtError: unknown) {
      return {
        facts: null,
        error:
          caughtError instanceof Error
            ? caughtError.message
            : "Unable to read wine facts",
      }
    }
  })()

  const [isEditing, setIsEditing] = useState(false)
  const [isSaving, setIsSaving] = useState(false)
  const [country, setCountry] = useState("")
  const [region, setRegion] = useState("")
  const [classification, setClassification] = useState("")
  const [vineyard, setVineyard] = useState("")
  const [grapes, setGrapes] = useState<WineGrapeDraft[]>([
    { ...EMPTY_GRAPE },
  ])
  const [sweetness, setSweetness] = useState("")
  const [alcoholPercent, setAlcoholPercent] = useState("")
  const [certifications, setCertifications] = useState("")
  const [error, setError] = useState<string | null>(null)
  const [message, setMessage] = useState<string | null>(null)
  const [suggestionSnapshot, setSuggestionSnapshot] =
    useState<{ key: string; value: WineFactSuggestions } | null>(null)
  const suggestions = sourceAllowed && suggestionSnapshot?.key === sourceKey ? suggestionSnapshot.value : null
  const [seeded, setSeeded] = useState<{ scope: string; payload: string } | null>(null)
  const seededCurrent = seeded === null || (sourceAllowed && seeded.scope === sourceScope &&
    suggestions !== null && seeded.payload === JSON.stringify(suggestions))
  const [suggestionError, setSuggestionError] =
    useState<string | null>(null)

  useEffect(() => {
    setIsEditing(false)
    setIsSaving(false)
    setError(null)
    setMessage(null)
  }, [wine.id])

  useEffect(() => {
    setSuggestionSnapshot(null)
    setSuggestionError(null)

    if (!sourceAllowed || !canManageCellar) {
      return
    }

    let cancelled = false

    void getWineFactSuggestions(wine.id)
      .then((nextSuggestions) => {
        if (!cancelled) {
          setSuggestionSnapshot({ key: sourceKey, value: nextSuggestions })
        }
      })
      .catch((caughtError: unknown) => {
        if (!cancelled) {
          setSuggestionError(
            caughtError instanceof Error
              ? caughtError.message
              : "Unable to load reference suggestions",
          )
        }
      })

    return () => {
      cancelled = true
    }
  }, [canManageCellar, sourceAllowed, sourceKey, wine.id])

  function startEditing(fillMissingSuggestions = false) {
    if (!canManageCellar || !parsed.facts) {
      return
    }

    const suggested =
      fillMissingSuggestions && suggestions?.status === "available"
        ? suggestions.values
        : null

    setSeeded(fillMissingSuggestions && suggested ? { scope: sourceScope, payload: JSON.stringify(suggestions) } : null)
    setCountry(parsed.facts.country ?? suggested?.country ?? "")
    setRegion(parsed.facts.region ?? suggested?.region ?? "")
    setClassification(
      parsed.facts.classification ?? suggested?.classification ?? "",
    )
    setVineyard(parsed.facts.vineyard ?? suggested?.vineyard ?? "")
    setGrapes(
      parsed.facts.grapeComposition.length > 0
        ? parsed.facts.grapeComposition.map((grape) => ({
            name: grape.name,
            percentage:
              grape.percentage === null
                ? ""
                : String(grape.percentage),
          }))
        : suggested && suggested.grapeComposition.length > 0
          ? suggested.grapeComposition.map((grape) => ({
              name: grape.name,
              percentage:
                grape.percentage === null
                  ? ""
                  : String(grape.percentage),
            }))
        : [{ ...EMPTY_GRAPE }],
    )
    setSweetness(
      parsed.facts.sweetnessCategory ??
        suggested?.sweetnessCategory ??
        "",
    )
    setAlcoholPercent(
      parsed.facts.alcoholPercent === null
        ? suggested?.alcoholPercent === null ||
          suggested?.alcoholPercent === undefined
          ? ""
          : String(suggested.alcoholPercent)
        : String(parsed.facts.alcoholPercent),
    )
    setCertifications(parsed.facts.certifications.join(", "))
    setError(null)
    setMessage(null)
    setIsEditing(true)
  }

  function updateGrape(
    index: number,
    field: keyof WineGrapeDraft,
    value: string,
  ) {
    setGrapes((current) =>
      current.map((grape, grapeIndex) =>
        grapeIndex === index
          ? { ...grape, [field]: value }
          : grape,
      ),
    )
  }

  async function saveFacts(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (!canManageCellar || !seededCurrent) return
    setError(null)
    setMessage(null)

    if (!isOnline) {
      setError(t("Reconnect before editing wine facts."))
      return
    }

    setIsSaving(true)

    try {
      const nextFacts = prepareWineFacts({
        alcoholPercent,
        certifications,
        classification,
        country,
        grapeComposition: grapes,
        region,
        sweetnessCategory: sweetness,
        vineyard,
      })

      await updateWineFacts(wine.id, nextFacts)
      setIsEditing(false)
      setMessage(t("Wine facts saved. Waiting for synchronization."))
    } catch (caughtError: unknown) {
      setError(
        caughtError instanceof Error
          ? caughtError.message
          : "Unable to save wine facts",
      )
    } finally {
      setIsSaving(false)
    }
  }

  const facts = parsed.facts
  const grapeKnowledge = referenceKnowledge.filter((item) => sourceAllowed && (item.category === "Grape" ||
    (item.category === "grapes" && (item.scope === "product" || item.scope === "release"))))
  const grapeScopeRank = { release: 0, product: 1, producer: 2, appellation: 3, region: 4 }
  const bestGrapeRank = Math.min(...grapeKnowledge.map((item) => grapeScopeRank[item.scope]))
  const referenceGrapes = grapeKnowledge.filter((item) => grapeScopeRank[item.scope] === bestGrapeRank)
    .filter((item, index, list) => list.findIndex((other) => other.text.toLowerCase() === item.text.toLowerCase()) === index)
  const hasFacts =
    facts !== null &&
    (facts.country !== null ||
      facts.region !== null ||
      facts.classification !== null ||
      facts.vineyard !== null ||
      facts.grapeComposition.length > 0 ||
      facts.sweetnessCategory !== null ||
      facts.alcoholPercent !== null ||
      facts.certifications.length > 0 || referenceGrapes.length > 0)

  return (
    <section
      aria-labelledby="wine-facts-heading"
      className="wine-facts"
    >
      <div className="wine-detail-section-heading">
        <div>
          <h2 id="wine-facts-heading">{t("Wine facts")}</h2>
          <p>{t("Origin, composition, style, and label details for this catalog wine.")}</p>
        </div>

        {canManageCellar && !isEditing ? (
          <button
            disabled={!isOnline || facts === null}
            onClick={() => startEditing(false)}
            title={
              isOnline ? undefined : "Reconnect before editing"
            }
            type="button"
          >{t("Edit facts")}</button>
        ) : null}
      </div>

      {!isOnline ? (
        <Notice tone="warning">{t("Wine facts remain visible offline. Reconnect before editing them.")}</Notice>
      ) : null}

      {parsed.error ? (
        <Notice role="alert" tone="error">
          {parsed.error}
        </Notice>
      ) : null}

      {message ? (
        <Notice role="status" tone="success">
          {message}
        </Notice>
      ) : null}

      {error ? (
        <Notice role="alert" tone="error">
          {error}
        </Notice>
      ) : null}

      {suggestionError ? (
        <Notice role="status" tone="warning">{t("Reviewed reference suggestions are temporarily unavailable.")}</Notice>
      ) : null}

      {suggestions?.status === "available" && suggestions.values ? (
        <aside className="wine-facts__suggestions">
          <div>
            <strong>{t("Reviewed fact suggestions")}</strong>
            <p>
              {[
                suggestions.values.country,
                suggestions.values.region,
                suggestions.values.subregion,
                suggestions.values.classification,
                suggestions.values.vineyard,
                suggestions.values.grapeComposition.length > 0
                  ? suggestions.values.grapeComposition
                      .map((grape) => grape.name)
                      .join(", ")
                  : null,
                suggestions.values.sweetnessCategory
                  ? sweetnessLabel(suggestions.values.sweetnessCategory)
                  : null,
                suggestions.values.alcoholPercent === null
                  ? null
                  : alcoholLabel(suggestions.values.alcoholPercent, language),
              ]
                .filter(Boolean)
                .join(" · ")}
            </p>
            {suggestions.values.grapeNote ? (
              <small>{suggestions.values.grapeNote}</small>
            ) : null}
            <details><summary>{t("Sources")}</summary><ul className="wine-facts__suggestion-sources">
              {suggestions.sources.map((source) => (
                <li key={`${source.kind}-${source.name}`}>
                  {source.url ? (
                    <a
                      href={source.url}
                      rel="noreferrer"
                      target="_blank"
                    >
                      {source.name}
                    </a>
                  ) : (
                    source.name
                  )}
                  {source.identifierScheme && source.identifierValue
                    ? ` · ${source.identifierScheme} ${source.identifierValue}`
                    : ""}
                </li>
              ))}
            </ul></details>
            <small>{t("Nothing is applied until you review and save it.")}</small>
          </div>

          {canManageCellar && !isEditing ? (
            <button
              disabled={!isOnline}
              onClick={() => startEditing(true)}
              type="button"
            >{t("Fill missing reviewed facts")}</button>
          ) : null}

          <small className="wine-facts__suggestions-scope">{t("Suggestions combine reviewed references and published, attributable web research. Typical appellation grapes never claim an exact blend without bottle-level evidence.")}</small>
        </aside>
      ) : null}

      {canManageCellar && isEditing && !seededCurrent && <Notice role="status" tone="warning">
        {t("Documentary authorization needs to be refreshed.")}
        <button type="button" onClick={() => startEditing(false)}>{t("Edit facts")}</button>
      </Notice>}
      {canManageCellar && isEditing && seededCurrent ? (
        <form
          className="wine-facts__form"
          onSubmit={(event) => void saveFacts(event)}
        >
          <div className="wine-facts__origin-fields">
            <label>{t("Country")}<input
                disabled={isSaving}
                onChange={(event) => setCountry(event.target.value)}
                placeholder={t("France")}
                value={country}
              />
            </label>

            <label>{t("Region")}<input
                disabled={isSaving}
                onChange={(event) => setRegion(event.target.value)}
                placeholder={t("Burgundy")}
                value={region}
              />
            </label>

            <label>{t("Classification")}<input
                disabled={isSaving}
                onChange={(event) =>
                  setClassification(event.target.value)
                }
                placeholder={t("Premier Cru, DOCG…")}
                value={classification}
              />
            </label>

            <label>{t("Vineyard / site")}<input
                disabled={isSaving}
                onChange={(event) => setVineyard(event.target.value)}
                placeholder={t("Climat, vineyard, parcel…")}
                value={vineyard}
              />
            </label>
          </div>

          <fieldset className="wine-facts__grapes">
            <legend>{t("Grape composition")}</legend>
            <p>{t("Percentages are optional. A known partial composition may total less than 100%.")}</p>

            <div className="wine-facts__grape-list">
              {grapes.map((grape, index) => (
                <div
                  className="wine-facts__grape-row"
                  key={`${index}-${grapes.length}`}
                >
                  <label>
                    <span className="visually-hidden">{t("Grape")}{index + 1}
                    </span>
                    <input
                      disabled={isSaving}
                      onChange={(event) =>
                        updateGrape(index, "name", event.target.value)
                      }
                      placeholder={t("Grape variety")}
                      value={grape.name}
                    />
                  </label>

                  <label className="wine-facts__percentage">
                    <span className="visually-hidden">{t("Grape")}{index + 1}{t("percentage")}</span>
                    <input
                      disabled={isSaving}
                      inputMode="decimal"
                      onChange={(event) =>
                        updateGrape(
                          index,
                          "percentage",
                          event.target.value,
                        )
                      }
                      placeholder={t("% optional")}
                      value={grape.percentage}
                    />
                  </label>

                  <button
                    aria-label={`Remove grape ${grape.name || index + 1}`}
                    disabled={isSaving}
                    onClick={() =>
                      setGrapes((current) => {
                        const next = current.filter(
                          (_, grapeIndex) => grapeIndex !== index,
                        )
                        return next.length > 0
                          ? next
                          : [{ ...EMPTY_GRAPE }]
                      })
                    }
                    type="button"
                  >{t("Remove")}</button>
                </div>
              ))}
            </div>

            <button
              disabled={isSaving || grapes.length >= 20}
              onClick={() =>
                setGrapes((current) => [
                  ...current,
                  { ...EMPTY_GRAPE },
                ])
              }
              type="button"
            >{t("Add grape")}</button>
          </fieldset>

          <div className="wine-facts__style-fields">
            <label>{t("Sweetness")}<select
                disabled={isSaving}
                onChange={(event) => setSweetness(event.target.value)}
                value={sweetness}
              >
                <option value="">{t("Not set")}</option>
                {SWEETNESS_CATEGORIES.map((category) => (
                  <option key={category} value={category}>
                    {sweetnessLabel(category)}
                  </option>
                ))}
              </select>
            </label>

            <label>{t("Alcohol (% vol.)")}<input
                disabled={isSaving}
                inputMode="decimal"
                onChange={(event) =>
                  setAlcoholPercent(event.target.value)
                }
                placeholder={t("13.5")}
                value={alcoholPercent}
              />
            </label>

            <label className="wine-facts__certifications-field">{t("Certifications")}<textarea
                disabled={isSaving}
                onChange={(event) =>
                  setCertifications(event.target.value)
                }
                placeholder={t("Organic, Demeter, HVE…")}
                rows={2}
                value={certifications}
              />
              <small>{t("Separate labels with commas or new lines.")}</small>
            </label>
          </div>

          <Notice tone="info">{t("These remain household-maintained facts. Reviewed enrichment can fill missing fields only after you choose and save them.")}</Notice>

          <div className="wine-facts__actions">
            <button disabled={!isOnline || isSaving} type="submit">
              {isSaving ? "Saving…" : "Save facts"}
            </button>
            <button
              disabled={isSaving}
              onClick={() => {
                setIsEditing(false)
                setError(null)
              }}
              type="button"
            >{t("Cancel")}</button>
          </div>
        </form>
      ) : facts && hasFacts ? (
        <div className="wine-facts__content">
          <dl className="wine-facts__metadata">
            {facts.country !== null ? <div>
              <dt>{t("Country")}</dt>
              <dd>{facts.country}</dd>
            </div> : null}
            {facts.region !== null ? <div>
              <dt>{t("Region")}</dt>
              <dd>{facts.region}</dd>
            </div> : null}
            {facts.classification !== null ? <div>
              <dt>{t("Classification")}</dt>
              <dd>{facts.classification}</dd>
            </div> : null}
            {facts.vineyard !== null ? <div>
              <dt>{t("Vineyard / site")}</dt>
              <dd>{facts.vineyard}</dd>
            </div> : null}
            {facts.sweetnessCategory !== null ? <div>
              <dt>{t("Sweetness")}</dt>
              <dd>{sweetnessLabel(facts.sweetnessCategory)}</dd>
            </div> : null}
            {facts.alcoholPercent !== null ? <div>
              <dt>{t("Alcohol")}</dt>
              <dd>{alcoholLabel(facts.alcoholPercent, language)}</dd>
            </div> : null}
          </dl>

          <div className="wine-facts__lists">
            {facts.grapeComposition.length > 0 || referenceGrapes.length > 0 ? <div>
              <h3>{t("Grapes")}</h3>
              {facts.grapeComposition.length > 0 ? (
                <ul className="wine-facts__tags">
                  {facts.grapeComposition.map((grape) => (
                    <li key={grape.name.toLowerCase()}>
                      {grape.name}
                      {grape.percentage === null
                        ? ""
                        : ` · ${grape.percentage}%`}
                    </li>
                  ))}
                </ul>
              ) : null}
              {referenceGrapes.length > 0 ? <div>
                <small>{t("Grapes from shared knowledge")}</small>
                <ul className="wine-facts__tags">{referenceGrapes.map((item) => <li key={`${item.scope}-${item.text}`}>
                  {item.text} · {item.published ? t("Published reference") : item.editorialShared ? t("Shared editorial estimate") : item.reviewed ? t("Reviewed, not published") : t("Unreviewed documentation")}
                  {item.provisionalIdentity ? <> · {t("Unconfirmed exact documentary match")}</> : null}
                  {item.sources.length ? <details><summary>{t("Sources")}</summary><ul>{item.sources.map((source) => <li key={`${source.name}-${source.url}`}>
                    {source.url ? <a href={source.url} target="_blank" rel="noreferrer">{source.name}</a> : source.name}
                  </li>)}</ul></details> : null}
                </li>)}</ul>
              </div> : null}
            </div> : null}

            {facts.certifications.length > 0 ? <div>
              <h3>{t("Certifications")}</h3>
              {facts.certifications.length > 0 ? (
                <ul className="wine-facts__tags">
                  {facts.certifications.map((certification) => (
                    <li key={certification.toLowerCase()}>
                      {certification}
                    </li>
                  ))}
                </ul>
              ) : (
                <p>{t("Not set")}</p>
              )}
            </div> : null}
          </div>
        </div>
      ) : facts ? (
        <div className="wine-facts__empty">
          <p>{t("No additional facts recorded yet.")}</p>
          <small>{t("Add only what you know; missing values stay unknown rather than being guessed.")}</small>
        </div>
      ) : null}
      {sourceAllowed ? knowledge : null}
    </section>
  )
}
