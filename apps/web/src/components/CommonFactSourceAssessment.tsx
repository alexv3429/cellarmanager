import { useEffect, useRef, useState } from "react"

import { assessFactSource, getFactSourceLeads, searchFactSourceCatalog,
  type FactSourceCatalogEntry, type FactSourceLead } from "../data/commonLibraryFacts"
import { useLanguage } from "../i18n/useLanguage"
import { Notice } from "./Notice"

export function CommonFactSourceAssessment({ revisionId, fingerprint, onSaved }: {
  revisionId: string; fingerprint: string; onSaved: () => void
}) {
  const { t } = useLanguage()
  const [open, setOpen] = useState(false)
  const [step, setStep] = useState<0 | 1 | 2>(0)
  const [leads, setLeads] = useState<FactSourceLead[]>([])
  const [catalog, setCatalog] = useState<FactSourceCatalogEntry[]>([])
  const [searched, setSearched] = useState(false)
  const [selectedSource, setSelectedSource] = useState("")
  const [name, setName] = useState("")
  const [kind, setKind] = useState("producer")
  const [url, setUrl] = useState("")
  const [claim, setClaim] = useState("")
  const [rightsUrl, setRightsUrl] = useState("")
  const [rights, setRights] = useState("")
  const [claimChecked, setClaimChecked] = useState(false)
  const [rightsChecked, setRightsChecked] = useState(false)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState("")
  const request = useRef<{ signature: string; id: string } | null>(null)
  useEffect(() => {
    let active = true
    setLeads([])
    void getFactSourceLeads(revisionId).then((items) => { if (active) setLeads(items) })
      .catch((caught: unknown) => { if (active) setError(caught instanceof Error ? caught.message : "Unable to read sources") })
    return () => { active = false }
  }, [revisionId])
  function resetChecks() { setClaimChecked(false); setRightsChecked(false) }
  async function show() {
    setOpen(true); setBusy(true); setError("")
    try { setLeads(await getFactSourceLeads(revisionId)) }
    catch (caught) { setError(caught instanceof Error ? caught.message : t("Unable to read sources")) }
    finally { setBusy(false) }
  }
  async function search() {
    setBusy(true); setError("")
    try { setCatalog(await searchFactSourceCatalog(name)); setSearched(true) }
    catch (caught) { setError(caught instanceof Error ? caught.message : t("Unable to read sources")) }
    finally { setBusy(false) }
  }
  async function save() {
    const data = { revisionId, fingerprint, existingSourceId: selectedSource || null, sourceName: name,
      sourceKind: kind, sourceUrl: url, claimNote: claim, rightsUrl, rightsNote: rights, claimChecked, rightsChecked }
    const signature = JSON.stringify(data)
    if (!request.current || request.current.signature !== signature) request.current = { signature, id: crypto.randomUUID() }
    setBusy(true); setError("")
    try { await assessFactSource({ ...data, requestId: request.current.id }); onSaved() }
    catch (caught) { setError(caught instanceof Error ? caught.message : t("Unable to assess this source")) }
    finally { setBusy(false) }
  }
  if (!open) return <div>
    {leads.length ? <><p>{t("Sources proposed by the import — not yet verified:")}</p>
      <ul>{leads.map((lead) => <li key={`${lead.name}:${lead.url}`}>
        {lead.url.startsWith("https://") ? <a href={lead.url} target="_blank" rel="noreferrer">{lead.name}</a> : lead.name}
      </li>)}</ul></> : null}
    <button type="button" onClick={() => void show()}>{t("Review another source")}</button>
    {error ? <Notice role="alert" tone="warning">{t(error)}</Notice> : null}
  </div>
  return <section className="common-fact-source-assessment">
    <h6>{t("Review a source")}</h6>
    <p>{t("Check what the source supports and whether CellarManager may retain and share the reference. This does not publish the information.")}</p>
    <p role="status">{t(step === 0 ? "Step 1 of 3 · Identify the source" : step === 1 ? "Step 2 of 3 · Check the information" : "Step 3 of 3 · Check reuse rights")}</p>
    {step === 0 ? <>
    {leads.length ? <><p>{t("Sources proposed in the imported file:")}</p><ul>{leads.map((lead) => <li key={`${lead.name}:${lead.url}`}>
      <button type="button" disabled={busy} onClick={() => { setName(lead.name); setUrl(lead.url); setSelectedSource(""); resetChecks() }}>{lead.name}</button>
      {lead.url.startsWith("https://") ? <> · <a href={lead.url} target="_blank" rel="noreferrer">{t("Open source")}</a></> : null}
    </li>)}</ul></> : null}
    <label>{t("Source name")}<input value={name} maxLength={160} disabled={busy}
      onChange={(event) => { setName(event.target.value); setSelectedSource(""); setSearched(false); setCatalog([]); resetChecks() }} /></label>
    <button type="button" disabled={busy || name.trim().length < 2} onClick={() => void search()}>{t("Find an existing source")}</button>
    {catalog.length ? <label>{t("Existing source (optional)")}
      <select value={selectedSource} disabled={busy} onChange={(event) => {
        const id = event.target.value, source = catalog.find((item) => item.id === id)
        setSelectedSource(id); resetChecks()
        if (source) { setName(source.name); setKind(source.kind) }
      }}>
        <option value="">{t("Choose a source")}</option>
        {catalog.map((source) => <option key={source.id} value={source.id} disabled={!source.usable}>
          {source.name}{source.usable ? "" : ` · ${t("rights not available")}`}
        </option>)}
      </select></label> : null}
    {searched && !catalog.length ? <p role="status">{t("No existing source found. You can describe a new source below.")}</p> : null}
    <label>{t("Source type")}<select value={kind} disabled={busy || !!selectedSource} onChange={(event) => { setKind(event.target.value); resetChecks() }}>
      <option value="producer">{t("Producer")}</option><option value="critic">{t("Critic")}</option>
      <option value="provider">{t("Information provider")}</option><option value="vintage-report">{t("Vintage report")}</option>
      <option value="regulatory">{t("Official source")}</option><option value="owner">{t("Cellar owner")}</option>
      <option value="cellarmanager">{t("CellarManager")}</option>
    </select></label>
    <label>{t("Source page")}<input type="url" value={url} maxLength={1000} disabled={busy} onChange={(event) => { setUrl(event.target.value); resetChecks() }} /></label>
    <button type="button" disabled={busy || name.trim().length < 3 || !url.startsWith("https://")}
      onClick={() => setStep(1)}>{t("Continue")}</button>
    </> : null}
    {step === 1 ? <>
    <label>{t("What does this source support?")}<textarea value={claim} maxLength={2000} disabled={busy} onChange={(event) => { setClaim(event.target.value); resetChecks() }} /></label>
    <label className="common-fact-source-assessment__confirmation"><input type="checkbox" checked={claimChecked} disabled={busy} onChange={(event) => setClaimChecked(event.target.checked)} />{t("I checked that the source supports this information.")}</label>
    <button type="button" disabled={busy || !claimChecked || claim.trim().length < 20} onClick={() => setStep(2)}>{t("Continue")}</button>
    </> : null}
    {step === 2 ? <>
    <label>{t("Page explaining reuse rights")}<input type="url" value={rightsUrl} maxLength={1000} disabled={busy} onChange={(event) => { setRightsUrl(event.target.value); setRightsChecked(false) }} /></label>
    <label>{t("Why can this information be retained and shared?")}<textarea value={rights} maxLength={2000} disabled={busy} onChange={(event) => { setRights(event.target.value); setRightsChecked(false) }} /></label>
    <label className="common-fact-source-assessment__confirmation"><input type="checkbox" checked={rightsChecked} disabled={busy} onChange={(event) => setRightsChecked(event.target.checked)} />{t("I checked the rights to retain and share this reference.")}</label>
    <button type="button" disabled={busy || !claimChecked || !rightsChecked || name.trim().length < 3 || !url.startsWith("https://")
      || !rightsUrl.startsWith("https://") || claim.trim().length < 20 || rights.trim().length < 20} onClick={() => void save()}>{t("Save this source assessment")}</button>
    </> : null}
    {step > 0 ? <button type="button" disabled={busy} onClick={() => setStep(step === 2 ? 1 : 0)}>{t("Back")}</button> : null}
    <button type="button" disabled={busy} onClick={() => { setOpen(false); setStep(0) }}>{t("Close")}</button>
    {error ? <Notice role="alert" tone="warning">{t(error)}</Notice> : null}
  </section>
}
