#!/usr/bin/env python3
"""Isolated independent-server, search and local-inbox regression tests."""
import http.server
import json
import os
from pathlib import Path
import queue
import subprocess
import tempfile
import threading
import unittest
from urllib.parse import urlsplit, parse_qs

BIN = Path(os.environ.get("FINARCHY_TEST_BIN", Path(__file__).resolve().parents[1]/"target/release/finarchy")).resolve()

class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *_): pass
    def reply(self, data, status=200):
        body=json.dumps(data).encode();self.send_response(status);self.send_header("Content-Type","application/json");self.send_header("Content-Length",str(len(body)));self.end_headers();self.wfile.write(body)
    def do_POST(self):
        body=json.loads(self.rfile.read(int(self.headers.get("Content-Length","0"))) or b"{}")
        self.server.posts.append((self.path,body))
        if self.path=="/Users/AuthenticateByName":
            self.server.login_headers=getattr(self.server,"login_headers",[])+[self.headers.get("Authorization","")]
            if body.get("Pw") == "rejected-test-password":
                self.reply({},401);return
            if hasattr(self.server,"auth_started"):
                self.server.auth_started.set();self.server.auth_release.wait(5)
            self.reply({"AccessToken":getattr(self.server,"login_token",self.server.token),"User":{"Id":self.server.user,"Name":"Synthetic viewer","ServerId":self.server.identity}})
        else:self.reply({},404)
    def do_GET(self):
        parsed=urlsplit(self.path);auth=self.headers.get("Authorization")
        self.server.gets.append((self.path,auth))
        if parsed.path=="/System/Info/Public":self.reply({"Id":self.server.identity});return
        if parsed.path=="/Users/Me" and getattr(self.server,"expired",False):self.reply({},401);return
        if auth not in [f'MediaBrowser Token="{token}"' for token in (self.server.token,getattr(self.server,"login_token",self.server.token))]:self.reply({},403);return
        if parsed.path=="/Users/Me":self.reply({"Id":self.server.user,"ServerId":self.server.identity,"Policy":self.server.policy});return
        if parsed.path==f"/Users/{self.server.user}/Items":
            query=parse_qs(parsed.query);start=int(query.get("StartIndex",[0])[0]);limit=int(query.get("Limit",[60])[0])
            limit=getattr(self.server,"override_limit",limit)
            items=self.server.items
            if "SortBy" in query:items=sorted(items,key=lambda item:item.get("DateCreated",""),reverse=True)
            self.reply({"Items":items[start:start+limit],"TotalRecordCount":len(items)});return
        self.reply({},404)

