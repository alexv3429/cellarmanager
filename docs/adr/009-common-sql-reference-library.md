# ADR 009: CellarManager common SQL reference library

- Status: Accepted as product architecture; typed-fact model approved for local implementation; delivery in progress
- Date: 2026-11-30
- Extends: [ADR 001](001-v02-target-architecture.md),
  [ADR 004](004-wine-reference-and-enrichment-evidence.md)
- Delivery: [Gate 5 release record](../drinking-window-release-plan.md)

## Context

CellarManager needs a permanent, evolving wine-knowledge reference, not a
collection of uploaded profiles and not a database owned by the drinking-window
feature. Several features need the same producer, cuvée, vintage, bottle
format and geographic identities. Household records must remain independent,
and users must still be able to enter wines absent from the reference.

## Decision

1. **PostgreSQL is the operational authority.** The common library is a
   normalized, relational, SQL-queryable knowledge reference hosted in our
   Supabase PostgreSQL infrastructure. Prefer one PostgreSQL database with a
   logical, permission-enforced boundary between common knowledge and private
   household data. Service APIs and carefully guarded SQL functions expose
   appropriate queries; this decision does not authorize unrestricted public
   table access, bypass row-level security or replicate licensed content.
2. **Reuse existing canonical identities.** Build on the existing
   `wine_reference_entities`, producers, products, releases, packages,
   aliases/external identifiers and `enrichment_places`/place aliases.
   Consolidate and extend as necessary; do not introduce a parallel canonical
   catalogue. Stable CellarManager IDs remain independent of external IDs.
   LWIN is an attributed identity source, not a prerequisite or the sole
   authority. Distinct names and homonyms require correct identity handling.
3. **Documents are contributions.** JSON profiles are import/export and
   provenance artifacts. A retained JSON document may preserve an original
   contribution, but it is not the operational reference or the canonical
   identity. Validated, integrated knowledge must be queryable relationally by
   subject, relationship, vintage, format and scope, with provenance, source
   rights, revision history and publication status. Unknown, disputed or
   unsupported claims cannot be silently made authoritative.
4. **Knowledge is common; cellar data is private.** Canonical knowledge has no
   dependence on any user's cellar. A cellar may keep local names, confirmed
   private mappings, inventory, notes, dates and personal offsets. Linking a
   cellar wine to a subject never makes household data a shared fact or
   rewrites other households' records. Authorized curators manage the common
   library through audited workflows without a developer PR.
5. **Corrections and partial releases are normal operations.** A canonical
   subject can have published knowledge and a separate pending revision.
   Sources and decisions remain auditable; prior states remain inspectable and
   recoverable. A selective release must state and verify its exact scope,
   preserve other published knowledge, pending drafts and valid mappings, and
   not publish unrelated contributions. The current 281-window draft and
   its evidence and history must be preserved. A review decision is reused
   only while its subject, scope and evidence remain applicable.
6. **Features consume the library.** The Gate 5 drinking-window engine is one
   consumer, using the agreed producer/cuvée → appellation → region priority,
   three milestones and provenance, with private choices taking precedence.
   Manual entry, wine identification, CSV/Excel imports, label recognition,
   identity normalization and later food-pairing/enrichment use the same
   canonical reference through separately designed integrations. They do not
   block Gate 5 merely because they are not yet implemented.

For example, selecting Jean-Marc Burgaud should eventually offer his known
canonical cuvées, vintages, formats and permitted associated facts from this
library. A user can always create a wine that is missing or unresolved, and
that action alone cannot create a shared canonical fact.

## Implementation and compatibility

The [source audit](../shared-reference-library-audit.md) maps existing SQL,
evidence, matching and revision mechanisms and identifies gaps. The product
contract and release plan define delivery and safety tests. This ADR approves
the architectural direction, not a specific unreviewed physical schema or a
remote migration. Preserve applied migration history and deployed data;
explain and obtain the owner's prior approval for any necessary data-model
evolution. No remote database change, real publication or PR merge follows
from this decision without explicit authorization.

On 30 November 2026 the owner additionally approved local implementation of
typed relational knowledge facts linked to the existing identities and sources.
Facts must distinguish documented information, producer declarations,
editorial estimates and recommendations; preserve temporal context,
contradictory sources, approvals and revision history; and share the selective
publication/restore boundary. A generic key/value or JSONB knowledge store is
not an acceptable substitute. This approval does not authorize a remote
migration, real publication, an automatic merge, or creation of another
canonical identity catalogue. See the [fact design](../common-library-facts-proposal.md).

ADR 004's historical nearby-vintage and model-based fallback ideas do not
override the current [drinking-window product contract](../drinking-window-product-contract.md):
after the labelled transition, the agreed source hierarchy and explicitly
eligible exact-vintage records govern; missing years are not invented.
