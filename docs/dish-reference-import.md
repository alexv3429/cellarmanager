# Reviewed dish reference imports

The shared dish reference accepts versioned JSON from an authorized operator.
An import is a review of preparation identities and terms, not a document
upload, scoring profile, evidence review, or culinary inference. Ordinary members
never need to classify individual contributions. Existing authorized source
items are reconciled on the next read; they do not need to be uploaded again.
A reviewed preparation can also be found before it has any documentary evidence
or scoring profile; in that case its recommendation is empty, not invented.
Only already authorized documentary and historical contributions are considered.

Use a trusted service-role credential through the existing Supabase API. Keep the
credential in the operator's secure environment, never in the manifest, shell
history, repository or PR. For an authorized release environment:

```sh
SUPABASE_URL="https://your-project.example" \
SUPABASE_SERVICE_ROLE_KEY="$(your-secure-credential-command)" \
node scripts/enrichment/import_dish_reference.mjs /path/to/reviewed-reference.json
```

`scripts/enrichment/fixtures/reviewed_dish_reference.example.json` is a synthetic
example, not a real reviewed reference. Adapt it only after independent review
and permission to display and reuse every included name and alias globally. Each
entry and each alias records a reviewer UUID, the reason for the review and its
rights basis. Alias expiry is optional and takes effect without a new import.

A reference is an entire snapshot: increment `version` to replace it. The same
version and identical normalized payload can be retried safely; changing an
existing version is rejected. Omitting an alias or entry withdraws that reference's
current authorization. Other independently authorized references continue to
apply. Historical versions and reasons remain auditable. Never edit the private
reference tables as a routine workflow.

`key` is a stable identifier within the reference. The optional `profile_key`
connects the preparation to an existing or future scoring profile; it does not
create a profile or calculate scores. An optional `identity_ref` of the form
`reference/key` asserts a reviewed identity already imported by another
reference. This is an explicit semantic assertion, never a guess based on text.
A profile association applies only while a current reference explicitly supports
it. Withdrawing the last such association restores the prior profile identity
and retains independently authorized preparation identities and evidence.
Aliases are matched only after accent, case, spacing and ordinary typographic
normalization. A slash or plus sign retains its meaning. A term matching several
reviewed identities remains unresolved. To explicitly withhold an uncertain
expression, add an item to `unresolved` with the same `language`, `text`,
`reviewed_by`, `review_basis`, `rights_basis`, and optional `valid_until` fields
as an alias. Original contributions are retained without assigning a dish.

Do not promote a household's private correction into the global reference.
Withdrawal, scope, provenance, source rights, negative evidence and existing
inventory permissions continue to apply independently of the shared identity.


When a reviewed preparation assertion applies to one exact structured source
item only, add an `items` array to the snapshot. Each item specifies
`source_kind` (`document` or `archive`), `source_ref`, `source_digest`,
zero-based `profile_index` and `item_index`, `resolution` (`precise` or
`ambiguous`), reviewer UUID, review basis and rights basis. A precise item
requires an `identity_ref` of the form `reference/key`; an ambiguous item must
omit it. Optional `first_vintage`, `last_vintage`, `format_ml` and `wine_color`
are reviewed restrictions, not invented facts. The source digest must match the
exact imported content. Use a fresh version to withdraw an assertion. Independent
matching references remain effective; conflicting current assertions are
rejected. Withdrawing the final item assertion leaves it unresolved, preventing
an unsupported broader automatic match. This reference never grants access to
a document, overrides its existing restrictions, or publishes a private source.

An operator with the service credential may list currently admitted structured
items and their exact coordinates for one household using
the same authenticated local tool:

```sh
node scripts/enrichment/import_dish_reference.mjs --list <household-uuid>
```

The result is restricted to that operator; it does not expose an ordinary-user
classification queue. Only review coordinates and bounds that the available
source and rights actually support.

For example, the following item belongs to the manifest's `items` array. The
hex digest is a placeholder for an actual admitted source item, and the identity
must already be present in a current reviewed reference:

```json
{
  "source_kind": "document",
  "source_ref": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  "source_digest": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  "profile_index": 0,
  "item_index": 1,
  "resolution": "precise",
  "identity_ref": "reviewed-preparations/roasted-roots",
  "first_vintage": 2021,
  "last_vintage": 2022,
  "format_ml": 750,
  "wine_color": "white",
  "reviewed_by": "a1111111-1111-4111-8111-111111111111",
  "review_basis": "Reviewed exact source and preparation",
  "rights_basis": "Reviewed structured mapping rights"
}
```

Offline use requires a distinct opt-in on the exact source item. Ordinary
online display or reuse permission is insufficient. After independent legal and
editorial review, add an `offline` object to the item, for example:

```json
{
  "language": "en",
  "text": "roasted roots",
  "valid_until": "2030-01-01T00:00:00Z",
  "label_basis": "Explicit license permits offline display of this exact label",
  "relationship_basis": "Explicit license permits offline display of this wine relationship",
  "audience": { "scope": "household", "household_id": "b1111111-1111-4111-8111-111111111111" }
}
```

The language and text must exactly match the source item; no translation is
inferred. The license must expressly cover the source item’s whole reviewed
product and edition scope. `audience` is either one exact household ID or
`{ "scope": "all-authorized-households" }`, used only when the reviewed
license explicitly permits every independently authorized household. Each independently licensed source item contributes its own language and
lease; no translation is inferred, and unlicensed sources contribute no label.
The license ends at the supplied finite expiry, and each server response is
additionally bounded by applicable source rights and a one-hour maximum lease. Withdrawing the license or source stops issuing new leases.
Devices that are already offline cannot learn of a remote withdrawal until
reconnection or the lease expires. No raw document, source rationale or other
unlicensed label is authorized for offline retention by this opt-in.
