#!/usr/bin/env python3
"""Preview and, with explicit confirmation, import into a Supabase project.

Uses a curator's ordinary Supabase Auth session, never a service-role key.
No document content is sent during the preview. No approval or publication is
performed. Each RPC commits separately; a private journal supports safe resume.
"""
import argparse
import getpass
import hashlib
import json
import os
from pathlib import Path
import re
import ssl
import sys
import urllib.error
import urllib.request
import uuid
import warnings

from import_archives import collect

PROJECT = re.compile(r'^[a-z0-9]{20}$')
BATCH_SIZE = 100
# Window and cuvée preparation can be expensive for a large profile. Keep
# each transaction bounded; the single user confirmation still covers the lot.
SHARE_BATCH_SIZE = 1


class ImportErrorSafe(Exception):
    """An error intentionally stripped of HTTP response and credential data."""


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def read_secret(prompt):
    # Never accept getpass's fallback to an echoed password.
    with warnings.catch_warnings():
        warnings.simplefilter('error', getpass.GetPassWarning)
        try:
            return getpass.getpass(prompt)
        except getpass.GetPassWarning:
            raise ImportErrorSafe('Impossible de masquer la saisie ; aucun identifiant n’a été lu') from None


class SupabaseClient:
    def __init__(self, project, public_key):
        if not PROJECT.fullmatch(project):
            raise ValueError('La référence du projet doit contenir 20 lettres minuscules ou chiffres')
        if not re.fullmatch(r'sb_publishable_[A-Za-z0-9_-]+', public_key):
            raise ValueError('Utilise une clé sb_publishable_, jamais une clé secrète ou service-role')
        self.base = f'https://{project}.supabase.co'
        self.public_key = public_key
        self.token = None
        self.opener = urllib.request.build_opener(NoRedirect(),
                                                  urllib.request.HTTPSHandler(context=ssl.create_default_context()))

    def request(self, path, payload=None):
        if not re.fullmatch(r'/auth/v1/(?:token\?grant_type=password|user)|/rest/v1/rpc/[a-z_]+', path):
            raise ValueError('Unexpected endpoint')
        headers = {'apikey': self.public_key, 'Accept': 'application/json'}
        if self.token:
            headers['Authorization'] = 'Bearer ' + self.token
        data = None
        if payload is not None:
            headers['Content-Type'] = 'application/json'
            data = json.dumps(payload, ensure_ascii=False, separators=(',', ':')).encode('utf-8')
        request = urllib.request.Request(self.base + path, data=data, headers=headers,
                                         method='POST' if data is not None else 'GET')
        try:
            with self.opener.open(request, timeout=60) as response:
                raw = response.read(4_000_001)
                if len(raw) > 4_000_000:
                    raise ImportErrorSafe('La réponse du serveur dépasse la taille autorisée')
                return json.loads(raw)
        except urllib.error.HTTPError as error:
            raise ImportErrorSafe(f'Supabase a refusé la demande (HTTP {error.code}) ; aucun contenu de réponse enregistré') from None
        except (urllib.error.URLError, TimeoutError, ValueError, OSError):
            raise ImportErrorSafe('Connexion ou réponse Supabase impossible ; aucun identifiant enregistré') from None

    def login(self, email, password):
        result = self.request('/auth/v1/token?grant_type=password', {'email': email, 'password': password})
        token = result.get('access_token') if isinstance(result, dict) else None
        if not isinstance(token, str) or not token:
            raise ImportErrorSafe('La connexion n’a pas fourni de jeton d’accès')
        self.token = token
        user = self.request('/auth/v1/user')
        try:
            if user.get('role') != 'authenticated':
                raise ValueError('not authenticated')
            if not isinstance(user.get('email'), str) or user['email'].casefold() != email.casefold():
                raise ValueError('unexpected account')
            actor = str(uuid.UUID(user['id']))
        except (AttributeError, KeyError, ValueError, TypeError):
            raise ImportErrorSafe('Supabase n’a pas confirmé le compte connecté') from None
        return actor

    def rpc(self, name, args):
        return self.request('/rest/v1/rpc/' + name, args)


