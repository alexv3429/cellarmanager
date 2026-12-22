# Gate 5 — automatic writers during the cutover

**22 December 2026.** The Builds behavior recorded below is historical.
Both branch commands now upload inactive versions. Follow the
[current release procedure](release-safety.md).

**Updated proposal, 7 December 2026. No remote change is authorized by this file.**
The owner is the only active user and has checked the Mac and iPhone queues;
they will not use the app during the intervention. Do not create a global
maintenance mode, weaken permissions, change devices or touch cellar data.
Recheck queues immediately before starting. Unexpected users, offline queues,
writers or inaccessible controls mean stop and reassess.

The owner accepted the original procedure and its limits on 6 December and
accepted proceeding despite the pre-existing 401s on 7 December. The owner
then explicitly authorized temporary suspension of both database jobs and the
official Worker cron, removal of the old test cron with that cron to remain
disabled afterwards, and a fresh encrypted off-site backup and rehearsal.
Production migration, merge, production deployment, publication and runtime
activation remain unauthorized. Repeat device and remote-state checks before
execution; this text does not claim that any action succeeded.

## Inventory and limits of observation

- PostgreSQL previously showed two active jobs, IDs 1 and 2, called
  `cellarmanager-maturity-enrichment` and `cellarmanager-pairing-profiles`,
  both every minute. Reconfirm IDs, names, owner, database, schedule and
  active state before use; preserve the complete non-secret metadata. Never
  export job commands or secrets. Do not disable unrelated jobs.
- The Cloudflare production dashboard was inspected read-only: Worker
  `cellarmanager` has exactly one cron trigger `*/15 * * * *` (UTC); no queue
  consumers or email triggers. The deployed code runs a research cycle and
  temporary-photo cleanup. Persistent Worker logs and traces were disabled.
  Reconfirm the serving version, trigger list and permissions at intervention
  time. Avoid deployment or changes to code, bindings, routes and secrets.
- The same account has an additional `cellarmanager-v0414-test` Worker, with
  its own active `*/15 * * * *` cron. In the 7 December inventory its recent
  scheduled executions failed consistently. Their timestamps coincide with
  401 calls to the official project's older research publication endpoint;
  timestamps are strong correlation, not request-level attribution. The
  encrypted target URL and credential were not revealed. Do not assume a 401
  will persist or rely on it as a write-control mechanism. Its name, the
  0.4.14 research documentation and August manual deployment suggest an old
  research test; no dependency was found in the repository and the current
  official Worker implements research itself. These observations do not prove
  that an external caller or other undocumented dependency does not exist.
  Do not delete the Worker. The owner separately authorized leaving its cron
  disabled after the intervention; do not restore it during normal completion
  or a pre-migration abort. Record the original expression for recovery.
- The account's Workers & Pages list showed exactly three Workers: the two
  above and `codex-gate5-ux-demo-20261130-cellarmanager`, which is static-only
  and cannot have a cron. The environment selector showed no additional
  Cloudflare Preview environments. Cloudflare says Preview cron triggers do
  not run independently. Uploaded version URLs are **not** isolated Previews:
  an HTTP request to one can use production resources. Do not open or use them
  during the window. This account inventory does not rule out external
  services, other accounts, HTTP callers or future configuration changes.
- `cron.alter_job` pause/resume was rehearsed only with two synthetic jobs in
  an isolated local cluster, preserving their metadata. Production pause,
  execution drain, Cloudflare delete/re-add and recovery were **not** tested.
- Neither a silent log nor a quiet database snapshot proves that no Cloudflare
  invocation is running. HTTP endpoints, other credentials, background
  services and provider operations are not technically blocked. This is a
  coordinated operational boundary, not a global write lock or a guarantee
  of zero concurrent writes. Stop on an unexplained write or unknown writer.
- `wrangler.jsonc` declares `*/15 * * * *`. Cloudflare Builds is configured to
  deploy `main` automatically with `npx wrangler deploy`; merging can therefore
  recreate the removed trigger. The exact timing is not a reliable control.
  Non-production branch builds use a version upload, not the production deploy
  command, according to the inspected configuration; recheck it before pushing.

## Proposed pause — only after explicit authorization

1. Capture current time in UTC, official project identity and serving Worker
   versions, both Workers' full cron expression lists, the two PostgreSQL jobs' safe
   metadata and current database activity. Compare with the above; stop on
   drift, insufficient permissions or inability to restore. Do not record
   secrets or SQL job command text. Ensure nobody deploys the Worker while its
   cron is removed: a deploy from the repository can restore that trigger.
2. In Cloudflare, visit **Workers & Pages → [Worker] → Production → Settings
   → Trigger events → Cron triggers** for each of `cellarmanager` and
   `cellarmanager-v0414-test`. After verifying both identities, remove only
   the recorded `*/15 * * * *` trigger on each. Confirm each control-plane
   list is empty and record each accepted change time; handle partial failure
   explicitly. Do not remove the Worker, routes, bindings or credentials.
   This is temporary removal, not a tested pause switch. The Worker stays
   available over HTTP; research and photo cleanup are delayed. Record any
   metadata that cannot be recreated identically, such as creation time.
3. For each of the two PostgreSQL jobs, after confirming its identity and
   original state, use `cron.alter_job(job_id := <verified id>, active :=
   false)` under the appropriate authorized role. Verify both are inactive and
   their names, schedules, owners and database match the saved record. This
   does not cancel a running execution. Never use a blanket cron shutdown.
