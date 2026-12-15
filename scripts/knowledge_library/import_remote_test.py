import hashlib
import io
import json
import os
import tempfile
import unittest
import urllib.error
from unittest.mock import patch

import import_remote as remote

PROJECT = 'abcdefghijklmnopqrst'
ACTOR = '00000000-0000-4000-8000-000000000001'
EXCHANGE = '00000000-0000-4000-8000-000000000002'
DOCS = [{'path': 'region/a.json', 'kind': 'json', 'content': '{"x":1}'},
        {'path': 'archive.zip!/a.json', 'kind': 'json', 'content': '{"x":1}'}]


class FakeClient:
    def __init__(self):
        self.docs = set()
        self.locations = set()
        self.calls = []
        self.fail_at = None

    def login(self, email, password):
        return ACTOR

    def rpc(self, name, args):
        self.calls.append(name)
        if self.fail_at == len(self.calls):
            raise remote.ImportErrorSafe('simulated failure')
        if name == 'preview_knowledge_library_documents':
            return [{**i, 'document_exists': i['sha256'] in self.docs,
                     'location_exists': (i['sha256'], i['location']) in self.locations}
                    for i in args['p_items']]
        if name == 'import_knowledge_library_document':
            digest = hashlib.sha256(args['p_content'].encode()).hexdigest()
            item = (digest, args['p_location'])
            new = digest not in self.docs
            new_location = item not in self.locations
            self.docs.add(digest)
            self.locations.add(item)
            return {'sha256': digest, 'inserted': new, 'location_added': new_location,
                    'reviewed': False, 'published': False, 'exchange_id': EXCHANGE, 'issue': None}
        if name == 'prepare_knowledge_library_profile_facts':
            return {'items': [{'status': 'ready'}], 'published': False, 'reviewed': False}
        if name == 'share_owned_editorial_profiles':
            assert args == {'p_exchanges': [EXCHANGE], 'p_confirmed': True}
            return {'shared': 1, 'shared_windows': 0, 'prepared': 0, 'prepared_windows': 0, 'skipped': 0,
                    'sources_reviewed': False, 'documents_exposed': False}
        if name == 'preview_owned_editorial_documents':
            return [{'sha256': digest, 'has_profile': digest in self.docs, 'shared': False}
                    for digest in args['p_hashes']]
        if name == 'share_owned_editorial_documents':
            assert args['p_confirmed'] is True
            return {'shared': 1, 'shared_windows': 1, 'prepared': 0, 'prepared_windows': 1, 'skipped': 0,
                    'sources_reviewed': False, 'documents_exposed': False}
        raise AssertionError(name)


