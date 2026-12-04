#!/usr/bin/env python3
"""Explicitly approved disposable library safety group; never scan/restart.

One uniquely owned library at a time, one fresh actor, generated fixture copies.
Failures retain ownership/snapshots/evidence; no automatic failed-fixture cleanup.
"""
import argparse
import hashlib
import http.server
import json
import os
from pathlib import Path
import queue
import secrets
import shutil
import sqlite3
import subprocess
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

os.umask(0o077)
REPO = Path(__file__).resolve().parents[2]
ROOT = Path.home() / '.local/share/finarchy-validation-lab'
URL = 'http://127.0.0.1:18096'


def require(ok, label):
    if not ok:
        raise RuntimeError(label)


class Scope:
    """Pure exact-resource guard, also exercised offline from actual source."""
    def __init__(self, actor_name, names, paths):
        self.actor_name = actor_name
        self.names = set(names)
        self.paths = list(paths)
        self.actor = None
        self.library = None
        self.name = None

    def authorize(self, method, route, body=None):
        p = urllib.parse.urlsplit(route)
        require(route.startswith('/') and not route.startswith('//') and not p.fragment, 'unsafe route')
        q = urllib.parse.parse_qs(p.query, keep_blank_values=True)
        if p.path == '/Users/AuthenticateByName':
            require(method == 'POST' and not q and isinstance(body, dict) and body.get('Username') == self.actor_name, 'foreign login')
        elif p.path == '/Users/New':
            require(self.actor is None and method == 'POST' and not q and isinstance(body, dict)
                    and set(body) == {'Name', 'Password'} and body['Name'] == self.actor_name, 'foreign actor create')
        elif self.actor and p.path == '/Users/' + self.actor + '/Policy':
            require(method == 'POST' and not q and isinstance(body, dict), 'bad actor policy')
        elif self.actor and p.path == '/Users/' + self.actor:
            require(method == 'DELETE' and not q and body is None, 'bad actor delete')
        elif p.path == '/Library/VirtualFolders' and method == 'POST':
            require(self.library is None and set(q) == {'name', 'collectionType', 'refreshLibrary', 'paths'}
                    and q['name'] == [min(self.names)] and q['collectionType'] == ['movies']
                    and q['refreshLibrary'] == ['false'] and q['paths'] == [self.paths[0]] and body == {}, 'unsafe library create')
        elif self.library and p.path == '/Library/VirtualFolders/Name':
            require(method == 'POST' and set(q) == {'name', 'newName', 'refreshLibrary'}
                    and q['name'] == [self.name] and len(q['newName']) == 1 and q['newName'][0] in self.names
                    and q['refreshLibrary'] == ['false'] and body is None, 'unsafe rename')
        elif self.library and p.path == '/Library/VirtualFolders/LibraryOptions':
            require(method == 'POST' and not q and isinstance(body, dict) and set(body) == {'Id', 'LibraryOptions'}
                    and body['Id'] == self.library and isinstance(body['LibraryOptions'], dict), 'unsafe options target')
        elif self.library and p.path == '/Library/VirtualFolders/Paths' and method == 'POST':
            require(q == {'refreshLibrary': ['false']} and body == {'Name': self.name, 'Path': self.paths[1]}, 'unsafe path add')
        elif self.library and p.path == '/Library/VirtualFolders/Paths' and method == 'DELETE':
            require(q == {'name': [self.name], 'path': [self.paths[1]], 'refreshLibrary': ['false']} and body is None, 'unsafe path remove')
        elif self.library and p.path == '/Library/VirtualFolders' and method == 'DELETE':
            require(q == {'name': [self.name], 'refreshLibrary': ['false']} and body is None, 'unsafe library remove')
        else:
            raise RuntimeError('unapproved resource/method; scans and global mutations forbidden')


def owned_library(response, library_id, name):
    """Decode the transport tuple before checking fresh mutation-target identity."""
    status, raw = response
    require(status == 200, 'could not verify current library binding')
    rows = json.loads(raw)
    require(isinstance(rows, list), 'invalid fresh library list')
    found = [r for r in rows if isinstance(r, dict) and r.get('ItemId') == library_id and r.get('Name') == name]
    require(len(found) == 1, 'owned library identity/name no longer matches')
    return found[0]


