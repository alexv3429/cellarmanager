# CellarManager web application

`apps/web` contains the React, TypeScript, Vite, PowerSync, and PWA client. Run
workspace commands from the repository root so the root lockfile and Node 24
toolchain remain authoritative.

## Routes

| URL | Workspace |
|---|---|
| `/` | Inventory |
| `/pairing` | Food pairings from selected cellars |
| `/activity` | Recent inventory activity, synchronization, statistics and drinking windows |
| `/catalog` | Wine catalog |
| `/import` | Guarded CSV import |
| `/setup` | Cellar and location setup |
| `/wines/:wineId` | Wine details |

Navigation uses the History API. Direct refresh, browser Back/Forward, and the
Cloudflare single-page-application fallback must keep these routes reachable.

## Dinner workflow

The cellar, wine detail, drinking-window tracker and pairing screens share a
cellar selection for the current member, household and role. Returning from a
wine restores the inventory query and position. Search runs locally over the
full projected stock before display limits. Imports, exports and cellar setup
remain accessible from Settings with their existing permissions.

Choose a known preparation to compare bottles automatically. The server
applies the selected active cellars before grouping and ranking. Omitted
cellars mean all accessible cellars. An explicit empty SQL array means none.
Results start at three and expand in steps of three. Local projections can
hide a stale position or reduce its quantity. They cannot introduce a wine
or substitute a different position. Textual editorial advice appears under
the explanation. Validated structure traits can affect eligibility and rank.

An owner opens a single bottle by confirming its location and quantity
change. The local transaction checks the position, pending changes, device
and permissions before queuing the existing REMOVE operation with reason
DRANK. PowerSync sends the same operation ID on retry. The server has final
authority. A rejected operation leaves the projected stock and is visible in
activity. Members have read-only stock access.

The online advice is scoped to the current session. Offline, the client can
show dated advice already received in that session and projected quantities.
Reloading offline keeps the local inventory and queue. A new recommendation
or comparison needs a connection. See the [SQL changes and test evidence](../../docs/drinking-window-release-plan.md).

### Recognizing a bottle

The glass and its visible text describe the wine. The maturity badge answers
when to open it. `wineAppearance.ts` reads the explicit type in `wines.color`
and the synchronized `sweetness_category`. It accepts complete known type
labels, including explicit combinations from imports. A name, appellation
or numerical pairing trait cannot set the glass. The decorative SVG is
hidden from assistive technology. The text remains part of the wine button.

The current form uses one field for colour, sparkling, sweet, fortified or
other. It cannot independently express every combination. The five stored
sweetness levels have no separate liqueur-sweet category. The French UI
renders `off-dry` as “Demi-sec” and `medium-sweet` as “Moelleux”. Generic
`sweet` alone never sets a droplet. An explicit “liquoreux” label can show
two. Orange, mutage and a sparkling wine's tint require explicit data.
Independent fields with source provenance and unknown values are a future
model consideration. No form, sync schema or classification changes are
required to display existing labels.

The confirmation and SQLite writer both compare the displayed wine and
location with the live local rows. Refusals take precedence over successes.
The owner can dismiss each refusal once. On resuming, the existing operation
journal supplies pending openings and refusals since the browser first
enabled tracking. Only that timestamp and dismissed operation IDs are
persisted separately. An edit that has yet to reach the device cannot be
detected by this local check.

## Configuration

Copy the environment template and set the three public client endpoints/keys:

```bash
cp -n apps/web/.env.example apps/web/.env.local
```

```text
VITE_SUPABASE_URL
VITE_SUPABASE_PUBLISHABLE_KEY
VITE_POWERSYNC_URL
```

Never commit `.env.local` or a service-role key.

Use the development PowerSync endpoint connected to the same Supabase project.
Vite serves only the client. Worker routes such as `/api/capture/*` require
Wrangler and development credentials in the root `.dev.vars` file. See
`wrangler.jsonc` for the required secrets. Keep them out of `VITE_*` variables.
OCR uses the Workers AI binding and can invoke a remote service.

## Development

```bash
npm ci
npm run web:dev
```

Vite is the fastest implementation loop. It does not reproduce the generated
service worker, installed-PWA lifecycle, or the network path used by a phone.

## Production/PWA and phone testing

```bash
npm run web:build
npx wrangler dev --tunnel
```

Wrangler prints a temporary HTTPS `trycloudflare.com` URL that is reachable from
both the computer and phone. Plain `npx wrangler dev` is suitable for PC-only
testing because its `localhost` URL is not reachable from the phone. Rebuild
before testing new source changes. Phone acceptance should cover authentication,
refresh, navigation, synchronization readiness, offline shell behavior, and the
specific feature changed by the PR.

## Validation

```bash
npm run repository:check
npm run web:ci
npm run audit
npm run audit:all
git diff --check
```

Run `npm run supabase -- test db` when database behavior or an end-to-end release
gate is in scope.

## Data boundary

PostgreSQL holdings are authoritative. PowerSync persists synchronized household
data and queued local-first ADD/MOVE/REMOVE operations. The CSV importer prepares
and previews locally, then performs its explicit final write through the guarded
transactional Supabase RPC while online.

Reviewed maturity, pairing, serving guidance, and personal observations use
narrow online Supabase RPCs and remain outside PowerSync. Owner observations
and adjustments stay separate from immutable shared knowledge. Household wine
facts are synchronized on the existing `wines` row for offline reading; their
bounded owner-only editor still writes through a narrow online RPC.
