#!/usr/bin/env python3
"""Independent read-only audit of owned folder edits and native typed removal."""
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


def verify_definition(rows, original, before, paths, added=False, deleted=False):
    current = [r for r in rows if r.get('ItemId') == before['ItemId']]
    require([r for r in rows if r.get('ItemId') != before['ItemId']] == original, 'unrelated libraries changed')
    if deleted:
        require(not current, 'owned library still present')
        return
    require(len(current) == 1, 'owned identity changed or ambiguous')
    row = current[0]; expected_paths = paths if added else paths[:1]
    require(row['Locations'] == expected_paths, 'wrong folder set/order')
    exclude = ('Locations', 'LibraryOptions')
    require({k:v for k,v in row.items() if k not in exclude} == {k:v for k,v in before.items() if k not in exclude}, 'unrelated target fields changed')
    options = row['LibraryOptions']; old = before['LibraryOptions']
    require({k:v for k,v in options.items() if k != 'PathInfos'} == {k:v for k,v in old.items() if k != 'PathInfos'}, 'unrelated library options changed')
    infos = options['PathInfos']; old_infos = old['PathInfos']
    require([i['Path'] for i in infos] == expected_paths, 'wrong path metadata')
    require([i for i in infos if i['Path'] == paths[0]] == old_infos, 'original path metadata changed')


def verify_writes(writes, action, name, paths):
    counts = {'baseline':0, 'add-cancel':0, 'added':1, 'remove-cancel':1, 'removed':2,
              'library-cancel':2, 'wrong-name':2, 'deleted':3}
    require(action in counts and len(writes) == counts[action], 'unexpected/duplicate native write')
    expected = [('POST','/Library/VirtualFolders/Paths',{'refreshLibrary':['false']}),
                ('DELETE','/Library/VirtualFolders/Paths',{'name':[name],'path':[paths[1]],'refreshLibrary':['false']}),
                ('DELETE','/Library/VirtualFolders',{'name':[name],'refreshLibrary':['false']})]
    for receipt, (method, path, query) in zip(writes, expected):
        p = urllib.parse.urlsplit(receipt['route'])
        require(receipt['method'] == method and p.path == path and urllib.parse.parse_qs(p.query) == query
                and receipt['status'] in (200,204), 'wrong/failed native write receipt')


def private(p):
    require(p.is_file() and not p.is_symlink() and p.stat().st_uid == os.getuid()
            and stat.S_IMODE(p.stat().st_mode) == 0o600 and p.stat().st_size < 2*1024*1024, 'unsafe private file')
    return json.loads(p.read_text())


def main():
    work = Path(os.environ['FINARCHY_LIBRARY_WORK']).resolve(); root = work.parent.parent
    require(work.parent.name == 'runs' and json.loads((root/'.finarchy-lab').read_text())['project'] == 'finarchy-validation-lab', 'wrong root')
    m = private(work/'ownership.private.json')
    require((work/'.libraries-run').read_text() == m['prefix'] and m['scenario'] == 'library-safety', 'wrong marker/scenario')
    home = Path.home().resolve()
    require(home == Path(m['nativeHome']).resolve() and home.parent == work and Path(os.environ['XDG_DATA_HOME']).resolve() == home/'data', 'foreign profile')
    cfg = private(home/'config/finarchy/config.json')
    require(cfg['serverId'] == m['serverId'] and cfg['server'] == m['proxy'] and cfg['userId'] == m['actor'], 'wrong profile identity')
    tokens = list((home/'data/finarchy').glob('token*'))
    require(len(tokens) == 1 and tokens[0].is_file() and not tokens[0].is_symlink() and tokens[0].stat().st_uid == os.getuid()
            and stat.S_IMODE(tokens[0].stat().st_mode) == 0o600 and tokens[0].stat().st_size < 16384, 'unsafe token')
    class NoRedirect(urllib.request.HTTPRedirectHandler):
        def redirect_request(self,*a,**kw): return None
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())
    def get(path):
        require(path in ('/System/Info/Public','/Users/Me','/Library/VirtualFolders'), 'unapproved read')
        q = urllib.request.Request('http://127.0.0.1:18096'+path, headers={'Authorization':'MediaBrowser Token="'+tokens[0].read_text().strip()+'"'})
        with opener.open(q, timeout=10) as response: data=response.read(2*1024*1024+1)
        require(len(data)<=2*1024*1024, 'oversized response')
        return json.loads(data)
    require(get('/System/Info/Public')['Id'] == m['serverId'] and get('/Users/Me')['Id'] == m['actor'], 'wrong live identity')
    action = sys.argv[1]
    writes = private(work/'writes.private.json')[m['nativeWritesBefore']:]
    verify_writes(writes, action, m['currentName'], m['paths'])
    verify_definition(get('/Library/VirtualFolders'), private(work/'libraries-before.private.json'), m['nativeBaseline'], m['paths'],
                      added=action in ('added','remove-cancel'), deleted=action == 'deleted')
    fixture = Path(m['fixture'])
    require(fixture.parent == root/'media' and (fixture/'.libraries-fixture').read_text() == m['prefix'], 'wrong fixture')
    for name in ('primary/Generated copy.mp4','secondary/Generated secondary.mp4'):
        p = fixture/name
        require(p.is_file() and not p.is_symlink() and hashlib.sha256(p.read_bytes()).hexdigest() == m['generatedCopySha256'], 'generated media missing/changed')
    result={'action':action,'originalLibrariesUnchanged':True,'ownedDefinitionVerified':True,'nativeWrites':len(writes),'bothGeneratedFilesUnchanged':True}
    with (work/'native-audits.private.jsonl').open('a') as f: f.write(json.dumps(result)+'\n')
    print(json.dumps(result))


if __name__ == '__main__': main()