class RemoteImportTest(unittest.TestCase):
    def test_preview_has_no_content_and_plan_binds_all_inputs(self):
        client = FakeClient()
        preview, plan = remote.build_preview(client, PROJECT, ACTOR, DOCS, [])
        self.assertEqual(len(preview), 2)
        self.assertNotIn('content', json.dumps(preview))
        self.assertTrue(all(not i['document_exists'] for i in preview))
        self.assertNotEqual(plan, remote.build_preview(client, PROJECT, ACTOR, DOCS, [{'issue': 'changed'}])[1])
        self.assertNotEqual(plan, remote.build_preview(client, PROJECT, EXCHANGE, DOCS, [])[1])
        changed = [dict(DOCS[0], content='changed'), DOCS[1]]
        self.assertNotEqual(plan, remote.build_preview(client, PROJECT, ACTOR, changed, [])[1])
        client.docs.add(preview[0]['sha256'])
        self.assertNotEqual(plan, remote.build_preview(client, PROJECT, ACTOR, DOCS, [])[1])

    def test_import_idempotence_and_no_approval(self):
        client = FakeClient()
        preview, _ = remote.build_preview(client, PROJECT, ACTOR, DOCS, [])
        journal = io.StringIO()
        remote.execute(client, DOCS, preview, journal)
        self.assertEqual(len(client.docs), 1)
        self.assertEqual(len(client.locations), 2)
        self.assertEqual(client.calls.count('prepare_knowledge_library_profile_facts'), 1)
        entries = [json.loads(line) for line in journal.getvalue().splitlines()]
        self.assertEqual([x['inserted'] for x in entries if x['event'] == 'document'], [True, False])
        self.assertNotIn('"x"', journal.getvalue())
        next_preview, _ = remote.build_preview(client, PROJECT, ACTOR, DOCS, [])
        self.assertTrue(all(d['document_exists'] and d['location_exists'] for d in next_preview))
        self.assertNotIn('publish', ' '.join(client.calls))

    def test_owned_editorial_sharing_is_explicit_and_bound_to_preview(self):
        client = FakeClient()
        preview, ordinary = remote.build_preview(client, PROJECT, ACTOR, DOCS, [])
        _, shared = remote.build_preview(client, PROJECT, ACTOR, DOCS, [], True)
        self.assertNotEqual(ordinary, shared)
        journal = io.StringIO()
        remote.execute(client, DOCS, preview, journal, True)
        self.assertEqual(client.calls.count('share_owned_editorial_profiles'), 1)
        entries = [json.loads(line) for line in journal.getvalue().splitlines()]
        self.assertIn({'event': 'editorial_shared', 'associations': 1, 'window_associations': 0,
                       'prepared': 0, 'prepared_windows': 0, 'skipped': 0,
                       'sources_reviewed': False, 'documents_exposed': False}, entries)
        self.assertFalse(entries[-1]['published'])
        self.assertFalse(entries[-1]['reviewed'])

    def test_share_existing_uses_hashes_without_upload_or_reimport(self):
        client = FakeClient()
        initial, _ = remote.build_preview(client, PROJECT, ACTOR, DOCS, [])
        remote.execute(client, DOCS, initial, io.StringIO())
        client.calls.clear()
        preview, ordinary = remote.build_preview(client, PROJECT, ACTOR, DOCS, [])
        candidates, digest = remote.preview_existing_editorial(client, preview, ordinary)
        self.assertNotEqual(digest, ordinary)
        journal = io.StringIO()
        remote.share_existing_editorial(client, candidates, journal)
        self.assertEqual(client.calls.count('share_owned_editorial_documents'), 1)
        self.assertNotIn('import_knowledge_library_document', client.calls)
        self.assertNotIn('prepare_knowledge_library_profile_facts', client.calls)
        self.assertNotIn('"x"', journal.getvalue())

    def test_partial_failure_stops_and_records_uncertain_outcome(self):
        client = FakeClient()
        preview, _ = remote.build_preview(client, PROJECT, ACTOR, DOCS, [])
        client.fail_at = len(client.calls) + 2
        journal = io.StringIO()
        with self.assertRaises(remote.ImportErrorSafe):
            remote.execute(client, DOCS, preview, journal)
        self.assertEqual(len(client.docs), 1)
        self.assertEqual(json.loads(journal.getvalue().splitlines()[-1])['event'], 'stopped')
        self.assertNotIn('prepare_knowledge_library_profile_facts', client.calls)

    def test_target_and_key_reject_unsafe_values(self):
        with self.assertRaises(ValueError):
            remote.SupabaseClient('localhost', 'sb_publishable_x')
        with self.assertRaises(ValueError):
            remote.SupabaseClient(PROJECT, 'sb_secret_forbidden')
        with self.assertRaises(ValueError):
            remote.SupabaseClient(PROJECT, 'service_role')
        self.assertIsNone(remote.NoRedirect().redirect_request(None, None, 302, 'redirect', {}, 'https://other.invalid'))

    def test_refuses_echoed_password_fallback(self):
        with patch.object(remote.getpass, 'getpass', side_effect=remote.getpass.GetPassWarning('echo')):
            with self.assertRaises(remote.ImportErrorSafe):
                remote.read_secret('Secret: ')

    def test_http_errors_do_not_expose_body_or_credentials(self):
        client = remote.SupabaseClient(PROJECT, 'sb_publishable_sample')
        error = urllib.error.HTTPError('https://example.invalid', 401, 'no', {}, io.BytesIO(b'sensitive-token'))
        with patch.object(client.opener, 'open', side_effect=error):
            with self.assertRaises(remote.ImportErrorSafe) as caught:
                client.request('/auth/v1/token?grant_type=password', {'password': 'private-password'})
        self.assertNotIn('sensitive-token', str(caught.exception))
        self.assertNotIn('private-password', str(caught.exception))

    def test_https_request_uses_public_key_and_curator_bearer_token(self):
        client = remote.SupabaseClient(PROJECT, 'sb_publishable_sample')
        client.token = 'synthetic-curator-token'

        class Response:
            def __enter__(self):
                return self
            def __exit__(self, *_):
                return False
            def read(self, _):
                return b'[]'

        with patch.object(client.opener, 'open', return_value=Response()) as opened:
            self.assertEqual(client.rpc('preview_knowledge_library_documents', {'p_items': []}), [])
        request = opened.call_args.args[0]
        self.assertEqual(request.full_url, 'https://' + PROJECT + '.supabase.co/rest/v1/rpc/preview_knowledge_library_documents')
        self.assertEqual(request.get_header('Apikey'), 'sb_publishable_sample')
        self.assertEqual(request.get_header('Authorization'), 'Bearer synthetic-curator-token')
        self.assertEqual(json.loads(request.data), {'p_items': []})
        with self.assertRaises(ValueError):
            client.request('/rest/v1/rpc/../other')

    def test_login_confirms_the_authenticated_account(self):
        client = remote.SupabaseClient(PROJECT, 'sb_publishable_sample')
        login = {'access_token': 'synthetic-token'}
        user = {'role': 'authenticated', 'id': ACTOR, 'email': 'curator@example.test'}
        with patch.object(client, 'request', side_effect=[login, user]):
            self.assertEqual(client.login('curator@example.test', 'synthetic-password'), ACTOR)
        with patch.object(client, 'request', side_effect=[login, user]):
            with self.assertRaises(remote.ImportErrorSafe):
                client.login('different@example.test', 'synthetic-password')

    def test_preview_rejects_tampered_response(self):
        client = FakeClient()
        with patch.object(client, 'rpc', return_value=[{'sha256': 'wrong'}]):
            with self.assertRaises(remote.ImportErrorSafe):
                remote.build_preview(client, PROJECT, ACTOR, DOCS[:1], [])
        invalid = {'sha256': hashlib.sha256(DOCS[0]['content'].encode()).hexdigest(),
                   'location': DOCS[0]['path'], 'document_exists': False, 'location_exists': True}
        with patch.object(client, 'rpc', return_value=[invalid]):
            with self.assertRaises(remote.ImportErrorSafe):
                remote.build_preview(client, PROJECT, ACTOR, DOCS[:1], [])

    def test_apply_requires_matching_preview_and_explicit_confirmation(self):
        client = FakeClient()
        _, digest = remote.build_preview(client, PROJECT, ACTOR, DOCS, [])
        with tempfile.TemporaryDirectory() as directory:
            report = os.path.join(directory, 'report.jsonl')
            argv = ['import_remote.py', directory, '--project-ref', PROJECT, '--apply',
                    '--expected-plan', digest, '--report', report]
            with patch.object(remote.sys, 'argv', argv), patch.object(remote.sys, 'stdin') as stdin, \
                 patch.object(remote.sys, 'stderr') as stderr, \
                 patch.object(remote, 'collect', return_value=(DOCS, [])), \
                 patch.object(remote, 'SupabaseClient', return_value=client), \
                 patch.object(remote.getpass, 'getpass', side_effect=['sb_publishable_x', 'password']), \
                 patch('builtins.input', side_effect=['curator@example.test', 'no']):
                stdin.isatty.return_value = stderr.isatty.return_value = True
                with self.assertRaises(remote.ImportErrorSafe):
                    remote.main()
            self.assertFalse(os.path.exists(report))
            self.assertNotIn('import_knowledge_library_document', client.calls)

            # A changed target state invalidates the previously approved plan.
            client.docs.add(hashlib.sha256(DOCS[0]['content'].encode()).hexdigest())
            with patch.object(remote.sys, 'argv', argv), patch.object(remote.sys, 'stdin') as stdin, \
                 patch.object(remote.sys, 'stderr') as stderr, \
                 patch.object(remote, 'collect', return_value=(DOCS, [])), \
                 patch.object(remote, 'SupabaseClient', return_value=client), \
                 patch.object(remote.getpass, 'getpass', side_effect=['sb_publishable_x', 'password']), \
                 patch('builtins.input', return_value='curator@example.test'):
                stdin.isatty.return_value = stderr.isatty.return_value = True
                with self.assertRaises(remote.ImportErrorSafe):
                    remote.main()
            self.assertFalse(os.path.exists(report))
            self.assertNotIn('import_knowledge_library_document', client.calls)

    def test_preview_writes_only_private_metadata(self):
        client = FakeClient()
        with tempfile.TemporaryDirectory() as directory:
            report = os.path.join(directory, 'preview.jsonl')
            argv = ['import_remote.py', directory, '--project-ref', PROJECT, '--preview', '--report', report]
            with patch.object(remote.sys, 'argv', argv), patch.object(remote.sys, 'stdin') as stdin, \
                 patch.object(remote.sys, 'stderr') as stderr, \
                 patch.object(remote, 'collect', return_value=(DOCS, [])), \
                 patch.object(remote, 'SupabaseClient', return_value=client), \
                 patch.object(remote.getpass, 'getpass', side_effect=['sb_publishable_x', 'password']), \
                 patch('builtins.input', return_value='curator@example.test'):
                stdin.isatty.return_value = stderr.isatty.return_value = True
                remote.main()
            with open(report, encoding='utf-8') as stream:
                contents = stream.read()
            self.assertEqual(os.stat(report).st_mode & 0o777, 0o600)
            self.assertNotIn('password', contents)
            self.assertNotIn('curator@example.test', contents)
            self.assertNotIn('{"x":1}', contents)
            self.assertEqual(len(contents.splitlines()), 3)
            self.assertNotIn('import_knowledge_library_document', client.calls)

    def test_apply_after_matching_plan_and_typed_confirmation(self):
        client = FakeClient()
        _, digest = remote.build_preview(client, PROJECT, ACTOR, DOCS, [])
        with tempfile.TemporaryDirectory() as directory:
            report = os.path.join(directory, 'apply.jsonl')
            argv = ['import_remote.py', directory, '--project-ref', PROJECT, '--apply',
                    '--expected-plan', digest, '--report', report]
            with patch.object(remote.sys, 'argv', argv), patch.object(remote.sys, 'stdin') as stdin, \
                 patch.object(remote.sys, 'stderr') as stderr, \
                 patch.object(remote, 'collect', return_value=(DOCS, [])), \
                 patch.object(remote, 'SupabaseClient', return_value=client), \
                 patch.object(remote.getpass, 'getpass', side_effect=['sb_publishable_x', 'password']), \
                 patch('builtins.input', side_effect=['curator@example.test', 'IMPORTER ' + PROJECT]):
                stdin.isatty.return_value = stderr.isatty.return_value = True
                remote.main()
            self.assertEqual(len(client.docs), 1)
            with open(report, encoding='utf-8') as stream:
                events = [json.loads(line)['event'] for line in stream]
            self.assertEqual(events, ['preview', 'candidate', 'candidate', 'document',
                                      'document', 'facts', 'completed'])


if __name__ == '__main__':
    unittest.main()
