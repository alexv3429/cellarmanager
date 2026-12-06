# Gate 5 — deployment record and operational runbook

**Owner decision, 6 December:** The first encrypted PostgreSQL backup and
documented recovery limitations are accepted. Full disaster-recovery testing
and recurring encrypted backups are recorded as operational follow-ups, not
additional indefinite Gate 5 requirements. This acceptance does not waive a
fresh verified cutover backup, coordinated write boundary, stop criteria or
explicit production authorization.

**Later on 6 December:** An owner-authorized single-snapshot PostgreSQL export
was encrypted and stored in private Drive, independently downloaded, checked
and restored to a new local database. Data and normalized ownership/ACL/policy
checks matched. This is not a full service recovery: the separate-cluster role,
hosted PowerSync, Auth, Storage, cron and offline-write recovery limitations are
listed in the [recovery plan](drinking-window-gate5-recovery-plan.md). A fresh
cutover backup and explicit production authorizations are still required.

**Current preparation, 6 December:** The read-only remote ledger and dry run
identified 49 pending migrations; all 49 were rehearsed on a restored local
copy. The [closure assessment](drinking-window-gate5-closure-assessment.md)
records data-integrity and compatibility evidence and the important limits of
the SQL export. Supabase reports that the current plan has no scheduled
project backups and point-in-time recovery is disabled. A complete recovery
strategy is not yet demonstrated. Mac ergonomics are accepted; physical
iPhone acceptance is outstanding. The former one-migration procedure below
is retained solely as historical evidence and **must not** be followed for
the next release.

## Proposed next deployment — authorization required

1. Recheck the accepted recovery strategy and its exclusions, including
   assets and writes not captured by a database backup. Refresh the protected export,
   verify its restore to an isolated copy, and repeat preflight and rehearsal
   for the exact release immediately before deployment. An export made on a
   prior day is not an immediate pre-deployment recovery point.
2. Verify the project, official Worker, migration ledger and dry run. Stop if
   the 49 candidates, their contents, runtime state or deployment differ from
   what was reviewed. Obtain explicit authorization for the exact migrations.
3. If authorized, apply only that set; verify ledger, protected-data
   fingerprints, permissions, app logs and runtime off / no active reference.
   Stop on anomalies. Merging and the frontend deployment are separate actions:
   agree their timing and obtain the owner's authorization; do not merge on
   their behalf. The deployment reads the repository's Cloudflare cron, so a
   merge can recreate a trigger temporarily removed for write control. Finish
   database postflight, close the paused-writer boundary and restore the saved
   job states before any separately authorized merge. Verify the Worker and
   trigger list again after the automatic deployment and its propagation; see
   the [automatic-writer runbook](drinking-window-gate5-automatic-writers.md).
   If a continuous pause across deployment is necessary, stop and agree a
   separately verified procedure; deleting a recreated trigger afterwards
   leaves a race. Validate the official frontend against the migrated schema.
4. Pilot publication and runtime activation are not implied by schema
   migrations or merging. **The window-publication operation activates the
   shared engine in the same transaction.** Present the precise pilot and its
   cross-user impact, and obtain explicit authorization for both effects as
   one operation. Never publish synthetic material. Afterwards, organize owner validation on
   desktop and physical iPhone, including user and curator flows.
5. On failure, stop. A frontend rollback, a reviewed compensating schema
   change, a version restoration or a database restore are different actions;
   select one only after diagnosis and separate authorization. A database
   restore can discard subsequent writes and requires a separately rehearsed
   incident plan; deleting ledger entries is not a rollback. The historic
   function-only rollback below covers only its specified old functions, not
   these 49 migrations.

**Update 2 December:** the one-migration procedure below is a historical
record of the already authorized 30 November operation, not the next
deployment procedure. The [current closure assessment](drinking-window-gate5-closure-assessment.md)
records the 46 migrations observed pending then, the three later local UX
read-function migrations, current
limitations, pilot scope and new authorization/backup/rollback checklist.
No additional production operation is authorized by either document.

