# Gate 5 — production database intervention, 7 December 2026

This is an operational record, not approval to deploy the frontend, merge the
PR, publish a profile or enable the common-reference engine.

## Backup and preparation

With the owner's authorization, both PostgreSQL jobs and the schedules of the
official and historical test Workers were paused. The propagation and drain
period was observed before backup. The owner confirmed the two active devices
were synchronized and agreed not to use the app during the window. This was a
coordinated boundary, not a global lock on all possible writers.

A fresh single-snapshot PostgreSQL backup was made on 7 December around 14:34
CET, encrypted with AES-256 and stored in the owner's private Drive folder.
The off-site copy was retrieved independently; its SHA-256 matched the source
(`25ce8efc9a59c8e92bd05a54e9b51363bc411d09c833ce182b79998fe963432f`),
all 12 files in the internal manifest passed and the database was restored to
an isolated local cluster. The copy opened on the Mac through the keychain;
this did not independently test password entry on another device. The owner
confirmed entering the password during image creation.

The backup is a scoped database snapshot, not a complete rebuild of Supabase,
PowerSync, Cloudflare, Storage objects, Vault keys or offline device queues.
The connection from the backup client to the Supabase session pooler used TLS
with certificate verification; enforcement on the provider-internal pooler to
database segment was not enabled. The previously accepted limitations and
recovery procedures remain in [the recovery plan](drinking-window-gate5-recovery-plan.md).

The 49 files were rehearsed on a restored local copy with Supabase CLI 2.117.0.
Data and privilege fingerprints matched after restoration; the `public` schema
required its source-confirmed default `PUBLIC` usage grant in the isolated
restore. The complete-profile and hierarchy tests passed (126 and 23
assertions), and twelve maturity responses and the curator workspace matched
the unmodified local baseline. The test data and transactions were not
published to production.

## Authorized migration and postflight

The owner separately authorized only the 49 migrations at commit
`ed678cf76d19c55df82bbb01764de1ce63e9d544`, from
`20261130130000` through `20261205140000`. Immediately before execution, the
linked project, exact ordered file list and each SHA-256, protected backup,
19 data fingerprints, four privilege fingerprints, suspended schedules and
disabled shared engine were rechecked. The 49 migrations were applied with
Supabase CLI 2.117.0; the following dry run reported no pending migrations,
seeds or roles. There was no frontend deployment or profile publication.

The 19 measured data fingerprints remained unchanged after migration,
including the 281 draft windows, their 696 evidence links and 413 reviews.
All four privilege/policy fingerprints matched the separately rehearsed final
schema. The runtime switch remained disabled and no reference was active.

One postflight comparison initially failed with PostgreSQL `42501` on
`sample_results`, a temporary table created solely by the diagnostic script.
The owner authorized a read-only investigation. The original CLI session role
was observed as `NOINHERIT`; a separate local reproduction confirmed that the
script's `RESET ROLE` lost access to its own temporary table. It was not a
refusal from the wine API. Replacement queries run with `SET TRANSACTION READ
ONLY` returned the same fingerprints for the twelve wine responses and the
curator workspace as both pre-migration and local rehearsal. An initial
editor input error yielded a syntax error and the corrected curator query then
passed. The official unauthenticated page returned HTTP 200; these checks do
not replace a full signed-in desktop and physical-iPhone postflight.

## Resume boundary

On 7 December the owner authorized resumption of the two previously active
PostgreSQL jobs and the official Worker's `*/15 * * * *` schedule, while
directing that the historical `cellarmanager-v0414-test` trigger remain
disabled. The official trigger was restored and read back as every 15 minutes;
the historical Worker remained present with no cron trigger. Both PostgreSQL
jobs were restored to their original enabled, every-minute configuration.

At 22:19 CET, each PostgreSQL job had 404 successful runs after resumption and
no failed runs in the observed period. All 19 monitored data fingerprints
still matched the pre-intervention backup, including the 281 draft windows,
their evidence and the household data within that fingerprint set. The shared
engine remained disabled and no reference version was active.

The official Worker executed on its schedule, but not every invocation
succeeded. In the ten most recent displayed executions, four were reported as
errors. At 22:15, 22:00 and 21:30 CET, Supabase logs showed HTTP 401 on
`publish_approved_enrichment_profile_revisions`, correlated with Worker errors
at the same times. A 21:45 CET HTTP 401 on `claim_capture_cleanup` coincided
with an invocation Cloudflare marked successful, so a successful cron status
does not prove every subtask succeeded. These two types of 401 had already been
observed before the migration; the root cause remains unconfirmed and is a
high-priority operational follow-up. No other error category was observed in
the Supabase 4xx/5xx logs for the last hour inspected, but this is not proof
that no other error exists outside that limited observation window.

The owner authorized making the PR ready for review, but will perform the
merge personally. Merging may automatically deploy `main` and recreate the
official cron from repository configuration. Pilot publication and shared-engine
activation require separate, joint explicit authorization.

## Immediately after the owner merges

1. Check the GitHub deployment outcome and the official Worker version against
   the merged commit. Read back the official and historical Worker schedules
   and the two PostgreSQL jobs; investigate any unexpected configuration.
2. Verify the official site loads, then check signed-in navigation on Mac and
   iPhone, a wine card and the curator administration in read-only mode. Do not
   save changes to a cellar or publish a profile during these checks.
3. Check migration ledger and pending migrations, monitored data and permissions,
   the 281 draft windows, and that no shared reference is active and the engine
   remains disabled. Compare equivalent aggregate fingerprints, not private rows.
4. Inspect the resumed job results and Worker/Supabase errors, distinguishing
   the previously observed 401s from new failures. Stop and report unexpected
   changes or failures before any corrective production operation.
5. Record the deployment identifier, times, observations and limits. Arrange
   the owner's final Mac and physical-iPhone acceptance. A representative
   shared recommendation cannot be demonstrated while the engine is disabled;
   pilot publication and activation are coupled and require joint authorization.
