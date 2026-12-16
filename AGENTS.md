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
