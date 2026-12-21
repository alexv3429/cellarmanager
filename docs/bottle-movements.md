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
4. Verify the publication, then publish the versioned `powersync/sync-streams.yaml` change. Verify the household-scoped allocation stream, new columns on existing tables and denial across households. Private intents and local count drafts are excluded. Check that the upgraded client receives a consistent checkpoint before relying on its totals.
5. Serve the matching web build and service worker. Refresh old tabs. Older readers cannot display off-rack stock or distinguish held stock. Server balance checks prevent old moves and removals from spending reservations. Valid legacy queued actions and receipts retain their original IDs. Check one preparation, restart, return, effective history and member read before treating delivery as complete.

## Interrupted synchronization and recovery

- Offline projections are provisional. A successful local queue write gives no exclusivity. An unreplicated confirmation can arrive before its position or allocation. The client reconciles operation identities, dependency order and per-leg revisions before applying outstanding effects.
- Retry a lost reply using the exact same ID and body. A rejected predecessor blocks its dependents. Inspect **Activity → Synchronization** for the affected device and line, including stopped requests. Restore valid access or use the existing [queue recovery procedure](inventory-conflict-recovery.md). Never clear browser storage to fix a queue. Stopping an unprocessed request cannot reverse an accepted action.
- If the reader or stream fails, keep the migrated schema, journal, allocations and queued uploads intact. Pause affected actions and restore a compatible stream and reader. Check outstanding rows by household and allocation ID. An owner should settle them from **Set aside & in transit** according to the actual bottles, including partial journeys and returns to a different valid position. Reconcile physical counts and review rejected operations before considering an older reader. A downgrade that drops allocations would lose ownership information.
- Treat a missing stream or incomplete snapshot as a delivery failure. Repair synchronization before recounting. Do not synthesize purchases or exits to reconstruct a trip.

## Verification

Run the repository CI and the database suite on a disposable local Supabase project. Run the inventory and membership acceptance commands with `CELLARMANAGER_TEST_DB_CONTAINER` set to that project's database container. Use the same migrations for a fresh installation and an upgrade from main.

| Coverage | Executable checks |
| --- | --- |
| Allocation lifecycle, counts, limits, authority, replay, undo | [PostgreSQL movements](../supabase/tests/database/bottle_movements.test.sql) |
| Candidate filtering, reporting, effective exits | [PostgreSQL reads](../supabase/tests/database/bottle_availability.test.sql) |
| Last bottle, last slot, competing receipts and reversals | [Concurrent transactions](../scripts/inventory/concurrent_acceptance.mjs) |
| Restart, dependency refusal, both delivery orders, local role and device changes | [SQLite and connector tests](../apps/web/src/data/powersync/bottleMovements.test.ts) |
| Preview, partial outcomes, paired discrepancies, draft recovery and keyboard geometry | [Movement components](../apps/web/src/components/MovementSheet.test.tsx) |

### Synthetic browser evidence

The browser used a local build with the production movement queue and PowerSync SQLite. A controlled local bridge sent inventory RPCs to disposable PostgreSQL and supplied authorized snapshots. Login, connectivity and downstream replication were simulated. Phone widths and the reduced viewport of a keyboard were emulated.

[Two-wine preparation](bottle-movements/prepare.png) · [Partial receipt](bottle-movements/receipt.png) · [Stale count](bottle-movements/count.png) · [French at 125%](bottle-movements/keyboard.png)