This is the sixth and final planned drinking-window PR. Gate 5 is **not yet
complete**. This record concerns the generic feature, not matching a particular
cellar or increasing real-profile coverage. Never publish synthetic advice to
real users, alter household wines, enable a switch or publish real profiles as
an incidental part of these checks.

## What is actually live — 30 November 2026

- PR #231 was merged as `6c01bac0990e1e199aa2a9eb3c13b02df137c1e6`.
  The official worker automatically deployed immediately after that merge;
  deployment `2a6b9ea7-030b-4ed4-82cb-e2f534fda204` is serving a frontend
  containing the new curator and previous-version interface. The signed-in
  curator administration and publication screen were opened read-only.
- Before deployment, the linked `cellarmanager-v02-dev` migration ledger and
  `db push --dry-run` agreed that only
  `20261129120000_drinking_window_restore_previous_version.sql` was pending.
  This migration is now applied, as recorded below. A web regression test
  also verifies that the frontend handles the preceding schema response.
- The shared runtime switch is off and no shared reference version is active.
  Thus **the app is not yet serving shared profile-based recommendations**.
  Applying the migration alone changes neither this switch nor publication.
  Existing model estimates remain a labelled transition, not shared advice.
- Local Supabase CLI: **2.117.0**. No remote schema, wines, holdings,
  profiles, permissions, runtime switch or publication were changed during
  the initial preflight; the authorized schema change is recorded below.

## Authorized migration — 30 November 2026

The owner authorized exclusively migration `20261129120000`, with no profile
publication, runtime activation, cellar data changes or automatic PR merge.
The linked project was confirmed as `cellarmanager-v02-dev` and two dry runs,
including one immediately before application, listed this one migration and no
seeds or roles. Before the push the preflight showed both previous-version
functions on their old behavior, no active shared reference, the runtime off,
anonymous execution denied and the emergency switch restricted to service role.

A fresh protected backup was made under
`/private/tmp/cellarmanager-gate5-production-20261130.HME3o5/` (directory
mode 0700, files mode 0600), and successfully restored into a new isolated
local database `cm_gate5_backup_verify_20261130`. Its restored checksums for
wines, holdings, reference rows, reference versions and the runtime switch
matched the live preflight exactly. The fresh clone also accepted the migration
and returned the expected two-function privileges. The schema export SHA-256
was `dfc55949672364e19394eccbb609961fe22a18a1849da8f273d07e8375e8d401`;
the data export SHA-256 was
`741c15b0928a471c51d5e806e6d10f484f480d1987ed6746f5a0b0ae70563e6d`.
The separate-dump, temporary-storage and scope limitations below still apply.
The data-only export warned about circular foreign keys; the isolated restore
completed with trigger checks disabled for that local restore session only.

The push reported exactly the authorized migration and no seeds or roles.
Postflight at approximately 09:07 CET confirmed the migration in the ledger,
no remaining migrations, both functions supporting superseded versions,
unchanged execution privileges, runtime still off and no active reference.
The five protected-data checksums matched their preflight values. On the
official desktop application, the curator workspace and publication screen
opened, and an existing wine card showed its dates as a **model estimate**.
These are read-only smoke checks, not proof of active shared guidance or
desktop/iPhone owner acceptance. PR #234 was not merged.

## Rehearsal and recovery evidence

Protected schema and data exports of `public`, `private`, `auth`, `storage` and
`capture_guard` were saved with owner-only access under
`/private/tmp/cellarmanager-gate5-protected.pBLV45/` and restored to a new
database, `cm_gate5_rehearsal_20261130`, in the separate local test project.
The existing inconsistent local database was not reset. This is sensitive,
temporary recovery material, not a durable managed backup: schema and data
were exported separately and are not guaranteed to share one snapshot; object
blobs, roles, Vault, PowerSync and external configuration are not included.
Do not commit the files or treat them as a production-wide restore point.

