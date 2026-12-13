#!/usr/bin/env python3
"""Import curator-private documents into an isolated local CellarManager DB.

Archives are read in memory, never extracted or executed. The database is the
existing common-library intake; nothing here reviews or publishes advice.
"""
import argparse
import base64
import io
import json
import os
from pathlib import Path, PurePosixPath
import re
import stat
import subprocess
import sys
import uuid
import zipfile

KINDS = {'.json': 'json', '.md': 'markdown', '.csv': 'csv', '.txt': 'text'}
MAX_DOCUMENT = 2_000_000
MAX_ARCHIVE = 64_000_000
MAX_TOTAL = 512_000_000
MAX_DEPTH = 6


def safe_name(name):
    p = PurePosixPath(name.replace('\\', '/'))
    return bool(name) and not p.is_absolute() and '..' not in p.parts and '\x00' not in name


def collect(root):
    """Return (documents, diagnostics); each path is relative, including ZIP ancestry."""
    root = Path(root).resolve(strict=True)
    if not root.is_dir():
        raise ValueError('The source must be a directory')
    documents, issues = [], []
    total = 0

    def handle(name, data, depth):
        nonlocal total
        total += len(data)
        if total > MAX_TOTAL:
            raise ValueError('Expanded input exceeds the safety limit')
        if len(name) > 2000:
            issues.append({'path': name, 'issue': 'path_too_long'})
            return
        suffix = Path(name.split('!/')[-1]).suffix.lower()
        if suffix == '.zip':
            if depth >= MAX_DEPTH or len(data) > MAX_ARCHIVE:
                issues.append({'path': name, 'issue': 'archive_limit'})
                return
            try:
                with zipfile.ZipFile(io.BytesIO(data)) as archive:
                    for entry in archive.infolist():
                        if entry.is_dir():
                            continue
                        item = name + '!/' + entry.filename
                        if (not safe_name(entry.filename) or stat.S_ISLNK(entry.external_attr >> 16)
                                or entry.flag_bits & 1):
                            issues.append({'path': item, 'issue': 'unsafe_or_encrypted_entry'})
                            continue
                        if entry.file_size > MAX_ARCHIVE or (entry.compress_size and entry.file_size > max(1_000_000, entry.compress_size * 200)):
                            issues.append({'path': item, 'issue': 'entry_limit'})
                            continue
                        try:
                            handle(item, archive.read(entry), depth + 1)
                        except (OSError, RuntimeError, zipfile.BadZipFile) as exc:
                            issues.append({'path': item, 'issue': type(exc).__name__})
            except (OSError, zipfile.BadZipFile):
                issues.append({'path': name, 'issue': 'invalid_archive'})
            return
        if suffix not in KINDS:
            if not Path(name.split('!/')[-1]).name.startswith('.'):
                issues.append({'path': name, 'issue': 'unsupported_file'})
            return
        if len(data) > MAX_DOCUMENT:
            issues.append({'path': name, 'issue': 'document_too_large'})
            return
        try:
            # Keep a UTF-8 BOM if present: re-encoding must preserve the exact
            # original bytes used for document fingerprinting and provenance.
            content = data.decode('utf-8')
            if '\x00' in content:
                raise UnicodeError('NUL')
        except UnicodeError:
            issues.append({'path': name, 'issue': 'unsupported_encoding'})
            return
        documents.append({'path': name, 'kind': KINDS[suffix], 'content': content})

    for directory, dirs, names in os.walk(root, followlinks=False):
        dirs[:] = sorted(d for d in dirs if not d.startswith('.') and not Path(directory, d).is_symlink())
        for name in sorted(names):
            path = Path(directory, name)
            if name.startswith('.') or path.is_symlink():
                continue
            relative = path.relative_to(root).as_posix()
            try:
                if path.stat().st_size > MAX_ARCHIVE:
                    issues.append({'path': relative, 'issue': 'file_limit'})
                    continue
                handle(relative, path.read_bytes(), 0)
            except OSError as exc:
                issues.append({'path': relative, 'issue': type(exc).__name__})
    return documents, issues


def sql_text(value):
    encoded = base64.b64encode(value.encode('utf-8')).decode('ascii')
    return "convert_from(decode('" + encoded + "','base64'),'UTF8')"


