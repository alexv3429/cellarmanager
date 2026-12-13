"""Optional RPC integration test against a disposable network-isolated DB."""
import io
import json
import os
import subprocess
import unittest
import uuid

import import_archives
import import_remote


CONTAINER = os.environ.get('CM_KNOWLEDGE_LOCAL_CONTAINER')
DATABASE = os.environ.get('CM_KNOWLEDGE_LOCAL_DB')


@unittest.skipUnless(CONTAINER and DATABASE, 'requires an explicitly named isolated test database')
class RemoteDatabaseTest(unittest.TestCase):
    def test_preview_import_resume_and_curator_permissions(self):
        mode = subprocess.run(['docker', 'inspect', '--format', '{{.HostConfig.NetworkMode}}', CONTAINER],
                              capture_output=True, text=True, check=True).stdout.strip()
        self.assertEqual(mode, 'none', 'test database must not have network access')
        actor = str(uuid.uuid4())
        region = str(uuid.uuid4())
        label = 'Synthetic knowledge region ' + actor[:8]
        setup = ("insert into auth.users(id,email) values ('" + actor + "','" + actor + "@example.test'); "
                 "insert into public.enrichment_curator_eligibilities(user_id,display_name,profile_scopes,rationale,granted_by) "
                 "values ('" + actor + "','Local test',array['drinking-window'],'Isolated import testing.','local-test'); "
                 "insert into public.enrichment_places(id,place_type,canonical_name,country_code) "
                 "values ('" + region + "','region','" + label + "','FR');")
        subprocess.run(['docker', 'exec', CONTAINER, 'psql', '-X', '-qAt', '-v', 'ON_ERROR_STOP=1',
                        '-U', 'supabase_admin', '-d', DATABASE, '-c', setup], capture_output=True, check=True)

        class DatabaseRPC:
            def rpc(self, name, args):
                allowed = {'preview_knowledge_library_documents', 'import_knowledge_library_document',
                           'prepare_knowledge_library_profile_facts'}
                if name not in allowed:
                    raise AssertionError('unexpected RPC')
                if name == 'preview_knowledge_library_documents':
                    arguments = import_archives.sql_text(json.dumps(args['p_items'])) + '::jsonb'
                elif name == 'import_knowledge_library_document':
                    arguments = ','.join(import_archives.sql_text(args[key]) for key in ('p_location','p_kind','p_content'))
                else:
                    arguments = import_archives.sql_text(args['p_exchange']) + '::uuid'
                sql = ("begin; set local request.jwt.claim.sub='" + actor + "'; set local role authenticated; "
                       'select public.' + name + '(' + arguments + '); commit;')
                result = subprocess.run(['docker', 'exec', '-i', CONTAINER, 'psql', '-X', '-qAt',
                                         '-v', 'ON_ERROR_STOP=1', '-U', 'supabase_admin', '-d', DATABASE],
                                        input=sql, text=True, capture_output=True, check=True)
                return json.loads(result.stdout.strip())

        profile = {'format': 'cellarmanager.place_profile', 'schema_version': '1.0.0', 'dataset_version': '1.0.0',
                   'language': 'fr', 'status': 'draft_for_curator_review', 'profile_kind': 'region',
                   'place': {'name': label, 'country_code': 'FR'}, 'ageing_groups': [],
                   'facts': [{'kind': 'history', 'text': 'Synthetic local history.', 'source_ids': ['s']}],
                   'sources': [{'id': 's', 'title': 'Synthetic source', 'url': 'https://example.test/'}]}
        payload = json.dumps(profile)
        docs = [{'path': actor + '/profile.json', 'kind': 'json', 'content': payload},
                {'path': actor + '/bundle.zip!/profile.json', 'kind': 'json', 'content': payload}]
        client = DatabaseRPC()
        before, _ = import_remote.build_preview(client, 'abcdefghijklmnopqrst', actor, docs, [])
        self.assertTrue(all(not row['document_exists'] for row in before))
        journal = io.StringIO()
        import_remote.execute(client, docs, before, journal)
        events = [json.loads(line) for line in journal.getvalue().splitlines()]
        self.assertEqual([x['inserted'] for x in events if x['event']=='document'], [True, False])
        self.assertEqual(next(x for x in events if x['event']=='facts')['statuses'], ['ready'])
        after, _ = import_remote.build_preview(client, 'abcdefghijklmnopqrst', actor, docs, [])
        self.assertTrue(all(row['document_exists'] and row['location_exists'] for row in after))
        self.assertNotIn('published', [x['event'] for x in events])


if __name__ == '__main__':
    unittest.main()
