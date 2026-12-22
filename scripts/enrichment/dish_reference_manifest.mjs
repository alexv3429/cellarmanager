// A structured, explicitly reviewed reference. Similar text alone never
// establishes that two preparations are the same.
const slug = /^[a-z0-9][a-z0-9-]{0,79}$/u
const profileKey = /^[a-z0-9][a-z0-9_-]{0,79}$/u
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/iu
const text = (value, label, min = 1, max = 200) => {
  if (typeof value !== 'string' || value.trim().length < min || value.trim().length > max) throw new Error(`Invalid ${label}`)
  return value.trim()
}
const object = (value, label) => {
  if (!value || typeof value !== 'object' || Array.isArray(value)) throw new Error(`Invalid ${label}`)
  return value
}
const keys = (value, allowed, label) => {
  if (Object.keys(value).some(key => !allowed.includes(key))) throw new Error(`Unexpected ${label} field`)
}
export function validateDishReference(input) {
  const manifest = object(input, 'manifest')
  keys(manifest, ['format','schema_version','reference','version','entries','unresolved'], 'manifest')
  if (manifest.format !== 'cellarmanager.dish_reference' || manifest.schema_version !== 1) throw new Error('Unsupported dish reference format')
  if (typeof manifest.reference !== 'string' || !slug.test(manifest.reference) || !Number.isSafeInteger(manifest.version) || manifest.version < 1 || manifest.version > 2147483647) throw new Error('Invalid reference version')
  if (!Array.isArray(manifest.entries) || manifest.entries.length > 10000) throw new Error('Invalid reference entries')
  const identities = new Set(), profiles = new Set()
  const entries = manifest.entries.map(raw => {
    const item = object(raw, 'entry')
    keys(item, ['key','profile_key','identity_ref','names','aliases','reviewed_by','review_basis','rights_basis'], 'entry')
    if (!uuid.test(item.reviewed_by ?? '')) throw new Error('Invalid entry reviewer')
    if (item.identity_ref != null && !/^[a-z0-9][a-z0-9-]{0,79}\/[a-z0-9][a-z0-9-]{0,79}$/u.test(item.identity_ref)) throw new Error('Invalid reviewed identity reference')
    if (typeof item.key !== 'string' || !slug.test(item.key) || identities.has(item.key)) throw new Error('Invalid or duplicate identity key')
    identities.add(item.key)
    if (item.profile_key != null && (typeof item.profile_key !== 'string' || !profileKey.test(item.profile_key) || profiles.has(item.profile_key))) throw new Error('Invalid or duplicate profile key')
    if (item.profile_key != null) profiles.add(item.profile_key)
    const names = object(item.names, 'names')
    keys(names, ['en','fr'], 'name')
    const cleanNames = Object.fromEntries(Object.entries(names).map(([lang, name]) => [lang, text(name, 'name')]))
    if (!Object.keys(cleanNames).length) throw new Error('A reference needs a name')
    if (!Array.isArray(item.aliases) || item.aliases.length > 100) throw new Error('Invalid aliases')
    const aliases = item.aliases.map(rawAlias => {
      const alias = object(rawAlias, 'alias')
      keys(alias, ['language','text','reviewed_by','review_basis','rights_basis','valid_until'], 'alias')
      if (!['en','fr'].includes(alias.language) || !uuid.test(alias.reviewed_by ?? '')) throw new Error('Invalid alias reviewer or language')
      if (alias.valid_until != null && (typeof alias.valid_until !== 'string' || !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/u.test(alias.valid_until) || !Number.isFinite(Date.parse(alias.valid_until)) || new Date(alias.valid_until).toISOString().replace('.000Z','Z') !== alias.valid_until)) throw new Error('Invalid alias expiry')
      return { language: alias.language, text: text(alias.text, 'alias', 2), reviewed_by: alias.reviewed_by.toLowerCase(),
        review_basis: text(alias.review_basis, 'review basis', 10, 1000), rights_basis: text(alias.rights_basis, 'rights basis', 10, 1000),
        valid_until: alias.valid_until ?? null }
    })
    return { key: item.key, profile_key: item.profile_key ?? null, identity_ref: item.identity_ref ?? null, names: cleanNames, aliases,
      reviewed_by: item.reviewed_by.toLowerCase(), review_basis: text(item.review_basis, 'entry review basis', 10, 1000),
      rights_basis: text(item.rights_basis, 'entry rights basis', 10, 1000) }
  })
  if (manifest.unresolved != null && (!Array.isArray(manifest.unresolved) || manifest.unresolved.length > 10000)) throw new Error('Invalid unresolved rules')
  const unresolved = (manifest.unresolved ?? []).map(raw => {
    const rule = object(raw, 'unresolved rule')
    keys(rule, ['language','text','reviewed_by','review_basis','rights_basis','valid_until'], 'unresolved rule')
    if (!['en','fr'].includes(rule.language) || !uuid.test(rule.reviewed_by ?? '')) throw new Error('Invalid unresolved reviewer or language')
    if (rule.valid_until != null && (typeof rule.valid_until !== 'string' || !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/u.test(rule.valid_until) || !Number.isFinite(Date.parse(rule.valid_until)) || new Date(rule.valid_until).toISOString().replace('.000Z','Z') !== rule.valid_until)) throw new Error('Invalid unresolved expiry')
    return { language: rule.language, text: text(rule.text, 'unresolved text', 2), reviewed_by: rule.reviewed_by.toLowerCase(),
      review_basis: text(rule.review_basis, 'review basis', 10, 1000), rights_basis: text(rule.rights_basis, 'rights basis', 10, 1000), valid_until: rule.valid_until ?? null }
  })
  return { format: manifest.format, schema_version: 1, reference: manifest.reference, version: manifest.version, entries, unresolved }
}
