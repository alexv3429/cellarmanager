# CellarManager

CellarManager is a local-first wine cellar inventory application.

**Current release: v0.6.0**

The [dinner workflow under review](apps/web/README.md#dinner-workflow)
connects cellar search, drinking windows, pairing suggestions and opening
one bottle at a specific position. It requires two SQL migrations.

## Architecture

- React + TypeScript + Vite
- Supabase PostgreSQL and Auth
- PowerSync local-first synchronization
- Cloudflare Workers Static Assets
- installable PWA with persisted local data

PostgreSQL holdings are authoritative. ADD, MOVE and REMOVE are recorded as
inventory operations, can be queued offline, and converge safely after reconnect.

See [`docs/adr/001-v02-target-architecture.md`](docs/adr/001-v02-target-architecture.md)
and [`docs/adr/002-inventory-operation-model.md`](docs/adr/002-inventory-operation-model.md)
for the released application foundation. The accepted
[`docs/adr/004-wine-reference-and-enrichment-evidence.md`](docs/adr/004-wine-reference-and-enrichment-evidence.md)
defines the shared wine-reference and enrichment boundary implemented in v0.4.
The released rich-library pipeline combines an attributed LWIN snapshot,
conservative owner-reviewed matching, immutable versioned knowledge, and
asynchronous maturity, storage, and pairing projections. Missing shared
profiles can enter bounded multi-source research; source pages are used
transiently to prepare an attributable inactive draft, and only trusted
server-side publication can activate reviewed knowledge. Published-profile
reports and governed revision proposals preserve history. Household notes,
serving adjustments, rich wine facts, and private maturity calibration remain
strictly separate from the canonical shared library.

## v0.4 capabilities

v0.4 retains the v0.3 personal-production and local-first inventory baseline,
then adds explainable advice and a governed wine-knowledge lifecycle:

- maturity windows, urgency, storage purpose, and moving hints;
- food-pairing suggestions ranked only from bottles currently in stock;
- rich facts, personal observations, serving guidance, manual overrides, and a
  bounded private younger/later preference;
- reviewed LWIN matching, profile coverage diagnostics, multi-source research,
  error reports, curator review, immutable revisions, and trusted publication;
- conservative duplicate detection and explicit wine merging; and
- Excel-first cellar export with CSV fallback and guarded round-trip import.

## v0.5 capabilities

v0.5 adds secure shared-household collaboration while preserving the existing
local-first inventory model:

- explicit Owner and read-only Member capabilities, enforced by the database;
- invitations, membership changes, household switching, and safe ownership
  transfer or departure;
- account display names, verified password changes, and browser-device
  management;
- conflict explanations and recoverable handling for rejected or blocked
  offline inventory operations;
- concurrent multi-device stock safety, invitation-race protections, and a
  cross-role security matrix; and
- spreadsheet import review for row corrections, exclusions, generic column
  splits, missing-value defaults, and grouped cellar/location creation.

PostgreSQL remains authoritative when concurrent devices submit incompatible
changes. Existing holdings are preserved when upgrading; apply the committed
Supabase migrations in order before deploying the v0.5 Worker and web assets.

## v0.6 capabilities

v0.6 reduces typing while keeping every wine and stock change under the
owner's control:

- English and French interface preferences, including dates and numbers;
- private, temporary label photos, editable OCR suggestions, and conservative
  matches to wines already in the household catalogue;
- front and back photos of one bottle, with printed volume recognition;
- reviewed, sequential bottle additions that still require explicit stock
  confirmation;
- printable location QR labels for selecting a storage location; and
- bottle barcode scanning, household catalogue links, and an optional external
  product lookup that sends only the code.

Image and text retention, provider boundaries, and the remaining hosted-device
acceptance are recorded in
[`docs/v06-capture-acceptance.md`](docs/v06-capture-acceptance.md).

The canonical [`docs/product-roadmap.md`](docs/product-roadmap.md) now sequences
shared-household collaboration, English/French localization, photo/OCR/barcode
capture, history/insight, and v1.0 reliability work. Additional interface
languages and arbitrary graphical cellar layouts remain post-v1.0 unless that
roadmap is changed again.

## Development

Use Node 24 (see `.node-version`) with npm 11. Run commands at the repository
root. The root lockfile covers the web workspace and the local Supabase CLI.

    npm ci
    npm run repository:check

Tests and the PWA build run without a private environment file. On an older
checkout, move any retired `apps/web/public/ocr/1.0.0` and `7.0.0` directories
outside `public` first. Vite would copy even these ignored assets into the build.

For interactive use, create the local configuration only if it is missing.

    cp -n apps/web/.env.example apps/web/.env.local

Set these three values in `apps/web/.env.local`.

    VITE_SUPABASE_URL
    VITE_SUPABASE_PUBLISHABLE_KEY
    VITE_POWERSYNC_URL

Use a development Supabase project and its matching PowerSync service. Apply
the repository's `powersync/sync-streams.yaml` to that service. Starting the
local Supabase stack alone does not provide synchronization.

    npm run web:dev

## Validation

The local checks cover repository policy, release metadata, Node tests,
web lint, Vitest, TypeScript, and the production PWA build. The two importer
unit suites use Python 3 and its standard library with local fixtures.

    npm run ci
    (cd scripts/knowledge_library && python3 -B -m unittest import_archives_test import_remote_test)
    npm run audit
    npm run audit:all
    git diff --check

For database checks, use a local Docker Engine with a Unix socket and a fresh
Supabase project. Check the project ID in `supabase/config.toml` first. Existing
volumes with that ID can belong to another checkout. Preserve them and use a
separate Docker environment for a clean installation. On first start the CLI
applies the migrations and seed. Never reset a database containing private data
to run these checks.

    npm run supabase -- start
    npm run release:catalog
    npm run supabase -- test db --local
    npm run inventory:acceptance
    npm run membership:acceptance
    npm run reference:acceptance
    npm run supabase -- stop

GitHub CI combines repository and web checks, the Supabase database acceptance
suite, and both dependency audits behind the required `CI Gate` check.

## Deployment

GitHub merges upload inactive Worker versions. The owner authorizes
production separately. Follow the [release procedure](docs/release-safety.md)
for preflight, compatibility, promotion and recovery.

Build the web assets locally with

    npm run web:build

`wrangler.jsonc` serves `apps/web/dist` through Cloudflare Workers Static
Assets with SPA fallback. It also binds Workers AI and schedules the reviewed
enrichment worker. Deployment secrets and the source-rights boundary are
documented in
[`docs/reviewed-enrichment-research.md`](docs/reviewed-enrichment-research.md).

The v0.6 release gate is recorded in
[`docs/v06-capture-acceptance.md`](docs/v06-capture-acceptance.md). See `apps/web/README.md`
for local development and production/PWA testing commands.

## Documentation

See `docs/README.md` for current architecture, roadmap, release, and historical
migration evidence.

Release notes: `docs/releases/v0.6.0.md`.

Current product roadmap: `docs/product-roadmap.md`.

v0.4 acceptance record: `docs/v04-acceptance.md`.

## License

MIT - see `LICENSE`.
