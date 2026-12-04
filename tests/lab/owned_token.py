#!/usr/bin/env python3
"""Own-token expiry fixture. Marked native lab HOME only; no production/keyring.

The independent observer token is never passed to the UI/backend as a replacement.
Only the active run's two newly created device tokens may be revoked. Reports,
credentials, snapshots and old-token state remain private outside source control.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import urllib.error
import urllib.parse
import urllib.request

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('action', choices=['revoke', 'fresh', 'gate', 'final', 'cleanup'])
args = parser.parse_args()
os.umask(0o077)


def require(ok, label):
    if not ok:
        raise RuntimeError(label)


home = Path.home().resolve()
require(home.name == 'home' and home.parent.parent.name == 'runs', 'not an isolated native lab home')
work = home.parent
root = work.parent.parent
require(json.loads((root / '.finarchy-lab').read_text())['project'] == 'finarchy-validation-lab', 'wrong lab marker')
require(Path(os.environ['XDG_DATA_HOME']).resolve() == home / 'data', 'wrong data home')
credentials = json.loads((root / 'credentials.json').read_text())
url = credentials['url']
require(url == 'http://127.0.0.1:18096', 'wrong lab URL')
config = json.loads((home / 'config/finarchy/config.json').read_text())
control_home = work / 'control-home'
control = json.loads((control_home / 'config/finarchy/config.json').read_text())
for c in (config, control):
    require(c['server'] == url and c['serverId'] == credentials['serverId'], 'wrong saved route/identity')
require(config['userId'] == control['userId'] and config['deviceId'] != control['deviceId'], 'observer is not an independent device')
movie = json.loads((root / 'operations/playback-items.json').read_text())['movieId']


def token_of(profile):
    paths = list((profile / 'data/finarchy').glob('token*'))
    require(len(paths) == 1 and paths[0].is_file() and not paths[0].is_symlink() and paths[0].stat().st_size <= 16384,
            'unexpected isolated credential storage')
    return paths[0].read_text().strip()


token, peer = token_of(home), token_of(control_home)
require(token != peer, 'native client borrowed observer token')


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())


def request(path, auth=None, body=None):
    headers = {'Accept-Encoding': 'identity', 'Content-Type': 'application/json'}
    if auth:
        headers['Authorization'] = 'MediaBrowser Token="' + auth + '"'
    req = urllib.request.Request(url + path, data=None if body is None else json.dumps(body).encode(), headers=headers)
    with opener.open(req, timeout=10) as response:
        data = response.read(512 * 1024 + 1)
    require(len(data) <= 512 * 1024, 'oversized lab response')
    return json.loads(data) if data else None


def valid(auth):
    require(request('/Users/Me', auth)['Id'] == config['userId'], 'wrong authenticated account')


def expired(auth):
    try:
        request('/Users/Me', auth)
    except urllib.error.HTTPError as error:
        require(error.code == 401, 'unexpected token rejection')
    else:
        raise RuntimeError('test token was not expired')


require(request('/System/Info/Public')['Id'] == credentials['serverId'], 'live server identity changed')
item_path = '/Users/' + urllib.parse.quote(config['userId'], safe='') + '/Items/' + urllib.parse.quote(movie, safe='')
state_path = work / 'expired-token-state.private.json'
result = {'action': args.action}
if args.action == 'revoke':
    require(not state_path.exists(), 'this run already revoked a token')
    valid(token); valid(peer)
    state = {'oldToken': token, 'deviceId': config['deviceId'], 'userData': request(item_path, peer)['UserData']}
    with state_path.open('x') as out:
        json.dump(state, out)
    request('/Sessions/Logout', token, {})
    expired(token); valid(peer)
    # Snapshot after revocation: subsequent sign-in must not replay held progress.
    state['userData'] = request(item_path, peer)['UserData']
    state_path.write_text(json.dumps(state))
    result.update(oldTokenRejected=True, independentTokenStillValid=True)
else:
    state = json.loads(state_path.read_text())
    require(config['deviceId'] == state['deviceId'], 'native saved device identity changed')
    require(token != state['oldToken'], 'sign-in did not issue a fresh token')
    valid(token); valid(peer); expired(state['oldToken'])
    result.update(freshIndependentToken=True, independentTokenStillValid=True, oldTokenStillRejected=True)
    if args.action in ('fresh', 'gate'):
        require(request(item_path, peer)['UserData'] == state['userData'], 'unconfirmed recovery changed server history')
        digest = hashlib.sha256(token.encode()).hexdigest()
        if args.action == 'fresh':
            state['freshTokenHash'] = digest
            state_path.write_text(json.dumps(state))
        else:
            require(state.get('freshTokenHash') == digest, 'credentials changed before confirmation')
        result['historyUnchangedBeforeExplicitRecovery'] = True
    else:
        require(state.get('freshTokenHash') == hashlib.sha256(token.encode()).hexdigest(), 'unexpected fresh credential')
        audits = [json.loads(line) for line in (work / 'expired-audit-snapshots.private.jsonl').read_text().splitlines()]
        require([a['records'] for a in audits] == [1, 1, 1, 0] and audits[0]['digest'] == audits[1]['digest'], 'unexpected checkpoint recovery audits')
        records = json.loads((work / 'expired-owned-records.private.json').read_text())
        require(len(records) == 1 and records[0]['server'] == url and records[0]['user_id'] == config['userId'] and records[0]['item_id'] == movie,
                'wrong held checkpoint owner')
        data = request(item_path, token)['UserData']
        require(abs(data['PlaybackPositionTicks'] / 10000 - records[0]['sample']['position_ms']) < 2000,
                'recovered server position does not match actual native final sample')
        result['recoveredPositionVerified'] = True
        if args.action == 'cleanup':
            require(not list((home / 'data/finarchy').glob('playback-*.json')), 'checkpoint remains; no cleanup')
            sessions = request('/Sessions?' + urllib.parse.urlencode({'DeviceId': config['deviceId']}), token)
            require(all(not s.get('NowPlayingItem') for s in sessions if s.get('DeviceId') == config['deviceId']), 'native session still playing')
            request('/Sessions/Logout', peer, {}); request('/Sessions/Logout', token, {})
            expired(peer); expired(token)
            # Old-token invalidation and two explicit own-device logouts only;
            # watch-data verification above occurred before discarding credentials.
            result.update(ownedTokensReleased=2, noPersistedCheckpoint=True)
with (work / 'expired-token-audits.private.jsonl').open('a') as out:
    out.write(json.dumps(result) + '\n')
print(json.dumps(result))
