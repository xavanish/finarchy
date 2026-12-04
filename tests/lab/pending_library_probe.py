#!/usr/bin/env python3
"""Read-only audit of a pending-ID fixture, never a mutation identity fallback."""
import hashlib
import json
import os
from pathlib import Path
import stat
import sys
import urllib.parse
import urllib.request

os.umask(0o077)


def require(ok, label):
    if not ok: raise RuntimeError(label)


def pending_metadata(current, before, config, expected_hash):
    # Missing identity can also make server options/status unavailable. Compare
    # other DTO fields strictly AND the persisted owned settings byte-for-byte.
    deferred = ('Name', 'ItemId', 'LibraryOptions', 'RefreshStatus')
    require({k: v for k, v in current.items() if k not in deferred} == {k: v for k, v in before.items() if k not in deferred}, 'unrelated target fields changed')
    require(current.get('LibraryOptions') is None or current['LibraryOptions'] == before['LibraryOptions'], 'server returned changed options')
    require(current.get('RefreshStatus') is None or current['RefreshStatus'] == before.get('RefreshStatus'), 'unexpected refresh status')
    require(config.is_file() and not config.is_symlink() and config.stat().st_size <= 1024 * 1024
            and hashlib.sha256(config.read_bytes()).hexdigest() == expected_hash, 'persisted library options changed')


def private(p):
    require(p.is_file() and not p.is_symlink() and p.stat().st_uid == os.getuid()
            and stat.S_IMODE(p.stat().st_mode) == 0o600 and p.stat().st_size < 2 * 1024 * 1024, 'unsafe private file')
    return json.loads(p.read_text())


work = Path(os.environ['FINARCHY_LIBRARY_WORK']).resolve(); root = work.parent.parent
require(work.parent.name == 'runs' and json.loads((root / '.finarchy-lab').read_text())['project'] == 'finarchy-validation-lab', 'wrong root')
m = private(work / 'ownership.private.json')
require((work / '.libraries-run').read_text() == m['prefix'] and m['scenario'] == 'pending-identity', 'wrong scenario/marker')
home = Path.home().resolve()
require(home == Path(m['nativeHome']).resolve() and home.parent == work and Path(os.environ['XDG_DATA_HOME']).resolve() == home / 'data', 'foreign profile')
c = private(home / 'config/finarchy/config.json')
require(c['serverId'] == m['serverId'] and c['server'] == m['proxy'] and c['userId'] == m['actor'], 'wrong actor/route')
tokens = list((home / 'data/finarchy').glob('token*'))
require(len(tokens) == 1 and tokens[0].is_file() and not tokens[0].is_symlink() and tokens[0].stat().st_uid == os.getuid()
        and stat.S_IMODE(tokens[0].stat().st_mode) == 0o600 and tokens[0].stat().st_size < 16384, 'unsafe token')


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *a, **kw): return None


opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())


def get(path):
    q = urllib.request.Request('http://127.0.0.1:18096' + path, headers={'Authorization': 'MediaBrowser Token="' + tokens[0].read_text().strip() + '"'})
    with opener.open(q, timeout=10) as response: raw = response.read(2 * 1024 * 1024 + 1)
    require(len(raw) <= 2 * 1024 * 1024, 'oversized response')
    return json.loads(raw)


require(get('/System/Info/Public')['Id'] == m['serverId'] and get('/Users/Me')['Id'] == m['actor'], 'wrong live identity')
rows = get('/Library/VirtualFolders'); baseline = private(work / 'libraries-before.private.json')
pre = m['nativeBaseline']; writes = private(work / 'writes.private.json')[m['nativeWritesBefore']:]
action = sys.argv[1]
require(action in ('baseline', 'cancel', 'pending', 'refreshed', 'valid'), 'unknown audit')
if action in ('baseline', 'cancel'):
    owned = [r for r in rows if r['ItemId'] == m['library']]
    require(len(owned) == 1 and owned[0] == pre and not writes
            and [r for r in rows if r['ItemId'] != m['library']] == baseline, 'cancel/baseline target state changed')
else:
    owned = [r for r in rows if r['Name'] == m['names'][2]]
    require(len(owned) == 1 and owned[0].get('ItemId') in ('', None), 'no real pending-ID state')
    pending_metadata(owned[0], pre, root / 'config/root/default' / m['names'][2] / 'options.xml', m['libraryOptionsFileSha256'])
    require([r for r in rows if r['Name'] != m['names'][2]] == baseline, 'unrelated libraries changed')
    require(len(writes) == 1 and writes[0]['method'] == 'POST' and writes[0]['status'] in (200, 204), 'unexpected/duplicate write')
    p = urllib.parse.urlsplit(writes[0]['route']); q = urllib.parse.parse_qs(p.query)
    require(p.path == '/Library/VirtualFolders/Name' and q == {'name': [pre['Name']], 'newName': [m['names'][2]], 'refreshLibrary': ['false']}, 'wrong rename receipt')
result = {'action': action, 'targetStateVerified': True, 'originalDefinitionsUnchanged': True, 'acceptedNativeWrites': len(writes)}
with (work / 'native-audits.private.jsonl').open('a') as out: out.write(json.dumps(result) + '\n')
print(json.dumps(result))
