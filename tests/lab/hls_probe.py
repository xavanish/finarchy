#!/usr/bin/env python3
"""Read-only native HLS/journal/session/process evidence, marked lab HOME only.

Never kills a process, deletes a cache, retries a checkpoint or borrows a token.
FFmpeg evidence is a verified lab-container PID delta, not a global leak guarantee
or a cryptographic device-to-PID mapping. Raw records/IDs/ps output remain private.
"""
import hashlib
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


home = Path.home().resolve()
require(home.name == 'home' and home.parent.parent.name == 'runs', 'not a native lab HOME')
work = home.parent
root = work.parent.parent
require(json.loads((root / '.finarchy-lab').read_text())['project'] == 'finarchy-validation-lab', 'wrong marker')
require(Path(os.environ['XDG_DATA_HOME']).resolve() == home / 'data', 'wrong data home')
credentials = json.loads((root / 'credentials.json').read_text())
url = credentials['url']
require(url == 'http://127.0.0.1:18096', 'wrong upstream')
config = json.loads((home / 'config/finarchy/config.json').read_text())
route = urllib.parse.urlsplit(config['server'])
require(config['server'] == os.environ['FINARCHY_LAB_SERVER'] and route.scheme == 'http' and route.hostname == '127.0.0.1'
        and route.port and route.port != 18096 and not route.path and not route.query and not route.username, 'wrong private proxy')
require(config['serverId'] == credentials['serverId'], 'saved identity mismatch')
paths = list((home / 'data/finarchy').glob('token*'))
require(len(paths) == 1 and paths[0].is_file() and not paths[0].is_symlink() and paths[0].stat().st_size < 16384
        and stat.S_IMODE(paths[0].stat().st_mode) == 0o600, 'unsafe isolated credential')
token = paths[0].read_text().strip()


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
        and container['HostConfig']['ReadonlyRootfs'], 'wrong container')
require(set(container['NetworkSettings']['Networks']) == {'finarchy-validation-lab_sandbox'}
        and all(Path(m['Source']).parent == root for m in container['Mounts'] if m['Type'] == 'bind'), 'unsafe lab mounts/network')
network = json.loads(subprocess.check_output(['docker', 'network', 'inspect', 'finarchy-validation-lab_sandbox'], timeout=10))[0]
require(network['Internal'], 'lab is not isolated')
state = json.loads((work / 'hls-state.private.json').read_text())
action = state['action']
require(action in ['baseline', 'playing', 'held', 'gate', 'resumed', 'transition-held', 'transition-gate', 'direct', 'final', 'cleanup'], 'unknown probe action')
movie = json.loads((root / 'operations/playback-items.json').read_text())['movieId']
store = work / 'hls-observations.private.json'
observed = json.loads(store.read_text()) if store.exists() else {'deviceId': config['deviceId'], 'baselinePids': [], 'encodingPids': [], 'sessions': []}
require(observed['deviceId'] == config['deviceId'], 'device changed')


def ffmpeg_pids():
    text = subprocess.check_output(['docker', 'top', container['Id'], '-eo', 'pid,comm,args'], text=True, timeout=10)
    with (work / 'hls-processes.private.log').open('a') as out:
        out.write('\n' + action + '\n' + text)
    return {int(parts[0]) for line in text.splitlines()[1:] if len(parts := line.split(None, 2)) == 3 and parts[1] == 'ffmpeg'}


def same_id(a, b):
    return isinstance(a, str) and a.replace('-', '').lower() == b.replace('-', '').lower()


journals = list((home / 'data/finarchy').glob('playback-*.json'))
records = []
digest = hashlib.sha256()
for path in journals:
    require(not path.is_symlink() and path.is_file() and path.stat().st_size <= 512 * 1024
            and stat.S_IMODE(path.stat().st_mode) == 0o600, 'unsafe native journal')
    data = path.read_bytes()
    digest.update(path.name.encode()); digest.update(data)
    for record in json.loads(data):
        require(record['server'] == config['server'] and record['user_id'] == config['userId'] and record['item_id'] == movie, 'foreign checkpoint')
        records.append(record)
