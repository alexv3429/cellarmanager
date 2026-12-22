# Phase 3b recommendation reliability

The data-flow boundary is an authorized household member, a specific wine and
its current identity, the selected reference and its evidence. A projection
is reusable only while its wine inputs, applicable source rights, model
support and relevant member or household decisions remain current. Private
feedback and personal preferences are never shared between members. Historical
records with uncertain ownership remain stored without being attributed to a
new member.

Maturity and placement inputs bind the selected place, its ancestry, edition,
producer and cuvee context. A stock reservation can change availability and
placement without changing the drinking window. Existing projections whose
historical source cannot be proved remain stored but are not treated as
current; ordinary background jobs rebuild supported advice. The household
session includes source and rights generations so the mounted interface can
hide superseded data. Offline content is shown only when its input and reuse
rights can be established, and a fresh online read is required after
reconnection.

The shared preparation foundation retains exact admitted source items,
provenance, polarity and applicable wine scope. A reviewed alias can resolve
an item without a per-document intervention; competing aliases remain
unresolved. An arbitrary equal label is not sufficient to attach an unreviewed
item to a scoring profile. A negative source or a conflict qualifies the model
verdict and keeps source reasons available without changing its numerical
score or order. The legacy and current pairing readers follow the same rule.
Source-item authorization participates in recommendation and session
invalidation even when another document happens to support the same claim.

The optional origin-aware dinner endpoint computes rank and suitability in the
same filtered candidate set and ordering as the existing endpoint. It never
promotes the origin into the first page. The pre-existing endpoint remains
available to installed clients. The release contract requires migration 264,
the exact local schema fingerprint and the additional member RPCs; it rejects
a frontend candidate against the preceding backend.

## Verification

Run `npm run ci` and the full local Supabase SQL suite. Focused database tests
include `dish_reference_sources.test.sql`, `dinner_decision.test.sql`,
`maturity_cuvee_freshness.test.sql`, `maturity_hierarchy_freshness.test.sql`,
`maturity_reference_race.test.sql`, `place_source_validity.test.sql` and
`personal_pairing_boundaries.test.sql`. They use synthetic data. A separate
client-facing change connects the common preparation identities to search and
wine-page navigation; this foundation alone is not evidence that the full
bidirectional acceptance matrix has passed.

A future authorized release must follow the existing release procedure and
coordinate updates of installed clients before allowing incompatible Phase 3
operations. Neither this change nor a merge authorizes production promotion.

No alias or source-item mapping is seeded by this migration. An installation
without previously reviewed mappings keeps its documentary items separate and
unscored until a verified association exists. The schema provides the reviewed
mapping boundary but does not yet provide an operational way to create those
reviews; equal labels must not be silently promoted into common identities.

A populated-upgrade rehearsal that installs an already active synthetic shared
knowledge version exposes an existing limitation of the SQL test harness: the
full suite fails in 11 older test files. The same 11 files fail with the same
reported cases on the stabilized main baseline and on the upgraded schema;
several tests explicitly expect an empty or unpublished knowledge catalog.
This comparison does not establish a passing full suite on that populated
fixture. The new source and recommendation regression tests must still pass in
their isolated transactions.

Reviewed grape-composition suggestions are also checked against their current
source policy before the legacy fact-suggestion RPC returns them. The facts
panel hides both a source-derived suggestion and a form prefilled from that
suggestion when authorization cannot be established or its source generation
changes. Existing household facts and unseeded personal editing remain
separate. A blocked prefilled form remains in memory. A fresh authorized read must match
the original source payload and scope before it can reappear; otherwise the user
can explicitly start a fresh private edit.

The supplemental editorial endpoint includes an eligible positive association
when the dish is scored but the wine lacks sufficient structural attributes.
That association is explicitly unscored and excluded when the wine can be
compared normally; the numerical scorer is not altered.

The comparison endpoints return a shared response generation covering source
rights, active knowledge, applicable wine profiles, maturity inputs, stock and
selected-cellar availability. A response generation is distinct from stored
recipe lineage: stock changes do not invalidate persisted recipe evidence.
The client waits for matching scored and documentary generations, rejects
mismatched wine identities and never duplicates a scored wine in the separate
unscored section.

For the two-session stock race, use a freshly reset **disposable** local
Supabase database with the local migrations and synthetic seed installed:

```sh
CELLARMANAGER_DISPOSABLE_DATABASE=1 python3 scripts/enrichment/pairing_response_concurrency.py supabase_db_YOUR_DISPOSABLE_PROJECT
```

The script installs synthetic fixture records and changes local test data. It
pauses a comparison while another database session commits a reservation,
checks the retryable rejection and preserved holding, and verifies that the
failed comparison leaves no meal projection. Reset that disposable project
when finished. Never run this script against a database containing user data.
