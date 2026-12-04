#!/usr/bin/env python3
"""Read-only, independently credential-scoped audits for one marked native run."""
import json
import os
from pathlib import Path
import stat
import sys
import urllib.request

os.umask(0o077)


def require(ok, message):
    if not ok: raise RuntimeError(message)


def private(p):
    require(p.is_file() and not p.is_symlink() and p.stat().st_uid == os.getuid()
            and stat.S_IMODE(p.stat().st_mode) == 0o600 and p.stat().st_size < 2 * 1024 * 1024, 'unsafe private file')
    return json.loads(p.read_text())


work = Path(os.environ['FINARCHY_LIBRARY_WORK']).resolve()
root = work.parent.parent
require(work.parent.name == 'runs' and json.loads((root / '.finarchy-lab').read_text())['project'] == 'finarchy-validation-lab', 'wrong root')
m = private(work / 'ownership.private.json')
require((work / '.libraries-run').read_text() == m['prefix'], 'wrong marker')
home = Path.home().resolve()
require(home == Path(m['nativeHome']).resolve() and home.parent == work and Path(os.environ['XDG_DATA_HOME']).resolve() == home / 'data', 'foreign HOME/XDG')
c = private(home / 'config/finarchy/config.json')
require(c['serverId'] == m['serverId'] and c['server'] == m['proxy'] and c['userId'] == m['actor'], 'wrong actor/route')
tokens = list((home / 'data/finarchy').glob('token*'))
require(len(tokens) == 1 and tokens[0].is_file() and not tokens[0].is_symlink()
        and tokens[0].stat().st_uid == os.getuid() and stat.S_IMODE(tokens[0].stat().st_mode) == 0o600 and tokens[0].stat().st_size < 16384, 'unsafe token')
token = tokens[0].read_text().strip()


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *a, **kw): return None


opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())


def get(path):
    req = urllib.request.Request('http://127.0.0.1:18096' + path, headers={'Authorization': 'MediaBrowser Token="' + token + '"'})
    with opener.open(req, timeout=10) as response: data = response.read(2 * 1024 * 1024 + 1)
    require(len(data) <= 2 * 1024 * 1024, 'oversized response')
    return json.loads(data)


require(get('/System/Info/Public')['Id'] == m['serverId'] and get('/Users/Me')['Id'] == m['actor'], 'wrong live identity')
rows = get('/Library/VirtualFolders')
original = private(work / 'libraries-before.private.json')
require([r for r in rows if r['ItemId'] != m['library']] == original, 'unrelated library definition changed')
current = [r for r in rows if r['ItemId'] == m['library']]
require(len(current) == 1, 'owned library identity changed/disappeared')
current = current[0]; before = m['nativeBaseline']
writes = private(work / 'writes.private.json')[m['nativeWritesBefore']:]
action = sys.argv[1]
require(action in ('baseline', 'cancel', 'uncertain', 'blocked', 'refreshed'), 'unknown action')
if action in ('baseline', 'cancel'):
    require(current == before and not writes, 'unconfirmed action changed real target or submitted a write')
else:
    require(current['Name'] == m['names'][2], 'intended uncertain rename not applied')
    require({k: v for k, v in current.items() if k != 'Name'} == {k: v for k, v in before.items() if k != 'Name'}, 'rename changed unrelated target fields')
    require(len(writes) == 1 and writes[0]['method'] == 'POST'
            and writes[0]['route'].startswith('/Library/VirtualFolders/Name?') and writes[0]['status'] in (200, 204), 'duplicate/wrong uncertain mutation')
result = {'action': action, 'targetVerified': True, 'unrelatedLibrariesUnchanged': True, 'mutationsSinceNativeStart': len(writes)}
with (work / 'native-audits.private.jsonl').open('a') as out: out.write(json.dumps(result) + '\n')
print(json.dumps(result))
