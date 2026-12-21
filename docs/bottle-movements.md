# Bottle movements and recovery

## Everyday use

- In the cellar, wine detail or pairing, **Open bottle** confirms a drinking exit. Record a partly finished bottle once when it is first opened. Later notes do not change the sealed stock.
- Choose **Prepare** on a position. The default takes one bottle out. **Leave in rack** reserves it in place. Add another line if needed. Nothing changes before confirmation. Each line gets its own receipt.
- **Set aside & in transit** reopens the outstanding quantities. Pick up or release an in-place reservation. Open, return or record another exit for an off-rack bottle. A failed return leaves it available here for a new destination.
- The position menu offers **Move**, **Other exit** and counting. A direct move transfers stock once. **Start a trip** records departure. Receive any part at a valid position, including the origin, or record breakage or loss. The proposed destination does not reserve space.
- **Count a rack** saves observations on this device for this account, household and membership. Blank means unchecked. Zero means counted and absent. Review a signed difference before posting it. Use one transfer for a bottle found elsewhere. Resolve a conflicting reservation first. A private unidentified label uses the existing 75 cl default shown in the form. Confirm the format before using it.
- **Activity** retains the original event. **Undo** submits a conditional compensation for a confirmed Phase 3 movement. It can fail if a position, allocation, wine or access changed. Recheck the bottles and correct the current state if necessary. Acquisitions, historical events and prior reversals cannot be undone here.

## Balance model

| Read | Rule |
| --- | --- |
| At a physical position | `holdings.quantity`, including `held_quantity` |
| Free in scope | Physical less held, filtered by active cellar, active position and selection |
| Household sealed stock | Physical plus outstanding `TAKE_OUT` and `DEPART` quantities |
| Effective drinking | Confirmed `REMOVE` with `DRANK` unless compensated |
| Closing stock | Opening plus additions less exits plus signed counts and signed compensations |

`bottle_allocations` uses the creating operation ID. A pickup splits a hold into a new off-rack allocation. The source remains a traceable origin. Transfers and allocation state changes have zero net effect. Settled rows retain their revision. Location names have no special meaning. The CSV inventory and household totals attribute away bottles to their origin. Count physical bottles with the rack view.

The shared web projection exposes **free** units as `ProjectedHolding.quantity`. Use `physicalQuantity` for occupation and `ownedQuantity` for totals. Pairing and placement read `private.available_bottles` before ranking. A cached pairing must still match its original wine, position, scope and revision. Maturity and individual estimates remain tied to the wine.

`apply_bottle_movement(jsonb)` records one immutable intent per action, serializes writes by household, verifies owner, device, identity, revisions and limits, and commits all physical and allocation changes together. An operation ID reused with different content fails. Multi-line confirmations are independent operations. A partial failure is visible on the affected line. The ordinary capacity field stays advisory. Optional physical constraints are `hard_capacity` and `allowed_formats_ml`. The owner RPC `set_bottle_limits` sets these explicitly. No existing capacity value is reclassified.

## Installation order after review

1. Start from the schema through `20261221150000_library_editor_rules.sql` on main at `755b272`. Retain the normal database backup appropriate for a schema change. Preserve queued browser operations.
2. Apply `20261222100000_bottle_movements.sql`. This extends holdings, locations and the operation journal, installs the allocation table and policies, private intent storage, limits, RPCs and legacy write protections, and adds allocations to the existing `powersync` publication. It creates no allocations for existing positions.
3. Apply `20261222110000_bottle_availability.sql` before enabling new writes. This changes the input of the installed Phase 2 pairing and placement functions and extends the reporting view. The migration fails if a required installed definition lacks its expected stock source.
4. Apply `20261222120000_bottle_checkpoints.sql` before accepting movements. Verify that `stock_change` is synchronized on holdings, bottle allocations and inventory operations. The two earlier migrations in this branch are pre-release definitions. Recreate disposable review databases from main when switching from an earlier review build.
5. Verify the publication, then publish the versioned `powersync/sync-streams.yaml` change. Verify the household-scoped allocation stream, new columns on existing tables and denial across households. Private intents and local count drafts are excluded. Check that the upgraded client receives a consistent checkpoint before relying on its totals.
6. Serve the matching web build and service worker. Refresh old tabs. Older readers cannot display off-rack stock or distinguish held stock. Server balance checks prevent old moves and removals from spending reservations. Valid legacy queued actions and receipts retain their original IDs. Check one preparation, restart, return, effective history and member read before treating delivery as complete.

## Interrupted synchronization and recovery

