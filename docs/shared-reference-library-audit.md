# CellarManager common reference library — source audit

**30 November 2026 · Read-only source audit, PR #234 branch.** This compares
the owner's clarified product vision with repository code. It is not an audit
of live data quality, an assertion that all reviewed profiles are published,
or permission to modify any remote service. The PR's administration changes
are a draft and their synthetic preview is not the official application.
The accepted target in [ADR 009](adr/009-common-sql-reference-library.md) is a
relational, queryable PostgreSQL common reference; source JSON remains a
contribution/provenance artifact and is not the operational authority.

## Existing foundations to reuse

| Area | Evidence in the repository | Assessment |
| --- | --- | --- |
| Wine identities | [`wine_reference_entities`, producers, products, releases, packages, aliases and external identifiers](../supabase/migrations/20260820170000_shared_wine_reference_schema.sql) | Stable shared producer → cuvée → vintage/release → format identities already exist. Packages represent formats; they must not be confused with separate releases. Reuse them rather than add another canonical catalogue. |
| Places and names | [`enrichment_places`](../supabase/migrations/20260821210000_enrichment_knowledge_schema.sql), [`enrichment_place_aliases`](../supabase/migrations/20260822090000_maturity_projections.sql) | Hierarchical region/appellation and other place identities and aliases exist independently of households. Reuse them and validate parentage. |
| External dictionary | [LWIN snapshots and entries](../supabase/migrations/20260820200000_lwin_reference_snapshots.sql), [profile LWIN review](../supabase/migrations/20261107040000_gate4_curator_profile_lwin.sql) | LWIN has attributed snapshots and reviewed promotion/matching paths. It supplements, not replaces, CellarManager identities; a wine can exist without an LWIN identifier. |
| Shared facts and reviews | [Enrichment knowledge versions, typed profiles and evidence](../supabase/migrations/20260821210000_enrichment_knowledge_schema.sql), [revision governance](../supabase/migrations/20260831100000_profile_revision_governance.sql), [governance client](../apps/web/src/data/profileGovernance.ts) | Versioned place, vintage, producer-era and cuvée profile structures, evidence and a separate governance workflow exist. Their fitness for broader persistent library facts and current drinking-window curation must be checked; do not assume they are already one unified library or duplicate them blindly. |
| Window references | [Reference versions and rows](../supabase/migrations/20261005120000_drinking_window_reference_foundation.sql), [canonical release/package and place reader](../supabase/migrations/20261101110000_drinking_window_package_identity_reader.sql), [synthetic full publication flow](../supabase/tests/database/drinking_window_full_profile_publication_flow.test.sql) | Reviewed three-year records can reference existing canonical wine/place identities, and isolated tests cover the intended hierarchy, private choices and publication lifecycle. Their existence does not establish current production publication. |
| Household separation | [Household wine identity review](../supabase/migrations/20261016170000_household_wine_identity_review.sql), [producer/cuvée/place mappings](../supabase/migrations/20261102110000_household_cuvee_identity_links.sql) | A cellar can retain local wine descriptions and keep private links to shared identities. These mappings are not global aliases and do not authorize publishing a shared fact. |
| Contributions and staging | [Complete-profile exchange](../supabase/migrations/20261030110000_drinking_window_full_profile_exchange.sql), [selected-window staging](../supabase/migrations/20261106150000_gate4_select_profile_windows.sql), [place-window staging](../supabase/migrations/20261106170000_gate4_select_place_windows.sql) | Producer and place documents, source pointers, previews, selected rows and links are retained. Exact duplicate *documents* are idempotent by content hash. This does not itself establish stable identity, revision lineage or publication status across updated documents. |

## Gaps for Gate 5

1. **A subject-centred library, not an import log.** The current draft
   [`SharedProfileLibrary`](../apps/web/src/components/SharedProfileLibrary.tsx)
   lists profile exchange documents. It can inspect a document and enter the
   existing review workflow, but it is not an authoritative browse/edit view
   of all shared canonical subjects and published facts. A published profile
   plus a pending revision cannot yet be reliably shown as two states of the
   same subject through that list.