def build_preview(client, project, actor, documents, issues, share_owned=False):
    items = [{'location': d['path'], 'kind': d['kind'],
              'sha256': hashlib.sha256(d['content'].encode('utf-8')).hexdigest()} for d in documents]
    result = []
    for offset in range(0, len(items), BATCH_SIZE):
        batch = items[offset:offset + BATCH_SIZE]
        received = client.rpc('preview_knowledge_library_documents',
                              {'p_items': [{'location': x['location'], 'sha256': x['sha256']} for x in batch]})
        if not isinstance(received, list) or len(received) != len(batch):
            raise ImportErrorSafe('Réponse de prévisualisation inattendue ; aucun import effectué')
        for expected, actual in zip(batch, received):
            if (not isinstance(actual, dict) or actual.get('sha256') != expected['sha256']
                    or actual.get('location') != expected['location']
                    or type(actual.get('document_exists')) is not bool
                    or type(actual.get('location_exists')) is not bool
                    or (actual['location_exists'] and not actual['document_exists'])):
                raise ImportErrorSafe('La prévisualisation ne correspond pas aux fichiers ; aucun import effectué')
            result.append({**expected, 'document_exists': actual['document_exists'],
                           'location_exists': actual['location_exists']})
    plan = {'project': project, 'actor_sha256': hashlib.sha256(actor.encode()).hexdigest(),
            'documents': result, 'scan_issues': issues}
    if share_owned:
        plan['share_owned_editorial'] = True
    digest = hashlib.sha256(json.dumps(plan, ensure_ascii=False, sort_keys=True,
                                       separators=(',', ':')).encode('utf-8')).hexdigest()
    return result, digest


def write_event(report, event):
    report.write(json.dumps(event, ensure_ascii=False, separators=(',', ':')) + '\n')
    report.flush()


def preview_existing_editorial(client, preview, digest):
    hashes = sorted({item['sha256'] for item in preview if item['document_exists']})
    candidates = []
    for offset in range(0, len(hashes), BATCH_SIZE):
        batch = hashes[offset:offset + BATCH_SIZE]
        result = client.rpc('preview_owned_editorial_documents', {'p_hashes': batch})
        if (not isinstance(result, list) or len(result) != len(batch)
                or any(not isinstance(item, dict) or type(item.get('has_profile')) is not bool
                       or type(item.get('shared')) is not bool for item in result)
                or sorted(item.get('sha256') for item in result) != batch):
            raise ImportErrorSafe('Réponse de partage inattendue ; aucune contribution partagée')
        candidates.extend(result)
    candidates.sort(key=lambda item: item['sha256'])
    plan = {'base_plan': digest, 'share_existing_editorial': candidates}
    bound = hashlib.sha256(json.dumps(plan, ensure_ascii=False, sort_keys=True,
                                      separators=(',', ':')).encode('utf-8')).hexdigest()
    return candidates, bound


def share_existing_editorial(client, candidates, report):
    hashes = [item['sha256'] for item in candidates if item['has_profile']]
    for offset in range(0, len(hashes), SHARE_BATCH_SIZE):
        try:
            result = client.rpc('share_owned_editorial_documents', {
                'p_hashes': hashes[offset:offset + SHARE_BATCH_SIZE], 'p_confirmed': True})
            if (not isinstance(result, dict) or type(result.get('shared')) is not int
                    or type(result.get('shared_windows')) is not int
                    or type(result.get('prepared')) is not int or type(result.get('skipped')) is not int
                    or type(result.get('prepared_windows')) is not int
                    or result.get('sources_reviewed') is not False or result.get('documents_exposed') is not False):
                raise ImportErrorSafe('Unexpected sharing response')
            write_event(report, {'event': 'editorial_shared', 'fact_associations': result['shared'],
                                 'window_associations': result['shared_windows'], 'sources_reviewed': False,
                                 'documents_exposed': False, 'prepared': result['prepared'],
                                 'prepared_windows': result['prepared_windows'], 'skipped': result['skipped']})
        except (ImportErrorSafe, ValueError, TypeError, KeyError, AttributeError):
            write_event(report, {'event': 'stopped', 'stage': 'editorial_sharing',
                                 'message': 'Sharing may be partial; run a new preview before resuming.'})
            raise ImportErrorSafe('Partage interrompu : consulte le journal privé et prévisualise à nouveau.') from None
    write_event(report, {'event': 'completed', 'published': False, 'reviewed': False, 'editorial_shared': True})


