# Gate 5 — recovery and maintenance plan

**6 December — real encrypted backup restored locally, no production deployment.**
The owner authorized one real backup and personally entered the encryption
passphrase into macOS after saving it in their password manager. PostgreSQL
17.6 `pg_dump -Fc` produced a single snapshot of `public`, `private`, `auth`,
`storage`, `capture_guard` and `supabase_migrations`, via the project's session
pooler. Roles and non-secret operational inventory were collected separately
and do not share that transaction. The exact hosted PowerSync stream and full
cron commands remain outside the archive; an attempted export of full cron
commands was rejected by the safety reviewer because they could contain
sensitive material, and no indirect export was attempted.

Before encryption, the snapshot was restored to a new local database. Nineteen
data fingerprint sets matched the live observation, including the 281 draft
windows and their evidence/reviews. Schema, relation, function and policy
ownership/security fingerprints matched after normalizing access control lists
and search paths and restoring the original `PUBLIC` schema usage permission
in the local test database only. Extensions were created locally and triggers
were disabled only for local loading. This is not a full service recovery.

The owner-controlled AES-256 image was copied to the private Drive folder;
cloud metadata reported owner-only access and the same SHA-256 as the local
encrypted image. The owner downloaded it directly from Google Drive after the
automated browser was blocked, then copied it to a private local test directory.
The downloaded file's SHA-256 matched the original and the cloud metadata;
its mounted source was explicitly verified to be that downloaded copy, and
all 15 files matched the embedded manifest. A second new local database was
restored from that mounted copy. All 19 data fingerprint sets and all four
normalized ownership/ACL/policy fingerprint sets matched the recorded
pre-encryption baseline, after the same documented local-only `PUBLIC` schema
grant and extension setup. The ledger contains 182 migrations through
`20261129120000`; 282 reference rows include the 281-row draft, with 696
evidence links and 413 reviews.

This verifies the logical database archive, **not** complete disaster recovery.
The reused local PostgreSQL cluster's `powersync_role` exists but does not
allow login, while the separately archived production role definition has
`LOGIN`; roles were deliberately not reapplied because they affect the whole
shared local cluster. A subsequent role-only rehearsal in a **separate Docker
cluster with network mode `none` and no published ports** successfully applied
the archived role file and restored `powersync_role` with `LOGIN`,
`REPLICATION`, `BYPASSRLS` and `INHERIT`; a locally created dummy
`supabase_realtime_admin` supplied a managed role missing in that test image.
`SET ROLE` succeeded. The archived role had no password. A synthetic password
was then set **only in that isolated cluster**; its test-only host
authentication was tightened to SCRAM, a connection with the synthetic
password succeeded and an incorrect one was rejected. The real PowerSync
credential and hosted service reconnection were not tested. No other cluster
or production role was modified. The test container was stopped, not deleted,
after the rehearsal.

The copy mounted without a fresh password prompt on this Mac. The owner
confirmed that the password-manager entry is accessible on the iPhone, without
sharing its value; opening the backup using that entry on a separate device was
not tested. Auth/Storage service
configuration, actual hosted streams, cron commands and offline queues are
not proven recoverable from this archive. There are also local plaintext
staging files and test databases, access restricted to the local user.
No production migration, maintenance, publication, activation or merge took place.

### The `public` schema permission in the local restore

The source database granted `USAGE` on schema `public` to PostgreSQL's
`PUBLIC` pseudo-role. In the clean test database the built-in empty `public`
schema was dropped and recreated from the dump, and its default `PUBLIC` usage
was not recreated automatically. Restoring that one grant **inside the test
database only** made normalized schema fingerprints match. `USAGE` allows
object-name lookup; it does not by itself grant table reads, writes or bypass
row-level security. During any real recovery compare the source's intended
effective grants, object permissions and RLS before applying a grant; do not
grant or revoke it blindly on an existing Supabase project.

### Two scheduled jobs: evidence and recovery

Read-only production metadata showed both enabled with schedule `* * * * *`
(once per minute). Their actual command texts were **not retrieved or compared**:
an export was denied because such texts can contain secrets. No indirect
query or other circumvention was attempted. The following expected functions
and limits come from repository migrations, not inspection of live commands:

