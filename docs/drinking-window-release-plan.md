# Drinking-window release plan — living delivery record

## 2027-01-01 — Placement worker regression tests only

The same seven-year age produced different maturity states across New Year.
On the migration 276 test database, the real workers now exercise both
one-bottle (ready) and two-bottle (priority) requests against one position
in 2026 and 2027. The queued test verifies that the position initially fits
the requested bottle. No change to release gates, dates or placement rules.

## 2026-12-31 — Compare profile countries with canonical place codes

Migration 276 follows 275. Resolve direct country names and country aliases
before comparing a producer document with a wine's geographical scope. Keep
the existing ISO codes and supported language forms when the country has
not been indexed. An ambiguous or contradictory country cannot identify a
product. An equivalent country alone cannot prove appellation equivalence.

Regression evidence: authorized synthetic profiles exercise the import path
with two aliases of one appellation, distinct sibling appellations, language
variants and conflicting country evidence. Check the release fingerprint and
resolver output before promotion. No change to historical bindings, household
decisions, recommendation scores or dates.

## 2026-12-31 — Recover unambiguous historical product bindings

Apply migration 275 after 273 and 274 under separate release authorization.
This is a scoped data repair: the current intake planner must retain one
anchor and independently recognize a distinct product. Automatic bindings
and uniquely attributable unreviewed estimates may move, not immutable facts,
explicit decisions or published references. No changes to selection or scoring.

Evidence: synthetic ordered and reversed fixtures, protected exclusions,
draft integrity and zero-change retry on the isolated restoration. Before
release, verify a current backup. Compare the private recovery receipts,
protected data and refreshed wine associations after migration. Additional
siblings may expose ambiguity; do not force a match. On failure roll back
the transaction. After commit, check current bindings, hashes, reviews and
dependencies against the receipts before any separately approved reversal.

Separate non-blocking observation (reduced reproduction): country names
Germany, Allemagne and Deutschland can fail to resolve where DE succeeds.
Country normalization is unchanged and remains a separate follow-up.

## 2026-12-31 — Distinguish sibling products during wine resolution

Apply migration 274 after 273. Wine resolution considers complete labels,
compatible context and directly sourced, time-bounded names before similarity.
An unresolved qualifier may remove an inferred link; check the resulting
fallback, not just the total link count. Verify the existing cache refresh,
confirmed links, rejections and the synthetic wine_product_evidence tests.
There is no historical reassignment, editorial reprocessing, date change,
publication or scoring change in this migration.

## 2026-12-30 — Prevent canonical product collisions at editorial intake

- Migration 273 plans producer cuvées before writing product links. Context,
  direct names and documented alternatives must agree. Similarity and an
  inferred alias alone cannot authorize product reuse.
- Preserve explicit decisions, omissions and historical intake. Refresh only
  through the existing authorized-profile job; no historical reassignment,
  source approval, date change or publication is part of this correction.
- Verify the generation refresh, canonical and source links, private decisions,
  stock, cache and effective maturity decisions on an isolated restoration.
  Keep the existing independent window-conflict checks in force.

## 2026-12-30 — Isolate conflicting editorial windows

Gate 5 maintenance only. Migration 272 follows 271. Quarantine competing
cuvée mappings across vintages and conflicting release keys before writing
producer windows. Keep independent eligible estimates and their source links
atomic. Reuse the authorized refresh job; check its generation, exclusion
counts and cache completion before comparing effective decisions. Reprocessing
does not approve or publish a window or repair historical identity links.
Verify order independence, singleton retries and member selection with
`editorial_window_isolation.test.sql`. An ambiguous product can still require
a separate identity decision. Do not select a winner by import order.

## 2026-12-29 — Incident 001: restore documented pairing retrieval

Phase 3 availability only. Apply migration 271 after 270. The dish RPC now
matches authorized evidence once per request before retrieving maturity
for the displayed results and warnings. It does not change window selection,
scoring, rights or the installed client contract. Check the existing context
refresh job after the ledger advances; measure with the cache repopulated.
The 900-wine regression covers the documented route under the eight-second
timeout. Both cellar scopes also retain conflicting evidence in a combined
preparation. Local timings exclude mobile network latency.

## 2026-12-29 — Incident 001: bound recommendation reads

Apply migration 270 after 269. It reuses plans, not permission decisions,
and avoids reading a superseded placement projection. Both ranking RPCs use
the same documentary candidates for structure and characteristics without
filtering stock. The migration number invalidates derived wine context;
allow the existing refresh job to repopulate it before measuring service.
No scoring, publication, synchronization or client contract change.
The SQL regression includes household grants and shared producer profiles.

## 2026-12-28 — Incident 001: restore Phase 3 advice availability

Migration 269 replaces full decision evaluation on session refresh with
change tokens. It preserves the deployed session RPC and eight-second budget;
apply before the new client. Authorized, identity-checked maturity pages can
appear during retrieval; only a complete consistent snapshot is cached.
Receipt or outbox failures retry separately from access renewal. A denial
still clears access, and a missed authorization deadline withholds restricted
advice. No change to inventory sync, scoring rules or publication.

Regression evidence: `library_session_availability.test.sql` exercises 900
wines, 1,400 bottles, 1,000 positions and 2,500 projections with the ordinary
context cache populated. The fixture and meal writes roll back. Browser timings
and limitations are recorded in the PR; local contention can affect first
paint and full-household ranking. Not a production release authorization.

**Incident 001 follow-up — Gate 1 maturity badges.** A checked page now
invalidates cached advice for a mismatched identity immediately, without
waiting for the last page. If retrieval fails, that wine stays pending until
fresh advice arrives. `MaturitySession.test.tsx` reproduces the stale badge
and checks retries, offline display, late responses, unrelated wines and
newer decisions. No database or inventory change.

## 2026-12-22 — Phase 3 stabilization

Maturity worker tests now verify the exact seeded outcomes while allowing
additional valid work from unrelated populated households. Clean and
populated Phase 2-to-3 upgrades each passed the full database suite. The
[transition evidence](phase-3-stabilization.md) records the release preflight,
stock preservation checks and the unresolved installed-client boundary.

## 2026-12-22 — Production release control

The [release preflight](release-safety.md) checks the maturity and pairing
entry points and installed definitions before traffic can change. A successful
merge leaves the active frontend in place. The advice logic is unchanged.

## 2026-12-21 — Bottle movements, PR #249

**Gate 1, owner-facing behavior.** The cellar and maturity tracker retain
sealed bottles while a preparation or trip is open. The pairing and placement
readers use free units at the actual eligible position. Setting aside a bottle
does not edit its maturity estimate, reference link, provenance or override.
This change leaves the Gate 5 reference coverage decision intact.

