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
