#!/usr/bin/env python3
"""Offline tests execute the runner's actual guards, never login/mutate a lab."""
import ast
from pathlib import Path
import unittest
import urllib.parse
import urllib.request

SOURCE = Path(__file__).with_name('run-admin.py').read_text()
TREE = ast.parse(SOURCE)


class Response:
    def __enter__(self): return self
    def __exit__(self, *unused): pass
    def read(self, limit): return b'{}'


class Opener:
    def __init__(self): self.calls = []
    def open(self, request, timeout):
        self.calls.append(request)
        return Response()


class Guards(unittest.TestCase):
    def setUp(self):
        names = {'require', 'authorize_mutation', 'api', 'NoRedirect'}
        definitions = ast.Module(body=[n for n in TREE.body if isinstance(n, (ast.FunctionDef, ast.ClassDef)) and n.name in names], type_ignores=[])
        self.opener = Opener()
        self.ns = {'urllib': urllib, 'operator': 'test-only', 'owned': {'owned'}, 'allowed_names': {'run-target'},
                   'URL': 'http://127.0.0.1:18096', 'opener': self.opener, 'json': __import__('json')}
        exec(compile(definitions, 'actual-admin-guards', 'exec'), self.ns)

    def guard(self, method, route, body=None, **kwargs):
        self.ns['authorize_mutation'](method, route, body, **kwargs)

    def test_exact_owned_endpoints(self):
        for method, path in [('POST', '/Users?userId=owned'), ('POST', '/Users/Password?userId=owned'),
                             ('POST', '/Users/owned/Policy'), ('DELETE', '/Users/owned')]:
            self.ns['api'](path, method, {})
        self.assertEqual(len(self.opener.calls), 4)
        self.assertTrue(all(r.full_url.startswith('http://127.0.0.1:18096/Users') for r in self.opener.calls))

    def test_foreign_targets_refused_before_network(self):
        for path, method in [('/Users?userId=foreign', 'POST'), ('/Users/foreign', 'DELETE'), ('/Users/foreign/Policy', 'POST')]:
            with self.assertRaises(RuntimeError): self.ns['api'](path, method, {})
        self.assertEqual(self.opener.calls, [])

    def test_owned_query_is_not_authority_for_global_apis(self):
        for path in ('/System/Restart?userId=owned', '/Library/Refresh?userId=owned', '/Items/item?userId=owned', '/ScheduledTasks/Running/task?userId=owned'):
            with self.assertRaises(RuntimeError): self.ns['api'](path, 'POST', {})
        self.assertEqual(self.opener.calls, [])

    def test_traversal_duplicate_query_and_wrong_method(self):
        for method, path in [('POST', '//other/Users'), ('POST', '/Users/owned/../Policy'),
                             ('POST', '/Users/owned/Policy#fragment'), ('DELETE', '/Users?userId=owned'),
                             ('POST', '/Users?userId=owned&userId=foreign'), ('POST', '/Users?userId=owned&extra=value'),
                             ('POST', '/Users/%6fwned/Policy'), ('POST', '/Users/owned')]:
            with self.assertRaises(RuntimeError): self.guard(method, path)

    def test_create_and_login_only_explicit_run_names(self):
        self.guard('POST', '/Users/New', {'Name': 'run-target'}, bootstrap=True)
        self.guard('POST', '/Users/AuthenticateByName', {'Username': 'run-target'}, login=True)
        for path, body in [('/Users/New', {'Name': 'other'}), ('/Users/AuthenticateByName', {'Username': 'other'}),
                           ('/Users/New', None), ('/Users/New', [])]:
            with self.assertRaises(RuntimeError): self.guard('POST', path, body, bootstrap=True, login=True)
        with self.assertRaises(RuntimeError): self.guard('POST', '/Users/New', {'Name': 'run-target'})

    def test_body_identity_cannot_override_owned_query(self):
        for key in ('Id', 'UserId'):
            with self.assertRaises(RuntimeError): self.ns['api']('/Users?userId=owned', 'POST', {key: 'foreign'})
        self.assertEqual(self.opener.calls, [])

    def test_redirects_not_followed(self):
        self.assertIsNone(self.ns['NoRedirect']().redirect_request(None, None, 307, 'redirect', {}, 'https://other/'))

    def test_same_guard_wired_into_proxy_and_operator(self):
        for name in ('api', 'Proxy'):
            node = next(n for n in TREE.body if isinstance(n, (ast.FunctionDef, ast.ClassDef)) and n.name == name)
            self.assertTrue(any(isinstance(x, ast.Call) and isinstance(x.func, ast.Name) and x.func.id == 'authorize_mutation' for x in ast.walk(node)))


if __name__ == '__main__':
    unittest.main()
