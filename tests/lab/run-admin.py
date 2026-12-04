#!/usr/bin/env python3
"""Approved disposable-lab Users safety slice; never production or global cleanup.

Creates only uniquely prefixed run-owned accounts, snapshots first, uses fresh
client profiles, records exact rollback targets privately. No plugin/task/library
mutations, server restarts or recovery replay. Failed fixtures are retained.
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

os.umask(0o077)
REPO = Path(__file__).resolve().parents[2]
ROOT = Path.home() / '.local/share/finarchy-validation-lab'
URL = 'http://127.0.0.1:18096'
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--platform', choices=['wayland', 'offscreen'], default='wayland')
args = parser.parse_args()


def require(ok, message):
    if not ok:
        raise RuntimeError(message)


require(json.loads((ROOT / '.finarchy-lab').read_text())['project'] == 'finarchy-validation-lab', 'wrong marker')
creds = json.loads((ROOT / 'credentials.json').read_text())
require(creds['url'] == URL, 'wrong fixed lab URL')
container = json.loads(subprocess.check_output(['docker', 'inspect', 'finarchy-validation-lab-jellyfin-1']))[0]
require(container['State']['Running'] and container['Config']['Labels']['com.docker.compose.project'] == 'finarchy-validation-lab'
        and container['HostConfig']['ReadonlyRootfs'] and not container['HostConfig']['PortBindings'], 'unsafe container')
require(container['Config']['Image'] == 'jellyfin/jellyfin:12.4@sha256:fea863d0cd9ec445985d9c75fc6ed64e38a1d2766cf0c250a33d553f4fc1b771'
        and container['Config']['User'] == '1000:1000', 'wrong image/user')
limits = container['HostConfig']
require(limits['CapDrop'] == ['ALL'] and not limits['CapAdd'] and not limits['Devices']
        and 'no-new-privileges:true' in limits['SecurityOpt'] and limits['NanoCpus'] == 2000000000
        and limits['Memory'] == 2147483648 and limits['PidsLimit'] == 256, 'unsafe capabilities/resources')
require(set(container['NetworkSettings']['Networks']) == {'finarchy-validation-lab_sandbox'}
        and len(container['Mounts']) == 3
        and {(m['Destination'], m['RW']) for m in container['Mounts']} == {('/config', True), ('/cache', True), ('/media', False)}
        and all(m['Type'] == 'bind' and Path(m['Source']).resolve() == ROOT / m['Destination'].lstrip('/') for m in container['Mounts']), 'foreign mounts/network')
require(json.loads(subprocess.check_output(['docker', 'network', 'inspect', 'finarchy-validation-lab_sandbox']))[0]['Internal'], 'not isolated')
if args.platform == 'wayland':
    monitors = json.loads(subprocess.check_output(['hyprctl', 'monitors', '-j']))
    require(any(m.get('dpmsStatus') and not m.get('disabled', False) for m in monitors), 'wake display first')
    session = os.environ.get('XDG_SESSION_ID', '')
    require(session.isalnum(), 'missing explicit desktop session')
    data = subprocess.check_output(['loginctl', 'show-session', session, '-p', 'User', '-p', 'Active', '-p', 'LockedHint'], text=True)
    state = dict(x.split('=', 1) for x in data.splitlines() if '=' in x)
    require(state.get('User') == str(os.getuid()) and state.get('Active') == 'yes' and state.get('LockedHint') == 'no', 'desktop locked/inactive/foreign')


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *unused, **kwargs):
        return None


opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())
owned = set()
prefix = 'finarchy-r11-' + secrets.token_hex(5)
allowed_names = {prefix + '-admin', prefix + '-target'}
operator = creds['admin']['token']


def authorize_mutation(method, route, body=None, bootstrap=False, login=False):
    """Exact method/resource/owned-ID whitelist; a userId on another API is NOT authority."""
    parsed = urllib.parse.urlsplit(route)
    require(route.startswith('/') and not route.startswith('//') and not parsed.fragment, 'unsafe route')
    values = urllib.parse.parse_qs(parsed.query, keep_blank_values=True)
    if parsed.path == '/Users/AuthenticateByName':
        require(login and method == 'POST' and not values and isinstance(body, dict)
                and body.get('Username') in allowed_names, 'foreign login')
    elif parsed.path == '/Users/New':
        require(bootstrap and method == 'POST' and not values and isinstance(body, dict)
                and body.get('Name') in allowed_names, 'foreign create')
    elif parsed.path in ('/Users', '/Users/Password'):
        require(method == 'POST' and set(values) == {'userId'} and len(values['userId']) == 1
                and values['userId'][0] in owned and isinstance(body, dict)
                and all(body.get(k, values['userId'][0]) == values['userId'][0] for k in ('Id', 'UserId')), 'foreign query mutation')
    else:
        parts = parsed.path.split('/')
        require(not values and len(parts) in (3, 4) and parts[:2] == ['', 'Users']
                and parts[2] in owned and ((len(parts) == 3 and method == 'DELETE')
                or (len(parts) == 4 and parts[3] == 'Policy' and method == 'POST')), 'unapproved resource/method/target')


def api(path, method='GET', body=None, token=operator, bootstrap=False):
    require(path.startswith('/') and not path.startswith('//'), 'unsafe route')
    if method != 'GET':
        authorize_mutation(method, path, body, bootstrap=bootstrap)
    req = urllib.request.Request(URL + path, method=method,
                                data=json.dumps(body).encode() if body is not None else None,
                                headers={'Authorization': 'MediaBrowser Token="' + token + '"', 'Content-Type': 'application/json', 'Accept-Encoding': 'identity'})
    with opener.open(req, timeout=20) as response:
        raw = response.read(2 * 1024 * 1024 + 1)
    require(len(raw) <= 2 * 1024 * 1024, 'oversized response')
    return json.loads(raw) if raw else None


require(api('/System/Info/Public')['Id'] == creds['serverId'], 'wrong live server')
me = api('/Users/Me')
require(me['Id'] == creds['admin']['userId'] and me['Policy']['IsAdministrator'] and not me['Policy']['IsDisabled'], 'wrong lab administrator')
require(not any(s.get('NowPlayingItem') for s in api('/Sessions')), 'lab has active playback; pause campaign')
work = ROOT / 'runs' / (time.strftime('%Y%m%d-%H%M%S') + '-admin')
work.mkdir()
(work / '.admin-run').write_text(prefix)
snap = work / 'snapshot-before.private'
snap.mkdir()
# SQLite online backup is transactionally consistent for each DB; never copy a
# live DB without its WAL or silently restore it over a running server.
for source in (ROOT / 'config').rglob('*'):
    if not source.is_file():
        continue
    require(not source.is_symlink(), 'config snapshot contains symlink')
    rel = source.relative_to(ROOT / 'config')
    if source.suffix in ('.db', '.sqlite', '.sqlite3'):
        dest = snap / rel
        dest.parent.mkdir(parents=True, exist_ok=True)
        with sqlite3.connect('file:' + str(source) + '?mode=ro', uri=True, timeout=10) as db, sqlite3.connect(dest) as target:
            db.backup(target)
            require(target.execute('PRAGMA integrity_check').fetchone()[0] == 'ok', 'snapshot integrity failed')
    elif not any(source.name.endswith(x) for x in ('-wal', '-shm')) and 'log' not in rel.parts:
        dest = snap / rel
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source, dest)
baseline = api('/Users')
(work / 'users-before.private.json').write_text(json.dumps(baseline))
(work / 'libraries-before.private.json').write_text(json.dumps(api('/Library/VirtualFolders')))
checks = []
clients = []
password = secrets.token_urlsafe(25)
manifest = {'prefix': prefix, 'serverId': creds['serverId'], 'containerId': container['Id'], 'owned': [],
            'password': password, 'platform': args.platform,
            'backendSha256': hashlib.sha256((REPO / 'target/release/finarchy').read_bytes()).hexdigest(),
            'harnessSha256': {p: hashlib.sha256((REPO / 'tests/lab' / p).read_bytes()).hexdigest() for p in ('run-admin.py', 'admin-probe.py', 'admin-users.qml')},
            'rollback': 'Delete ONLY owned IDs after independently verifying names/policies and no native process. Never restore snapshot automatically.'}


def save_manifest():
    manifest['owned'] = sorted(owned)
    (work / 'ownership.private.json').write_text(json.dumps(manifest, indent=2))


def check(ok, label):
    require(ok, label)
    checks.append(label)
    print('PASS: ' + label, flush=True)


# Private proxy never writes to non-owned users, even if a regression attempts it.
# Only its own actor/target authenticate through it. Drop a response AFTER an
# acknowledged real target write; record counts without credentials/request bodies.
control = work / 'native-control.private.json'
control.write_text('{"dropRename":false}')
proxy_writes = []
lock = threading.Lock()


class Proxy(http.server.BaseHTTPRequestHandler):
    def log_message(self, *unused):
        pass

    def do_GET(self): self.forward()
    def do_POST(self): self.forward()
    def do_DELETE(self): self.forward()

    def forward(self):
        try:
            require(self.path.startswith('/') and not self.path.startswith('//'), 'unsafe proxy route')
            length = int(self.headers.get('Content-Length', '0'))
            require(0 <= length <= 1024 * 1024, 'oversized request')
            body = self.rfile.read(length) if length else None
            path = urllib.parse.urlsplit(self.path)
            if self.command != 'GET':
                authorize_mutation(self.command, self.path, json.loads(body) if body else {}, bootstrap=True, login=True)
            headers = {k: v for k, v in self.headers.items() if k.lower() not in ('host', 'connection', 'content-length', 'transfer-encoding')}
            request = urllib.request.Request(URL + self.path, method=self.command, data=body, headers=headers)
            try:
                response = opener.open(request, timeout=20)
            except urllib.error.HTTPError as e:
                response = e
            with response:
                data = response.read(2 * 1024 * 1024 + 1)
                require(len(data) <= 2 * 1024 * 1024 and not 300 <= response.status < 400, 'unsafe upstream response')
                if self.command in ('POST', 'DELETE') and path.path != '/Users/AuthenticateByName':
                    with lock:
                        proxy_writes.append({'method': self.command, 'route': self.path, 'status': response.status})
                        (work / 'writes.private.json').write_text(json.dumps(proxy_writes))
                fault = json.loads(control.read_text())
                if self.command == 'POST' and path.path == '/Users' and fault.get('dropRename') and response.status in (200, 204):
                    self.close_connection = True
                    return
                self.send_response(response.status)
                self.send_header('Content-Length', str(len(data)))
                self.end_headers()
                self.wfile.write(data)
        except (OSError, ValueError, RuntimeError):
            self.close_connection = True


proxy = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Proxy)
threading.Thread(target=proxy.serve_forever, daemon=True).start()
address = 'http://127.0.0.1:' + str(proxy.server_port)
manifest['proxy'] = address


class Client:
    def __init__(self, name, username):
        self.home = work / name
        self.home.mkdir()
        guard = self.home / 'guards'
        guard.mkdir()
        p = guard / 'secret-tool'
        p.write_text('#!/bin/sh\nexit 1\n'); p.chmod(0o700)
        self.env = {**os.environ, 'HOME': str(self.home), 'XDG_CONFIG_HOME': str(self.home / 'config'),
                    'XDG_DATA_HOME': str(self.home / 'data'), 'XDG_CACHE_HOME': str(self.home / 'cache'),
                    'PATH': str(guard) + ':' + os.environ['PATH'], 'FINARCHY_BIN': str(REPO / 'target/release/finarchy')}
        for key in ('DBUS_SESSION_BUS_ADDRESS', 'HTTP_PROXY', 'HTTPS_PROXY', 'ALL_PROXY', 'http_proxy', 'https_proxy', 'all_proxy'):
            self.env.pop(key, None)
        self.serial = 0
        self.log = (self.home / 'rpc.private.jsonl').open('w')
        self.err = (self.home / 'stderr.private.log').open('w')
        self.messages = queue.Queue()
        self.process = subprocess.Popen([self.env['FINARCHY_BIN']], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                        stderr=self.err, env=self.env, text=True)
        clients.append(self)
        def reader():
            for line in self.process.stdout:
                self.log.write(line); self.log.flush(); self.messages.put(json.loads(line))
        threading.Thread(target=reader, daemon=True).start()
        self.rpc('login', {'server': address, 'user': username, 'password': password})
        cfg = json.loads((self.home / 'config/finarchy/config.json').read_text())
        require(cfg['serverId'] == creds['serverId'] and cfg['server'] == address, 'client identity escaped lab')

    def rpc(self, method, params=None, error=None):
        self.serial += 1
        ident = str(self.serial)
        self.process.stdin.write(json.dumps({'jsonrpc': '2.0', 'id': ident, 'method': method, 'params': params or {}}) + '\n')
        self.process.stdin.flush()
        deadline = time.monotonic() + 40
        while True:
            message = self.messages.get(timeout=max(.01, deadline - time.monotonic()))
            if str(message.get('id')) != ident:
                continue
            if error is not None:
                require('error' in message and error.lower() in message['error']['message'].lower(), 'missing expected refusal: ' + method)
                return message
            require('error' not in message, 'RPC failed: ' + method + '; inspect private transcript')
            return message['result']

    def close(self):
        if self.process.poll() is None:
            self.process.stdin.close()
            self.process.wait(timeout=15)


success = False
failure = None
try:
    actor = api('/Users/New', 'POST', {'Name': prefix + '-admin', 'Password': password}, bootstrap=True)
    actor_id = actor['Id']; owned.add(actor_id); manifest['actor'] = actor_id; save_manifest()
    policy = api('/Users/' + actor_id)['Policy']; policy['IsAdministrator'] = True
    api('/Users/' + actor_id + '/Policy', 'POST', policy)
    admin = Client('backend-admin', prefix + '-admin')
    check(any(u['id'] == actor_id for u in admin.rpc('users')['users']), 'new run-owned administrator reads real user list')
    before = api('/Users')
    admin.rpc('users', {'action': 'create', 'name': prefix + '-target', 'password': password, 'confirmPassword': password}, error='Confirm')
    check(api('/Users') == before, 'unconfirmed create sends no user mutation')
    result = admin.rpc('users', {'action': 'create', 'confirmed': True, 'name': prefix + '-target', 'password': password, 'confirmPassword': password})
    target_id = result['user']['id']; owned.add(target_id); manifest['target'] = target_id; save_manifest()
    check(api('/Users/' + target_id)['Name'] == prefix + '-target', 'confirmed create independently observed on real server')
    normal = Client('backend-viewer', prefix + '-target')
    for method in ('users', 'libraries', 'plugins', 'tasks', 'dashboard'):
        normal.rpc(method, error='administrator')
    check(True, 'normal account cannot access five administrator RPC routes')
    denied_before = api('/Users/' + target_id)
    with lock:
        denied_writes = len(proxy_writes)
    for action in ('name.save', 'policy.save', 'delete'):
        normal.rpc('users', {'action': action, 'confirmed': True, 'userId': target_id,
                            'expectedName': denied_before['Name'], 'name': prefix+'-forbidden',
                            'expected': denied_before['Policy'], 'changes': {'IsDisabled': True},
                            'confirmName': denied_before['Name']}, error='administrator')
    check(api('/Users/' + target_id) == denied_before and len(proxy_writes) == denied_writes, 'normal token cannot rename, change policy or delete even via direct confirmed RPC')
    target = api('/Users/' + target_id)
    base = {'userId': target_id, 'expectedName': target['Name'], 'confirmed': True}
    admin.rpc('users', {**base, 'action': 'delete', 'confirmName': 'wrong'}, error='Type')
    check(api('/Users/' + target_id) == target, 'wrong typed deletion leaves entire target unchanged')
    own_detail = admin.rpc('users', {'action': 'get', 'userId': actor_id})
    self_policy_before = api('/Users/' + actor_id)['Policy']
    for action in ('delete', 'password.remove'):
        admin.rpc('users', {'action': action, 'confirmed': True, 'userId': actor_id, 'expectedName': prefix + '-admin', 'confirmName': prefix + '-admin', 'removePassword': True}, error='own' if action == 'password.remove' else 'cannot delete')
    for patch in ({'IsAdministrator': False}, {'IsDisabled': True}):
        admin.rpc('users', {'action': 'policy.save', 'confirmed': True, 'userId': actor_id, 'expectedName': prefix + '-admin', 'expected': own_detail['policy'], 'changes': patch}, error='own')
    check(api('/Users/' + actor_id)['Policy'] == self_policy_before, 'active administrator self-delete/disable/demotion/password removal rejected')
    # External edit only to this run's target, then submit an old view through Finarchy.
    changed = dict(target); changed['Name'] = prefix + '-concurrent'
    api('/Users?userId=' + target_id, 'POST', changed)
    admin.rpc('users', {**base, 'action': 'name.save', 'name': prefix + '-stale'}, error='name changed')
    check(api('/Users/' + target_id)['Name'] == changed['Name'], 'stale rename cannot overwrite a newer server-side name')
    detail = admin.rpc('users', {'action': 'get', 'userId': target_id})
    fresh_policy = api('/Users/' + target_id)['Policy']
    old_download = fresh_policy['EnableContentDownloading']
    fresh_policy['EnableContentDownloading'] = not old_download
    api('/Users/' + target_id + '/Policy', 'POST', fresh_policy)
    admin.rpc('users', {'action': 'policy.save', 'confirmed': True, 'userId': target_id, 'expectedName': changed['Name'], 'expected': detail['policy'], 'changes': {'EnableContentDownloading': old_download}}, error='changed on Jellyfin')
    check(api('/Users/' + target_id)['Policy']['EnableContentDownloading'] != old_download, 'stale policy edit is rejected without undoing newer value')
    latest = admin.rpc('users', {'action': 'get', 'userId': target_id})
    admin.rpc('users', {'action': 'policy.save', 'confirmed': True, 'userId': target_id, 'expectedName': changed['Name'], 'expected': latest['policy'], 'changes': {'EnableContentDownloading': old_download}})
    check(api('/Users/' + target_id)['Policy']['EnableContentDownloading'] == old_download, 'explicit refreshed policy save succeeds on exact owned target')
    actor_policy = api('/Users/' + actor_id)['Policy']; actor_policy['IsAdministrator'] = False
    api('/Users/' + actor_id + '/Policy', 'POST', actor_policy)
    target_before = api('/Users/' + target_id)
    admin.rpc('users', {'action': 'name.save', 'confirmed': True, 'userId': target_id, 'expectedName': changed['Name'], 'name': prefix + '-forbidden'}, error='administrator')
    check(api('/Users/' + target_id) == target_before, 'revoked administrator token cannot submit a new write')
    actor_policy['IsAdministrator'] = True
    api('/Users/' + actor_id + '/Policy', 'POST', actor_policy)
    # Native UI: actual rename confirmation Cancel, lost ACK, blocked retry, Refresh.
    native = Client('native-home', prefix + '-admin'); native.close()
    manifest['nativeHome'] = str(native.home); manifest['renamed'] = prefix + '-native'
    save_manifest()
    (work / 'native-baseline.private.json').write_text(json.dumps(api('/Users/' + target_id)))
    with lock:
        manifest['nativeWritesBefore'] = len(proxy_writes)
    save_manifest()
    for module in ('Commons', 'services'):
        (work / module).symlink_to(Path('/usr/share/omarchy/shell') / module)
    (work / 'ui').symlink_to(REPO / 'ui')
    if args.platform == 'offscreen':
        (work / 'Ui').mkdir()
        for source in Path('/usr/share/omarchy/shell/Ui').iterdir():
            (work / 'Ui' / source.name).symlink_to(source)
        (work / 'Ui/KeyboardPanel.qml').unlink()
        (work / 'Ui/KeyboardPanel.qml').symlink_to(REPO / 'tests/keyboard-panel-offscreen.qml')
    else:
        (work / 'Ui').symlink_to('/usr/share/omarchy/shell/Ui')
    (work / 'shell.qml').write_text((REPO / 'tests/lab/admin-users.qml').read_text())
    env = {**native.env, 'QT_QPA_PLATFORM': args.platform, 'FINARCHY_ADMIN_WORK': str(work),
           'FINARCHY_ADMIN_TARGET': target_id, 'FINARCHY_ADMIN_RENAMED': manifest['renamed'],
           'FINARCHY_ADMIN_PROBE': str(REPO / 'tests/lab/admin-probe.py')}
    if args.platform == 'offscreen': env['QT_QUICK_BACKEND'] = 'software'
    focus = json.loads(subprocess.check_output(['hyprctl', 'activewindow', '-j'])) if args.platform == 'wayland' else None
    try:
        with (work / 'native-runtime.private.log').open('w') as log:
            child = subprocess.Popen(['quickshell', '--no-color', '-p', str(work / 'shell.qml')], env=env, stdout=log, stderr=log)
            try:
                child.wait(timeout=150)
            except subprocess.TimeoutExpired:
                child.terminate(); child.wait(timeout=15)
                raise RuntimeError('native Users test timed out; inspect retained fixtures')
    finally:
        if focus and focus.get('address'):
            active = json.loads(subprocess.check_output(['hyprctl', 'clients', '-j']))
            if any(x['address'] == focus['address'] for x in active):
                subprocess.run(['hyprctl', 'eval', 'hl.dispatch(hl.dsp.focus({window="address:'+focus['address']+'"}))'], stdout=subprocess.DEVNULL)
    text = (work / 'native-runtime.private.log').read_text()
    rows = [json.loads(x.split('ADMIN_RESULT: ', 1)[1]) for x in text.splitlines() if 'ADMIN_RESULT: ' in x]
    require(child.returncode == 0 and rows and rows[-1]['failures'] == 0
            and not any(x in text for x in ('TypeError', 'ReferenceError', 'Binding loop', 'Unable to assign')), 'native Users checks failed; fixtures retained')
    check(True, 'native confirmation/Cancel/uncertain-write/refresh gates passed against real lab')
    manifest['nativeResult'] = rows[-1]; save_manifest()
    check(api('/Users/' + target_id)['Name'] == manifest['renamed'], 'independent final read confirms exactly one intended native rename')
    # Password verification only on disposable target; never guess a wrong password.
    new_pw = secrets.token_urlsafe(24)
    admin.rpc('users', {'action': 'password.set', 'confirmed': True, 'userId': target_id, 'expectedName': manifest['renamed'], 'password': new_pw, 'confirmPassword': new_pw})
    old_pw = password; password = new_pw; allowed_names.add(manifest['renamed'])
    changed_login = Client('password-proof', manifest['renamed']); password = old_pw
    require(changed_login.rpc('account')['administrator'] is False, 'fresh normal login is not valid')
    check(True, 'fresh disposable-device login independently verifies password replacement')
    # Disable only this disposable target; existing token must no longer pass admin reads.
    p = api('/Users/' + target_id)['Policy']; p['IsDisabled'] = True
    api('/Users/' + target_id + '/Policy', 'POST', p)
    changed_login.rpc('users', error='request')
    check(api('/Users/' + target_id)['Policy']['IsDisabled'], 'disabled disposable account cannot access admin route with its existing token')
    for client in clients: client.close()
    before_delete = api('/Users/' + target_id)
    admin = Client('cleanup-admin', prefix + '-admin')
    admin.rpc('users', {'action': 'delete', 'confirmed': True, 'userId': target_id, 'expectedName': before_delete['Name'], 'confirmName': before_delete['Name']})
    check(not any(u['Id'] == target_id for u in api('/Users')), 'typed confirmed delete removes only disposable target')
    admin.close()
    api('/Users/' + actor_id, 'DELETE')
    after = api('/Users')
    check({u['Id'] for u in after} == {u['Id'] for u in baseline}, 'only both run-owned accounts removed; baseline account set restored')
    check({u['Id']: (u['Name'], u['Policy'], u['Configuration']) for u in after} == {u['Id']: (u['Name'], u['Policy'], u['Configuration']) for u in baseline}, 'baseline names/policies/preferences unchanged')
    check(api('/Library/VirtualFolders') == json.loads((work / 'libraries-before.private.json').read_text()), 'all original library definitions unchanged')
    success = True
except Exception as error:
    failure = type(error).__name__ + ': ' + str(error)
    (work / 'failure.private.log').write_text(failure)
finally:
    for client in clients:
        try: client.close()
        except (OSError, subprocess.SubprocessError): pass
    proxy.shutdown(); proxy.server_close()
    save_manifest()
    report = {'passed': success, 'checks': checks, 'native': manifest.get('nativeResult'), 'failure': None if success else 'inspect private failure log; fixtures retained',
              'scope': 'disposable Users only; no production/library/task/plugin mutations', 'ownedAccountsDeleted': success}
    (work / 'report.json').write_text(json.dumps(report, indent=2))
    print(json.dumps(report, indent=2)); print('Private evidence:', work)
raise SystemExit(0 if success else 1)