position = float(state.get('finalPosition', 0))
require(0 <= position < 600000, 'native failure/transition falsely reached the movie end')
userdata = get('/Users/' + config['userId'] + '/Items/' + movie)['UserData']
sessions = [s for s in get('/Sessions?' + urllib.parse.urlencode({'DeviceId': config['deviceId']})) if s.get('DeviceId') == config['deviceId']]
pids = ffmpeg_pids()
result = {'action': action, 'records': len(records), 'private': True}
if action == 'baseline':
    require(not records and all(not s.get('NowPlayingItem') for s in sessions), 'profile has prior playback')
    observed['baselinePids'] = sorted(pids)
    result['baselineEncoders'] = len(pids)
elif action in ('playing', 'resumed', 'direct'):
    require(len(records) == 1 and not records[0]['stopped'] and records[0]['id'] == state['session'], 'wrong active native journal')
    require(len(sessions) == 1 and same_id(sessions[0].get('NowPlayingItem', {}).get('Id'), movie), 'own server session not playing fixture')
    require(records[0]['id'] not in {r['id'] for r in observed['sessions']}, 'replacement reused an old playback session identity')
    transcoding = action != 'direct'
    require(records[0]['transcoded'] == transcoding, 'wrong negotiated play method')
    if transcoding:
        require(sessions[0].get('TranscodingInfo') and sessions[0]['PlayState']['PlayMethod'] == 'Transcode', 'server does not confirm transcoding')
        require(sessions[0]['TranscodingInfo']['Height'] <= 480 and sessions[0]['TranscodingInfo']['Width'] <= 854, 'unbounded HLS dimensions')
        new = pids - set(observed['baselinePids'])
        require(new, 'no positive native FFmpeg process observation')
        if action == 'resumed':
            require(not (set(observed['encodingPids']) & pids), 'old encoding survived confirmed recovery')
            require(abs(userdata['PlaybackPositionTicks'] / 10000 - observed['held']['position']) < 1500, 'recovered server position diverges')
        observed['encodingPids'] = sorted(set(observed['encodingPids']) | new)
        result.update(actualServerTranscode=True, bounded480p=True, newEncodersObserved=len(new))
    observed['sessions'].append(records[0])
    result['activeNativeRecordVerified'] = True
elif action in ('held', 'transition-held'):
    require(len(records) == 1 and records[0]['stopped'] and records[0]['transcoded'] and not records[0]['ended'], 'expected held non-ended HLS checkpoint')
    require(abs(records[0]['sample']['position_ms'] - position) < 100, 'checkpoint differs from actual native final sample')
    require(records[0]['id'] == observed['sessions'][-1]['id'], 'held record is not the observed native session')
    key = 'held' if action == 'held' else 'transition'
    observed[key] = {'digest': digest.hexdigest(), 'userData': userdata, 'position': position, 'record': records[0]}
    result.update(finalSamplePersisted=True, noPrematureCompletion=True)
elif action in ('gate', 'transition-gate'):
    key = 'held' if action == 'gate' else 'transition'
    require(len(records) == 1 and digest.hexdigest() == observed[key]['digest'], 'Cancel/queued transition changed held journal')
    require(userdata == observed[key]['userData'], 'unconfirmed recovery changed server watch history')
    result.update(heldJournalUnchanged=True, entireServerUserDataUnchanged=True)
else:
    require(not records and not journals and all(not s.get('NowPlayingItem') for s in sessions), 'final own session/checkpoint still active')
    require(abs(userdata['PlaybackPositionTicks'] / 10000 - position) < 100, 'final acknowledged sample differs from server')
    result.update(noPersistedCheckpoint=True, ownSessionNotPlaying=True, finalServerPositionVerified=True)
if action in ('direct', 'final', 'cleanup'):
    # Read-only waiting; never kill anything or delete the transcode cache.
    deadline = time.monotonic() + 10
    while set(observed['encodingPids']) & pids and time.monotonic() < deadline:
        time.sleep(.25)
        pids = ffmpeg_pids()
    require(not (set(observed['encodingPids']) & pids), 'previously observed encoding processes remain')
    require(not (pids - set(observed['baselinePids'])), 'new lab encoding remains relative to baseline')
    result.update(observedEncodersGone=True, newEncodingProcessesRemaining=0)
store.write_text(json.dumps(observed))
with (work / 'hls-audits.private.jsonl').open('a') as out:
    out.write(json.dumps(result) + '\n')
print(json.dumps(result))
