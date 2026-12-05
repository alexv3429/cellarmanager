# Selective publication of the common library

Status: implementation in progress, locally only; not deployed or enabled.
The owner approved this direction and the necessary SQL model evolution on
30 November 2026. It extends, rather than replaces, the canonical reference
identities and source/evidence tables.

## Required behavior

Each publication describes one coherent state of the same library. It starts
from the current published state (or an empty state if none exists), applies
only explicitly selected and reviewed additions, corrections or removals, and
leaves every other published fact and pending contribution untouched. An
imported JSON file is never itself a published library.

The current `create_drinking_window_working_draft` copies every window,
group, membership and evidence link into a new global draft. That operation
is useful for historical compatibility, but cannot satisfy selective,
non-duplicating publication. It must not be used as the new selective release
algorithm. Published states should instead contain **references to immutable
fact revisions**: unchanged facts reuse their prior identity; corrected facts
receive a new revision; removed facts are absent from the new state but remain
in history. A published state must never reference a mutable draft row.

## Safety and sequence

1. Identify the current active publication and its fingerprint; keep it as
   the base of the proposed change. Existing pending rows and their original
   evidence, reviews and history remain untouched.
2. Identify each change by canonical scope, producer/cuvée/vintage or place,
   colour, format and explicit applicability. Capture the source candidate,
   the expected previous fact for a correction or removal, the precise
   evidence and the current content fingerprints. Do not infer a match from a
   name, invent source rights or reuse an approval after its subject changed.
3. Display additions, before/after corrections and removals separately. Check
   eligibility, evidence, permissions and overlap. A stale base, changed
   candidate, duplicate semantic key or conflicting previous fact blocks the
   release instead of overwriting data. Idempotent retries must return the
   existing result, not create duplicate facts, sources or identities.
4. In one database transaction, lock the relevant publication state, repeat
   all checks, create only genuinely new immutable fact revisions, assemble
   the new state by reference, record lineage and evidence, and switch the
   active state only after all checks succeed. A failure leaves the previous
   publication and every draft unchanged. Curator authorization applies at
   both preview and commit.
5. Restoration creates a newly audited publication referencing the selected
   earlier immutable facts; it does not mutate history or automatically
   discard unrelated drafts. Its scope and impact are previewed first.

The existing drinking-window resolver, version fingerprint, review,
preflight, evidence, rollout and restore paths currently assume that a row's
`version_id` equals the published snapshot. They must be adapted together to
read the effective membership of a publication while preserving historical
versions. Until the complete path and its rollback are tested, existing
global-copy publication must not be represented as selective publication.

## Local acceptance tests

Use synthetic producers, appellations, regions, facts and sources in isolated
PostgreSQL transactions. Cover an empty initial release, sequential additions,
one correction, one explicit removal, unchanged-fact reuse, concurrent and
stale edits, identical retries, unauthorized users, evidence changes, group
applicability, source rights, failed transactions, restoration, two-household
reader isolation and the full producer/cuvée → appellation → region order.
Assert that no duplicate canonical identities, sources or unchanged fact
revisions appear, and that the independent 281-window research draft and its
links remain byte-for-byte unchanged in a restored local copy. Validate the
impact UI on desktop and mobile. No synthetic advice is published to any real
service. Remote schema changes, real publication and PR merge still require
separate owner authorization.