4. Cloudflare documents up to 15 minutes for trigger removal to propagate.
   Its current Workers Free/Paid limits document a 15-minute scheduled
   invocation maximum, but its legacy Bundled plan is an exception. Confirm
   the applicable plan/limit first; when that maximum applies, wait at least
   15 minutes after the later accepted removal for propagation **and then**
   15 more minutes for previously dispatched invocations. The observed account
   is on Workers Free; recheck it. This time buffer is conditional on Cloudflare's
   documented limits, not direct evidence that all executions completed.
   A Worker request or another service may have different limits.
5. In PostgreSQL check the two jobs' latest `cron.job_run_details` statuses
   for nonterminal work and inspect relevant `pg_stat_activity`/transactions
   without exposing command text or payloads; investigate stale or unavailable
   history and any active work. Repeat job-state and safe data fingerprints
   across the observation period. An empty history, disabled logging, a quiet
   interval or counts alone cannot prove there is no in-flight Worker. If a
   reliable enough boundary cannot be established, stop instead of declaring
   a freeze. Do not kill an execution or alter leases to force completion.
6. With this boundary explicitly accepted, take the fresh encrypted off-site
   backup, independently retrieve and restore it, rehearse the exact 49
   migrations locally and compare the required data and privilege fingerprints.
   Recheck project, job/trigger states and drift before any separate production
   migration authorization. Continue monitoring for unexpected writes.

## Merge and deployment boundary

Do not merge or deploy while the trigger is intentionally removed and the
backup/migration write boundary must remain in force. After an authorized
migration and successful database postflight, close that boundary deliberately:
restore the recorded scheduler states, check them and record that automatic
writes can resume. The owner explicitly chose to leave the historical test
trigger disabled. Then, only after the owner's separate merge authorization,
the owner can merge and let the normal production build run. Verify the serving
version and the **complete** trigger list after deployment, including eventual
propagation, against the saved configuration; inspect job health. Do not repeat
or continue database migrations inside the now-closed boundary. Functional
postflight and pilot approval remain separate; no pilot is implied by a merge.

If the trigger reappears unexpectedly while the boundary is required, stop
starting further backup/migration steps, record when it was observed and
investigate possible intervening executions and writes. Do not blindly delete
it again, claim the previous quiet interval is valid, interrupt a running SQL
transaction or reuse a possibly stale backup. Re-establish the boundary and
take a fresh backup/rehearsal only under an appropriate authorization.
If the intervention must instead keep scheduled writes paused across the merge
and deployment, stop and agree a separately verified approach: automatically
recreating a cron and removing it afterwards leaves a race.

For steps 1, 3 and 5, the following queries intentionally omit job command
texts. They are a runbook, **not commands executed by this preparation**:

```sql
-- Read-only preflight and repeated state checks.
select jobid, jobname, schedule, database, username, active
from cron.job
where jobname in ('cellarmanager-maturity-enrichment',
                  'cellarmanager-pairing-profiles')
order by jobid;

select jobid, runid, status, start_time, end_time
from cron.job_run_details
where jobid in (1, 2)
  and (end_time is null or start_time >= now() - interval '1 hour')
order by start_time desc nulls first;

select backend_type, application_name, state, count(*)
from pg_stat_activity
where backend_type ilike '%cron%' or application_name ilike '%cron%'
group by backend_type, application_name, state;
```

Only if the preflight still identifies job 1 and job 2 as the expected jobs,
and the exact action is authorized, pause **only jobs initially active**:

```sql
select cron.alter_job(job_id := 1, active := false);
select cron.alter_job(job_id := 2, active := false);
```

The operator must read back the metadata after each call, handle partial
failure and preserve the original state. For restoration use the same calls
with `active := true` only for jobs originally active; leave originally
inactive jobs inactive. If IDs, access, history or backend identification
are different or ambiguous, do not infer completion or reuse these statements.

## Restore and stop conditions

- If backup or the local rehearsal fails before production migration, do not
  migrate. If no other unexpected production change occurred, restore each
  PostgreSQL job to its recorded original `active` state and re-add the exact
  recorded Cloudflare expression on the official Worker/settings screen. The
  old test trigger remains disabled by explicit owner instruction. Confirm
  identities, unchanged deployments and expected trigger lists first; do not
  overwrite new or unknown triggers. Check both jobs' metadata and both Worker
  trigger lists, propagation and subsequent execution against the recorded
  baseline before all-clear. The old test Worker was already failing; document
  its disabled state and retain the high-priority 401 backlog item.
  Cloudflare may miss scheduled executions during propagation; do not run them
  manually. Inform the owner that no database migration occurred.
- If any production migration fails, partially applies, changes unexpected
  data/permissions or yields an unknown state, stop further changes. Preserve
  the backup and evidence; keep scheduled writers paused and ask the owner to
  continue refraining from use. Diagnose ledger, transactions and old-frontend
  compatibility before proposing a separately authorized repair or resumption.
  Never blindly restore an entire database or restart writers.
- If restoring either scheduler fails, or the Worker/trigger/job metadata has
  drifted, stop, record the observed and intended states and report the issue;
  do not announce normal service or overwrite another change. Recovery actions
  outside the explicitly approved procedure require authorization.
- After a successful authorized migration, validate the ledger, data and
  permissions, old frontend and scheduler configuration before resuming the
  previously active jobs and the official trigger. The explicitly identified
  old test trigger remains disabled. Observe and report health against
  baseline, then give the owner
  an explicit all-clear. Merge/frontend deployment and pilot publication with
  shared-engine activation remain separate decisions and approvals.

References: [Cloudflare cron triggers](https://developers.cloudflare.com/workers/configuration/cron-triggers/),
[Cloudflare limits](https://developers.cloudflare.com/workers/platform/limits/),
[Preview isolation](https://developers.cloudflare.com/workers/previews/resources/),
[Version URLs](https://developers.cloudflare.com/workers/versions-and-deployments/version-urls/),
and [pg_cron](https://github.com/citusdata/pg_cron).
