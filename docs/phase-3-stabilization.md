# Phase 3 stabilization evidence

## Production preflight on merged main

On 22 December 2026, `main` was `2e9335793ff8a0af28e72794af27d07b5285bdf3`.
Its GitHub push CI passed. Cloudflare uploaded version
`04411f52-49ca-4db8-9e3e-d12c563c9974`. The existing deployment retained
Worker `45390072-3a51-47d8-b073-33e66ae91b9c` at 100%.

The read-only release preflight rejected the candidate against the live
Phase 2 dependencies. The ledger ended at 249 and lacked the three Phase 3
migrations. `apply_bottle_movement(jsonb)` and `set_bottle_limits(uuid,
integer, integer[])` were unavailable. The effective-definition fingerprint
also differed. PowerSync lacked `locations.hard_capacity` and
`allowed_formats_ml`, `holdings.held_quantity` and `stock_change`,
`inventory_operations.movement` and `stock_change`, the `bottle_allocations`
publication table and the Phase 3 stream. The preflight also reported missing
or unverified upgrade backup and legacy-client replay evidence. These last
messages concern the evidence supplied to the command and do not establish
that no historical backup or test exists.

## SQL fixture failures

The prior clean upgrade passed 6,470 assertions. Repeating the suite after
inserting an independent synthetic household and its three bottles reproduced
six failures in four older files. Two stock totals included the added bottles.
The reference-link count included the added unlinked wine. The queue tests
counted the additional wine's two legitimate demands and jobs. The maturity
worker processed that wine in addition to the five original wines, producing
one additional `needs-review` outcome. The code changes scope seed-specific
assertions to the seed records and verify the actual fixture outcomes while
allowing unrelated worker outcomes. They retain the assertions for all seeded
records and both exact and unsupported maturity results.

`bottle_checkpoints.test.sql` now creates two other wines with real accepted
movements, captures their quantities, revisions and stock metadata, then
verifies that an identity edit invalidates the target wine's checkpoint while
leaving both controls unchanged. Position lookups include the wine ID.

## Reproduction

Use a unique disposable Supabase project and local Docker engine. Never point
these commands at a linked or existing user database. Start from the 249
Phase 2 migration files and the normal seed, then run
`scripts/inventory/populated_fixture.sql` as PostgreSQL superuser inside that
disposable database with `ON_ERROR_STOP=1`. Apply the three Phase 3 migration
files in order using the local Supabase CLI. Run the full pgTAP suite from
this branch. Capture `scripts/inventory/preservation_snapshot.sql` before and
after the upgrade in the same disposable database and compare the results.
The snapshot covers every synthetic wine, holding and inventory operation,
including IDs, quantities, revisions and receipt status. Run the same suite
against a clean migrated local installation.
The fixture raises if any synthetic operation is refused. It uses no real
account or application data.

The five targeted files pass on the populated upgrade. The complete suite
passed 6,475 assertions on both a clean installation and an upgrade populated
before the three migrations with four synthetic wines and existing operations.
An independent before-and-after snapshot retained all six wines, six holdings
and four accepted operation records across that upgrade. A deliberate local
mutation that cleared an unrelated wine's stock metadata made the new
checkpoint assertion fail. The mutation was limited to a rolled-back test.
The old-client projection and real consumption-screen SQL
comparisons run with `npm run inventory:test` and reads the actual Phase 2
projection from Git history. CI fetches the necessary history.

## Scheduled Worker observations

Cloudflare showed errors at 09:45:57 and 10:00:57 UTC, followed by successful
runs every 15 minutes from 10:15:57 through 11:45:57 on 22 December 2026. Worker
Observability is currently disabled in the dashboard. The historical event
list exposes status and CPU time, not an exception or an error cause. The
Worker starts both the research cycle and photo cleanup on its schedule.
The cleanup path catches its own exception, while an uncaught research-cycle
failure can reject a scheduled invocation. This code path is a possibility,
not a diagnosis of the observed events. A read-only count of PostgreSQL cron
job outcomes from 09:30 to 10:30 UTC showed 240 successes and no failures.
That observation does not establish the outcome of the separate Worker jobs.
The cause, affected work and chance of recurrence remain unknown. No
observability setting was changed.

See [the client transition boundary](phase-3-client-transition.md) before
considering any future production release.

## Completion evidence

The Phase 2 queue and Phase 3 connector were exercised in Chromium against a
disposable Phase 3 database with synthetic stock. In both the accepted removal
and reservation-conflict cases, the request survived upgrade and restart with
its full original payload and UUID. The first committed response was discarded;
a retry returned the same result and produced exactly one receipt. The accepted
case debited one bottle, and the refusal debited none. A bounded write checkpoint and synthetic two-row stream containing the database
rows passed through the PowerSync SDK, after which the
local holding and operation matched the database and persisted after reopening.
The refusal and its complete request also persisted locally. This is not a test
of the hosted PowerSync stream or of all installed clients.

The focused independent counter-review identified a missing server-receipt
check in the consumption screen. The screen now requires a confirmed receipt
before treating an undo as effective, consistently with the inventory insights.
The automated transition test executes both historical and current screen SQL
against accepted, pending, rejected, missing-receipt and unrelated undo records.
The reviewer confirmed the correction and noted the operational and hosted-sync
boundaries. The owner selected coordinated client updates as a future production
release prerequisite, not a condition for this PR or isolated development.