2. **Safe continuity across contributions.** The immutable import record is
   keyed by document hash; [`get_reviewed_profile_identity_mappings`](../supabase/migrations/20261106130000_gate4_restore_reviewed_profile_mappings.sql)
   reads batches for one exchange ID. An updated file has a different hash and
   does not automatically inherit that earlier file's reviewed mappings.
   Design explicit, auditable continuity anchored to existing canonical IDs;
   revalidate changed names, wine scope, vintage and source claims, and never
   carry an approval onto a materially different fact.
3. **Independent profile changes and safe publication scope.** The existing
   [`create_drinking_window_working_draft`](../supabase/migrations/20261129120000_drinking_window_restore_previous_version.sql)
   copies every row, group, membership and evidence link from its base version;
   [publication](../supabase/migrations/20261030100000_drinking_window_routine_publication.sql)
   activates an entire reviewed version. Selecting one profile in the UI is
   therefore not proof that only it would be published. The last verified
   working draft has 281 windows and must not be edited, removed or published
   merely to establish a pilot. Design a verifiable selective release that
   preserves previous published content, unrelated drafts and provenance.
4. **Curator-facing lifecycle and UX.** Provide subject-level published and
   in-progress views, human-readable facts, sources and provenance, guided
   matching/import, corrections, diff, audit and history. The current draft
   frontend reorganizes navigation but deliberately does not claim that this
   lifecycle, full editing or selective release is already implemented.
5. **Delivery proof.** Demonstrate producer/cuvée, appellation and region
   selection, granular reviewed applicability, three milestones and private
   precedence against the common subjects; test two-household isolation,
   scoped publication, concurrent revisions and restore. Use synthetic
   fixtures locally and obtain authorization for any real pilot or remote
   change. Gate 5 remains open until the official app is deployed and checked.

Whether these gaps need new persistent relationships, only additional APIs,
or adaptation of the existing enrichment revision model is **not yet
decided**. Any proposed model evolution must first be explained to and
approved by the owner; the audit does not authorize creating a parallel
canonical producer, cuvée, release, format or place table.

## Consumers to plan separately

| Consumer | Current evidence | Follow-up outside current Gate 5 implementation |
| --- | --- | --- |
| Manual wine entry | [`HoldingsView`](../apps/web/src/components/HoldingsView.tsx) supports existing household wines and free new-wine entry. A separate [household shared-identity search](../apps/web/src/data/householdWineIdentities.ts) exists. | Design one progressive shared producer → cuvée → vintage/format picker, prefilling only sourced known fields while retaining free creation and household ownership. Do not claim the separate identity review is already this picker. |
| CSV/Excel | [`csvWineMatching`](../apps/web/src/data/csvWineMatching.ts) matches an input to household `WineCatalogEntry` records and exposes ambiguous choices. | Extend the import preview/resolution to consult the common library without overwriting local text or forcing a match; handle bulk performance, uncertainty, offline and provenance. |
| Label recognition | [`CapturePhotosPanel`](../apps/web/src/components/CapturePhotosPanel.tsx) and [`captureWineMatching`](../apps/web/src/data/captureWineMatching.ts) match suggestions against household wines; a bundled reviewed-place list also assists appellation text. | Use the same common-identity service for OCR candidates, visibly preserve uncertainty, and require confirmation before linking or using unverified claims. Do not turn OCR into a canonical fact. |
| Future enrichment | [Typed enrichment profiles](../supabase/migrations/20260821210000_enrichment_knowledge_schema.sql) already include some style dimensions, with [profile evidence](../supabase/migrations/20260821210000_enrichment_knowledge_schema.sql). | Extend consumers for appropriate history, grapes, serving and pairings with clear scope, source, rights and confidence; no automatic pairing inference is a Gate 5 requirement. |

For all consumers the same canonical identity may be linked by many
households without exposing their inventories or preferences. An absent wine
must remain creatable locally, and additions to the common reference go
through the appropriate contribution and curator workflow.
