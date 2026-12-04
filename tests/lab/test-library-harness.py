#!/usr/bin/env python3
"""Execute actual library mutation-scope guards offline; no lab/Docker access."""
import ast
import json
import hashlib
import tempfile
from pathlib import Path
import unittest
import urllib.parse
import uuid

TREE = ast.parse(Path(__file__).with_name('run-libraries.py').read_text())


class ScopeTests(unittest.TestCase):
    def setUp(self):
        nodes = [n for n in TREE.body if isinstance(n, (ast.FunctionDef, ast.ClassDef)) and n.name in ('require', 'Scope', 'owned_library', 'owned_pending_library')]
        ns = {'urllib': urllib, 'json': json, 'uuid': uuid}
        exec(compile(ast.Module(body=nodes, type_ignores=[]), 'actual-library-guard', 'exec'), ns)
        self.pending_binding = ns['owned_pending_library']
        self.binding = ns['owned_library']
        self.scope = ns['Scope']('owned-actor', ['owned-0', 'owned-1'], ['/media/owned/primary', '/media/owned/secondary'])
        self.scope.actor = 'actor-id'; self.scope.library = 'library-id'; self.scope.name = 'owned-0'

    def route(self, endpoint, **q): return endpoint + '?' + urllib.parse.urlencode(q, doseq=True)

    def test_exact_owned_rename(self):
        self.scope.authorize('POST', self.route('/Library/VirtualFolders/Name', name='owned-0', newName='owned-1', refreshLibrary='false'))

    def test_foreign_names_and_scan_flags(self):
        for patch in ({'name': 'foreign'}, {'newName': 'foreign'}, {'refreshLibrary': 'true'}):
            q = {'name': 'owned-0', 'newName': 'owned-1', 'refreshLibrary': 'false', **patch}
            with self.assertRaises(RuntimeError): self.scope.authorize('POST', self.route('/Library/VirtualFolders/Name', **q))

    def test_global_refresh_tasks_items_never_allowed(self):
        for path in ('/Library/Refresh', '/Items/library-id/Refresh', '/ScheduledTasks/Running/task', '/System/Restart'):
            with self.assertRaises(RuntimeError): self.scope.authorize('POST', path+'?libraryId=library-id')

    def test_options_id_and_shape(self):
        self.scope.authorize('POST', '/Library/VirtualFolders/LibraryOptions', {'Id': 'library-id', 'LibraryOptions': {}})
        for body in ({'Id': 'foreign', 'LibraryOptions': {}}, {'Id': 'library-id', 'LibraryOptions': {}, 'extra': True}, None):
            with self.assertRaises(RuntimeError): self.scope.authorize('POST', '/Library/VirtualFolders/LibraryOptions', body)

    def test_create_only_before_adoption_exact_path_type_and_no_scan(self):
        self.scope.library = None
        q = {'name': 'owned-0', 'collectionType': 'movies', 'refreshLibrary': 'false', 'paths': '/media/owned/primary'}
        self.scope.authorize('POST', self.route('/Library/VirtualFolders', **q), {})
        for patch in ({'paths': '/media/foreign'}, {'paths': ['/media/owned/primary', '/media/foreign']}, {'collectionType': 'tvshows'}, {'refreshLibrary': 'true'}):
            with self.assertRaises(RuntimeError): self.scope.authorize('POST', self.route('/Library/VirtualFolders', **{**q, **patch}), {})
        self.scope.library = 'library-id'
        with self.assertRaises(RuntimeError): self.scope.authorize('POST', self.route('/Library/VirtualFolders', **q), {})

    def test_path_changes_only_owned_secondary(self):
        route = self.route('/Library/VirtualFolders/Paths', refreshLibrary='false')
        self.scope.authorize('POST', route, {'Name': 'owned-0', 'Path': '/media/owned/secondary'})
        for value in ('/media/owned/primary', '/media/foreign', '/media/owned/../foreign'):
            with self.assertRaises(RuntimeError): self.scope.authorize('POST', route, {'Name': 'owned-0', 'Path': value})
        self.scope.authorize('DELETE', self.route('/Library/VirtualFolders/Paths', name='owned-0', path='/media/owned/secondary', refreshLibrary='false'))

    def test_removal_exact_name_false_refresh_no_extra(self):
        self.scope.authorize('DELETE', self.route('/Library/VirtualFolders', name='owned-0', refreshLibrary='false'))
        for q in ({'name': 'foreign', 'refreshLibrary': 'false'}, {'name': 'owned-0'}, {'name': 'owned-0', 'refreshLibrary': 'false', 'deleteFiles': 'true'}):
            with self.assertRaises(RuntimeError): self.scope.authorize('DELETE', self.route('/Library/VirtualFolders', **q))

    def test_only_owned_actor_routes(self):
        self.scope.authorize('POST', '/Users/actor-id/Policy', {'IsAdministrator': False})
        self.scope.authorize('DELETE', '/Users/actor-id')
        self.scope.authorize('POST', '/Users/AuthenticateByName', {'Username': 'owned-actor'})
        for method, path, body in [('DELETE', '/Users/foreign', None), ('POST', '/Users/foreign/Policy', {}), ('POST', '/Users/AuthenticateByName', {'Username': 'foreign'}), ('POST', '/Users/New', {'Name': 'owned-actor', 'Password': 'test-only'})]:
            with self.assertRaises(RuntimeError): self.scope.authorize(method, path, body)

    def test_actual_transport_tuple_decoded_before_binding(self):
        row = {'ItemId': 'library-id', 'Name': 'owned-0', 'LibraryOptions': {'future': True}}
        self.assertEqual(self.binding((200, json.dumps([row]).encode()), 'library-id', 'owned-0'), row)

    def test_failed_foreign_or_ambiguous_fresh_binding(self):
        for status, value in [(403, []), (200, {}), (200, []), (200, [{'ItemId': 'foreign', 'Name': 'owned-0'}]),
                              (200, [{'ItemId': 'library-id', 'Name': 'owned-0'}]*2)]:
            with self.assertRaises(RuntimeError): self.binding((status, json.dumps(value).encode()), 'library-id', 'owned-0')

    def test_pending_operator_rollback_requires_receipt_and_exact_baseline(self):
        baseline = [{'ItemId': 'b'*32, 'Name': 'Original'}]
        pending = {'ItemId': '', 'Name': 'owned-1', 'Locations': ['/media/owned/primary']}
        receipt = {'method':'POST','route':self.route('/Library/VirtualFolders/Name', name='owned-0', newName='owned-1', refreshLibrary='false'),'status':204}
        self.assertEqual(self.pending_binding(baseline+[pending], baseline, 'a'*32, 'owned-1', ['/media/owned/primary'], [receipt]), pending)
        for rows, receipts in [(baseline+[pending], []), (baseline+[pending,pending], [receipt]),
                               (baseline+[{**pending,'Locations':['/foreign']}], [receipt]),
                               (baseline+[{**pending,'ItemId':'c'*32}], [receipt]),
                               ([{**baseline[0],'Name':'Changed'},pending], [receipt])]:
            with self.assertRaises(RuntimeError): self.pending_binding(rows, baseline, 'a'*32, 'owned-1', ['/media/owned/primary'], receipts)
        with self.assertRaises(RuntimeError): self.pending_binding(baseline+[pending], baseline, 'b'*32, 'owned-1', ['/media/owned/primary'], [receipt])

    def test_pending_null_metadata_requires_unchanged_persisted_options(self):
        tree = ast.parse(Path(__file__).with_name('pending_library_probe.py').read_text())
        ns = {'hashlib': hashlib}
        definitions = [n for n in tree.body if isinstance(n, ast.FunctionDef) and n.name in ('require', 'pending_metadata')]
        exec(compile(ast.Module(body=definitions, type_ignores=[]), 'actual-pending-metadata', 'exec'), ns)
        before = {'Name':'Old','ItemId':'a'*32,'Locations':['/owned'],'LibraryOptions':{'preserve':True},'RefreshStatus':'Idle'}
        current = {**before,'Name':'New','ItemId':'','LibraryOptions':None,'RefreshStatus':None}
        with tempfile.TemporaryDirectory() as temp:
            p = Path(temp)/'options.xml'; p.write_bytes(b'<unchanged-options/>')
            digest = hashlib.sha256(p.read_bytes()).hexdigest()
            ns['pending_metadata'](current, before, p, digest)
            for patch in ({'Locations':['/foreign']},{'LibraryOptions':{'preserve':False}},{'RefreshStatus':'Running'}):
                with self.assertRaises(RuntimeError): ns['pending_metadata']({**current,**patch}, before, p, digest)
            p.write_bytes(b'<changed-options/>')
            with self.assertRaises(RuntimeError): ns['pending_metadata'](current, before, p, digest)

    def test_traversal_fragments_wrong_methods(self):
        for method, route in [('POST', '//other/Library/VirtualFolders'), ('POST', '/Library/VirtualFolders/../Refresh'), ('DELETE', '/Library/VirtualFolders/LibraryOptions'), ('DELETE', '/Users/actor-id#fragment')]:
            with self.assertRaises(RuntimeError): self.scope.authorize(method, route)


