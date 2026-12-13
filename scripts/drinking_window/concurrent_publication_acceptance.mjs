import assert from "node:assert/strict"
import { randomUUID } from "node:crypto"
import { createLocalDatabase } from "../inventory/local_database.mjs"

// Reuse the guarded local-only, schema-only clone and explicit session barrier.
// No arguments or remote database URL are accepted by this test.
assert.equal(process.argv.length, 2, "Publication acceptance takes no arguments or database targets")
const db = await createLocalDatabase()
const f = Object.fromEntries(["curator", "producer", "source", "policy", "evidence", "barrier"].map((key) => [key, randomUUID()]))
const asCurator = (statement) => `BEGIN; SET LOCAL ROLE authenticated;
 SET LOCAL request.jwt.claim.sub = '${f.curator}'; ${statement} COMMIT;`
const json = async (statement) => JSON.parse(await db.query(asCurator(`SELECT ${statement};`)))

try {
  await db.query(`BEGIN;
    INSERT INTO auth.users(id,email) VALUES ('${f.curator}','${f.curator}@example.test');
    INSERT INTO public.enrichment_curator_eligibilities(user_id,display_name,profile_scopes,rationale,granted_by)
      VALUES ('${f.curator}','Synthetic curator',ARRAY['drinking-window'],'Synthetic concurrency test.','local-test');
    INSERT INTO public.wine_reference_entities(id,entity_type) VALUES ('${f.producer}','producer');
    INSERT INTO public.wine_reference_producers(id,canonical_name) VALUES ('${f.producer}','Synthetic concurrent producer');
    INSERT INTO public.enrichment_sources(id,source_key,source_name,source_kind)
      VALUES ('${f.source}','synthetic-${f.source}','Synthetic source','producer');
    INSERT INTO public.enrichment_source_policies(id,source_id,policy_version,effective_from,status,terms_checked_on,evidence_url,
      display_right,normalized_storage_right,raw_payload_storage_right,offline_sync_right,retention_right,cross_household_reuse_right)
      VALUES ('${f.policy}','${f.source}',1,current_date,'reviewed',current_date,'https://example.invalid/terms',
      'allowed','allowed','prohibited','prohibited','allowed','allowed');
    INSERT INTO public.enrichment_evidence(id,source_id,source_policy_id,source_record_url,content_mode,claim_type,scope_level,
      producer_id,review_status,reviewed_by,reviewed_at)
      VALUES ('${f.evidence}','${f.source}','${f.policy}','https://example.invalid/producer','pointer-only',
      'producer-style','producer','${f.producer}','reviewed','${f.curator}',now());
    COMMIT;`)

  async function prepare(text) {
    const fact = (await json(`public.create_common_library_narrative_draft('${randomUUID()}','producer','${f.producer}',
      'producer_statement','history','${text}','fr')`)).revision_id
    await json(`public.attach_common_library_fact_evidence('${fact}','${f.evidence}','supports')`)
    const hash = (await json(`public.get_common_library_fact_review('${fact}')`)).content_sha256
    await json(`public.review_common_library_fact('${fact}','${hash}','Synthetic source checked for concurrency.')`)
    const version = (await json(`public.prepare_common_library_fact_revision('${randomUUID()}','${fact}','${hash}',
      'Prepare a synthetic concurrency scenario.')`)).version_id
    const preview = (await json(`public.preview_common_library_fact_revision('${version}')`)).content_sha256
    const check = (await json(`public.check_common_library_fact_revision('${version}','${preview}')`)).check_id
    return { fact, version, preview, check }
  }
  const publish = (item) => asCurator(`SELECT pg_advisory_xact_lock(hashtextextended('${f.barrier}',0));
    SELECT json_build_object('pid',pg_backend_pid(),'result',public.publish_common_library_fact_revision(
      '${item.version}','${item.preview}','${item.check}'));`)

  // The same reviewed publication retried simultaneously is idempotent.
  const first = await prepare("First synthetic history")
  const retry = await db.concurrently(f.barrier, [publish(first), publish(first)])
  assert.ok(retry.every((result) => result.status === "fulfilled"), "Both idempotent contenders must succeed")
  const retried = retry.map((result) => JSON.parse(result.value))
  assert.equal(new Set(retried.map((result) => result.pid)).size, 2, "Retries run in distinct database sessions")
  assert.deepEqual(retried.map((result) => result.result.reused).sort(), [false, true])

  // Two independently checked changes based on the same active version race.
  // Exactly one can publish: the other must re-check the changed baseline.
  const left = await prepare("Second synthetic history")
  const right = await prepare("Third synthetic history")
  const race = await db.concurrently(f.barrier, [publish(left), publish(right)])
  assert.equal(race.filter((result) => result.status === "fulfilled").length, 1, "Exactly one competing publication wins")
  const rejected = race.find((result) => result.status === "rejected")
  assert.match(rejected.reason.message, /40001|23514/, "The competing publication fails closed")
  const state = JSON.parse(await db.query(`SELECT json_build_object(
    'active_versions',(SELECT count(*) FROM public.drinking_window_reference_versions WHERE status='active'),
    'active_facts',(SELECT count(*) FROM private.common_library_fact_version_members m
      JOIN public.drinking_window_reference_versions v ON v.id=m.version_id WHERE v.status='active'),
    'first_preserved',EXISTS(SELECT 1 FROM private.common_library_fact_version_members m
      JOIN public.drinking_window_reference_versions v ON v.id=m.version_id WHERE v.status='active' AND m.revision_id='${first.fact}'),
    'published_competitors',(SELECT count(*) FROM private.common_library_fact_publications WHERE version_id IN ('${left.version}','${right.version}')));`))
  assert.deepEqual(state, { active_versions: 1, active_facts: 2, first_preserved: true, published_competitors: 1 })
  console.log("PASS: simultaneous retry is idempotent; competing publications serialize without losing the prior fact.")

  // Two editors using the same reviewed content cannot silently overwrite one
  // another's translation. This uses separate authenticated sessions.
  const [region, version, row] = Array.from({ length: 3 }, () => randomUUID())
  await db.query(`BEGIN;
    INSERT INTO public.enrichment_places(id,place_type,canonical_name)
      VALUES ('${region}','region','Synthetic concurrent editorial region');
    INSERT INTO public.drinking_window_reference_versions(id,version_number)
      SELECT '${version}', coalesce(max(version_number),0)+1 FROM public.drinking_window_reference_versions;
    INSERT INTO public.drinking_window_reference_rows(id,version_id,scope,region_id,wine_color,vintage_year,
      all_at_scope,first_trial_year,best_start_year,best_end_year,rationale)
      VALUES ('${row}','${version}','region','${region}','red',2022,true,2025,2028,2040,'Synthetic editorial explanation.');
    COMMIT;`)
  const editorialHash = await db.query(`SELECT private.drinking_window_review_subject_hash('${version}','row','${row}');`)
  const edit = (translation) => asCurator(`SELECT pg_advisory_xact_lock(hashtextextended('${f.barrier}',0));
    SELECT public.set_drinking_window_editorial_language('${version}','${row}','${editorialHash}',
      'en','fr','${translation}');`)
  const editors = await db.concurrently(f.barrier, [edit('Premiere traduction fictive.'), edit('Deuxieme traduction fictive.')])
  assert.equal(editors.filter((result) => result.status === 'fulfilled').length, 1, 'Only one concurrent translation wins')
  assert.match(editors.find((result) => result.status === 'rejected').reason.message, /40001/,
    'The stale editor must refresh instead of overwriting')
  assert.equal(await db.query(`SELECT count(*) FROM private.drinking_window_editorial_changes WHERE row_id='${row}';`), '1')
  console.log('PASS: competing translation edits reject the stale writer and retain one auditable change.')
} finally {
  await db.close()
}
