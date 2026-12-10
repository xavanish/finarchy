#!/usr/bin/env python3
"""Read-only playback identity/session/journal/encoder checks; marked lab only.

Raw IDs/process commands stay in the private run. No kills, token borrowing,
checkpoint retries/discards or global cleanup. PID deltas are correlation only.
"""
import json
import os
from pathlib import Path
import stat
import subprocess
import time
import urllib.parse
import urllib.request

os.umask(0o077)


def require(ok, label):
    if not ok:
        raise RuntimeError(label)


def private_json(path):
    require(path.is_file() and not path.is_symlink() and path.stat().st_size <= 512 * 1024
            and stat.S_IMODE(path.stat().st_mode) == 0o600, 'unsafe private record')
    return json.loads(path.read_text())


home = Path.home().resolve()
require(home.name == 'home' and home.parent.parent.name == 'runs', 'not an owned lab HOME')
work = home.parent
root = work.parent.parent
require(json.loads((root / '.finarchy-lab').read_text())['project'] == 'finarchy-validation-lab', 'wrong marker')
require(Path(os.environ['XDG_DATA_HOME']).resolve() == home / 'data'
        and Path(os.environ['XDG_CONFIG_HOME']).resolve() == home / 'config', 'wrong XDG roots')
credentials = private_json(root / 'credentials.json')
url = credentials['url']
require(url == 'http://127.0.0.1:18096', 'wrong fixed lab route')
route = os.environ['FINARCHY_LAB_SERVER']
direct_probe = os.environ.get('FINARCHY_LAB_DIRECT_PROBE') == '1'
if direct_probe:
    proxy = urllib.parse.urlsplit(route)
    require(proxy.scheme == 'http' and proxy.hostname == '127.0.0.1' and proxy.port and proxy.port != 18096
            and not (proxy.path or proxy.query or proxy.fragment or proxy.username), 'wrong private proxy')
else:
    require(route == url, 'wrong endurance route')
config = private_json(home / 'config/finarchy/config.json')
require(config['server'] == route and config['serverId'] == credentials['serverId'], 'saved identity mismatch')
tokens = list((home / 'data/finarchy').glob('token*'))
require(len(tokens) == 1 and tokens[0].is_file() and not tokens[0].is_symlink()
        and tokens[0].stat().st_size < 16384 and stat.S_IMODE(tokens[0].stat().st_mode) == 0o600, 'unsafe own token')
token = tokens[0].read_text().strip()


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())


def get(path, authenticated=True):
    headers = {'Accept-Encoding': 'identity'}
    if authenticated:
        headers['Authorization'] = 'MediaBrowser Token="' + token + '"'
    with opener.open(urllib.request.Request(url + path, headers=headers), timeout=10) as response:
        data = response.read(512 * 1024 + 1)
    require(len(data) <= 512 * 1024, 'oversized response')
    return json.loads(data)


require(get('/System/Info/Public', False)['Id'] == config['serverId'], 'wrong live server')
require(get('/Users/Me')['Id'] == config['userId'], 'wrong live user')
container = json.loads(subprocess.check_output(['docker', 'inspect', 'finarchy-validation-lab-jellyfin-1'], timeout=10))[0]
require(container['Id'] == os.environ['FINARCHY_LAB_CONTAINER_ID'] and container['State']['Running']
        and container['Config']['Labels']['com.docker.compose.project'] == 'finarchy-validation-lab'
        and container['HostConfig']['ReadonlyRootfs'] and not container['HostConfig']['PortBindings'], 'wrong container')
require(set(container['NetworkSettings']['Networks']) == {'finarchy-validation-lab_sandbox'}
        and all(Path(m['Source']).parent == root for m in container['Mounts'] if m['Type'] == 'bind'), 'unsafe lab mounts/network')
require(json.loads(subprocess.check_output(['docker', 'network', 'inspect', 'finarchy-validation-lab_sandbox'], timeout=10))[0]['Internal'], 'not internal')
state = private_json(work / 'endurance-state.private.json')
action = state['action']
require(action in ('baseline', 'playing', 'final', 'cleanup') or (direct_probe and action == 'early-final'), 'unknown action')
quality = os.environ['FINARCHY_LAB_ENDURANCE_QUALITY']
require(quality in ('direct', '480p'), 'unsupported preset')
movie = json.loads((root / 'operations/playback-items.json').read_text())['movieId']
store = work / 'endurance-observations.private.json'
observed = private_json(store) if store.exists() else {'deviceId': config['deviceId'], 'encodingPids': []}
require(observed['deviceId'] == config['deviceId'], 'device changed')