def execute(client, documents, preview, report, share_owned=False):
    """Send each document once; stop on uncertainty and keep a private journal."""
    exchanges = {}
    for index, (doc, expected) in enumerate(zip(documents, preview), 1):
        try:
            result = client.rpc('import_knowledge_library_document', {
                'p_location': doc['path'], 'p_kind': doc['kind'], 'p_content': doc['content']})
            if (not isinstance(result, dict) or result.get('sha256') != expected['sha256']
                    or result.get('published') is not False or result.get('reviewed') is not False
                    or type(result.get('inserted')) is not bool
                    or type(result.get('location_added')) is not bool):
                raise ImportErrorSafe('Réponse d’import inattendue ; le dernier document peut déjà être enregistré')
            exchange = result.get('exchange_id')
            if exchange is not None:
                exchanges.setdefault(str(uuid.UUID(exchange)), set()).add(doc['path'])
            write_event(report, {'event': 'document', 'path': doc['path'], 'sha256': expected['sha256'],
                                 'inserted': result.get('inserted'), 'location_added': result.get('location_added'),
                                 'issue': result.get('issue'), 'has_profile': exchange is not None})
            if index % 50 == 0 or index == len(documents):
                print(f'Documents traités : {index}/{len(documents)}', flush=True)
        except (ImportErrorSafe, ValueError, TypeError, KeyError, AttributeError):
            write_event(report, {'event': 'stopped', 'stage': 'document', 'path': doc['path'],
                                 'message': 'Outcome may be uncertain; run a new preview before resuming.'})
            raise ImportErrorSafe('Import interrompu : certains documents peuvent être enregistrés. Consulte le journal privé et prévisualise à nouveau.') from None
    for index, exchange in enumerate(sorted(exchanges), 1):
        try:
            result = client.rpc('prepare_knowledge_library_profile_facts', {'p_exchange': exchange})
            if (not isinstance(result, dict) or result.get('published') is not False
                    or result.get('reviewed') is not False or not isinstance(result.get('items'), list)):
                raise ImportErrorSafe('Unexpected preparation response')
            # Keep source paths and item numbers so the curator can locate a
            # conflict, without recording account or exchange identifiers.
            write_event(report, {'event': 'facts', 'paths': sorted(exchanges[exchange]),
                                 'statuses': [item.get('status') for item in result['items']],
                                 'items': [{key: item[key] for key in ('index', 'field', 'status', 'sqlstate')
                                            if key in item} for item in result['items']],
                                 'issue': result.get('issue')})
            if index % 25 == 0 or index == len(exchanges):
                print(f'Profils examinés : {index}/{len(exchanges)}', flush=True)
        except (ImportErrorSafe, ValueError, TypeError, KeyError, AttributeError):
            write_event(report, {'event': 'stopped', 'stage': 'facts',
                                 'message': 'Documents are saved; run a new preview before resuming.'})
            raise ImportErrorSafe('Préparation interrompue : consulte le journal privé et prévisualise à nouveau.') from None
    if share_owned:
        for offset in range(0, len(exchanges), SHARE_BATCH_SIZE):
            try:
                result = client.rpc('share_owned_editorial_profiles', {
                    'p_exchanges': sorted(exchanges)[offset:offset + SHARE_BATCH_SIZE], 'p_confirmed': True})
                if (not isinstance(result, dict) or type(result.get('shared')) is not int
                        or type(result.get('shared_windows')) is not int
                        or type(result.get('prepared')) is not int or type(result.get('skipped')) is not int
                        or type(result.get('prepared_windows')) is not int
                        or result.get('sources_reviewed') is not False or result.get('documents_exposed') is not False):
                    raise ImportErrorSafe('Unexpected sharing response')
                write_event(report, {'event': 'editorial_shared', 'associations': result['shared'],
                                     'window_associations': result['shared_windows'], 'prepared': result['prepared'],
                                     'prepared_windows': result['prepared_windows'], 'skipped': result['skipped'],
                                     'sources_reviewed': False, 'documents_exposed': False})
            except (ImportErrorSafe, ValueError, TypeError, KeyError, AttributeError):
                write_event(report, {'event': 'stopped', 'stage': 'editorial_sharing',
                                     'message': 'Sharing may be partial; run a new preview before resuming.'})
                raise ImportErrorSafe('Partage interrompu : consulte le journal privé et prévisualise à nouveau.') from None
    write_event(report, {'event': 'completed', 'published': False, 'reviewed': False,
                         'editorial_shared': share_owned})


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory')
    parser.add_argument('--project-ref', required=True, help='Exact Supabase project reference')
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument('--preview', action='store_true')
    mode.add_argument('--apply', action='store_true')
    parser.add_argument('--expected-plan', help='Fingerprint from the immediately preceding preview')
    parser.add_argument('--share-owned-editorial', action='store_true',
                        help='Share prepared estimates only when all selected profiles are owned editorial contributions')
    parser.add_argument('--share-existing', action='store_true',
                        help='Share selected owned profiles already archived, without uploading or re-importing documents')
    parser.add_argument('--report', required=True, help='New owner-only JSONL journal')
    args = parser.parse_args()
    if not sys.stdin.isatty() or not sys.stderr.isatty():
        parser.error('Un terminal interactif est requis ; ne transmets jamais les identifiants en arguments ou par un tube')
    if not PROJECT.fullmatch(args.project_ref):
        parser.error('Référence de projet Supabase invalide')
    if args.apply and not re.fullmatch(r'[0-9a-f]{64}', args.expected_plan or ''):
        parser.error('--apply exige l’empreinte à 64 caractères de la prévisualisation')
    if args.preview and args.expected_plan:
        parser.error('--expected-plan est réservé à --apply')
    if args.share_existing and args.share_owned_editorial:
        parser.error('Choisis soit --share-existing, soit --share-owned-editorial')
    if Path(args.report).exists():
        parser.error('Le rapport existe déjà ; choisis un autre emplacement')
    documents, issues = collect(args.directory)
    if not documents:
        raise ImportErrorSafe('Aucun document reconnu')
    print(f'Projet cible : {args.project_ref} ; documents : {len(documents)} ; éléments signalés : {len(issues)}')
    public_key = read_secret('Clé publiable Supabase (sb_publishable_…) : ')
    client = SupabaseClient(args.project_ref, public_key)
    del public_key
    email = input('Adresse du compte curateur : ').strip()
    password = read_secret('Mot de passe du compte curateur : ')
    try:
        actor = client.login(email, password)
    finally:
        password = None
    print('Compte connecté : ' + (email[:2] + '***@' + email.split('@')[-1] if '@' in email else 'curateur'))
    del email
    preview, digest = build_preview(client, args.project_ref, actor, documents, issues, args.share_owned_editorial)
    del actor
    existing_editorial = []
    if args.share_existing:
        existing_editorial, digest = preview_existing_editorial(client, preview, digest)
    new_docs = len({d['sha256'] for d in preview if not d['document_exists']})
    new_locations = len({(d['sha256'], d['location']) for d in preview if not d['location_exists']})
    print(f'Prévisualisation : {new_docs} nouveaux contenus ; {new_locations} nouveaux emplacements ; plan : {digest}')
    if args.share_owned_editorial:
        print('Partage prévu : seules les estimations éditoriales et recommandations préparées des profils sélectionnés ; les documents restent privés.')
    if args.share_existing:
        print(f"Profils déjà archivés dans la sélection : {sum(item['has_profile'] for item in existing_editorial)} ; aucun document ne sera envoyé.")
    if args.apply and digest != args.expected_plan:
        raise ImportErrorSafe('Projet, compte, documents ou état de la base modifiés depuis la prévisualisation ; aucun import effectué')
    confirmation = ('PARTAGER ' if args.share_existing else 'IMPORTER-ET-PARTAGER ' if args.share_owned_editorial else 'IMPORTER ') + args.project_ref
    if args.apply and input(f'Pour confirmer, tape {confirmation} : ').strip() != confirmation:
        raise ImportErrorSafe('Confirmation absente ; aucun import effectué')
    flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, 'O_NOFOLLOW', 0)
    fd = os.open(args.report, flags, 0o600)
    with os.fdopen(fd, 'w', encoding='utf-8') as report:
        write_event(report, {'event': 'preview', 'project': args.project_ref, 'plan_sha256': digest,
                             'new_documents': new_docs, 'new_locations': new_locations, 'issues': issues})
        for candidate in preview:
            write_event(report, {'event': 'candidate', **candidate})
        for candidate in existing_editorial:
            write_event(report, {'event': 'editorial_candidate', **candidate})
        if args.apply:
            if args.share_existing:
                share_existing_editorial(client, existing_editorial, report)
            else:
                execute(client, documents, preview, report, args.share_owned_editorial)
    print('Journal privé :', args.report)
    print('Aucune approbation ni publication de version effectuée.')


if __name__ == '__main__':
    try:
        main()
    except (OSError, ValueError, ImportErrorSafe, KeyboardInterrupt) as error:
        print(str(error) or 'Interruption : un import partiel est possible ; consulte le journal privé.', file=sys.stderr)
        sys.exit(1)
