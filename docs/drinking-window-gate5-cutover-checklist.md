# Gate 5 — intervention checklist (not authorization)

Status: **preparation, 6 December 2026**. The owner accepted the initial
encrypted backup and its documented limitations. Do not start maintenance,
change scheduled jobs, migrate, merge, publish or enable the shared engine
without the corresponding explicit authorization. This checklist describes a
future coordinated window, not a claim that one has begun.

## Scope and approvals

- Project: verify `cellarmanager-v02-dev` and the linked reference again.
- Database candidates: 49 ordered migrations from `20261130130000` to
  `20261205140000`; the complete filenames are in the
  [closure assessment](drinking-window-gate5-closure-assessment.md). No seed,
  role alteration, household mapping, profile publication or engine switch
  is authorized by the migration list.
- Separately request authorization for a defined maintenance/write-control
  plan, the exact migration set, owner-led PR merge/frontend deployment,
  and the single real pilot. The **pilot publication and shared-engine
  activation are coupled** by the current window publisher and need one
  explicit authorization covering both effects. Never publish fiction.
- Recheck and record the precise Git commit, remote migration ledger, ordered
  dry-run, file hashes, Worker version and all PR checks immediately before
  seeking approval. Stop on differences, unexpected remote-only migrations,
  seeds, role actions, new jobs, active shared version or enabled engine.

## Device coordination

The household's device registry records browser registrations, not physical
devices. Read-only inventory on 6 December showed many repeated registrations,
including Safari on iPhone, Chrome on Mac and registrations of another member.
Last registration contact is **not** evidence that its offline queue is empty.
The owner should identify the browsers and installed apps actually used to
write, including the other member's devices and older/offline devices. Do not
revoke registrations or edit cellar data as part of this inventory.

For each real browser/app and account, open the official app, connect to the
network, check the header and **Activité → Synchronisation**, and record whether
there are pending requests, errors or rejected actions. The displayed queue is
bounded; a hidden or unavailable device cannot be declared empty. Resolve any
exception deliberately, preserving the original operation and receipt. Do not
sign out, switch account, clear site data, reinstall, revoke a device or reset
PowerSync while there is unresolved work. Once checked, users agree not to
make further changes until the explicit all-clear. If an unknown device might
contain unsent operations, the zero-loss boundary is not established; stop
and agree the risk and safe handling before proceeding.

## Concurrent writers — plan, not an active maintenance mode

1. Inventory all writers again: user devices/direct APIs, the two observed
   PostgreSQL scheduled jobs and the Cloudflare Worker cron. The deployed
   Worker source associated with the previously recorded official build uses
   `*/15 * * * *` and runs both research/profile publication processing and
   temporary-photo cleanup. It can write even when users are inactive.
2. Record prior pg_cron job IDs, names, active states and schedule metadata,
   without extracting command texts or secrets. Subject to a separately
   approved and locally rehearsed procedure, `cron.alter_job(..., active :=
   false)` can pause the two **identified** jobs without deleting them; wait
   for already-running work to finish and verify status. Later restore exactly
   their prior states and check health; never blanket-disable unrelated jobs.
   On 6 December, in the network-isolated synthetic role-test cluster only,
   two `select 1` jobs were created, paused with `cron.alter_job`, checked
   inactive with their schedule/command unchanged, resumed and checked active
   again. This tests the metadata transition, **not** production permissions,
   completion of already-running jobs or a global write freeze. The isolated
   container was stopped afterwards and nothing was deleted.
3. There is no verified application-wide write freeze or proven safe pause of
   the Cloudflare trigger in the current plan. Cloudflare says cron trigger
   configuration changes can take up to 15 minutes to propagate, and a
   scheduled invocation can run up to 15 minutes. A temporary trigger change
   may affect the deployed Worker and requires a separately reviewed,
   reversible procedure and explicit approval. Do not assume changing a
   schedule instantly stops an in-flight job. Verify the actual deployed
   configuration and quiet period; if a reliable boundary cannot be shown,
   stop rather than label the window write-free. Sources: [Cloudflare cron
   triggers](https://developers.cloudflare.com/workers/configuration/cron-triggers/),
   [Cloudflare limits](https://developers.cloudflare.com/workers/platform/limits/),
   [pg_cron reference](https://github.com/citusdata/pg_cron).
4. Drain in-flight requests and check operational status without logging
   sensitive payloads. Never weaken permissions, authentication, RLS or device
   registrations to simulate maintenance. Coordinate the real users as well as
   scheduled writers; no single browser setting can block all offline edits.

## Cutover backup and rehearsal — immediately before intervention

Once devices and the approved writer-control plan are ready, take a **new**
single-snapshot PostgreSQL export, inventory separately scoped roles and
external assets, encrypt locally with the owner's password-manager secret and
copy only the encrypted artifact to the approved private Drive folder. Confirm
permissions and cloud SHA-256; retrieve independently, unlock without exposing
the secret and restore into a fresh isolated database with no external jobs.
Compare ledger, all 281-window draft/evidence/reviews, protected household data,
owners, ACL and RLS fingerprints. Note the historical `public` schema default
grant difference and reproduce it only after comparing source privileges.

Apply the exact 49 candidates **only to that fresh local restore**, run the
focused publication/hierarchy/security tests and before/after fingerprints,
and record CI including pg_cron and concurrency checks. If this rehearsal,
backup, Drive retrieval, restore, fingerprint, permissions or compatibility
check fails, stop; do not use an older backup as an equivalent substitute.
Because no maintenance is yet authorized, no claim of an active coordinated
write-free period or immediate pre-intervention backup is made today.

## Execution and stop conditions

After the owner explicitly approves the actual maintenance and exact migration
set, recheck project identity, authorized scope, migration hashes, clean
dry-run, fresh backup/rehearsal, active-job state, runtime switch, user-device
status and required CI. Stop on any mismatch, device queue/error, unknown
writer, unverified restore, stale preflight, migration failure or unexpected
data/permission change. Do not repair production or resume writers blindly;
record the last known state and obtain direction. After a successful migration,
verify the ledger, data and privileges, old frontend, logs and switch before
the owner separately decides on merge and the automatic frontend deployment.
Only after explicit joint approval of the one-window pilot **and** runtime
activation may that coupled publication action be performed. Finish with
desktop/iPhone postflight, carefully restore previously paused jobs to their
prior state, reconcile devices and announce all-clear.
