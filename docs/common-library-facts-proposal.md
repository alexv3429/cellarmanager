# Common library: non-window facts — design under review

Status: **owner-approved direction for local implementation, not a deployment authorization**.
It refines ADR 009. Existing
producer, product, release, package and place identities remain the only
canonical catalogue; no household or imported file is a canonical subject.

## Why the existing fields are insufficient

The relational canonical identity tables and source/evidence tables already
exist. The older `enrichment_*_profiles` contain structured parameters for an
earlier modelling system; they should not be relabelled as verified history,
grape composition or serving advice. The place exchange format can contain
history, grapes, style and pairing text, while the producer exchange includes
structure and pairing contributions. The existing contribution archive
retains these documents, but archive retention alone does not provide reviewed,
directly queryable common facts or a publication lifecycle for them.

There is also a legacy `enrichment_researched_fact_claims` reader for
product/release country, grapes, sweetness and alcohol. Its stored value is
JSON and its historical research trail includes a household review. It is an
existing operational fact path, not a second canonical identity catalogue.
It must be inventoried and deliberately bridged to the typed common library
with provenance and rights intact; do not silently duplicate its claims or
replace its reader, or expose household review data. The local protected
backup used in this rehearsal had zero such claim rows, but other installations
may not. The foundation migration does not migrate or disable that path.

## Proposed boundaries and invariants

1. Reuse existing canonical IDs, source records, evidence policies and curator
   permissions. JSON remains an import/export/provenance artifact. The
   authoritative values of integrated facts must be relational columns or
   relations, queryable by subject, fact type, scope and publication status.
2. A fact is scoped to exactly one existing canonical producer, product,
   release, package or place; a place-vintage/color context is represented
   explicitly when relevant. It must not be keyed to a household or accidentally
   treat an inferred release as confirmed.
3. Use clearly typed values and constraints appropriate to the information:
   narrative text and language for history or advice; separately addressable
   grape names and optional proportions; bounded structural attributes with
   documented scale; and pairing advice with a clear subject and source.
   Missing data must remain missing, not become zero or invented values.
4. A candidate revision is distinct from the currently published fact. Retain
   immutable provenance, author/reviewer, source permissions, before/after
   content fingerprints, reason and predecessor. Reject stale baselines and
   conflicting edits; do not silently overwrite or attach an earlier approval
   to a changed fact or source.
5. Publication must be atomic, explicitly scoped and coherent with the
   reference's existing selective window publication and restoration. Publishing
   one fact cannot publish unrelated windows or other draft facts. Preserved
   records and evidence are referenced, not duplicated. Before/after additions,
   corrections and removals must be visible to the curator.
6. Authorized curator operations and SQL/RPC readers must enforce the same
   common/private boundary. Only reviewed, reusable published facts are exposed
   as common advice; drafts and restricted provenance are curator-only. The
   import itself does not publish or grant reuse rights.
7. Tests must cover each identity scope, producer/appellation/region imports,
   repeated imports, version changes, conflicting drafts, rights and source
   changes, curator and ordinary roles, atomic failure, restoration and the
   unchanged 281-window draft. No invented wine advice may enter production.

## First local foundation

The proposed local migration `20261201050000` establishes an independently
scoped revision root tied to an existing wine entity **or** geographic place,
four assertion origins, temporal/vintage and colour context, predecessor and
review metadata. A narrative record has exactly one named history, terroir,
vinification, ageing, service, pairing or style column; grapes and bounded
structure measurements use separate typed relations. Evidence is linked to
existing evidence records with distinct support, contradiction or context
roles. Draft and reviewed records coexist; reviewed content and links are
immutable, and review requires a current reviewed supporting source with
storage, display and shared-reuse rights. A supporting source must have the
same canonical subject and compatible colour/vintage scope; broader sources
may remain context but cannot silently approve a more specific fact.
Version-membership infrastructure
points at existing reference versions without copying facts. There is no
household key, JSON knowledge payload, duplicate canonical identity or source.

This is **foundation only**. Application authoring, import/export, granular
source applicability, compatibility with existing researched-fact claims,
automated review decisions, the shared publication and
restoration transactions, impact/fingerprint integration, public readers and
role/device end-to-end testing are not yet implemented. In particular, the
mere existence of the membership table is not selective publication; do not
enable facts or expose them as published user-facing advice until version operations
are extended and tested to preserve them atomically. No new facts or profiles
were published by this migration.

A fail-closed database guard prevents the existing window-only publisher from
activating a snapshot containing typed facts, or silently discarding previously
published typed facts. This temporary guard must be replaced only as part of the
fully tested, integrated publication and restoration workflow; it is not an
implementation of that workflow.

A local curator-only reader and library panel now distinguish facts belonging
to the active reference from drafts, without relying on household data. They
are read-only: their synthetic published example is not a real publication,
and the user-facing reader remains intentionally unimplemented.

## Sensory model extensions

Local migrations `20261202050000`–`20261202070000` extend the typed structure
relation with a one-to-one concentration/confidence/scope record and ordered,
individually queryable aroma rows. They preserve the source's wording and mark
the values as modelled hypotheses rather than measured facts. Revisions and
selective publications refer to the same canonical subjects and existing
sources; no duplicate catalogue or JSON-based operational store is created.
The fingerprint adds the extension only when present, preserving previously
stored hashes. Reviewed details are immutable and a complete correction keeps
the model's original scope and confidence. Imported source pointers require
separate review. Other types of structure input remain in the contribution
until explicitly supported; importing does not publish.
