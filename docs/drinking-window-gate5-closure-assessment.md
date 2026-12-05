# Gate 5 — delivery assessment and operational checklist

**5 December follow-up — not yet accepted.** The owner completed a functional
walkthrough on the isolated Mac bench: a fictional fact/source was created and
reviewed, selective version 6 published, version 5 restored as version 7,
and a fictional producer contribution reimported without an apparent duplicate.
Those operations affected the local test database only. The owner did **not**
accept the administration's ergonomics. This PR continues to address that
feedback; the official version, desktop/iPhone acceptance, real publication
and engine activation are still outstanding. The intermittent future-issued
JWT was not reproduced during a local clock/auth check; no authentication
relaxation or speculative fix has been introduced.

The 2 December remote inventory below is historical. Three additional local
PR migrations now follow it, in this order:

```text
20261205120000_profile_exact_place_suggestions.sql
20261205130000_compare_published_library_versions.sql
20261205140000_common_library_work_queue.sql
```

All three add or replace curator-gated read-only RPCs; none publishes a
version or modifies knowledge, drafts, or households. If the remote ledger
is unchanged since 2 December, the candidate set is 49 migrations, not 46.
That is an inference, **not a fresh remote observation**: before seeking
authorization, repeat the project identity, ledger and dry-run checks and
rehearse the exact observed set on a freshly verified isolated backup. A
rollback requires a separately reviewed compensating migration or restored
function definitions; deleting a ledger entry alone is not rollback.

Status: **not yet delivered or accepted**. This assessment distinguishes
implemented local functionality from the remaining production and device
checks. It is not authorization to migrate, publish, activate or merge.
The contractual scope is the common-library foundation and its first
drinking-window consumer, not completion of the owner's cellar or the future
manual-entry, spreadsheet, OCR and pairing integrations.

## Product and data

1. **SQL architecture — implemented locally.** Existing canonical producer,
   cuvée, release, format and geographic entities and source identities are
   reused. Reviewed common windows and typed narrative, grape and sensory
   knowledge have SQL relationships, scope, provenance, rights and revisions;
   a JSON contribution remains an archive, not the live reader. The library
   is separate from private household wines and preferences. Not every field
   in every supplied file has a typed importer: unsupported material stays in
   its contribution, and must not be presented as integrated.
2. **Maintenance and identity — implemented locally.** Curators can browse
   canonical subjects, prepare typed additions or corrections, verify sources
   and rights, review and compare changes. Published information and drafts
   are separate. Confirmed producer/cuvée and geographic mappings are reused
   only while their descriptors and canonical relationships remain compatible;
   ambiguities and conflicts require review. Scope/identity creation and
   curator permissions remain governed by their existing APIs.
3. **Imports and historical knowledge — partial integration, preservation
   verified.** Supported contributions can prepare producer style, individual
   cuvée grape/terroir/style and selected modelled structures, and place
   history/style/service/pairing text. Producer, appellation and region
   drinking-window imports and source review are covered by SQL tests.
   Unsupported fields and ambiguous blends are retained in the source files,
   not silently converted or published. The existing household-reviewed
   research reader and its source links remain functional across local
   publication and restoration; legacy claims are not automatically promoted
   to shared facts. A rights-aware conversion workflow, broader typed imports
   and other consumers are **follow-up enhancements**, not a reason to
   misrepresent those fields as already integrated or to block delivery of
   the agreed initial subset. The original source documents and historical
   research must remain available.
4. **Selective publication and recovery — implemented locally.** A checked
   change can add, correct or withdraw an individual window or typed fact;
   other published facts and unrelated drafts are retained. The comparison
   shows before/after, sources and impact. Permissions, rights, changed
   baselines, idempotency and concurrent conflicts are checked. A restore
   creates a new version of the *whole* historical reference and shows its
   additions, corrections and removals before confirmation. It is not a
   per-profile undo and does not restore household data.
5. **281 windows — preserved in rehearsal and checked remotely.**
   A protected 30 November backup contained 282 reference rows, including
   the 281-row preparation draft. An isolated restore plus the complete
   local migration chain retained identical counts and content fingerprints
   for those rows, 696 evidence links, 413 reviews, 438 sources and 813
   wines. The narrowly scoped pilot rehearsal selected one row but rolled
   back. On 2 December, a read-only aggregate query also found 281 rows in
   remote draft version 2 and its ordered JSONB row fingerprint
   `5b71069f9a4b7d36a524c824da029212` matched the rehearsed backup clone.
   This is a point-in-time comparison of window rows, not a fresh backup or
   a check of every source or private table. Repeat with a fresh protected
   backup and fresh pre/post checks before any authorized deployment.