class Discovery(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory();self.root=Path(self.tmp.name)
        fakebin=self.root/"bin";fakebin.mkdir();secret=fakebin/"secret-tool";secret.write_text("#!/bin/sh\nexit 1\n");secret.chmod(0o700)
        self.env={**os.environ,"XDG_CONFIG_HOME":str(self.root/"config"),"XDG_DATA_HOME":str(self.root/"data"),"XDG_CACHE_HOME":str(self.root/"cache"),"HOME":str(self.root),"PATH":str(fakebin)+":"+os.environ["PATH"]}
        self.servers=[]
        for index in range(2):
            server=http.server.ThreadingHTTPServer(("127.0.0.1",0),Handler)
            server.identity=("a" if index==0 else "b")*32;server.user=("c" if index==0 else "d")*32;server.token=f"token-{index}"
            server.items=[];server.gets=[];server.posts=[];server.policy={"IsDisabled":False,"EnableAllFolders":True}
            threading.Thread(target=server.serve_forever,daemon=True).start();self.servers.append(server)
        self.start()
    def start(self):
        self.process=subprocess.Popen([str(BIN)],stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,text=True,env=self.env)
        self.queue=queue.Queue();self.pending={};self.counter=0
        def read():
            for line in self.process.stdout:
                try:self.queue.put(json.loads(line))
                except ValueError:pass
        threading.Thread(target=read,daemon=True).start()
    def shutdown(self):
        if self.process.poll() is None:
            self.process.stdin.close()
            try:self.process.wait(timeout=10)
            except subprocess.TimeoutExpired:self.process.kill();self.process.wait()
        self.process.stdout.close()
    def tearDown(self):
        self.shutdown()
        for server in self.servers:server.shutdown();server.server_close()
        self.tmp.cleanup()
    def send(self,method,**params):
        self.counter+=1;ident=str(self.counter)
        self.process.stdin.write(json.dumps({"id":ident,"method":method,"params":params})+"\n");self.process.stdin.flush();return ident
    def receive(self,ident,error=False):
        while ident not in self.pending:
            value=self.queue.get(timeout=15)
            if "id" in value:self.pending[str(value["id"])]=value
        value=self.pending.pop(ident)
        if error:self.assertIn("error",value);return value["error"]["message"]
        self.assertNotIn("error",value,value);return value["result"]
    def rpc(self,method,error=False,**params):return self.receive(self.send(method,**params),error)
    def url(self,index):return f"http://127.0.0.1:{self.servers[index].server_port}"
    def login(self,index):return self.rpc("login",server=self.url(index),user="viewer",password="synthetic-password")
    def entry(self,index):return next(e for e in self.rpc("connections")["entries"] if e["url"]==self.url(index))
    def select(self,index):
        operation="select-"+str(self.counter)
        self.rpc("connections",action="select",id=self.entry(index)["id"],operation=operation)
        return self.rpc("connections",action="commit",operation=operation)
    def item(self,index,when="2026-11-07T20:00:00.0000000Z",kind="Movie"):
        return {"Id":format(index,"032x"),"Name":f"<b>Synthetic {index}</b>","Type":kind,"DateCreated":when,"SeriesName":"Synthetic series","IndexNumber":index,"ParentIndexNumber":1}
    def test_seerr_match_requires_unique_visible_type_and_provider(self):
        self.login(0)
        server=self.servers[0]
        args=dict(title="Ocean & Stars",kind="movie",mid=12)
        server.items=[dict(self.item(1),ProviderIds={"Tmdb":"11"}),
                      dict(self.item(2,kind="Series"),ProviderIds={"Tmdb":"12"})]
        self.assertIn("No matching",self.rpc("seerrMatch",error=True,**args))
        self.assertIn("SearchTerm=Ocean%20%26%20Stars",server.gets[-1][0])
        correct=dict(self.item(3),ProviderIds={"TMDb":"12"})
        server.items.append(correct)
        self.assertEqual(self.rpc("seerrMatch",jellyfinId=correct["Id"],**args)["id"],correct["Id"])
        self.assertIn("Ids="+correct["Id"],server.gets[-1][0])
        server.items.append(dict(self.item(4),ProviderIds={"Tmdb":"12"}))
        self.assertIn("Multiple editions",self.rpc("seerrMatch",error=True,**args))
        self.assertEqual(self.rpc("seerrMatch",**dict(args,kind="tv"))["type"],"Series")
        for invalid in [dict(kind="person"),dict(mid=0),dict(mid="12"),dict(title="")]:
            self.rpc("seerrMatch",error=True,**dict(args,**invalid))
        server.expired=True
        self.rpc("seerrMatch",error=True,**args)
        self.assertEqual(len(server.posts),1)

    def test_independent_credentials_survive_switch_restart_and_signout(self):
        self.login(0);self.login(1)
        self.assertEqual(self.select(0)["server"],self.url(0))
        self.shutdown();self.start();self.assertTrue(self.rpc("status")["configured"])
        self.assertEqual(self.select(1)["server"],self.url(1))
        self.assertFalse(self.rpc("logout")["configured"])
        self.assertTrue(self.select(0)["configured"])
        for index,server in enumerate(self.servers):
            for path,auth in server.gets:
                self.assertEqual(auth,None if path=="/System/Info/Public" else f'MediaBrowser Token="token-{index}"')
        stored=(self.root/"config/finarchy/connections.json").read_text()
        self.assertNotIn("token-",stored);self.assertNotIn("synthetic-password",stored)
    def test_same_server_alias_remove_readd_login_preserves_other_entry(self):
        self.servers[1].identity=self.servers[0].identity;self.servers[1].user=self.servers[0].user
        self.login(0);local=self.entry(0);self.login(1);remote=self.entry(1)
        self.rpc("connections",action="remove",confirmed=True,id=local["id"],expectedName=local["name"])
        self.rpc("connections",action="add",confirmed=True,name="Synthetic server (Local)",url=self.url(0))
        self.select(0);new_local=self.entry(0)
        self.rpc("login",server=self.url(0),user="viewer",password="synthetic-password",connectionId=new_local["id"])
        self.assertEqual(self.entry(1)["id"],remote["id"]);self.assertEqual(len(self.rpc("connections")["entries"]),2)
        self.assertTrue(self.select(1)["configured"]);self.assertTrue(self.select(0)["configured"])
        self.shutdown();self.start();self.assertEqual(len(self.rpc("connections")["entries"]),2)
        self.assertNotEqual(self.servers[0].login_headers[-1],self.servers[1].login_headers[-1])
        before=self.servers[0].login_headers[-1];self.login(0)
        self.assertEqual(self.servers[0].login_headers[-1],before)
    def test_expired_saved_login_opens_signin_and_cancel_keeps_original(self):
        self.login(0);self.login(1);self.servers[0].expired=True
        entries=self.rpc("connections")["entries"];self.rpc("connections",action="select",id=self.entry(0)["id"],operation="expired-cancel")
        self.rpc("connections",action="cancel",operation="expired-cancel")
        self.assertTrue(self.rpc("status")["configured"]);self.assertEqual(self.rpc("status")["server"],self.url(1))
        status=self.select(0)
        self.assertFalse(status["configured"]);self.assertEqual(status["server"],self.url(0))
        self.assertEqual([(e["id"],e["name"]) for e in status["connections"]["entries"]],[(e["id"],e["name"]) for e in entries])
        self.shutdown();self.start();self.assertFalse(self.rpc("status")["configured"])
        self.assertTrue(self.select(1)["configured"])
        self.servers[0].expired=False;self.select(0);self.login(0)
        self.assertTrue(self.select(1)["configured"])
        for index,server in enumerate(self.servers):
            self.assertTrue(all(auth is None or auth==f'MediaBrowser Token="token-{index}"' for _,auth in server.gets))
    def test_signin_cannot_retarget_a_different_selected_entry(self):
        self.login(0);self.login(1);before=self.rpc("connections")["entries"];posts=len(self.servers[0].posts)
        self.rpc("login",error=True,server=self.url(0),user="viewer",password="synthetic-password",connectionId=self.entry(1)["id"])
        self.assertEqual(self.rpc("connections")["entries"],before);self.assertEqual(len(self.servers[0].posts),posts)
    def test_changed_signin_address_is_temporary_and_not_restored_on_restart(self):
        self.login(0);entry=self.entry(0)
        self.servers[0].expired=True
        self.assertFalse(self.select(0)["configured"])
        self.servers[1].identity=self.servers[0].identity
        self.servers[1].user=self.servers[0].user
        paths=list((self.root/"config/finarchy").glob("*.json"))+list((self.root/"data/finarchy").glob("token*"))
        before={path:path.read_bytes() for path in paths}
        values=dict(server=self.url(1),user="temporary-viewer",connectionId=entry["id"])
        self.rpc("login",error=True,password="rejected-test-password",**values)
        self.assertEqual(self.rpc("status")["server"],self.url(0))
        self.assertEqual({path:path.read_bytes() for path in paths},before)
        status=self.rpc("login",password="synthetic-password",**values)
        self.assertTrue(status["configured"])
        self.assertEqual(status["server"],self.url(1))
        self.assertEqual(status["temporaryConnectionId"],entry["id"])
        self.assertIsNone(status["seerrScope"])
        self.assertEqual([(row["id"],row["url"],row["active"]) for row in status["connections"]["entries"]],[(entry["id"],self.url(0),False)])
        self.assertEqual(self.servers[1].posts[-1][1],{"Username":"temporary-viewer","Pw":"synthetic-password"})
        self.assertNotEqual(self.servers[1].login_headers[-1],self.servers[0].login_headers[-1])
        self.assertNotIn("token-0",self.servers[1].login_headers[-1])
        self.rpc("search",query="temporary")
        self.assertTrue(all(auth is None or auth=='MediaBrowser Token="token-1"' for _,auth in self.servers[1].gets))
        self.assertEqual({path:path.read_bytes() for path in paths},before)
        self.assertEqual(set((self.root/"data/finarchy").glob("token*")),{p for p in paths if p.name.startswith("token")})
        self.shutdown();self.start()
        self.assertEqual(self.rpc("status")["server"],self.url(0))
        self.assertIsNone(self.rpc("status")["temporaryConnectionId"])
    def test_temporary_login_preserves_two_saved_rows_and_switch_cancellation(self):
        self.servers[1].identity=self.servers[0].identity
        self.servers[1].user=self.servers[0].user
        self.login(1);self.login(0)
        entry=self.entry(0)
        row_bytes=(self.root/"config/finarchy/connections.json").read_bytes()
        config=(self.root/"config/finarchy/config.json")
        config_bytes=config.read_bytes()
        saved_header=self.servers[1].login_headers[-1]
        self.servers[1].login_token="temporary-token"
        status=self.rpc("login",server=self.url(1),user="viewer",password="synthetic-password",connectionId=entry["id"])
        self.assertEqual(status["temporaryConnectionId"],entry["id"])
        self.assertNotEqual(saved_header,self.servers[1].login_headers[-1])
        self.rpc("search",query="temporary")
        self.assertEqual(self.servers[1].gets[-1][1],'MediaBrowser Token="temporary-token"')
        self.rpc("connections",action="select",id=entry["id"],operation="temp-crossed")
        self.assertIsNone(self.rpc("connections",action="commit",operation="temp-crossed")["temporaryConnectionId"])
        cancelled=self.rpc("connections",action="cancel",operation="temp-crossed")
        self.assertEqual(cancelled["server"],self.url(1))
        self.assertEqual(cancelled["playbackSync"]["scope"],status["playbackSync"]["scope"])
        self.assertEqual(config.read_bytes(),config_bytes)
        self.assertFalse(self.rpc("logout")["configured"])
        self.assertEqual(config.read_bytes(),config_bytes)
        self.assertEqual((self.root/"config/finarchy/connections.json").read_bytes(),row_bytes)
        self.assertTrue(self.select(0)["configured"])
        self.assertTrue(self.select(1)["configured"])
        self.rpc("search",query="saved")
        self.assertEqual(self.servers[1].gets[-1][1],'MediaBrowser Token="token-1"')
        temporary_header=self.servers[1].login_headers[-1]
        again=self.rpc("login",server=self.url(1),user="viewer",password="synthetic-password",connectionId=entry["id"])
        self.assertEqual(self.servers[1].login_headers[-1],temporary_header)
        self.assertEqual(again["playbackSync"]["scope"],status["playbackSync"]["scope"])
        self.assertEqual((self.root/"config/finarchy/connections.json").read_bytes(),row_bytes)
    def test_edit_is_the_explicit_way_to_persist_corrected_address(self):
        self.servers[1].identity=self.servers[0].identity
        self.login(0);entry=self.entry(0)
        self.rpc("login",server=self.url(1),user="viewer",password="synthetic-password",connectionId=entry["id"])
        result=self.rpc("connections",action="edit",confirmed=True,id=entry["id"],name=entry["name"],url=self.url(1),expectedName=entry["name"],expectedUrl=self.url(0))
        self.assertEqual(result["connections"]["entries"][0]["url"],self.url(1))
        self.assertEqual(self.rpc("status")["temporaryConnectionId"],entry["id"])
        self.shutdown();self.start()
        status=self.rpc("status")
        self.assertEqual(status["server"],self.url(1))
        self.assertFalse(status["configured"])
        self.assertIsNone(status["temporaryConnectionId"])
    def test_changed_store_during_authentication_is_not_overwritten(self):
        self.login(0);self.login(1);server=self.servers[0];server.auth_started=threading.Event();server.auth_release=threading.Event()
        ident=self.send("login",server=self.url(0),user="viewer",password="synthetic-password")
        self.assertTrue(server.auth_started.wait(3));path=self.root/"config/finarchy/connections.json";data=json.loads(path.read_text())
        data["entries"][1]["name"]="Renamed elsewhere";path.write_text(json.dumps(data));expected=path.read_bytes()
        server.auth_release.set();self.assertIn("changed during sign-in",self.receive(ident,error=True))
        self.assertEqual(path.read_bytes(),expected);self.assertEqual(self.rpc("status")["server"],self.url(1))
        self.assertTrue(self.select(1)["configured"])
    def test_stale_active_config_does_not_overwrite_saved_metadata(self):
        self.login(0);path=self.root/"config/finarchy/connections.json";data=json.loads(path.read_text());data["entries"][0]["userName"]="Fresh saved account";path.write_text(json.dumps(data))
        self.rpc("connections",action="add",confirmed=True,name="Remote",url=self.url(1))
        self.assertEqual(json.loads(path.read_text())["entries"][0]["userName"],"Fresh saved account")
    def test_connection_writes_fail_closed_while_another_writer_holds_lock(self):
        import fcntl
        self.login(0);path=self.root/"config/finarchy/connections.json";before=path.read_bytes()
        with (path.parent/".connections.lock").open("r+") as lock:
            fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
            self.rpc("connections",error=True,action="add",confirmed=True,name="Remote",url=self.url(1))
            self.assertEqual(path.read_bytes(),before)
        self.rpc("connections",action="add",confirmed=True,name="Remote",url=self.url(1))
        self.assertEqual(len(self.rpc("connections")["entries"]),2)
    def test_limit_confirmation_bad_addresses_and_active_removal(self):
        self.login(0)
        self.rpc("connections",error=True,action="add",name="Unconfirmed",url=self.url(1))
        for bad in ["file:///tmp/test","https://user:secret@example.invalid","https://example.invalid/?token=secret"]:
            self.rpc("connections",error=True,action="add",confirmed=True,name="Bad",url=bad)
        for i in range(4):self.rpc("connections",action="add",confirmed=True,name=f"Server {i}",url=f"https://server{i}.example.invalid/jellyfin")
        self.rpc("connections",error=True,action="add",confirmed=True,name="Sixth",url=self.url(1))
        entry=self.entry(0)
        self.rpc("connections",error=True,action="remove",confirmed=True,id=entry["id"],expectedName="Stale name")
        result=self.rpc("connections",action="remove",confirmed=True,id=entry["id"],expectedName=entry["name"])
        self.assertFalse(result["status"]["configured"]);self.assertEqual(len(result["connections"]["entries"]),4)
    def test_select_identity_mismatch_never_receives_saved_token(self):
        self.login(0);self.login(1);self.select(0)
        before=len(self.servers[1].gets);self.servers[1].identity="e"*32
        self.rpc("connections",error=True,action="select",id=self.entry(1)["id"],operation="mismatch")
        self.assertEqual(self.rpc("status")["server"],self.url(0))
        self.assertTrue(all(auth is None for _,auth in self.servers[1].gets[before:]))
    def test_cancel_prepared_selection_and_crossed_commit_restore_credentials(self):
        self.login(0);self.login(1);self.select(0)
        self.rpc("connections",action="select",id=self.entry(1)["id"],operation="cancel")
        self.rpc("connections",action="cancel",operation="cancel")
        self.rpc("connections",error=True,action="commit",operation="cancel")
        self.rpc("connections",action="select",id=self.entry(1)["id"],operation="crossed")
        self.rpc("connections",action="commit",operation="crossed")
        self.assertEqual(self.rpc("connections",action="cancel",operation="crossed")["server"],self.url(0))
        self.rpc("search",query="verify credential")
    def test_search_titles_exclude_same_named_pilot_and_episode_matches(self):
        self.login(0)
        series=self.item(1,kind="Series");series["Name"]="The Sopranos";series["IsFolder"]=True
        pilot=self.item(2,kind="Episode");pilot.update(Name="The Sopranos",SeriesName="The Sopranos")
        movie=self.item(3);movie["Name"]="Friends movie"
        episode=self.item(4,kind="Episode");episode.update(Name="Friends",SeriesName="Another show")
        self.servers[0].items=[series,pilot,movie,episode,self.item(5,kind="Season")]
        writes=len(self.servers[0].posts)
        result=self.rpc("search",query="Sopranos")
        self.assertEqual([r["id"] for r in result["items"]],[series["Id"],movie["Id"]])
        self.assertEqual(result["nextStart"],5)  # raw offsets still advance if a server ignores the type filter
        query=parse_qs(urlsplit(self.servers[0].gets[-1][0]).query)
        self.assertEqual(query["IncludeItemTypes"],["Movie,Series"])
        self.rpc("search",error=True,query="Sopranos",type="episodes")
        self.assertEqual(len(self.servers[0].posts),writes)
        self.rpc("library",parentId="f"*32,type="episodes")
        query=parse_qs(urlsplit(self.servers[0].gets[-1][0]).query)
        self.assertEqual(query["IncludeItemTypes"],["Episode"])

    def test_search_returns_only_unambiguous_tmdb_numbers(self):
        self.login(0)
        server=self.servers[0]
        server.items=[dict(self.item(i),ProviderIds=ids) for i,ids in enumerate([
            {"TMDb":"19","Imdb":"private"}, {"tmdb":"19","Tmdb":"20"}, {"Tmdb":"0"},
            {"Tmdb":"19x"}, {"Tmdb":"2147483648"}, {"Tmdb":True}, {}],1)]
        items=self.rpc("search",query="Echo")["items"]
        fields=parse_qs(urlsplit(server.gets[-1][0]).query)["Fields"]
        self.assertEqual(len(fields),1)
        self.assertIn("ProviderIds",fields[0].split(","))
        self.assertEqual([it.get("tmdbId") for it in items],[19]+[None]*6)
        self.assertNotIn("private",json.dumps(items))

    def test_search_encoding_pagination_and_read_only_scope(self):
        self.login(0);self.servers[0].items=[self.item(i) for i in range(61)]
        first=self.rpc("search",query="Ελληνικά & drama?")
        self.assertEqual(len(first["items"]),60);self.assertEqual(first["total"],61)
        self.assertEqual(len(self.rpc("search",query="Ελληνικά & drama?",start=60)["items"]),1)
        queries=[parse_qs(urlsplit(path).query) for path,_ in self.servers[0].gets if "SearchTerm=" in path]
        self.assertEqual(queries[0]["SearchTerm"],["Ελληνικά & drama?"])
        self.assertEqual(queries[0]["IncludeItemTypes"],["Movie,Series"])
        self.assertEqual(len(self.servers[0].posts),1)
        self.rpc("search",error=True,query="x"*201)
    def test_notifications_baseline_dedupe_read_and_restart(self):
        self.login(0);self.servers[0].items=[self.item(1)]
        self.assertEqual(self.rpc("inbox",action="refresh")["items"],[])
        self.servers[0].items += [self.item(2,"2026-11-07T20:01:00Z","Episode"),self.item(3,"2026-11-07T20:01:00.1Z","Series")]
        result=self.rpc("inbox",action="refresh");self.assertEqual(result["unread"],2)
        self.assertEqual(self.rpc("inbox",action="refresh")["unread"],2)
        self.assertEqual(self.rpc("inbox",action="read",id=format(2,"032x"))["unread"],1)
        self.shutdown();self.start();self.assertEqual(self.rpc("inbox")["unread"],1)
        self.assertEqual(self.rpc("inbox",action="readAll")["unread"],0)
        self.assertEqual(len(self.servers[0].posts),1)
        store=next((self.root/"data/finarchy").glob("inbox-*.json")).read_text()
        self.assertNotIn("token-",store);self.assertNotIn(self.url(0),store)
    def test_notification_posters_are_ephemeral_and_survive_token_rotation_and_legacy_data(self):
        self.login(0);self.rpc("inbox",action="refresh")
        episode=self.item(2,kind="Episode")
        episode.update(SeriesId=format(20,"032x"),SeriesPrimaryImageTag="series-poster",ImageTags={"Primary":"episode-still"})
        self.servers[0].items=[episode]
        item=self.rpc("inbox",action="refresh")["items"][0]
        self.assertIn("/Items/"+episode["SeriesId"]+"/Images/Primary?",item["images"][0])
        self.assertIn("tag=series-poster",item["images"][0]);self.assertIn("api_key=token-0",item["image"])
        path=next((self.root/"data/finarchy").glob("inbox-*.json"));stored=path.read_text()
        for secret in ["token-0",self.url(0),"api_key=","/Images/"]:self.assertNotIn(secret,stored)
        self.assertEqual(json.loads(stored)["items"][0]["artwork"]["SeriesId"],episode["SeriesId"])
        self.servers[0].token="rotated-token";self.login(0)
        image=self.rpc("inbox")["items"][0]["image"]
        self.assertIn("api_key=rotated-token",image);self.assertNotIn("api_key=token-0",image)
        self.rpc("inbox",action="readAll");self.shutdown();self.start()
        self.assertIn("api_key=rotated-token",self.rpc("inbox")["items"][0]["image"])
        legacy=json.loads(path.read_text());legacy["items"][0].pop("artwork");path.write_text(json.dumps(legacy));before=path.read_bytes()
        image=self.rpc("inbox")["items"][0]["image"]
        self.assertIn("/Items/"+episode["Id"]+"/Images/Primary?",image);self.assertEqual(path.read_bytes(),before)
        self.assertFalse(any("/Images/" in url for url,_ in self.servers[0].gets))

    def test_notification_artwork_rejects_unsafe_references_and_corrupt_records(self):
        self.login(0);self.rpc("inbox",action="refresh")
        episode=self.item(2,kind="Episode")
        episode.update(SeriesId="https://untrusted.example.invalid/path",SeriesPrimaryImageTag="tag&injected=value",ImageTags={"Primary":"x"*129})
        self.servers[0].items=[episode]
        item=self.rpc("inbox",action="refresh")["items"][0]
        self.assertEqual(len(item["images"]),1);self.assertNotIn("untrusted",item["image"])
        path=next((self.root/"data/finarchy").glob("inbox-*.json"));store=json.loads(path.read_text())
        self.assertEqual(store["items"][0]["artwork"],{})
        store["items"]=[None];path.write_text(json.dumps(store));before=path.read_bytes()
        self.rpc("inbox",error=True);self.assertEqual(path.read_bytes(),before)

    def test_notifications_are_scoped_and_rebaseline_after_permission_changes(self):
        self.login(0);self.rpc("inbox",action="refresh")
        self.servers[0].items=[self.item(1)]
        self.assertEqual(self.rpc("inbox",action="refresh")["unread"],1)
        self.login(1);self.assertEqual(self.rpc("inbox",action="refresh")["unread"],0)
        self.select(0);self.assertEqual(self.rpc("inbox")["unread"],1)
        self.servers[0].policy["EnableAllFolders"]=False
        self.assertEqual(self.rpc("inbox")["items"],[])
        self.assertEqual(self.rpc("inbox",action="refresh")["unread"],0)
        self.servers[0].policy["IsDisabled"]=True
        self.rpc("inbox",error=True,action="refresh")
    def test_library_pages_reach_beyond_the_old_200_item_limit(self):
        self.login(0);self.servers[0].items=[self.item(i) for i in range(261)]
        ids=[]
        for start in range(0,261,60):
            result=self.rpc("library",parentId="f"*32,start=start)
            self.assertEqual(result["total"],261);self.assertEqual(result["start"],start)
            self.assertLessEqual(len(result["items"]),60)
            ids.extend(item["id"] for item in result["items"])
        self.assertEqual(len(set(ids)),261)
        queries=[parse_qs(urlsplit(path).query) for path,_ in self.servers[0].gets if "ParentId=" in path]
        self.assertTrue(all("Recursive" not in q and "IncludeItemTypes" not in q for q in queries))
    def test_search_and_library_sort_filters_are_allowlisted_and_encoded(self):
        self.login(0)
        for method in ["search","library"]:
            args={"query":"Ελληνικά & drama?"} if method=="search" else {"parentId":"f"*32}
            self.rpc(method,**args,sort="rating",descending=True,filter="unwatched",type="movies",start=120)
            query=parse_qs(urlsplit(self.servers[0].gets[-1][0]).query)
            self.assertEqual(query["SortBy"],["CommunityRating,SortName"])
            self.assertEqual(query["SortOrder"],["Descending"])
            self.assertEqual(query["Filters"],["IsUnplayed"])
            self.assertEqual(query["IncludeItemTypes"],["Movie"])
            self.assertEqual(query["Recursive"],["true"]);self.assertEqual(query["StartIndex"],["120"])
            for invalid in [{"sort":"name&api_key=bad"},{"filter":"unknown"},{"type":"users"},{"start":-1},{"start":10_000_001},{"descending":"true"},{"sort":False}]:
                self.rpc(method,error=True,**args,**invalid)
        self.assertEqual(len(self.servers[0].posts),1)
    def test_browsing_rejects_changed_accounts_disabled_users_and_oversized_pages(self):
        self.login(0)
        self.rpc("library",error=True,parentId="../unsafe")
        self.servers[0].policy["IsDisabled"]=True
        self.rpc("library",error=True,parentId="f"*32)
        self.rpc("search",error=True,query="anything")
        self.servers[0].policy["IsDisabled"]=False
        self.servers[0].user="e"*32
        self.rpc("library",error=True,parentId="f"*32)
        self.servers[0].user="c"*32;self.servers[0].items=[self.item(i) for i in range(61)];self.servers[0].override_limit=100
        self.rpc("library",error=True,parentId="f"*32)
        self.rpc("search",error=True,query="anything")
    def test_edit_name_preserves_login_and_checks_confirmation_revision_and_duplicates(self):
        self.login(0);entry=self.entry(0)
        params=dict(action="edit",id=entry["id"],name="Renamed",url=entry["url"],expectedName=entry["name"],expectedUrl=entry["url"])
        self.rpc("connections",error=True,**params)
        self.rpc("connections",error=True,**{**params,"confirmed":True,"expectedName":"stale"})
        self.rpc("connections",error=True,**{**params,"confirmed":True,"expectedUrl":"https://stale.example.invalid"})
        self.rpc("connections",action="add",confirmed=True,name="Second",url=self.url(1))
        self.rpc("connections",error=True,**{**params,"confirmed":True,"url":self.url(1)})
        credentials={p:p.read_text() for p in (self.root/"data/finarchy").glob("token-*")}
        self.rpc("connections",confirmed=True,**params)
        self.assertEqual(self.entry(0)["name"],"Renamed");self.assertTrue(self.rpc("status")["configured"])
        self.assertEqual(credentials,{p:p.read_text() for p in credentials})
        self.rpc("search",query="verify preserved credential")
    def test_edit_active_address_clears_only_its_login_without_contacting_destination(self):
        self.login(0);entry=self.entry(0);before=len(self.servers[1].gets)
        result=self.rpc("connections",action="edit",confirmed=True,id=entry["id"],expectedName=entry["name"],expectedUrl=entry["url"],name="Changed",url=self.url(1))
        self.assertFalse(result["status"]["configured"]);self.assertEqual(result["status"]["server"],self.url(1))
        self.assertEqual(self.entry(1)["id"],entry["id"])
        self.assertEqual(len(self.servers[1].gets),before);self.assertEqual(self.servers[1].posts,[])
        self.assertEqual(list((self.root/"data/finarchy").glob("token-*")),[])
        self.shutdown();self.start();self.assertFalse(self.rpc("status")["configured"])
        self.login(1);self.assertTrue(self.rpc("status")["configured"])
    def test_edit_inactive_address_does_not_sign_out_the_active_server(self):
        self.login(0);entry=self.entry(0);self.login(1)
        result=self.rpc("connections",action="edit",confirmed=True,id=entry["id"],expectedName=entry["name"],expectedUrl=entry["url"],name="Edited inactive",url="https://new.example.invalid/jellyfin")
        self.assertNotIn("status",result)
        status=self.rpc("status");self.assertTrue(status["configured"]);self.assertEqual(status["server"],self.url(1))
        self.assertEqual(len(list((self.root/"data/finarchy").glob("token-*"))),1)
        self.rpc("search",query="active login still valid")
    def test_fallback_credentials_win_over_stale_keyring_entries(self):
        secret=self.root/"bin/secret-tool"
        secret.write_text('#!/bin/sh\nif [ "$1" = lookup ]; then printf stale-token; exit 0; fi\nexit 1\n')
        self.login(0);self.shutdown();self.start()
        self.rpc("search",query="verify fallback credential")
        self.assertEqual(self.servers[0].gets[-1][1],'MediaBrowser Token="token-0"')
    def test_failed_login_storage_fails_closed_without_overwriting_symlinks(self):
        self.login(0)
        config=self.root/"config/finarchy/config.json";config.unlink()
        untouched=self.root/"untouched";untouched.write_text("leave this alone")
        config.symlink_to(untouched)
        self.rpc("login",error=True,server=self.url(0),user="viewer",password="synthetic-password")
        self.assertFalse(self.rpc("status")["configured"])
        self.assertEqual(untouched.read_text(),"leave this alone")
        self.assertEqual(list((self.root/"data/finarchy").glob("token-*")),[])
    def test_legacy_connection_and_login_migrate_without_alias_entries(self):
        self.shutdown()
        config=self.root/"config/finarchy";config.mkdir(parents=True,exist_ok=True)
        (config/"config.json").write_text(json.dumps({"server":self.url(0),"userId":self.servers[0].user,"userName":"Legacy viewer","serverId":self.servers[0].identity,"localServer":self.url(0),"remoteServer":"https://old-alias.example.invalid"}))
        data=self.root/"data/finarchy";data.mkdir(parents=True,exist_ok=True)
        (data/"token").write_text(self.servers[0].token);(data/"token").chmod(0o600)
        self.start();status=self.rpc("status")
        self.assertTrue(status["configured"]);self.assertEqual(len(status["connections"]["entries"]),1)
        self.assertEqual(status["connections"]["entries"][0]["id"],"legacy")
        self.rpc("connections",action="add",confirmed=True,name="Second",url=self.url(1))
        self.assertFalse(self.select(1)["configured"])
        self.login(1);self.assertTrue(self.select(0)["configured"])
        self.shutdown();self.start();self.assertTrue(self.rpc("status")["configured"])
        self.assertEqual(len(self.rpc("connections")["entries"]),2)

    def test_insecure_saved_address_is_preserved_but_never_contacted_for_sign_in(self):
        self.shutdown()
        server = self.servers[0]
        # A reachable non-literal hostname exercises the denial without
        # performing a request to an external machine.
        old_url = self.url(0).replace("127.0.0.1", "localhost")
        config = self.root / "config/finarchy/config.json"
        token = self.root / "data/finarchy/token"
        config.parent.mkdir(parents=True, exist_ok=True)
        token.parent.mkdir(parents=True, exist_ok=True)
        config.write_text(json.dumps({
            "server": old_url, "userId": server.user, "userName": "Legacy viewer",
            "serverId": server.identity, "remoteServer": self.url(1),
        }))
        token.write_text(server.token)
        token.chmod(0o600)
        original_config = config.read_bytes()
        self.start()

        status = self.rpc("status")
        self.assertFalse(status["configured"])
        self.assertIn("Use HTTPS", status["connectionError"])
        entry = status["connections"]["entries"][0]
        self.assertEqual(entry["url"], old_url)
        self.assertIn("Use HTTPS", self.rpc(
            "connections", error=True, action="select", id=entry["id"], operation="legacy-http"))
        self.assertIn("Use HTTPS", self.rpc(
            "login", error=True, server=old_url, user="viewer", password="synthetic-password"))
        self.assertEqual((server.gets, server.posts), ([], []))
        self.assertEqual(config.read_bytes(), original_config)
        self.assertEqual(token.read_text(), server.token)

        new_url = "https://jellyfin.example.invalid"
        edited = self.rpc("connections", action="edit", confirmed=True, id=entry["id"],
                          expectedName=entry["name"], expectedUrl=old_url, name=entry["name"], url=new_url)
        self.assertEqual(edited["status"]["server"], new_url)
        self.assertFalse(edited["status"]["configured"])
        self.assertFalse(token.exists())
    def test_last_server_can_be_removed_and_credentials_are_private(self):
        self.login(0);entry=self.entry(0)
        config=self.root/"config/finarchy/connections.json"
        self.assertEqual(config.stat().st_mode&0o777,0o600)
        credentials=list((self.root/"data/finarchy").glob("token-*"))
        self.assertEqual(len(credentials),1);self.assertEqual(credentials[0].stat().st_mode&0o777,0o600)
        result=self.rpc("connections",action="remove",confirmed=True,id=entry["id"],expectedName=entry["name"])
        self.assertEqual(result["connections"]["entries"],[]);self.assertFalse(result["status"]["configured"])
        self.assertFalse(credentials[0].exists())
        self.shutdown();self.start();self.assertFalse(self.rpc("status")["configured"])
    def test_notification_history_and_large_catchup_are_bounded(self):
        self.login(0);self.rpc("inbox",action="refresh")
        self.servers[0].items=[self.item(i) for i in range(501)]
        result=self.rpc("inbox",action="refresh")
        self.assertTrue(result["truncated"]);self.assertEqual(len(result["items"]),200)
        self.assertEqual(result["unread"],200)
    def test_corrupt_future_or_symlink_local_stores_are_not_overwritten(self):
        self.login(0)
        path=self.root/"config/finarchy/connections.json";original=path.read_text()
        path.write_text('{"version":2,"entries":[]}')
        self.rpc("connections",error=True);self.assertEqual(path.read_text(),'{"version":2,"entries":[]}')
        path.write_text(original);self.rpc("inbox",action="refresh")
        inbox=next((self.root/"data/finarchy").glob("inbox-*.json"));inbox.write_text("broken")
        self.rpc("inbox",error=True,action="refresh");self.assertEqual(inbox.read_text(),"broken")
        inbox.unlink();destination=self.root/"untouched";destination.write_text("private")
        inbox.symlink_to(destination);self.rpc("inbox",error=True,action="refresh");self.assertEqual(destination.read_text(),"private")

if __name__=="__main__":unittest.main()
