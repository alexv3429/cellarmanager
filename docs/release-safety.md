# Production releases

The Phase 3 [installed-client transition](phase-3-client-transition.md) has
an unresolved mixed-version display boundary. A compatible database and
stream alone do not establish that every installed client is safe to use.

The owner alone merges pull requests. A merge creates a candidate. Only a
separate, explicit owner instruction authorizes a production release. The
operator then completes the authorized work autonomously, stopping on an
unexpected change, unsafe operation or missing authority. CI never promotes.

## What changed on 22 December 2026

In Cloudflare Workers & Pages → cellarmanager → Settings → Builds, the only
edit was to the production deploy command. Both commands now use
[`npx wrangler versions upload`](https://developers.cloudflare.com/workers/wrangler/commands/workers/#versions-upload).
The previous production command was `npx wrangler deploy`. The connected
repository is `alexv3429/cellarmanager`. Production branch `main`, automatic
builds, non-production builds, root `/`, build command `npm run web:build`
and include `*` with no exclusions were retained. No build was pending.
[Build settings](https://developers.cloudflare.com/workers/ci-cd/builds/configuration/)
are external to Git. Keep these controls when reconnecting the repository.

The existing non-production upload and a local upload dry run both supported
the Worker with ASSETS and AI. Saving the setting left deployment
`0312e303-85f2-4376-b5ef-2d1f1ea2aba7` unchanged. Version
`45390072-3a51-47d8-b073-33e66ae91b9c` from
`755b2727939ba1674c4f877b717c2277198ebb1e` retained 100% of production
traffic at `cellarmanager.cellarcloud.workers.dev` and the existing
`*/15 * * * *` trigger. Preview URLs can still use real bindings.
Never use them for mutation tests.

To repair configuration drift, first check for queued or running builds.
Restore the upload commands in Settings, save, reload, and compare the
deployment ID, version, traffic, routes, bindings and cron with the snapshot.
Reverting the Git change cannot restore a dashboard setting. Restoring the
old production command would re-enable automatic releases and requires a
separate explicit owner policy change. If a build is already deploying, stop
and establish the actual serving version before acting.

## Local procedure

1. Fetch `origin/main`. Use a clean checkout of its exact full SHA with
   Node 24, `npm ci`, authenticated GitHub CLI, Wrangler and Supabase CLI.
   Use the existing provider logins. Keep credentials, observations, dumps
   and logs outside Git. Run `npm run release:check` for version metadata.
2. Collect the observations below and run the read-only preflight. Compare
   the live and target ledger, routines, extensions, publication and streams.
   A missing dependency blocks promotion even after a successful build.
   An initial refusal is expected before an authorized backend upgrade.
3. For an authorized upgrade, verify the serving client, older clients and
   scheduled writers can run against each committed prefix. Rehearse risky
   changes with synthetic requests. Verify a current recoverable archive
   before changing data. Preserve household data, permissions, documents,
   operation IDs, receipts and the previous version. Stop on non-additive
   incompatibility, unknown writers or drift.
4. Apply only authorized missing migrations in order, one transaction per
   migration. Check the ledger after each. Change a stream only if explicitly
   authorized, after its publication is ready. Wait for healthy replication.
   These are operator actions. The release commands never migrate or change
   streams. Refresh changed observations and require a passing preflight.
5. Only within the authorized release, promote the **exact main build UUID**
   returned by preflight. The command repeats checks, refuses CI or a dirty
   checkout, checks for a concurrent change and targets that single version
   at 100%. It never uploads a version, chooses the latest build or updates
   triggers. The flag records intent and cannot confer owner permission.
6. Verify traffic, route, bindings, scheduled executions, PostgreSQL jobs,
   replication and the status endpoint. Check the application shell on the
   official URL and observe natural retries where available. Record the SHA,
   version, deployment, ledger, stream and outcome. Device-local queues are
   private and cannot be inferred from remote health.

```sh
# Read-only. Set these variables to the reviewed SHA and external JSON path.
npm run release:preflight -- "$SHA" "$OBSERVATIONS"

# Separate step, exclusively after explicit owner authorization.
npm run release:promote -- "$SHA" "$OBSERVATIONS" --owner-authorized "$VERSION"
npm run release:check -- --production https://cellarmanager.cellarcloud.workers.dev
```

## Evidence and limits

GitHub supplies the current main SHA, latest push CI attempt, all four
successful jobs and the Cloudflare app's build-to-version record. Wrangler
supplies live traffic, version IDs, runtime and binding names and types.
The Supabase CLI reads only catalogs and the ledger inside a read-only
transaction against project `sxdqcvnjtayfxinyospb`. This avoids calling
recommendation functions that may write projections.

The operator collects the following JSON outside the checkout. The installed
CLIs do not provide the dashboard observations here. In Cloudflare, inspect
the main build's branch, commit and version, active deployment, routes,
cron and Builds settings and confirm no pending build. In PowerSync, inspect
the active instance, source, status, revision and **View deployed** YAML.
Use the actual YAML string in `streams.yaml` or its `streamDigest` in
`streams.yamlSha256`. Never substitute the desired repository YAML.
Use the oldest observation time in UTC. The example is deliberately
incomplete and expires after 30 minutes once filled in.

```json
{
  "observedAt": "<UTC timestamp>",
  "commit": "<full main SHA>",
  "activeCommit": "<full serving SHA>",
  "activeVersion": "<serving UUID>",
  "candidateVersion": "<uploaded main UUID>",
  "buildBranch": "main",
  "builds": {
    "productionBranch": "main", "automatic": true, "nonProduction": true,
    "root": "/", "pending": false, "buildCommand": "npm run web:build",
    "deployCommand": "npx wrangler versions upload",
    "versionCommand": "npx wrangler versions upload",
    "cron": "*/15 * * * *", "route": "cellarmanager.cellarcloud.workers.dev"
  },
  "streams": {
    "instanceId": "6a72324c53f73afec8a6e7fc",
    "source": "db.sxdqcvnjtayfxinyospb.supabase.co",
    "status": "active", "version": 0, "yaml": "<complete deployed YAML>"
  }
}
```

When migrations or the stream change relative to the **serving commit**,
include both objects below even if SQL has already been applied. For changes
to inventory, sync or documentary queue handling alone, include `replay`.
A valid backup may be reused. Verify an isolated restore of the correct
pre-upgrade snapshot, including its ledger and representative history.
The [local macOS helper](../scripts/release/backup/README.md) can create
and reopen the encrypted snapshot. Its creation receipt is not a restore
attestation. Keep the verified dump mounted read-only while the gate reads it.
The gate reads the archive locally, checks custom format, SHA-256, project,
commit pair and a recovery point within 24 hours. An older archive or
unaccounted writes require reassessment. Replay old requests, retry the same
IDs after interruption, and verify one receipt and one stock change. For
library changes also retry queued submissions and check acknowledgements.

```json
{
  "backup": {
    "project": "sxdqcvnjtayfxinyospb", "from": "<serving SHA>", "to": "<main SHA>",
    "path": "<absolute archive path>", "sha256": "<verified archive digest>",
    "takenAt": "<UTC timestamp>", "restoredAt": "<UTC timestamp>",
    "restorationVerified": true
  },
  "replay": {
    "from": "<serving SHA>", "commit": "<main SHA>",
    "legacyClient": true, "pendingRetry": true
  }
}
```

Dashboard observations, restore verification and replay outcomes are operator
attestations. Retain the supporting logs. Binding metadata cannot prove secret
values. Provider changes are not atomic across services. Keep a single
operator during release. Direct dashboard or CLI deployments bypass the local
gate and are outside this procedure.

## Interrupted release

- Before promotion, leave traffic on the last compatible version. Record the
  failed file, error, actual ledger prefix and installed definitions. Check
  rollback of the failed transaction. Resolve the cause and resume only the
  unapplied suffix within authority. Never mark failed SQL applied, reset a
  linked project, overwrite data or drain user queues.
- If compatibility is uncertain, halt and preserve the archive and new writes.
  Validate repair or point-in-time recovery in isolation before any separately
  authorized restoration. A Worker rollback cannot reverse a migration.
- After an ambiguous promotion response, inspect live traffic before retrying.
  If recovery is required, verify that the previous version supports the
  **current** schema, streams and new requests. Restore that exact recorded
  version only under owner recovery authority. Repeat the runtime checks.
  If incompatible, keep the safe version and plan a forward repair.

## Maintaining the checks

Run `npm run release:test` offline and `npm run release:catalog` on a
freshly migrated local Supabase stack. Both run in CI. The latter uses
`--local` only. It checks the committed HEAD, without requiring hosted
replication. For a new migration set, review the new SQL, run
`scripts/release/database.sql` against the disposable upgrade with search
path `pg_catalog, public, extensions`, and record the reviewed fingerprint,
RPCs and extensions in `database.mjs`. Never copy a failing production digest
into the allowlist. Extend `sync.mjs` with the client schema and scoped queries.
Unreviewed cuts, modified migration history and Worker configuration changes
stop the standard release. Review those changes explicitly before adapting
the contract. No production credentials are needed in GitHub Actions.