## Tests and usability

- On 2 December, Supabase CLI 2.117.0 started a **new isolated local project**
  and replayed all migrations from scratch through `20261202110000`.
  All **126 SQL test files / 5,037 assertions passed together**, including
  both `pg_cron` suites, on that final schema. The PR's hosted CI also passed
  the SQL, inventory and membership concurrency checks, web checks and
  dependency audit on commit `d09d8d9`. Re-run on the final PR head.
- After the UX fixes the local web suite passed **1,009 tests with one
  skipped**, and the production build succeeded. Rerun `npm run web:ci`
  and the required hosted checks on the final commit.
  SQL tests cover selection precedence, private choices and offsets,
  cross-household permissions, source rights, stale changes, atomic failure,
  publication and restoration. Concurrency checks must not be run against
  the live database.
- A separate guarded concurrency acceptance test clones only the local final
  schema to a freshly generated synthetic database and coordinates genuinely
  simultaneous sessions. Concurrent retries of one publication result in one
  new publication and one idempotent response; two checked competing changes
  yield one winner and one rejected stale operation, preserving the previous
  fact. The synthetic database is removed at test completion. The test is also
  part of the PR's database CI; verify that CI again on the final commit.
- On the same final-schema local project, the existing independent concurrency
  acceptance suites also passed **31 inventory** and **11 membership**
  scenarios. Each used and removed a separate generated synthetic database.
- A local test harness used the **actual administration components and
  actual authenticated RPCs** against the separate local database. With a
  fictional curator and fictional subject it created an information draft,
  recorded and reviewed a fictional source, reviewed the fact, checked and
  published only that fact, corrected it and restored the previous version.
  A 390 × 844 browser viewport was also used for a real draft creation and
  source search without horizontal overflow. These local test publications
  affected only the isolated test database. Historic migrations also seed
  some real canonical names and drafts in a fresh local project; the test
  household and all actions above are fictional, and no private cellar data
  was copied. This harness bypasses the main
  app shell because no isolated PowerSync service is running; it is not an
  end-to-end test of the full app or an actual iPhone. The development-only
  harness refuses to run except on `127.0.0.1` with its exact isolated local
  Supabase endpoint; it still checks the real curator permission and invokes
  real RPCs, and is not included as an application production entry point.
- **Open acceptance:** the owner completed a functional walkthrough on the
  writable Mac bench, but did not accept the ergonomics. On 5 December the
  agent additionally exercised a synthetic correction, reused a reviewed
  source, published that correction selectively as local version 9 and
  restored the former test reference as local version 10. The displayed
  before/after comparison and unrelated facts were checked. A 390 px check
  of the work list had a 390 px document width; it is not a physical iPhone
  test. The browser file-chooser automation stalled, so an agent-driven
  first-step file upload has not been verified; the owner had previously
  reimported a fictional profile successfully. The owner has accepted
  deferring a physical iPhone check to controlled official deployment if a
  simple isolated phone connection proves disproportionate. Ergonomic owner
  acceptance and official desktop/iPhone checks remain mandatory.

## Exact remote migration inventory — observed 2 December

Read-only `migration list --linked` and `db push --linked --dry-run
--skip-vault` agreed: last applied `20261129120000`, no remote-only versions,
and the 46 files below pending in order; the dry run listed no seeds or roles.
This is a point-in-time observation, not permission to apply or a substitute
for repeating the check immediately before a separately authorized operation.

