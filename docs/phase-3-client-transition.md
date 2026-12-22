# Phase 3 client transition

## Release status

Production remains on the Phase 2 frontend and database. Do not start a
Phase 3 production release on the strength of the database upgrade alone.
The [release preflight](release-safety.md) must pass and the owner must
authorize the release separately.

## Coexisting installed clients

Phase 2 does not download `held_quantity` or `bottle_allocations`. Its
inventory projection reports rack quantity as available even when a Phase 3
client has reserved that bottle. Off-rack and in-transit ownership is also
absent from its view. The isolated [transition test](../scripts/inventory/transition.test.mjs)
executes the actual Phase 2 projection and the Phase 3 projection on the same
synthetic states. The server still rejects a legacy withdrawal that would
spend held stock, but that does not make the older display accurate.

A confirmed Phase 3 compensation of a drinking exit is also still counted as
consumption by Phase 2; Phase 3 excludes the effectively undone exit. Pending,
rejected and unrelated compensations do not remove consumption in Phase 3.

An offline copy of an already-installed Phase 2 application cannot be made
to display fields it never downloaded. A later Phase 3 update cannot remotely
change the code of a device that remains offline. In particular, a successful
server migration, a green sync status on another device, or a new Worker
version does not establish that every installed client has updated.

## Cutover boundary

The owner has chosen a coordinated update of the limited circle of known
users, rather than an automatic version-management system. Coverage of the
installed clients is a prerequisite for a future production release and for
enabling Phase 3 movements, not a blocker for merging this stabilization PR,
isolated development, or subsequent functional work. The release preflight
checks backend and deployed stream compatibility; it cannot establish client
coverage. If coverage cannot be established, postpone production activation.

For an explicitly authorized production release:

1. Identify the users and every browser profile, installed app and open tab
   they use. Agree on a time and pause inventory actions on all of them. Record
   any unavailable or unknown installation; do not activate Phase 3 movements
   until the owner has resolved coverage.
2. For each installation, stay signed in as the same user. Reconnect and allow
   pending operations to complete, recording unresolved requests for follow-up.
   Do not clear storage, sign out, cancel or recreate operations, or edit the
   database manually. Keep their original operation IDs and payloads.
3. After the separately authorized backend and frontend release, accept the
   prompted app update and close or update every old tab and installed window.
   Open the sync panel in each running installation and compare **Loaded build**
   with the exact authorized release commit. The displayed value is embedded
   at build time, not inferred from the server. An unavailable or different
   build is not evidence of an update. A device registration does not identify
   the code loaded by each open tab.
4. Note the local time at which the correct build is visible. Reconnect and
   wait until the sync panel reports a complete synchronization later than
   that time, with the connection healthy and no unresolved pending requests.
   An older timestamp could have been persisted by Phase 2 and does not prove a
   synchronization after the update. If an operation is refused or a device
   disconnects, preserve its queue and resolve the case before activation.
5. Check existing applicable reservations, off-rack and in-transit bottles,
   and compensated consumption on a verified Phase 3 installation. Where no
   such data exists, use the isolated transition evidence; do not create test
   operations in production. Only then resume inventory actions and enable
   Phase 3 movements. If an old
   or uncertain client later appears, pause movements and update it before
   relying on its displayed stock.

This is an operational prerequisite, not a technical guarantee for an unknown
offline installation. Do not equate an otherwise passing preflight with verified
client coverage.

## Evidence and limits

The projection tests execute the actual Phase 2 and Phase 3 code on synthetic
states, including accepted, pending and rejected compensations. The Chromium
harness uses the actual Phase 2 queue and schemas, reopens the same local
PowerSync database with the Phase 3 schema and submits through the actual
Phase 3 connector to an isolated local PostgreSQL database. It drops the first
committed response and retries the original request, both with and without an
intervening reservation. After retry, a bounded write checkpoint and a synthetic two-row stream
containing the authoritative database rows pass through the actual PowerSync SDK; the test checks that local stock
and operation status converge and persist after reopening, along with the queue
and any refusal. Its local bridge replaces hosted transport and stream data;
it does not exercise the deployed PowerSync configuration, production stream
rules, provider checksums or device coverage. Run `node scripts/inventory/transition-browser/serve.mjs` and open
its local URL. It requires Node 24, Git history, local Docker and Supabase CLI,
and Chromium with OPFS. The harness creates and deletes its own synthetic
local project; it never uses a hosted URL. Each run uses a fresh project and
is single-use because the synthetic operations change its stock.

The existing
[movement tests](../apps/web/src/data/powersync/bottleMovements.test.ts) cover
reservations, off-rack and in-transit quantities, compensation, restart,
partial delivery and retries. The connector tests cover retrying an interrupted
batch with unchanged UUIDs. The database tests and concurrency suite validate
server-side stock conservation. These tests use synthetic data. They do not
prove an unattended upgrade of each physical device or hosted stream delivery.

The PowerSync database keeps the existing filename across the two releases.
The application has explicit paths that clear data when the signed-in user
changes or signs out. Avoid those paths during a queue-preserving cutover.
The PWA is configured for a prompted update, so the mere existence of a new
build is not evidence that a running installation switched versions.