def pids():
    text = subprocess.check_output(['docker', 'top', container['Id'], '-eo', 'pid,comm,args'], text=True, timeout=10)
    with (work / 'endurance-processes.private.log').open('a') as out:
        out.write('\n' + action + '\n' + text)
    return {int(parts[0]) for line in text.splitlines()[1:] if len(parts := line.split(None, 2)) == 3 and parts[1] == 'ffmpeg'}


journals = list((home / 'data/finarchy').glob('playback-*.json'))
records = []
for path in journals:
    for record in private_json(path):
        require(record['server'] == route and record['user_id'] == config['userId'] and record['item_id'] == movie, 'foreign record')
        records.append(record)
sessions = [s for s in get('/Sessions?' + urllib.parse.urlencode({'DeviceId': config['deviceId']})) if s.get('DeviceId') == config['deviceId']]
current = pids()
result = {'action': action, 'private': True}
if action == 'baseline':
    require(not records and not journals and all(not s.get('NowPlayingItem') for s in sessions), 'prior playback in fresh profile')
    require(not current, 'lab encoder baseline is not idle; do not interfere')
    observed['baselinePids'] = sorted(current)
    result['idleEncoderBaseline'] = True
elif action == 'playing':
    require(len(records) == 1 and not records[0]['stopped'] and records[0]['id'] == state['session'], 'wrong active journal')
    require(records[0]['transcoded'] == (quality == '480p'), 'wrong negotiated method')
    require(len(sessions) == 1 and sessions[0].get('NowPlayingItem', {}).get('Id', '').replace('-', '').lower() == movie.replace('-', '').lower(), 'own session not playing fixture')
    if quality == '480p':
        info = sessions[0].get('TranscodingInfo') or {}
        require(sessions[0]['PlayState']['PlayMethod'] == 'Transcode'
                and 0 < info.get('Height', 0) <= 480 and 0 < info.get('Width', 0) <= 854, 'server does not confirm bounded transcode')
        require(current - set(observed['baselinePids']), 'no positive encoder observation')
        observed['encodingPids'] = sorted(current - set(observed['baselinePids']))
        result.update(actualServerTranscode=True, bounded480p=True, observedEncoders=len(observed['encodingPids']))
    elif direct_probe:
        require(sessions[0]['PlayState']['PlayMethod'] == 'DirectPlay', 'server does not confirm Direct Play')
    observed['session'] = records[0]['id']
    result['ownActiveJournalVerified'] = True
else:
    require('session' in observed and not records and not journals and all(not s.get('NowPlayingItem') for s in sessions), 'own session or journal remains')
    position = float(state['finalPosition'])
    require(0 < position < 1860000, 'invalid native final sample')
    userdata = get('/Users/' + config['userId'] + '/Items/' + movie)['UserData']
    matches_position = abs(userdata['PlaybackPositionTicks'] / 10000 - position) < 100
    if direct_probe:
        expected_position = userdata['PlaybackPositionTicks'] == 0 if action == 'early-final' else matches_position
        require(expected_position and userdata.get('Played') is not True, 'interrupted item has unexpected watch data')
    else:
        require(matches_position or (position >= 1700000 and userdata.get('Played') is True), 'server final sample/policy completion mismatch')
    deadline = time.monotonic() + 10
    while current - set(observed['baselinePids']) and time.monotonic() < deadline:
        time.sleep(.25)
        current = pids()
    require(not (set(observed['encodingPids']) & current) and not (current - set(observed['baselinePids'])), 'observed/new encoder remains; no forced cleanup')
    result.update(ownSessionStopped=True, noJournal=True, finalServerVerified=True, observedEncodersGone=True)
store.write_text(json.dumps(observed))
with (work / 'endurance-audits.private.jsonl').open('a') as out:
    out.write(json.dumps(result) + '\n')
print(json.dumps(result))
