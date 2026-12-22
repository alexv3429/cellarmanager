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

An offline copy of an already-installed Phase 2 application cannot be made
to display fields it never downloaded. A later Phase 3 update cannot remotely
change the code of a device that remains offline. In particular, a successful
server migration, a green sync status on another device, or a new Worker
version does not establish that every installed client has updated.

## Cutover boundary

Until an enforceable client-version barrier has been established and tested,
keep Phase 3 reservations, take-outs and trips unused while any installed
Phase 2 session can be used. The current release gate checks the backend and
the deployed stream. It does not enforce this client boundary. Do not claim
that the gate makes mixed-version displays safe.

An operational cutover must inventory all used browsers and installed app
sessions, pause inventory actions, preserve queued operations and identify
devices that cannot reconnect. On each device, reconnect under the same user,
allow pending operations to complete with their original IDs, accept the app
update and verify the actual loaded version and a completed synchronization.
Do not clear local storage, sign out to force an update, cancel or recreate
queued operations, or edit the database manually. An unreachable or still-old
device remains a release blocker for Phase 3 movement use. Older tabs and
installed app windows must also be closed or updated. Device registration
alone does not prove that every open tab runs the new version.

Only after all applicable sessions are verified may movement use start. Check
reservations and off-rack or in-transit bottles from a Phase 3 client. If a
device disconnects during the cutover or any version is uncertain, keep the
boundary in place and preserve its queue. For a late old client, pause new
movements and update that client before relying on its displayed stock.
This procedure depends on coordinated device access. It cannot guarantee the
behavior of an unknown offline device, and there is no automatic cutoff in the
current implementation. Resolve that limitation before production release.

## Evidence and limits

The local projection tests cover the version difference and preservation of
the pending operation ID. A Chromium harness opens a random local PowerSync
database with the actual Phase 2 schema, queues a synthetic removal, closes
the database and reopens it with the Phase 3 schema. It checks the pending
row and original queued ID after reopening, without connecting to a service.
Run `node scripts/inventory/transition-browser/serve.mjs` and open its local
URL. The harness requires Node 24, installed dependencies, Git history and a
Chromium browser with local OPFS support. It does not use a production URL.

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