class SafetyAuditTests(unittest.TestCase):
    def setUp(self):
        tree = ast.parse(Path(__file__).with_name('safety_library_probe.py').read_text())
        ns = {'urllib': urllib}
        nodes = [n for n in tree.body if isinstance(n, ast.FunctionDef) and n.name in ('require', 'verify_definition', 'verify_writes')]
        exec(compile(ast.Module(body=nodes, type_ignores=[]), 'actual-safety-audit', 'exec'), ns)
        self.definition = ns['verify_definition']; self.writes = ns['verify_writes']
        self.paths = ['/media/owned/primary','/media/owned/secondary']
        self.before = {'ItemId':'a'*32,'Name':'owned','Locations':self.paths[:1],'RefreshStatus':'Idle','LibraryOptions':{'Provider':'preserve','PathInfos':[{'Path':self.paths[0],'NetworkPath':'preserve'}]}}
        self.original = [{'ItemId':'b'*32,'Name':'Original'}]

    def test_actual_folder_audit_rejects_foreign_metadata_and_identity_changes(self):
        added = json.loads(json.dumps(self.before)); added['Locations'] = self.paths
        added['LibraryOptions']['PathInfos'].append({'Path':self.paths[1]})
        self.definition(self.original+[added],self.original,self.before,self.paths,added=True)
        self.definition(self.original,self.original,self.before,self.paths,deleted=True)
        for mutate in (lambda r:r.update(ItemId='foreign'),lambda r:r['LibraryOptions'].update(Provider='changed'),lambda r:r['LibraryOptions']['PathInfos'][0].update(NetworkPath='foreign'),lambda r:r.update(RefreshStatus='Running')):
            bad = json.loads(json.dumps(added));mutate(bad)
            with self.assertRaises(RuntimeError):self.definition(self.original+[bad],self.original,self.before,self.paths,added=True)
        with self.assertRaises(RuntimeError):self.definition([],self.original,self.before,self.paths,deleted=True)

    def test_actual_native_receipt_audit_rejects_replay_wrong_name_and_scan(self):
        receipts = [{'method':'POST','route':'/Library/VirtualFolders/Paths?refreshLibrary=false','status':204},
                    {'method':'DELETE','route':'/Library/VirtualFolders/Paths?'+urllib.parse.urlencode({'name':'owned','path':self.paths[1],'refreshLibrary':'false'}),'status':204},
                    {'method':'DELETE','route':'/Library/VirtualFolders?name=owned&refreshLibrary=false','status':204}]
        self.writes(receipts,'deleted','owned',self.paths)
        self.writes(receipts[:2],'wrong-name','owned',self.paths)
        for bad in (receipts+receipts[-1:],receipts[:2]+[{**receipts[-1],'route':'/Library/VirtualFolders?name=foreign&refreshLibrary=false'}],receipts[:2]+[{**receipts[-1],'route':'/Library/VirtualFolders?name=owned&refreshLibrary=true'}]):
            with self.assertRaises(RuntimeError):self.writes(bad,'deleted','owned',self.paths)
        with self.assertRaises(RuntimeError):self.writes(receipts,'wrong-name','owned',self.paths)


if __name__ == '__main__': unittest.main()