```text
20261130130000_common_library_read_api.sql
20261130140000_drinking_window_publication_membership.sql
20261130150000_drinking_window_membership_reader.sql
20261130160000_common_library_membership_reader.sql
20261130170000_drinking_window_revision_source_checks.sql
20261130180000_drinking_window_revision_overlap_checks.sql
20261130190000_drinking_window_revision_preflight.sql
20261130200000_drinking_window_revision_change_reasons.sql
20261130210000_drinking_window_selective_preflight_record.sql
20261130220000_drinking_window_selective_materialization.sql
20261130230000_drinking_window_selective_publication.sql
20261201000000_drinking_window_selective_restore.sql
20261201010000_common_library_revision_api.sql
20261201020000_common_library_reuse_profile_mappings.sql
20261201030000_common_library_place_profile_aliases.sql
20261201050000_common_library_typed_facts_foundation.sql
20261201060000_common_library_typed_facts_reader.sql
20261201070000_common_library_fact_curation.sql
20261201080000_common_library_fact_review_snapshot.sql
20261201090000_common_library_fact_revision_staging.sql
20261201100000_common_library_fact_revision_preview.sql
20261201110000_common_library_fact_materialization.sql
20261201120000_common_library_fact_scope_checks.sql
20261201130000_common_library_fact_member_hashes.sql
20261201140000_common_library_fact_restore_preview.sql
20261201150000_common_library_fact_restore_materialization.sql
20261201160000_common_library_fact_atomic_release.sql
20261201170000_common_library_fact_review_grant_checks.sql
20261201180000_common_library_window_fact_preflight.sql
20261201190000_common_library_window_fact_release.sql
20261201200000_common_library_unified_release_api.sql
20261201210000_common_library_hide_historical_facts.sql
20261201220000_common_library_fact_release_impact.sql
20261201230000_common_library_published_fact_reader.sql
20261202000000_common_library_import_producer_style.sql
20261202010000_common_library_import_place_facts.sql
20261202020000_common_library_fact_source_intake.sql
20261202030000_common_library_import_cuvee_facts.sql
20261202040000_common_library_profile_identity_decisions.sql
20261202050000_common_library_structure_extensions.sql
20261202060000_common_library_import_cuvee_structure.sql
20261202070000_common_library_structure_corrections.sql
20261202080000_common_library_modelled_structure_creation.sql
20261202090000_common_library_window_removal.sql
20261202100000_common_library_fact_removal.sql
20261202110000_common_library_place_identity_decisions.sql
```

## Pilot and deployment sequence

The only proposed real pilot is the previously reviewed **Burgaud Côte du Py
2022, red, 750 ml: 2025 / 2028–2040**, labelled as an editorial estimate.
It is **one window**, not James, another vintage/format, the other 280 draft
windows, or an entire producer profile. The [pilot preflight](drinking-window-gate5-pilot-preflight.md)
records the earlier rollback-only rehearsal and its caveats. Repeat identity,
rights, review, current fingerprint, existing baseline and exact impact on
the then-current state; stop on discrepancy. No real publication or engine
activation is authorized by this document.

1. Finish local/device acceptance and review final hosted CI. Record the
   candidate Worker commit and confirm old-frontend/new-schema compatibility.
2. For a requested production migration, recheck project identity, ledger,
   exact ordered dry run and file fingerprints. Make a **fresh protected
   backup**, verify a restore to an isolated project and rehearse the exact
   chain against it; capture checksums of the 281-row draft, its evidence,
   reviews and household data. Stop on any difference. Database dumps taken
   separately may not be a single snapshot, and do not cover storage blobs,
   roles, Vault, PowerSync or external configuration; use and verify the
   appropriate managed recovery mechanism too.
3. Obtain explicit authorization for the **identified migration set** and
   deployment window. Apply only if the fresh dry run still matches; check
   schema, privileges, fingerprints, runtime switch, Worker version and logs.
   Applying schema is not permission to activate the engine or publish.
4. Only after separate authorization, prepare a fresh one-row pilot comparison,
   verify impact and publish it; authorize engine activation separately if
   needed. Verify official desktop/iPhone user and curator journeys,
   cross-household visibility, private choices and source. The owner merges
   the PR manually when ready; merge may trigger an official Worker deployment.
5. On anomaly **stop**. Before any publication, consider returning to the
   previously recorded compatible Worker and use a reviewed forward fix for
   additive schema; do not assume 46 migrations have a safe automatic down
   path. After publication, a reviewed reference restoration and disabling
   the shared reader are separate actions with separate consequences and
   authorization. A full production restore is a last-resort incident
   decision, not an automatic rollback, and must account for intervening user
   writes and the verified backup's coverage.

**Gate 5 PASS requires actual authorized deployment, pilot/postflight and
owner acceptance.** None of those has yet occurred for this PR.