def import_local(documents, container, database, curator):
    if not re.fullmatch(r'[a-zA-Z0-9][a-zA-Z0-9_.-]*', container):
        raise ValueError('Invalid Docker container name')
    if not re.fullmatch(r'[a-zA-Z_][a-zA-Z0-9_]*', database):
        raise ValueError('Invalid local database name')
    curator = str(uuid.UUID(curator))
    inspect = subprocess.run(['docker', 'inspect', '--format', '{{.HostConfig.NetworkMode}}', container],
                             check=True, text=True, capture_output=True)
    if inspect.stdout.strip() != 'none':
        raise ValueError('Refusing to import: Docker container must use --network none')
    commands = ["begin;", "set local request.jwt.claim.sub = '" + curator + "';",
                'set local role authenticated;']
    for doc in documents:
        commands.append('select public.import_knowledge_library_document('
                        + ','.join(sql_text(doc[k]) for k in ('path', 'kind', 'content')) + ');')
    commands.append('commit;')
    process = subprocess.run(['docker', 'exec', '-i', container, 'psql', '-X', '-qAt',
                              '-v', 'ON_ERROR_STOP=1', '-U', 'supabase_admin', '-d', database],
                             input='\n'.join(commands), text=True, capture_output=True)
    if process.returncode:
        raise RuntimeError('Local import failed and transaction was rolled back: ' + process.stderr[-3000:])
    results = [json.loads(line) for line in process.stdout.splitlines() if line.startswith('{')]
    if len(results) != len(documents):
        raise RuntimeError('Unexpected number of database responses')
    # Existing previews decide what can safely become a typed draft. A source
    # pointer is never turned into a reviewed source or an approval here.
    exchanges = sorted({str(uuid.UUID(r['exchange_id'])) for r in results if r.get('exchange_id')})
    statements = ["begin;", "set local request.jwt.claim.sub = '" + curator + "';",
                  'set local role authenticated;']
    for exchange in exchanges:
        statements.append("select jsonb_build_object('exchange_id','" + exchange
                          + "','result',public.prepare_knowledge_library_profile_facts('" + exchange + "'::uuid));")
    statements.append('commit;')
    prepared = subprocess.run(['docker', 'exec', '-i', container, 'psql', '-X', '-qAt',
                               '-v', 'ON_ERROR_STOP=1', '-U', 'supabase_admin', '-d', database],
                              input='\n'.join(statements), text=True, capture_output=True)
    if prepared.returncode:
        raise RuntimeError('Documents were imported, but fact preparation was rolled back: ' + prepared.stderr[-3000:])
    fact_results = [json.loads(line) for line in prepared.stdout.splitlines() if line.startswith('{')]
    if len(fact_results) != len(exchanges):
        raise RuntimeError('Documents were imported, but the fact preparation report is incomplete')
    return results, fact_results


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory')
    parser.add_argument('--apply-local', action='store_true', help='Import into the network-isolated local container')
    parser.add_argument('--container', help='Docker database container (network mode must be none)')
    parser.add_argument('--database', default='postgres', help='Database in the isolated container')
    parser.add_argument('--curator', help='UUID of an existing local drinking-window curator')
    parser.add_argument('--report', required=True, help='Private output report path')
    args = parser.parse_args()
    documents, issues = collect(args.directory)
    results, fact_results = [], []
    if os.path.exists(args.report):
        parser.error('Report already exists; choose a new path')
    if args.apply_local:
        if not args.container or not args.curator:
            parser.error('--apply-local requires --container and --curator')
        results, fact_results = import_local(documents, args.container, args.database, args.curator)
    report = {'scanned_documents': len(documents), 'issues': issues, 'applied_locally': args.apply_local,
              'results': [{'path': d['path'], **r} for d, r in zip(documents, results)],
              'fact_preparation': fact_results}
    fd = os.open(args.report, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, 'w', encoding='utf-8') as output:
        json.dump(report, output, ensure_ascii=False, indent=2)
    print(json.dumps({'scanned_documents': len(documents), 'issues': len(issues),
                      'new_documents': sum(r['inserted'] for r in results),
                      'existing_documents': sum(not r['inserted'] for r in results),
                      'profiles': sum(bool(r['exchange_id']) for r in results),
                      'fact_items': sum(len(r['result']['items']) for r in fact_results),
                      'report': args.report, 'published': False}, ensure_ascii=False))


if __name__ == '__main__':
    try:
        main()
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        print(str(error), file=sys.stderr)
        sys.exit(1)