| Job | Expected function and responsibility | Rebuild dependency |
| --- | --- | --- |
| `cellarmanager-maturity-enrichment` | `public.process_maturity_enrichment_jobs('database-cron', 100)` processes a bounded queue and updates maturity/storage projections. | `pg_cron`, the function and maturity tables from `20260822090000_maturity_projections.sql`, later migrations and their grants. |
| `cellarmanager-pairing-profiles` | `public.process_pairing_profile_jobs('database-cron', 100)` computes queued wine pairing profiles independently of inventory writes. | `pg_cron`, the function and pairing/enrichment tables from `20260825090000_pairing_projections.sql`, later migrations and their grants. |

For recovery, first verify the restored migration ledger, compatible `pg_cron`,
functions, grants, job owner, schedules and queues in an isolated target with
network and external jobs disabled. The repository migrations show how the
jobs were registered; do not replay entire historical migrations against an
existing populated database. If live command text must be compared, have the
owner review it in a trusted admin interface, redact any credential and decide
separately how to retain or recreate it. Only after separately authorized
deployment, schedule precisely one reviewed job of each name, verify execution
and errors, and avoid publishing or changing inventory. The presence of job
names and schedules alone does not establish that the current live bodies
match the repository.

Status: **preparation only, 6 December 2026**. No production maintenance,
migration, publication, activation, merge or paid subscription is authorized
by this plan. A local PostgreSQL restore is not a full service recovery.

## Inventory: what exists, what to retain, what can be rebuilt

| Component | Observed use or evidence | Recovery material and limits |
| --- | --- | --- |
| PostgreSQL | Supabase project `cellarmanager-v02-dev`; household, reference, Auth and Storage metadata; migrations; row-level policies; functions and triggers. Two scheduled database jobs. | Preserve a consistent logical database snapshot including relevant custom and managed-schema data, migration ledger, permissions, indexes, functions, policies and extension inventory. Also capture custom role definitions and grants separately: database dumps are not cluster-wide role backups. Rebuild code from the exact commit only after comparing the actual ledger; do not assume production is identical to migrations. Managed objects and extensions require special handling on a new Supabase project. |
| Auth | Six user accounts observed; application relies on Supabase Auth and email. | Auth rows include sensitive password hashes and identities. Preserve in the encrypted SQL backup; inventory Auth configuration, redirect URLs, providers, SMTP and JWT signing configuration separately, without secret values. A replacement project's keys, sessions, provider credentials and mail settings cannot be assumed identical; users may need to sign in again or reset credentials. Test recovery in a separate project before promising continuity. |
| Storage | One private `capture-labels` bucket, zero object rows at the inventory instant; label capture actually uses Storage. | Record bucket configuration, policies and object inventory; SQL contains metadata, not object bytes. Recheck at cutover and copy any actual objects via the Storage API to protected off-site storage, with a manifest/checksums. Do not write Storage metadata or objects directly via SQL. Temporary photo retention and concurrent cleanup make the cutoff important. |
| Vault and encryption | Zero Vault secret rows observed; no secret values inspected. | Record that result again before backup. Vault data and its root key are distinct; a logical dump alone cannot decrypt secrets in a new project. If Vault or encrypted columns are used later, establish a separate owner-controlled key recovery method before the source becomes unavailable. Never copy a root key into the repository or overwrite another project's key without a separately reviewed plan. |
| PowerSync | Active `pgoutput` logical slot; `powersync` publication. Hosted dashboard shows healthy source connection, active Sync Streams version 6 (`caeb`), deployed 22 November, and Supabase Auth enabled. Local-first clients maintain pending stock operations. Repository contains `powersync/sync-streams.yaml`, explicitly described there as a development rule based on an earlier active rule, not proof it equals hosted version 6. | Retain a protected, verified copy or export of the **actual hosted** streams/rules, connection settings and credential recovery procedures; compare to the repository. Record publication/table membership, slot status and versions. Slots and service state are operational infrastructure, not guaranteed restored by SQL. Recreate/reconnect only after a separately reviewed resync procedure. Local queued writes exist on each device, not in a server backup. |
| Cloudflare | Official Worker version `2a6b9ea7-030b-4ed4-82cb-e2f534fda204`; code/config and scheduled Worker trigger in repository, AI binding. A separate old test Worker also has a scheduled trigger. Required production secret **names** observed: `SMTP_PASSWORD`, `SUPABASE_SECRET_KEY`, `SUPABASE_URL`, `TAVILY_API_KEY`. | Retain commit, build settings, routes, bindings, schedules and deployment version. Preserve or regenerate required secrets through the owner's existing protected credential system; their values cannot be read back from Cloudflare. Worker versions do not back up external services or stored data and have retention limits. Verify build-time frontend configuration separately and use the four-task [writer-control runbook](drinking-window-gate5-automatic-writers.md). |

