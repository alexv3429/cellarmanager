# CellarManager development and delivery

CellarManager is currently in active development with one active owner. Short
service interruptions are acceptable; high availability and staged rollouts
are not requirements during this phase. Revisit these assumptions when the
application has multiple users.

- Prefer concrete, usable changes and short development cycles. Use short-lived
  branches and pull requests. Run `git diff --check` and the usual CI, including
  `npm run web:ci`, before committing.
- Preserve stock, other household data, personal preferences and confirmed
  identity mappings. Respect permissions and existing data provenance.
- Take a backup appropriate to the risk before migrations that may affect data.
  Reuse valid backups and prior checks. Do not add repeated backups, rehearsals,
  simulations, pilots, audits or intermediate approvals without a specific
  technical reason.
- Respect migration and frontend deployment dependencies. Brief interruptions
  are acceptable. Verify that the application actually works after delivery.
- Do not ask again for authorization already explicitly granted unless a tool
  requires it or the scope changes. If a technical tool restriction blocks an
  authorized action, provide the owner with exact commands for performing it
  manually rather than repeating completed work.
- Do not introduce additional validation processes without a demonstrated need.
  The owner merges pull requests manually; never merge on their behalf.
- A GitHub merge never authorizes a production release. The owner alone decides
  and performs merges. Automatic builds may upload inactive Worker versions only.
- Obtain explicit owner authorization for the production release and its scope.
  Then execute the complete [release procedure](docs/release-safety.md)
  autonomously, without routine intermediate approvals. Verify recovery options
  before any data change. Preserve user data, pending operations and their IDs,
  permissions and the last compatible frontend.
- Run the read-only preflight and use the guarded local promotion command.
  Stop on missing evidence, incompatible dependencies or unexpected changes.
  Verify the running application and synchronization after release. Never
  deploy directly from a branch, a merge hook or CI.

## Common wine reference and identity matching

- Evolve the existing shared PostgreSQL reference graph, with stable canonical
  identities and relationships for countries, regions, appellations,
  classifications, producers, cuvées, sites, grapes and vintages. Reuse its
  existing entities, relations, aliases and source provenance; LWIN and imported
  documents are inputs, not prerequisites or a parallel source of identity.
- Match contextually, combining names, aliases, abbreviations, spelling,
  geography, producer/cuvée relationships, classifications, sites and other
  discriminating characteristics. Missing or approximate inputs must not
  prevent a match supported by sufficiently strong convergent evidence;
  material contradictions and genuine ambiguity must prevent unsafe automatic
  associations.
- Keep common canonical identities, reusable global mappings and private
  user/household mappings separate. Never promote personal corrections into
  global mappings automatically. Remember confirmed decisions at the relevant
  producer, appellation, cuvée or multi-entity context; do not unnecessarily
  restrict a producer mapping to one vintage or bottle format.
- Use the same matching principles for existing wines, manual entry, imports
  and future reference-library enrichment. Reliable matches should be
  transparent, with user intervention reserved for genuine ambiguity. Feed
  applicable knowledge to the existing consumption, pairing, service and cellar
  placement engines at the most specific applicable scope. Describe target
  capabilities and actual implementation accurately; do not invent facts or
  weaken privacy and provenance.