The restored clone needed local extension privileges matching the remote and
database ownership by `postgres` before the migration could be faithfully
repeated. After this environment setup, the pending migration succeeded; full
row checksums for wines, holdings, reference rows and runtime switch were
unchanged. The 52 pgTAP assertions in
`drinking_window_full_profile_publication_flow.test.sql` and
`gate4_live_selection_hierarchy.test.sql` passed against the clone. These
rollback-only fixtures cover synthetic producer, appellation and region
publication and selection, private choices and personal offsets, authorization,
cross-cellar isolation, prior-version recovery and emergency disablement. They
must not be pointed at production just because their transactions roll back:
their temporary writes and locks can affect a live system.

The guarded `scripts/drinking_window/gate5_recovery_function_rollback.sql`
was executed on the clone and restored the prior behavior of the two changed
functions without changing grants or the above data checksums. A second run
failed closed as intended; the migration was then re-applied locally. This is
an emergency **function-definition rollback**, not a database restore: it does
not reverse publications or toggle the runtime, and intentionally leaves the
migration ledger unchanged. If used remotely, a subsequent compensating
migration is needed before another normal deployment. Its exact function-body
fingerprints cause it to refuse any unexpected version rather than overwrite
later changes. The older official Worker version predates several app changes;
do not blindly roll back the entire Worker to it.

## Historical single-migration procedure — not for the next release

No production write is authorized by this document. Obtain explicit approval
for the migration first, and separately for any other production action.

1. Confirm the official Worker and Git commit, linked project identity, CLI
   version and remote status again. Run
   `supabase migration list --linked` and
   `supabase db push --linked --dry-run --skip-vault`: stop if anything other
   than the one named migration is pending. Run the read-only aggregate
   `scripts/drinking_window/gate5_preflight.sql` and save its output.
2. Immediately before deployment, make fresh protected schema and data exports
   and verify completion and recovery access. Understand their snapshot and
   coverage limitations above; use the platform's appropriate managed backup
   when available. If state or migration content changed since rehearsal,
   repeat the rehearsal on a new isolated clone and review the difference.
3. After explicit approval, run `supabase db push --linked --skip-vault` only
   when the dry run still names precisely this migration. No seed, role,
   profile publication or household update is part of the authorization.
4. Rerun the read-only preflight and migration list: ledger applied, both RPCs
   present and accepting superseded versions, authenticated execution allowed,
   anonymous execution denied, and publication/runtime state unchanged. Check
   the official app and Worker logs for errors. Record time, deployment ID,
   versions, outcomes and any deviation here; do not record private rows.
5. If a serious regression occurs, halt. An emergency change requires its own
   approval and fresh safeguards. Depending on the diagnosis, disable the
   reader via its protected emergency mechanism or consider the guarded
   function rollback; verify permissions and both schemas before executing it.
   Never restore a whole production database over live data without a separate
   incident decision and a fully rehearsed recovery plan.

Merging a PR can trigger an automatic official frontend deployment. Keep this
PR in draft and do not merge automatically; agree the deployment window and
ensure compatibility before the owner merges it.

## Official acceptance and remaining decisions

After deployment, check the official app on desktop and iPhone with the owner:
open a wine card and its drinking-window section; verify the displayed source,
three dates where available, private-choice controls and clear treatment of
the transition model. Do not save or remove the owner's data during a smoke
test. Check the separate curator workspace and publication screen read-only.
Use only a properly authorized, isolated test environment for synthetic
imports, all three levels, publication, multiple households, offsets, recovery
and permission-denial tests; never make synthetic windows visible to real
users. The 52 local assertions are strong rehearsal evidence, but are not an
official-device or official multi-user postflight.

Because the production runtime is off and there is no active reference, a
real shared recommendation cannot be demonstrated on the official app merely
by applying this migration. A curator publishing a genuinely reviewed
reference activates the reader as part of that publication; it changes
production behavior and requires an explicit separate decision and
authorization here. Do not claim such a demonstration has happened.
Record exactly what was validated on each environment and obtain the owner's
final desktop/mobile acceptance before marking Gate 5 complete.