Observations are read-only and time-specific, not proof of all settings.
Scheduled jobs, Worker cron, uploads, direct APIs, old clients and administrators
are potential writers. Before any incident or cutover, inspect their current
configuration without logging credentials. Sources: [Supabase backup and
restore](https://supabase.com/docs/guides/platform/migrating-within-supabase/backup-restore),
[Supabase backup scope](https://supabase.com/docs/guides/platform/backups),
[Cloudflare Worker secrets](https://developers.cloudflare.com/workers/configuration/secrets/)
and [Worker versions](https://developers.cloudflare.com/workers/versions-and-deployments/).

## Protected backup: procedure and historical evidence

The 6 December schema/data exports were restored to local PostgreSQL; 19
aggregate fingerprints including 281 draft windows matched, before and after
49 migration rehearsals. Those exports are separate snapshots, owner-only but
not verified encrypted or off-site; they are **not** a complete recovery point.
An AES-256 macOS disk image containing only a fictional file was independently
created, opened read-only, compared by SHA-256 and detached. This tests that
mechanism, not encryption, off-site storage or recovery of the real backup.
A PostgreSQL 17.6 `pg_dump -Fc` of those six schemas was also taken in one
snapshot of the already restored **local** baseline and restored to a new
isolated local database; all 19 data fingerprints matched. Its restore used
`--no-owner`, locally prepared extensions and disabled triggers for data load:
it therefore did not prove correct ownership, permissions, production
connectivity or complete platform recovery. The subsequent real backup and
restores are recorded above and supersede that earlier local-only rehearsal.

**6 December — independent Drive transport test passed, fictional data only.**
The owner designated the private Google Drive folder
`Mon Drive/CellarManager/Backups/Production`. Its Drive metadata showed it
unshared with the owner's account as the sole permission. A newly generated
test image, containing only a non-sensitive fictional file, was encrypted with
AES-256 and copied into the local Google Drive for desktop folder. Drive's
cloud listing subsequently returned it under the intended folder; the file's
cloud permissions were owner-only, and its reported SHA-256 matched the
original image. The cloud file was downloaded using the Drive connector, not
read through the synchronized mount. Its SHA-256 matched, macOS image metadata
confirmed `Encrypted: true` and `Encryption: AES-256`, and after read-only
mount the decrypted file matched the original byte-for-byte. The mounted image
was detached. The cloud test file remains in the folder, clearly labelled
`test-fictif`; its temporary test password is unrelated to any real backup.
This historical test verified the transfer and recovery path for a small
synthetic artifact. The separately authorized real backup now also exists in
Drive, as recorded above; no credential values were sent with it.

Before a future authorized cutover:

1. The owner selected the private Drive folder tested above. Before the real
   backup, recheck access, retention, capacity, and recovery from another
   device or session; the independent download was on this Mac, not an
   independent device or account-recovery test. The owner authorized this
   backup only; seek appropriate authority for future backup transfers.
   Choose an owner-controlled strong image passphrase and keep it in the owner's
   password manager separately from the encrypted backup. Never put it in chat,
   shell history, logs, the repository or beside the encrypted image.
2. Coordinate and drain devices and writers as below. Use a single `pg_dump`
   custom-format data-and-schema snapshot, with a client version compatible
   with the server and explicit selection of `public`, `private`, `auth`,
   `storage`, `capture_guard` and `supabase_migrations`; examine whether
   other schemas and extension objects are needed. A single `pg_dump` snapshot
   is consistent within PostgreSQL, but does not atomically include Storage,
   roles, remote service configuration or offline device queues. Record exact
   command scope, software versions, start/end time, privilege errors and
   extensions. Never expose a database URL/password in terminal output or
   process arguments; use a restricted temporary credential mechanism.
   The actual hosted dump and local restore were rehearsed on 6 December as
   above; managed-service reconstruction and credential recovery remain unproven.
3. Capture custom roles/grants and needed non-secret configuration separately;
   inventory Storage objects and export actual bytes through the Storage API.
   Include manifest and checksums inside an AES-256 encrypted image created
   locally, then copy only the encrypted artifact to the selected destination.
   Verify the destination copy's checksum, retrieve it independently, unlock it
   using the owner's recovery secret and compare all included files. Limit
   plaintext staging to owner-only locations; handle retention and secure
   cleanup explicitly rather than assuming ordinary deletion erases data.
4. Restore the retrieved SQL snapshot and role/grant materials to a **fresh,
   isolated** test target without touching production. Compare ledger, schema,
   grants, data hashes, 281 draft windows and evidence/reviews, and run tests.
   Restore object copies and service configuration in a separate, controlled
   rehearsal where available. Do not redirect real PowerSync, mail, crons,
   webhooks or Cloudflare traffic to a test restore. Record successes and
   exclusions. PostgreSQL-only success does not prove Auth, Storage, PowerSync
   or the official service can be recovered end-to-end.

An encrypted off-Mac logical database copy has been retrieved and restored
locally. **Complete service recovery remains unproven**, including PowerSync
credential and other service checks above. Free-tier logical export can be a
building block, not a promise of point-in-time recovery. Supabase reports no
scheduled backups on the current Free plan and PITR disabled. Alternatives if
the required RPO/RTO cannot be achieved include an independently operated,
tested encrypted backup strategy or separately evaluated managed backup/PITR;
either needs a clear cost and security decision, never an automatic purchase.

## Maintenance and offline writes

There is no verified application-wide maintenance/write-freeze control in the
current implementation. A banner or disabling the frontend alone is not a
barrier: older/offline clients, direct APIs, scheduled jobs and in-flight
requests can still write. Changing user roles or revoking devices can convert
queued requests into blocked operations and is not an acceptable shortcut.

For a proportionate, coordinated window, announce the interval, list every
known device/account, bring each online, let it finish syncing, and inspect
**Activity → Synchronization** for its queued or rejected operations. Resolve
exceptions deliberately without cancelling or reissuing operations just to
make a counter zero. Confirm each device is current, then ask all users not to
edit until the all-clear. Inventory and, only if separately authorized, safely
pause scheduled/automated writers; wait for in-flight transactions and verify
the intended write boundary before and during the snapshot and migration.
If the boundary cannot be demonstrated, do not claim a consistent full-service
cutoff or proceed under a zero-loss assumption.

An unavailable device may contain unique operations invisible to the server.
Record it as unverified, preserve it and do not claim its queue is empty. Do
not sign out, switch account, clear browser/site data, reinstall, revoke the
device, recreate its local database or use `disconnectAndClear`: the app's
sign-out/account-change paths clear local storage. After service recovery,
reconnect each device carefully and reconcile original operation IDs and
server receipts; accepted exact retries are designed to be idempotent, while
real conflicts may be rejected and require human review. Restoring a database
to before an accepted receipt can remove the evidence needed for deduplication:
do not blindly replay a queue against that state. Device loss, browser data
eviction, unobserved offline edits and untested server-state rollback prevent a
blanket zero-loss guarantee. See [inventory recovery](inventory-conflict-recovery.md).

### Owner's device checklist before any authorized migration

1. List all users and devices, including old phones, browsers and installed
   web apps. Agree a time when nobody makes changes; an unavailable device is
   explicitly marked unknown, never silently counted as synchronized.
2. On each device, open the existing signed-in account and each relevant
   household. Connect to the network; wait for the header to say up to date.
   Open **Activité → Synchronisation** and check queued changes and errors,
   including the account-wide queue. The list is bounded to 100 requests, so
   a clear visible list alone is not proof of an arbitrarily large empty queue.
3. If an operation is pending, leave the app and device intact and let the
   normal upload finish. For a rejected or blocked operation, inspect the
   original result and current stock; do not cancel, re-enter or compensate
   automatically. Never sign out, switch account or clear browser data with
   unresolved work. Confirm the user's final decision on each exception.
4. Record device, account, household, time, pending/error status and any
   unavailable devices without saving private operation contents in public
   logs. Only once the operator has verified the write boundary, take a fresh
   backup and proceed under the specific production authorization. No UI
   currently enforces that all future offline edits stop; coordinated behavior
   is a precondition, not a technical guarantee.
5. After postflight and all-clear, reconnect devices gradually. Verify receipts,
   stock, synchronization and conflicts using original operation IDs; never
   reset a local database merely to make synchronization appear successful.

## Service recovery runbooks — isolated rehearsal first

1. **PowerSync:** Preserve the actual hosted Sync Streams v6 and its revision,
   connection parameters, source publication/table membership, client Auth
   settings and owner-managed credential recovery procedure; the YAML in this
   repository is only a development example. In a separate environment, restore
   SQL, create required cluster roles with the exact archived privileges, and
   obtain or safely reset a role password via the owner's credential process.
   Recreate/verify the logical publication and the provider-supported source
   connection and replication slot; do not manually advance or drop a live
   slot. Restore the reviewed hosted stream configuration and JWT verification
   (including current issuer/keys and audience), then test connection,
   replication lag, household isolation and synthetic offline uploads. Restoring
   a service or reinitializing a slot can trigger a resnapshot and does not
   restore unsent operations on absent devices. Never repoint the actual service
   to an isolated test database. [PowerSync Sync Streams](https://docs.powersync.com/sync/streams/overview).
2. **Supabase Auth:** The SQL archive includes Auth data, not the hosted Auth
   service settings, provider credentials or signing-key continuity. Record
   non-secret settings, permitted URLs, providers, SMTP and JWT key strategy;
   keep credentials in the owner's manager. In an isolated replacement,
   follow Supabase's managed-schema guidance and verify grants, Auth sign-in,
   token validation, password reset and invitation email using test accounts.
   A new project can have different signing keys and users may need to sign in
   again. Do not copy production credentials or enable real mail in a test.
3. **Storage:** The snapshot includes metadata and policies, not object bytes.
   Recount the private bucket and verify retention at each backup. If files
   exist, back them up separately and restore them through the supported
   Storage API, checking object hashes, bucket privacy and RLS in isolation.
   Current inventory showed no objects, not a permanent guarantee. See
   [Supabase backup scope](https://supabase.com/docs/guides/platform/backups).
4. **Cloudflare:** Record the currently serving Worker version, build inputs,
   domain/routes, AI and assets bindings, schedule and required secret names;
   retain secret recovery/rotation procedures in the owner's manager. Rebuild
   the matching known commit in an isolated preview with fictitious services,
   then verify identity, auth, label recognition and scheduled work without
   sending real messages. In an actual incident, use a previously verified
   compatible version only after authorization; a Worker rollback does not
   rewind PostgreSQL or other bound services. [Cloudflare rollback limits](https://developers.cloudflare.com/workers/versions-and-deployments/rollbacks/).

None of these service procedures has been exercised end to end against a
replacement hosted project; they are recovery instructions, not proof of a
measured full-service recovery time or of secret availability.

## Local cleanup proposal — inventory only, nothing deleted

As of 6 December these owner-only paths include copies of real user data; sizes
are approximate and can change. They must not be committed or shared.

| Target | Contents | Proposal after separate approval |
| --- | --- | --- |
| `/private/tmp/cellarmanager-real-backup-20261206.1nFlY1` | 19 MB plaintext export, role/config inventory and hashes used to create the verified encrypted archive. | Delete only after the owner accepts the recovery evidence and confirms no further local rehearsal needs this staging copy. |
| `/private/tmp/cm-gate5-preflight-20261206.XqwsdJ` | 127 MB earlier plaintext exports, comparison files and local single-snapshot test. | Review and remove only the explicitly identified files after their evidence and hashes are retained. |
| `~/Library/Application Support/CellarManager Backups/gate5-2026-12-06` | 108 MB earlier owner-only plaintext schema/data export. | Treat as the owner's retained backup, not disposable scratch; ask explicitly before changing it. |
| Local PostgreSQL databases `cm_gate5_baseline_20261206_a`, `cm_gate5_rehearsal_20261206_a`, `cm_gate5_consistent_restore_20261206_a`, `cm_backup_restore_preflight_20261206_b`, `cm_backup_restore_cloud_20261206_c` | Five separate test databases with restored private data, roughly 203–235 MB each. | Keep while additional comparison or migration rehearsal is needed. Later resolve exact database names and disconnect sessions; delete only with explicit approval. Do not reset the shared cluster or other databases. |
| Docker container `cm-gate5-role-check-20261206` | Stopped, network-isolated synthetic role test; no user data. | Remove later if approved; it is not the shared acceptance database. |
| `/private/tmp/cellarmanager-cloud-restore-20261206.hp0aRh` and `/private/tmp/CellarManager-production-20261206-1nFlY1.dmg` | Encrypted image copies and non-secret comparison hashes. | Keep until the cloud copy, password and recovery plan are accepted; choose retention separately from deleting plaintext. The original owner-downloaded file and Drive copy are not cleanup targets. |

No image from this backup remained mounted when checked. This inventory covers
the paths and test databases identified in this work, not an exhaustive audit
of every historical local backup. Conventional deletion is not a secure-erase
guarantee on SSDs or snapshots; do not promise it. No cleanup is performed by
this document.

## Incident decisions and estimated recovery

Estimates are rough planning ranges, **not measured guarantees**; increase
them if diagnosis, credentials, data reconciliation or vendor support is needed.
Record the incident start, deployed commit, exact ledger, worker/version,
runtime state, write boundary and affected operations. Pause further changes;
take a protected forensic snapshot when safe. Every production correction or
restore needs separate authority.

| Scenario | First response and recovery | Planning estimate |
| --- | --- | --- |
| Migration fails partway | Stop, inspect ledger and schema to establish exactly what committed; take no automatic repeat or ledger edit. Rehearse a targeted forward/compensating fix against a matching isolated copy, then authorize and apply only the reviewed fix. | 30 min–several hours, depending on diagnosis. |
| Migration succeeds but regresses | Keep data and stop the rollout; determine whether the regression is schema, reader or data. Prefer a tested forward fix or a narrowly scoped reversible function change. Review switch consequences and any intervening writes. | 30 min–several hours. |
| Frontend incompatible | If the recorded prior Worker version is still available and compatible with the new schema, separately authorize its deployment; otherwise rebuild the known compatible commit and bindings. It cannot undo database changes. | Roughly 15–60 min once verified. |
| Data loss or corruption | Stop writers; preserve current data and logs. Restore the independent backup to an isolated project, compare affected rows and plan a selective repair with provenance and permissions. Full restore only as a last resort after approval. | Several hours or longer; full-service RTO not yet measured. |
| Writes after backup or offline during incident | Preserve server journal/receipts and all device queues. Compare by original operation ID, payload and authoritative outcome; reconcile accepted, rejected and pending separately. Do not replay all local changes or overwrite newer state. A restored server may lack accepted receipts: preserve and reconstruct them only with a reviewed incident plan. | Unbounded until every device and affected write is reviewed. |

## High-priority operational backlog — after Gate 5

- **Diagnose and resolve recurring Worker/Supabase 401s.** The owner accepted
  proceeding on 7 December with this known anomaly, not a finding of root
  cause. The official Worker's profile-revision publication and temporary-photo
  cleanup endpoints have each received intermittent 401 responses; its research
  cycle can abort and cleanup may fail without the entire cron reporting an
  error. A separately deployed historical test Worker consistently fails at
  timestamps coinciding with 401 calls to a legacy research publication
  endpoint; this is correlation, not request-level attribution. Investigate
  safely using least-privilege diagnostics and redacted identifiers: determine
  the authentication failure and whether it is related to JWT timing, rejected
  or misconfigured credentials, or another cause; do not assume any one cause.
  Correct the confirmed cause under a separate reviewed change/authorization,
  without exposing credentials or weakening authentication. Verify repeated
  successful natural scheduled runs of both official branches, actual cleanup
  behavior with appropriate synthetic data, pending/retry effects, and alerts.
  The Gate 5 PR's Worker source is unchanged relative to the official release
  and is not a demonstrated fix. The historical test Worker and its schedule
  require their own owner decision; do not delete the Worker.

## Ordered release and pilot

Follow the [deployment runbook](drinking-window-gate5-deployment.md): establish
and test recovery and the coordinated write boundary; refresh backup and
rehearsal; authorize and apply the exact migrations; verify schema, data and
old frontend; the owner then decides whether to merge/deploy the new frontend;
verify it. A separately authorized **single** pilot publication both publishes
the selected real window and enables the shared window runtime atomically.
Only then perform the authorized official user/curator and physical-iPhone
postflight. The fact-only publisher behaves differently: it preserves a disabled
switch and advances its version only if already enabled. Never infer the
window-publisher behavior from that fact-only path.

The coupling is directly visible in
`20261130230000_drinking_window_selective_publication.sql` and
`20261201190000_common_library_window_fact_release.sql`; both window paths set
`private.drinking_window_runtime_switch.enabled=true`. The fact-only behavior
is in `20261201160000_common_library_fact_atomic_release.sql`. Migration alone
does not publish or turn the switch on. A reference restoration and emergency
disablement remain distinct incident actions and can have different effects.
