import io
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest.mock import patch

import import_archives


def archive(entries):
    result = io.BytesIO()
    with zipfile.ZipFile(result, 'w', compression=zipfile.ZIP_DEFLATED) as z:
        for name, value in entries.items():
            z.writestr(name, value)
    return result.getvalue()


class ArchiveImportTest(unittest.TestCase):
    def test_nested_archives_duplicates_and_unknown_files(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'profile.json').write_text('{"format":"example"}', encoding='utf-8')
            (root / 'bundle.zip').write_bytes(archive({
                'nested.zip': archive({'profile.json': '{"format":"example"}',
                                       '../unsafe.txt': 'never imported'}),
                'notes.md': 'Région', 'program.py': 'not executed',
            }))
            documents, issues = import_archives.collect(root)
            self.assertEqual(len(documents), 3)
            self.assertEqual(sum(d['content'] == '{"format":"example"}' for d in documents), 2)
            self.assertTrue(any('!/nested.zip!/profile.json' in d['path'] for d in documents))
            self.assertEqual({i['issue'] for i in issues}, {'unsafe_or_encrypted_entry', 'unsupported_file'})
            self.assertFalse((root.parent / 'unsafe.txt').exists())

    def test_corrupt_archive_and_bad_encoding_do_not_stop_scan(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'bad.zip').write_bytes(b'not a zip')
            (root / 'bad.txt').write_bytes(b'\xff')
            (root / 'good.txt').write_text('known document')
            documents, issues = import_archives.collect(root)
            self.assertEqual([d['path'] for d in documents], ['good.txt'])
            self.assertEqual({i['issue'] for i in issues}, {'invalid_archive', 'unsupported_encoding'})

    def test_symlink_not_followed(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'link.txt').symlink_to('/etc/passwd')
            documents, _ = import_archives.collect(root)
            self.assertEqual(documents, [])

    def test_utf8_bom_is_preserved_for_exact_fingerprint(self):
        with tempfile.TemporaryDirectory() as directory:
            raw = b'\xef\xbb\xbf{"format":"example"}'
            (Path(directory) / 'profile.json').write_bytes(raw)
            documents, _ = import_archives.collect(directory)
            self.assertEqual(documents[0]['content'].encode('utf-8'), raw)

    def test_refuses_container_with_network(self):
        class Result:
            stdout = 'bridge\n'
        with patch.object(import_archives.subprocess, 'run', return_value=Result()):
            with self.assertRaisesRegex(ValueError, 'network none'):
                import_archives.import_local([], 'local', 'postgres', '00000000-0000-4000-8000-000000000001')


if __name__ == '__main__':
    unittest.main()