**Evidence and dependencies.** The [database read checks](../supabase/tests/database/bottle_availability.test.sql)
verify a stable maturity decision version, a fall in the placement total and
promotion of the next wine before a one-result pairing limit. Local browser
checks showed the scoped suggestion disappear on hold and return on release.
A competing addition can reach a predicted position revision. The
[checkpoint tests](../supabase/tests/database/bottle_checkpoints.test.sql)
verify operation identity for legacy and current writes. Counts retain the
observed wine even where no position existed. A stale refusal keeps the
affected bottle out of recommendations pending reconciliation.
[Mixed checkpoint replays](bottle-movements.md#partial-delivery) also verify
that a remaining local withdrawal still excludes the spent bottle when a
later accepted writer arrives first. Provisional actions verify the original
ADD identity and the source writer before changing stock.
Apply all three movement migrations, verify the allocation stream and update the
web reader in the [documented order](bottle-movements.md). An older reader
cannot locate off-rack allocations. Restore a compatible reader and reconcile
pending requests before downgrading. Hosted replication remains unverified.
Gate status, live advice, production access and deployment remain unchanged.

## 2026-12-21 — Trouver et relier, review candidate

**Gate 5 integration.** A documentary receipt, an authorization and a
household acquisition are three separate records. The shared directory reads
authorized claims and compatible existing intake records. A deferred label
stays private. Owners can link and detach it without moving stock or
overwriting the label. [Source grants and withdrawal](library-deposit-rights.md)
and [the 1.2 authoring contract](producer-research-format.md) describe scope
and provenance. A rights decision applies to a particular document, recipient,
set of sources and categories. A time-limited, independently accredited
issuer can supply new editorial contributions under a household rule.
Individual review requirements still apply. No real grant is shipped.

The private link records the selected variant separately from the household
label. A new colour can change the applicability of an uncoloured estimate.
The client invalidates all affected views, including on reconnection. A
corrected upload records its predecessor even when the file is unreadable.

The existing maturity batch supplies list, detail, tracker, dinner score and
placement. A partial optimum has no invented trial date. Equally authoritative
conflicting estimates stay visible at their specific year and volume. A
manual choice keeps precedence. Structure, service and wine characteristics
have independent evidence. The client fences outstanding reads on a scope
change. An offline device cannot know about a remote withdrawal until it
reconnects. Foreground refresh, reconnection, a successful deposit and a
conditional 30-second poll update the connected session. Reopening offline
retains inventory and queued files. Advice remains a session cache.

**Delivery and recovery.** Keep a current backup of the database and the
previous web build. Verify the availability of pg_jsonschema in extensions.
Apply the five 20261221 migrations in timestamp order, then publish the web
build before granting access to any new documents. The old web reader does
not understand a partial optimum or a contested decision. Existing stock
RPCs remain available with the geographical checks. Previously accepted
operations keep their identifiers. In case of an incident, pause new grants,
revoke the affected grant with a reason when warranted, and keep the schema,
receipts, decisions and pending local data. Deploy a forward fix. Restore the
previous web build only when no incompatible responses remain and clients
using the new outbox have drained their queues. Never reset a live database,
clear a pending queue or reissue an accepted acquisition under another ID.

**Evidence.** The rollback-only database suites cover deposit, directory,
bottle context and advice. The parallel acceptance check also compares the
three schemas with the versions installed on PostgreSQL. Web tests cover
truncated responses, delayed reads, offline retries and household changes.
Local browser exercises use synthetic data, SQLite, authenticated SQL roles
and a simulated replication transport. No production access or release.

## 2026-12-21 — Dinner follow-up, PR #247

**Gate 5 integration, local evidence only.** Pairing, detail and overview
reads now contribute to the same in-memory decision per private wine.
The SQL date and client request order protect a later decision against a
delayed response from the same day. A role, account or household switch
isolates the session. A denied read clears the relevant cached advice.
The client keeps the dated decision offline and omits outdated maturity
reasons from an earlier pairing when its state has changed.

The six supplied React checks went from one passing control and five failures
on `efd2624` to six passes in a disposable copy. The regression suites cover
both navigation directions, a late multi-wine read, loss of access, changed
identity at constant stock, two successive removals and slow preference
writes. The browser probes use synthetic data and a simulated remote
transport. Server changes unseen on the device remain outside the local
confirmation check. Full offline reload retains inventory but clears the
advice cache. This follow-up adds no migration or change to the scorer.

## 2026-12-20 — Dinner workflow, local verification

**Gate 5 integration change under review.** Inventory, detail, the activity
tracker, pairing and placement now consume the same member-specific SQL
decision. A manual window, a producer rule, a reviewed reference, eligible
editorial knowledge and the model retain that order of precedence. Three
annual milestones determine the state. The old drink-by date remains metadata.
Pagination checks expected IDs, count, date and version. An incomplete read
produces an unavailable state and leaves stock actions accessible.

Apply `20261220190000_dinner_maturity_decision.sql` before
`20261220190100_dinner_pairings.sql`, then the web client in any future
authorized release. The original pairing RPC remains available to older
clients. The new UI requires the scoped RPC. Neither migration imports
knowledge, rewrites holdings or changes previously confirmed identities.

**Evidence.** A disposable database replayed the migration history.
`supabase/tests/database/dinner_decision.test.sql` exercises selected stock
against 51 competing wines elsewhere, multiple readers, protected feedback,
culinary eligibility, stable expansion and an idempotent opening. On the
synthetic 58-wine case, the client checked both overview pages and all five
suggestions against the database decisions. Frontend tests also reject
omissions, a changed page version and late results for another cellar.
Local inventory concurrency tests cover conflicting operations and revocation.

**Remaining risks.** Ranking requires complete structural data. Text alone
cannot establish culinary suitability. New rankings need connectivity and
dated advice in memory is lost on reload. An offline removal remains pending
until the server arbitrates competing writes. Browser verification used
synthetic accounts and a simulated remote transport. No production migration,
deployment, publication or live-device acceptance is recorded here.

## 2026-12-16 — Recommendation integration corrections

This targeted follow-up accepts the existing producer exchange's explicitly
non-vintage-specific editorial structure formats, retaining their identity,
colour, source and uncertainty checks. The existing authorized-profile job
notices the changed preview function and can prepare already authorized
profiles again; this is not an editorial approval or publication. A unique
canonical product/vintage resolves its release, and an exact release can match
when the household has no appellation recorded, but not when an appellation
contradicts the reference. Existing personal and approved windows keep priority.
Only authorized rows participate in editorial ranking, so an unrelated
private draft cannot hide a valid shared fallback.

Mixed storage is compatible with either purpose and no longer automatically
triggers a move; a move also requires an active compatible destination.
Maturity pages filter legacy projections before constructing
the response and the client loads a bounded number of pages concurrently. The
page manifest is an additive API field; clients and servers without it retain
the sequential fallback. The SQL migration must be applied for the new library
and storage behaviour; the frontend can run against the older API until then.
The existing scheduler processes up to five authorized profiles per minute,
prioritizing previously processed producer structures. Pairing preselects
potential identities and checks authorized revision fingerprints once within
each request; personal decisions and provenance are still enforced. On an
isolated copy, 181 existing producer structures were prepared without exposing
documents, and a complete pairing request returned in 5.8 seconds under the
existing eight-second limit. On that copy, 222 of 799 stocked wines had at
least one structure trait available to the scorer. Actual production timings
and coverage may differ.

## Editorial explanation correction — 13 December 2026

The focused follow-up preserves window identity, historical approvals and
published versions while binding translations and future reviews to a specific
editorial revision. It is proposed for review, not deployed: migration
`20261212120000_drinking_window_editorial_translations.sql` and the matching
frontend must be released in that order only after separate authorization and
a fresh production-specific backup and migration rehearsal. Publication of a
corrected pilot is a distinct, later decision. Existing official advice and
private cellar dates are not modified by preparing this PR.

On a new isolated local project, the complete migration chain and all 128 SQL
test files passed (5,149 assertions), including security and scheduled-task
tests. A synthetic concurrent test also verified rejection of a stale competing
translation edit. The historical working-draft copier now carries translations
with the copied revision; selective publication and historical restoration
retain their existing safeguards. See [the design and limits](drinking-window-editorial-versioning.md).

**Separate backlog, not release scope:** integrate the reference library with
other application features; improve oenological reasoning; independently review
the previously identified editorial wording and remaining draft windows; make
SQL fixtures independent of fixed version numbers. A full production-backup
rehearsal and authorized deployment/postflight remain operational prerequisites,
not evidence supplied by the synthetic local database.

This is the **single progress record** for shipping the
[drinking-window product contract](drinking-window-product-contract.md). That
contract now defines the target behavior and outcome gates. The older
[reference policy](drinking-window-reference-policy.md),
[implementation plan](drinking-window-implementation-plan.md), and
[rollout runbook](drinking-window-staged-rollout.md) are historical/technical
inputs where they differ; reconcile them before general release. Neither a
merged PR nor a passing synthetic test makes the feature released.

**Release target:** One complete, provenance-labelled three-date window from
the most specific applicable shared profile, or a private cellar choice,
followed by a personal offset when applicable. Curators can maintain and
publish complete shared profiles from the app without a developer PR or a
second curator; users can suggest individual changes. The shared system supports producer profiles with appellation and region fallbacks; actual editorial intake is separate operational work.
The labelled existing model is a **transition-only bridge**, not part of the
intended end state. The initial pilot is a safety gate, not the permanent way
to distribute updates. See the contract for exact precedence and acceptance
examples.

## Binding closure roadmap — owner decision, 25 November 2026

The product contract's 30 November common-library architecture and 25 November delivery clarification govern acceptance. Historical entries below are retained as evidence, not active requirements. Actual cellar reconciliation, broad real-profile intake and editorial publication, and any personal coverage target are separate operational work.

### Gate 5 — durable common-library foundations (owner clarification, 30 November)

**Current closure assessment, 2 December:** See the [evidence, exact pending
migration inventory, scoped pilot and operational checklist](drinking-window-gate5-closure-assessment.md).
The complete 126-file SQL suite, including pg_cron, passed together on a
fresh local project with the final schema. Real curator actions were exercised
against that isolated database, but the owner-accessible functional preview,
physical iPhone validation, authorized deployment and official postflight
remain open. Unsupported import fields and broader integrations remain
explicitly distinguishable follow-up work; no real-cellar coverage is a gate.

All work remains in the existing **PR #234** unless the owner explicitly
changes that decision. The library is common, durable and independent of
cellars. The operational source of truth is the normalized, relational,
SQL-queryable knowledge reference in Supabase PostgreSQL, preferably in the
same database behind strict logical and permission boundaries. JSON is for
import, export and provenance; imports are contributions, not separate
producer identities. [ADR 009](adr/009-common-sql-reference-library.md)
records this architecture and its access safeguards. Reuse
the existing canonical producer/product/release/package and geographic-place
identities and their aliases; LWIN is an attributed source, not a mandatory
identity. The [evidence-based audit](shared-reference-library-audit.md)
distinguishes what already exists, what the draft frontend actually exposes,
and what still needs to be built.

1. **Finish the architecture and data-boundary design:** map existing
   canonical entities, profile facts, evidence, versioning, private links and
   reader paths; specify safe reuse instead of a second identity catalogue.
   Identify the smallest missing data/API changes and submit any data-model
   evolution for owner approval **before implementation**. Preserve history
   and all existing data, including the 281 pending windows.
2. **Library and contributions:** provide a curator library searchable by
   producer, cuvée, vintage/format, appellation and region. Show the canonical
   subject's published facts/sources separately from pending contributions;
   support reviewed editing and enrichment and new profile imports, exact
   re-import idempotency, validated cross-version mapping reuse, ambiguity and
   provenance. Do not present an imported JSON or the preview's current import
   list as the complete shared library.
3. **Selective revision and release:** permit a reviewed single-profile
   change to be prepared, checked and published without unintentionally
   publishing or deleting other work. Preserve previously published content,
   unrelated drafts, 281 pending windows, evidence and permissions; show the
   exact before/after scope, fingerprint and impact. A curator can approve
   their own properly checked contribution. Rehearse concurrent edits,
   idempotency, rejection, version history and safe restore with synthetic
   data and an isolated database. Do not assume that copying a global draft
   constitutes selective publication.
4. **Use the common library for drinking windows:** exercise canonical
   producer/cuvée → appellation → region selection with three dates from one
   eligible source, correct vintage/colour/format and reviewed applicability.
   Verify private dates and offsets, provenance, two-household isolation,
   legacy-transition labels, curator authorization and safe no-match behavior.
5. **Validate and deploy:** complete desktop/mobile usability and role tests;
   prepare one genuine previously reviewed pilot, prove its exact scope and
   preservation of all unrelated content, then request specific authorization
   before any remote schema change or real publication. Deploy and perform
   official-app postflight and owner acceptance. Gate 5 is not PASS while
   this remains only a mock, an unpublished plan or an untested feature.

**Separate subsequent integrations, not Gate 5 blockers:** (a) manual-entry
search and suggestions through canonical producers → cuvées → vintages/formats,
including free creation and no silent overwrite; (b) CSV/Excel preview and
resolution against the same reference while keeping household data private;
(c) OCR/label suggestions against the same reference, preserving uncertainty
and explicit user confirmation; (d) broader style, pairing and serving
consumers with provenance and rights. Each integration needs its own scoped
design, safety and offline/performance tests and release decision. They must
not delay the generic Gate 5 drinking-window foundation merely to achieve
coverage of one person's cellar.

### Gate 4 — PR #231 (5/6)

- [x] Align contract, release record and audit scope.
- [x] Use self-contained SQL acceptance fixtures, including synthetic identities and a deterministic 44-wine cellar spanning exact, appellation and region selection. Historical seed-specific regression suites remain to verify their migrations; they are not the generic acceptance evidence.
- [x] Exercise producer, appellation and region import through curator review, publication and readers; test precedence over a synthetic legacy model, missing/ambiguous identities, vintage, colour, format, scope, private choices, offsets, idempotency, quarantine, rollback and authorization/isolation.
- [x] Verify reusable audited household mappings without rewriting labels. No real household cleanup required.
- [x] Inventory migrations, preserve history and rehearse on a separate clean local database; distinguish historic real-data corrections below.
- [x] Simplify daily wine-card UX, hide details/personalization until requested, and keep curator actions behind a verified permission check. A synthetic 375 px browser check has no horizontal overflow; official-app/mobile and role-specific postflight remain Gate 5.
- [x] Confirm required hosted CI and owner merge: PR #231 was merged on 29 November 2026 as `6c01bac0990e1e199aa2a9eb3c13b02df137c1e6`.

### Gate 4 closure evidence — 29 November 2026

- A distinct local Supabase project `cellarmanager_gate4_fresh_20261129`, database port 55422, was started with CLI **2.117.0**. All 181 existing migrations were replayed from scratch and the new additive migration `20261129120000` was applied to that isolated project only. The previously inconsistent local project was neither reset nor altered; no remote Supabase action was performed. The existing backup remains separate from this synthetic test project.
- The original publication-flow fixture depended on a real Côte du Py release in draft 2; the full-profile exchange, source isolation and Gate 1 selection fixtures also depended on real shared names or seeded household records. They now construct their own producer, product, vintage, place and household fixtures, then roll back. The publication flow imports and stages all three profile scopes, publishes into two synthetic households, verifies the shared row wins over a synthetic model, rejects unpublished advice and unauthorized access, disables the reader, and restores a previous version through fresh review and publication while preserving private dates. The independent 44-wine reader fixture tests reuse, wrong vintage and colour, source precedence and member offsets. Existing focused suites cover identity ambiguity, classification, size, mapping audit and quarantine.
- The missing prior-version recovery path is addressed in `20261129120000`: a curator can copy a superseded immutable reference into a new draft; approvals are not copied and ordinary review, preflight and impact checks still apply. It neither reactivates the old row nor changes cellar data. Emergency disablement remains service-role only. This new migration is **not applied remotely**.
- Migration inventory: PR #231 includes historic shared-data bootstrap/corrections `20261102130000`, `20261102140000`, `20261104100000`, `20261105110000` and geographic alias `20261106110000`, in addition to general matching, review and safety mechanisms. Those files are retained unchanged as historical migrations, not a new instruction to curate personal data. Existing deployment notes are historical; Gate 5 must independently inspect the actual remote ledger and back up/rehearse any truly pending migrations before seeking authorization.
- Local tests after the isolated migration: **113 pgTAP files / 4,015 assertions passed**; full `npm run ci` passed, including web lint, **949 passing web tests and one skipped**, and production build. Focused tests additionally verify French mobile copy, collapsed explanations and account timing, curator visibility and the previous-version selector. At 375×812 the synthetic browser page had `scrollWidth = clientWidth = 375`; this is a local component check, not official-device acceptance. The pre-existing lint warnings and large-bundle notices remain, without errors. The inventory and membership concurrent acceptance suites passed 31 and 11 scenarios on disposable databases in the isolated container.
- Remaining merge check: run final `git diff --check` and `npm run web:ci` before committing, push to this same PR and wait for its required hosted checks. Gate 5 must deploy and verify the official build; no real profile publication, household canonicalization or coverage threshold is required for this Gate 4 closure.

### Gate 5 — final PR (6/6)

**Owner decision, 6 December:** The initial encrypted off-site PostgreSQL
backup and its documented limits are accepted. A recurring encrypted backup
process and a complete replacement-infrastructure recovery drill are
post-Gate-5 operational backlog items, not indefinite release blockers. A
fresh verified backup and exact migration rehearsal remain required immediately
before the specifically authorized intervention; see the
[recovery plan](drinking-window-gate5-recovery-plan.md).

**7 December operational correction:** the owner accepted the pre-existing
401 anomaly as a post-release investigation, prioritized highly in the
[operational backlog](drinking-window-gate5-recovery-plan.md#high-priority-operational-backlog--after-gate-5).
The read-only Cloudflare inventory also found an old second scheduled Worker;
the intervention scope is two PostgreSQL jobs and two Worker triggers, not
three tasks. The owner has authorized the temporary suspension and explicitly
chosen to leave the old test trigger disabled afterwards. The Worker itself
must be retained. Authorization does not cover migration, merge, official
deployment, publication or activation; no action outcome is implied here.

**Recovery clarification:** Publication of a drinking-window revision enables
the shared engine in the same transaction. Pilot authorization must explicitly
cover both effects; it is not safe to treat them as independently executable
with the current window publisher. See the [recovery and maintenance plan](drinking-window-gate5-recovery-plan.md).

**6 December:** The owner accepted the second Mac ergonomic walkthrough;
remaining minor UX follow-ups are in [the backlog](drinking-window-ux-followups.md).
Bulk creation of new knowledge was not directly exercised by the owner, and
physical iPhone validation remains pending on the official app. The fresh
read-only remote inventory confirmed 49 candidates. A protected scoped export
was restored locally, the 49 files replayed and 19 sets of aggregate data
fingerprints preserved; 126 publication-flow and 23 hierarchy assertions
passed. The old frontend's maturity response was identical for 12 sampled
wines, as was the curator workspace response. See the [closure assessment](drinking-window-gate5-closure-assessment.md)
for limitations and required fresh checks. This is rehearsal, not permission
to migrate, publish, activate or merge; Gate 5 is not deployed or complete.

**Local acceptance follow-up, 5 December — in progress:** The owner exercised
the isolated Mac bench, including selective publication (synthetic version 6),
restoration (version 7), reimport and reuse of identities and knowledge. This
is positive functional evidence, not ergonomic acceptance. The follow-up
separates the old whole-draft workflow from selective publication, suggests
only unique exact canonical place matches automatically, presents imported
source leads as unverified, keeps internal editorial notes on the current
environment, and allows read-only comparison before preparing restoration.
The three accompanying read-only SQL functions have been applied only to the
isolated test database. Its counts of versions, windows, facts, sources and
restore plans were unchanged; production was not touched. The intermittent
future-issued JWT could not be reproduced: local database, auth and host
clocks agreed during the check, which does not establish a root cause.

The follow-up now retains the user in the four-stage import flow, offers
per-item-guarded bulk preparation of compatible supported knowledge and shows
an outcome summary without treating drafts as approvals. The work area lists
unreviewed SQL knowledge with direct links, detected unconfirmed or ambiguous
import identities, existing identity requests and proposals; dashboard counts
distinguish those facts from selective revisions.
Thematic fact grouping, source feedback, reviewed-reason reuse and history
comparison are available. Unsupported import content stays in the source
contribution. Tests include a mixed compatible/conflict batch and curator-only
queue access; a populated local test database also exposed and led to fixes
for nine baseline-dependent SQL assertions.

On the isolated Mac bench, the agent reviewed and selectively published a
fictional correction as version 9, then restored the earlier fictional state
as version 10. The import contribution was examined, its compatible facts
reused without approval, and an existing-window summary checked. A 390 px
viewport showed no horizontal overflow on the work list. The automated file
chooser stalled, so an agent-driven upload from the first step remains
unverified; the owner had previously successfully reimported a test profile.
An actual iPhone and the owner's ergonomic acceptance remain pending. The
identity scan reports unconfirmed producer/place identities and missing or
ambiguous cuvée/place matches, and links to the profile's review. It does not
claim to validate vintage-specific exceptions; these still require the full
import preview. Do not mark Gate 5 complete, publish a real profile or
merge on the strength of these local results.

- [x] Rehearse the pending migration and guarded function rollback on a separately restored local copy; synthetic publication and emergency-disablement tests pass on that copy.
- [ ] Deploy validated schema and code; record versions and migration evidence.
- [ ] Verify official app/mobile and controlled end-to-end profile publication, cross-cellar visibility, private overrides and rollback. Use isolated or safely scoped test identities; never expose fictitious advice as genuine.
- [ ] Confirm everyday UX and separate curator workspace; retain provenance and existing profile facts. New pairing inference is not a drinking-window release gate.
- [ ] Record postflight evidence and owner acceptance. Merge alone is not deployment.

Legacy estimates remain explicitly labelled during transition; retirement requires a separate owner decision after operational review. No real-profile publication or coverage threshold blocks either gate. Keep existing research and drafts for later curation. No seventh PR without explicit owner decision.

**Gate 5 deployment, 30 November:** The official frontend was automatically deployed immediately after #231 merged. With the owner's explicit authorization, the sole pending migration `20261129120000` was applied on 30 November after a fresh protected backup, verified local restore and migration rehearsal. Postflight found no pending migrations, confirmed previous-version RPC support and preserved permissions; checksums of wines, holdings, reference rows, versions and runtime switch were unchanged. The remote shared-reference runtime remains off and no shared version is active: no shared profile-based dates are currently being served. The official curator publication screen and an existing wine card opened read-only; the latter still labels its dates as a model estimate. See the [Gate 5 deployment record and runbook](drinking-window-gate5-deployment.md). Activation, publication, official desktop/iPhone acceptance and final closure remain outstanding and require their respective authorization or evidence.

**Gate 5 administration redesign, 30 November — in progress:** The owner validated a dashboard, profile library, guided import, review inbox, publication and separate history. The initial frontend redesign provides a standalone, explicitly synthetic preview that rejects every write and cannot connect to the official database. Imported documents alone do **not** establish an authoritative per-profile published-versus-pending status or support full profile editing. Existing reviewed mappings are keyed to the particular imported document, so safe reuse across new profile versions needs further design. The currently deployed copy operation copies an entire reference version; it cannot safely be described as selective publication. The 281-window draft remains unchanged, and a model evolution must be approved before implementation if required. Do not present the preview or these changes as completion of Gate 5.

**Local implementation, not yet deployed:** The library browser now reads existing canonical SQL identities independently of imported files and households, including aliases and producer → cuvée → vintage → format and region → subregion/appellation navigation. It separately displays published and draft window rows and their existing provenance, and connects draft dates to the existing correction workflow. Its new curator-only read functions do not add tables or change stored records. On an isolated local restore, 29 synthetic SQL assertions cover authorization, identity ambiguity, geographic navigation, formats and version separation; a fictional mobile preview was checked at 390 px without horizontal overflow. This is an incremental foundation, not full profile maintenance: selective publication, persistent revision lineage and mapping reuse still need a safe design, implementation and end-to-end validation. The live service and the 281-window draft have not been changed by this work.

**Selective publication implementation, 30 November — local and incomplete:** The owner approved a data-model evolution for a single-profile revision based on the last published state, with no remote changes or real publication. The [implementation design](common-library-selective-publication-design.md) uses version membership references to avoid copying unchanged facts. Local migrations add private lineage, version membership, idempotent preparation and explicitly scoped before/after changes; they check canonical applicability and detect changed subjects, group membership or evidence. The old publisher is explicitly barred from activating these incomplete selective versions. The reader now resolves version membership while preserving the existing producer/appellation/region ranking and original group applicability. On a synthetic local restore, 113 SQL files and 4,033 assertions passed, including the three-level hierarchy and selection of reused facts. Two other tests need `pg_cron`, unavailable outside the configured `postgres` database; their 111 assertions passed separately on the original synthetic test database without these new migrations. Replaying all three migrations on a separate restored backup left matching checksums for 282 historical reference rows, 696 evidence links, 413 reviews, 438 sources and 813 wines. The member-aware publisher, full review and rights validation, controlled restoration, UI integration and publication end-to-end tests are **not implemented yet**; none of these changes is live or ready for merge.

**Library membership display, local follow-up:** The curator library reader has also been adapted to show an active snapshot's reused facts as published under the current snapshot, without mislabelling unrelated draft contributions. The isolated reader, selective-revision and hierarchy tests passed together (94 assertions). The additional migration and 71 synthetic assertions were repeated on the restored local backup; the reference rows, evidence, reviews, sources and wines retained matching checksums. The test that simulates an eventual active selective version disables the incomplete-publication guard only inside a rolled-back local fixture; the guard remains in the migration and publication is still blocked.

**Scoped preflight, local follow-up:** Selected candidate rows and their applicable groups/members reuse the existing source-rights and curator-review diagnostics. Existing structure and eligibility checks are also run against the prospective combined state, so a newly selected group cannot overlap an existing window merely because they originate in different versions. The preview reports the exact changes, source issues and cross-version conflicts, and a fingerprint depends on relevant reviews but not unrelated draft decisions. Explanations for additions, corrections and removals are kept in append-only local history and are required by the preflight. Sixty synthetic assertions passed in a rolled-back transaction on a restored local copy; the 282 reference rows, 696 evidence links, 413 reviews, 438 sources and 813 wines matched the backup before the final additive reason-history migration, which creates empty tables/functions only. This remains an internal check, not a public workflow or an authorization to publish; atomic publication, controlled restoration and UI integration remain open.

The eight local migrations were subsequently replayed together on a fresh synthetic test database: 113 SQL files / 4,081 assertions passed. The two separate `pg_cron` fixture tests remain as described above. Frontend CI passed with 961 tests and one skipped. The standalone fictional UI preview was refreshed for visual inspection only; it has no database binding and rejects writes. It does not demonstrate the still-incomplete selective publication workflow.

**Atomic publication and restore, local follow-up:** A curator-only internal transaction now records a checked impact, applies only selected changes, reuses unchanged facts, preserves source/approval snapshots and atomically switches the reference. The legacy global publisher rejects selective drafts. Synthetic integration tests exercise two successive profile releases, a correction that preserves another profile, retry idempotency, refusal of missing impact and stale checks, and a simulated mid-transaction failure with rollback. A previous selective or legacy published state can be compared and restored by reference as a new publication, without copying window facts; changed evidence or invalidated review authority blocks restoration. The comparison uses semantic content rather than generated IDs. The latest local regression run passed 113 SQL files / 4,217 assertions; the two `pg_cron` tests remain separately verified as above. These functions remain private: application RPCs, understandable curator screens, complete permission/security review and official deployment are still required. No real data or official service was modified.

**Restored-backup rehearsal:** The publication and restoration migrations and 148 synthetic assertions were repeated in rolled-back transactions on an isolated copy of the protected backup. Checksums remained identical for the 282 reference rows (including the 281-window draft), 696 evidence links, 413 reviews, 438 sources and 813 wines. This includes restoration of selective, legacy and mixed historical states; changed legacy source/review fingerprints and withdrawn curator authority are blocked. This rehearsal did not alter the linked Supabase project.

**Curator interface and full local replay, 30 November — not deployed:** Curator-only application RPCs and screens now prepare individual window additions or corrections under one canonical profile, present published and proposed dates and source information, run checks and an impact review, and require a separate confirmation before publishing. Published snapshots reuse unchanged facts; unrelated drafts are not published. History counts reused snapshot members and provides a separately checked full-version restoration comparison with explicit additions, corrections and removals. The old whole-version copier refuses selective snapshots rather than silently omitting their members. An interrupted restoration remains discoverable. The 14-migration chain replayed successfully on an isolated synthetic database; 113 SQL files / 4,275 assertions passed there before the last defensive mapping refinement, and the three directly affected tests / 245 assertions passed afterwards. The two `pg_cron` files / 111 assertions passed on the separate synthetic cron-enabled database. Web CI passed 967 tests, with one skipped, and a production build. Local read-only fictional preview checks covered publication and restoration at desktop and a 390 px mobile viewport. The isolated, synthetic [UX preview](https://codex-gate5-ux-demo-20261130-cellarmanager.cellarcloud.workers.dev/gate5-preview) was updated and checked; it rejects writes and has no database connection. No real publication, official database change, or PR merge occurred.

This is still **not Gate 5 acceptance**: profile editing and non-window enrichment as first-class SQL maintenance, broader mapping reuse (including place profiles), user-friendly selective removal, a real pilot's exact publication scope, additional end-to-end role and device validation, and authorized deployment/postflight remain to be completed. The restoration is for a whole historical reference and can remove later changes, which must remain explicit to the curator. Actual vineyard dates and household coverage are not test fixtures or release prerequisites.

The same 13 migrations were subsequently rehearsed on a new local clone of the protected backup. The two selective-publication tests passed there in rolled-back transactions (163 assertions). Counts and content hashes matched the protected baseline for all 282 reference rows (including the 281-window draft), 696 evidence links, 413 reviews, 438 sources and 813 wines. This local rehearsal is not authorization for a remote migration or real publication.

**Reviewed producer mappings, local follow-up:** A subsequent local migration conservatively reuses confirmed producer, cuvée and place mappings across producer-document versions only when their stable producer ID, name, country and region all agree, and the relevant cuvée identity fields are unchanged. Conflicting prior producer or cuvée choices, changed identity descriptors and choices explicitly cleared in the current document are not silently reused. Vintage-specific appellation decisions are never inherited. The existing curator checks and batch confirmation still apply; this neither changes a household nor publishes a profile. All 14 migrations were rehearsed on a fresh restored local backup copy, and the mapping test passed there with 80 synthetic assertions. Support for missing stable IDs, safe reuse for independently imported appellation/region profiles, and full profile maintenance still need work.

**Place aliases and tightly scoped pilot rehearsal — local only:** A further migration extends existing place-profile resolution to reuse shared canonical region and appellation aliases, retaining the uniqueness and parent-region checks. Synthetic tests exercise alias-based staging at both levels, name collisions and wrong parents. It does not yet reuse arbitrary document-specific group memberships or approve changed facts. On an isolated restored backup, a transaction prepared and checked the previously reviewed Burgaud Côte du Py 2022 / 750 ml window (2025 / 2028–2040), then rolled back: the explicit impact was **one addition, no removals**, and the research draft still contained 281 rows. The calculation did not select James or other draft windows, invoke the publisher, change a cellar, or activate the common engine. This rehearsal is not permission to publish and the remote project's current state must be rechecked immediately before any authorized production operation.

**Non-window facts:** The owner approved local implementation of [the relational fact boundary](common-library-facts-proposal.md), including typed, scoped, temporal and sourced knowledge without a generic key/value or JSONB store. Existing imported history, grapes and pairing text is not yet a published, maintained SQL fact library; do not describe retained JSON as implementation. Local work must reuse the existing canonical identities, source and curator mechanisms, and provide selective revision/publication and restoration before this requirement can pass. No remote migration or publication is authorized.

**Typed-fact foundation in progress:** Local migration `20261201050000` adds separate typed narrative, grape and structure relations with canonical subjects, assertion origin, vintage context, predecessor, immutable reviewed facts and evidence links. It introduces no app write or publication API. It is not yet connected to imports, administrative editing, publication/restoration or public readers; the existing window publisher must be adapted before these facts can be safely published. Synthetic tests cover subject types, competing sources, reuse rights, bounded values, immutable history, revision identity and protected snapshot membership. These are foundation tests, not completion of the feature.

**Curator fact reader in progress:** Local migration `20261201060000` and a library panel expose these typed facts to authorized curators and distinguish active-reference membership from unapproved drafts. They do not create, revise, approve, publish or restore facts. The previous limitations on imports, ordinary-user access and shared publication still apply; the isolated preview uses only fictional facts. A temporary fail-closed guard blocks window-only activation of snapshots containing these facts until integrated fact publication and restoration are complete. Supporting evidence must match the subject and applicable colour/vintage and have current reviewed reuse, storage and display rights.

**Local fact curation API:** Migration `20261201070000` adds curator-only creation of typed narrative, grape and structure drafts, source selection and linking, and a fingerprinted review with an append-only decision. Retries are idempotent and a changed fact or source requires a fresh review. A new revision preserves its predecessor. These operations do not publish; the administration interface, source intake/import bridge, selective fact publication and restoration are still required. On a freshly restored synthetic database, the full 18-migration local chain and 115 non-cron SQL test files passed (4,396 assertions); the curation-specific tests cover access, sources, stale reviews and immutable approved facts. This is local evidence only, not a production deployment or Gate 5 acceptance.

**Partial fact administration:** The canonical subject panel can locally prepare new narrative, grape and sensory facts or corrections of reviewed facts, retaining the corrected fact's subject, vintage, colour, confidence and language by default. Curators can set vintage and colour applicability and attach an existing checked source to a draft. These changes do not publish. Source intake, complete review of all source details, import integration and fact-aware publication/restore remain outstanding. The isolated demonstration preview refuses writes; it does not demonstrate a completed authoring workflow.

**Fact review against the displayed revision:** Local migration `20261201080000` binds each displayed draft and its source state to a fingerprint. The curator can record a reason and confirm review from the library; a concurrent change invalidates that decision. Source fit and current rights are rechecked by PostgreSQL. Approval still does not publish. The review form was inspected at desktop and 390-pixel mobile widths using fictional data and a write-disabled local preview. The remaining fact-administration and publication/restore work above is not complete.

**Fact change staging, not publication:** Local migration `20261201090000` prepares an addition or correction of a reviewed fact against the existing canonical profile and published baseline, without copying the fact or touching a cellar. It records the candidate and predecessor fingerprints and reason; identical retries reuse the request, while a changed baseline or request is rejected. A guard prevents existing window-only publishers from silently omitting staged facts. Integrated impact review, atomic publication, fact-aware restoration and broader end-to-end testing remain required; this migration is not authorized for the remote database.

**Fact comparison groundwork:** Local migration `20261201100000` previews the exact typed before/after content and its sources. It detects a stale baseline, changed source policies, missing current curator approval, unsupported sources, and mixed changes not yet supported; its fingerprint covers the window snapshot, fact changes, reviewer eligibility and existing fact membership. Even a clean comparison explicitly remains non-publishable: the integrated atomic publisher, restoration and user-facing publication workflow are not implemented yet.

**Fact manifest groundwork:** Local migrations `20261201110000`–`20261201120000` add an internal, draft-only manifest builder and bind comparisons to the current canonical producer/appellation/region relationships. Synthetic tests exercise addition, correction while preserving an unrelated fact, idempotent retry, stale fingerprints and a cuvée reassigned after preparation. The builder neither activates nor publishes a version, and is not exposed as an application endpoint. The atomic publication transaction, fact-aware restore, publication UI, imports and end-to-end rollout remain open; the guard against an incomplete publication is still enabled.

**Local fact-only release and restore in progress:** Migrations `20261201130000`–`20261201170000` add immutable historical fact/identity hashes, a fact-aware restore comparison, draft manifest construction, and checked atomic publish/restore transactions. Synthetic tests cover sequential additions, a correction retaining an unrelated fact, restoration, role denial, stale sources, competing baselines, idempotent retries and injected failures that roll back the whole switch. A disabled drinking-window engine remains disabled. This is not a production release: the administrative publication UI, JSON-to-fact ingestion, fact-preserving publication of window-only changes, additional compatibility and migration rehearsal, and end-to-end verification are still required. The existing window-only publisher is deliberately blocked when it would discard facts. No data has been published remotely.

**Window releases retain common facts locally:** Migrations `20261201180000`–`20261201190000` bind a window comparison to the facts in its published baseline and carry those facts by reference into the atomically published version. The existing window checks and impact review remain required. Synthetic integration tests exercise a real reviewed window change after a fact publication, failed activation rollback, retry, source/identity preservation and an unchanged private cellar override. The administration UI still needs fact-aware comparisons and restore controls; imports of non-window facts and the complete deployment/rollout remain open.

**Combined administration and published reader:** Local migrations `20261201200000`–`20261201230000` distinguish prepared facts from window changes, present fact and window differences together for restoration, hide superseded facts from the draft list, show the selected release impact, and provide signed-in users a household-independent reader for published facts only. Changed or unavailable source rights withhold a fact rather than exposing it. The curator interface now offers fact preparation, comparison, checks, explicit publication and combined restoration; desktop and mobile layouts were inspected with fictional, write-disabled data. JSON-to-typed-fact ingestion, complete source intake, further end-to-end testing and authorized rollout remain open. No remote data or official deployment has been changed.

**Initial producer-style import, local only:** Migration `20261202000000` can prepare the general style in a producer exchange as a typed editorial draft against a previously confirmed canonical producer. It retains a link to the original contribution, treats its source pointers as unreviewed, reuses an identical existing fact, and blocks mismatched identities or conflicting descriptions; it does not publish or alter any cellar. The administration offers this limited preparation step. Other producer facts, place-profile facts, source intake and legacy researched-fact compatibility remain unfinished; the archived JSON is not an operational substitute. The old exchange marker `this_JSON_only` remains accepted for compatibility and does not define the SQL library's source of truth.

Validation evidence: 117 non-cron SQL test files passed (4,641 assertions); the complete web suite passed 990 tests with one skipped and built successfully. The complete migration chain was replayed on a new isolated clone of the protected backup; three rollback-only integration files passed 178 assertions. The clone retained identical row counts and content hashes for all 282 windows (including the 281 prepared windows), 696 evidence links, 413 reviews, 438 sources and 813 wines. The synthetic administrator view was inspected at desktop and 390-pixel mobile sizes; its independently deployed preview has no database connection and rejects writes. These checks do not authorize or constitute remote migration, data publication or Gate 5 acceptance.

**Initial place-fact import, local only:** Migration `20261202010000` can prepare separately selected history, style, service and pairing text from region and appellation contributions as typed editorial estimates or recommendations. It requires a unique canonical name or alias in the stated country and, for appellations, the correct parent region. Unchanged facts are reused; conflicting descriptions, ambiguous identities and invalid sources are set aside. Grapes, numerical or other unsupported text remains in the archived contribution instead of being flattened or silently dropped. The sources are leads, not reviewed evidence; nothing is approved or published. The scope remains partial: complete producer and place ingestion, source intake and compatibility with legacy researched claims are still required.

**Source intake for common facts, local only:** Migration `20261202020000` lets a curator inspect source pointers retained from the imported contribution, record why a source supports the exact fact and document its reuse rights. Existing canonical sources and evidence are reused when unambiguous and permitted; conflicting, overlapping or unavailable rights block the action. An explicit, audited assessment is required; the fact itself remains unreviewed and unpublished until the separate review and publication steps. The guided interface separates source identity, content and rights. A synthetic end-to-end source → review → selective publication test passed inside a rolled-back transaction on the isolated backup clone, without changing its original windows, links, sources, reviews or wines. Existing rights policies are not silently replaced. Complete structured producer/place ingestion and the compatibility bridge for legacy researched claims remain open.

**Initial cuvée-fact import, local only:** Migration `20261202030000` prepares a single named grape, site description or style summary against a previously confirmed producer/cuvée identity. It preserves colour and archived source pointers, rejects ambiguous blends and conflicting or missing identities, reuses unchanged facts, and never synthesizes vintages. Imported sources remain unreviewed until the separate rights workflow. On an isolated backup clone, the cuvée and source tests passed in rolled-back transactions and the original wine, window, source and review fingerprints remained unchanged. Full sensory profiles, multiple-grape blends, pairing structures, source conflict resolution and legacy researched-fact compatibility remain unfinished. The current local suite passes 120 non-cron SQL files (4,742 assertions) and 995 web tests, one skipped; the production build succeeds. The cuvée preparation screen was also checked at desktop and 390-pixel mobile widths with fictional data.

**Profile identity decisions without vintages, local only:** Migration `20261202040000` permits a curator to confirm an existing canonical producer and optional existing cuvées without creating a vintage, publishing information or changing a cellar. These audited decisions reuse the existing canonical graph, remain compatible with earlier release-based decisions and carry forward only when stable profile and cuvée descriptors still agree. Conflicting decisions block preparation; fact staging is locked against concurrent identity changes. The producer-style interface now defaults to the language recorded by the contribution rather than assuming French. The exact migration was replayed on an isolated backup clone, and both old and new identity tests passed with rollback. The full local web suite passed 998 tests with one skipped; 121 non-cron SQL files passed (4,777 assertions), and an additional producer-only case passed separately. The identity confirmation was inspected on the fictional desktop and 390-pixel mobile preview.

**Modelled cuvée structures, local only:** Migrations `20261202050000`–`20261202070000` add queryable concentration and ordered aromas to the existing typed sensory facts, and preserve the contribution's scope, language and qualitative confidence. The supported import is explicitly the general grape/appellation-based editorial hypothesis, not a vintage tasting or measured fact. Preparation requires the confirmed canonical cuvée, valid source pointers and an explicit review of the proposed values; conflicting facts and unsupported scopes are not overwritten. Imported sources remain unreviewed and the result remains a draft. The publication comparison and published reader retain the additional dimensions, and corrections use a complete editor so they cannot silently discard them. Existing snapshot hashes remain unchanged when no extensions are present. Other structure formats, pairing structures, multiple-grape blends, legacy-claim compatibility, broader maintenance UX, authorized rollout and functional acceptance remain open. No remote migration, genuine publication or cellar modification occurred.

**Legacy research compatibility regression:** A synthetic historical grape claim and its source remain visible to the authorized household through the existing reader after a common-fact publication and restoration; another household cannot read that wine. The claim is not silently promoted to an approved common-library fact. The test passes both on the synthetic database and in a rolled-back transaction on an isolated restored-backup copy. This verifies preservation, not an automatic migration: a rights-aware, explicit compatibility bridge for eligible historical claims remains to be implemented.

Validation: the full non-cron SQL suite passed on an isolated synthetic database (123 files, 4,829 assertions), and the complete web suite passed 1,002 tests with one skipped and a successful build. The new migrations were replayed with the earlier PR chain on a fresh isolated copy of the protected backup; focused tests include a rollback-only synthetic publication and the existing publication/restore scenarios. Source, review, evidence, window and wine row counts and content hashes matched the original local backup copy. The import review was inspected with fictitious data at desktop and 390-pixel mobile widths; no write was performed. The general SQL suite cannot be meaningfully run unchanged on the restored real-data copy because several tests assume pre-seeded synthetic households; it was run on the synthetic database instead.

**Manual sensory-model preparation, local only:** Migration `20261202080000` and the canonical library editor also let a curator enter a modelled sensory profile directly, with typed dimensions, aromas and confidence. It is explicitly an editorial hypothesis; creation neither verifies sources nor approves or publishes it. Retried requests are idempotent and a reused request with changed content is rejected. The migration and focused creation/correction tests passed on the isolated backup clone, and the complete synthetic SQL suite passed 123 files (4,836 assertions). The web suite passed 1,003 tests with one skipped. The form was inspected with fictional data at desktop and 390-pixel widths; the separately hosted read-only preview may not yet include this latest addition. No remote database or real data was modified.

**Selective window removal, local only:** Migration `20261202090000` and the library screen allow an authorized curator to prepare removal of one currently published window, with a reason and a current-content fingerprint. This only creates a proposed revision; the existing checks, exact impact and explicit publication remain separate. The comparison shows the removed dates and their original sources. A synthetic end-to-end test checks permission denial, stale fingerprints, idempotency, exact impact, preservation of other windows, facts and historical rows, and restoration of the previous reference. The full migration chain and this test were repeated against an isolated backup clone; source, review, evidence, window and wine fingerprints remained unchanged after rollback. The fictional interface was checked at desktop and 390-pixel mobile widths. Selective removal of other knowledge facts remains open. No real window was removed and no remote migration or publication occurred.

**Selective common-information removal, local only:** Migration `20261202100000` extends the existing selective fact revision and its atomic manifest to support a removal without creating a replacement fact. The library requires an explicit reason, shows the exact information and sources before publication, and preserves unrelated facts and immutable historical versions. Synthetic tests cover role denial, stale source/content checks, repeated requests, a forced activation failure and rollback, restoring the prior version, and removal of the final fact without a null manifest member. The local curator screen was checked on desktop and at 390-pixel width. This is not a real publication or a remote migration.

Validation: the full non-cron SQL suite passed on the synthetic local database (123 files, 4,876 assertions), and web CI passed 1,005 tests with one skipped and a successful build. The new migration and the 66-assertion fact publication/removal/restoration test were repeated against the isolated backup clone. All 282 window rows (including the 281 prepared windows), 696 source links, 413 reviews, 438 sources and 813 wines retained their original counts and content fingerprints after rollback. The two cron-dependent suites remain separate from this run.

**Reviewed place correspondences, local only:** Migration `20261202110000` lets a curator explicitly associate an imported region or appellation with existing canonical places. The same audited decision is reused by both geographic fact and drinking-window preparation, and by later versions only when their place descriptors and country still agree. Country, parent-region and contradictory name or prior-decision checks fail closed. A deliberate correction shows the prior decision, requires a reason and confirmation, and retains the old decision in history; a changed mapping invalidates earlier preparation previews. No household mapping, place, window or publication is created. The complete non-cron synthetic SQL suite passed 124 files (4,916 assertions), the last stale-preview assertion passed separately, and web CI passed 1,008 tests with one skipped. The exact migration and focused integration tests were repeated on an isolated backup clone; the place-review form was inspected with fictional data on desktop and at 390-pixel mobile width. Remote changes and real publication remain unauthorized.

Validation evidence: 119 non-cron SQL files passed (4,713 assertions), alongside 993 web tests with one skipped and a successful build. The source intake migration and 26 focused assertions passed against an isolated backup clone; source, policy and wine data remained unchanged after rollback. The source-review interface was inspected with fictional data, including its confirmation controls at 390-pixel mobile width. No remote migration, data publication or engine activation was performed.

Validation evidence: 118 non-cron SQL files passed (4,671 assertions) and the web suite passed 992 tests with one skipped; the build passed. The new migration and its 18 focused assertions also passed on the isolated backup clone, whose existing wine, window, source and review counts and hashes remained unchanged. The regional preparation screen was examined with fictional data at desktop and 390-pixel mobile sizes. These local checks are not a real publication or deployment.

The 17-migration chain was replayed on another isolated clone of the protected backup; four focused rollback-only SQL files passed 280 assertions. The local web suite passed 971 tests with one skipped. The curator panel was inspected on the isolated fictional preview at desktop and 390 px; it is not connected to the official database. The last full SQL run before the final fact-safety refinement passed 114 files / 4,325 assertions; the refinement itself was then tested in the focused set. The current [pilot preflight](drinking-window-gate5-pilot-preflight.md) remains a rolled-back local rehearsal only.

The 16 local migrations were replayed on an isolated restored-backup copy and on a fresh synthetic database. The complete non-`pg_cron` suite passed there (114 files / 4,317 assertions); `npm run web:ci` passed 967 tests with one skipped. A comparison of the backup and its rehearsal copy after rollback showed identical counts and content hashes for all 282 window rows (including the 281-window draft), 696 window/evidence links, 413 reviews, 438 sources and 813 wines. Two cron-specific files were tested separately against the cron-enabled synthetic database. The newly identified legacy researched-fact reader still needs an explicit compatibility bridge; the tested backup happened to contain no such claim rows, which does not justify ignoring other installations.

**PR push and deployment check:** Owner-authorized commits through `1e5bbdc` were pushed to draft PR #234. GitHub CI and the Cloudflare branch-preview build passed. The Cloudflare production deployment remained `2a6b9ea7-030b-4ed4-82cb-e2f534fda204` after the push; the PR produced a separate preview version. The GitHub workflow starts a local Supabase test stack, not a remote migration. No PR merge, official deployment, remote database change or real publication was performed.

**Shared Burgaud intake, 24 November:** The curator used the app's shared
profile workflow, independently of any household's local names. The reviewed
identity batch reused the existing producer, created three cuvée identities
and five vintage identities, and reused previously existing identities for
the remaining selections. Five editorial estimates were added to unpublished
draft 2, now **185 windows**: Chollet 2024, James 2022, Javernières 2021,
La Roche 2024 and Ruyère 2024. The already reviewed Côte du Py 2022 row
remained unchanged. These are CellarManager estimates, not producer-published
three-date claims. James 2022's proposed optimum end (2038) differs from
one merchant's 2036 drinking horizon; the recorded rationale makes that
distinction. James 2017 was not staged because its dates are extrapolated
and need further review. Lantignié 2024 was set aside: the profile names the
Beaujolais appellation while inspected sources describe Beaujolais-Villages.
The draft check passed and the refreshed multi-cellar impact preview reported
201 matching cards out of 804 and 143 unconfirmed identities; these are
diagnostics, not household coverage requirements or live publication. No
local wine, cellar mapping, window publication or rollout was changed.

**Viré-Clessé fallback, 24 November:** The curator then staged the supplied
20 white appellation-level estimates for vintages 2005–2024, bringing draft 2
to **205 unpublished windows**. The BIVB confirms the village appellation;
the three dates are explicitly editorial, informed by the supplied vintage
research and subject to producer and storage variation. They are fallback
estimates, not dates published by the BIVB and not substitutes for a more
specific producer/cuvée window. The draft check passed after staging. No
cellar wine or local identity mapping was changed.

**Pommard village fallback, 24 November:** The curator added 11 missing
red village estimates (2005–2013 and 2023–2024) from the supplied profile;
the other nine were already in the draft. Draft 2 now contains **216
unpublished windows**. These are editorial village-level fallbacks, not
producer-published dates; the BIVB description and producer ageing guidance
provide context, not the exact three milestones. The separately defined
Premier Cru group remains quarantined until its shared geographic members
are identified. The draft check passed; no household wine was changed.

**Meursault village fallback, 25 November:** Nine missing white-village
estimates (2005–2011 and 2023–2024) were staged from the supplied profile;
the remaining eleven were already in the draft. Draft 2 now has **225
unpublished windows**. The BIVB's appellation description and two producers'
ageing indications provide context, not the exact three editorial dates.
Old white wines warrant particular caution because conservation and bottle
variation matter. Red and Premier Cru categories were not included in this
batch. The draft check passed; no cellar wine or local mapping was changed.

**Additional shared references, 25 November:** The curator added nine
Chambolle-Musigny village red fallbacks (2006–2009, 2011–2013, 2023–2024)
and five Puligny-Montrachet village white fallbacks (2006, 2007, 2009, 2011,
2024). These are editorial estimates, not dates published by the appellation
or a producer. Two Chambolle years with unusually long horizons and six
Puligny years including 2023 were not added pending further review; a
producer's 2023 indication is materially earlier than the generic profile.
Premier Cru, grand cru and red/white categories were not collapsed together.

Seven producer-specific Mas Jullien references were also staged after
checking producer, cuvée, vintage, red colour, appellation and 75 cl: Autour
de Jonquières 2023; La Brune 2018 and 2023; Carlan 2019 and 2023; and Lous
Rougeos 2022 and 2024. Seven vintage identities were added to existing shared
products, with source links in the curator audit. Merchant estimates differ
slightly from some adopted editorial milestones; those differences were
recorded rather than attributed to the producer. Lous Rougeos red AOP was
distinguished from a similarly named white IGP. Older Carlan vintages remain
unprepared until their historical appellations are checked: Terrasses du
Larzac became a separate AOP in 2014. Draft 2 has **246 unpublished
windows**. Its check passed; no household mapping, published window, cellar
wine or rollout was changed. More supplied profiles and historical
identities remain to process; Gate 4 has not passed.

**Premier Cru geographic intake, 25 November:** Using the curator interface,
28 Pommard, 14 Vosne-Romanée and 29 Volnay climat identities were added to
their respective shared parent appellations; no household wines were linked
or renamed. The names were checked against the official 2011 appellation
specifications; the Volnay list also matches the 2026 specification. A
Pommard profile revision 1.0.1 retains the original and excludes Les
Perrières pending resolution of the conflict between the BIVB web page and
the 2011 specification; its 28 remaining identities now resolve. The
Pommard Premier Cru windows remain unstaged while the unusually long generic
optima are assessed. Six Vosne-Romanée Premier Cru estimates (2007, 2011,
2017, 2021, 2023, 2024) and four Volnay Premier Cru estimates (2007, 2011,
2021, 2024) were staged as lower-precision editorial fallbacks after the
climat membership check. Their rationale explicitly notes the wide spread
in producers' ageing guidance. Longer-horizon years remain for review.
Draft 2 therefore has **256 unpublished windows**; nothing was published.

**Mas Cal Demoura release-level intake, 25 November:** The curator checked
the domaine's own January 2025 vintage advice and created shared 75 cl
vintage identities for Les Combariolles, Terre de Jonquières and Feu Sacré,
2016–2022. The three 2022 entries and 18 earlier entries were staged as
three-date interpretations of that advice, not as claims that the domaine
formally published three maturity milestones. Specific appellation choices
for Terre de Jonquières and Feu Sacré were made per vintage, without
extrapolating the current AOP onto earlier years. The source discrepancy for
Terre de Jonquières 2019 was reviewed and recorded: one merchant suggests
drinking before 2029 whereas the domaine indicates maturity until 2035; the
staged reference follows the domaine while retaining this uncertainty. Draft
2 subsequently gained Combariolles 2014–2015 and Terre de Jonquières and
Feu Sacré 2015 after release-identity checks. The 2015 Terre estimate
retains a conflicting shorter merchant estimate for magnum as context, not
as a directly comparable 75 cl assertion. Terre 2014 remains aside:
[iDealwine](https://www.idealwine.com/fr/prix-vin/128811-2015-Bouteille-Languedoc-Terrasses-du-Larzac-Terre-de-Jonquieres-Mas-Cal-Demoura-rouge)
states that the wine was called L'Infidèle until the 2014 vintage. Draft 2
now has **281 unpublished windows**; the draft check passed. No cellar wine,
local mapping, publication or rollout was changed.

Two existing shared Côte du Py product identities were discovered during
this intake. The importer initially suggested the one without 2022, whereas
the other is already attached to the 2022 draft. The latter was explicitly
selected, avoiding a further duplicate. The new migration
`20261107120000` makes the general suggestion consider both exact word orders
and report multiple matching products as ambiguous instead of preselecting
one; a regression test reproduced the fault and all 15 assertions pass with
the correction on a local restored copy. The real Burgaud profile on that
copy is now flagged ambiguous and not preselected. CI run `45504508611`
passed on commit `df55e18`. After a fresh protected linked export to
`/private/tmp/cellarmanager-gate4-name-order-20261124.UIXT2S` (schema SHA-256
`4d8f6614573ed6d6dc806e8d09e29b56461e0d0db698f41f4f6a682997aa72a9`,
data SHA-256 `f67c98177fa0ef4ad872d30fdcb1f8ea8eb51d34499d1a538036ab2142464422`),
the migration passed all 15 assertions and the real-profile check on a
freshly restored isolated copy. Counts before and after were identical:
810 wines, 31 producers, 54 products, 75 vintages, 186 reference rows,
22 identity batches and 81 imported profiles. The linked dry run listed
only this migration; it was applied, and the postflight dry run found no
pending migrations, seeds or roles. The pre-existing shared duplicate itself
is not merged or deleted by this correction. Ruyère 2024 was associated with the existing
Les Charmes identity on the basis of a documented name change, not a blanket
assumption that all vintage-specific renamings are interchangeable.

**Live reader hierarchy verification:** A rollback-only integration test now
exercises the real wine-card and catalogue readers against the same synthetic
published reference: exact producer/cuvée/vintage first, then appellation,
then region. It verifies that all three years come from the selected source,
an unrelated vintage gets no shared estimate, catalogue and card agree, a
personal offset applies consistently to all reference levels, a manual
cellar window wins without a second offset, and another household member does
not inherit the owner's personal offset. All 16 assertions passed locally.
Separately, `drinking_window_full_profile_publication_flow.test.sql` covers
the real curator import, review, impact preview and publication RPCs for two
households. These are automated checks, not a declaration that the entire
supplied shared database is published or that Gate 4 has passed.

**Current shared-profile accounting:** The [profile inventory](drinking-window-gate4-shared-profile-inventory.md)
accounts for all 46 latest producer and 12 place profiles without examining
household mappings. Of 461 producer windows, 39 match the draft, 3 are
technically selectable and 419 need a shared identity resolved; these are
not yet published. A separate identity-plan preview can prepare 115 of the
460 producer/cuvée/vintage keys with existing mappings, while 345 need a
shared region or appellation resolved first. Among 485 geographic windows,
134 match the draft, 286 are technically selectable, and 65 need a shared
place identity. A read-only preview using the app's as-yet-unapproved unique
place suggestions raises preparable producer keys from 115 to 327, with 133
still blocked; no mapping was accepted by that experiment. Selectable is not
the same as checked or approved.

**Geographic denomination support, 23 November:** The parent relationship
alone did not make a denomination inherit its parent AOC's dates; a synthetic
test reproduced the missing match. The Gate 4 PR now proposes an audited,
curator-created geographic denomination linked to an existing parent AOC.
An exact producer/vintage window remains first, a denomination-specific
window outranks its parent, and the parent is used only as fallback; a parent
wine cannot inherit a child's window. No cellar links or windows are created
by the migration. Local synthetic selector, access-control and component
checks have passed. A profile regression exposed an older Premier Cru name
matcher in the first implementation; the current migration preserves the
newer matcher. On a clean restored local copy, 14 denomination checks,
70 profile-identity checks, 40 Premier Cru checks and 12 place-specificity
checks passed. CI passed at `f71ac5b` in PR run `45279797819` and the
subsequent standalone rerun `45279843349`; its first attempt collided with
the simultaneous PR run on the local Supabase port, not a test assertion.
After a fresh protected linked schema/data backup at
`/private/tmp/cellarmanager-gate4-geodenom-20261123.HI9oAt`, the exact
migration was rehearsed on a restored local copy. Its draft impact totals
and a per-wine selection digest were identical before and after for all 804
wine cards. The sole pending migration `20261107110000` was applied to the
linked project, and postflight showed no pending migrations or seeds. The
preview administration form exposes a denomination with its parent AOC;
no denomination, window or household mapping was created by the migration.
This is generic product work, not a requirement to format a particular
household's cellar. Gate 4 remains open for its remaining product checks and
initial shared-reference preparation.

**Gate 4 profile workflow, 22 November (PR #231):** A curator can now select
all ready windows in an imported producer, appellation or region profile at
once, or clear the selection. Quarantined and unchanged entries are excluded;
selection alone neither approves nor publishes anything. The curator still
records a review rationale and explicitly authorizes the batch before staging.
Component tests cover both producer and place profiles, exclusion of blocked
entries and the approval guard; the profile-exchange tests and web build also
pass locally. This reduces repeated clicks but does not by itself process the
provided files, approve their contents, publish the initial base or close Gate 4.

**Shared-base inventory, 22 November:** A fresh protected linked backup was
restored locally and interrogated through the app's curator preview functions,
without household matching or writing to the linked database. The archive
contains 46 latest producer profiles (461 candidate windows), 11 appellation
profiles and one region profile (485 candidate windows). Existing earlier
producer versions are separate archives, not additional current producers.
Using existing suggested/reviewed shared identity mappings, the producer
preview reports 3 ready, 30 already present in the draft and 428 set aside:
257 cuvée identities, 75 producer identities, 57 region identities and 39
vintage identities are not uniquely resolved at the point of preview. These
are shared-profile statuses, not cellar-formatting tasks or date approvals.

The 12 geographic profiles contain 25 groups. Their previews report 376
selectable windows, four already in the draft and 105 set aside in six groups
whose member identities need resolution. Ready means technically selectable,
not yet reviewed or published. As an end-to-end rehearsal only, after checking
the Volnay village red definition against the Bourgogne interprofession and
two vintage-guide contexts, 18 proposed 2005–2022 editorial rows were staged
on the isolated copy in one transaction and rolled back successfully. The
later two vintages were not included in that rehearsal; no live rows changed.
After the owner signed in as the authorized curator, the same 18 checked
editorial windows were prepared through the app in draft 2. The app showed
59 windows and current approvals, with the draft still unpublished. No cellar
wine or stock was edited; the 2023/2024 Volnay rows were left unstaged.

**Shared climat matching fix, 22 November (applied):** A profile can name a
member `Chambolle-Musigny Les Amoureuses` while the common catalogue records
the official short name `Les Amoureuses`. Previously this left the whole group
quarantined even after the correct climates were created. Migration
`20261107050000` compares the existing conservative climat key only inside the
anchored appellation; a same-name climat in another appellation is ignored and
multiple matching identities remain quarantined. Five focused database
assertions and 61 existing place, Premier Cru and climate assertions passed
on an isolated restored copy. Creating the 24 official
Chambolle-Musigny climates and re-previewing changed its Premier Cru group
from quarantined to ready in the copy; that rehearsal was rolled back. At
`db74df2`, CI passed. A fresh linked schema/data backup including the Volnay
draft was restored to an isolated copy; the migration and focused tests
passed again, and wine, holding and reference-row counts were unchanged. The
only pending migration `20261107050000` was then applied to the linked project;
postflight showed no pending migrations. Using the authenticated curator app,
the 24 official Chambolle-Musigny Premier Cru climates were created under the
shared appellation with a link to its official specification. A fresh preview
shows both Chambolle groups as technically ready. No drinking dates or cellar
wines were changed by this identity creation. The Chambolle dates themselves
are not yet staged: for example the proposed 2022 Premier Cru optimum ends in
2048 while independent published drinking ranges for particular cuvées end
earlier. Those are not identical claims and do not prove the proposal wrong;
they do require an informed editorial review, not automatic batch approval.

**Producer-window review, 22 November:** The latest Chagnoleau profile
resolved Madrigal 2019 and Pastoral 2016 to unique shared Pouilly-Fuissé
identities in 750 ml. Their bottle and vintage were checked against the
profile's merchant pages; independent context was also consulted for the
producer and Madrigal. The curator prepared the two profile estimates in
unpublished reference draft 2, explicitly recording that the three dates
are editorial estimates rather than published source claims and that actual
ageing, particularly Pastoral, remains uncertain. The draft now contains 61
windows; this did not publish them or change household wines. Other Chagnoleau
entries still need their shared cuvée or vintage identities, not household
renaming. One technically ready Langoureau La Garenne 2022 entry remains
unprepared: its proposed optimum ends in 2039, while the Guide Hachette
recommends drinking that exact wine in 2027–2032. These are different kinds of
window but the discrepancy merits editorial review rather than automatic
approval. Source: https://www.hachette-vins.com/guide-vins/les-vins/dom-sylvain-langoureau-la-garenne-2022-2025/202582417/.

**Producer preview source isolation, 23 November (applied):** When an earlier identity check quarantined a row, its preview
could retain the previous wine's source link. The supplied JSON had the correct
per-wine links: the error was in the preview, not the input. Migration
`20261107060000` checks sources independently for every row, even if an
identity is missing, and does not expose a URL outside that row's declared
sources. On the isolated restored copy, five focused checks passed; the
Chagnoleau La Fournaise 2016, 2018 and 2020 previews now each show their own
source. The 68 profile-identity checks also passed. CI passed at `93ac999`,
the linked schema and data were freshly backed up, and the migration and
73 focused checks were repeated on a separate local database using the
backed-up current function definition. The single pending migration was then
applied to the linked project; postflight reported no pending migrations. No
historical JSON or household wine was rewritten by this correction.

**Five further Chagnoleau releases, 23 November:** Clos Saint-Pancras 2014
and Madrigal 2010 were verified against independent vintage-specific sources
and added as vintages to existing shared cuvées. La Fournaise's `Les
Fournaises` alias was verified against the profile and a merchant using both
names for the same wine; the existing LWIN7 1456361 was reused, then the
2016, 2018 and 2020 vintages were created from their cited existence sources.
The five associated three-date estimates were prepared in draft 2, which now
contains 66 windows. The review records that the dates are editorial and
uncertain, including that a merchant's 2020 recommendation ends in 2030
versus the profile's 2033 optimum end. No dates were published and no cellar
wine was changed or linked.

**La Roche, 23 November:** Reused the existing Saint-Véran La Roche white
LWIN7 1331057 for the Chagnoleau profile and created the separately verified
2011 and 2018 shared vintages. Prepared the associated editorial estimates
in draft 2, bringing it to 68 windows. For 2018, the review notes a merchant's
2026 drinking horizon and another critic's earlier 2024 end; the proposed
2026 optimum end is not presented as consensus. A 2011 price listing confirms
the wine exists, not its present condition. These actions changed no cellar
wine and did not publish the draft.

**Bourgogne regional fallback and preflight, 23 November:** After checking
regional vintage context and rehearsing on a local copy, the curator prepared
36 editorial fallback rows (red and white, 2005–2022) from the supplied
Bourgogne regional profile in draft 2; 2023–2024 were left out. The draft now
has 104 windows and remains unpublished. A subsequent actual preflight
reported two `membership_place_overlap` issues. The conflict was reproduced
on a rollback-only copy: an earlier `Bourgogne AOC — blancs` group is stored
at **region** scope, but its member is the narrower Bourgogne appellation;
the new region-wide group overlaps it for 2021 and 2022. Their dates are
identical in those vintages, but the current matcher treats two same-scope
rows as ambiguous. This was a real publication blocker introduced by adding
the regional group; the resolution below preserves the overlap check and
distinguishes the appellation from the regional fallback. No cellar wine or
stock was changed; a local cellar identity edit was not the solution.

**Correcting scope from the app, 23 November (#231):** Added a
curator action to narrow a region-scoped group to one appellation only when
every existing member already belongs to that appellation. It preserves group
and row IDs, dates and evidence, records before/after audit history, and makes
the changed group and rows require fresh review. Other household wines and
published versions are not modified. On an isolated copy, the two actual
Bourgogne overlaps disappeared after narrowing the AOC group and reapproving
its two unchanged windows; publication preflight then reported zero issues.
Sixteen synthetic SQL checks cover curator-only access, stale state, wrong
appellation, preserved dates, audit, no publication and appellation-before-
region selection; four client tests and the web build passed. CI passed for
commit `2b8dfbb`. After a protected backup and rehearsal on an isolated copy,
the single migration was applied to the linked project; the migration dry run
then reported no pending migrations. The curator used the preview app to
correct the existing Bourgogne AOC group and reapprove that group and its two
unchanged dates. The actual draft check now passes. The 104-window draft is
still **unpublished**; the impact preview and remaining profile intake are
not complete. No household data was modified.

**Saint-Véran appellation, 23 November:** Using the curator interface, the
15 remaining ready village-white estimates for 2005–2018 and 2020 were added
to draft 2; the 2019, 2021 and 2022 estimates were already present. The
appellation identity and vintage context were reviewed; the dates are
explicitly labelled CellarManager editorial estimates, not producer-published
windows, and more specific producer advice takes precedence. The 2023 and
2024 candidates remain unprepared. The actual 119-window draft check passes;
the draft is not published and no household wine or stock was changed.

**Impact preview timeout, 23 November:** The actual cross-cellar impact
preview timed out on the linked project with the 119-window draft. The draft
check itself passed, but publication remains disabled without an impact
preview. A proposed fix in #231 computes the same aggregate in bounded
curator-owned batches, displays progress, rejects a changed draft and retains
the existing publication requirement. Wine and household IDs remain private.
On a rollback-only copy with 804 wines, its totals matched the previous
single-request implementation exactly in 21 batches (slowest 306 ms on that
local machine). This is not a production timing guarantee. The preview is an
estimate across a changing collection, not a transactionally frozen snapshot;
the draft fingerprint is checked throughout. CI passed at `997eab7` (all web,
database and dependency checks); the release-plan check also passed locally.
A fresh protected schema/data backup was restored to an isolated local
database containing the actual 119-window draft and 804 wines. After the
exact migration was rehearsed there, old and batched totals matched in 21
batches (slowest 331 ms locally). The single migration was applied to the
linked project and its postflight showed no pending migrations. The preview
app then completed the actual impact calculation: 198 of 804 wine cards match
this draft, 198 have different dates, zero have identical or private dates,
and 149 have unconfirmed identities. These cross-cellar diagnostic figures
were for the 119-window draft, not the subsequently modified draft; they are
neither a cellar-cleanup requirement nor final coverage. The draft remains
unpublished and no cellar wines or stock were changed.

**Gevrey village, 23 November:** Added the 2010 and 2017 red village estimates
from the supplied profile to draft 2, after checking the appellation context
and vintage-specific examples. Those examples are not proof of the exact
three milestones; the estimates are labelled as editorial, exclude Premiers
and Grands Crus and defer to more specific profiles. Other Gevrey vintages
and its quarantined Premier Cru group remain to be assessed; for example,
2022 village advice varies widely by producer and the proposed 2043 optimum
end should not be presented as generally established. Draft 2 now contains
121 windows; its draft check passes, its earlier impact preview is stale,
and it remains unpublished. No household data changed.

**Producer candidate requiring review, 23 November:** With existing suggested
and reviewed shared mappings, one latest producer-profile row is technically
ready in the restored snapshot: Nathalie and Sylvain Langoureau,
Puligny-Montrachet Premier Cru La Garenne 2022, proposed 2025 / 2029–2039.
The linked [Guide Hachette entry for that exact wine and vintage](https://www.hachette-vins.com/guide-vins/les-vins/dom-sylvain-langoureau-la-garenne-2022-2025/202582417/)
recommends 2027–2032. A two-date recommendation is not identical to the
three-milestone optimum, but the seven-year difference in the stated end is
material and requires editorial reconciliation, not a claim that either
source proves the same thing. The candidate was not staged or published.

**Saint-Aubin village white 2022, 23 November:** Prepared the supplied
2024 / 2027–2034 editorial estimate after checking the appellation scope and
a [2022 Saint-Aubin village example](https://www.frw.co.uk/product/650069da8b5d96000173d523/2022-st-aubin-blanc-en-creots-alvina-pernot)
whose drinking recommendation is 2024–2034. This example does not establish
the three milestones for every producer. Other Saint-Aubin windows have not
been approved in this batch. Draft 2 contains 122 windows, passes its draft
check and remains unpublished; no household data was changed. Its actual
impact preview was refreshed: the diagnostic remains 198 matches among 804
wine cards, with 149 identities unresolved, across all cellars. These counts
do not measure the quality or final completeness of the shared database.

**Saint-Aubin village white 2012–2021, 23 November:** Prepared ten more
editorial vintage estimates after comparing their broad ranges with an
independent indicative appellation grid; these are not producer-published
three-date windows. The draft now contains 132 windows, but the actual draft
check reports 30 `membership_place_overlap` issues. A read-only diagnosis
shows these are the same 2018 village group intersecting each of the 30
members of the pre-existing 2018 Premier Cru climat group. The groups are
intended for distinct classifications, but the eligibility check currently
sees the appellation parent and its climats as overlapping. The subsequent
correction and postflight are recorded below. No household data changed.

**Classification-overlap correction, 23 November:** For otherwise
equal reference scopes, a confirmed exact climat outranks its parent
appellation; the existing producer/appellation/region and bottle-format
priorities remain unchanged. The overlap check accepts only this strict
parent-appellation/child-climat case. Equal places, competing climat groups
and product/release overlaps remain conflicts. Tests on an isolated copy
cover both selectors, unresolved Premier Crus, explicit cellar choices and
equal-specificity ambiguity. A rollback-only rehearsal with the actual 2018
Saint-Aubin profile and its existing Premier Cru group removed the 30 false
overlaps. The first CI run also caught an unintended precedence change for
a regional all-scope row versus a group. The proposal was narrowed so
specificity only orders compatible, place-only appellation groups; regional,
all-scope and mixed-membership competitors remain ambiguous. The previously
failing batch-preview tests now pass. The full CI passed at `ec1563c`.
A fresh protected backup was restored locally with the actual 132 windows;
the exact revised migration changed 30 eligibility issues to zero without
changing the rows. Its batched impact rehearsal finished on 804 wines.
After applying the single migration to the linked project, the migration
postflight showed no pending migrations and the actual draft check and
cross-cellar impact preview succeeded. The preview reports 198 matching wine
cards out of 804, with 149 unresolved identities; this diagnostic is not a
release threshold or final coverage. The draft remains unpublished.

**Impact preview and local geographic mappings, 23 November:** A further
comparison found the impact preview repeated global place-name lookup for
wines without a producer link, instead of using the household-confirmed
region and appellation already resolved by the live reader. On a restored
132-window copy, six confirmed local appellations were consequently counted
as unresolved. The proposed fix reuses the live reader's resolved context,
while preserving household isolation and rejecting a contradictory explicit
wine-reference link. On the copy, both the single and batched previews now
agree: 804 wine cards, 198 matches and 143 unresolved rather than 149.
Synthetic tests cover one household mapping, another household with the same
unmapped spelling, and a conflicting vintage. Full CI passed at `a6202db`.
The single migration was rehearsed against a fresh protected backup and
applied to the linked project; postflight found no pending migrations. The
actual preview app then confirmed the same 804 / 198 / 143 counts for the
132-window draft. No household mapping or wine was changed.

**Meursault village whites, 23 November:** Prepared eleven editorial
appellation estimates for 2012–2022 from the supplied profile, excluding
Premiers Crus. The [BIVB appellation description](https://www.vins-bourgogne.fr/vins-et-terroirs/la-bourgogne-et-ses-appellations/gallery_files/site/321/402/57486/57552.pdf)
and indicative vintage guidance provide context; individual producer advice
can be notably shorter or longer, and the sources do not establish these
exact three milestones for every wine. More specific profiles take priority.
Draft 2 now contains 143 windows; its draft check passes and it remains
unpublished. The previous 132-window impact preview is stale. No household
data was changed.

**Puligny-Montrachet village whites, 23 November:** Prepared the supplied
editorial estimates for 2014–2022, excluding Premiers and Grands Crus.
The [BIVB appellation description](https://www.vins-bourgogne.fr/vins-et-terroirs/la-bourgogne-et-ses-appellations/puligny-montrachet%2C2377%2C9170.html?args=Y29tcF9pZD0yMjA1JmFjdGlvbj12aWV3RmljaGUmaWQ9Mzc3Jnw%3D),
an indicative vintage grid and producer examples provide context, but do not
prove the exact three milestones for each wine; producer windows can differ
considerably. Draft 2 has 152 windows and passes the draft check. Its impact
preview must be refreshed, and the draft remains unpublished. No household
data changed.

**Pommard village reds, 23 November:** Prepared the supplied editorial
estimates for 2014–2022, excluding Premiers Crus. The [appellation
specification](https://www.vins-bourgogne.fr/nos-vins-nos-terroirs/la-bourgogne-et-ses-appellations/gallery_files/site/321/19990/20251.pdf),
an indicative vintage grid and producer examples provide context, not proof
of exact three-milestone dates for every wine. Producer profiles and storage
conditions may change the appropriate window. Draft 2 has 161 windows and
passes the draft check; the impact preview is stale and nothing is published.
No household data changed.

**Chambolle-Musigny village reds, 23 November:** Prepared the supplied
editorial estimates for 2014–2022, excluding Premiers and Grands Crus.
The [BIVB specification](https://www.vins-bourgogne.fr/nos-vins-nos-terroirs/la-bourgogne-et-ses-appellations/gallery_files/site/321/19990/20204.pdf),
an indicative vintage grid and producer examples provide context, not proof
of exact three-milestone dates for each wine. More specific producer or climat
profiles take priority; individual recommendations can differ. Draft 2 now
has 170 windows and passes its draft check. The impact preview needs a
refresh; nothing was published or changed in household data.

**Further Gevrey village reds, 23 November:** Prepared the supplied editorial
estimates for 2014–2016 and 2018–2021 after comparing their broad ranges
with [indicative vintage guidance](https://cavisteapp.com/fr/appellations/gevrey-chambertin.html)
and producer examples. These are not producer-published three-date windows;
the specific producer and storage conditions take priority. Gevrey 2022 is
still held for separate review because individual recommendations vary
considerably. Draft 2 now has 177 windows and passes its draft check; the
impact preview is stale, nothing is published and no household data changed.

**Gevrey Premier Cru climat identities, 23 November:** The curator compared
all 26 names in the supplied profile with the official [Gevrey-Chambertin
specification](https://www.bourgogne-wines.com/wine-and-terroir/bourgogne-and-its-appellations/gallery_files/site/321/19990/20226.pdf),
checked existing shared names, and created the 26 missing climat identities
under the correct shared appellation in the app. The profile preview now
resolves the Premier Cru group instead of quarantining it for missing place
identities. This does not validate its proposed windows: those are still
unprepared, and no wine in a household was linked or changed.

**Gevrey Premier Cru 2018, 23 November:** Prepared the supplied editorial
fallback 2022 / 2027–2044 for the 26 reviewed Premier Cru climats, excluding
village and Grand Cru wines. Examples from different producers of 2018
Clos Saint-Jacques and Lavaut Saint-Jacques provide differing 2040–2045
drinking horizons; they do not prove the three milestones or identical ageing
for all climats. Producer and cuvée profiles take priority. Draft 2 now has
178 windows, and the actual draft check passes with the overlapping village
and climat scopes correctly distinguished. The impact preview is stale;
the subsequent actual impact refresh reports 199 matching wine cards out of
804 and 143 unresolved identities across cellars. This diagnostic is not a
coverage requirement for Gate 4. No dates were published and no household
data changed.

**Vosne-Romanée village, 23 November:** The supplied 2019 and 2021 red
village estimates were reviewed and prepared in draft 2, separately from
Premier and Grand Cru. The [official specification](https://www.bourgogne-wines.com/wine-and-terroir/bourgogne-and-its-appellations/gallery_files/site/321/19990/20269.pdf)
establishes appellation scope; [general vintage guidance](https://cavisteapp.com/fr/appellations/vosne-romanee.html)
and a [2019 village example](https://vinous.com/wines/domaine-arnoux-lachaux-2019-vosne-romanee-village)
provide context, not independent confirmation of all three proposed dates.
They are explicitly labelled editorial estimates; producer and cuvée windows
take priority. Other years, including 2020 where individual producer advice
can end substantially earlier, remain for further review. Draft 2 now holds
180 unpublished windows and passes its draft check. The refreshed impact
preview completed for 804 wine cards across all cellars, with 199 matching
and 143 identities unresolved; these are diagnostics, not a household
cleanup requirement. Nothing was published or changed in a household.

**Chagnoleau shared identities, 23 November:** The curator reused LWIN7
`1217463` for Frantz Chagnoleau Saint-Véran Pré Jaux, and created the 2020
75 cl shared release identity after checking the [wine listing](https://www.idealwine.com/fr/prix-vin/181517-2020-Bouteille-Bourgogne-Saint-Veran-Pre-Jaux-Frantz-Chagnoleau-blanc).
The profile preview now resolves that candidate; its proposed dates remain
unstaged. Subsequent research found a [2014 trade-list note](https://applejack.com/assets/Annual_Bordeaux_and_Burgundy_Sale_2017.pdf)
describing Prélude as formerly called Pré Jaux, so the exact historical
naming and this 2020 listing need reconciliation before adopting the dates
or treating the names as interchangeable. Likewise, the profile's 2018
Montchanins candidate says 75 cl, while [a merchant describes that vintage
as exclusively magnum](https://laroutedesblancs.com/109-domaine-frantz-chagnoleau-)
and another source lists 75 cl. The common cuvée was matched to LWIN7
`1821800`, but the format discrepancy remains unresolved: no 2018 release
identity or date was added. The profile's Prélude 2015 and 2018 names were
also checked against merchant listings; the same profile groups them with the
later renamed cuvée, so that name history needs explicit handling before
creating a misleading combined canonical name. These are shared reference
checks, not requests to edit any cellar.

The curator also created the missing shared product and 2013 vintage for
Chagnoleau Pouilly-Fuissé La Folle after checking the profile and its
[75 cl wine listing](https://www.idealwine.com/fr/prix-vin/118283-2013-Bouteille-Bourgogne-Pouilly-Fuisse-La-Folle-Frantz-Chagnoleau-blanc).
This historical identity currently rests on that listing, not independent
producer confirmation. Its estimated dates remain unstaged, and no household
wine was linked.

The 2019 Mâcon-Pierreclos Vieilles Vignes red release is supported by
[a 75 cl listing](https://www.idealwine.com/fr/prix-vin/207849-2019-Bouteille-Bourgogne-Macon-Pierreclos-Vieilles-Vignes-Frantz-Chagnoleau-rouge)
and an independent trade list. The import preview cannot yet resolve the
shared Mâcon-Pierreclos place. The [Mâcon specification](https://www.bourgogne-wines.com/wine-and-terroir/bourgogne-and-its-appellations/gallery_files/site/321/19990/20236.pdf)
identifies Pierreclos as a complementary geographical denomination within
AOC Mâcon, not a separate AOC. Do not silently flatten or mislabel that
distinction: review how the place model represents it before staging the
release. No cellar wine or date was altered for this candidate.

**Owner decision on 1 November — legacy cutover and discrepancy review:**
Eventually remove the old calculation from user-facing drinking-window
selection. During transition, its estimates can be compared with reviewed
profile candidates **only for the same confirmed shared wine identity**, exact
vintage and applicable bottle format. Compare the unadjusted three milestones
individually. A gap of **five years or more on any milestone** flags a human
review with the affected wine and dates; a smaller gap alone does not. The
old result is diagnostic evidence, not a veto or a source of published profile
dates. Unlinked wines, incomplete windows and personal/cellar adjustments
cannot produce a meaningful old-versus-new gap. Keep reporting legacy-only
coverage separately and list the wines still depending on it. This decision
changes the *target* from a permanent model fallback to a staged retirement;
it does not claim that current code or live data have changed. Before cutover,
review the remaining legacy-only cases and material gaps with the owner. Keep
this work in the remaining Gate 4/5 PR slots; if it cannot be done safely
within the six-PR budget, report that explicitly rather than silently adding
another PR or declaring the end state delivered.

**Gate 4 reality check, 5 November:** The final 46 owner profiles contain
461 proposed exact-release date rows, but a conservative read-only match to
the restored active pilot cellar finds only 67 wine cards / 126 bottles with
an explicit producer, cuvée, colour, vintage and format overlap. Applying
only already-approved household producer-name choices raises that candidate
overlap to 91 wine cards / 165 bottles, still far from broad profile-backed
coverage. This is not approved or live profile coverage. See the
[deployment audit](drinking-window-gate4-deployment.md#final-46-profile-candidate-overlap--5-november).
The remaining work must include verified local-to-shared identities and
reviewed broader profiles; counting imports or old-model windows would not
satisfy the agreed 6/6 outcome.
The additional classification-parent suggestion migration passed CI and
restored-copy rehearsal, was applied to the linked project after a protected
backup, and returned zero pending migrations in postflight. It enables
individual curator review of suggestions; it approves no identity or date.
An additional Cazeneuve canonical-name correction passed CI and a fresh
backup/restore rehearsal in the same draft PR, preserving the shared ID and
the two owner-approved household choices while keeping the old LWIN spelling
as an alias. It was applied to the linked project, and postflight found zero
pending migrations. It is not a drinking-window approval.
On the newer restored snapshot, incorporating this correction and 29
existing household producer-name decisions, the explicit-release candidate
overlap is **97 of 799 active pilot wine cards** (179 of 1,271 bottles).
**Gate 4 name-resolution correction in draft #231, 5 November:**
The owner confirmed that exact producer/cuvée/appellation/vintage matches
must not require a household confirmation. A new read-only curator resolver
uses the supplied profile's exact aliases and full producer/appellation/cuvée
wording to preselect **unique existing** shared identities. In an isolated
restored-copy check, final Chagnoleau 11.0.0 now resolves its producer plus
`À la Côte` and `Les Raspillères` products without a name-choice click.
Boillot resolves its producer but not the still-absent `Caillerets` product;
two `Evocelles` identities remain ambiguous. Appellation errors, producer
exceptions, missing canonical releases and genuinely generic cuvée labels
remain distinct tasks; this resolver alone does not activate any window.
After green CI, fresh protected backup and restored-copy rehearsal, both
this migration and the confirmed-sibling reader migration were applied to
the linked project; the PR remains **unmerged**. See the
[deployment audit](drinking-window-gate4-deployment.md#exact-profile-name-resolution-in-the-same-draft--5-november).
The Gate 4 reader also reuses a **current,
owner-confirmed** reference link from another vintage of exactly the same
household producer/cuvée/appellation/colour group, without a second owner
decision or a local wine edit. Its restored-copy test derives Chagnoleau
`À la Côte` 2021/2022 from the confirmed 2019 package, but correctly leaves
the mismatched `Raspilleres 2022` appellation and all missing shared releases
open. Deployment alone activates no new three-date advice.
This remains candidate matching, not published profile-backed coverage.

On the fresh restored pilot data, 799 active cards have positive holdings:
376 reach a resolved producer context, only 22 a shared cuvée, and 11 an
exact shared release. A further 212 are blocked by appellation identity,
74 by region identity, 128 by producer identity after place resolution, and
nine by absent required fields. This is why migration deployment cannot be
mistaken for date coverage. Of the appellation blockers, 106 have a unique
geographically valid `1C` parent candidate; those can be handled only while
retaining Premier Cru classification, not by a blanket village fallback.
The [identity bottleneck audit](drinking-window-gate4-deployment.md#restored-pilot-cellar-identity-bottleneck--5-november)
records the exact boundaries.

The owner supplied a later-use Bourgogne place-profile package on 5 November:
one regional and 11 appellation documents. All 12 pass the app's native
read-only full-profile parser. They contain 485 candidate three-date windows
across 25 groups, all editorial estimates with low
confidence and unreviewed source reuse rights. It is **not imported or
approved**. It can support reviewed appellation/region fallbacks once the
producer identity path is reconciled, but cannot be counted as current
coverage or replace a specific producer/cuvée row.

## Current delivery checkpoint — 31 October 2026

The [PR #227](https://github.com/alexv3429/cellarmanager/pull/227) is
**merged and database-deployed, but the feature is not released**. Its seven new
database migrations, plus two earlier pending drinking-window migrations,
were [backed up, rehearsed and applied](drinking-window-gate0-nine-migration-deployment.md)
to the linked project on 29 October 2026 with the owner's authorization.
It is a useful curation foundation, **not** the complete product contract.
Its current behavior is:

1. A reviewer uploads the owner-supplied v1.1 producer JSON files to an
   unpublished research queue. Import does not assert rights, approve a date,
   or change anyone's advice. A reviewer explicitly matches each proposed
   vintage and bottle size to a canonical release before adding it to a
   working reference version. When a producer, cuvée, release, region or
   appellation is genuinely missing, the reviewer can create its shared
   identity in the app after searching for duplicates and recording a reason.
   Those identity decisions are audited; they do not link household wines or
   promote dates. The 23-file bundle parses as 670 research proposals; none
   has been imported into the linked project. A read-only inventory found
   only 8 canonical producers, 3 cuvées/releases, 2 regions and 2
   appellations on that project, so identity creation is essential rather
   than optional for the broader batch.
2. A reviewer may maintain a producer/appellation, producer/region,
   appellation, or region fallback **in the app**. Every fallback has its own
   named ageing category, explicitly eligible wines or places, and three
   vintage-specific years. No region borrows another region's dates. Exact
   release rows continue to outrank broader fallbacks; the existing model
   remains the last resort when there is no reviewed match.
3. The reviewer documents either exact source-stated dates or an explicitly
   labelled, shareable editorial estimate with context links. Group scope and
   membership have separate reviewable explanations. Corrections to dates,
   group definition, or membership are audited, detach superseded evidence,
   and require fresh approval. A draft can be copied without inheriting old
   approvals or cellar comparisons.
4. The reviewer runs the complete draft preflight. A pilot cellar owner
   requests and approves a fresh whole-cellar comparison. Publication is a
   separate in-app action requiring a one-time publisher grant; the migration
   grants that role to **nobody**. Other households remain unchanged. Existing
   opt-in, personal override, and emergency-off behavior remain in place.

**Local verification completed:** all 131 migrations replayed from an empty
disposable database (with the local Supabase storage schema prerequisite but
without its data). All 30 rollback-only drinking-window database suites,
including the eight new suites, passed with the synthetic seed. A positive test
followed review → zero-issue preflight → matched-wine comparison → owner
approval → authorized publication → another household unchanged. It also
exposed and fixed a post-publication comparison regression before deployment.
Web lint, 881 tests, and the production build pass. None of these tests is
evidence that a real producer profile or live household has been activated.
PR #227 also passed its GitHub database, web, dependency-audit, Worker-build,
and aggregate CI gates. The linked database now has the nine migrations;
no profile has been imported, published, or enabled for a household.

**Gate 1 work in slot 2/6 (29 October):** PR #228 adds a private,
owner-managed producer rule for a confirmed producer/cuvée, producer/appellation,
or producer/region, always bound to one vintage and colour. Wine-specific dates
still win; then an applicable cellar rule; then a published exact or eligible
broader shared row; then the labelled existing model. A member's timing offset
shifts all three published years together, while the original shared years
remain visible; it does not shift explicit cellar dates. The wine card offers
rule scope, three years, reason, and removal. Its form uses the **unshifted**
shared/model years as defaults so one member's personal preference cannot be
silently saved for the whole cellar. The single Gate 1 migration was
[backed up, rehearsed, and deployed](drinking-window-gate1-deployment.md)
to the linked database after all PR CI checks passed and the owner authorized
it. The owner tested creating, selecting, and removing a cellar-only rule in
the PR preview on 30 October; a live aggregate check confirmed zero rules
remain. The cross-member personal-offset behavior was not manually checked
in that walkthrough. PR #228 is merged; no shared dates were published. A disposable
local clone passed the new migration, all 31 drinking-window SQL suites, and
the 39 new rollback-only assertions. The full local repository CI passes,
including web lint (existing warnings), 885 tests, and the production build;
PR CI passed before linked deployment. Gate 1
does not include the routine user/curator publication flow, full profile
exchange, or populated common base; those remain Gates 2–5.

**Gate 2 work in slot 3/6 (30 October, PR #229 merged):** A curator can
stage an exact canonical wine/vintage and three dates directly in an
unpublished version. That row remains unreviewed until its evidence, rights,
and dates receive fresh review. The existing cellar-owner suggestion path
remains the user entry point. After a zero-issue preflight, the curator must
inspect a fingerprint-bound aggregate impact preview, then may publish
directly in the app. Publication no longer requires a separate publisher
grant or cellar-owner pilot approval; eligible wines in all households use
the published reference automatically. Private wine and producer rules keep
their precedence. The former owner comparison is informational; historical
decisions remain visible but do not control publication. The immutable
publication trail and emergency-off switch remain. The owner authorized the
single Gate 2 migration after CI passed, backup, and rehearsal; it is now
applied to the linked project. **No dates were published or activated**.
Gates 3–5 still cover full JSON exchange, the reviewed initial base, and
official release. Future linked-database migrations still need separate owner
authorization after backup and rehearsal.
The isolated local rehearsal database passed all 32 rollback-only
drinking-window SQL suites, including direct authoring and cross-household
publication assertions. Repository CI passed locally (885 web tests,
lint with existing warnings, and production build), and all
[PR #229](https://github.com/alexv3429/cellarmanager/pull/229) CI checks pass.
The linked project was [backed up, rehearsed, deployed, and checked](drinking-window-gate2-routine-publication-deployment.md)
successfully. Postflight found 810 wines, four households, six users, two
reference versions, zero publications and zero enabled switches. The signed-in
curator workflow has not yet been walked through; the owner confirmed the
unpublished-draft section in the preview and merged #229. Publication and
cross-cellar effects remain unverified on real data.

**Gate 3 work in slot 4/6 (30 October, PR #230 open; linked migrations applied):**
The proposed implementation stores a complete immutable producer, appellation
or region exchange document for curator-only export and review. It previews
each exact release or ageing group against canonical identities, quarantines
unresolved/conflicting entries with reasons, and stages reviewed valid entries
in one transaction. Three-date rows carry source-context URLs and an explicit
curator declaration that the dates are shared editorial estimates, not dates
asserted by the source page. Optional history, grapes, structure and pairing
facts remain in the private exchange archive; **they are not yet displayed as
official profile facts**. Staging does not publish. The existing Gate 2
preflight, impact preview and curator publication remain separate required
actions. Format-specific release windows can coexist in one version, and an
exact bottle-size match outranks a size-neutral match at the same scope.
All 23 owner-supplied audited producer JSON files pass the proposed client
validation. The owner has since saved one Burgaud file in the curator-private
exchange archive; none has been staged, approved or published. The migration
and 21 rollback-only assertions pass on a disposable local clone, including
non-curator denial, stale-preview refusal, idempotency, conflict quarantine,
source-link provenance, two bottle sizes and a regional group. Full local
repository CI passes (web lint with pre-existing warnings, 892 web tests with
one optional local-file audit skipped, and production build). The owner later
completed signed-in import, preview and export checks on the authorized
preview; these actions do not publish dates.
After the owner's separate authorization, the two migrations were
[backed up, rehearsed on restored linked data, applied and checked](drinking-window-gate3-deployment.md)
on `cellarmanager-v02-dev`. The linked dry run now has no pending migrations.
Initial read-only postflight matched preflight: 810 wines, four households, two
reference versions, zero publications, zero enabled rollouts, zero imported
profiles and zero staged profile links. No shared dates or optional facts
were published. During the Gate 3 preview, the owner found the Catalogue
overwhelming because household cleanup and shared curatorial controls appeared
before the wine list. The same PR now makes `/catalog` wine-first, moves
cellar-data/research cleanup to `/catalog/review`, and puts curator-only shared
profile, proposal and publication tasks under Settings at
`/admin/shared-reference`. The server continues to enforce curator permission;
the client hides the Settings link and guards direct navigation when that
permission is absent. This is a Gate 3 usability correction, not a new gate or
PR. The signed-in owner subsequently imported Burgaud dataset 1.2.0 privately:
26 proposed windows, 28 retained facts and 31 source pointers. Its first
preview quarantined all 26 because the file says `Domaine Jean-Marc Burgaud`
but the canonical producer is `Jean-Marc Burgaud`. In a separate read-only
preview, explicitly mapping that producer and the existing Côte du Py cuvée
yielded one unchanged 2022/750 ml row and 25 quarantined entries; most still
need exact cuvée or release identities. No row was staged. The same PR now
groups and translates quarantine reasons and points to the name-mapping
control when the producer is the first blocker. The owner then confirmed the
complete-profile export works and used the separate **Add to review queue**
action; Burgaud now appears under Proposals. That older research-intake action
creates unapproved individual candidates, not staged complete-profile rows or
published advice. A controlled live staging walkthrough remains unperformed
because the current Burgaud file has no new row with a reviewed canonical
identity; no shared dates or optional facts are published by either action.
The same PR now carries a rollback-only exact-release integration test covering
complete-profile import, identity mapping, reviewed batch staging, preflight,
impact preview, curator publication and visibility in two cellars. The app
now opens Publication on the exact staged draft rather than making the curator
find it again. The rollback-only database test now passes on CI after setting
the fixture wine fields before linking their canonical release, as the app
requires. It proves import/re-import, preview, staging, preflight, impact,
publication and visibility in two cellars on disposable data. The web tests
verify the exact-version handoff. This is not a live Burgaud publication;
real-profile identity and date review remain Gate 4 work.

**Gate 4 work in slot 5/6 (1 November, [draft PR #231](https://github.com/alexv3429/cellarmanager/pull/231); research archive populated, no dates deployed):** PR #230 is merged. The initial [base audit](drinking-window-gate4-initial-base.md)
processed the complete 23-file, 670-row quality-audited bundle against an
isolated restored-catalogue copy with Gate 3 schema. The per-file/per-row
manifest finds nine unambiguous canonical identities, one Côte du Py 2022
row already separately reviewed in existing draft version 2, **669
quarantined rows, and zero newly approved rows**. The eight previously
proposed Alsace/Beaujolais 2022–2023 fallbacks also have zero approved rows
because scope membership and evidence remain unreviewed. The source bundle
explicitly labels every proposal unapproved and source rights unreviewed;
parsing, matching, or adding to the research queue cannot change that. Seven
focused Node tests pass, including a guard against confusing Côte du Py and
James. A prior Gate 3 synthetic integration fixture was corrected to use
the actual reviewed Côte du Py release ID instead of the distinct James ID.
The restored-catalogue exact/appellation/region SQL rehearsal passed and
rolled back; it used synthetic fallback dates solely to test selection.
The curator UI now accepts multiple complete JSON files in one selection,
saves each through the same permission-checked import action, reports partial
failures, and retains failed files for retry. No profile is approved or
published by this batch action. A rollback-only import of **all 23 documents
and 670 proposals** through the curator RPC passed on the disposable restored
copy; the reference-row count stayed unchanged. The private generated SQL
was removed afterward. Since this initial audit, all 23 complete profiles
were saved in the linked curator-only research archive, as recorded below.
No live dates, canonical links, or reference rows changed. The six-PR budget
remains binding. This audit reveals that a broad initial common base cannot
be declared ready without real curator identity, date, membership and source
review; Gate 5 must not silently publish the remaining proposals. **The
current Gate 4 result is not yet a route to the owner's near-all-wines release
target:** first measure real-cellar three-date coverage and its source mix;
then prioritize identity and date review by wines affected, not by JSON row
count. Keep this work inside #231 and its app-based curation workflow; do not
move an unbounded review backlog into Gate 5 and call it a finished base.

**Gate 4 measured baseline (1 November):** a read-only linked SQL Editor
query ran the app's maturity reader for all 802 active pilot wine cards:
751 complete model estimates, two complete cellar-manual windows, **49 with
no window, and zero active reviewed-reference windows**. Thus total three-date
coverage is 753/802 (93.9%), nearly all from the legacy model. The protected
1 November restored clone found 34 unavailable due to unsupported place profiles,
nine without a vintage, and six with appellation/colour conflicts. A separate
candidate-only comparison of the 23 private JSONs to the clone found 488
wine cards with a potential producer-name correspondence and 183 with an
explicit same-cuvée-label, colour, vintage and format row. None of those 183
is approved by this analysis. The fresh protected 1 November backup restored
successfully; a complete 23-file/670-proposal curator import passed on that
isolated copy and was rolled back, leaving the reference tables unchanged.
The linked project has had no profile import or publication from this
rehearsal. These findings make a simple 95%
total-coverage tick-box inadequate: the approved profile source mix must
rise materially, and the remaining no-window cases must be explained, not
hidden behind the old model.

**Gate 4 identity preparation added in draft #231 (1 November):** A third
proposed migration and a separate curator UI action can prepare selected,
explicitly reviewed producer/cuvée/vintage identities from a saved JSON
profile in one audited batch. The preview requires a unique producer and
place mapping, a valid vintage and format, and at least one cited release-
existence source; a curator must inspect the exact selected entries and give
a reason before creation. The action does **not** approve or stage drinking
dates, link household wines, publish a reference, or change anyone's advice.
An isolated restored database passed 17 rollback-only identity assertions,
including multi-format source pointers, role checks, stale-preview rejection,
and no date/cellar writes; the new client-contract test, full web suite and
production build pass.
After all PR CI checks passed, the owner authorized a fresh protected backup,
restored-copy rehearsal and linked application of all three Gate 4 migrations
on 1 November; the [deployment record](drinking-window-gate4-deployment.md)
confirms zero pending migrations, seeds and roles. No real profile identity
batch was created by the **migration deployment**. Subsequently, the signed-in
curator created the checked Dureuil-Janthial Les Margotés blanc 2021 / 750 ml
cuvée and release identity through that workflow and approved its **2024 /
2026–2034** editorial estimate into unpublished version 2. The other 28
Dureuil rows were set aside. The draft check passed, but its read-only effect
preview found only **one match among 804 wine cards**, and no version was
published or enabled. This proves the app curation route, not broad reference
coverage. Gate 4 remains a no-go until much more reviewed identity/date work,
household linking and whole-cellar remeasurement are done.

**Owner clarification, 2 November — cellar-to-shared identity is an app
responsibility:** The owner may keep approximate local wine names. The app
must resolve those names to canonical shared wines where the evidence is
unique and consistent, suggest ambiguous candidates for focused review, and
retry when a missing shared wine is added. The current
`WineIdentityReviewPanel` only supports searching and confirming one wine at
a time; the `search_household_wine_references` RPC filters by the same vintage
but searches a user-entered string, and does not generate candidates from
the local wine. Therefore the baseline **785/802 unlinked** cards are a
product-workflow gap, not 785 manual corrections to assign to the owner.
Gate 4 must deliver and test a scalable, audited reconciliation path within
the existing draft #231. A fuzzy candidate alone must not activate a shared
profile or silently rewrite a local card. Re-measure confirmed links,
ambiguous candidates and genuinely missing shared identities separately
before publication. This is a clarification of the existing canonical
identity requirement, not a new PR or a change to the six-slot budget.

**Gate 4 implementation in draft #231, 2 November:** The app now requests a
whole-cellar preview in bounded groups of 100 active, unlinked wines. The
owner sees unique, ambiguous and missing shared identities separately. An
exact canonical name, curated alias, or sufficiently long name containment
may produce a *suggestion* for the same vintage; a substring is explicitly
marked for careful checking. Nothing links or applies dates during preview.
The owner can select proposed unique links and confirm them in batches of 50.
The page-level bulk selector includes only exact names or curated aliases;
name-containment suggestions require individual checkbox review, and no
hidden page is bulk-selected.
Each link rechecks the current candidate and source fingerprint, uses the
existing owner-only guarded RPC, and writes a per-wine audit decision without
rewriting the local producer/cuvée. Ambiguous wines stay in individual review;
missing identities stay unchanged and can be requested. This is a first
scalable reconciliation workflow, **not automatic proof that the 785 unlinked
cards now match**. It must be deployed after a fresh backup/rehearsal and
measured against the real cellar; the newly added migration is not on the
linked project. The UI and database regression tests pass locally. Gate 4
remains a no-go while the canonical library is sparse and date review is
unfinished.

**Restored-copy measurement, 2 November:** After applying only the new
reconciliation migration to the disposable 1 November restore, an owner-role,
read-only preview of all 785 unlinked active wines returned **six unique
name-containment suggestions, zero ambiguous suggestions and 779 without a
candidate**; none of the six used an exact canonical name or curated alias.
No link was created. The previous identity-creation audit therefore remains
the dominant Gate 4 task: verified producer, cuvée and release identities from
the supplied profiles must populate the common graph before the cellar-wide
reconciler can provide meaningful coverage. Do not present the six as
confirmed matches or count them toward published-window coverage.

**Gate 4 group-level correction, 2 November (still draft #231):** The owner
clarified that matching is primarily producer spelling once, then cuvée
spelling within that producer (using appellation and colour), then vintage.
The previous release-per-wine preview remains useful for exceptions but is
not the primary coverage mechanism. A new unpublished migration and Cellar
setup panel implement owner-confirmed, cellar-only cuvée links with bounded
vintage eras, after the existing owner producer preference. The shared
reader resolves an exact release only if it is unambiguous; otherwise the
product or confirmed producer can support an appropriately scoped fallback.
The local disposable-restore SQL regression passed 17 assertions, and the
focused client tests and web build pass. Neither this migration nor these
group decisions have been applied to the linked project. The 23 JSONs still
need canonical product/release creation and editorial date review; a name
link alone cannot make a missing three-date row appear. Re-measure effective
identity and shared-date coverage after those steps, not just non-null
`wine_reference_id` counts. Gate 4 remains **no-go**.

**Gate 4 geographic links in the same draft #231, 2 November:** A sixth,
not-yet-deployed migration and Cellar setup panel now let the owner confirm
local region/subregion and appellation spellings for the household. The
shared-window reader uses these links; an appellation must sit inside the
resolved region. The links are audited, reusable across vintages, removable,
and do not rename cellar wines or create shared aliases. Twenty-five local SQL
assertions and 912 web tests passed. This closes the *mechanism* gap, not the
data-coverage gap: no owner place links, canonical identities or profile
dates were silently created or approved. After deployment and owner review,
measure effective producer/cuvée/place links and actual profile-backed
three-date windows on the real catalogue. Gate 4 remains **no-go**.

**Gate 4 deployment and measured pre-link status, 2 November:** With the
owner's instruction to proceed, all three pending reconciliation migrations
were applied to linked `cellarmanager-v02-dev` after green CI, a fresh
protected backup, and an isolated restore/rehearsal. The linked migration
dry run is now empty; no owner name link or published date was created by
the migrations. The signed-in preview showed both new owner panels. A
read-only aggregate of the fresh restored copy (804 active cards) found 201
shared identity contexts ready, 305 with producer/cuvée unresolved, 213
with appellation unresolved, 75 with region unresolved, and 10 without
required place/colour/vintage fields. These are **identity statuses, not
profile-backed window counts**. The next Gate 4 work is to add verified
canonical identities, confirm the local correspondences, and remeasure
actual reviewed-profile three-date coverage. The full deployment record is
[here](drinking-window-gate4-deployment.md); Gate 4 remains **no-go**.

**Gate 4 producer-name correction in draft #231 (2 November, deployed to the
linked database):** The owner found that local `Chaland` returned no shared
producer even though the audited JSON archive contains `Domaine Sainte-Barbe
— Jean-Marie Chaland`. The archive is a review queue, whereas the household
search reads only canonical producer identities. A comparison of all 23
audited profile names with the predeployment canonical snapshot identified
nine missing producer identities; one identity-only migration adds those nine
to the common base. It does **not** create global shorthand aliases, link any
household catalogue, create cuvées/releases, stage or publish dates, or imply
that all 23 producer profiles have been activated. The owner must still choose
the now-searchable shared producer for local `Chaland`. The UI also explains
this distinction when an archived JSON profile is not yet searchable. CI,
backup, restored-copy rehearsal, and the linked migration push passed; the
linked dry run reports zero pending changes. Signed-in owner confirmation in
the preview is still needed before calling this a completed name link.

**Gate 4 duplicate-identity safety check (2 November):** The owner then found
several visually identical `Alvina Pernot` search choices. A fresh read-only
linked public-data snapshot contains three distinct shared producer IDs with
that exact name, each holding a different cuvée (Clos de la Garenne, Le
Cailleret, Les Pucelles). A fourth visible occurrence can be the separate
current-link label; the source list itself has three IDs. The preview now
suppresses indistinguishable choices and asks for curator reconciliation,
so the owner cannot accidentally link all local Alvina Pernot wines to only
one of those partial identities. No producer identity or date has been
merged or deleted. A verified, backed-up consolidation of these exact IDs
requires the owner's explicit approval and a separate dependency check.

The owner authorized that specific Alvina Pernot consolidation on 2 November.
The follow-up Gate 4 migration retains the oldest producer ID, reparents the
other two cuvées and any household preference to it, and refuses to proceed
if an unreviewed alias, window, evidence row or other reference points to a
retired ID. It intentionally does not make canonical names globally unique:
different real producers may share a name. CI, fresh backup and restored-copy
rehearsal passed; the single migration was applied to the linked project on
2 November, followed by a dry run with no pending migration. The two
duplicate producer rows were removed, while their cuvées and releases retain
their IDs. This correction does not approve or publish a drinking window;
Gate 4 remains a draft no-go for full rollout.

**Gate 4 identity-path cleanup in draft #231 (3 November; code not yet
deployed):** The owner correctly identified that the canonical producer graph
had several creation routes. The LWIN match-confirmation route could create a
new producer for every newly promoted LWIN7 even when an exact canonical
producer already existed; the LWIN research-confirmation route chose the first
same-name producer on ambiguity. A new migration makes both routes resolve a
single normalized canonical name under a lock shared with the curator profile
batch. A unique existing producer is reused; no existing producer means one
new producer; multiple same-name producers or a missing source producer name
block without promoting the product. The local `Pernot` text remains in the
household and its explicit mapping points **toward** the shared ID. LWIN is
still an optional external product identifier, not the identity authority for
the producer JSON. Rollback-only local tests cover two Alvina Pernot cuvées,
ambiguity, missing name, existing LWIN matching, and research reuse. Fresh CI
passed; the linked dry run listed only the new migration, and a protected
backup restored to a disposable database where the migration applied without
changing wine, producer, product or LWIN counts. The owner then authorized
linked application; the push and aggregate postflight passed, with no pending
migrations. This is not a live-data merge, a date approval, or a claim of
full profile coverage. A read-only postflight on the largest cellar counted
802 active cards: 300 effectively linked to a shared producer, 17 to a cuvée,
16 to a vintage and **502 still without a shared producer**. Those 502 are
the next bounded household-name review queue, not 502 separate wine edits.

**Finite Gate 4 exit check:** Keep this correction inside #231, not a new PR.
CI, fresh backup, restored-copy rehearsal, authorized application and the
linked duplicate-name check are complete. Next verify one producer/cuvée
link in the signed-in preview and measure source-by-source window counts. A
bounded exception list must identify any identity still needing owner review;
no fuzzy match may be auto-accepted. Gate 4 may then hand the measured,
unpublished base to Gate 5. Gate 5 remains responsible for the promised
near-all-wines profile-backed coverage, publication and official-app
verification; the 95% criterion is not waived or replaced by legacy-model
dates. If the measured gap makes that impossible within the remaining PR
slot, report it before claiming either gate complete.

**Gate 4 continuation, 3 November (still draft #231; suggestion migration
deployed):** The owner correctly
objected that installing the LWIN correction did not finish Gate 4. The same
PR now proposes an owner-only, read-only producer-name suggestion list drawn
from canonical names and curated aliases. Exact, alias and similar-name
suggestions are visibly distinguished. A separate, explicit checklist lets
the owner save selected household links in a batch; no choice is preselected,
and similar names never become global aliases. Opening that nested checklist
no longer resets the producer panel. The curator profile-identity preview also
offers a way to discard blocked entries and re-preview only the unblocked
subset; that remains identity-only, never date approval. The migration and
23 rollback-only local SQL assertions, focused UI tests, the full web
suite and build passed. On an isolated restored copy of the pilot cellar,
**22 of 136 unmapped local producer-name groups have exactly one suggested
canonical producer, affecting 248 of 802 active wine cards**. Seven of the 22 are exact
names and the other 15 are name-containment candidates that need the owner's
review; these are not 248 confirmed links or active profile windows. The other
114 groups have no candidate in the present canonical graph. This migration
was applied to the linked project after explicit owner authorization, green
CI, a fresh protected backup and a restored-copy rehearsal. The linked dry
run now shows zero pending migrations. No household mapping or shared date
was approved or published. Gate 4 remains open until name decisions,
cuvée/release identities and reviewed date rows yield a
measured, usable initial base; the legacy model still dominates current
coverage.

**Gate 4 owner-name review and Bernardins correction (4 November; same draft
#231):** The owner saved 21 more household producer-name associations in the
official app. A fresh protected linked snapshot, restored to an isolated
database, now measures 32 mapped local-name groups and 538/802 active pilot
wines with an effective shared producer (up from 300). Only 17 reach a shared
cuvée and 16 a release. Of 147 local-name groups, 114 still have no candidate
in the current 31-producer common graph; the sole remaining suggested group
is `Bernardins` → `de Bernardins`, which the owner correctly questioned. The
winery's own name is *Domaine des Bernardins*. A narrow migration in this PR
keeps the existing shared UUID and links, renames its canonical display to
`Domaine des Bernardins`, and keeps `de Bernardins` only as a source alias so
older LWIN imports cannot create a duplicate. It has passed restored-copy
rehearsal and all PR CI checks. After the owner's explicit authorization, a
fresh protected backup was restored and rehearsed, and **only this migration**
was applied to the linked project; the postflight dry run is clean. No date
is approved or published by this correction. Gate 4 remains **no-go** until cuvée/release reconciliation,
reviewed profile dates, and source-by-source coverage are measured.

**Gate 4 new-profile intake audit (4 November; same draft #231):** The owner
supplied Vajra and Roulot research files. Their 28 proposed exact releases
line up by local cuvée alias, vintage and 750 ml format with 28 active pilot
wine cards holding 35 bottles, subject to canonical identity and evidence
review. They are not yet imported or published: nine empty optional
descriptions fail the v1.1 schema, and both files carry a copied Carillon
identity-policy sentence. The files need those narrow corrections before
curator archival. At that point, the highest-impact missing producer profile was Alvina
Pernot (23 cards / 32 bottles across two already owner-linked local labels),
then Thomas Morey (8 / 18), Boxler (10 / 17) and Darnaud (8 / 16); Giuseppe
Cortese was 5 / 8. See the [Gate 4 deployment audit](drinking-window-gate4-deployment.md)
for the full priority table. This intake does not relax the Gate 4 exit test
or add another PR slot.

**Gate 4 additional owner bundle (4 November; still #231):** The owner has
now supplied 19 more producer research files plus Alvina Pernot. Their 101
explicit cuvée/vintage/format rows overlap with 101 active pilot wine cards
holding 165 bottles, by local names only. This is an opportunity queue, **not
active coverage**. All 20 files fail the agreed exchange validator: none of
their 101 release rows supplies a confirmed named-vintage source, and eleven
profiles have no sources at all. The ZIP explicitly calls its dates
model-based estimates drawn partly from the owner's private CSV. The new
files therefore remain outside the curator archive and publication until
identity and provenance are checked; do not fabricate source pointers or
weaken the published-data boundary to improve a coverage statistic. Keep
verification and any narrow intake correction in #231, then remeasure real
profile-backed coverage for Gate 5. No seventh PR is authorized.

**Gate 4 consolidated producer-base intake (4 November; still draft #231):**
The owner supplied a newer 46-producer, 598-cuvée research ZIP with 461
three-date candidates. After a narrowly scoped normalization of blank
optional cuvée descriptions, **46/46 exchange JSONs pass the native
validators**. This is intake validity, not source/date approval. A comparison
with the 23 already archived profiles found 323 unchanged rows, two changed
rows and 345 older rows absent from the new lot. The supplied audit classifies
all 345: 340 lack a named-vintage URL, four point to another cuvée, and one
does not name the cuvée. The 2022 Bret Brothers changed dates agree with a
checked retailer page; its 2024 page could not be retrieved, so that change
remains unresolved. A corrected read-only pilot measurement, using the
owner-reviewed producer labels, finds 97/802 cards with a textual exact
cuvée/vintage/format overlap in the new lot, **not** the previously reported
67; 104 cards overlap only the older omitted rows. None of these overlaps
proves a canonical match or active window. The protected restored copy's
actual effective sources are 751 model, two manual, 49 unavailable and
**zero published shared profile** cards.
The lot has no appellation or region fallback profiles. It was **not imported,
staged, approved, published or enabled**. The [intake audit](drinking-window-final-producer-base-intake-2026-11-04.md)
records the supersession and coverage risks. Gate 4 remains open and the 95%
Gate 5 target remains unchanged; no additional PR is authorized.

**Gate 4 exact-name reconciliation in draft #231 (4 November; local rehearsal
only):** A new owner-scoped preview/apply batch links only a unique canonical
cuvée whose normalized name is identical to the cellar spelling under an
already-confirmed producer. It skips similar names, aliases, ambiguous
products, groups with existing links and groups containing explicitly linked
wines. Applying records an auditable cellar-only identity decision; it never
creates a global alias, approves a date or publishes a reference. Eighteen
rollback-only database assertions, the focused web tests and a production
build passed. On a disposable restored clone with the current 28 shared
products, only **one** active card qualifies; this is deliberately not a
claim of useful drinking-window coverage. All 46 newer JSONs were then
archived **in that clone only**. Using the existing curator identity-batch RPC,
20 unblocked Mas Jullien release identities (four cuvées) were rehearsed,
without staging dates. The exact-name batch then linked four Mas Jullien
naming groups / 26 cards plus the existing one-card Cal Demoura opportunity:
the clone's effective product/release identities rose from 17/16 to 44/28
of 802 cards. **Published shared-profile windows remain zero.** The other
profile identity plans are predominantly blocked on canonical region or
appellation reconciliation; these are the next concrete Gate 4 data decisions,
not a reason to substitute old-model dates. No clone operation touched the
linked project or the owner's live cellar. The later authorized schema
application is recorded below; Gate 4 remains **no-go**.

**Gate 4 place reconciliation in the same draft #231 (4 November; local
rehearsal only):** The curator can now request import-scoped, read-only
suggestions where a composite region begins with one existing canonical
parent, where a unique existing place alias applies, or where `1er Cru`
spelling uniquely matches an existing `Premier Cru` appellation. Nothing is
selected until the curator checks and accepts the
displayed list; the server still rejects inconsistent region/appellation
pairs. On the disposable clone containing the 46 final owner profiles, this
found 41 region and 12 appellation suggestions across files. For their 460
distinct cuvée/vintage keys, identity previews rose from **28 unblocked with
no mapping** to **235 unblocked if every suggestion is reviewed and accepted**.
This is potential identity work, not 235 approved dates or cellar windows;
15 keys still lack a region and 210 lack an appellation after the suggested
maps. No linked data or official-app date changed. The remaining geography,
source review, release matching and cellar coverage are still Gate 4 work;
do not treat this as Gate 4 completion or start another PR.
On 5 November, fresh CI passed and a linked dry run named only the two
pending identity-tooling migrations. A fresh protected export was restored
to an isolated local database, both migrations applied there, and 26
rollback-only assertions passed; the baseline wine/profile/reference counts
were unchanged. This preflight was not permission to publish. The owner then
explicitly authorized linked application. Both exact migrations applied
successfully to `cellarmanager-v02-dev`; a fresh linked dry run found zero
pending migrations, seeds or roles. No live profile import, household mapping
batch, date approval/publication, or advice activation occurred, and no live
aggregate or signed-in smoke test is claimed. The [deployment
record](drinking-window-gate4-deployment.md) contains the backup,
restored-copy and postflight details. Gate 4 remains draft/no-go while
canonical identities, evidence and actual profile-backed coverage are resolved.

**Gate 4 classified-appellation continuation (5 November, same draft #231):**
The final 46-profile clone revealed 40 proposed rows where a `1er Cru` string
can be traced through a unique existing classification to its appellation
parent (21 distinct suggestions across 14 profiles). A new, read-only curator
suggestion exposes that relationship for
individual, initially unchecked review; it does not flatten the
classification into a global alias
or approve a window. Ten rollback-only SQL assertions and focused web tests
passed on the disposable clone. Separately, 59 proposals say `appellation à
préciser`; 38 are Mas Cal Demoura rows spanning years before the standalone
Terrasses du Larzac AOC. They remain blocked pending release-specific place
verification, rather than being mapped wholesale to today's appellation.
All PR checks passed, and a fresh protected linked backup was restored into
another isolated copy before repeating the migration and ten assertions.
That copy's wine, account, archive, reference and cellar-link counts stayed
unchanged. The linked dry run names only the new suggestion migration;
application to the linked project still requires the owner's separate answer.
The [Gate 4 deployment record](drinking-window-gate4-deployment.md) records
the evidence and test boundary. This is still **no-go** for Gate 4 exit and
profile publication.

**Gate 4 exact-release reconciliation (5 November, same draft #231; linked
migration deployed):** A reviewed identity batch now supplies private, release-specific
name anchors. A local shorthand such as `Caillerets` can resolve a reviewed
`Volnay 1er cru Les Caillerets` only after the household producer choice and
appellation, colour, vintage and format also agree, with exactly one release
left. No wine link, global alias or date is written. The migration passed on
a fresh isolated restore, all four clean CI jobs passed, and the single
migration was applied to the linked project after protected backup; its
postflight ledger initially had zero pending migrations. A restored-copy
postflight then exposed a `postgres` internal-reader permission gap that
clean CI missed because of different migration ownership. The narrow grant
follow-up was rehearsed and linked-deployed, with zero pending migrations
postflight. The restored-copy context sweep now passes; a signed-in live app
smoke check remains open. See the Gate 4 deployment record.
The local Supabase test instance is behind current migrations, so its failing
full run is not treated as a code verdict. Only one previously reviewed batch
exists in the restored copy; this change alone does **not** materially raise
profile-backed date coverage. Producer-profile batches, date review, safe
`1C` classification and measured coverage remain Gate 4 exit work.

**Gate 4 Premier Cru identity matching (6 November, same draft #231):**
The proposed reader resolves a local `1C`, `1er cru` or `premier cru` suffix
to the unique parent appellation in the cellar's resolved region. The local
label remains unchanged. A Grand Cru is not reduced to a village, and broad
unclassified windows are excluded for wines explicitly marked Premier Cru;
exact-release and eligible group rows may still apply. On an isolated restore,
the 804 unmerged cards changed from 213 to 107 unresolved appellations: 100
more cards now have a producer context and six reach the producer-link step.
The number with a resolved product rose from 22 to 28, and exact releases
from 11 to 13. These are identity counts, not published-window coverage.
The migration and eight targeted tests passed on a fresh restore, including
under the internal `postgres` reader role; all PR CI jobs passed at `91b09cb`.
The linked dry run named only the new migration, which was then applied; the
postflight dry run found zero pending migrations, seeds or roles. Beforehand,
schema and data were backed up to the protected temporary directory
`/private/tmp/cellarmanager-gate4-premier-backup.But6Ne` (0700/0600); SHA-256
schema `0fdb97258206a70ea8816275c683e9214e407516c231ed42e916de1d743543b3`,
data `47083ac37fa1666a9516392c549577a398a54373202548389bda0391c30a78ea`.
The backup restored to a separate local database before migration rehearsal.
No live signed-in smoke test is claimed. Remaining work includes profile identity
batches, reviewed dates, other appellation/region fallbacks and actual
coverage against the gate's exit test.

**Chagnoleau identity rehearsal (6 November):** For the latest archived
producer profile, the existing identity planner accepts 17 of 18 candidate
release identities when using unique producer/cuvée suggestions and the
Bourgogne parent for Mâconnais; one appellation remains unresolved. This is
an identity preview, not a review of 17 windows. The cited merchant pages for
À la Côte 2018 and 2022 identify the producer, Saint-Véran, white wine and
750 ml format. On an isolated restore, the regular curator batch operation
created these two release identities inside a transaction, after which the
cellar's À la Côte 2022 resolved to the shared release. The transaction was
rolled back and no dates were staged. In the profile, the 2022 dates
2024 / 2027–2036 are an editorial proposal; the 2022 merchant page mentions
an optimum from 2026, not all three proposed years. A real curator-authenticated
workflow remains necessary to record reviewed identities and publish dates.
Source pointers: [2018 release](https://www.vinsetmillesimes.com/fr/frantz-chagnoleau/118788-frantz-chagnoleau-saint-veran-a-la-cote-2018.html),
[2022 release](https://www.oenovinia.com/bourgogne/8160-saint-veran-a-la-cote-2022-domaine-frantz-chagnoleau.html).

Across all 46 latest archived profiles, a read-only identity-plan rehearsal
with the current unique identity/place suggestions returned 275 technically
ready release candidates, 171 blocked by appellation and 15 by region. This
does not establish that sources or proposed dates have been reviewed, and
does not authorize blindly creating or publishing the candidates. The same
isolated, rolled-back curator workflow was exercised end-to-end for the two
Chagnoleau releases: two identities were created and two three-date proposals
were staged in a draft, with the other 16 quarantined. Nothing from that
rehearsal persisted or became visible to cellar users.

**Shared IGP spelling (6 November):** The existing canonical `IGP Herault`
is the Languedoc appellation for the official `Pays d'Hérault` indication.
The [INAO specification](https://extranet.inao.gouv.fr/fichier/IGPHeraultPNO2022.pdf)
also records its earlier vin-de-pays name. A proposed migration adds the
shared `IGP Pays d’Hérault` and `IGP Pays de l’Hérault` spellings, with guarded
stable place creation when absent on a fresh installation. On the isolated
copy these resolve profile-place suggestions for La Grange des Pères and Mas
Jullien; they do not automatically create releases or approve dates. Composite
historical names mixing Saint-Guilhem-le-Désert and Hérault remain separate
because their correct identity can depend on the vintage. The migration and
three targeted checks passed on a fresh isolated restore, including under the
internal reader role. All CI checks passed at `76bd424`; the linked dry run
named only this migration, it was applied, and postflight found no pending
migrations. Both aliases were read back from the linked project. The protected
preflight backup is at `/private/tmp/cellarmanager-gate4-igp-backup.7MyUBH`
(0700/0600); SHA-256 schema
`6018f7f8e2a8c48a1866c25cd31a755deefe1cd5620fecf1ee4de8cd4692a6b3`,
data `ac98db1a30135a66e31405e3f3ed8e278ea6c2bf90395b056061e103c9e069c9`.
After the alias change, the same isolated planning exercise returned 295 of
461 releases technically ready, with 151 blocked by appellation and 15 by
region. These counts do not imply source review or publication. The linked
reader returned 477 ready, 107 appellation-unresolved, 75
region-unresolved, 135 producer-unlinked and 10 missing region/colour/vintage
among 804 unmerged cards; 28 have a product and 13 a release. These remain
identity counts, not published-window coverage.

**Appellations that change with the vintage (6 November):** The official
Daumas Gassac producer records identify the [2002 red](https://www.daumas-gassac.com/fr/millesime/mas-de-daumas-gassac-rouge-2002/)
as Vin de Pays de l’Hérault and the [2018 white](https://www.daumas-gassac.com/fr/millesime/mas-de-daumas-gassac-blanc-2018/)
as IGP Saint-Guilhem-le-Désert – Cité d’Aniane. The proposed curator workflow
accepts an appellation for one cuvée and vintage, validates it against the
region, and applies the same choice to identity creation and date staging;
other vintages do not inherit it. On a rolled-back fresh restore, both
identities and their matching draft previews resolved to their respective
appellations. The profile's other unmatched 2018 red remained quarantined.
The cellar's 2018 white currently says `Pays Herault`, so it must not be
silently attached to the 2018 Saint-Guilhem identity. If reviewed anchors
disagree about one shared release's appellation or colour, automatic cellar
matching now stops for that release until the conflict is resolved. A
confirmed vintage-specific choice is restored when a curator reopens the
profile; unconfirmed choices are not persisted as approvals. The targeted
database checks, curator-interface tests, web build and all clean CI jobs
passed at `847c1f8`. After a protected schema/data backup and successful fresh
restore, the linked dry run named only the vintage-specific migration; it was
applied and postflight reports no pending migrations. The linked RPC permissions
and a read-only sweep of the wine reader also passed. The protected backup is
`/private/tmp/cellarmanager-gate4-vintage-backup.gZkJ2a` (0700/0600), schema
SHA-256 `6018f7f8e2a8c48a1866c25cd31a755deefe1cd5620fecf1ee4de8cd4692a6b3`,
data SHA-256 `906d4cb3d1db989e1da46ed34d8a1fe1581394c4b7315c940f7e7d6474ab8615`.
The application interface remains in the PR preview until merge; no signed-in
live smoke test is claimed. These checks do not approve or publish dates.

**Reuse reviewed profile mappings:** The next proposed change restores
producer, cuvée, region and appellation choices actually used in a confirmed
identity batch when a curator reopens that profile. Vintage-specific choices
are restored only for vintages included in a confirmed batch. A choice merely
present for some other, unselected vintage is not converted into an approval.
The isolated curator tests and web tests pass. This removes repeated mapping work but does not itself import or
publish producer windows. Restoring a reviewed producer also discards any
automatic cuvée suggestions belonging to a different producer.

**Premier Cru group guard:** A place-based group for the parent village or
region must not automatically treat a Premier Cru as an ordinary village
wine. The proposed selector excludes such broad place-only memberships for
Premier Cru, while allowing exact releases, explicitly reviewed product or
release membership, an explicit cellar choice, or a verified classification
place. Ten targeted checks passed on the isolated copy. Matching a dedicated
Premier Cru group automatically still requires a classification identity in
the wine context; this guard intentionally does not invent one.

Both changes passed all CI jobs at `f49e52a`, were rehearsed together after a
fresh protected backup and restore, and were applied to the linked project.
The restored-copy tests passed (39 identity-batch and ten Premier Cru
assertions); the linked postflight reported no pending migrations. The backup
is `/private/tmp/cellarmanager-gate4-final-backup.b6QLua` (0700/0600), with
schema SHA-256 `9e4711a02e4589f7f9de8eae1f63154c7f201e6364c3424d8493cdfbad3bb37d`
and data SHA-256 `872f9c56c25708b58f54fc75e4b0550e7b9261b1a976d1a1113bc16c3eccb8fc`.
The temporary backup is no longer present after the environment change on
11 November; its recorded restore rehearsal remains the pre-deployment check,
but that path must not be relied on for recovery.
No signed-in live smoke test, profile publication or new cellar window is
claimed. The interface changes remain in the draft PR until it is merged.
On 11 November a read-only linked check found 69 archived profile documents
(including older versions), one producer-profile row staged and zero
published reference versions. Subsequently, through the signed-in curator
interface, the reviewed shared identities for Frantz Chagnoleau À la Côte
2018, 2022 and 2024, Madrigal 2019, and Pastoral 2016 were created after
checking their vintage-specific wine listings. The first two profile estimates
(2018: 2021 / 2024–2031; 2022: 2024 / 2027–2036) were explicitly adopted as
uncertain editorial estimates and added to draft version 2, not attributed to
the producer. The draft then held four approved windows and passed its
technical check. The app's whole-cellar preview reported two matches out of
804 cards, and 198 cards with unconfirmed identities. This is not sufficient
coverage for the agreed Gate 4 exit and nothing was published. The other
three identities have not had their dates approved: the current staging
interface stages every technically ready item together, preventing selective
review when evidence differs. Archived documents are not active windows.
The same draft PR now supports explicit per-window selection for producer
profiles, with server-side rejection of stale, duplicated or ineligible
selections. All CI checks passed at `0bcd9ac`; the sole migration was applied
to a fresh restored copy where all 32 exchange tests passed, and then to the
linked project. The postflight migration dry run was empty. The protected
temporary backup was `/private/tmp/cellarmanager-gate4-selected-backup.dQZC97`
(directory 0700, files 0600), schema SHA-256
`b91d6793cea3b8f72effc4da3fd3f8d46872e86009663dd7f0bab33f10cfd3b8`,
data SHA-256 `f46417b29a4860e41809eae4203a1138d7a466b224add2e9c60f3e1732be8181`.
This is temporary sensitive material, not a durable backup. A signed-in
curator used the deployed preview to select and stage only the 2024 À la Côte
window, leaving Madrigal 2019 and Pastoral 2016 unapproved. The draft now has
five reviewed rows; none is published.
For À la Côte 2024, the profile's 2027 / 2030–2039 estimate is consistent
with the available context: the [2024 merchant listing](https://www.oenovinia.com/bourgogne/10018-saint-veran-a-la-cote-2024-frantz-chagnoleau.html)
identifies the bottle and gives a maturity indication from 2028; the
[Vinous wine page](https://vinous.com/wines/domaine-frantz-chagnoleau-saint-veran-a-la-cote)
shows a 2028–2040 drinking range. Neither source publishes the three
CellarManager milestones. The other two newly created identities do not
constitute approved dates.

The 12 supplied Bourgogne-area exchange documents were then saved through
the curator interface: 11 appellation profiles and one regional profile.
They retain their descriptions, source pointers and 485 proposed windows for
review; import alone does not approve or publish the windows. In particular,
Saint-Véran groups 20 vintages together, including some first-tasting years
equal to the vintage. Treat those estimates individually, not as established
facts or as automatically approved dates. The current place-profile stage
operation works on a whole group rather than individual vintages; resolving
that limitation and measuring actual resulting cellar coverage remain open.
On the restored copy, independently staging the full Saint-Véran profile in a
rolled-back transaction produced 34 matches among 804 cards, compared with
two in the pre-import draft. Independently staging the whole Bourgogne region
profile produced 192 matches. These are alternative simulations, not additive
counts, approvals, publications or claims that the dates are verified. They
use the backup taken before the later À la Côte 2024 addition. Both
transactions were rolled back, and the 198 unresolved identities remained.
An additional combined rollback-only rehearsal of all 12 profiles staged
16 technically ready groups containing 320 candidate windows and quarantined
nine groups; its impact was also 192 matched cards of 804, not 192 plus the
Saint-Véran count. Within that simulation À la Côte 2019 and 2021 selected
Saint-Véran estimates, while 2022 selected the more specific producer/cuvée
estimate. These figures use the same pre-2024-row backup and are not live
approvals or a statement that all selected estimates are reliable.
All nine quarantined groups are Premier Cru climat groups whose members do
not yet resolve to unique canonical place identities. On this restored
catalogue, 172 unmerged cards have a Premier Cru marker in the appellation
text, including 40 Puligny-Montrachet, 23 Rully, 22 Saint-Aubin and 14
Meursault cards. This count is not the number that could automatically match
the nine groups: the exact climats and producer profiles still matter. The
classification-place identity path needs to be completed without assigning a
village or region group to a Premier Cru by accident.
Nine blocked groups are specifically Premier Cru climat groups. The
selector also rejected an explicitly supplied exact climat because the
Premier Cru guard only allowed a classification place. A narrow correction in
the same draft PR accepts a verified matching climat while still rejecting a
different climat, a missing climat, and an unclassified parent-place group.
Thirteen rollback-only tests passed on the restored copy and all CI checks
passed at `63c870d`. The single migration was then repeated on a current
backup and applied to the linked project; the migration postflight was empty.
The protected temporary backup is
`/private/tmp/cellarmanager-gate4-climat-current.bsnX1r` (0700/0600), with
schema SHA-256 `f40768ae5bb6cd8740c61b9138a51f05cb7ce60fca41370139fb9b15b723688d`
and data SHA-256 `f972febd773d69d5e1669ef11391f5690dfd32dd504958c48bcfbaabc16766a2`.
The backup is temporary, not a durable managed backup. This change does not
create or resolve any real climat identities by itself. For example, the
official [INAO Meursault specification](https://extranet.inao.gouv.fr/fichier/pno-cdc-AOC-Meursault-cn250612.pdf)
lists the Premier Cru climats, but each identity must remain scoped to its
own appellation, because the same climat name can occur elsewhere.

**Real precedence rehearsal:** The supplied Saint-Véran place JSON was
imported and staged in the same rolled-back isolated transaction as the two
Chagnoleau identities and dates. Its village-white group supplied 20
candidate vintages. For the cellar's `À la Côte`, the draft selector returned
2019: 2020 / 2023–2029 (appellation), 2021: 2022 / 2025–2031
(appellation), and 2022: 2024 / 2027–2036 (producer/cuvée/vintage). This
demonstrates precedence with real submitted data; it is not publication or
evidence that these estimates are official producer dates. The Saint-Véran
profile, the two identities and all staged rows were rolled back.

**Selective place-vintage review:** The previous place-profile
workflow staged every eligible vintage in a group at once. This PR adds
selecting individual vintages, retaining already staged years and refusing a
later addition if the reviewed group or its membership has changed. On a
restored copy, 45 database assertions cover permissions, stale previews,
duplicate selections, independent years and changed memberships. A separate
rollback-only rehearsal selected just the 2019 and 2021 Saint-Véran windows
and confirmed the same producer-over-appellation precedence above. These are
editorial estimates, not producer-published dates. CI passed at `87109df`;
the migration was applied after restoring and testing a fresh temporary backup
(`/private/tmp/cellarmanager-gate4-place-selected.eoyfgu`, 0700/0600;
schema SHA-256 `30cd9e7061ac5e0a6a690ec30b119329f85032e93baf6a475fd22ce9e84764ad`,
data SHA-256 `72432949bfb7e2bf2e31c1fe02eae672f51117cbbc97e92181f6574863cfb2ff`);
postflight showed no pending migration. Through the curator interface, the
2019 and 2021 fallback estimates were staged in unpublished draft 2 with the
limitations of their early tasting years recorded. The 2022 estimate
(2023 / 2026–2032) was subsequently staged in the same way, recording that
the first year is extrapolated. No window was published or activated in a
cellar. The draft review list incorrectly showed the parent region rather than
Saint-Véran. A display-only correction passed CI at `b1ad8c0`, was repeated
on a fresh restored backup and applied; postflight reported no pending
migrations. The protected temporary backup is
`/private/tmp/cellarmanager-gate4-titles.R0Q7bA` (0700/0600), with schema
SHA-256 `3a051373f537be76ec7f2d6e302251276285b943d3c6600ab486404361078067`
and data SHA-256 `6878f0bb34573e24c5f126f477ae3fae3e02edf2aeb5a149461f1bee692152e2`.
It predates the subsequent 2022 staging and is not a durable managed backup.
The corrected names and eight-row unpublished draft were checked in the app.

**Grand Cru safety before regional expansion:** Inspection found that the
generic fallback guard recognized `1C` / Premier Cru but not `GC` / Grand Cru.
Consequently, a regional or village category explicitly excluding classified
crus could otherwise be applied to a Grand Cru. The proposed correction treats
both explicit labels as requiring a reviewed specific membership, while still
allowing a specific cuvée or release. Eighteen isolated assertions cover
Premier Cru, Grand Cru, village and regional fallbacks and exact releases.
It does not identify a Grand Cru whose name has no classification marker;
canonical classification still needs to be established for those wines.
CI passed at `7ffbc15`; the migration was repeated on a fresh restored copy
and applied to the linked project, with an empty postflight. The protected
temporary backup is `/private/tmp/cellarmanager-gate4-classified.ev1jij`
(0700/0600), schema SHA-256
`981b8a9d514eebff3c59699bc0475f11d793e307616fb33c547434b5c131dc8c`,
data SHA-256
`b75b7940d29f742965a65a654483fc9967f7150dc156333d66c22d5b28258888`.
It is temporary, not a durable managed backup. Broad regional profiles must
not be activated on the assumption that classification is fully resolved.

**Exact climat matching (in progress):** Inspection found that the real draft
and published readers passed no climat to the matcher, even though explicitly
classified climat groups were supported. The proposed shared matcher now
derives a unique canonical climat or explicitly curated alias under the
already resolved appellation, only when the local wine explicitly indicates a
classified cru. An optional appellation prefix and leading `Les` are ignored,
so `Caillerets` can match `Meursault Les Caillerets`; other fuzzy matches are
not assumed. In particular, `Le Porusot` is not collapsed into `Porusot`:
the [Burgundy appellation specification](https://www.vins-bourgogne.fr/nos-vins-nos-terroirs/la-bourgogne-et-ses-appellations/gallery_files/site/321/19990/20242.pdf)
lists both names. It preserves the cellar spelling, never guesses among multiple
candidates, and keeps an explicitly supplied place. Twenty-five rollback-only
assertions cover scope, ambiguity, aliases and fallback priority. No canonical
climat is created by this change; the missing shared climat identities and
their source review remain work to do. On a restored copy, a rolled-back
simulation with two hypothetical canonical identities recognized four
Meursault Charmes and six Meursault Perrières cards; this is not a date match
or a live identity creation. CI passed at `85def9c`, and the migration was
applied after a fresh backup and restored-copy rehearsal; postflight showed no
pending migrations. The temporary protected backup is
`/private/tmp/cellarmanager-gate4-climat-resolve.iRzcSy` (0700/0600), schema
SHA-256 `048b4b2a516cc7dc13980d91807adb5465ef90c57113b623f6713496e6cc6d26`,
data SHA-256 `3eb8b0fff8638c6cbb524a7c1f8f94e52503f936eb261537c90dbc836aeaea39`.
The backup is temporary, not a durable managed backup. Creating reviewed
canonical climates through the curator interface remains the next step.

**Curator climat creation (in progress):** The proposed profile-admin panel
lets an authorized curator select an appellation, inspect its existing
climates, and create a checked list with a source and recorded rationale.
Creation is atomic, rejects duplicate identities under the same appellation,
and creates no dates or cellar links; identical names under different
appellations stay separate. Fifteen database assertions and fourteen focused
web tests passed. On an isolated restored copy, the 19 Meursault climat names
in the supplied profile were created in a rollback-only rehearsal against the
[official appellation list](https://www.vins-bourgogne.fr/nos-vins-nos-terroirs/la-bourgogne-et-ses-appellations/gallery_files/site/321/19990/20242.pdf).
The Premier Cru group then became technically ready and eleven cellar cards
matched three climates; this did not stage any dates or create live identities.
CI passed at `4a7192a`; the migration was repeated on a fresh restored copy
and applied, with no remaining migrations in postflight. The temporary
protected backup is `/private/tmp/cellarmanager-gate4-climat-create.48YEda`
(0700/0600), schema SHA-256
`ed5939f0fce45b624c2405a9368480cdc30383e00bc0abeb261b847607f8583f`,
data SHA-256
`53c3e5fed924eebf0ac5624099aa4a219d55f5ffa9ac151151bda71ba57c3288`.
It predates the subsequent identity creation and is not a durable managed
backup. Through the authenticated curator interface, the 19 official
Meursault Premier Cru names were then added under Meursault with the source
and rationale recorded. No dates, household wine records or publication were
changed by that action; the profile's broad 2022 Premier Cru estimate still
requires review against the distinction between optimum and drinking horizon.
For example, the supplied Bouzereau Perrières 2022 producer profile proposes
2026 / 2030–2039. Its [named retailer source](https://www.lecarredesvins.com/16598-domaine-michel-bouzereau-et-fils-meursault-perrieres-1er-cru-2022-6627200.html)
distinguishes tasting from 2026, optimum 2028–2038 and a later drinking
horizon; the [producer's general page](https://michelbouzereauetfils.com/meursault-perrieres-1er-cru/)
gives 12–15 years rather than the three specific years. The producer-profile
dates are an editorial proposal, not producer-published milestones. By contrast,
the broad Meursault Premier Cru 2022 profile proposes 2026 / 2031–2043 across
19 climates. Sources vary by wine and some describe 2040+ as a drinking
horizon rather than the end of optimum. Do not assert that the broad range is
the producer's own recommendation or approve it solely from that horizon.
The exact Bouzereau Perrières 2022 identity and its 2026 / 2030–2039
editorial estimate were subsequently reviewed and staged in draft 2 through
the curator interface, without linking or changing a household wine and
without publication. A live read-only coverage check still found 27 of 804
cards matched, not 28: the local `Perrières` / `Meursault 1C` spelling did
not match the reviewed full name `Meursault Premier Cru Perrières`.

**Classified release short names (deployed):** The correction
matches a reviewed full Premier Cru name to its short cellar spelling only
when the cellar also says Premier Cru/1C and the already-confirmed producer,
appellation, colour, vintage and bottle format agree. It does not write a
household mapping, collapse Grand Cru into Premier Cru, or choose between
multiple releases. Forty-three isolated identity-batch assertions passed;
CI passed at `6763868`. The correction was applied after a fresh protected
backup and successful restored-copy test of the actual Bouzereau 2022 card;
postflight showed no pending migrations. The temporary backup is
`/private/tmp/cellarmanager-gate4-release-names.XK4nTb` (0700/0600), schema
SHA-256 `d98c2a7cbf3cfefdadd3d41b86df184c6e6052f5fc5103f0167fa7eebe2bd912`,
data SHA-256 `b049e3e533ddfe164b6430ca6ab3c11a6d14d20e45251a8df79568bb30fa56a0`.
The linked read-only matcher now resolves Bouzereau Perrières 2022 to its
specific unpublished window. This backup predates the subsequent Tessons
staging and is temporary, not a durable managed backup.

The supplied Bouzereau Les Tessons 2022 (2025 / 2027–2033) and 2023
(2026 / 2028–2034) estimates were also staged through the curator interface
after checking the [2022](https://www.lecarredesvins.com/16593-domaine-michel-bouzereau-et-fils-meursault-les-tessons-2022-6626900.html)
and [2023](https://www.lecarredesvins.com/18237-domaine-michel-bouzereau-et-fils-meursault-les-tessons-2023-7000800.html)
wine-specific sources. Both sources give the same first-tasting years and
optimum bounds one year earlier than the profile; this difference was recorded
in the review rationale. A live read-only check confirms both cellar cards
resolve to their own draft release windows. No shared version is published.

The Bouzereau Genevrières 2022 identity and profile estimate
(2026 / 2029–2037) were staged through the curator interface as an editorial
estimate. The [specific 75 cl retailer page](https://www.lecarredesvins.com/16594-domaine-michel-bouzereau-et-fils-meursault-genevrieres-1er-cru-2022-6627000.html)
gives 2026 / 2027–2036 and a separate 2038+ drinking horizon; the review
records the difference rather than attributing the selected optimum to that
source. The [producer](https://michelbouzereauetfils.com/meursault-genevrieres-1er-cru/)
gives general ageing guidance, not these vintage-specific milestones. The
entry remains in the unpublished draft.

Six Mas Jullien Autour de Jonquières releases (2014, 2015, 2016, 2018,
2020 and 2021; 750 ml) were created and staged after checking the named
vintage-specific retailer pages. The profile's three-date estimates and the
retailer optimum differ by zero to two years at each optimum boundary; the
curator rationale records the actual source values rather than presenting the
profile estimates as quotations. All six match cellar cards in a linked
read-only preview; they are not published.

Three additional Mas Jullien releases were reviewed and staged: Carlan 2022
(2024 / 2026–2035), La Brune 2022 (2027 / 2031–2039), and Lous Rougeos 2018
(2022 / 2026–2034). Their review records distinguish those profile estimates
from the respective wine-specific retailer optima of 2025–2035, 2032–2037,
and 2025–2033. The linked preview confirms three further cellar-card matches.
Autour de Jonquières 2022 (2025 / 2029–2040) was subsequently staged after
comparison with [Les Passionnés du Vin](https://www.lespassionnesduvin.com/mas-jullien-coteaux-du-languedoc-rouge-autour-de-jonquieres-2022.html)
and [Le Carré des Vins](https://www.lecarredesvins.com/18381-mas-jullien-autour-de-jonquieres-2022-7180500.html);
the different retailer estimates and the profile's editorial nature are
recorded. One additional cellar card matches the exact release.

**Coverage research:** Several supplied latest producer profiles omit vintages
found in older profile versions. For example Chagnoleau À la Côte 2019 appears
in version 1.2.0 but not 11.0.0. The older estimate must not silently override
the later audited dataset: assess its source and vintage-specific evidence
before bringing it forward. A read-only comparison found 345 older proposal
rows across 21 producer profiles without an exact newer counterpart when
compared by normalized cuvée name, colour, vintage and format. This is an
investigation queue, not 345 verified losses or publishable windows: renamed
cuvees and changed identities can also account for differences. Prioritize
rows relevant to the actual cellar and independently recheck them. Likewise
the proposed generic Pouilly-Fuissé 2021
window ends in 2035, while [Hachette](https://www.hachette-vins.com/guide-vins/les-vins/dom-carrette-2021-2024/202465241/)
recommends 2024–2028 for an actual Carrette 2021; the latter is a drinking
range, not necessarily an optimum, but this material discrepancy needs review
before using one geographic fallback across all such wines.

As the first individually checked older-only example, Chagnoleau Clos
Saint-Pancras 2021 (2023 / 2025–2031) was staged from profile 1.2.0 after
checking the exact 75 cl identity and the [retailer drinking guidance](https://laroutedesblancs.com/module/mwslrdb/lrdbpdf?id_product=4906).
The retailer recommends drinking through 2029, two years earlier than the
profile's estimated optimum end; this is recorded, and neither its range nor
the three milestones are attributed to the producer. A linked read-only check
confirms the corresponding cellar card matches this unpublished release.

**Regional appellation identities:** The reference had the regions Bourgogne,
Beaujolais and Languedoc but not the homonymous official appellations. All
three appellation identities were created under their corresponding regions
through the curator interface, with INAO references; no dates or cellar wines
were modified. Linked read-only checks show the three exact cellar labels now
resolve for 49 cards (43 with a resolved producer, six still lacking one).
An identity match alone is not a drinking window or evidence of publication.
After those identities were added, the Bourgogne regional import exposed a
name-resolution bug: its explicit region member was treated as ambiguous with
the homonymous appellation. The `20261106230000` migration uses the
profile's existing anchored place when a member repeats its name, while still
quarantining other ambiguous descendants. Reproduced on a restored copy;
six focused tests and 47 existing profile exchange tests pass. CI passed, a
protected schema/data backup was restored and the migration rehearsed, then
the single migration was applied to the linked project. Both actual Bourgogne
categories now preview as ready. It changed no wine or window.

**Narrow regional fallback and classification:** Four broad Bourgogne 2021/22
regional estimates were simulated in a rolled-back transaction on the restored
copy. They would match 51 extra cards, but inspection revealed that at least
one known Premier Cru, Louis Boillot Les Pruliers 2021, lacked its classification
in the local name and would receive a generic region estimate. No broad regional
fallback was staged. Instead, the curator prepared the supplied editorial white
2021 (`2022 / 2025–2029`) and 2022 (`2023 / 2026–2030`) estimates in a regional
group explicitly limited to the Bourgogne appellation. The group's definition,
membership and both rows were reviewed, with context links and no claim that
the sources published those dates. They remain unpublished.

The `20261107000000` migration also honours Premier/Grand Cru in the
wine's separate classification field when guarding generic fallback. It does
not infer an unmarked cru; canonical classification of known climates still
requires a scalable reviewed-identity solution. Twenty-nine SQL assertions
passed on a fresh protected restore; CI passed and the single migration was
applied to the linked project. A read-only check found 804 unmerged wine cards,
197 flagged for cru protection, including four with the explicit field. The
place-creation form no longer imposes hidden validation
on its parent fallback form; its own create button retains validation, covered
by a focused UI test.

The seven matched regional cards are not all verified identities: one is
locally labelled `Clavelier / Aligoté / Bourgogne / 2022`, whereas the
[producer's cuvée page](https://bruno-clavelier.com/fr/cuvees.php?id=13)
identifies Bourgogne Aligoté, a different appellation. The cellar entry has not
been changed. The draft comparison currently cannot detect that discrepancy;
resolve or explicitly exclude the mismatch before publication, and do not count
that row as a validated appellation match. A separate older `À la Côte 2019`
profile proposal was inspected but not staged: it describes its milestones
as extrapolated from other vintages, not as independently sourced dates.
The exact 75 cl Pastoral 2021 and 2022 identities were then curator-reviewed
and created. Pastoral 2022 was staged from the older supplied profile at
`2025 / 2029–2036`; its review records both Vinous's broader reported drinking
window and Viniou's shorter optimum estimate, without attributing the three
dates to the producer. The linked matcher confirms the corresponding 2022 card
is an exact-release draft match. The 2021 dates remain unstaged after a material
source disagreement.

**Reviewed profile aliases (12 November):** The four Daumas Gassac Rouge
2011, 2012, 2013 and 2015 identities were checked against producer vintage
records, with 750 ml cross-checked, and their supplied editorial estimates
were approved into draft 2. Their precise dates are not claimed as published
by the producer. The 2008 label remains unresolved because the producer's
historical appellation differs from the later IGP; it was not included.
The identity reader was not using explicit cuvée aliases from reviewed JSON
profiles. Migration `20261107010000` adds those exact aliases while retaining
producer, appellation, colour, vintage, format and uniqueness checks. Profiles
with name histories are excluded from this automatic alias step. A protected
fresh backup was restored and the migration rehearsed; 46 identity assertions
and all PR CI checks passed. The migration was then applied to the linked
project. Postflight: 810 wines, 27 reviewed anchors, zero published versions,
no pending migrations, and the four Daumas cellar cards resolve to their
reviewed releases without changing local names. On the restored copy, draft 2
matches **54 of 804 non-merged cards**: 22 exact releases, 25 appellation and
7 region. These are potential draft matches, not live coverage; the known
Aligoté conflict above is included and must be resolved before publication.

**Langoureau follow-up (12 November):** After checking producer, cuvée,
classification, vintage and 75 cl against named sources, the curator created
shared identities for Le Champlot 2017, La Garenne 2021 and En Rémilly 2019 and
2022. All four local cards resolve without renaming. Their profile estimates
were staged in draft 2, which now holds 34 windows. The review explicitly
records the Hachette 2020–2024 recommendation for Champlot and the difference
between Vinous's 2026–2038 overall drinking window and Viniou's 2028–2033
optimum for En Rémilly 2022; the three milestones remain editorial estimates.
A subsequent read-only linked measurement finds **58 of 804** non-merged
cards matching draft 2: 26 release, 25 appellation, 7 region. This is not
live advice or a completed quality review; the previously identified Aligoté
conflict remains in the seven regional matches.

The next reviewed Langoureau batch added identities for La Garenne and Les
Chalumaux 2019 and 2022, all 75 cl Puligny Premier Cru. The supplied editorial
windows for La Garenne 2019 and Les Chalumaux 2019/2022 were staged, with
Viniou's estimates explicitly identified as algorithmic rather than source
facts. La Garenne 2022 was not staged: its proposed end of optimum (2039)
differs materially from a retailer's overall 2026–2032 drinking window, so
the difference must be reviewed without assuming the two concepts are equal.
Draft 2 now has 37 windows. A linked read-only measurement finds **61/804**
non-merged cards matched (29 exact release, 25 appellation, 7 region); these
are still draft matches, including the known unresolved Aligoté discrepancy.

**Saint-Aubin classification preparation:** The curator added the 30 named
Premier Cru climates to the shared geography using the
[official appellation specification](https://www.bourgogne-wines.com/our-wines-our-terroir/bourgogne-and-its-appellations/gallery_files/site/321/19990/20261.pdf).
This created no date and changed no cellar entry. The final climate named
`Village` was added only after a rolled-back restored-copy test confirmed that
an ordinary village wine does not identify that Premier Cru; the same check
is now a permanent database regression test. The complete 30-member profile
group now previews as technically ready, but its generic 2017 window was not staged: its
optimum ending in 2036 is much later than Hachette's 2020–2024 drinking
recommendation for Langoureau Champlot 2017. These are not identical claims,
and the specific producer row has priority, but the magnitude warrants review
before applying the generic group to other producers. No live window has been
published or enabled.

**Saint-Aubin 2018 and producer precedence (13 November):** The 2018 white
Premier Cru fallback (`2020 / 2023–2034`) alone was added to the unpublished
draft, restricted to the 30 officially documented climates; it is explicitly
an editorial estimate, not a claim that the appellation published the three
milestones. The curator separately reviewed Bas de Vermarain 2018 using its
existing LWIN identity and Sur Gamay 2019 and staged their producer-specific
estimates (`2021 / 2024–2029` and `2022 / 2025–2031` respectively). Their
review notes record Hachette's different drinking recommendations rather than
attributing the estimates to it. A linked read-only postflight verified that
Bas de Vermarain selects the exact release while En Rémilly 2018 uses the
appellation fallback. Draft 2 now has **40 windows** and matches **64/804**
non-merged cards (31 release, 26 appellation, 7 region); this is not live
coverage, and the previously identified Aligoté discrepancy remains.

**Reviewed producer aliases for climates (13 November, applied):** A
migration allows a classified wine's climat to be resolved through explicit
aliases on the same reviewed producer cuvée, even when the household vintage
has no exact producer-release entry. This addresses `Champlot` versus the
official `Les Champlots` without changing local names, creating global aliases,
or inventing a release or date. It requires the reviewed producer, matching
appellation and colour, explicit cru status, a unique product and climat, and
no recorded cuvée name history. The isolated copy passed 53 profile-identity
and 31 Premier Cru assertions, including ambiguity and historical-name guards.
The migration was applied after green CI and a fresh protected backup and
restored-copy rehearsal. Linked postflight identified all six Langoureau
Champlot cards with Saint-Aubin Les Champlots: the 2017 exact producer window
remains first, 2018 uses the Saint-Aubin fallback, and the four other vintages
remain unmatched because no applicable window has been staged. The restored
copy now matches **65/804** cards (31 release, 27 appellation, 7 region),
including the known Aligoté discrepancy. Live totals remain 810 wines, 37
reviewed anchors, zero published versions and zero pending migrations.

**Puligny classified-appellation hierarchy (13 November, applied):**
The legacy shared identities for `Puligny-Montrachet` and
`Puligny-Montrachet Premier Cru` were siblings, although the submitted profile
and the [appellation specification](https://www.bourgogne-wines.com/wine-and-terroir/bourgogne-and-its-appellations/gallery_files/site/321/19990/20255.pdf)
place its 17 Premier Cru climates under Puligny. The proposed migration retains
both existing IDs and recognises the classified identity as belonging to the
base appellation, whether legacy geography stores it as a sibling or a child.
It enables a reviewed group anchored at the base to match its named climate. It
does not assign a broad village window, create dates, publish a reference or
modify cellar wines. It also rejects conflicting Grand Cru labels and keeps
exact-release priority, and does not change legacy geography or old-model
ancestry. After a protected fresh linked backup, restored-copy rehearsal and
green CI, the migration was applied. The copy passed 40 Premier Cru and 53
profile-identity assertions. The curator interface then created the 17
official Puligny climates, with their source, without changing wines or dates;
the supplied Puligny profile now finds all 17 and reports its three groups as
ready for review. No Puligny appellation window has been staged. The cellar
wine `Carillon · Referts · 2022` was explicitly matched in the app to the
existing LWIN7 1195121 after checking its already-linked Jacques Carillon
producer, appellation, cuvée, colour and 75 cl format. This records an identity
link, but does not rename the wine or change stock. The curator then reused
that shared product and 2022 release rather than creating duplicates, and
staged the supplied specific 2026 / 2030–2039 editorial estimate in draft 2.
[Le Carré des Vins](https://www.lecarredesvins.com/17119-domaine-jacques-carillon-puligny-montrachet-1er-cru-les-referts-2021-6653400.html)
reports an optimum 2028–2037 and [Farr Vintners](https://farrvintners.com/wine.php?wine=111524)
reports a general 2026–2045 drinking range; neither publishes this exact
three-date synthesis. The general 2022 Premier Cru estimate ends in 2044 and
differs by five years from the specific estimate; keep this discrepancy visible
during review. Draft 2 contains 41 windows and is not published.

**Partially identified wine-card fix (13 November, PR only):** The real
Carillon card exposed `Invalid maturity response: product name` when its
producer was resolved but its product was still unknown. The frontend now
accepts the database's nullable product name and offers a producer/appellation
rule, not a product-specific rule, until a product is identified. Targeted
parsing and UI tests and the web build passed. This frontend change is not yet
merged into the official app.

**Curator LWIN reuse from profiles (22 November, migration deployed):** The
Carillon case showed that the profile workflow searched only materialised
products, even when the same wine was already present in the imported LWIN
catalogue. A new curator-only search and reuse action works directly from a
profile, without linking a cellar wine, approving dates, or publishing. It
checks the selected shared producer, exact cuvée name or safe reviewed alias,
colour, known appellation and classification; historical aliases are excluded.
An existing matching product must be reconciled instead of duplicated. The
decision is audited and LWIN identifiers remain unique. Tests on a private
copy include the real Carillon LWIN identity and 68 database assertions;
targeted web tests and the build passed. PR #231 CI passed at `dc9f5f2`.
After a fresh protected linked schema/data backup restored to an isolated
local database, the migration applied and all 68 transactional assertions
passed again. Linked preflight contained only
`20261107040000_gate4_curator_profile_lwin.sql`; it was applied and postflight
showed no pending migrations, roles or seeds. This changes no cellar wine,
drinking dates or publication. The preview opened but required sign-in, so a
signed-in end-to-end verification remains open; no such test is claimed.
This path is a general app feature, not a cellar-specific mapping.

**Execution status (the contract defines each exit test):**

**Hard PR budget:** [PR #227](https://github.com/alexv3429/cellarmanager/pull/227)
is **slot 1/6, Gate 0**. Gates 1–5 have one PR each, slots 2/6–6/6. This
counts #227; it does not permit six additional PRs. Fixes go into the open
gate PR or the next planned gate PR after merge. Gate 5 must include actual
deployment and postflight verification; merging its PR is not enough. If the
remaining work cannot be delivered safely within these slots, stop and ask
the owner before changing scope or opening another PR. Record slot and gate
in every PR description.

| Gate | Status now | Next concrete action |
| --- | --- | --- |
| 0. Lock product contract | Verified by owner on 29 October 2026; #227 merged and nine migrations safely deployed | Preserve the agreed contract and acceptance cases. |
| 1. Core selection and private preferences | #228 merged; linked migration applied; owner tested create/select/remove; cross-member offset has automated but not manual coverage | Preserve precedence and private-rule behavior through later gates. |
| 2. User and curator workflows | #229 merged; CI green; single migration backed up, rehearsed, linked-deployed and checked; no reference published | Preserve workflow; publication and second-cellar effects remain to be verified with an approved real draft and an explicit release decision. |
| 3. Complete profile exchange | #230 merged in slot 4/6; full CI green, linked migrations backed up/rehearsed/applied; signed-in owner import/preview/export checked; one Burgaud file saved privately and candidates added to Proposals, nothing published live | Preserve full-profile exchange and audited in-app curator path. |
| 4. Validate generic shared profiles | **Implementation and local verification complete; final PR CI and owner merge pending**, #231 in slot 5/6. See the 29 November closure evidence above. | Confirm hosted checks on the final commit. Real-profile curation and cellar naming are not acceptance criteria. |
| 5. Release and verify | Not started | Rehearse and deploy authorized pending schema/code, then verify official app/mobile with safely scoped synthetic publication, cross-household selection, private choices, permissions, rollback and emergency disablement. No real-profile coverage threshold applies; legacy cutover is a separate owner decision. |

**Merge/deployment rule:** Do not describe #227 as feature-complete or ask the
owner to deploy its migrations as the end state. Update this record whenever
implementation changes a gate. Before each merge/test request, state the exact
behavior available, the missing behavior, data/migration effects, a test path
and expected result, and any decision required. No passing test or bulk import
silently approves unverified dates.

## Historical status at 28 October 2026

The older gate numbers in this historical section belong to superseded
rollout plans. They are **not** the six current contract gates or extra PR
slots; the current gate board and PR budget above govern work from #227 onward.

**Current implementation slice (merged and database-deployed, not released):** PR #222 lets
a cellar owner submit a three-date suggestion for a confirmed exact release
and bottle size from its wine card, and see its review status. An authorized
reviewer can inspect it in the review queue. Merged PR #223 adds a
reviewer action that copies a selected unpublished reference version, carries
forward its rows, groups, memberships and evidence links, and stages one
reviewed exact-release suggestion in the copy. The review list now names the
exact producer, cuvée, vintage, colour and bottle size for release rows. The old version, owner
comparisons, and all cellar advice remain unchanged. It neither copies old
approvals nor treats submitted URLs as reviewed evidence; the new draft must
link its own verified sources, pass preflight, receive fresh curator review,
and follow separate publication/owner-choice gates. All three migrations in
this slice were applied to the linked project on 28 October after a protected
backup and successful restored-clone rehearsal. No suggestion or new draft was
created during deployment, and publication and rollouts remain off. It advances Gate 4 but does not
complete it. **Merged PR #225 is not yet database-deployed**. It gives an authorized
reviewer an in-app correction action for an unpublished exact-release row:
change its three dates and rationale, or link/remove an **existing** reviewed,
reusable exact-release maturity-window source. Changes are audited and stale
the prior row approval and whole-cellar comparison; they do not publish dates.
The **current proposed slice, not deployed**, lets a curator register an exact
source page as pending, then explicitly check its three dates and documented
display/reuse rights. Approval creates a pointer-only reviewed evidence record;
the curator must still link it to the draft and review the changed window.
It does **not** turn an owner-submitted URL into proof, nor support a general
ageing description or multi-source research synthesis as direct evidence for
three exact years. Owner-authored synthesis with explicit sharing permission
needs its own reviewed evidence path. Safe supersession, a paginated maintenance
queue, and the mobile interface redesign also remain. The first-100-candidate workspace is only a
bounded intake view, not a complete paginated maintenance queue.

**Pre-release interface gate:** the owner finds the current drinking-window
interface messy. Once the underlying contribution, correction and versioning
pieces are in place, redesign the owner and curator journeys before enabling
the feature for general use. A clear path from suggestion through review,
correction, publication, comparison and local choice must be demonstrated on
mobile; a working backend or a merged PR alone is insufficient.

**Not released.** The merged work through PR #215 provides the database
foundation, candidate staging, draft diagnostics, review decisions, shadow
comparison, publication/opt-in mechanisms, a curator review screen, and the
owner's private ageing-group choice. On the **linked project**, the old Burgaud
2022 Côte du Py / James regional row is now **withdrawn** and cannot be
approved or published. PR #215's migration has staged one exact Côte du Py
2022 / 750 ml **draft** at 2025 / 2028–2040; its curator review is now
approved, but it is not published or active.
With the owner's explicit authorization, the initial **19 migrations** were
applied to the linked `cellarmanager-v02-dev` project after a fresh backup,
restore, and live
preflight. PR #215's separately authorized migration was then applied on
26 October after another protected backup and successful restored-snapshot
rehearsal. The linked ledger now has **0 pending migrations**. The last recorded
deployed Worker version mapped to merged commit
`c2900d0ca845a60ebcb47c8937d206b6b702d517`; a fresh build-hash check
has not been recorded for PR #215, whose SQL is backward-compatible with the
deployed client. The global switch and all household rollouts remain off. The
signed-in owner confirmed one pilot identity, which recalculated that wine's
existing-model dates. An earlier private 802-wine comparison against the now
withdrawn regional draft is **stale**; it cannot approve version 2. Three
unrelated existing advice payloads matched the prior pre-migration snapshot.
The owner inspected the clarified comparison and model-card provenance. The
official app's three-date editor and draft-only local group selector were
opened but not saved. Mobile, manual edit/clear, stale-report, emergency-off,
and owner acceptance are not complete. The confirmed pilot-owner account now
has the explicitly approved curator review scope and has recorded an approval
with a reason. The official review workspace shows zero pending items. The
first 27 October private comparison of version 2 covered 802 active pilot wines:
one proposed date change, two preserved manual windows, five conflicting
local identities, 84 missing keys, and 710 unmatched wines. A zero-issue
preflight was recorded against the same draft hash. After the owner corrected
those five wine cards, a fresh owner-visible comparison found **zero**
identity conflicts: one proposed date change, two preserved manual windows,
84 missing keys, and 715 unmatched wines. The older reports remain immutable
history, not current work or five wines to approve. Nothing has been published
or enabled.
PR #219 adds an owner-only button to record a fresh private comparison of an
already owner-bound, unpublished draft. On 27 October, its **single** migration
`20261027100000_owner_draft_shadow_refresh.sql` was applied to linked
`cellarmanager-v02-dev` after a fresh protected schema/data backup, successful
restore and migration rehearsal on an isolated local database, and a CLI dry
run naming only that migration. A post-deployment dry run shows zero pending
migrations, and the live schema export confirms the authenticated-only refresh
grant while the report recorder stays service-only. The rehearsal preserved
810 wines, four households, six auth users, zero publications, and zero enabled
runtime switches or household rollouts. See the
[deployment record](drinking-window-gate2-deployment.md).
PR #220's unchanged-refresh migration is now live, and the owner confirmed
that a saved whole-cellar decision survives refresh. The owner then approved
the current 802-wine comparison in the preview. A fresh read-only live audit
found one current, owner-approved, non-manual pilot match, zero publication
issues, and a matching zero-issue preflight. No reference has yet been
published or enabled; the pilot publication remains a separate decision.
The newly supplied 23-profile research bundle passes technical validation
but its 670 proposed windows remain unapproved; see the
[intake record](drinking-window-producer-bundle-intake-2026-10-27.md). The
workbook audit has 226 two-date pairs but no complete three-date
shared rows. The existing model and personal timing controls remain in use.
See the [Gate 2 deployment record](drinking-window-gate2-deployment.md).

On 25 October, the owner supplied a [Burgaud producer research
package](producer-research-format.md). It has 14 cuvée profiles, 26 vintage
effects, 53 exact cuvée/vintage calibrations, and 150 proposed windows. It is
research-only: every proposal says `DO_NOT_PUBLISH`, and the 64 release-review
candidates still have no canonical identity, curator, rights, or publication
approval. Its James and Côte du Py 2022 estimates conflicted with the original
regional pilot row, which is now withdrawn. **Gate 3 remains blocked; do not
reuse that broad row.** Validate and review the producer format, then decide the two
release-specific alternatives before any publication.

PR #212 supersedes only the first package's **exchange contract and local
validator**, not a shared reference or curator decision. The proposed 1.1
contract requires an explicit bottle size for each exact release and external
observation, and source/basis labels for pairing hypotheses. Its copyable
template contains placeholders, not Burgaud or other producer evidence. The
revised Burgaud research remains outside the repository and unapproved; even
a valid file cannot create a release, approve dates, or change advice. Gate 3
still needs separate James and Côte du Py identity, date, evidence-fit, rights,
and curator decisions. Gates 1–2 remain In progress; no release gate is
accepted by this schema change.

PR #213 makes validation enforce that full exchange
schema and emits a read-only review packet for **each explicitly evidenced
release and bottle size**. It separates release-existence sources from
date-proposal sources and does not silently reuse 1500 ml observations for
750 ml proposals. This closes a format-validation gap for incoming producer
files; it does **not** stage Burgaud data, grant curator access, approve dates,
publish a version, or complete any gate. Incoming producer files can follow
the same validation path without becoming effective advice automatically.

The owner has now supplied four private v1.1 producer files. Clavelier (18
exact release proposals), Barthod (17), and revised Burgaud dataset 1.0.3 (15) pass the new local
validator. Boillot has 22 proposals but fails on five repeated uses of one
source ID in its Épenotes structure/pairing entries; de-duplicating those
pointers **in memory only** passes validation. Preserve the submitted file and
record any mechanical correction in a separate private review copy before
staging; do not silently edit the evidence. All 72 proposed release windows are
still marked unapproved and all 144 source records have rights unreviewed.
Burgaud proposes James 2022 at 2026 / 2030–2038, versus the withdrawn
regional draft's 2025 / 2028–2035. The revised file adds an exact Côte du Py
2022 / 750 ml proposal of 2025 / 2028–2040, leaving the former 14 Burgaud
proposals unchanged. This closes the *research-file coverage* gap, not the
evidence or approval gap: the 2040 probable optimum end is inferred from a
general Vinous drinking range and conflicts with another retailer's
“drink before 2031” guidance; the reproduced Decanter description may be
misattributed. The proposal itself marks confidence low and is not approved.
Do not reactivate the regional draft or activate the replacement merely
because it validates. The next review must resolve these release-specific
dates, source fit, rights, and identities;
none of the four files is active shared advice.

Eight more owner-supplied v1.1 producer files were received on 25 October:
Cazeneuve (42 exact proposals), Clos Marie (31), Chagnoleau (42), Jacques
Carillon (24), Castagnier (22), Jobard-Morey (32), Mas Jullien (35), and
Michel Bouzereau (39). **All eight pass local schema and cross-reference
validation**: 120 cuvée records, 267 exact cuvée/vintage/format proposals,
and 377 source pointers in this batch. Every proposal remains explicitly
`candidate_not_approved` and the validator reports zero publishable rows.
The files also declare 80 source discrepancies and 82 research gaps; passing
the format check is not a source, rights, canonical-identity, or three-date
approval. The packages remain private and outside the repository, and none
has been imported into the linked database or made effective advice. The
previous Boillot pointer error is still separate and unresolved.

Merged PR #215 added an **inert migration**, now applied to the linked project:
version 1 became `withdrawn` without deleting its evidence, reviews, or private-choice
references; version 2 has one exact Côte du Py 2022 / 750 ml draft row with
the owner's provisional **2025 / 2028–2040** dates. James is not staged.
Draft and active matchers enforce format, while the older unqualified preview
cannot match a format-specific row. A rollback-only local test found zero
shape, eligibility, or evidence-fit issues for version 2 and **one missing
curator approval**. This is a staged candidate, not published advice. The
linked database now has version 2 as a draft, but no wine advice, publication,
runtime switch, or household rollout was activated. A protected backup
restored to a disposable local database; the migration succeeded there before
live application. Live checks found 810 wines, 4 households, 6 auth users,
0 publications, 0 enabled switches, 0 enabled rollouts, 0 draft/eligibility/
evidence-fit issues, and 1 missing curator approval. After the owner identified
their signed-in pilot-owner account, an operator used the audited eligibility
function to add only its `drinking-window` review scope. No review decision
had been recorded at the time of that deployment check. The owner has since
approved the exact draft in the curator role and accepted a current
whole-cellar comparison as the pilot cellar owner. Gates 1–2 remain In
progress. The database preflight for Gate 3 is green, but Gate 3 is not
accepted: the remaining owner-facing checks, separate publication authority,
and live postflight evidence are still required.

Statuses below mean **Not started**, **In progress**, **Blocked**, or
**Accepted**. A step becomes Accepted only when its named evidence is recorded
here, not when its PR merges. Dates are not delivery promises.

| Gate | Status | Immediate outcome |
| --- | --- | --- |
| 0. Reconcile deployment state | Accepted | All 19 migrations replayed on a private clone; the fresh backup, restore, live preflight, and deployment record complete the just-in-time checks. |
| 1. Close owner-facing behavior | In progress | Three-date editing, comparison, identity review, and private group choice are merged. The official card, editor, and draft selector were inspected read-only; mobile, actual edit/clear, stale-report, emergency-off, and owner acceptance remain. |
| 2. Deploy database capabilities | In progress | The authorized 19-migration batch, PR #215 replacement, PRs #219–#220 owner-refresh migrations, and PRs #222–#223 owner-suggestion/draft-staging migrations are live. The #222–#223 batch followed a completed protected backup and restored-clone rehearsal; see the [deployment record](drinking-window-gate2-deployment.md). Three existing advice payloads matched the prior batch snapshot; one owner-confirmed pilot link recalculated its old-model advice. The owner tested unchanged refresh and approved the current comparison. Switch, publication, and household opt-in remain off. |
| 3. Publish one real pilot | Blocked by unfinished Gate 1–2 checks, separate publication authorization, and live postflight | One approved cellar can see a verified real window. |
| 4. Make reference maintenance routine | In progress (intake and staging live; correction merged but not deployed; source verification proposed) | Owner exact-release suggestions can enter curator review; a reviewed suggestion can be staged in an unpublished copy. PR #225 adds correction and linking of existing verified evidence. This PR proposes a pending-to-reviewed source/rights workflow for directly stated exact dates. Reviewed owner-authored synthesis, safe supersession, pagination, and separate publication still remain. |
| 5. Establish and measure initial coverage | Blocked by gate 4 | One additional high-impact reference is reviewed; gaps remain visible. |
| 6. Release and operate | Blocked by gates 3–5 | The supported feature has repeatable checks, monitoring, and rollback. |

## Gate 0 — reconcile the actual deployment (technical owner)

The [Gate 0 audit, updated 24 October](drinking-window-gate0-audit.md)
records a fresh read-only linked inventory of **19 pending migrations**,
the exact merged-commit-to-deployed-version mapping, a successful full-batch
private-clone replay, zero changed core advice responses across 782 wines
and 4 overviews, and a second clean restore. In a rolled-back transaction,
the owner-confirmed pilot wine linked to its unique canonical release and
produced one draft match. At that audit the live wine was still unlinked; the
owner later confirmed its identity in the app. The temporary export
and both scratch databases were removed. **Gate 0 technical evidence was
accepted for this batch.** The separately authorized live application and its
just-in-time checks are recorded in the
[Gate 2 deployment record](drinking-window-gate2-deployment.md).

1. Compare the deployed Worker build and linked database migration history with
   the merged repository. Record exact hashes and pending migrations here.
2. Audit all pending migrations for existing-data compatibility and access
   changes. Rehearse them on a representative **private** clone/snapshot,
   record backup and restore steps, and verify that existing advice is
   unchanged while the reference feature is off.
3. Inventory the proposed pilot wine's **real** household identity links,
   vintage, colour, existing dates, and whether the draft would actually
   match after an explicit owner link. Resolve uncertainty with the owner,
   not a fuzzy-name guess. A private-clone simulation is sufficient for this
   predeployment gate; the **live** owner link and fresh report belong to
   gates 2–3 after the review RPC exists on the target.

**Accept only with:** migration inventory, rehearsal result, backup/restore
evidence, live/merged hash comparison, and a rolled-back private-clone pilot
match report linked in this record.

**Stop if:** an existing household's advice changes before opt-in, a
migration cannot be replayed safely, or the pilot identity is uncertain.
Read-only inspection needs no production write; applying migrations is a
separate, explicitly approved action.

## Gate 1 — close owner-facing behavior (product and technical owners)

PR #203 implements action 1
without changing the existing model's four-year calculation: new personal
manual windows require three dates, while an older personal `drink by` year
remains visible and is retained unless the owner explicitly clears it. A
manual window also remains visible without a model projection. Until the
database advertises three-date support, the new client retains the existing
four-date editor and sends no null fourth year. A rollback-only run of the new
migration plus 74 maturity database assertions passed on the local database;
web lint, 829 tests, and build passed. This is **not deployed** and does not
accept Gate 1. Its migration joined the successful full-batch rehearsal.

PR #204 addressed action 3: a new owner-bound shadow report compares the
proposed three dates with the current manual window, currently selected shared
reference, or model **after that owner's personal timing adjustment**. If an
active reference has an ambiguous/conflicting identity, the baseline is shown
as unavailable, as on the cellar screen. The report hash changes when the
owner's timing changes; service-side publication replays that same owner-bound
hash. Owners cannot approve one another's reports, and a later report makes
an earlier review stale. Each request makes a fresh report. Old reports lack an
owner binding and are hidden from the new owner list; a fresh comparison is
required. The migration and 26 comparison, 24 owner-review, and 34 publication database
assertions passed in rollback-only local transactions. This remains
**not deployed or owner-walked-through** and does not accept Gate 1.

PR #205 makes the existing private canonical-identity review reachable
from an individual wine card, then refreshes maturity and match details after
an owner changes the link. A new report snapshot carries the matched
ageing-group definition and reference-row rationale together with the proposed
dates; editing that definition changes the review hash. Six new database
assertions and 84 existing shadow/comparison/publication assertions passed in
rollback-only local transactions; focused web tests and build passed. This
does **not** add a local ageing-group override or activate any shared date.

Merged PR #206 adds an owner-only, version- and scope-specific local choice of an
applicable ageing group, an explicit unclassified option, and a way to clear
the choice. The choice is fingerprinted to the confirmed wine identity,
private to its household, and has no effect on shared membership. A draft
choice does not activate shared dates; active matching and the owner comparison
use it only for an opted-in reference. The comparison hash includes the
choice revision so a reviewed report cannot be silently reused after a change.
Twenty-six new database assertions and the 84 existing
shadow/comparison/publication assertions passed in local transaction tests;
web lint, 837 tests, and build passed. This is **not deployed or accepted**.
The fresh 19-migration private-clone rehearsal has now passed Gate 0.

1. Make the private manual override use the agreed **three** milestones. Keep
   legacy four-year records readable without inventing or silently dropping a
   `drink by` date. Prove precedence: manual override > opted-in reviewed
   reference > labelled existing model > unavailable.
2. Give an owner a comprehensible way to confirm/change the wine's canonical
   identity and local ageing-group eligibility or preference where needed;
   never let that private choice silently alter the shared group definition.
   Identity review is now reachable from the wine card, a matched group's
   definition appears in the comparison, and PR #206 adds a private group
   preference. Owner review of that behavior remains required.
3. Make the whole-cellar comparison show the **dates the owner actually sees**,
   including any private model timing adjustment, as well as proposed three
   dates and their sources. Implemented in merged PR #204; verify against
   the actual pilot cellar before accepting the gate.
4. Test mobile layout, manual edit/clear, no match, ambiguous match, changed
   identity, stale comparison, and emergency-off behavior with real UI paths.

**Accept only with:** automated precedence/compatibility tests and a recorded
owner walkthrough on a representative cellar, including a before/after report
for one manual, one matched, and one unmatched wine. That walkthrough may
follow gate 2's *inert* schema deployment because the required RPCs are not
on the linked project yet.

**Stop if:** a date changes without an intelligible source or a private choice
leaks into shared data.

## Gate 2 — deploy the inert capabilities (operator + cellar owner)

The [authorized 24 October deployment and signed-in check](drinking-window-gate2-deployment.md)
completed the database batch, linked-ledger verification, switch/rollout
checks, permission checks, public app smoke, owner-confirmed pilot identity
link, private comparison, and a three-wine unchanged-advice sample. A
protected temporary backup is retained outside Git. Confirming the pilot
identity recalculated its existing-model advice, which requires explicit
owner review; mobile/edge-case walkthroughs are also open. Therefore Gate 2
is **In progress**, not Accepted.

1. Obtain explicit authorization for the **named** migration batch and target
   project after gate 0 rehearsal and automated gate 1 checks. Take a new
   protected backup and rerun preflight. Apply migrations in order, then
   deploy or verify the compatible Worker/client build. Gate 1's *live* owner
   walkthrough is completed after this inert deployment, not before it.
2. Run database and UI smoke checks against the target: current wine card,
   owner-confirmed canonical pilot link, draft review, fresh shadow report,
   access boundaries, and global emergency-off. Have the owner inspect the
   real UI before accepting gate 1; this still does not publish a window.
   Keep publication and household opt-in disabled during this check.
3. Record migration IDs, deployment hashes, smoke results, and recovery action.

**Accept only with:** target-specific execution log and a verified unchanged
existing-advice sample. **Stop and assess recovery if:** permissions broaden,
an existing wine changes advice, or the old client cannot coexist with the
new schema.
The owner approves the production write; CI passing alone does not authorize
it.

## Gate 3 — one real, consented pilot (curator + cellar owner + operator)

1. PR #215's inert migration is applied. Review the exact Burgaud Côte du Py
   2022 / 750 ml draft's three dates, identity, owner evidence, and
   uncertainty. The dates are the owner's
   estimate; third-party descriptions establish identity/relative ageing,
   **not** those exact years. Record explicit approval or disagreement for
   its single row. James remains research-only and needs separate decisions.
2. Require zero draft, eligibility, evidence-fit, review, and publication
   preflight issues. Generate a fresh **whole-cellar** comparison. Have the
   pilot owner inspect the exact changed/unmatched wines and approve it.
3. Publish the immutable version with a trusted operator, opt in only that
   consenting cellar, and verify the same three dates/source on the wine card
   and catalogue. Verify manual override wins and a non-consenting cellar is
   unchanged. Exercise the emergency switch and restore the approved state.

**Accept only with:** decision IDs, preflight/report hashes, owner approval,
publication/version ID, affected-wine screenshots or test records, and a
non-opted-in control result, recorded here. **Stop if:** no actual cellar wine
matches, any review is stale, comparison differs from the visible advice, or
the control cellar changes. Publishing the draft is **not** this PR's action.

## Gate 4 — routine shared-reference maintenance (product + curator)

1. Provide authorized curator workflows to propose/edit a draft, attach and
   assess evidence/rights, define scoped groups/memberships, review all three
   dates together, and create a superseding immutable version **without a
   code PR per wine**. A disagreement must lead to an in-app correction action
   with a fresh review, not merely a text reason; until then it blocks
   publication. Show provenance and disagreement history.
2. Provide a safe owner suggestion/correction path; proposals do not publish
   themselves. Let owners review identity matches and keep local preferences
   private. Show when a new published version is available, with fresh
   comparison before opt-in.
3. Prove two-curator disagreement, stale approval after edit, overlapping
   groups, rights rejection, and old-version stability in tests and UI review.

**Accept only with:** a non-developer curator taking a new sample from proposal
to reviewed superseding version in a test environment, without SQL editing;
access-control tests and an owner walkthrough. **Stop if:** publication can be
triggered by an unreviewed suggestion or a previous version changes in place.

## Gate 5 — reference coverage, by evidence-backed batch (curator + owner)

1. Rank gaps by actual cellar impact. Reconcile the workbook's 226 two-date
   pairs with original source cells and rights; research/author an explicit
   first-tasting year rather than deriving one at runtime. Do not import
   private manual dates into the shared library.
2. Complete canonical producer, appellation, region, colour, vintage, and
   scoped ageing-group eligibility for each proposed row. Keep Alsace and
   Beaujolais independent; do not borrow another region as a shortcut. Check
   producer/cuvée guidance before broader place guidance.
3. For the first supported release, complete **one additional high-impact
   reference row beyond the pilot**, selected from a whole-cellar gap report,
   using the routine gate 4 workflow. Record why it was prioritized and which
   actual wines it covers. Then continue in small reviewed versions. After
   each, record counts of wines with
   manual, reviewed reference, existing-model, ambiguous, and unavailable
   advice, plus unexpected changes in a whole-cellar comparison. Owners opt
   in per version, not automatically.

**Accept the initial gate only with:** the whole-cellar coverage baseline, the
ranked top ten uncovered profiles by affected bottle count, and the first
additional reviewed row through the in-app workflow. **Accept any batch only
with:** source-cell/evidence pointers, rights decision,
three explicit years, membership review, zero preflight issues, measured
coverage and comparison review. **Stop if:** a generic profile treats all
grapes/cuvées alike without reviewed eligibility, or a gap is filled by an
unlabelled guess. Broad coverage is a continuing data programme, not a claim
that every wine must be covered to release a supported first version.

## Gate 6 — supported release and ongoing operation (product + operator)

1. Redesign the owner and curator drinking-window interface before general
   deployment. Test the mobile paths for proposing dates, understanding review
   status, correcting a proposal, comparing advice, and making a private
   choice with the owner. Remove ambiguity between a local estimate, a shared
   draft, and published advice.
2. Run the acceptance set on the deployed app: opted-in and unopted-in
   households, manual override, local preference, missing/ambiguous reference,
   version supersession, mobile use, and emergency-off. Record actual results,
   not just test names.
3. Document who reviews new sources, who may publish, how an owner reports a
   wrong date, how a correction is versioned, and when the emergency switch is
   used. Monitor match/ambiguity/fallback and owner rejection rates without
   leaking cellar contents.
4. Announce the feature as available only after the pilot passes, the routine
   curation workflow works, and the owner accepts the live behavior. State
   measured coverage and limitations visibly; continue gate 5 in batches.

**Accept only with:** a signed-off release checklist, deployment/version IDs,
current coverage report, operator runbook, and recovery rehearsal. **Stop if:**
the reference cannot be disabled promptly or a new version changes an owner's
dates without fresh consent.

## Change control — required on every relevant PR

Every PR changing drinking-window behavior, reference data, migrations,
curation, tests, or policy must update **this file in the same PR**. The CI
guard checks that it was changed; reviewers check that the update is
meaningful. At minimum, each update must:

- identify the affected gate, action completed or changed, and evidence;
- revise status/risks/dependencies honestly, including any new work discovered;
- state whether live advice, permissions, or deployment state changed;
- add a dated row below with the PR number once known (or branch name until
  the PR exists). A merge is not acceptance evidence by itself.

| Date / change | Gate and decision | Evidence / remaining risk |
| --- | --- | --- |
| 2026-12-21 · PR #249 | Gate 1 integration of availability into dinner, tracking and placement. No gate closure or live change. | [Read checks](../supabase/tests/database/bottle_availability.test.sql) cover scope and maturity. [Recovery](bottle-movements.md) requires stock checkpoints, provisional identity checks, the allocation stream and a compatible reader. |
| 2026-11-12 · PR #231 profile alias matching | Gate 4 remains in progress. Four independently identified Mas de Daumas Gassac red 750 ml vintages (2011, 2012, 2013, 2015) were added as editorial estimates to unpublished draft 2, now 30 windows; the producer does not publish these three exact milestones. No window was published and no household wine was changed. | The linked migration, applied after a fresh backup, restored-copy rehearsal and green CI, lets a reviewed release be found by an exact profile alias while retaining identity and ambiguity checks. Aliases on cuvées with name history are withheld pending vintage-specific review; historical 2008 Daumas geography is not assumed to be the same as 2011–15. Forty-six identity-batch assertions passed; 4 Daumas cards now resolve to reviewed releases. The restored-copy draft matched 54/804 cards, not live coverage. The Bourgogne Aligoté conflict remains unresolved and prevents blind publication. |
| 2026-11-04 · draft PR #231 consolidated-base intake and reconciliation | Gate 4 format validation, complete old-row audit reconciliation and protected-copy coverage measurement. Optional blank descriptions are normalized for validation and import; no linked database, permission, date, publication or household state changed. | [Intake audit](drinking-window-final-producer-base-intake-2026-11-04.md): 46/46 native validation; all 345 omissions classified; 2022 Bret dates independently supported by retailer, 2024 unresolved; corrected 97/802 new textual exact candidates and 104 older-only candidates. Actual shared-profile coverage remains zero; curator evidence/identity review and appellation/region profiles remain open. |
| 2026-10-22 · PR #201 | Establish this tracked release plan and CI update guard. All delivery gates remain open. No live advice or database state changes. | Existing merged implementation and draft are described above; CI proves a plan update accompanies future relevant PRs, but cannot judge its quality. |
| 2026-10-22 · PR #202 | Gate 0 moved to In progress after read-only linked migration/status checks and static review. No live advice, permission, or database change. | [Audit](drinking-window-gate0-audit.md) records 13 pending migrations, seed conflicts to preflight, and reader compatibility risk. Private rehearsal, backup/restore, active deployment hash, and owner authorization remain open. |
| 2026-10-23 · PR #202 update | Gate 0 aggregate linked preflight completed read-only; no live advice, permission, or database change. | Reference-version count 0; checked Beaujolais/Morgon/Burgaud/Barraud identity counts 1 each; six other producer names 0 exact normalized matches. Cloudflare version 420 deployed at 20:53:20Z on 22 October, but its commit remains unverified. Private rehearsal and restore evidence remain open. |
| 2026-10-23 · PR #202 private replay | Gate 0 remains In progress; no-go for live migration. No live application advice or access policy changed, and no migration was applied. | Owner-approved protected snapshot restored locally; all 13 migrations passed; every checked wine-card and household-overview core payload stayed unchanged with feature off; a second clean restore passed. Temporary data deleted. One plausible pilot wine has no canonical release link; active Worker commit remains unverified. See [audit](drinking-window-gate0-audit.md). |
| 2026-10-23 · PR #202 owner confirmation | Gate 0 remains In progress; no live wine identity, advice, permission, or deployment state changed. | Owner confirmed the proposed Burgaud Côte du Py 2022 pilot wine's identity. Its canonical release link is still absent, so no real match is established. Active Worker commit remains unverified; Gate 1 and live-migration authorization remain open. See [audit](drinking-window-gate0-audit.md). |
| 2026-10-23 · PR #203 | Gate 1 action 1 implemented locally; Gate 1 remains In progress and Gate 0 gains one migration to rehearse. No live advice, access, identity, or deployment changed. | New manual windows have three required years only after the database confirms support; the old database keeps the current four-date editor. Existing personal fourth dates remain visible and explicitly clearable after upgrade; manual advice is visible even without a model projection. Web lint, 829 tests, and build passed; 74 maturity database assertions passed with the new migration inside a rolled-back local transaction. Gate 1 identity, comparison, and owner walkthrough remain open; Gate 0 needs a fresh private-clone rehearsal of all 14 migrations. |
| 2026-10-23 · PR #204 | Gate 1 action 3 implemented in the merged owner-bound comparison; Gate 1 remains In progress. No live advice, permission, or deployment changed. | The current baseline includes personal timing; report hashes bind the owner and invalidate stale reviews. The 26 comparison, 24 review, and 34 publication SQL assertions passed locally. The pilot cellar walkthrough and a fresh private-clone rehearsal remain open. |
| 2026-10-23 · PR #205 | Gate 1 action 2 partly implemented in the merged wine-card identity review and ageing-group rationale; Gate 1 remains In progress. No live advice, permission, or deployment changed. | Six new SQL assertions plus 84 prior regression assertions passed locally. The private group preference and owner walkthrough were still missing after this PR; the migration batch grew to 16. |
| 2026-10-23 · PR #206 | Gate 1 action 2 local choice implemented, but not accepted or deployed. No live advice, linked database, or shared membership changed. The owner-only RPC adds a private access path, not a public permission expansion. | A confirmed wine can select an applicable group, remain unclassified at one scope, or restore reviewed membership for a particular reference version. The choice changes only opted-in matching; changing identity makes it stale, and a superseded version pinned by the cellar remains editable. Twenty-six new SQL and 84 regression assertions passed locally; web lint, 837 tests, and build passed. Gate 0 now needs fresh private-clone rehearsal of 19 migrations. Mobile, real-cellar walkthrough, and deployment authorization remain open. |
| 2026-10-24 · PR #207 | Gate 0 technical evidence accepted for the current 19-migration batch. Gate 1 remains In progress; Gate 2 requires explicit authorization. No live schema, identity, advice, permission, stock, or deployment change was made by this audit. | [Fresh audit](drinking-window-gate0-audit.md): merged commit mapped to the 100%-deployed Worker version; all 19 migrations applied to a protected private clone; 782 wine and 4 overview core responses unchanged; second restore matched source counts; rolled-back owner-confirmed pilot link yielded one draft match. Temporary export and both clones deleted. Just-in-time backup/preflight, live link, owner walkthrough, and publication review remain open. |
| 2026-10-24 · PR #208 | Gate 2 inert database batch deployed with explicit owner authorization; Gate 2 remains In progress pending signed-in owner checks. Live schema, canonical seed identities, and owner-only RPC permissions changed, but the operator made no pilot link, publication, opt-in, stock operation, or manual-window edit. | [Deployment record](drinking-window-gate2-deployment.md): fresh protected backup restored successfully, live preflight matched rehearsal, all 19 files applied and 0 pending, compatible Worker hash verified, 788 wines/4 households/6 users unchanged, one draft and zero active/publications/enabled switches/rollouts. Ordinary-role privilege and public-app smoke checks passed. Existing-advice sample and owner UI walkthrough remain open; sensitive temporary backup retained for recovery. |
| 2026-10-24 · PR #209 | A signed-in owner check linked only the previously approved Burgaud Côte du Py 2022 identity and generated a private 802-wine comparison; no shared draft was approved or published, no household opted in, and the emergency switch remains off. Gate 1 and Gate 2 remain In progress. | [Follow-up record](drinking-window-gate2-deployment.md): three other pre-migration advice payloads unchanged; one changed draft proposal, four items requiring human approval. Linking triggered a fresh old-model calculation for the pilot (`2026/2029/2036` → `2026/2031/2039`), distinct from the unpublished draft (`2025/2028/2035`). This PR moves the actionable row to the top of the report and refreshes the wine card promptly; web lint (pre-existing warnings), all 840 tests, and build pass. Owner mobile/edit/choice checks and approval review remain. |
| 2026-10-24 · PR #209 review clarity update | Gate 1 remains In progress; no reference, cellar data, approval, publication, or rollout changed. | The comparison now shows current and unpublished draft as separate three-milestone panels, explains the regional rule's limited wine eligibility in French, and requests no owner decision while the four reference checks remain open. Added a French owner-report regression test; web lint (pre-existing warnings), 841 tests, and build pass. Owner mobile walkthrough and reference approvals remain open. |
| 2026-10-24 · official app check after #209 | Gates 1–2 remain In progress; no wine, reference, approval, publication, or rollout was edited. | The main-branch Cloudflare build succeeded. The browser initially held the previous PWA shell and showed misleading “awaiting your review” wording; accepting its visible update prompt loaded the merged screen. Official Catalogue now shows the unpublished 2025/2028–2035 draft apart from current model 2026/2031–2039, with four pending reference checks and no owner decision. The wine card traces current model dates to Morgon red place baseline, Beaujolais 2022 vintage, and Jean-Marc Burgaud producer style; it explicitly lacks a reviewed cuvée profile. The three-date manual editor and draft-only private group selector were opened but not saved. |
| 2026-10-24 · PR #210 | Gates 1–2 remain In progress; Gate 3 still requires curator and owner decisions. No reference, cellar data, approval, publication, switch, or rollout is changed. | The current model's provenance is explained beside the comparison with a path to its profile trace. The curator draft screen surfaces pending items first, displays all three years separately, and requires an explicit decision instead of preselecting approval. The signed-in pilot owner account has no curator review workspace; an authorized curator must review the one row, one ageing group, and two exact-release memberships. |
| 2026-10-25 · PR #211 | Gate 3 remains blocked. The owner-supplied producer package is validated as a research-only exchange format; neither the shared draft nor live advice, access, database, switch, or rollout changed. | A read-only validator emits a James-specific dossier with the date conflict and no publication permission. Six new tests and the 41-test drinking-window suite pass. James 2022 and Côte du Py 2022 each need a separate three-year decision; canonical release, source fit, rights and curator review remain open. |
| 2026-10-25 · PR #212 | Gate 3 research intake is made safer with a producer-independent 1.1 exchange schema, format-aware read-only validator, and placeholder template. Gate 3 remains Blocked; Gates 1–2 remain In progress. No live advice, permission, database, deployment, switch, or rollout changes. | The revised contract requires explicit bottle size and pairing provenance; the template passes local schema validation and the 41-test drinking-window suite. Earlier Burgaud 1.0 research needs migration before validation under 1.1, and the revised private Burgaud file is not published or committed. Source fit, rights, canonical identity, competing James/Côte du Py dates, curator decisions, and owner comparison remain open. |
| 2026-10-25 · Burgaud dataset 1.0.3 intake in PR #213 | Gate 3 remains Blocked. The new private research file validates against the 1.1 contract and adds one exact Côte du Py 2022 / 750 ml candidate; no reference, draft, cellar advice, access, database, deployment, switch, or rollout changed. | The 14 prior Burgaud candidates, including James 2022, are unchanged. Côte du Py proposes 2025 / 2028–2040 versus the unpublished regional draft's 2025 / 2028–2035, with low confidence and no approval. Its 2040 endpoint is inferred from a general drinking range, disputes “drink before 2031” guidance, and a reproduced Decanter review needs attribution checking. Source fit, rights, canonical identity, curator decision, and fresh owner comparison remain open. |
| 2026-10-25 · Burgaud source reconciliation | Gate 3 remains Blocked; the revised research is not published or staged as shared advice. | [Pilot source review](drinking-window-first-shared-draft.md) compares the exact 2022 Côte du Py release with the proposed three milestones. A 2040 drinking horizon does not establish 2040 as the optimum end; exact-release merchants offer much shorter horizons, and the reproduced Decanter terroir description conflicts with the estate's. Keep the existing regional draft unpublished. Obtain an explicit owner/editorial choice for each release, then create a release-scoped draft with reviewed evidence and a fresh curator/owner comparison. |
| 2026-10-25 · Côte du Py owner choice | Gate 3 remains Blocked; no database draft, shared advice, switch, or cellar record changed. | After review of the conflicting evidence, the owner chose **2025 / 2028–2040** for an exact Côte du Py 2022 draft. It remains an owner-authored, low-confidence estimate, not three published critic milestones. James remains a separate unapproved proposal; rights, curator decisions, and owner comparison remain open. |
| 2026-10-25 · eight-profile research intake | Gate 3 remains Blocked; no producer file, candidate, reference, cellar advice, permission, database, switch, or rollout changed. | Cazeneuve, Clos Marie, Chagnoleau, Jacques Carillon, Castagnier, Jobard-Morey, Mas Jullien, and Michel Bouzereau pass the same local v1.1 validator: 267 exact proposals and zero publishable rows. Their 80 declared discrepancies and 82 research gaps require evidence and identity review before any selective staging. |
| 2026-10-26 · PR #215 release-specific replacement | Gate 3 remains Blocked. A new, inert migration withdraws the old regional draft without deleting its history or local-choice references, and stages one exact Côte du Py 2022 / 750 ml draft at **2025 / 2028–2040**. James is not staged. No linked database, Worker, cellar advice, publication, switch, or rollout has changed. | Rollback-only local migration and 24 focused SQL assertions passed: 750 ml matches, 1500 ml and James do not; draft/eligibility/evidence-fit diagnostics return zero issues and one curator approval is still missing. A prior local group-choice regression test was also found failing at assertions 17 and 20 on the unchanged local schema, so its remaining behavior requires a clean CI run. Applying the new migration is a separate, explicit live authorization. |
| 2026-10-26 · post-merge #215 deployment | Gate 2 remains In progress; Gate 3 remains Blocked. The owner separately approved only migration `20261026100000`, which was applied to linked `cellarmanager-v02-dev` after a protected backup, successful restore, and rehearsal. The owner explicitly identified the pilot-owner account for a narrow `drinking-window` curator-scope grant. No curator verdict, owner report approval, publication, switch, rollout, inventory edit, or advice activation occurred. | Dry run named exactly one migration; the restored snapshot had 810 wines, 4 households, 6 users, one regional draft and zero publications. Rehearsal yielded v1 withdrawn and v2 exact 750 ml draft. Live ledger has 0 pending; live counts remain 810/4/6, zero publications/switches/rollouts, and v2 has zero draft/eligibility/evidence-fit issues but one `missing_current_approval`. The signed-in account now has the review scope. Protected backup is retained temporarily; see [deployment record](drinking-window-gate2-deployment.md). |
| 2026-10-26 · PR #216 curator-copy follow-up | Gate 3 remains Blocked; no date, evidence, approval, publication, switch, rollout, or cellar record changes. | After the owner found the live review confusing, the proposed client now identifies the row's exact-release scope and bottle size, renders the seeded owner estimate and its 2040 caveat in French, groups repeated links to the same source, and labels evidence-review/reuse metadata as source-record status rather than date verification. The underlying draft and the requirement to check all three dates are unchanged. Curator and cellar-owner decisions remain open. |
| 2026-10-26 · PR #216 owner walkthrough follow-up | Gate 3 remains Blocked and Gate 4 remains Not started; no draft, approval, or publication changes. | The owner found “owner” ambiguous, the authorized-reviewer role unexplained, an external GitHub source opening a blank new tab, and “correction needed” misleading because the form records only a disagreement. The proposed client now names the CellarManager cellar owner as the date proposer, explains shared-reference review permission, opens source links in the same tab with a Back instruction, and states that disagreement blocks publication but cannot edit dates. A revised draft still needs separate preparation and review. Gate 4 must provide a real in-app draft correction path; a reason field is not that path. |
| 2026-10-26 · PR #216 decision-note presentation follow-up | Gate 3 remains Blocked and Gate 4 remains Not started; no draft, approval, or publication changes. | The owner found the extra ownership disclaimer heavy and wanted the linked Markdown note readable in the app. The proposed client removes that redundant note and opens the bundled, current-branch decision record in an in-app panel with rendered headings, tables, and links. GitHub remains an optional original-document link; other external evidence links are unchanged. This improves review usability only, without treating the owner estimate as producer evidence. |
| 2026-10-26 · PR #216 one-tap review disclosure | Gate 3 remains Blocked and Gate 4 remains Not started; no draft, approval, or publication changes. | The owner reported that the draft review card needed two taps to open. The browser's native `<details>` toggle and React's controlled `open` state could cancel each other on the first tap. The proposed client prevents the native toggle and lets the controlled state handle opening and closing; a click regression test covers both directions. No review decision is made by opening the card. |
| 2026-10-26 · post-merge curator approval and review-status follow-up | The owner recorded an approval and reason for the exact Côte du Py 2022 / 750 ml draft in the official app. The live review workspace now shows zero pending items, but version 2 is still an unpublished draft. Gate 3 remains Blocked, and no publication, household opt-in, or switch-on is implied. | The official UI displayed the current approval and reason, while incorrectly leaving the empty decision form open. This follow-up makes completion explicit, closes the item after saving, and keeps the completed item readable with an intentional re-review action. A fresh owner-bound whole-cellar comparison and owner acceptance are still required before any publication decision. |
| 2026-10-27 · private version 2 comparison and preflight | Gate 3 remains Blocked. A private report (`6d75d186-8ed4-41b7-b28c-be5d91aa52c7`) and matching zero-issue preflight (`0ba42f41-71ae-4e54-816f-ecac8f98856a`) were recorded on linked `cellarmanager-v02-dev`. No stock, cellar metadata, shared draft, approval, publication, switch, or opt-in was changed. | The report hash is `6be044ea01ea5bab2f5d009b43735f7f390b7ae05343bd6aa18f7c00990f4a01`; it covers 802 active wines. Exactly one changed row is Burgaud Côte du Py 2022, current model 2026 / 2031–2039 versus draft 2025 / 2028–2040. Two manual windows are preserved; five local appellation/region identity conflicts block owner approval, with 84 missing keys and 710 unmatched wines. The owner must inspect and correct the five wine cards; a fresh report is then required. |
| 2026-10-27 · owner-visible version 2 comparison | Gate 3 remains Blocked. The preceding service-recorded report had no owner binding and therefore was correctly hidden from the owner's Catalogue. After verifying the pilot household owner and draft status, a fresh report (`268ea38e-64d5-44ce-8588-e6b7bfd49194`) was generated with that owner as the request actor. No reference was published, no household opted in, and no stock or wine record changed. | The new 802-wine report has the same content hash `6be044ea01ea5bab2f5d009b43735f7f390b7ae05343bd6aa18f7c00990f4a01` and zero draft issues. The signed-in owner Catalogue was refreshed and shows version 2 above withdrawn version 1 under “Examiner les dates de dégustation partagées.” The five local identity conflicts still block approval. Future pilot reports must be generated in the verified owner's context; an unbound service diagnostic is not an owner-review report. |
| 2026-10-27 · corrected identities and comparison presentation | Gate 3 remains Blocked. The owner corrected the five previously flagged wine cards. A rollback-only preview showed those five now return `no_match` rather than `identity_conflict`; a new owner-linked report (`686ceb2d-3a70-4189-b162-7f5371c2c13f`) was recorded. No dates, reference, publication, rollout, or stock were changed by this follow-up. | The new 802-wine report hash is `9daff2f374cfa9558d707e4a69aece2bcae70e943a8913eaa7951f970405007e`: one changed Côte du Py row, two manual windows, zero conflicts, 84 missing keys, 715 unmatched. The UI now foregrounds only the latest non-withdrawn comparison, puts old snapshots and withdrawn version 1 behind a history disclosure, labels conflict counts as local wine-card checks rather than date approvals, and reopens the review when returning from a wine card. Version 1's James/Py regional row remains withdrawn; version 2 contains only the exact Côte du Py draft. The owner has not accepted the report or enabled the reference. |
| 2026-10-27 · owner draft-comparison refresh proposal | Gate 3 remains Blocked; this is a proposed capability, **not yet deployed**. The owner can request a new whole-cellar snapshot only for an unpublished draft already reported to that same owner and household. The button is shown only with such a draft. | A new owner-scoped RPC reuses the immutable snapshot recorder and existing stale-review checks; it does not reveal other drafts, edit wines, decide, publish, or change rollout. SQL permission/ownership and web interaction tests cover refresh after a wine edit. Applying the migration to the linked project is a separate authorized step. The owner must still review the fresh Côte du Py comparison, and publication remains off. |
| 2026-10-27 · owner decision-completion follow-up (proposed) | Gate 1 remains In progress and Gate 3 remains Blocked. No reference, decision, publication, rollout, stock, or database schema is changed by this client PR. | The existing owner-scoped report response already includes the latest saved verdict and reason. The proposed client shows that saved decision instead of a blank decision form, with an explicit action to change it; a fresh comparison has no decision and still requires owner review. After the owner found the decision hidden below the long wine list, the proposed layout puts changed/conflicting wines first, then the clearly labelled **whole-comparison** decision; unchanged, manual-preserved, and unmatched wines remain accessible in a collapsed section. Automated checks cover the 802-wine case. This improves the owner walkthrough, but does not record an approval or accept a gate on the owner's behalf. |
| 2026-10-27 · owner decision wording clarification (proposed) | Gate 3 remains Blocked. This is a client-copy refinement in the same PR; no owner verdict is recorded by the code change. | The draft button now says **Accept the proposed dates for my cellar** rather than **Approve this comparison**. The adjacent explanation and saved-decision state say explicitly that clicking does nothing immediately, but if the draft is later published, this consenting cellar automatically adopts the reference dates for eligible wines. A refusal leaves this cellar unchanged. Publication remains a trusted, separate operation; the owner should accept only after reviewing the whole 802-wine comparison and its one changed Côte du Py row. |
| 2026-10-27 · unchanged-comparison refresh correction (proposed) | Gate 3 remains Blocked. The owner accepted a draft comparison in the preview, then tapped **Refresh this draft comparison**. The live wrapper always created a new report even when its content was identical, leaving the approval on an older report and reopening the decision form. This PR proposes a narrow follow-up migration and UI feedback; **the migration is not applied and no decision is copied**. | The owner-only wrapper now recomputes the whole-cellar hash and returns the latest report ID if the owner, version, draft fingerprint, issue count, wine count, and content hash are identical. A changed cellar or draft still creates a new immutable report and requires a fresh explicit decision. The screen labels saved acceptance, explains why a changed wine remains in the comparison, and distinguishes unchanged refresh from a genuinely new comparison. SQL tests cover decision preservation and invalidation. Deployment requires a separate authorized migration preflight/backup; the owner must review and accept the current fresh report once if the prior acceptance was superseded. No publication or rollout is authorized. |
| 2026-10-27 · PR #220 authorized refresh deployment | Gate 3 remains Blocked. The owner separately approved only migration `20261027110000` on linked `cellarmanager-v02-dev`; it has now been applied. Live database function and permission state changed, but no owner decision, publication, household rollout, stock, or wine data was changed by the deployment. | [Deployment record](drinking-window-gate2-deployment.md): exactly one migration in the preflight, protected schema/data export, all PR checks green, successful push, zero pending migrations, and live-schema confirmation of unchanged-report reuse. No live report was requested during postflight. The owner must decide the already-superseded latest comparison once, then verify an unchanged refresh retains the saved decision. The visible Côte du Py difference remains a comparison result until publication. |
| 2026-10-27 · `codex/drinking-window-pilot-deployment` prepublication audit | Gate 3's database preflight is green, but the pilot is **not published** and Gates 1–2 are not yet accepted. The owner accepted the latest comparison and confirmed unchanged refresh preserves that decision. No live SQL write was made in this audit. | Read-only checks on linked `cellarmanager-v02-dev` show draft version 2, zero publication issues, a matching zero-issue preflight, latest report sequence 12 covering 802 wines with one non-manual match, current owner approval/hash, and an unchanged whole-cellar snapshot. Of four households, exactly one has a qualifying approval. Publications 0, enabled household rollouts 0, runtime switch off. The earlier PR #220 backup log used a hash from a still-running data dump; [the corrected record](drinking-window-gate2-deployment.md) gives the final hash and documents a successful isolated restore. Owner-facing checks, explicit publication authority, and live postflight remain open. |
| 2026-10-27 · 23-profile research bundle intake | Gate 4 remains Not started and Gate 5 remains Blocked; the ZIP was validated privately, not imported into the shared reference or cellar. | [Intake record](drinking-window-producer-bundle-intake-2026-10-27.md): all 23 JSON files pass schema 1.1.0 and cross-reference checks; 670 750 ml proposals are all `candidate_not_approved` and zero are publishable. The supplied B/C/D grades are metadata triage only, not verified date evidence. This PR also explains conflicting identities in the owner comparison before its disabled approval action. |
| 2026-10-28 · post-merge #222–#223 capability deployment | Gate 2 and Gate 4 remain In progress; Gate 3 remains Blocked. The owner authorized the exact three pending migrations. They were applied to linked `cellarmanager-v02-dev` after a completed protected schema/data backup and a successful restored-clone rehearsal. No suggestion, staged draft, publication, switch, rollout, stock, or cellar advice was changed by the operator. | [Deployment record](drinking-window-gate2-deployment.md): dry run listed exactly `20261028100000`, `20261028110000`, and `20261028120000`; all are in the linked ledger with zero pending. Live counts remain 810 wines, four households, six users, two reference versions, zero publications, zero enabled switches/rollouts, zero new submissions/stagings. Anonymous RPC execution and ordinary-role private-table reads are denied; the public app returned HTTP 200. The next Gate 4 slice must make draft correction and verified evidence review usable in-app. |
| 2026-10-28 · merged PR #225 exact-release correction | Gate 4 remains In progress; Gate 3 remains Blocked. The code and UI are merged, but migration `20261028130000` has not been applied to the linked project or released. A curator can correct the three dates and rationale of an unpublished exact-release row and attach/remove only existing, reviewed, reusable exact-release date evidence. Each edit has an append-only audit event; prior row approvals and whole-cellar comparison hashes become stale. | A restored, disposable database accepted the migration; 20 rollback-only SQL assertions covered access, stale approval, whole-draft invalidation, concurrency, evidence gating, same-source date links, audit, and no publication/rollout. All PR checks passed. Live deployment still requires separate authorization and preflight. |
| 2026-10-28 · proposed direct-date source intake | Gate 4 remains In progress; Gate 3 remains Blocked. This PR proposes an in-app two-step source workflow for an exact-release page that explicitly states all three proposed years. A pending private record contains the URL, paraphrased date-location note, and rights-page assessment. Only an explicit curator approval of both the dates and reuse rights creates a reviewed pointer-only evidence record. Rejection and stale drafts cannot create one; stale assessments can be closed as rejected. It is then offered for explicit draft linking, not auto-linked or published. | A restored disposable database accepted the proposed migration; 22 rollback-only SQL assertions covered role isolation, HTTPS rights pointers, both review checks, rejection, stale drafts, no automatic link, no publication and no rollout. The workflow does not prove owner-authored synthesis or infer exact dates from general ageing guidance. Neither this migration nor PR #225's prior migration has been applied live. |

**Next actions:** review this proposed source-intake PR. After merge and separate
authorization, rehearse and apply the exact pending migrations in order, with
backup and preflight. Then demonstrate a real exact-date citation through
intake, rights review, explicit linking, stale-approval handling and a fresh
curator decision. Provide a distinct reviewed path for owner-authored synthesis
with explicit sharing permission; then address safe supersession, a paginated
queue, and the mobile workflow. These
capabilities do not authorize publication. In parallel, complete the remaining
Gate 1–2 owner-facing walkthrough
(mobile layout, actual manual edit/clear on a chosen test wine, stale-report
behavior, and emergency-off readiness), record owner acceptance, and obtain
explicit authority for the exact version 2 pilot publication. Then take and
verify a **completed** protected backup and rerun the live preflight
immediately before invoking the trusted publisher. Its
transaction must enable only the one currently consenting household. Verify
the Côte du Py three dates and provenance on that household's card, the
unchanged advice in a non-consenting control household, and the emergency-off
and restore path. Any intervening cellar or draft edit requires a fresh
owner comparison; do not transfer consent silently. The 2040 endpoint remains
an owner estimate, not independently established as an optimum end. Do **not**
revive the old four-item draft; James remains research-only. Manual
edit/clear, local choice, mobile, stale-report, and emergency-off walkthroughs
remain for Gate 1/6 acceptance if not completed in that walkthrough. Keep protected backups until an explicit
recovery-retention decision.

## 2026-12-13 — Knowledge Library archive intake

The earlier gate chronology above is historical. This separate follow-up adds
local-only recursive document intake, using the existing canonical reference,
profile exchange and typed-fact preparation paths. A real Morgon 2022
appellation profile was exercised through the existing draft recommendation
engine in a rolled-back local simulation; no published window or cellar was
changed. On the local sample, 1,322 distinct documents and 161 distinct
profile exchanges were retained; rerunning the import added no documents.
Permissions, idempotency and provenance have dedicated SQL and Python tests.

The import does not approve facts, validate source rights or count documentary
syntheses as independent sources. Ambiguous identities, conflicting facts,
unsupported formats and any unchecked manifests remain visible for later
review; none are a coverage requirement for this initial delivery. The
[import procedure and local evidence](knowledge-library-archive-import.md)
record the detailed counts, simulation, limits and deferred improvements.
The migration has **not** been applied remotely. Production use requires a
backup, migration preflight and explicit owner authorization; publication
remains a separate decision. A separate curator-authenticated remote importer
is now proposed: a read-only document preview and fingerprint, explicit target
and confirmation, per-document idempotent RPC calls and a private resumable
journal. It never uses a service-role key and does not approve or publish.
Its production execution and the proposed migration are not authorized yet.
The [procedure](knowledge-library-archive-import.md) documents the commands,
the partial-import recovery path and the fresh isolated rehearsal.

## Wine-card access to common knowledge

This frontend follow-up reuses the maturity identity context to display existing
published knowledge on wine cards. Curators can also see clearly labelled,
unreviewed contributions where identities are established. It does not change
window selection, publish any reference, change private dates or require a
database migration. Knowledge without a safe identity match remains hidden;
translations unavailable in the imported content are identified as such.

## 2026-12-16 — Common-library identity matching

This post-Gate-5 follow-up proposes a conservative, read-through identity
matcher for existing wines, additions, imports and owned editorial profiles.
Confirmed cellar decisions and published or private windows remain unchanged;
ambiguous matches are not automatically accepted. On an isolated copy of 805
wines, cuvée identities increased from 80 to 153 without changing the selected
window counts. Preparing the 187 owned profiles again added nine structured
facts and no windows. The 20 automatic matches among 46 previously known
identities agreed; the remaining 26 were not automatically matched. These
figures are not a precision estimate for unreviewed new matches.

The proposed migration was replayed on a fresh isolated database and the full
SQL, web and concurrency suites passed locally. It is not applied remotely.
Production requires the usual separately authorized migration and deployment;
preparing previously archived profiles again with `--share-existing` is needed
to use their additional matches. Unavailable identities, unsupported profile
data and the existing maturity-calculation latency remain limitations.

The same PR now also proposes canonical intake of identities from explicitly
authorized editorial profiles, without requiring an existing LWIN. It reuses
unambiguous canonical names and aliases; sufficiently precise missing producers,
cuvées, regions, appellations and documented vintages use the existing SQL
reference graph. Provenance is linked to the existing profile exchange. Dated
historical names are not turned into timeless aliases; ambiguous, conflicting or
insufficiently sourced identities remain unresolved. No review or third-party
rights decision is invented. Existing curator decisions and private cellar data
retain priority.

On an isolated copy, preparing the 187 existing owned profiles associated 31
producer, 250 product, 108 appellation, 10 region and 505 vintage profile keys
with canonical entities. This includes reused identities, not just creations.
The repeat prepared 448 facts and 283 windows in that simulation; these are
editorial estimates, not newly approved or published versions. A repeat of the
largest producer prepared no duplicates and completed under the local eight-second
limit. The additional proposed migration is
`20261216110000_common_library_profile_canonical_intake.sql`; neither migration
in this PR has been applied remotely. Production activation and replay of
existing owned profiles require a separate authorized operation.

## 2026-12-16 — Maturity overview performance correction

The production household overview exceeded its request deadline after the
matching migrations. This focused correction reuses the already resolved wine
context within one overview, avoids repeated fingerprint and classified-climat
searches, and accumulates results without repeatedly copying a growing JSON
array. The existing identity, conflict, private preference and date rules remain
in force. The web client retrieves large overviews in bounded pages rather than
raising the database timeout; the original RPC remains available for existing
clients. Pages are household-authorized and never expose the internal context.

On an isolated copy containing the editorial profiles, all 811 overview entries
were identical before and after the change; the paged result contained the same
811 entries across 21 pages. One 40-wine page took about 0.7 seconds locally.
The additional migration `20261216120000_optimize_reference_matching.sql` must
be applied before deploying the client that uses the new page RPC. Local timings
do not guarantee a production duration; verify the deployed path after release.

## 2026-12-16 — Refresh already authorized editorial profiles

The owner authorized automatic reuse of existing editorial-sharing grants.
The proposed server job processes only unchanged archived profiles with a
matching existing authorization, using the existing curator-gated preparation
path and PostgreSQL scheduler. An operational record identifies the original
authorizer and the automatic execution; it is not a new editorial review or
publication. Changing a preparation or matching function changes the processing
generation and makes authorized profiles eligible for a bounded, idempotent
refresh. Unapproved documents remain private, and repeated failures are recorded
without publishing or fabricating evidence. Migration
`20261216130000_refresh_authorized_editorial_profiles.sql` adds the job and its
private progress tracking; production counts and actual outcomes must be checked
after it runs.

## 2026-12-17 — Reuse contextual wine knowledge

Migration `20261217120000_common_library_context_cache.sql` adds a private,
derived household cache over the existing reference graph and recommendation
readers. Source and identity changes invalidate the affected snapshots; a
bounded PostgreSQL job refreshes them automatically. Uncached or stale wines
continue through the existing readers, and household permissions, private
choices, source rights and published references retain their existing priority.
Source-policy date boundaries also expire affected snapshots without a data
write, and a later recorded schema migration invalidates prior resolver output.
A confirmed cuvée mapping can be reused across vintages and formats,
without reusing a release belonging to a different vintage or format.

For eligible regional groups containing only geographic memberships, the
deepest matching place wins; contradictory groups at the same depth remain
ambiguous. A read-only production analysis identified 20 currently ambiguous
wines with a unique, more specific regional group; the preceding release had
reduced coverage by 17 wines, but the original per-wine list was not retained.
This is an impact estimate: verify actual selection and rights after deployment,
not a publication.

On an isolated copy with 187 previously authorized profiles, cached and
uncached identity, window, structure, service and pairing guidance agreed for
all 799 wines in stock. A simulated 21-page catalogue fetch took 4.5 seconds
without cache and about 1.1 seconds with cache; an example pairing calculation
fell from 5.0 seconds to under one second. These are local measurements, not
production guarantees. Run the existing scheduler after migration and verify
the official catalogue, pairing, data coverage and private preferences after
the owner's manual merge.

## 2026-12-17 — Contextual reuse of established identities

The proposed migration `20261217130000_contextual_confirmed_memory.sql`
reuses existing reviewed global producer/cuvée/place anchors and confirmed
household decisions across compatible local spellings. Global anchors retain
classification and name-history constraints in the existing SQL relation;
private associations never create global aliases. Explicit personal choices,
bounded vintages, colour and classification conflicts remain authoritative.
The same resolver is used for existing wines and CSV/Excel import previews;
inferred results are read through the existing household cache. The earlier
prototype that added an expensive per-match profile lookup was removed.

On an isolated 807-wine copy, recommendation-context cuvée identities rose
from 347 to 353 and vintage identities from 227 to 231, with no lost or
replaced identities. All six newly identified wines had stock: five had a
matching reviewed global context and one was identified through household
memory. One gained an
editorial window, three existing windows became vintage-specific, and five
gained structured pairing traits; service and pairing guidance were already
available for all six. An uncached first page took about 0.60 seconds before
and 0.64 seconds after in one local run; full context recalculation took about
4.3 and 4.7 seconds in a separate run. These figures are local, not production
measurements. The proposed migration does not publish windows or modify
household wines, and has not been applied to production.

## 2026-12-18 — Use documented profile contributions

Migration `20261218100000_common_library_documented_candidates.sql` lets the
existing canonical intake consider sourced research candidates without treating
their administrative status as a source review. It preserves conflicting and
explicitly withheld identities, requires separate evidence for each vintage,
and reuses existing identities and the authorized-profile refresh. The existing
typed fact model now also holds sourced cuvée-level editorial serving and pairing
guidance. The curator library distinguishes shared estimates from published
references and can display older archived profiles that fail current import
validation. No reference is published and no private cellar is changed.

On an isolated copy, all 187 previously authorized profiles completed the
existing refresh with no recorded errors; a further run processed zero. The
Alvina Pernot contribution recorded 31 of 32 cuvées as canonical identities and
31 of 51 documentary windows as shared editorial estimates; the rest remain
visible with review reasons. Its 2021 Les Pucelles has no exact 2021 window in
that profile, but its confirmed identity receives cuvée-level structure, serving
and pairing guidance. On 799 in-stock wines the older local baseline versus the
refreshed copy contained 348 versus 423 cuvée matches, 226 versus 292 vintage
matches and 224 versus 340 library-informed pairing structures. These figures
include the contextual changes made after that baseline; they are not a claim
of production coverage. In two local SQL trials a 40-wine catalogue page took
about 67–100 ms before and 100–113 ms after; one pairing request took about
348–368 ms before and 463–571 ms after. The isolated timings are not frontend
or production measurements and must be checked after deployment.

## 2026-12-22 — Phase 3b recommendation reliability draft

The proposed Phase 3b.1 changes bind maturity and pairing advice to current
wine identity, source rights, member scope and relevant inputs. They retain
historical projections while withholding invalid ones and introduce a shared
response generation for documentary and scored pairing results. This is a
review draft, not an authorized production release.

A clean disposable database passed 6,935 SQL checks. Local application CI
passed with one skipped test. A two-session synthetic stock race rejected the
stale comparison and preserved the committed reservation. Independent review
identified source-authorization and stale-response defects that were corrected.
The full Phase 3b end-to-end acceptance matrix and an operational workflow for
reviewed dish mappings remain outstanding. Installed-client coordination and
the existing release preflight remain required before any future release.

## 2026-12-22 — Phase 3b dish discovery draft

The dependent Phase 3b.2 draft connects permitted documentary preparations to
wine-page navigation and fresh dish search. It separates unscored associations
from numeric comparisons and uses current wine identity, stock and common
response generations when displaying results. It does not publish references
or authorize a production release.

Local application CI passed with one skipped test. Focused UI checks cover
late directory responses, conflicting generations, duplicate cards, offline
behavior and unconfirmed stock. The bilingual end-to-end acceptance matrix,
additional transitions and the verified-mapping workflow remain incomplete;
this draft is not yet a merge recommendation.

A follow-up corrects the retained search filter when a different documented
dish is opened and shares the initial three-card limit across scored and
unscored suggestions. Warnings remain visible outside that card budget. Both
regressions were reproduced with synthetic component fixtures before the fix.
