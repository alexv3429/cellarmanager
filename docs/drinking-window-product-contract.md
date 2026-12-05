# Drinking windows — product contract and execution plan

**Status: owner-confirmed contract, clarified 30 November 2026.** This is
the single product definition for the drinking-window feature. It records the
owner's requested end state, not a claim that the current application already
does it. The [living release record](drinking-window-release-plan.md) tracks
implementation and deployment. Where older design notes or pilot procedures
conflict with this contract, this contract governs the target; the older text
must be reconciled before general release. A passing PR is not a released
feature.

## Binding architecture — common reference library, 30 November 2026

The CellarManager reference library is a durable, evolving **common knowledge
base**, independent of any household. It is not a list of uploaded files and
is not limited to drinking windows. Its operational source of truth is the
normalized relational SQL reference in Supabase PostgreSQL, logically and
securely separated from household data within the preferred single database.
It must be directly queryable by subject and relationship through authorized
SQL/API access. JSON is an import/export and provenance format, not the runtime
reference; retaining the original JSON does not replace relationally integrated
knowledge. See [ADR 009](adr/009-common-sql-reference-library.md).
Producer, cuvée, vintage/release, bottle
format, appellation and region identities, their curated aliases and
relationships, known characteristics, oenological profiles, source pointers,
rights and revision history form the shared reference. Household inventories,
labels, mappings, private dates and personal preferences remain private and
must never become global knowledge merely because a user entered them.

Common knowledge must distinguish documented facts, producer statements,
editorial estimates and recommendations. Its SQL model uses typed fields and
relations rather than a generic key/value or JSONB knowledge store. Each
assertion has an appropriate canonical scope, temporal context where relevant,
source rights, revisions and review history; potentially conflicting sources
may coexist without being silently merged. Grapes, terroir, vinification,
ageing, service and food pairings are supported architectural directions.
Their future consumers are separate work, but administration and selective,
recoverable publication of the integrated reference are Gate 5 foundations.

The existing canonical wine identities and geographic identities are the
starting point, not a reason to create another producer/cuvée/place catalogue.
An LWIN identifier is an attributed external identifier and a useful matching
source, not a prerequisite for a CellarManager identity or a universal source
of truth. A contribution, including an imported JSON profile, proposes facts
or changes **about existing or explicitly created canonical identities**; the
file is preserved as contribution evidence, not made the identity of a
producer, cuvée or place. Resolve ambiguity and conflicting claims visibly;
never merge identities merely because their names look alike.

```mermaid
flowchart LR
    F["Profile import or curator contribution"] --> Q["Validate, match canonical identities and review"]
    Q --> L["CellarManager common reference library"]
    L --> W["Drinking-window reader: producer/cuvée → appellation → region"]
    L -. "later integrations" .-> A["Manual wine entry"]
    L -. "later integrations" .-> I["CSV / Excel matching"]
    L -. "later integrations" .-> O["Label recognition and normalization"]
    L -. "later integrations" .-> E["Other oenological enrichment"]
    H["Household wines, inventory and private choices"] --> W
    H -. "confirmed local link; no automatic shared edit" .-> L
```

The library must let authorized curators **browse and maintain the canonical
subject itself**, not merely its import history: inspect published facts and
their sources, create or edit a proposed revision, import another contribution,
compare changes and publish a reviewed, explicitly selected scope. A subject
can have a published state and a separate revision in progress at the same
time. Preserve source attribution and review decisions, allow previous states
to be inspected and safely restored, and protect unrelated published subjects
and drafts. Exact repeat imports are idempotent; updated documents are matched
to the established canonical subject using verified identities, not silently
created as duplicate subjects. Reuse valid prior identity decisions when their
scope and evidence still apply; expose changed or ambiguous cases for review.

A reviewed publication makes only its stated changes available to all
households; it must not accidentally publish unrelated pending contributions.
For example, publishing an individually reviewed Burgaud profile must neither
publish the other research in draft 2 nor discard already published profiles.
The existing 281-window draft, evidence, reviews and mappings must remain
intact. The implementation must verify content, provenance, permissions,
concurrency, rollback and resulting scope; snapshot publication is acceptable
only if these guarantees hold. No real or fictional advice is published by
this contract. Changes to the data model require the owner's design approval
before implementation, and remote changes or real publication require
separate explicit authorization.