def owned_pending_library(rows, baseline, original_id, name, paths, receipts):
    """Operator rollback ONLY: old new-UUID + guarded rename receipt + exact scope.

    This never supplies an identity to Finarchy and is not reachable from the proxy.
    """
    require(uuid.UUID(original_id).hex not in {uuid.UUID(r['ItemId']).hex for r in baseline}, 'rollback ID was not newly owned')
    found = [r for r in rows if r.get('Name') == name]
    require(len(found) == 1 and found[0].get('ItemId') in ('', None) and found[0].get('Locations') == paths
            and [r for r in rows if r.get('Name') != name] == baseline, 'pending rollback scope mismatch')
    accepted = [r for r in receipts if r['method'] == 'POST' and r['route'].startswith('/Library/VirtualFolders/Name?') and r['status'] in (200, 204)]
    require(len(accepted) == 1, 'missing/ambiguous accepted rename receipt')
    q = urllib.parse.parse_qs(urllib.parse.urlsplit(accepted[0]['route']).query)
    require(q.get('newName') == [name] and q.get('refreshLibrary') == ['false'] and len(q.get('name', [])) == 1,
            'pending rollback receipt mismatch')
    return found[0]


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *a, **kw): return None


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--platform', choices=['offscreen', 'wayland'], default='wayland')
    parser.add_argument('--scenario', choices=['full', 'pending-identity', 'library-safety'], default='full')
    parser.add_argument('--lose-rename-response', action='store_true')
    args = parser.parse_args()
    require(not args.lose_rename_response or args.scenario == 'pending-identity', 'lost-response option requires pending-identity scenario')
    require(json.loads((ROOT / '.finarchy-lab').read_text())['project'] == 'finarchy-validation-lab', 'wrong marker')
    creds = json.loads((ROOT / 'credentials.json').read_text())
    require(creds['url'] == URL, 'wrong route')
    c = json.loads(subprocess.check_output(['docker', 'inspect', 'finarchy-validation-lab-jellyfin-1']))[0]
    h = c['HostConfig']
    require(c['State']['Running'] and c['Config']['Labels']['com.docker.compose.project'] == 'finarchy-validation-lab'
            and c['Config']['Image'] == 'jellyfin/jellyfin:12.4@sha256:fea863d0cd9ec445985d9c75fc6ed64e38a1d2766cf0c250a33d553f4fc1b771'
            and c['Config']['User'] == '1000:1000' and h['ReadonlyRootfs'] and not h['PortBindings'], 'unsafe lab')
    require(h['CapDrop'] == ['ALL'] and not h['CapAdd'] and not h['Devices'] and 'no-new-privileges:true' in h['SecurityOpt']
            and h['Memory'] == 2147483648 and h['NanoCpus'] == 2000000000 and h['PidsLimit'] == 256, 'unsafe resources')
    require(set(c['NetworkSettings']['Networks']) == {'finarchy-validation-lab_sandbox'}
            and json.loads(subprocess.check_output(['docker', 'network', 'inspect', 'finarchy-validation-lab_sandbox']))[0]['Internal'], 'unsafe network')
    require(len(c['Mounts']) == 3 and {(m['Destination'], m['RW']) for m in c['Mounts']} == {('/config', True), ('/cache', True), ('/media', False)}
            and all(m['Type'] == 'bind' and Path(m['Source']).resolve() == ROOT / m['Destination'].lstrip('/') for m in c['Mounts']), 'unsafe mounts')
    if args.platform == 'wayland':
        monitors = json.loads(subprocess.check_output(['hyprctl', 'monitors', '-j']))
        sid = os.environ.get('XDG_SESSION_ID', '')
        require(sid.isalnum(), 'missing desktop session')
        s = dict(x.split('=', 1) for x in subprocess.check_output(['loginctl', 'show-session', sid, '-p', 'User', '-p', 'Active', '-p', 'LockedHint'], text=True).splitlines())
        require(any(m.get('dpmsStatus') and not m.get('disabled', False) for m in monitors)
                and s.get('User') == str(os.getuid()) and s.get('Active') == 'yes' and s.get('LockedHint') == 'no', 'desktop not awake/unlocked/owned-active')
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())
    prefix = ('finarchy-r15-' if args.scenario == 'library-safety' else 'finarchy-r13-') + secrets.token_hex(5)
    # ASCII ordinal prefix makes the creation name explicit, not dependent on Unicode ordering.
    names = [prefix + '-0 & δοκιμή', prefix + '-1 concurrent', prefix + '-2 native']
    paths = ['/media/' + prefix + '/primary', '/media/' + prefix + '/secondary']
    scope = Scope(prefix + '-admin', names, paths)
    suffix = {'pending-identity': '-library-identity', 'library-safety': '-library-remaining', 'full': '-libraries'}[args.scenario]
    work = ROOT / 'runs' / (time.strftime('%Y%m%d-%H%M%S') + suffix)
    writes = []
    mutex = threading.Lock()
    manifest = {'prefix': prefix, 'serverId': creds['serverId'], 'containerId': c['Id'], 'names': names, 'paths': paths,
                'platform': args.platform, 'scenario': args.scenario, 'loseRenameResponse': args.lose_rename_response,
                'actorName': scope.actor_name, 'actor': None, 'library': None, 'work': str(work)}

    def persist():
        manifest.update(actor=scope.actor, library=scope.library, currentName=scope.name)
        (work / 'ownership.private.json').write_text(json.dumps(manifest, indent=2))

    def upstream(route, method='GET', body=None, headers=None, guard=True, pending_cleanup=False):
        require(route.startswith('/') and not route.startswith('//'), 'unsafe upstream route')
        if method != 'GET' and guard:
            scope.authorize(method, route, body)
            if route.startswith('/Library/') and not (urllib.parse.urlsplit(route).path == '/Library/VirtualFolders' and method == 'POST'):
                fresh = upstream('/Library/VirtualFolders')
                if pending_cleanup:
                    require(args.scenario == 'pending-identity' and method == 'DELETE'
                            and urllib.parse.urlsplit(route).path == '/Library/VirtualFolders', 'invalid operator rollback operation')
                    current = owned_pending_library(json.loads(fresh[1]), baseline, scope.library, scope.name, [paths[0]], writes)
                else:
                    current = owned_library(fresh, scope.library, scope.name)
                if urllib.parse.urlsplit(route).path.endswith('/LibraryOptions'):
                    before = current['LibraryOptions']; after = body['LibraryOptions']
                    changed = {k for k in set(before) | set(after) if before.get(k) != after.get(k)}
                    require(changed <= {'EnableRealtimeMonitor', 'AutomaticRefreshIntervalDays', 'PreferredMetadataLanguage', 'MetadataCountryCode', 'SeasonZeroDisplayName'}, 'unsafe option changes')
                    require(not after.get('EnableRealtimeMonitor') and after.get('AutomaticRefreshIntervalDays') == 0, 'monitor/periodic refresh must remain disabled')
        headers = headers if headers is not None else {'Authorization': 'MediaBrowser Token="' + creds['admin']['token'] + '"'}
        request = urllib.request.Request(URL + route, method=method, data=json.dumps(body).encode() if body is not None else None,
                                         headers={**headers, 'Content-Type': 'application/json', 'Accept-Encoding': 'identity'})
        try: response = opener.open(request, timeout=20)
        except urllib.error.HTTPError as e: response = e
        with response:
            raw = response.read(2 * 1024 * 1024 + 1); status = response.status
        require(len(raw) <= 2 * 1024 * 1024 and not 300 <= status < 400, 'oversized/redirected response')
        if method != 'GET' and urllib.parse.urlsplit(route).path != '/Users/AuthenticateByName' and work.exists():
            with mutex:
                writes.append({'method': method, 'route': route, 'status': status})
                (work / 'writes.private.json').write_text(json.dumps(writes))
        if 200 <= status < 300 and urllib.parse.urlsplit(route).path == '/Library/VirtualFolders/Name':
            scope.name = urllib.parse.parse_qs(urllib.parse.urlsplit(route).query)['newName'][0]; persist()
        return status, raw

    def api(route, method='GET', body=None, pending_cleanup=False):
        status, raw = upstream(route, method, body, pending_cleanup=pending_cleanup)
        require(200 <= status < 300, 'operator request rejected; inspect private evidence')
        return json.loads(raw) if raw else None

    require(api('/System/Info/Public')['Id'] == creds['serverId'], 'wrong live server')
    me = api('/Users/Me')
    require(me['Id'] == creds['admin']['userId'] and me['Policy']['IsAdministrator'] and not me['Policy']['IsDisabled'], 'wrong operator')
    require(not any(s.get('NowPlayingItem') for s in api('/Sessions')), 'lab playback active')
    tasks = api('/ScheduledTasks')
    require(not any(t.get('State') == 'Running' for t in tasks), 'lab task running; pause, do not cancel')
    baseline = api('/Library/VirtualFolders'); users = api('/Users')
    require(not any(p == '/media' or paths[0] == p or paths[0].startswith(p.rstrip('/') + '/') for r in baseline for p in r['Locations']), 'fixture overlaps original library')
    work.mkdir(); (work / '.libraries-run').write_text(prefix)
    snapshot = work / 'snapshot-before.private'; snapshot.mkdir()
    for p in (ROOT / 'config').rglob('*'):
        require(not p.is_symlink(), 'config contains symlink')
        if not p.is_file() or p.name.endswith(('-wal', '-shm')): continue
        target = snapshot / p.relative_to(ROOT / 'config'); target.parent.mkdir(parents=True, exist_ok=True)
        if p.suffix in ('.db', '.sqlite', '.sqlite3'):
            with sqlite3.connect('file:' + str(p) + '?mode=ro', uri=True) as db, sqlite3.connect(target) as dst:
                db.backup(dst); require(dst.execute('PRAGMA integrity_check').fetchone()[0] == 'ok', 'bad DB snapshot')
        else: shutil.copy2(p, target)
    (work / 'libraries-before.private.json').write_text(json.dumps(baseline))
    (work / 'users-before.private.json').write_text(json.dumps(users))
    def media_hashes():
        return {str(p.relative_to(ROOT / 'media')): hashlib.sha256(p.read_bytes()).hexdigest() for p in (ROOT / 'media').rglob('*') if p.is_file()}
    media_before = media_hashes(); (work / 'media-before.private.json').write_text(json.dumps(media_before))
    fixture = ROOT / 'media' / prefix
    require(not fixture.exists(), 'fixture exists')
    for name in ('primary', 'secondary'): (fixture / name).mkdir(parents=True)
    source = next(p for p in (ROOT / 'media').rglob('*.mp4') if p.stat().st_size < 10_000_000 and prefix not in str(p))
    shutil.copy2(source, fixture / 'primary' / 'Generated copy.mp4')
    if args.scenario == 'library-safety':
        shutil.copy2(source, fixture / 'secondary' / 'Generated secondary.mp4')
    (fixture / '.libraries-fixture').write_text(prefix)
    manifest.update(password=secrets.token_urlsafe(25), fixture=str(fixture), generatedCopySha256=hashlib.sha256(source.read_bytes()).hexdigest(), backendSha256=hashlib.sha256((REPO / 'target/release/finarchy').read_bytes()).hexdigest())
    persist()
    control = work / 'control.private.json'; control.write_text('{"dropRename":false}')
    clients = []; checks = []; native_result = None; success = False

    def check(ok, label):
        require(ok, label); checks.append(label); print('PASS: ' + label, flush=True)

    class Proxy(http.server.BaseHTTPRequestHandler):
        def log_message(self, *a): pass
        def do_GET(self): self.forward()
        def do_POST(self): self.forward()
        def do_DELETE(self): self.forward()
        def forward(self):
            try:
                length = int(self.headers.get('Content-Length', '0')); require(0 <= length <= 1024 * 1024, 'oversized request')
                data = self.rfile.read(length) if length else None
                body = json.loads(data) if data else None
                headers = {k: v for k, v in self.headers.items() if k.lower() not in ('host', 'connection', 'content-length', 'transfer-encoding')}
                status, raw = upstream(self.path, self.command, body, headers)
                if self.command == 'POST' and urllib.parse.urlsplit(self.path).path == '/Library/VirtualFolders/Name' and json.loads(control.read_text())['dropRename'] and 200 <= status < 300:
                    self.close_connection = True; return
                self.send_response(status); self.send_header('Content-Length', str(len(raw))); self.end_headers(); self.wfile.write(raw)
            except (OSError, ValueError, RuntimeError, TypeError) as error:
                with (work / 'proxy-refusals.private.log').open('a') as log:
                    log.write(type(error).__name__ + ': ' + str(error) + '\n')
                self.close_connection = True
    proxy = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Proxy)
    threading.Thread(target=proxy.serve_forever, daemon=True).start()
    address = 'http://127.0.0.1:' + str(proxy.server_port)
    manifest['proxy'] = address; persist()

    class Client:
        def __init__(self, name):
            self.home = work / name; self.home.mkdir()
            guard = self.home / 'guards'; guard.mkdir(); tool = guard / 'secret-tool'; tool.write_text('#!/bin/sh\nexit 1\n'); tool.chmod(0o700)
            self.env = {**os.environ, 'HOME': str(self.home), 'XDG_CONFIG_HOME': str(self.home / 'config'), 'XDG_DATA_HOME': str(self.home / 'data'), 'XDG_CACHE_HOME': str(self.home / 'cache'),
                        'PATH': str(guard) + ':' + os.environ['PATH'], 'FINARCHY_BIN': str(REPO / 'target/release/finarchy')}
            for key in ('DBUS_SESSION_BUS_ADDRESS', 'HTTP_PROXY', 'HTTPS_PROXY', 'ALL_PROXY', 'http_proxy', 'https_proxy', 'all_proxy'): self.env.pop(key, None)
            self.serial = 0; self.messages = queue.Queue()
            self.log = (self.home / 'rpc.private.jsonl').open('w'); self.err = (self.home / 'stderr.private.log').open('w')
            self.process = subprocess.Popen([self.env['FINARCHY_BIN']], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=self.err, env=self.env, text=True)
            clients.append(self)
            def read():
                for line in self.process.stdout:
                    self.log.write(line); self.log.flush(); self.messages.put(json.loads(line))
            threading.Thread(target=read, daemon=True).start()
            self.rpc('login', {'server': address, 'user': scope.actor_name, 'password': manifest['password']})
            cfg = json.loads((self.home / 'config/finarchy/config.json').read_text())
            require(cfg['server'] == address and cfg['serverId'] == creds['serverId'] and cfg['userId'] == scope.actor, 'client identity escaped')
        def rpc(self, method, params=None, error=None):
            self.serial += 1; ident = str(self.serial)
            self.process.stdin.write(json.dumps({'jsonrpc': '2.0', 'id': ident, 'method': method, 'params': params or {}}) + '\n'); self.process.stdin.flush()
            deadline = time.monotonic() + 40
            while True:
                result = self.messages.get(timeout=max(.01, deadline - time.monotonic()))
                if str(result.get('id')) != ident: continue
                if error is not None:
                    require('error' in result and error.lower() in result['error']['message'].lower(), 'missing expected RPC refusal; inspect private transcript'); return result
                require('error' not in result, 'RPC rejected; inspect private transcript'); return result['result']
        def close(self):
            if self.process.poll() is None: self.process.stdin.close(); self.process.wait(timeout=15)

    try:
        actor = api('/Users/New', 'POST', {'Name': scope.actor_name, 'Password': manifest['password']})
        require(actor['Name'] == scope.actor_name and uuid.UUID(actor['Id']).hex not in {uuid.UUID(u['Id']).hex for u in users}, 'actor identity not newly owned')
        scope.actor = actor['Id']; persist()
        policy = api('/Users/' + scope.actor)['Policy']; policy['IsAdministrator'] = True
        api('/Users/' + scope.actor + '/Policy', 'POST', policy)
        client = Client('backend-home')
        before = api('/Library/VirtualFolders')
        create = {'action': 'create', 'name': names[0], 'collectionType': 'movies', 'paths': [paths[0]]}
        client.rpc('libraries', create, error='Confirm')
        check(api('/Library/VirtualFolders') == before, 'unconfirmed create preserves all library definitions')
        client.rpc('libraries', {**create, 'confirmed': True})
        now = api('/Library/VirtualFolders'); extra = [r for r in now if r['ItemId'] not in {x['ItemId'] for x in baseline}]
        require(len(extra) == 1 and extra[0]['Name'] == names[0] and extra[0]['Locations'] == [paths[0]], 'created library ownership mismatch')
        scope.library = extra[0]['ItemId']; uuid.UUID(scope.library); scope.name = names[0]; persist()
        check(True, 'confirmed Unicode/query-encoded create makes exactly one owned library')
        def detail(): return client.rpc('libraries', {'action': 'get', 'libraryId': scope.library})
        def args_for(action): return {'action': action, 'confirmed': True, 'libraryId': scope.library, 'expected': detail()['expected']}
        def row():
            found = [x for x in api('/Library/VirtualFolders') if x['ItemId'] == scope.library]; require(len(found) == 1, 'owned ID lost'); return found[0]
        d = detail(); old_options = row()['LibraryOptions']
        client.rpc('libraries', {**args_for('options.save'), 'expectedOptions': d['options'], 'changes': {'EnableRealtimeMonitor': False, 'AutomaticRefreshIntervalDays': 0, 'PreferredMetadataLanguage': 'el'}})
        expected_options = {**old_options, 'EnableRealtimeMonitor': False, 'AutomaticRefreshIntervalDays': 0, 'PreferredMetadataLanguage': 'el'}
        check(row()['LibraryOptions'] == expected_options, 'safe options save preserves every unedited provider/path/unknown option')
        if args.scenario == 'full':
            # Historical broad campaign remains separate from the bounded pending-ID regression.
            stale = detail()
            api('/Library/VirtualFolders/Name?' + urllib.parse.urlencode({'name': scope.name, 'newName': names[1], 'refreshLibrary': 'false'}), 'POST')
            client.rpc('libraries', {'action': 'name.save', 'confirmed': True, 'libraryId': scope.library, 'expected': stale['expected'], 'name': names[2]}, error='changed on Jellyfin')
            check(row()['Name'] == names[1], 'stale rename cannot overwrite newer server name')
            stale = detail(); options = row()['LibraryOptions']; changed = {**options, 'SeasonZeroDisplayName': 'Run-owned special season'}
            api('/Library/VirtualFolders/LibraryOptions', 'POST', {'Id': scope.library, 'LibraryOptions': changed})
            client.rpc('libraries', {**args_for('options.save'), 'expectedOptions': stale['options'], 'changes': {'SeasonZeroDisplayName': 'Rejected stale value'}}, error='changed on Jellyfin')
            check(row()['LibraryOptions'] == changed, 'stale option write cannot overwrite concurrent owned edit')
            client.rpc('libraries', {**args_for('path.add'), 'path': paths[1]})
            check(set(row()['Locations']) == set(paths), 'add folder targets only the owned secondary server path')
            client.rpc('libraries', {**args_for('path.remove'), 'path': paths[1]})
            check(row()['Locations'] == [paths[0]], 'remove secondary folder keeps owned primary media path')
            before = row(); client.rpc('libraries', {**args_for('remove'), 'confirmName': 'wrong'}, error='Type the exact')
            check(row() == before, 'wrong typed library removal preserves full owned definition')
            policy['IsAdministrator'] = False; api('/Users/' + scope.actor + '/Policy', 'POST', policy)
            client.rpc('libraries', {'action': 'name.save', 'confirmed': True, 'libraryId': scope.library, 'expected': stale['expected'], 'name': names[2]}, error='administrator')
            check(row() == before, 'revoked actor cannot submit a library write with its existing token')
            policy['IsAdministrator'] = True; api('/Users/' + scope.actor + '/Policy', 'POST', policy)
        if args.scenario == 'library-safety':
            stale = detail(); changed = {**row()['LibraryOptions'], 'SeasonZeroDisplayName': 'Owned concurrent option'}
            api('/Library/VirtualFolders/LibraryOptions', 'POST', {'Id': scope.library, 'LibraryOptions': changed})
            before = row(); count = len(writes)
            client.rpc('libraries', {**args_for('options.save'), 'expectedOptions': stale['options'], 'changes': {'SeasonZeroDisplayName': 'Rejected stale option'}}, error='changed on Jellyfin')
            check(row() == before and len(writes) == count, 'stale options refuse before any write and preserve full concurrent settings')
            stale = detail()
            api('/Library/VirtualFolders/Paths?refreshLibrary=false', 'POST', {'Name': scope.name, 'Path': paths[1]})
            before = row(); count = len(writes)
            check(set(before['Locations']) == set(paths), 'owned external folder add keeps real identity and original folders')
            client.rpc('libraries', {'action': 'path.remove', 'confirmed': True, 'libraryId': scope.library, 'expected': stale['expected'], 'path': paths[1]}, error='changed on Jellyfin')
            check(row() == before and len(writes) == count, 'stale folder snapshot cannot remove a concurrently added path')
            client.rpc('libraries', {**args_for('path.remove'), 'path': paths[1]})
            check(row()['Locations'] == [paths[0]] and (fixture / 'secondary/Generated secondary.mp4').read_bytes() == source.read_bytes(), 'fresh confirmed folder removal preserves secondary media bytes')
            expected = detail()['expected']; before = row()
            policy['IsAdministrator'] = False; api('/Users/' + scope.actor + '/Policy', 'POST', policy)
            count = len(writes)
            client.rpc('libraries', {'action': 'path.add', 'confirmed': True, 'libraryId': scope.library, 'expected': expected, 'path': paths[1]}, error='administrator')
            check(row() == before and len(writes) == count, 'existing actor token cannot write after administrator permission is revoked')
            policy['IsAdministrator'] = True; api('/Users/' + scope.actor + '/Policy', 'POST', policy)
            check(detail()['library']['id'] == scope.library, 'restored owned actor can freshly read the exact library again')
        native = Client('native-home'); native.close()
        manifest.update(nativeHome=str(native.home), nativeWritesBefore=len(writes), nativeBaseline=row())
        config_file = ROOT / 'config/root/default' / scope.name / 'options.xml'
        require(config_file.is_file() and not config_file.is_symlink() and config_file.stat().st_size <= 1024 * 1024, 'missing/unsafe own library options file')
        manifest['libraryOptionsFileSha256'] = hashlib.sha256(config_file.read_bytes()).hexdigest()
        persist()
        for module in ('Commons', 'services'): (work / module).symlink_to(Path('/usr/share/omarchy/shell') / module)
        (work / 'ui').symlink_to(REPO / 'ui')
        if args.platform == 'offscreen':
            (work / 'Ui').mkdir()
            for p in Path('/usr/share/omarchy/shell/Ui').iterdir(): (work / 'Ui' / p.name).symlink_to(p)
            (work / 'Ui/KeyboardPanel.qml').unlink(); (work / 'Ui/KeyboardPanel.qml').symlink_to(REPO / 'tests/keyboard-panel-offscreen.qml')
        else: (work / 'Ui').symlink_to('/usr/share/omarchy/shell/Ui')
        pending = args.scenario == 'pending-identity'
        qml_name = {'pending-identity': 'pending-library.qml', 'library-safety': 'safety-library.qml', 'full': 'libraries.qml'}[args.scenario]
        probe_name = {'pending-identity': 'pending_library_probe.py', 'library-safety': 'safety_library_probe.py', 'full': 'library_probe.py'}[args.scenario]
        (work / 'shell.qml').write_text((REPO / 'tests/lab' / qml_name).read_text())
        env = {**native.env, 'QT_QPA_PLATFORM': args.platform, 'FINARCHY_LIBRARY_WORK': str(work), 'FINARCHY_LIBRARY_ID': scope.library,
               'FINARCHY_LIBRARY_NAME': names[2], 'FINARCHY_LIBRARY_PROBE': str(REPO / 'tests/lab' / probe_name),
               'FINARCHY_LIBRARY_SECONDARY_PATH': paths[1],
               'FINARCHY_LIBRARY_VALID_ID': baseline[0]['ItemId'], 'FINARCHY_LIBRARY_LOSE_RESPONSE': '1' if args.lose_rename_response else '0'}
        if args.platform == 'offscreen': env['QT_QUICK_BACKEND'] = 'software'
        focus = json.loads(subprocess.check_output(['hyprctl', 'activewindow', '-j'])) if args.platform == 'wayland' else None
        try:
            with (work / 'native-runtime.private.log').open('w') as log:
                child = subprocess.Popen(['quickshell', '--no-color', '-p', str(work / 'shell.qml')], env=env, stdout=log, stderr=log)
                try: child.wait(timeout=150)
                except subprocess.TimeoutExpired:
                    child.terminate(); child.wait(timeout=15); raise RuntimeError('owned native library test timed out')
        finally:
            if focus and focus.get('address') and any(x['address'] == focus['address'] for x in json.loads(subprocess.check_output(['hyprctl', 'clients', '-j']))):
                subprocess.run(['hyprctl', 'eval', 'hl.dispatch(hl.dsp.focus({window="address:'+focus['address']+'"}))'], stdout=subprocess.DEVNULL)
        text = (work / 'native-runtime.private.log').read_text()
        results = [json.loads(x.split('LIBRARY_RESULT: ', 1)[1]) for x in text.splitlines() if 'LIBRARY_RESULT: ' in x]
        require(child.returncode == 0 and results and results[-1]['failures'] == 0 and not any(x in text for x in ('TypeError', 'ReferenceError', 'Binding loop', 'Unable to assign')), 'native library checks failed; retain fixtures')
        native_result = results[-1]; check(True, 'native library scenario passed independent real-server audits')
        for item in clients: item.close()
        final = None
        if pending:
            after = api('/Library/VirtualFolders')
            owned_pending_library(after, baseline, scope.library, scope.name, [paths[0]], writes)
            check(True, 'real rename leaves an unresolved ID while original definitions stay unchanged')
            # Explicit operator rollback after all client checks, NOT an app fallback.
            api('/Library/VirtualFolders?' + urllib.parse.urlencode({'name': scope.name, 'refreshLibrary': 'false'}), 'DELETE', pending_cleanup=True)
        elif args.scenario == 'library-safety':
            check(api('/Library/VirtualFolders') == baseline, 'native typed removal already restored original library definitions')
        else:
            final = Client('cleanup-home')
            final.rpc('libraries', {'action': 'remove', 'confirmed': True, 'libraryId': scope.library, 'expected': final.rpc('libraries', {'action': 'get', 'libraryId': scope.library})['expected'], 'confirmName': scope.name})
        check(api('/Library/VirtualFolders') == baseline, 'explicit owned-library removal restores complete original definitions')
        check((fixture / 'primary/Generated copy.mp4').is_file() and hashlib.sha256((fixture / 'primary/Generated copy.mp4').read_bytes()).hexdigest() == hashlib.sha256(source.read_bytes()).hexdigest(), 'library removal did not delete or change generated media file')
        if args.scenario == 'library-safety':
            check((fixture / 'secondary/Generated secondary.mp4').read_bytes() == source.read_bytes(), 'native folder and library removal preserve secondary media too')
        if final: final.close()
        api('/Users/' + scope.actor, 'DELETE')
        shape = lambda rows: {u['Id']: (u['Name'], u['Policy'], u['Configuration']) for u in rows}
        check(shape(api('/Users')) == shape(users), 'original account set/policies/preferences restored; only owned actor removed')
        require((fixture / '.libraries-fixture').read_text() == prefix and fixture.parent == ROOT / 'media', 'unsafe fixture cleanup')
        expected_files = {'.libraries-fixture', 'primary/Generated copy.mp4'}
        if args.scenario == 'library-safety': expected_files.add('secondary/Generated secondary.mp4')
        require({str(p.relative_to(fixture)) for p in fixture.rglob('*') if p.is_file()} == expected_files, 'unexpected fixture files; pause cleanup')
        if args.scenario == 'library-safety': (fixture / 'secondary/Generated secondary.mp4').unlink()
        (fixture / 'primary/Generated copy.mp4').unlink(); (fixture / '.libraries-fixture').unlink()
        (fixture / 'primary').rmdir(); (fixture / 'secondary').rmdir(); fixture.rmdir()
        check(media_hashes() == media_before, 'all original generated media bytes and file set unchanged after owned-copy cleanup')
        check(not any('/Refresh' in w['route'] or 'refreshLibrary=true' in w['route'] for w in writes), 'write audit contains no scan/global refresh request')
        success = True
    except Exception as e:
        (work / 'failure.private.log').write_text(type(e).__name__ + ': ' + str(e))
    finally:
        for client in clients:
            try: client.close()
            except (OSError, subprocess.SubprocessError): pass
        proxy.shutdown(); proxy.server_close(); persist()
        report = {'passed': success, 'scenario': args.scenario, 'loseRenameResponse': args.lose_rename_response, 'checks': checks, 'native': native_result, 'ownedLibraryAndActorRemoved': success,
                  'failure': None if success else 'inspect private failure log; owned fixtures retained', 'scope': 'owned generated library only; no scans/plugins/tasks/restarts/production'}
        (work / 'report.json').write_text(json.dumps(report, indent=2)); print(json.dumps(report, indent=2)); print('Private evidence:', work)
    return 0 if success else 1


if __name__ == '__main__': raise SystemExit(main())
