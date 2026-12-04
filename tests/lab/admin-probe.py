#!/usr/bin/env python3
"""Read-only audits for the current marked admin run, using its native token only."""
import json
import os
from pathlib import Path
import stat
import sys
import urllib.request

os.umask(0o077)


def require(ok, label):
    if not ok:
        raise RuntimeError(label)


def private(path):
    require(path.is_file() and not path.is_symlink() and path.stat().st_size < 2 * 1024 * 1024
            and stat.S_IMODE(path.stat().st_mode) == 0o600, 'unsafe private file')
    return json.loads(path.read_text())


work = Path(os.environ['FINARCHY_ADMIN_WORK']).resolve()
root = work.parent.parent
require(work.parent.name == 'runs' and json.loads((root / '.finarchy-lab').read_text())['project'] == 'finarchy-validation-lab', 'wrong lab root')
m = private(work / 'ownership.private.json')
require((work / '.admin-run').read_text() == m['prefix'], 'wrong run marker')
home = Path.home().resolve()
require(home == Path(m['nativeHome']).resolve() and home.parent == work, 'foreign native HOME')
require(Path(os.environ['XDG_DATA_HOME']).resolve() == home / 'data', 'wrong data root')
c = private(home / 'config/finarchy/config.json')
require(c['serverId'] == m['serverId'] and c['server'] == m['proxy'] and c['userId'] == m['actor']
        and m['target'] in m['owned'] and m['target'] != m['actor'], 'foreign actor/target')
tokens = list((home / 'data/finarchy').glob('token*'))
require(len(tokens) == 1 and tokens[0].is_file() and not tokens[0].is_symlink()
        and stat.S_IMODE(tokens[0].stat().st_mode) == 0o600 and tokens[0].stat().st_size < 16384, 'unsafe token')
token = tokens[0].read_text().strip()


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())


def get(path):
    r = urllib.request.Request('http://127.0.0.1:18096' + path, headers={'Authorization': 'MediaBrowser Token="' + token + '"'})
    with opener.open(r, timeout=10) as response:
        data = response.read(2 * 1024 * 1024 + 1)
    require(len(data) <= 2 * 1024 * 1024, 'oversized response')
    return json.loads(data)


require(get('/System/Info/Public')['Id'] == m['serverId'] and get('/Users/Me')['Id'] == m['actor'], 'wrong live identity')
current = get('/Users/' + m['target'])
original = private(work / 'native-baseline.private.json')
writes = private(work / 'writes.private.json')
delta = writes[m['nativeWritesBefore']:]
action = sys.argv[1]
require(action in ('baseline', 'cancel', 'uncertain', 'blocked', 'refreshed'), 'unknown audit')
if action in ('baseline', 'cancel'):
    require(current == original and not delta, 'unconfirmed action changed target/server writes')
else:
    require(current['Name'] == m['renamed'], 'intended uncertain rename not applied')
    require({k: v for k, v in current.items() if k != 'Name'} == {k: v for k, v in original.items() if k != 'Name'}, 'rename changed unrelated target DTO fields')
    require(len(delta) == 1 and delta[0]['method'] == 'POST' and delta[0]['route'] == '/Users?userId=' + m['target']
            and delta[0]['status'] in (200, 204), 'uncertain write duplicated or wrong target')
result = {'action': action, 'targetVerified': True, 'mutationsSinceNativeStart': len(delta), 'private': True}
with (work / 'native-audits.private.jsonl').open('a') as out:
    out.write(json.dumps(result) + '\n')
print(json.dumps(result))