The first Gate 5 consumer of the library is the drinking-window engine and its
existing producer/cuvée → appellation → region precedence, private overrides and
three-year provenance. An eventual manual-entry flow should, for example,
offer known Burgaud cuvées and vintages and fill available facts while always
allowing the user to create a wine not yet in the reference. Manual entry,
CSV/Excel and label-recognition integrations are planned separately below;
they must reuse the same identities, never impose a reference match, and do
not expand the current Gate 5 implementation by implication.

This clarification overrides conflicting older descriptions of the library as
an import archive or a drinking-window-only store. It does not approve a new
physical schema, authorize publication, change private data, reopen Gate 4 or
impose a real-cellar coverage threshold. The current implementation and its
remaining gaps are recorded in the [common-library audit](shared-reference-library-audit.md).

## Binding delivery clarification — owner decision, 25 November 2026

Subject to the 30 November architecture above, this section supersedes conflicting acceptance criteria in the release record, PR #231 and earlier audits. Gate 4 validates generic functionality; Gate 5 delivers it. Neither requires reconciliation of the owner's real cellar, ingestion or publication of the supplied real profile bundle, or any real-cellar coverage threshold (90%, 95% or otherwise). Preserve existing research for separate operational curation.

Gate 4 (PR #231, slot 5/6): use an isolated deterministic synthetic cellar and self-contained fixtures (roughly 30–50 representative wines, not a mandatory count). Prove complete producer, appellation and region import, schema validation, canonical matching, reusable audited household mappings without rewriting labels, curator review, publication, versioning, rollback and reader/display. Cover nominal and boundary cases: ambiguity, missing identities/vintages, colour, format, classification, scope, precedence, private overrides, offsets, idempotency, quarantine, authorization and cross-household isolation. Published eligible profiles must beat the labelled legacy estimate; unpublished or invalid rows must never become live advice. Reuse existing tests, remove accidental dependencies on preloaded real identities, and verify migrations on an isolated database. Preserve applied migration history; distinguish real-data corrections from generic schema work. Run SQL/security tests, git diff --check and npm run web:ci, plus required repository CI before merge. Record evidence and remaining defects; owner merges manually.

UX acceptance across Gates 4 and 5: everyday wine cards show a concise maturity status, three dates or an honest unavailable state, and source. Details, provenance and personal adjustments are available on demand. Separate advanced profile import, editing, canonical administration, review and publication into permission-controlled workspaces; do not clutter routine inventory operations. Verify mobile usability and ordinary-user versus curator journeys. Preserve existing profile facts and pairing provenance; new pairing inference remains outside the first drinking-window release.

Gate 5 (slot 6/6): deploy validated code and schema, verify official app/mobile, controlled test-profile publication and cross-cellar visibility, private preference protection, authorization, rollback and emergency disablement. Use isolated or safely scoped test identities; never publish fictitious advice as genuine wine guidance. Record build, migration and postflight evidence. Legacy retirement remains a separate explicit owner decision after operational review; it is not required for generic delivery. No real profile is approved by this clarification.

Operational follow-up: reconcile personal labels through persistent mappings, curate and publish real profiles, measure coverage by shared/private/legacy/unavailable source, and review eventual legacy cutover separately. Gate 5 includes the common-library foundations specified above, but no additional PR is implied. Historical audit evidence remains historical, not a merge gate.

## 1. What a cellar owner receives

For a wine with a confirmed canonical identity, CellarManager presents **one
coherent three-year window**:

1. Start tasting: the first useful year to open and assess the wine.
2. Probable start of the optimal period.
3. Probable end of the optimal period. This is not an expiry date.

All three years come from **one selected record**. We never take one year from
a producer profile and another from a region or model. We do not infer an
unlisted vintage from a fixed `vintage + N` formula. The card shows the
selected source, exact scope, profile version, explanation, and whether the
dates are source-published or a reviewed editorial estimate.

```mermaid
flowchart TD
    I["Identify the wine and its vintage"] --> W{"Has the cellar owner set dates for this wine?"}
    W -- Yes --> O["Use those three cellar dates"]
    W -- No --> P{"Has the owner set a cellar-only producer rule covering this wine and vintage?"}
    P -- Yes --> O
    P -- No --> R["Search the shared profiles in the order below"]
    R --> F{"First complete, eligible match?"}
    F -- Yes --> S["Use its three dates from one profile"]
    F -- No --> Z["Show no shared window and explain why"]
    S --> A["Apply this person's younger/older offset, if set"]
    A --> D["Show the dates and where they came from"]
    O --> D
    Z --> D
```

The shared-profile search stops at the first complete, eligible match:

| Order | Shared source | Required match |
| --- | --- | --- |
| 1 | Exact producer and cuvée | Producer, cuvée, vintage, appellation, region and colour. |
| 2 | Shared producer profile | Same producer, vintage and colour; a curator explicitly stated which wines its general row covers. |
| 3 | Appellation profile | Same appellation, vintage and colour; this wine belongs to the reviewed ageing group. |
| 4 | Region profile | Same region, vintage and colour; this wine belongs to the reviewed ageing group. |

This diagram is the **target after legacy-model retirement**. During the
transition, if no eligible shared row matches, the existing model may still
provide a clearly labelled provisional estimate; it is never a shared
profile and must not be counted as profile coverage. After cutover, an
unmatched wine has no shared recommendation until a suitable profile is
reviewed, although an explicit cellar-only choice can still supply dates. A
cellar-only producer rule is different from a shared producer profile: the
cellar owner enters their own three years for a stated producer, vintage and
scope of wines; it affects only their cellar. It cannot silently carry over
to another vintage or to every cuvée.

**Product versus cellar data (owner clarification, 22 November 2026):** The
release must deliver a working shared-profile system and use the supplied
profiles to establish a useful initial shared base. Separately, each cellar
owner maintains their own labels, local-to-shared links and cellar preferences
in the app. An administrator maintains or enriches common profiles in the
app. Neither routine activity requires a developer, code change or PR.

Near-complete coverage of the owner's cellar remains a useful outcome to
measure and improve; it is not an application-release gate requiring that
cellar's every label be cleaned or every missing profile be authored first.
The earlier 95% cellar-specific working threshold is therefore a diagnostic
target, not a condition for passing Gate 4 or releasing the generic product.
Report profile, private-choice, legacy-only and unmatched results separately;
do not count the old model as shared-profile coverage or claim a profile is
published merely because its JSON parsed. Where a wine lacks a safe match,
the app must explain that and support correction or enrichment through its
normal user/curator workflows. Supplied producer and place profiles can be
reviewed and added separately; processing every file is not a release gate.

An exact shared row must match the **canonical producer, cuvée, vintage,
appellation, region and colour**. An explicitly
size-specific record must match the bottle size; otherwise size is not used
to invent a different window. Approved aliases can resolve identity, but OCR
text or fuzzy similarity alone cannot authorize a profile match. If identity
is ambiguous or the recorded appellation and region contradict each other,
the app asks for correction instead of guessing. A producer-wide row is only
used when a curator explicitly defined it as applicable; the absence of a
cuvée-specific row does not itself make another row generic.

**Local labels are not the identity system (owner clarification, 2 November
2026).** A cellar owner may enter and keep an approximate producer/cuvée
description. CellarManager must use those fields to *find* the corresponding
shared identity, not require the owner to rewrite the wine card into canonical
terminology. The workflow distinguishes three states: local description,
suggested shared match, and confirmed shared link. A unique match supported
by approved aliases or other exact, consistent identity fields may be linked
automatically with an audit trail; an OCR or fuzzy candidate alone remains a
suggestion and cannot activate a shared drinking window. For an ambiguous
candidate, the app offers a focused, preferably batchable owner review rather
than a manual search for every wine. If the shared identity does not yet
exist, the wine remains locally usable and the missing identity enters the
curator queue. When the shared catalogue gains a verified producer, cuvée or
release, CellarManager retries unresolved local wines. None of these steps
silently rewrites the owner's description or turns a household spelling into
a global alias. Gate 4 must measure confirmed links, suggested matches and
unresolved wines separately; the current one-by-one identity review panel is
not sufficient evidence of this contract at cellar scale. Cellar-specific
cleanup itself is not a release gate or a reason to create a developer PR.

**Reusable household identity decisions (owner clarification, 2 November
2026).** Reconcile in this order, once per local naming pattern rather than
once per bottle: (1) the household's producer spelling → canonical producer;
(2) that producer's local cuvée spelling, with appellation and colour as
discriminators → canonical cuvée; (3) its vintage → the canonical release, if
that release exists and is unambiguous. A cuvée decision normally covers all
vintages. A documented rename or change of identity requires separate,
non-overlapping vintage ranges (for example Burgaud's Les Charmes/Ruyère
era); the app must never apply a timeless alias across such a boundary by
default. An explicit wine-card identity remains a higher-priority exception.
Producer-only reference rows may use the confirmed producer even when the
cuvée has no canonical product yet. Exact-release rows require the product
and release and all applicable place, colour and format checks. These are
identity decisions, **not** approval of the dates. When supplied profiles are
processed, use this same hierarchy; each missing shared identity or unresolved
name stays visible rather than becoming an inferred match. Processing the
entire supplied batch is not a condition of Gate 5.

The same distinction applies to geography. A cellar's region spelling can
be linked once to a shared region or subregion; its appellation spelling can
be linked within that region to a shared appellation. These links belong to
the household, are auditable and reusable across vintages, and do not edit
wine descriptions or create global aliases. An appellation outside the
chosen region is invalid. The shared-window reader uses the confirmed local
place links for the same wine, but a place link never approves or invents a
drinking-window row. The owner must be able to remove or correct a link.

At appellation and region scope, a reviewed ageing category or an explicit
all-wines applicability statement is required where wines have materially
different ageing styles. Membership is reviewed, not inferred from price,
prestige, or a generic label. Thus a long-ageing Côte du Py row never silently
applies to Les Charmes or every Morgon. A region uses its **own** vintage data;
no fallback copies dates from another region. Colour and vintage remain exact.

### Personal choices and precedence

- Cellar-only three-date values for one wine take precedence over everything.
- A cellar-only producer rule can supply explicit three-date values for a
  stated scope and vintage. It takes precedence over shared profiles but
  never changes them or another cellar.
- A personal younger/older offset shifts **all three years together** after a
  shared or model source has been selected. The card shows the underlying
  dates and the adjusted dates. It does not alter the shared database, and it
  does not silently shift explicit private dates a second time.
- Removing a private choice restores the next applicable source. A later
  shared update never overwrites private choices.

**Confirmed ownership rule (29 October 2026):** explicit wine dates and
cellar-only producer rules belong to a cellar and are editable by its owner,
so they apply to that cellar's members. A general younger/older offset belongs
to an individual account and affects only that person's view. Neither private
choice changes the shared database.

### Concrete selection examples

| Situation | Expected result |
| --- | --- |
| Published Burgaud / Côte du Py / 2022 exact row is 2025 / 2028–2040 | Use that complete row, labelled producer + cuvée + vintage. |
| Same row, personal offset +2 years | Display shared 2025 / 2028–2040 and personal 2027 / 2030–2042; no shared edit. |
| No exact Côte du Py 2022 row, but a reviewed applicable Morgon 2022 group exists | Use the complete Morgon row, labelled appellation estimate. |
| No applicable Morgon row, but a reviewed applicable Beaujolais 2022 group exists | Use the complete Beaujolais row, labelled region estimate. |
| Neither broader group includes this wine | Do not borrow another group's dates; during transition only, a clearly labelled old-model estimate may be shown if safe. After cutover, show no shared recommendation. |
| The cellar owner entered dates for this wine or a cellar-only Burgaud rule covering it | Use those cellar dates and preserve them through future shared updates. |

### Retiring the old model and checking differences

**Owner clarification (1 November 2026):** The old calculation is a
temporary bridge, not a permanent tier of the new reference hierarchy. The
intended end state uses only explicit cellar choices and eligible, reviewed
producer → appellation → region profiles. Do not average, combine or choose
between old and new dates according to which seems closer.

Before retiring the old model, compare its **unadjusted** three-year estimate
with a proposed profile's three years only for a cellar wine linked to the
**same confirmed canonical shared wine identity**, vintage and applicable
bottle format. A similar name, an unlinked cellar wine or a broad region
analogue is not enough to establish that comparison. Compare each milestone
separately; if any corresponding years differ by **five years or more**, flag
that wine and the specific year difference for human review. This is a
diagnostic, not an automatic rejection of the profile or a reason to keep the
old value. Differences below five years do not by themselves require review.
If either complete triplet is missing, report the comparison as unavailable
rather than inventing a gap. Personal offsets and cellar overrides must not
distort this comparison.

The release record must report how many active wines are served by reviewed
profiles, cellar choices, the old model alone, and no window. The old model
can be removed from the user-facing advice path only after the remaining
legacy-only wines and any material differences have been examined and the
owner has accepted the cutover; until then its presence remains explicit.

## 2. How the shared database changes

Regular users may propose an addition or correction to an individual drinking
window, including a missing vintage. The proposal is visible as **pending**;
it never changes published advice by itself. A user cannot submit an entire
producer/appellation/region profile through the bulk-import interface.

A curator has a specific CellarManager permission. A curator can review and
edit a user proposal, or create/correct a shared window directly. The same
curator **may approve and publish their own reviewed work**; a second curator
is not required. The action is audited with identity, before/after values,
provenance and version. Mandatory validation and a preview of changed wine
advice remain, but routine updates do not require a developer PR, a separate
publisher, or each household owner's approval. An approved version becomes
available across users; private wine/producer choices continue to win.

```mermaid
flowchart LR
    U["User proposes one addition or correction"] --> Q["Pending shared proposal"]
    C["Curator authors or edits directly"] --> R["Curator review workspace"]
    Q --> R
    J["Curator imports complete profile JSON"] --> V["Schema, identity, source and diff preview"]
    V --> R
    R --> X{"Validation and explicit curator approval pass?"}
    X -- No --> Z["Keep draft or reject with reason"]
    X -- Yes --> P["Publish an immutable shared version"]
    P --> A["All users can receive the matching profile"]
    A --> L["Private choices remain untouched"]
```

For a bulk profile import, the curator sees the whole proposed change: new
identities, added/changed/removed vintage rows, unsupported source claims,
conflicts, and affected advice. One explicit batch approval may publish a
validated set; it need not require hundreds of repetitive clicks. Invalid or
unverified rows are quarantined with reasons and cannot be silently
published with the rest. Importing a file is **not** approval. Every published
row retains its source and editorial provenance. Publication is atomic,
versioned and reversible; replacing a profile does not erase its history.

The initial activation may use a pilot cellar to verify the selection engine,
interface and safety controls. That is a **temporary deployment gate**, not
the normal contribution process. Once the feature is generally released,
curator-approved shared updates are available without per-household opt-in.
No user gets a private override rewritten by publication.

## 3. Profiles and exchange format

CellarManager maintains shared producer, appellation and region profiles.
The supplied producer JSON v1.1 files are the first input, not test fixtures
to discard after a pilot. The exchange contract must support complete
producer-profile import, not only extract exact-release date
candidates. A corresponding versioned exchange schema is needed for
appellation and region profiles. A curator can upload and publish those
profiles from the app after the review above; a regular user cannot use the
bulk uploader.

```mermaid
flowchart TD
    I["Canonical shared identity: producer / cuvée / place / vintage"]
    I --> W["Versioned three-date windows + applicability"]
    I --> M["Profile facts: history, grapes, style and service"]
    I --> E["Sources, confidence, rights and review history"]
    M --> R["Display on wine card"]
    M --> F["Future pairing suggestions, separately labelled"]
    W --> D["Drinking-window selector"]
    E --> D
```

The optional profile facts may include a short producer/place history,
grapes, acidity, sweetness, body, structure, serving advice and direct
pairing guidance. The supplied producer files already contain some cuvée,
structure and pairing fields. Their provenance and scope must be retained.
These facts are not themselves drinking-window dates, and an inferred pairing
must be labelled as such. Gate 5 must preserve them with provenance and make
library maintenance possible; broader display and new pairing inference can
follow the date engine and are not gates for its first release.

## 4. Execution plan — six gates, at most six PRs through deployment

Each gate has a deliverable and a testable exit condition. The
[living release record](drinking-window-release-plan.md) must show **not
started / in progress / verified / deployed** for each gate, with evidence.
Every PR touching this feature must name the gate it advances, list what is
still missing, and update that record. A merge alone never moves a gate to
**deployed**. A change to this contract requires an explicit decision in the
record; implementation cannot silently redefine the flow.

**Hard PR budget:** existing [PR #227](https://github.com/alexv3429/cellarmanager/pull/227)
is **1/6 (Gate 0)**, not a prelude to six more PRs. Gates 1–5 have one PR
each, slots **2/6–6/6**. A fix found before a gate PR merges goes into that
same PR; a fix found after merge is included in the next gate PR. Gate 5's
slot includes the changes needed for deployment, but its merge alone is not
completion: the official app and database must pass its post-deployment checks.
If this budget cannot safely deliver the contract, stop and ask the owner to
decide what changes; do not silently open a seventh PR or declare success.

| PR slot | Gate | Work to deliver | Exit evidence |
| --- | --- | --- | --- |
| 1/6 · #227 | 0. Lock this contract | Reconcile conflicting older notes and record acceptance cases. The cellar-only producer-rule ownership is confirmed above. | Owner confirmed the contract and simplified diagram on 29 October 2026; expected results are recorded for Côte du Py, appellation, region, offset and cellar-only choices. Gate 1 turns these into automated tests. |
| 2/6 | 1. Correct the core selection and preferences | Make the published selector follow the exact → applicable broader → model order; apply personal offsets to reviewed dates; add cellar-only producer rules; preserve private wine windows. | Automated precedence, no-mixing, identity, membership, format, colour, vintage, offset and override tests pass; the wine card shows base and effective dates with source. |
| 3/6 | 2. Finish curator and user workflows | User proposes one window; curator directly authors or edits, self-approves and publishes. Replace pilot-only publisher/household approvals as routine requirements while keeping audit, preflight, diff and rollback. | In the app, one user proposes Burgaud 2023; one curator publishes it without another curator, developer PR or household opt-in; a second user sees it and private choices remain unchanged. |
| 4/6 | 3. Import complete profiles | Support whole producer v1.1 files and agreed appellation/region JSON; preview identity mapping and changes; preserve window and optional profile facts with provenance; batch-approve valid rows, quarantine others. | Curator can import and publish a complete profile from the app; re-import/idempotency and malformed/conflicting-file tests pass; no silent partial import. |
| 5/6 · #231 | 4. Validate generic foundation | Exercise shared identity, profile import, selection and review independently of a household or a real-profile coverage target. | Merged; isolated synthetic acceptance and local migration evidence are recorded in the release plan. |
| 6/6 · #234 | 5. Common library and release | Complete durable subject-centred library maintenance and revisions using existing canonical identities; enable safe selective publication and the window reader; test, deploy and verify with explicit production authorization. Manual entry, CSV/Excel and OCR integrations are separate follow-up. | The owner can review the library and curator flows on desktop/mobile; a specifically authorized genuine pilot demonstrates exact publication scope, provenance, selection, private isolation and restore on the official app. No unrelated drafts, including the 281-window draft, are published or modified. Full criteria are in the release plan; no real-cellar coverage threshold applies. |

### Historical gap ledger at PR #227

The following notes capture the starting point at that earlier PR; they are
not the present status or acceptance criteria. Use the [current release
record](drinking-window-release-plan.md) and [library audit](shared-reference-library-audit.md)
for the present Gate 5 work.

- **Gate 0:** The owner confirmed cellar-wide producer rules, personal
  offsets and this complete contract. Older documentation describes different
  approval and rollout rules and is superseded where it conflicts.
- **Gate 1:** Exact/broader reference selection and a private wine window
  exist in prior work, but the existing personal offset explicitly excludes
  reviewed references. Cellar-only producer-rule authoring is absent.
- **Gate 2:** User exact-wine proposals and curator review exist; the proposed
  PR #227 adds more curation tools, but routine publication still depends on
  a separate publisher grant and pilot/household approval.
- **Gate 3:** PR #227 parses producer v1.1 files into compact exact-release
  **research candidates** only. It does not store or publish full profiles,
  optional facts, appellation or region JSON.
- **Gate 4:** The supplied 23-file bundle parses as 670 proposed exact
  releases, but none was imported into the linked database by PR #227 and
  none is declared published by this contract. Eligibility, source fit and
  canonical identity require review.
- **Gate 5:** PR #227 is not a feature release. Its tests are useful evidence
  for its implemented foundation, not proof of the end target above.

**No-surprise rule:** before asking the owner to merge or test, report (a) the
gate and exact behavior now available, (b) what is still absent, (c) whether
database migration or real data changes are involved, (d) the precise test
path/link and expected result, and (e) what owner decision, if any, is needed.
Never say “the feature is ready” while any gate above lacks exit evidence.
