import { strict as assert } from 'node:assert'
import { test } from 'node:test'
import { validateDishReference } from './dish_reference_manifest.mjs'
const reviewed = { language:'fr', text:'Préparation rôtie', reviewed_by:'a1111111-1111-4111-8111-111111111111',
  review_basis:'A specific reviewed preparation', rights_basis:'Explicit shared display and reuse rights' }
const reference = () => ({ format:'cellarmanager.dish_reference', schema_version:1, reference:'synthetic-culinary', version:1,
  entries:[{ key:'roasted-roots', ...Object.fromEntries(['reviewed_by','review_basis','rights_basis'].map(k => [k, reviewed[k]])), names:{en:'Roasted roots',fr:'Racines rôties'}, aliases:[reviewed] }] })
test('validates bilingual identities and explicit provenance without inferring an alias', () => {
  const result = validateDishReference(reference())
  assert.equal(result.entries[0].aliases[0].text,'Préparation rôtie')
  assert.equal(result.entries[0].profile_key,null)
  assert.equal(result.entries[0].aliases[0].valid_until,null)
})
test('rejects duplicate identity or profile keys and unreviewed alias rights', () => {
  const duplicated=reference(); duplicated.entries.push({...duplicated.entries[0]})
  assert.throws(() => validateDishReference(duplicated),/duplicate identity/)
  const invalid=reference(); invalid.entries[0].aliases=[{...reviewed,rights_basis:'unknown'}]
  assert.throws(() => validateDishReference(invalid),/rights basis/)
  const profiles=reference(); profiles.entries[0].profile_key='one'; profiles.entries.push({...profiles.entries[0],key:'two',profile_key:'one',names:{en:'Other'},aliases:[]})
  assert.throws(() => validateDishReference(profiles),/duplicate profile/)
})
test('preserves ambiguous aliases rather than asserting two identities are equivalent', () => {
  const input=reference(); input.entries.push({...input.entries[0],key:'other-roots',names:{en:'Other roots'},aliases:[reviewed]})
  const result=validateDishReference(input)
  assert.equal(result.entries.length,2)
  assert.equal(result.entries[1].aliases[0].text,result.entries[0].aliases[0].text)
})

test('requires authorization for names and preserves explicit cross-reference', () => {
  const input = reference()
  delete input.entries[0].rights_basis
  assert.throws(() => validateDishReference(input), /entry rights basis/)
  input.entries[0].rights_basis = reviewed.rights_basis
  input.entries[0].identity_ref = 'existing-preparations/roots'
  assert.equal(validateDishReference(input).entries[0].identity_ref, 'existing-preparations/roots')
  input.entries[0].identity_ref = '../unreviewed'
  assert.throws(() => validateDishReference(input), /identity reference/)
})

test('operator import validates before network and sends only the reviewed manifest', async () => {
  const { importDishReference } = await import('./import_dish_reference.mjs')
  const input = reference()
  let called = 0
  const result = await importDishReference(input, { url: 'http://localhost:54321', serviceKey: 'secret', fetchImpl: async (url, options) => {
    called++
    assert.equal(url.pathname, '/rest/v1/rpc/import_reviewed_dish_reference')
    assert.equal(options.headers.Authorization, 'Bearer secret')
    assert.equal(JSON.parse(options.body).p_manifest.reference, input.reference)
    return { ok: true, json: async () => ({reference: input.reference, version: 1, status: 'imported'}) }
  } })
  assert.equal(result.status, 'imported')
  assert.equal(called, 1)
  await assert.rejects(importDishReference(input, { url: 'http://example.test', serviceKey: 'secret', fetchImpl: async () => { throw Error('must not fetch') } }), /HTTPS/)
})

test('requires explicit reviewed unresolved rules and accepts existing profile keys', () => {
  const input = reference()
  input.entries[0].profile_key = 'profile_with_underscore'
  input.unresolved = [{ ...reviewed, text: 'uncertain name' }]
  const result = validateDishReference(input)
  assert.equal(result.entries[0].profile_key, 'profile_with_underscore')
  assert.equal(result.unresolved[0].text, 'uncertain name')
  input.unresolved[0].rights_basis = 'unknown'
  assert.throws(() => validateDishReference(input), /rights basis/)
  input.version = 2147483648
  assert.throws(() => validateDishReference(input), /version/)
})