- Offline projections are provisional. A successful local queue write gives no exclusivity. The same position revision can result from different writers. Every accepted write, including legacy ADD, MOVE and REMOVE, attaches a monotonically numbered snapshot for this household and wine to the receipt and changed rows. It covers the positions, active allocations and allocations closed by the operation. Only the latest snapshot per wine is expanded. Newer position revisions still win. The trade-off is extra journal and sync volume proportional to the number of positions and active allocations for that wine.
- During interrupted delivery, the receipt or any changed row can establish the entire transition. The client suppresses conflicting local effects and dependent actions together. A local refusal can precede the replacement checkpoint. Affected balances remain visible with a refresh message while related actions and stale recommendations are unavailable. If a provisional label may have been resolved to an existing wine and its original writer is missing, a change to the same rack for that vintage, format and color can temporarily defer the provisional quantity. Only the server can confirm the identity.
- Known-wine counts and count transfers carry the producer, cuvée, vintage, color, format, appellation and area from the original observation. The SQLite write and PostgreSQL transaction check that identity even at a position with no holding. An unstamped older observation needs a new check. Use **Count again** on the affected line, then verify the difference before posting. The other observations stay on the device. A deferred private label still uses its separate new identity.
- Retry a lost reply using the exact same ID and body. A rejected predecessor blocks its dependents. Inspect **Activity → Synchronization** for the affected device and line, including stopped requests. Restore valid access or use the existing [queue recovery procedure](inventory-conflict-recovery.md). Never clear browser storage to fix a queue. Stopping an unprocessed request cannot reverse an accepted action.
- If the reader or stream fails, keep the migrated schema, journal, allocations and queued uploads intact. Pause affected actions and restore a compatible stream and reader. Check outstanding rows by household and allocation ID. An owner should settle them from **Set aside & in transit** according to the actual bottles, including partial journeys and returns to a different valid position. Reconcile physical counts and review rejected operations before considering an older reader. A downgrade that drops allocations would lose ownership information.
- Treat a missing stream or incomplete snapshot as a delivery failure. Repair synchronization before recounting. Do not synthesize purchases or exits to reconstruct a trip.

## Verification

Run the repository CI and the database suite on a disposable local Supabase project. Run the inventory and membership acceptance commands with `CELLARMANAGER_TEST_DB_CONTAINER` set to that project's database container. Use the same migrations for a fresh installation and an upgrade from main.

| Coverage | Executable checks |
| --- | --- |
| Allocation lifecycle, counts, limits, authority, replay, undo | [PostgreSQL movements](../supabase/tests/database/bottle_movements.test.sql) |
| Concurrent writes, legacy receipts and per-wine snapshots | [PostgreSQL checkpoints](../supabase/tests/database/bottle_checkpoints.test.sql) |
| Candidate filtering, reporting, effective exits | [PostgreSQL reads](../supabase/tests/database/bottle_availability.test.sql) |
| Last bottle, last slot, competing receipts and reversals | [Concurrent transactions](../scripts/inventory/concurrent_acceptance.mjs) |
| Restart, dependency refusal, both delivery orders, local role and device changes | [SQLite and connector tests](../apps/web/src/data/powersync/bottleMovements.test.ts) |
| Preview, partial outcomes, paired discrepancies, draft recovery and keyboard geometry | [Movement components](../apps/web/src/components/MovementSheet.test.tsx) |

### Synthetic browser evidence

The independent sync test used the installed PowerSync client with scripted stream frames and RPC results. The core delayed competing checkpoints while uploads were pending. The local refusal became visible before the next checkpoint. Separate SQLite tests deliberately deliver individual rows out of order, including a later movement arriving first.

The browser used a local build with the production movement queue and PowerSync SQLite. A controlled local bridge sent inventory RPCs to disposable PostgreSQL and supplied authorized snapshots. Login, connectivity and downstream replication were simulated. Phone widths and the reduced viewport of a keyboard were emulated.

[Original count and changed wine](bottle-movements/count-identity.png) · [Refusal before refresh](bottle-movements/refusal.png) · [Destination first](bottle-movements/destination.png)

[Two-wine preparation](bottle-movements/prepare.png) · [Partial receipt](bottle-movements/receipt.png) · [Stale count](bottle-movements/count.png) · [French at 125%](bottle-movements/keyboard.png)

### Partial delivery

Three pending opening gestures use the last three bottles in one cellar. A second cellar keeps its single bottle. When the second balance arrives before the receipts, the stamped operation identifies its own prerequisites. Only the remaining withdrawal needs projecting. An unrelated writer cannot establish that dependency. An explicit refusal still blocks its descendants.

[Before, one extra elsewhere](bottle-movements/reviewed-stamp-2-1440.png) · [After, selected bottle only](bottle-movements/candidate-stamp-2-1440.png)

These are injected partial rows in the local browser. In a separate controlled stream the SDK delayed the partial checkpoints. Hosted delivery order is unknown.

A queued movement following a provisional addition checks the accepted ADD against the locked wine, including producer, cuvée, vintage, colour, format, appellation and area. An intervening change can require a fresh selection even when the quantity matches. Without an explicit source revision the last source writer must also be a dependency. A retry of a refused movement returns the original refusal. Recheck the wine and position before recording a new action.

The three unreleased migrations form one sequence. The first now declares the position marker used by the guard. Use a clean test database or upgrade from main. A test database that already recorded an earlier PR revision needs rebuilding before verification.