test('validates exact reviewed source items and never widens unreviewed scope', () => {
  const input = reference()
  const digest = 'a'.repeat(64)
  const item = { source_kind:'document', source_ref:digest, source_digest:digest, profile_index:0, item_index:1,
    resolution:'precise', identity_ref:'synthetic-culinary/roasted-roots', first_vintage:2021, last_vintage:2022,
    format_ml:750, wine_color:'white', reviewed_by:reviewed.reviewed_by, review_basis:reviewed.review_basis, rights_basis:reviewed.rights_basis }
  input.items = [item]
  assert.deepEqual(validateDishReference(input).items[0],item)
  assert.throws(() => validateDishReference({...input,items:[{...item,source_digest:'b'.repeat(64)}]}), /digest/)
  assert.throws(() => validateDishReference({...input,items:[{...item,first_vintage:2023}]}), /vintage/)
  assert.throws(() => validateDishReference({...input,items:[{...item,resolution:'ambiguous'}]}), /resolution/)
  assert.throws(() => validateDishReference({...input,items:[item,item]}), /Duplicate/)
  assert.throws(() => validateDishReference({...input,items:[{...item,rights_basis:'unknown'}]}), /rights/)
  assert.equal(validateDishReference({...input,items:[{...item,resolution:'ambiguous',identity_ref:null}]}).items[0].resolution,'ambiguous')
  assert.equal(Object.hasOwn(validateDishReference(reference()),'items'),false)
})

test('lists authorized item coordinates through the operator RPC', async () => {
  const { listDishSourceItems } = await import('./import_dish_reference.mjs')
  const household = 'b1111111-1111-4111-8111-111111111111'
  const result = await listDishSourceItems(household, { url:'http://localhost:54321', serviceKey:'secret', fetchImpl:async (url, options) => {
    assert.equal(url.pathname, '/rest/v1/rpc/list_reviewed_dish_source_items')
    assert.equal(JSON.parse(options.body).p_household_id, household)
    return { ok:true, status:200, json:async () => [{source_kind:'document',profile_index:0,item_index:1}] }
  } })
  assert.equal(result[0].item_index,1)
  await assert.rejects(listDishSourceItems('invalid', {url:'http://localhost:54321',serviceKey:'secret'}),/household/)
})

test('requires independent bounded offline label and relationship rights', () => {
  const input = reference()
  const digest = 'a'.repeat(64)
  const item = { source_kind:'document', source_ref:digest, source_digest:digest, profile_index:0, item_index:0,
    resolution:'precise', identity_ref:'synthetic-culinary/roasted-roots', reviewed_by:reviewed.reviewed_by,
    review_basis:reviewed.review_basis, rights_basis:reviewed.rights_basis,
    offline:{language:'en',text:'roasted roots',valid_until:'2030-01-01T00:00:00Z',label_basis:'Explicit offline label display',relationship_basis:'Explicit offline wine relationship',audience:{scope:'household',household_id:'b1111111-1111-4111-8111-111111111111'}} }
  input.items=[item]
  assert.deepEqual(validateDishReference(input).items[0].offline,item.offline)
  assert.throws(() => validateDishReference({...input,items:[{...item,offline:{...item.offline,relationship_basis:'unknown'}}]}),/relationship basis/)
  assert.throws(() => validateDishReference({...input,items:[{...item,offline:{...item.offline,valid_until:'never'}}]}),/expiry/)
  assert.throws(() => validateDishReference({...input,items:[{...item,resolution:'ambiguous',identity_ref:null}]}),/precise/)
  assert.throws(() => validateDishReference({...input,items:[{...item,offline:{...item.offline,audience:{scope:'household'}}}]}),/audience/)
  assert.equal(validateDishReference({...input,items:[{...item,offline:{...item.offline,audience:{scope:'all-authorized-households'}}}]}).items[0].offline.audience.scope,'all-authorized-households')
})
