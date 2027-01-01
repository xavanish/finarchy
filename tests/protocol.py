#!/usr/bin/env python3
"""Exercise Finarchy against a fake Jellyfin, never touching a real session."""
import base64
import http.server
import http.client
import json
import os
import shutil
from pathlib import Path
import subprocess
import struct
import zlib
import tempfile
import threading
import time
import tomllib
import unittest
from urllib.parse import urlsplit, parse_qs


class ProtocolTest(unittest.TestCase):
    def setUp(self):
        self.requests = []
        self.writes = []
        self.session_reports = []
        self.session_failures = 0
        self.subtitle_delay = 0
        self.server_public_id = "fedcba"
        self.remote_public_id = "fedcba"
        self.public_tokens = []
        self.branding_name = "<b>Synthetic server</b>"
        self.branding_css = ".pageTitleWithDefaultLogo {background-image:url('/test-logo.png')}"
        self.branding_status = 200
        self.logo_status = 200
        self.logo_bytes = base64.b64decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aX1cAAAAASUVORK5CYII=')
        self.views = [{"Id":"aaa","Name":"Movies"},{"Id":"bbb","Name":"Empty library"}]
        self.latest_extras = []
        self.remote_delay = 0
        self.me_hosts = []
        self.responses = {}
        self.policy = {"IsAdministrator": True, "EnableContentDownloading": True, "EnableSubtitleManagement": True,"EnableMediaPlayback":True}
        self.dashboard_info = {"ServerName":"<b>Mock server</b>","Version":"12.4.0","OperatingSystem":"Linux","SystemArchitecture":"X64","CachePath":"private-path"}
        self.dashboard_sessions = [{"UserName":"Synthetic user","Client":"Test client","DeviceName":"Test device","AccessToken":"private-token","RemoteEndPoint":"private-endpoint","NowPlayingItem":{"Name":"Synthetic film","Type":"Movie","Path":"private-path"},"PlayState":{"IsPaused":True}}]
        self.dashboard_activity = {"Items":[{"Name":"Synthetic activity","Date":"2026-11-05T12:00:00Z","Severity":"Info","Overview":"private-overview"}],"TotalRecordCount":1}
        self.dashboard_status = 200
        self.dashboard_revoke = False
        self.library_refresh_status = 204
        self.library_refresh_drop_ack = False
        self.dashboard_scan_revoke_on_admin_check = False
        self.home_nextup_items = []
        self.home_nextup_status = 200
        self.admin_id = "a" * 32
        self.other_id = "b" * 32
        self.admin_users = {self.other_id:{"Id":self.other_id,"Name":"<b>Synthetic viewer</b>","Policy":{"IsAdministrator":False,"IsDisabled":False,"EnableAllFolders":True,"EnabledFolders":[],"MaxActiveSessions":1,"AuthenticationProviderId":"mock-provider","FutureField":7},"Configuration":{"SubtitleMode":"Smart"},"PasswordHash":"private-hash"}}
        self.avatar_status = 200
        self.avatar_bytes = self.logo_bytes
        self.avatar_revoke = False
        self.users_status = 200
        self.users_revoke = False
        self.users_revoke_on_target = False
        self.library_id = "d" * 32
        self.library_status = 200
        self.library_revoke = False
        self.managed_libraries = [{"ItemId":self.library_id,"Name":"Synthetic library","CollectionType":"movies","Locations":["/mock/media"],"RefreshStatus":"Idle","LibraryOptions":{"EnableRealtimeMonitor":False,"Enabled":True,"AutomaticRefreshIntervalDays":0,"SubtitleDownloadLanguages":["ell"],"AllowEmbeddedSubtitles":"AllowAll","PathInfos":[{"Path":"/mock/media","NetworkPath":"private-network"}],"TypeOptions":[{"Type":"Movie","MetadataFetchers":["Synthetic provider"]}],"FutureField":7}}]
        self.task_id = "6" * 32
        self.running_task_id = "7" * 32
        self.managed_tasks = [{"Id":self.task_id,"Name":"<b>Synthetic task</b>","Description":"<img src='https://invalid/task'>","Category":"Synthetic maintenance","Key":"SyntheticTask","State":"Idle","IsHidden":False,"CurrentProgressPercentage":None,"Triggers":[{"Type":"DailyTrigger","TimeOfDayTicks":72000000000,"MaxRuntimeTicks":None}],"LastExecutionResult":{"Status":"Failed","StartTimeUtc":"2026-11-05T01:00:00Z","EndTimeUtc":"2026-11-05T01:01:00Z","ErrorMessage":"private-error-token","LongErrorMessage":"private-stack-path"}},{"Id":self.running_task_id,"Name":"Synthetic running task","Description":"Synthetic description","Category":"Synthetic maintenance","Key":"RunningSyntheticTask","State":"Running","IsHidden":False,"CurrentProgressPercentage":25.0,"Triggers":[]}]
        self.task_disabled_ids = set()
        self.task_response_status = {}
        self.task_revoke_on = ""
        self.task_wrong_target = False
        self.task_write_status = 204
        self.plugin_id = "f" * 32
        self.new_plugin_id = "9" * 32
        self.managed_plugins = [{"Id":self.plugin_id,"Name":"<b>Synthetic plugin</b>","Version":"1.0.0.0","Status":"Active","CanUninstall":True,"Description":"<img src='https://invalid/tracker'>","ConfigurationFileName":"private-plugin-path"},{"Id":"8"*32,"Name":"Bundled synthetic provider","Version":"12.4.0.0","Status":"Active","CanUninstall":False}]
        self.plugin_repositories = [{"Name":"Synthetic repository","Url":"https://repo.example.invalid/manifest.json?token=private-repository-token","Enabled":True}]
        self.plugin_packages = [{"guid":self.plugin_id,"name":"<b>Synthetic plugin</b>","owner":"Synthetic author","category":"Metadata","description":"<b>Untrusted catalog text</b>","imageUrl":"https://invalid/tracker","versions":[{"version":"2.0.0.0","targetAbi":"12.0.0.0","sourceUrl":"https://repo.example.invalid/archive.zip?token=private-archive-token","checksum":"synthetic-checksum","repositoryName":"Synthetic repository","repositoryUrl":self.plugin_repositories[0]["Url"],"changelog":"<b>Untrusted changelog</b>"}] }]
        self.plugin_packages.append({**self.plugin_packages[0],"guid":self.new_plugin_id,"name":"Synthetic & Δ/plugin","versions":[{**self.plugin_packages[0]["versions"][0],"version":"1.0.0.0"}]})
        self.plugin_response_status = {}
        self.plugin_revoke_on = ""
        self.plugin_write_status = 204
        self.preference_write_status = 204
        self.account_name = "<b>Test user</b>"
        self.profile_user = {"Id":"abcdef", "ServerId":"fedcba", "HasConfiguredPassword":True,
                             "LastLoginDate":"2026-01-01T12:00:00Z", "PrimaryImageTag":"avatar-tag",
                             "Configuration":{"SubtitleMode":"Smart","RememberSubtitleSelections":True},
                             "PasswordHash":"never-return-this"}
        self.deleted = False
        self.favorite = False
        self.movie = {
            "Id": "abc", "Name": "<b>Movie</b>", "Type": "Movie", "MediaType": "Video", "IsFolder": False,
            "CanDelete": True, "CanDownload": True,
            "ProductionYear": 2026, "RunTimeTicks": 1000000000,
            "OriginalTitle": "Original movie", "Overview": "<img src='https://invalid/tracker'>",
            "Genres": ["Drama"], "Tags": ["example"], "CommunityRating": 7.5,
            "OfficialRating": "PG-13", "CriticRating": 90,
            "People": [{"Id": "ddd", "Name": "A Director", "Type": "Director"}],
            "ImageTags": {"Primary": "poster"}, "BackdropImageTags": ["backdrop"],
            "UserData": {"PlaybackPositionTicks": 200000000, "IsFavorite": False, "Played": False},
            "MediaSources": [{"Id": "abc", "MediaStreams": [
                {"Type": "Video", "Index": 0, "Codec": "h264", "DisplayTitle": "1080p H264 SDR", "Path": "/private/movie.mkv"},
                {"Type": "Subtitle", "Index": 2, "Codec": "subrip", "IsExternal": True,
                 "IsTextSubtitleStream": True, "DisplayTitle": "Greek - SRT - External"},
                {"Type": "Subtitle", "Index": 3, "Codec": "ass", "IsExternal": False,
                 "IsTextSubtitleStream": True, "DisplayTitle": "English - ASS"},
            ]}],
        }
        fixture = self

        class Jellyfin(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                if self.path == "/Playback/BitrateTestBytes?size=524288":
                    fixture.probed = True
                    self.send_response(200)
                    self.send_header("Content-Type","application/octet-stream")
                    self.send_header("Content-Length","524288")
                    self.end_headers()
                    self.wfile.write(bytes(524288))
                    return
                fixture.requests.append(self.path)
                if self.path == "/System/Info/Public":
                    fixture.public_tokens.append(self.headers.get("Authorization"))
                    if getattr(fixture,"public_info_status",200)!=200:
                        self.send_response(fixture.public_info_status);self.send_header("Content-Length","0");self.end_headers();return
                    remote = self.server is not fixture.server
                    if remote:
                        time.sleep(fixture.remote_delay)
                    self.json_response({"Id":fixture.remote_public_id if remote else fixture.server_public_id,"ServerName":fixture.branding_name})
                    return
                if self.path in ("/Branding/Configuration","/test-logo.png"):
                    fixture.public_tokens.append(self.headers.get("Authorization"))
                    status=fixture.branding_status if self.path=="/Branding/Configuration" else fixture.logo_status
                    if status!=200:
                        self.send_response(status)
                        if status==302:self.send_header("Location","/must-not-follow-branding")
                        self.send_header("Content-Length","0");self.end_headers();return
                    if self.path=="/Branding/Configuration":self.json_response({"CustomCss":fixture.branding_css,"LoginDisclaimer":"private-disclaimer"})
                    else:
                        self.send_response(200);self.send_header("Content-Type","image/png");self.end_headers();self.wfile.write(fixture.logo_bytes)
                    return
                assert self.headers["Authorization"] == 'MediaBrowser Token="test-token"'
                if self.path=="/Items/abc/LocalTrailers?UserId=abcdef":
                    self.json_response(getattr(fixture,"local_trailers",[]))
                    return
                if hasattr(fixture,"related") and self.path.startswith(("/Items/abc/Similar?", "/Users/abcdef/Items?PersonIds=")):
                    self.json_response({"Items":fixture.related})
                    return
                if self.path.startswith(("/Videos/abc/Trickplay/", "/Items/abc/Images/Chapter/")):
                    self.send_response(200)
                    self.send_header("Content-Type","image/png")
                    self.end_headers()
                    self.wfile.write(fixture.logo_bytes)
                    return
                if self.path.startswith(("/Videos/def/stream?", "/Videos/abc/master.m3u8?", "/Videos/abc/main.m3u8", "/Videos/abc/hls1/main/", "/Videos/abc/stream?", "/Items/abc/Images/Primary?")):
                    code, kind, body = 200, "video/mp2t", getattr(fixture,"media_bytes",b"fixture")
                    if "master.m3u8" in self.path:
                        body = getattr(fixture, "playlist", b"#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=2000000\nmain.m3u8?ApiKey=test-token\n")
                    elif "main.m3u8" in self.path:
                        body = b"#EXTM3U\n#EXTINF:4,\nhls1/main/0.ts?api_key=test-token\n#EXT-X-ENDLIST\n"
                    elif "/Images/" in self.path:
                        kind, body = "image/png", fixture.logo_bytes
                    if getattr(fixture, "redirect_media", False):
                        self.send_response(302)
                        self.send_header("Location", "/must-not-follow")
                        self.end_headers()
                        return
                    if self.headers.get("Range") == "bytes=2-4":
                        code, body = 206, body[2:5]
                    self.send_response(code)
                    if code == 206:
                        self.send_header("Content-Range", "bytes 2-4/7")
                    self.send_header("Content-Type", kind)
                    self.send_header("Content-Length", str(len(body)))
                    self.end_headers()
                    self.wfile.write(body)
                    return
                if self.path.startswith(("/Items/abc/Images/Logo?", "/Items/abc/Images/Thumb?")) and hasattr(fixture, "spotlight"):
                    if getattr(fixture, "redirect_art", False):
                        self.send_response(302)
                        self.send_header("Location", "/must-not-follow-spotlight")
                        self.send_header("Content-Length", "0")
                        self.end_headers()
                        return
                    image = fixture.logo_bytes if "/Logo?" in self.path else fixture.thumb
                    self.send_response(200)
                    self.send_header("Content-Length", str(len(image)))
                    self.end_headers()
                    self.wfile.write(image)
                    return
                if self.path.startswith("/Items/abc/Images/Backdrop/") and hasattr(fixture, "spotlight"):
                    image = fixture.spotlight[int(urlsplit(self.path).path.split("/")[-1])]
                    self.send_response(200)
                    self.send_header("Content-Type", "image/jpeg")
                    self.send_header("Content-Length", str(len(image)))
                    self.end_headers()
                    self.wfile.write(image)
                    return
                if self.path == "/MediaSegments/abc" and hasattr(fixture, "markers"):
                    self.json_response({"Items": fixture.markers})
                    return
                if hasattr(fixture, "row_catalog") and self.path.startswith("/Users/abcdef/Items?"):
                    query = parse_qs(urlsplit(self.path).query)
                    start, limit = int(query["StartIndex"][0]), int(query["Limit"][0])
                    self.json_response({"Items": fixture.row_catalog[start:start + limit]})
                    return
                if hasattr(fixture,"resume_rows") and self.path.startswith("/Users/abcdef/Items/Resume?"):
                    self.json_response({"Items":fixture.resume_rows});return
                if hasattr(fixture,"home_discovery"):
                    parsed=urlsplit(self.path);query=parse_qs(parsed.query)
                    if parsed.path=="/Users/abcdef/Items" and "ParentId" not in query:
                        key="watched" if query.get("IsPlayed")==["true"] else "favorites" if query.get("Filters")==["IsFavorite"] else "unwatched"
                        if query.get("SortBy")==["PremiereDate"]: key="released"
                        if key=="watched" and query.get("SortOrder")==["Ascending"]: key="rediscover"
                        self.json_response({"Items":fixture.home_discovery.get(key,[])});return
                    if parsed.path.endswith("/Similar"):
                        if getattr(fixture,"similar_failure",False):
                            self.send_response(503);self.send_header("Content-Length","0");self.end_headers();return
                        self.json_response({"Items":fixture.home_discovery.get(parsed.path.split("/")[2],[])});return
                if self.path == "/UserItems/abc/UserData":
                    self.json_response(fixture.movie["UserData"])
                    return
                if self.path == "/Users/Me":
                    fixture.me_hosts.append(self.headers.get("Host", ""))
                    if fixture.dashboard_scan_revoke_on_admin_check:
                        fixture.policy["IsAdministrator"] = False
                    self.json_response({**fixture.profile_user, "Name": fixture.account_name, "Policy": fixture.policy})
                    return
                if self.path.startswith("/Shows/NextUp"):
                    if "seriesId=" in self.path:
                        self.json_response({"Items":getattr(fixture,"series_next",[])})
                    elif fixture.home_nextup_status != 200:
                        self.send_response(fixture.home_nextup_status)
                        self.send_header("Content-Length","0");self.end_headers()
                    else:
                        self.json_response({"Items":fixture.home_nextup_items,"TotalRecordCount":len(fixture.home_nextup_items)})
                    return
                if "ParentId=ddd" in self.path and hasattr(fixture,"series_resume"):
                    rows=fixture.series_resume if "IsResumable" in self.path else fixture.series_unwatched if "IsPlayed=false" in self.path else getattr(fixture,"series_all",[])
                    self.json_response({"Items":rows});return
                if self.path.startswith("/Shows/"):
                    self.json_response({"Items":getattr(fixture,"episode_sequence",[])});return
                if self.path.startswith("/ScheduledTasks"):
                    parsed=urlsplit(self.path)
                    if fixture.task_revoke_on==parsed.path:fixture.policy["IsAdministrator"]=False
                    status=fixture.task_response_status.get(parsed.path,200)
                    if status!=200:
                        self.send_response(status)
                        if status==302:self.send_header("Location","/must-not-follow-tasks")
                        self.send_header("Content-Length","0");self.end_headers();return
                    if parsed.path=="/ScheduledTasks":
                        assert parse_qs(parsed.query)=={"isHidden":["false"],"isEnabled":["true"]}
                        rows=fixture.managed_tasks
                        if isinstance(rows,list):rows=[t for t in rows if t.get("Id") not in fixture.task_disabled_ids]
                        self.json_response(rows);return
                    task=next((t for t in fixture.managed_tasks if t["Id"]==parsed.path.split("/")[-1]),None)
                    if fixture.task_wrong_target:task={**task,"Id":"4"*32}
                    self.json_response(task);return
                if self.path in ("/Plugins","/Packages","/Repositories"):
                    if fixture.plugin_revoke_on==self.path:fixture.policy["IsAdministrator"]=False
                    status=fixture.plugin_response_status.get(self.path,200)
                    if status!=200:
                        self.send_response(status)
                        if status==302:self.send_header("Location","/must-not-follow-plugin")
                        self.send_header("Content-Length","0");self.end_headers();return
                    self.json_response({"/Plugins":fixture.managed_plugins,"/Packages":fixture.plugin_packages,"/Repositories":fixture.plugin_repositories}[self.path]);return
                if self.path == "/Users":
                    if fixture.users_status != 200:
                        self.send_response(fixture.users_status)
                        if fixture.users_status == 302:self.send_header("Location","/must-not-follow-users")
                        self.end_headers();return
                    self.json_response(list(fixture.admin_users.values()));return
                if self.path == "/Library/VirtualFolders":
                    if fixture.users_revoke or fixture.library_revoke:fixture.policy["IsAdministrator"]=False
                    if fixture.library_status != 200:
                        self.send_response(fixture.library_status)
                        if fixture.library_status == 302:self.send_header("Location","/must-not-follow-libraries")
                        self.end_headers();return
                    self.json_response(fixture.managed_libraries);return
                if self.path.startswith("/Users/") and self.path.split("/")[-1] in fixture.admin_users:
                    if fixture.users_revoke_on_target:fixture.policy["IsAdministrator"]=False
                    self.json_response(fixture.admin_users[self.path.split("/")[-1]]);return
                if self.path.startswith("/UserImage?"):
                    query=parse_qs(urlsplit(self.path).query)
                    assert query.get("format")==["Png"] and set(query)=={"userId","tag","format"}
                    if fixture.avatar_revoke:fixture.policy["IsAdministrator"]=False
                    self.send_response(fixture.avatar_status)
                    if fixture.avatar_status==302:self.send_header("Location","/must-not-follow-avatar")
                    self.send_header("Content-Type","image/png");self.end_headers()
                    if fixture.avatar_status==200:self.wfile.write(fixture.avatar_bytes)
                    return
                if self.path == "/System/Info":
                    if fixture.dashboard_status != 200:
                        self.send_response(fixture.dashboard_status)
                        if fixture.dashboard_status == 302: self.send_header("Location", "/redirect-must-not-be-followed")
                        self.end_headers()
                        return
                    self.json_response(fixture.dashboard_info)
                    return
                if self.path == "/Sessions":
                    self.json_response(fixture.dashboard_sessions)
                    return
                if self.path == "/System/ActivityLog/Entries?StartIndex=0&Limit=20":
                    if fixture.dashboard_revoke: fixture.policy["IsAdministrator"] = False
                    self.json_response(fixture.dashboard_activity)
                    return
                if self.path.endswith("/Download"):
                    if hasattr(fixture, "download_release"):
                        fixture.download_release.wait(5)
                    self.send_response(200)
                    if not getattr(fixture,"omit_download_length",False):
                        self.send_header("Content-Length",str(getattr(fixture,"download_length",16)))
                    self.end_headers()
                    self.wfile.write(b"short" if getattr(fixture, "truncated", False) else b"mock movie bytes")
                    return
                if self.path in ("/Items/abc/Images",f"/Items/{fixture.library_id}/Images"):
                    self.json_response([{"ImageType":"Primary", "ImageIndex":0, "ImageTag":"tag", "Width":300, "Height":450}])
                    return
                if self.path.startswith(f"/Items/{fixture.library_id}/Images/Primary?"):
                    if fixture.library_revoke:fixture.policy["IsAdministrator"]=False
                    self.send_response(200);self.send_header("Content-Type","image/png");self.end_headers()
                    self.wfile.write(fixture.logo_bytes)
                    return
                if "/RemoteImages?" in self.path:
                    self.json_response({"Images":[{"Url":"https://example.invalid/poster.jpg", "ProviderName":"Example"}]})
                    return
                if "/RemoteSearch/Subtitles/" in self.path:
                    self.json_response([{"Id":"provider/subtitle", "Name":"Greek subtitle", "Format":"srt"}])
                    return
                if "/Subtitles/" in self.path:
                    time.sleep(fixture.subtitle_delay)
                    self.send_response(200)
                    self.send_header("Content-Type", "text/vtt; charset=utf-8")
                    self.end_headers()
                    self.wfile.write(getattr(fixture,"caption_bytes","WEBVTT\n\n00:01.000 --> 00:03.500\n<i>Γεια σου</i> &amp; hello\n".encode()))
                    return
                if "/Views" in self.path:
                    body = {"Items":fixture.views}
                elif "ParentId=bbb" in self.path:
                    body = {"Items":[fixture.movie],"TotalRecordCount":1} if "bbb" in getattr(fixture,"item_overrides",{}) else []
                elif "/Latest" in self.path:
                    body = [fixture.movie]+fixture.latest_extras
                elif self.path.rsplit("/",1)[-1] in getattr(fixture,"item_overrides",{}):
                    body=fixture.item_overrides[self.path.rsplit("/",1)[-1]]
                elif self.path.endswith("/Items/abc"):
                    body = fixture.movie
                elif self.path.endswith("/Items/eee"):
                    body = {"Id": "eee", "Type": "Series", "Name": "A series", "IsFolder": True,
                            "ImageTags": {"Primary": "series-poster"}}
                else:
                    body = {"Items": [fixture.movie], "TotalRecordCount": 1}
                self.json_response(body)

            def do_POST(self):
                if "/FavoriteItems/" in self.path or "/PlayedItems/" in self.path:
                    self.user_data(True)
                    return
                length = int(self.headers.get("Content-Length", "0"))
                raw = self.rfile.read(length).decode()
                body = json.loads(raw) if self.headers.get("Content-Type", "").startswith("application/json") else raw
                fixture.writes.append(("POST", self.path, body))
                if self.path == "/UserItems/abc/UserData":
                    fixture.movie["UserData"].update(body)
                    self.json_response(fixture.movie["UserData"])
                    return
                parsed=urlsplit(self.path);query=parse_qs(parsed.query)
                if self.path.startswith("/Items/") and self.path.endswith("/PlaybackInfo"):
                    fixture.transcode_auth=self.headers.get("Authorization","")
                    self.json_response({"PlaySessionId":"ccdd0011","MediaSources":[{"Id":"abc","SupportsTranscoding":True,"DefaultAudioStreamIndex":fixture.movie["MediaSources"][0].get("DefaultAudioStreamIndex",-1),"TranscodingUrl":getattr(fixture,"transcoding_url","/Videos/abc/master.m3u8?StartTimeTicks=900000000&api_key=old&SubtitleStreamIndex=3")} ]});return
                if parsed.path.startswith("/ScheduledTasks/"):
                    assert self.headers["Authorization"]=='MediaBrowser Token="test-token"'
                    if parsed.path.endswith("/Triggers"):next(t for t in fixture.managed_tasks if t["Id"]==parsed.path.split("/")[-2])["Triggers"]=body
                    else:next(t for t in fixture.managed_tasks if t["Id"]==parsed.path.split("/")[-1])["State"]="Running"
                    self.send_response(fixture.task_write_status)
                    if fixture.task_write_status==302:self.send_header("Location","/must-not-follow-tasks")
                    self.send_header("Content-Length","0");self.end_headers();return
                if parsed.path == "/Library/Refresh":
                    fixture.requests.append(self.path)
                    assert self.headers["Authorization"] == 'MediaBrowser Token="test-token"'
                    if fixture.library_refresh_drop_ack:
                        self.close_connection=True
                        return
                    status=fixture.library_refresh_status
                    self.send_response(status)
                    if status==302:self.send_header("Location","/must-not-follow-library-refresh")
                    self.send_header("Content-Length","0");self.end_headers();return
                if parsed.path.startswith("/Packages/Installed/"):
                    assert self.headers["Authorization"]=='MediaBrowser Token="test-token"'
                    guid=query["assemblyGuid"][0];version=query["version"][0]
                    fixture.managed_plugins.append({"Id":guid,"Name":next(p["name"] for p in fixture.plugin_packages if p["guid"]==guid),"Version":version,"Status":"Restart","CanUninstall":True})
                    fixture.dashboard_info["HasPendingRestart"]=True
                    self.send_response(fixture.plugin_write_status)
                    if fixture.plugin_write_status==302:self.send_header("Location","/must-not-follow-plugin")
                    self.send_header("Content-Length","0");self.end_headers();return
                if parsed.path == "/Library/VirtualFolders":
                    fixture.managed_libraries.append({"ItemId":"e"*32,"Name":query["name"][0],"CollectionType":query["collectionType"][0],"Locations":query["paths"],"LibraryOptions":{}})
                if parsed.path == "/Library/VirtualFolders/Name":
                    next(r for r in fixture.managed_libraries if r["Name"]==query["name"][0])["Name"]=query["newName"][0]
                if parsed.path == "/Library/VirtualFolders/LibraryOptions":
                    next(r for r in fixture.managed_libraries if r["ItemId"]==body["Id"])["LibraryOptions"]=body["LibraryOptions"]
                if parsed.path == "/Library/VirtualFolders/Paths":
                    next(r for r in fixture.managed_libraries if r["Name"]==body["Name"])["Locations"].append(body["Path"])
                if self.path == "/Users/New":
                    new={"Id":"c"*32,"Name":body["Name"],"Policy":{"IsAdministrator":False,"IsDisabled":False},"PasswordHash":"private-created-hash"}
                    fixture.admin_users[new["Id"]]=new;self.json_response(new);return
                if self.path.startswith("/Users?userId="):
                    fixture.admin_users[self.path.split("=",1)[1]].update(body)
                if self.path.startswith("/Users/") and self.path.endswith("/Policy") and self.path.split("/")[2] in fixture.admin_users:
                    fixture.admin_users[self.path.split("/")[2]]["Policy"]=body
                if self.path.startswith("/Sessions/Playing"):
                    assert 'Token="test-token"' in self.headers["Authorization"]
                    assert 'DeviceId="omarchy-finarchy"' in self.headers["Authorization"]
                    fixture.session_reports.append((self.path, body))
                    if self.path.endswith("/Stopped") and getattr(fixture,"stop_response_delay",0):
                        time.sleep(fixture.stop_response_delay)
                    if fixture.session_failures:
                        fixture.session_failures -= 1
                        self.send_response(503);self.send_header("Content-Length","0");self.end_headers();return
                    if self.path.endswith("/Stopped") and not body.get("Failed"):
                        position=body["PositionTicks"]
                        played=position >= fixture.movie["RunTimeTicks"]*.9
                        fixture.movie["UserData"].update(PlaybackPositionTicks=0 if played else position,Played=played)
                    elif self.path.endswith("/Progress"):
                        fixture.movie["UserData"]["PlaybackPositionTicks"]=body["PositionTicks"]
                if self.path == "/Users/Password?userId=abcdef":
                    if body.get("ResetPassword"):
                        fixture.profile_user["HasConfiguredPassword"] = False
                    elif body.get("CurrentPw") != "old-test-password":
                        self.send_response(403)
                        self.send_header("Content-Length", "0")
                        self.end_headers()
                        return
                    else:
                        fixture.profile_user["HasConfiguredPassword"] = True
                if parsed.path == "/Users/Configuration":
                    assert query["userId"] == [fixture.profile_user["Id"]]
                    assert self.headers["Authorization"] == 'MediaBrowser Token="test-token"'
                    if fixture.preference_write_status == 204:
                        fixture.profile_user["Configuration"] = body
                    self.send_response(fixture.preference_write_status)
                    if fixture.preference_write_status == 302:self.send_header("Location","/must-not-follow-preferences")
                    self.send_header("Content-Length","0");self.end_headers();return
                if self.path == "/Users/abcdef/Policy":
                    fixture.policy = body
                if self.path == "/UserImage":
                    fixture.profile_user["PrimaryImageTag"] = "new-avatar"
                if self.path == "/Items/RemoteSearch/Movie":
                    self.json_response([{"Name":"Matched movie", "ProviderIds":{"Tmdb":"123"}, "ProductionYear":2026}])
                    return
                if self.path == "/Items/abc":
                    fixture.movie.update(body)
                self.send_response(204)
                self.send_header("Content-Length", "0")
                self.end_headers()

            def do_DELETE(self):
                if "/FavoriteItems/" in self.path or "/PlayedItems/" in self.path:
                    self.user_data(False)
                    return
                fixture.writes.append(("DELETE", self.path, None))
                parsed=urlsplit(self.path);query=parse_qs(parsed.query)
                if parsed.path.startswith("/ScheduledTasks/Running/"):
                    assert self.headers["Authorization"]=='MediaBrowser Token="test-token"'
                    next(t for t in fixture.managed_tasks if t["Id"]==parsed.path.split("/")[-1])["State"]="Cancelling"
                    self.send_response(fixture.task_write_status)
                    if fixture.task_write_status==302:self.send_header("Location","/must-not-follow-tasks")
                    self.send_header("Content-Length","0");self.end_headers();return
                if parsed.path.startswith("/Plugins/"):
                    assert self.headers["Authorization"]=='MediaBrowser Token="test-token"'
                    _,_,guid,version=parsed.path.split("/")
                    for p in fixture.managed_plugins:
                        if p["Id"]==guid and p["Version"]==version:p["Status"]="Deleted"
                    fixture.dashboard_info["HasPendingRestart"]=True
                    self.send_response(fixture.plugin_write_status)
                    if fixture.plugin_write_status==302:self.send_header("Location","/must-not-follow-plugin")
                    self.send_header("Content-Length","0");self.end_headers();return
                if parsed.path == "/Library/VirtualFolders":fixture.managed_libraries[:]=[r for r in fixture.managed_libraries if r["Name"]!=query["name"][0]]
                if parsed.path == "/Library/VirtualFolders/Paths":next(r for r in fixture.managed_libraries if r["Name"]==query["name"][0])["Locations"].remove(query["path"][0])
                if self.path.startswith("/Users/"):fixture.admin_users.pop(self.path.split("/")[-1],None)
                if self.path == "/UserImage":
                    fixture.profile_user.pop("PrimaryImageTag", None)
                if self.path == "/Items/abc":
                    fixture.deleted = True
                self.send_response(204)
                self.send_header("Content-Length", "0")
                self.end_headers()

            def user_data(self, enabled):
                fixture.requests.append(self.path)
                fixture.favorite = enabled
                self.json_response({"IsFavorite": enabled, "Played": False})

            def json_response(self, body):
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.end_headers()
                self.wfile.write(json.dumps(body).encode())

            def log_message(self, *args):
                pass

        self.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Jellyfin)
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.directory = tempfile.TemporaryDirectory()
        base = Path(self.directory.name)
        for name in ("config", "data"):
            (base / name / "finarchy").mkdir(parents=True)
        self.address = f"http://127.0.0.1:{self.server.server_port}"
        (base / "config/finarchy/config.json").write_text(json.dumps({
            "server": self.address, "userId": "abcdef", "userName": "Test user"}))
        (base / "data/finarchy/token").write_text("test-token")
        binary = Path(os.environ.get("FINARCHY_TEST_BIN", Path(__file__).resolve().parents[1] / "bin/finarchy"))
        self.binary=binary
        self.environment={**os.environ,"PATH":str(base),"XDG_CONFIG_HOME":str(base/"config"),"XDG_DATA_HOME":str(base/"data")}
        # Exercise the shipping default, not an opt-in that masks disabled reporting.
        self.environment.pop("FINARCHY_WATCH_PROGRESS",None)
        self.start_backend()

    def start_backend(self):
        self.process=subprocess.Popen([self.binary],stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True,env=self.environment)

    def remote_address(self):
        remote = http.server.ThreadingHTTPServer(("127.0.0.1", 0), self.server.RequestHandlerClass)
        threading.Thread(target=remote.serve_forever, daemon=True).start()
        self.addCleanup(remote.server_close)
        self.addCleanup(remote.shutdown)
        return f"http://127.0.0.1:{remote.server_port}"

    def crash_backend(self):
        self.process.kill();self.process.wait(timeout=3)
        self.process.stdin.close();self.process.stdout.close()

    def wait_for(self, predicate, timeout=5):
        deadline=time.monotonic()+timeout
        while time.monotonic()<deadline:
            if predicate():return
            time.sleep(.02)
        self.fail("Timed out waiting for playback reporting")

    def sample(self, session, position=20000, **changes):
        return {"playSessionId":session,"positionMs":position,"durationMs":100000,"paused":False,"muted":False,"volume":80,"canSeek":True,"subtitleIndex":-1,**changes}

    def tearDown(self):
        self.process.stdin.close()
        self.process.wait(timeout=5)
        self.process.stdout.close()
        self.server.shutdown()
        self.server.server_close()
        self.directory.cleanup()

    def call(self, method, params=None):
        params=params or {}
        auto_commit=method=="server" and params.get("action")=="switch" and "operation" not in params
        if auto_commit:params={**params,"operation":f"test-switch-{time.monotonic_ns()}"}
        self.process.stdin.write(json.dumps({"id": method, "method": method,"params":params})+"\n")
        self.process.stdin.flush()
        response=self.wait_response(method)
        if auto_commit and response.get("result",{}).get("prepared"):
            return self.call("server",{"action":"commit","operation":params["operation"]})
        return response

    def wait_response(self, identifier):
        if identifier in self.responses:return self.responses.pop(identifier)
        while True:
            response=json.loads(self.process.stdout.readline())
            if response.get("id")==identifier:return response
            if response.get("id") is not None:self.responses[response["id"]]=response

    def offline(self, action, **params):
        response = self.call("offline", dict(action=action, itemId="abc", **params))
        self.assertIn("result", response)
        if response["result"].get("started"):
            self.wait_for(lambda: not self.offline("list")["transfers"] and
                          not any(i["syncing"] for i in self.offline("list")["items"]))
        return response["result"]

    def test_offline_season_candidates_and_fresh_checks(self):
        self.item_overrides={"bbb":dict(Id="bbb",Type="Season",IsFolder=True,Name="Season 1",SeriesId="ddd")}
        self.movie.update(Type="Episode",SeriesId="ddd",SeasonId="bbb",IndexNumber=17)
        def child():
            return self.call("details",{"itemId":"bbb"})["result"]["children"][0]
        self.assertEqual(child()["offlineSeason"],"bbb")
        self.assertEqual(child()["offlineNumber"],17)
        for field,value in [("IsMissing",True),("IsVirtualItem",True),("SeasonId","aaa"),("Type","Movie"),("CanDownload",False)]:
            original=dict(self.movie)
            self.movie[field]=value
            self.assertNotIn("offlineSeason",child())
            self.offline("download",expectedSeason="bbb")
            self.assertNotIn("/Items/abc/Download",self.requests)
            self.movie=original
        self.policy["IsDisabled"]=True
        self.offline("download",expectedSeason="bbb")
        self.assertNotIn("/Items/abc/Download",self.requests)
        self.policy["IsDisabled"]=False
        self.offline("download",expectedSeason="B-BB")
        self.assertTrue(self.offline("list")["items"][0]["intact"])

    def test_offline_invalid_season_rejected_before_network(self):
        before=list(self.requests)
        for season in ["","---","bad/path",False,None]:
            self.assertIn("error",self.call("offline",dict(action="download",itemId="abc",expectedSeason=season)))
        self.assertEqual(before,self.requests)

    def test_offline_queue_rejects_stale_identity_before_network(self):
        before = list(self.requests)
        for stale in (dict(expectedUser="bbbbbb"), dict(expectedServer="https://other.invalid")):
            response = self.call("offline", dict(action="download", itemId="abc", **stale))
            self.assertIn("error", response)
        self.assertFalse(self.offline("list")["transfers"])
        self.assertEqual(self.requests, before)

    def test_offline_storage_and_repaired_caption(self):
        track = self.movie["MediaSources"][0]["MediaStreams"][1]
        track["Language"] = "el-GR"
        self.caption_bytes = "WEBVTT\n\n00:01.000 --> 00:03.500\nΚαλημέρα\n\n".encode("cp1253")
        self.native_settings_save({"repairGreek": True})
        self.assertGreater(self.offline("list")["freeBytes"], 0)
        self.offline("download", subtitleIndex=2, expectedServer=self.address, expectedUser="abcdef")
        row = self.offline("list")["items"][0]
        self.assertTrue(row["externalSubtitle"])
        self.assertGreater(row["subtitleCount"], 0)
        self.assertNotIn("test-token", json.dumps(row))
        before = list(self.requests)
        self.offline("play")
        self.assertEqual(self.call("subtitle", {"itemId":"abc","index":2})["result"]["cues"][0]["text"], "Καλημέρα")
        self.assertEqual(self.requests, before)

    def test_offline_restart_resume_subtitles_sync_and_remove(self):
        self.offline("download", subtitleIndex=2)
        before = list(self.requests)
        play = self.offline("play")
        self.assertTrue(play["url"].startswith("file:///"))
        self.assertEqual(play["positionMs"], 20000)
        self.assertIn("result", self.call("rememberVolume", {"playSessionId":play["playSessionId"],"volume":28}))
        self.assertIn("Γεια", self.call("subtitle", {"itemId":"abc","index":2})["result"]["cues"][0]["text"])
        self.assertIn("result", self.call("playback", self.sample(play["playSessionId"], 45678, action="progress")))
        self.crash_backend()
        self.start_backend()
        play = self.offline("play")
        self.assertEqual(play["positionMs"], 45678)
        self.assertEqual(play["startVolume"], 28)
        self.assertIn("result", self.call("stop", self.sample(play["playSessionId"], 48000)))
        self.assertEqual(before, self.requests)
        self.assertFalse(self.writes)
        self.assertIn("error", self.call("offline", dict(action="remove",itemId="abc",confirmed=True)))
        self.offline("sync")
        self.assertEqual(self.movie["UserData"]["PlaybackPositionTicks"], 480000000)
        self.assertNotIn("IsFavorite", self.writes[-1][2])
        self.offline("remove", confirmed=True)
        self.assertFalse(self.offline("list")["items"])

    def test_offline_episode_conflict_and_completion(self):
        self.movie.update(Type="Episode", SeriesName="Example", ParentIndexNumber=1, IndexNumber=3)
        self.offline("download")
        for choice in ("keepServer", "keepLocal"):
            play = self.offline("play")
            self.assertEqual(play["type"], "Episode")
            self.call("stop", self.sample(play["playSessionId"], 100000, ended=True))
            self.movie["UserData"]["PlaybackPositionTicks"] += 50000000
            self.offline("sync")
            self.assertTrue(self.offline("list")["items"][0]["conflict"])
            self.assertFalse(self.writes)
            self.offline(choice, confirmed=True)
            self.assertFalse(self.offline("list")["items"][0]["pending"])
        self.assertEqual(self.movie["UserData"]["PlayCount"], 1)
        self.assertTrue(self.movie["UserData"]["Played"])

    def test_offline_download_rejects_oversized_header_and_metadata(self):
        self.download_length = 32 * 1024**3 + 1
        self.movie["MediaSources"][0]["Size"] = self.download_length
        for self.omit_download_length in (False, True):
            self.download_release = threading.Event()
            result = self.call("offline",dict(action="download",itemId="abc"))
            self.assertTrue(result["result"]["started"])
            self.download_release.set()
            while True:
                event = json.loads(self.process.stdout.readline())
                if event.get("method") == "offline.changed":
                    self.assertIn("32 GiB",event["params"]["error"])
                    break
            self.assertFalse(self.offline("list")["items"])
            self.assertFalse(list(Path(self.directory.name).rglob(".partial-*")))

    def test_offline_denied_or_truncated_never_published(self):
        self.policy["EnableContentDownloading"] = False
        self.offline("download")
        self.assertNotIn("/Items/abc/Download", self.requests)
        self.policy["EnableContentDownloading"] = True
        self.truncated = True
        self.offline("download")
        self.assertIn("/Items/abc/Download", self.requests)
        self.assertFalse(self.offline("list")["items"])
        self.assertFalse(list(Path(self.directory.name).rglob(".partial-*")))

    def test_offline_cancel_and_account_isolation(self):
        self.download_release = threading.Event()
        self.call("offline", dict(action="download", itemId="abc"))
        self.wait_for(lambda: "/Items/abc/Download" in self.requests)
        snapshot=self.offline("transfers")
        self.assertEqual(set(snapshot), {"transfers","freeBytes"})
        self.assertEqual([row["id"] for row in snapshot["transfers"]], ["abc"])
        self.assertNotIn("test-token",json.dumps(snapshot))
        self.assertIn("error", self.call("shutdown"))
        self.offline("cancel")
        self.download_release.set()
        self.wait_for(lambda: not self.offline("list")["transfers"])
        self.assertFalse(self.offline("transfers")["transfers"])
        self.assertFalse(self.offline("list")["items"])
        self.offline("download")
        self.assertEqual(len(self.offline("list")["items"]), 1)
        self.crash_backend()
        config = Path(self.directory.name) / "config/finarchy/config.json"
        config.write_text(json.dumps(dict(server=self.address,userId="fedcba",userName="Other")))
        self.start_backend()
        self.assertFalse(self.offline("list")["items"])
        self.assertIn("error",self.call("offline", dict(action="play",itemId="abc")))

    def local_media(self, url, expected=200, **headers):
        parsed = urlsplit(url)
        self.assertEqual((parsed.scheme, parsed.hostname), ("http", "127.0.0.1"))
        self.assertNotIn("test-token", url)
        self.assertNotIn("api_key", url.lower())
        conn = http.client.HTTPConnection(parsed.hostname, parsed.port, timeout=5)
        try:
            conn.request("GET", parsed.path + ("?" + parsed.query if parsed.query else ""), headers=headers)
            response = conn.getresponse()
            self.assertEqual(response.status, expected)
            if expected == 206:
                self.assertEqual(response.getheader("Content-Range"), "bytes 2-4/7")
            return response.read()
        finally:
            conn.close()

    def test_performance_cache_scope_clear_and_image_tags(self):
        def image():
            return self.call("details", {"itemId":"abc"})["result"]["images"][0]
        first=image()
        self.assertIn("maxWidth=420",first)
        self.assertIn("tag=poster",first)
        self.assertEqual(self.local_media(first),self.logo_bytes)
        self.assertEqual(self.local_media(first),self.logo_bytes)
        self.assertEqual(self.call("artCache")["result"]["hits"],1)
        self.movie["ImageTags"]["Primary"]="new"
        self.assertEqual(self.local_media(image()),self.logo_bytes)
        self.assertEqual(sum("/Images/Primary?" in path for path in self.requests),2)
        self.assertEqual(self.call("artCache",{"clear":True})["result"]["entries"],0)
        self.local_media(first)
        self.assertEqual(sum("/Images/Primary?" in path for path in self.requests),3)
        self.call("logout")
        self.local_media(first,404)
        self.assertIn("error",self.call("artCache"))

    def test_performance_settings_disk_and_disable(self):
        self.prepare_stored_preferences()
        for change in (dict(artDisk=1025),dict(artMemory=-1),dict(libraryWorkers=0)):
            self.assertIn("error",self.native_settings_save(change))
        self.assertIn("result",self.native_settings_save(dict(artMemory=0,artQuality="High")))
        image=self.call("details",{"itemId":"abc"})["result"]["images"][0]
        self.assertIn("maxWidth=1280",image)
        self.local_media(image)
        self.local_media(image)
        stats=self.call("artCache")["result"]
        if stats["disk"]:
            self.assertEqual(stats["disk"],len(self.logo_bytes))
            self.assertEqual(stats["hits"],1)
        self.assertEqual(stats["memory"],0)
        self.assertIn("result",self.native_settings_save(dict(artCache=False)))
        self.local_media(image)
        self.assertEqual(self.call("artCache")["result"]["entries"],0)

    def test_performance_priority_refresh_skips_libraries(self):
        home=self.call("home",{"priorityOnly":True})["result"]
        self.assertTrue(home["continue"])
        self.assertIn("nextUp",home)
        self.assertFalse(any("/Latest" in p or "/Views" in p for p in self.requests))

    def test_relay_scopes_playback_and_artwork(self):
        image = self.call("details", {"itemId":"abc"})["result"]["images"][-1]
        self.assertEqual(self.local_media(image), self.logo_bytes)
        self.local_media(image.replace("/abc/", "/def/"),404)
        self.local_media(image,404,Host="other.invalid")
        self.local_media(image,404,Origin="https://other.invalid")
        play = self.call("play",{"itemId":"abc"})["result"]
        self.assertNotIn("test-token",json.dumps(play))
        url = play["url"]
        self.assertEqual(self.local_media(url,206,Range="bytes=2-4"),b"xtu")
        self.local_media(url,404,Range="bytes=1-2,4-5")
        self.local_media(url+"?other",404)
        self.redirect_media = True
        self.local_media(url,502)
        self.assertNotIn("/must-not-follow", self.requests)
        self.call("stop")
        self.local_media(url,404)
        self.call("logout")
        self.local_media(image,404)

    def test_relay_transcode_children_are_scoped_and_credential_free(self):
        self.policy.update(EnableVideoPlaybackTranscoding=True,EnableAudioPlaybackTranscoding=True)
        url=self.call("play",dict(itemId="abc",quality="480p",confirmed=True))["result"]["url"]
        child=self.local_media(url).decode().splitlines()[-1]
        self.assertEqual(self.local_media(url).decode().splitlines()[-1],child)
        segment=self.local_media(child).decode().splitlines()[2]
        self.assertEqual(self.local_media(segment),b"fixture")
        self.assertTrue(all("test-token" not in path for path in self.requests))
        for line in (b"https://example.invalid/main.m3u8",b"/Videos/def/main.m3u8",b'#EXT-X-KEY:METHOD=AES-128,URI="file:///tmp/no"'):
            self.playlist=b"#EXTM3U\n"+line+b"\n"
            self.local_media(url,502)
        self.call("stop")
        self.local_media(segment,404)

    @unittest.skipUnless(shutil.which("ffmpeg"),"requires FFmpeg")
    def test_relay_decodes_synthetic_media_through_ffmpeg(self):
        ffmpeg=["ffmpeg","-nostdin","-loglevel","error"]
        self.media_bytes=subprocess.check_output(ffmpeg+["-f","lavfi","-i","testsrc2=size=128x72:rate=10",
            "-t","4","-c:v","mpeg2video","-f","mpegts","pipe:1"],timeout=10)
        self.policy.update(EnableVideoPlaybackTranscoding=True,EnableAudioPlaybackTranscoding=True)
        for quality in ("direct","480p"):
            url=self.call("play",dict(itemId="abc",quality=quality,confirmed=True))["result"]["url"]
            frames=subprocess.check_output(ffmpeg+["-i",url,"-map","0:v","-f","framemd5","pipe:1"],timeout=15)
            self.assertEqual(sum(row.startswith(b"0,") for row in frames.splitlines()),40)
            self.call("stop")
            self.local_media(url,404)

    def test_transcoding_is_explicit_permission_checked_and_zero_origin(self):
        self.assertIn("error",self.call("play",{"itemId":"abc","quality":"720p"}))
        self.assertIn("error",self.call("play",{"itemId":"abc","quality":"720p","confirmed":True}))
        self.assertFalse(self.writes)
        self.policy.update(EnableVideoPlaybackTranscoding=True,EnableAudioPlaybackTranscoding=True)
        p=self.call("play",{"itemId":"abc","quality":"720p","confirmed":True,"startPaused":True,"startVolume":35})["result"]
        self.assertEqual((p["quality"],p["playMethod"],p["positionMs"],p["timelineOriginMs"],p["durationMs"]),("720p","Transcode",20000,0,100000))
        self.assertTrue(p["startPaused"]);self.assertEqual(p["startVolume"],35)
        self.local_media(p["url"])
        query=parse_qs(urlsplit(self.requests[-1]).query)
        self.assertEqual(query["StartTimeTicks"],["0"]);self.assertEqual(query["SubtitleStreamIndex"],["-1"])
        self.assertEqual(query["MaxHeight"],["720"]);self.assertEqual(query["PlaySessionId"],[p["playSessionId"]])
        info=[body for method,path,body in self.writes if path.endswith("/PlaybackInfo")][0]
        self.assertFalse(info["EnableDirectPlay"]);self.assertFalse(info["EnableDirectStream"]);self.assertEqual(info["StartTimeTicks"],0)
        self.assertIsNone(info["AudioStreamIndex"])
        self.assertIn('DeviceId="omarchy-finarchy"',self.transcode_auth)
        self.call("stop")
        self.wait_for(lambda:any(path=="/Sessions/Playing/Stopped" for _,path,_ in self.writes))
        reports=[(path,body) for _,path,body in self.writes if path.startswith("/Sessions/Playing")]
        self.assertEqual(len(reports),1);self.assertTrue(reports[0][1]["Failed"]);self.assertNotIn("PositionTicks",reports[0][1])
        self.assertEqual(self.movie["UserData"]["PlaybackPositionTicks"],200000000)
        version = tomllib.loads((Path(__file__).resolve().parents[1] / "Cargo.toml").read_text())["package"]["version"]
        self.assertIn(f'Version="{version}"', self.transcode_auth)

    def test_transcode_cleanup_runs_even_with_diagnostic_progress_optout(self):
        self.crash_backend();self.environment["FINARCHY_WATCH_PROGRESS"]="0";self.start_backend()
        self.policy.update(EnableVideoPlaybackTranscoding=True,EnableAudioPlaybackTranscoding=True)
        p=self.call("play",{"itemId":"abc","quality":"480p","confirmed":True})["result"]
        self.assertFalse(p["reportProgress"])
        self.call("stop")
        self.wait_for(lambda:bool(self.session_reports))
        self.assertEqual(len(self.session_reports),1);path,body=self.session_reports[0]
        self.assertEqual(path,"/Sessions/Playing/Stopped");self.assertTrue(body["Failed"]);self.assertNotIn("PositionTicks",body)
        self.assertEqual(self.movie["UserData"]["PlaybackPositionTicks"],200000000)

    def test_transcode_rejects_foreign_destinations_and_invalid_options(self):
        self.policy.update(EnableVideoPlaybackTranscoding=True,EnableAudioPlaybackTranscoding=True)
        for url in ["https://untrusted.example.invalid/Videos/abc/master.m3u8","//untrusted.example.invalid/Videos/abc/master.m3u8","/Videos/def/master.m3u8","/Users/abcdef/Items/abc","/Videos/abc/master.m3u8#fragment"]:
            self.transcoding_url=url;self.assertIn("error",self.call("play",{"itemId":"abc","quality":"1080p","confirmed":True}))
        for args in [{"quality":"automatic"},{"quality":"480p","confirmed":True,"audioIndex":65000},{"startPaused":"yes"},{"startVolume":101}]:
            self.assertIn("error",self.call("play",dict(itemId="abc",**args)))
        self.assertFalse(any("Sessions/Playing" in p for _,p,_ in self.writes))
        self.assertFalse(any("untrusted.example" in p for p in self.requests))

    def test_transcode_stop_waits_for_slow_ack_before_clearing_checkpoint(self):
        self.policy.update(EnableVideoPlaybackTranscoding=True,EnableAudioPlaybackTranscoding=True)
        self.stop_response_delay=2.6
        p=self.call("play",{"itemId":"abc","quality":"480p","confirmed":True})["result"]
        sample=dict(action="start",playSessionId=p["playSessionId"],positionMs=42000,durationMs=100000,paused=False,muted=True,volume=0,canSeek=True,subtitleIndex=-1)
        self.call("playback",sample)
        self.wait_for(lambda:any(path=="/Sessions/Playing" for path,_ in self.session_reports))
        self.call("stop",{**sample,"positionMs":45000})
        self.wait_for(lambda:any(path=="/Sessions/Playing/Stopped" for path,_ in self.session_reports))
        self.assertGreater(self.call("status")["result"]["playbackSync"]["pending"],0)
        self.wait_for(lambda:self.call("status")["result"]["playbackSync"]["pending"]==0,timeout=6)
        sync=self.call("status")["result"]["playbackSync"]
        self.assertEqual(sync["recovery"],0)
        self.assertEqual(self.movie["UserData"]["PlaybackPositionTicks"],450000000)

    def test_transcoded_audio_and_progress_keep_original_stream_indexes(self):
        self.policy.update(EnableVideoPlaybackTranscoding=True,EnableAudioPlaybackTranscoding=True)
        self.movie["MediaSources"][0].update(DefaultAudioStreamIndex=9)
        self.movie["MediaSources"][0]["MediaStreams"].extend([{"Type":"Audio","Index":4,"Language":"eng","Codec":"aac","Channels":2},{"Type":"Audio","Index":9,"Language":"ell","Codec":"dts","Channels":6}])
        p=self.call("play",{"itemId":"abc","quality":"480p","confirmed":True,"audioIndex":4})["result"]
        self.assertEqual(p["selectedAudioIndex"],4)
        self.local_media(p["url"])
        self.assertEqual(parse_qs(urlsplit(self.requests[-1]).query)["AudioStreamIndex"],["4"])
        sample=dict(action="start",playSessionId=p["playSessionId"],positionMs=42000,durationMs=100000,paused=False,muted=False,volume=35,canSeek=True,subtitleIndex=2,audioIndex=4)
        self.call("playback",sample)
        self.wait_for(lambda:any(path=="/Sessions/Playing" for _,path,_ in self.writes))
        body=[body for _,path,body in self.writes if path=="/Sessions/Playing"][0]
        self.assertEqual((body["PlayMethod"],body["AudioStreamIndex"],body["SubtitleStreamIndex"],body["PositionTicks"]),("Transcode",4,2,420000000))
        self.call("stop",{**sample,"positionMs":45000})
        self.wait_for(lambda:any(path=="/Sessions/Playing/Stopped" for _,path,_ in self.writes))
        self.assertEqual(self.movie["UserData"]["PlaybackPositionTicks"],450000000)
        self.wait_for(lambda:self.call("status")["result"]["playbackSync"]["pending"]==0)
        direct=self.call("play",{"itemId":"abc"})["result"];self.assertEqual(direct["playMethod"],"DirectPlay")
        self.local_media(direct["url"])
        self.assertIn("static=true", self.requests[-1])
        self.assertEqual(len([p for _,p,_ in self.writes if p.endswith("/PlaybackInfo")]),1)

    def series_fixture(self):
        self.item_overrides={"ddd":{"Id":"ddd","Type":"Series","IsFolder":True,"Name":"Synthetic TV show"}}
        self.movie.update(Type="Episode",SeriesId="ddd",SeasonId="bbb")
        self.series_resume=[];self.series_next=[];self.series_unwatched=[]

    def test_series_play_resumes_fresh_progress_without_resetting(self):
        self.series_fixture();self.series_resume=[json.loads(json.dumps(self.movie))]
        self.movie["UserData"]["PlaybackPositionTicks"]=250000000
        p=self.call("play",{"itemId":"ddd","fromStart":True})["result"]
        self.assertEqual((p["itemId"],p["type"],p["positionMs"]),("abc","Episode",25000))
        self.assertFalse(any("/Shows/NextUp" in path for path in self.requests))
        query=parse_qs(urlsplit(next(path for path in self.requests if "IsResumable" in path)).query)
        self.assertEqual(query["ParentId"],["ddd"]);self.assertEqual(query["SortBy"],["DatePlayed"]);self.assertEqual(query["SortOrder"],["Descending"])
        self.assertFalse(self.writes)

    def test_series_play_uses_next_up_then_new_show_unwatched_fallback(self):
        self.series_fixture();self.movie["UserData"]["PlaybackPositionTicks"]=0
        self.series_next=[self.movie]
        p=self.call("play",{"itemId":"ddd"})["result"];self.assertEqual(p["positionMs"],0)
        query=parse_qs(urlsplit(next(path for path in self.requests if "/Shows/NextUp" in path)).query)
        self.assertEqual(query["seriesId"],["ddd"]);self.assertEqual(query["enableRewatching"],["false"])
        self.call("stop");self.series_next=[];self.series_unwatched=[self.movie]
        self.assertEqual(self.call("play",{"itemId":"ddd"})["result"]["itemId"],"abc")
        query=parse_qs(urlsplit(next(path for path in self.requests if "SortBy=ParentIndexNumber" in path)).query)
        self.assertEqual(query["IsPlayed"],["false"]);self.assertEqual(query["IncludeItemTypes"],["Episode"])
        self.call("stop");self.series_unwatched=[]
        self.assertIn("error",self.call("play",{"itemId":"ddd"}));self.assertFalse(self.writes)

    def test_completed_series_poster_play_starts_first_episode_without_a_dialog(self):
        self.series_fixture();self.movie["UserData"].update(Played=True,PlaybackPositionTicks=self.movie["RunTimeTicks"])
        self.series_all=[self.movie]  # real all-watched shape: other three queries are empty
        played=self.call("play",{"itemId":"ddd"})["result"]
        self.assertEqual((played["itemId"],played["positionMs"],played["playMethod"]),("abc",0,"DirectPlay"))
        self.assertIn("url",played);self.assertIn("playSessionId",played);self.assertNotIn("rewatchRequired",played)
        self.assertFalse(self.writes);self.assertTrue(self.movie["UserData"]["Played"])
        self.assertFalse(any("PlaybackInfo" in path for path in self.requests))

    def test_series_continue_resumes_an_unfinished_rewatch_with_played_flag(self):
        self.series_fixture();self.movie["UserData"].update(Played=True,PlaybackPositionTicks=250000000)
        self.series_resume=[self.movie]
        p=self.call("play",{"itemId":"ddd"})["result"]
        self.assertEqual(p["positionMs"],25000);self.assertNotIn("rewatchRequired",p)
        query=parse_qs(urlsplit(next(path for path in self.requests if "IsResumable" in path)).query)
        self.assertNotIn("IsPlayed",query);self.assertFalse(self.writes)

    def test_series_first_episode_fallback_validates_availability_membership_and_permission(self):
        self.series_fixture();self.series_all=[]
        self.assertIn("error",self.call("play",{"itemId":"ddd"}))
        for rows in [[{**self.movie,"SeriesId":"eee"}],[{**self.movie,"IsVirtualItem":True}],[{**self.movie,"IsMissing":True}],[self.movie,self.movie]]:
            self.series_all=rows;self.assertIn("error",self.call("play",{"itemId":"ddd"}))
        self.series_all=[dict(self.movie)];self.movie["SeriesId"]="eee"
        self.assertIn("error",self.call("play",{"itemId":"ddd"}))
        self.movie["SeriesId"]="ddd";self.policy["EnableMediaPlayback"]=False
        self.assertIn("error",self.call("play",{"itemId":"ddd"}))
        self.assertFalse(self.writes)

    def test_series_play_rejects_invalid_or_changed_continuation(self):
        self.series_fixture()
        for changes in [{"SeriesId":"eee"},{"Type":"Movie"},{"IsMissing":True},{"IsVirtualItem":True},{"UserData":{"Played":True,"PlaybackPositionTicks":0}}]:
            self.series_resume=[{**self.movie,**changes}];self.assertIn("error",self.call("play",{"itemId":"ddd"}))
        self.series_resume=[self.movie,self.movie];self.assertIn("error",self.call("play",{"itemId":"ddd"}))
        self.series_resume=[json.loads(json.dumps(self.movie))];self.movie["SeriesId"]="eee"
        self.assertIn("error",self.call("play",{"itemId":"ddd"}))
        self.movie["SeriesId"]="ddd";self.movie["UserData"].update(Played=True,PlaybackPositionTicks=0)
        self.assertIn("error",self.call("play",{"itemId":"ddd"}))
        self.movie["UserData"].update(Played=False,PlaybackPositionTicks=self.movie["RunTimeTicks"])
        self.assertIn("error",self.call("play",{"itemId":"ddd"}))  # never silently restart an ended episode
        self.policy["EnableMediaPlayback"]=False;self.assertIn("error",self.call("play",{"itemId":"ddd"}));self.assertFalse(self.writes)

    def test_season_play_starts_first_episode_from_zero_and_prefers_own_art(self):
        season={"Id":"bbb","Type":"Season","IsFolder":True,"Name":"Season 1","SeriesId":"ddd","SeriesPrimaryImageTag":"series-poster"}
        self.item_overrides={"bbb":season}
        self.movie.update(Type="Episode",SeriesId="ddd",SeasonId="bbb")
        self.movie["UserData"].update(Played=True)
        self.episode_sequence=[self.movie]
        response=self.call("details",{"itemId":"bbb"});self.assertNotIn("error",response)
        details=response["result"]
        self.assertIn("/bbb/Images/Primary?",details["images"][0]);self.assertIn("/ddd/Images/Primary?",details["images"][1])
        p=self.call("play",{"itemId":"bbb","fromStart":False,"title":"Season 1"})["result"]
        self.assertEqual((p["itemId"],p["type"],p["positionMs"]),("abc","Episode",0))
        query=parse_qs(urlsplit(next(path for path in self.requests if "/Shows/" in path)).query)
        self.assertEqual(query["seasonId"],["bbb"]);self.assertEqual(query["limit"],["1"]);self.assertEqual(query["sortBy"],["IndexNumber"])
        self.assertNotIn("isPlayed",query);self.assertFalse(self.writes)
        self.call("stop")
        self.episode_sequence=[];self.assertIn("error",self.call("play",{"itemId":"bbb"}))
        for row in [{**self.movie,"SeasonId":"ccc"},{**self.movie,"SeriesId":"eee"},{**self.movie,"IsMissing":True},{**self.movie,"IsVirtualItem":True}]:
            self.episode_sequence=[row];self.assertIn("error",self.call("play",{"itemId":"bbb"}))
        self.episode_sequence=[self.movie,self.movie];self.assertIn("error",self.call("play",{"itemId":"bbb"}))
        self.episode_sequence=[dict(self.movie)];self.movie["SeasonId"]="ccc"
        self.assertIn("error",self.call("play",{"itemId":"bbb"}))  # changed between lookup and fresh playback fetch
        self.movie["SeasonId"]="bbb"
        self.policy["EnableMediaPlayback"]=False;self.assertIn("error",self.call("play",{"itemId":"bbb"}))
        self.assertFalse(self.writes)

    def test_next_episode_is_bounded_validated_and_read_only(self):
        self.movie.update(Type="Episode",SeriesId="ddd")
        episode={**self.movie,"Id":"def","Name":"Next episode","UserData":{},"SeriesPrimaryImageTag":"series-poster"}
        self.episode_sequence=[self.movie,episode]
        next_item=self.call("nextup",{"itemId":"abc"})["result"]["next"]
        self.assertEqual(next_item["id"],"def")
        self.assertIn("/ddd/Images/Primary?",next_item["images"][0]);self.assertIn("tag=series-poster",next_item["images"][0])
        self.assertFalse(self.writes)
        self.episode_sequence=[self.movie];self.assertIsNone(self.call("nextup",{"itemId":"abc"})["result"]["next"])
        for rows in [[episode,self.movie],[self.movie,{**episode,"SeriesId":"eee"}],[self.movie,episode,episode]]:
            self.episode_sequence=rows;self.assertIn("error",self.call("nextup",{"itemId":"abc"}))
        self.policy["EnableMediaPlayback"]=False;self.assertIn("error",self.call("nextup",{"itemId":"abc"}))
    def test_episode_neighbors_follow_the_active_episode_across_seasons(self):
        self.movie.update(Type="Episode", SeriesId="ddd", ParentIndexNumber=1, IndexNumber=12)
        previous = {**self.movie, "Id": "bbb", "IndexNumber": 11}
        following = {**self.movie, "Id": "ccc", "ParentIndexNumber": 2, "IndexNumber": 1}
        self.episode_sequence = [previous, self.movie, following]
        current = self.call("play", {"itemId": "abc"})["result"]
        params = {"playSessionId": current["playSessionId"]}
        result = self.call("episodeNeighbors", params)["result"]
        self.assertEqual(result["previous"]["episodeCode"], "S01E11")
        self.assertEqual(result["next"]["episodeCode"], "S02E01")
        query = next(path for path in self.requests if "adjacentTo=" in path)
        self.assertEqual(urlsplit(query).path, "/Shows/ddd/Episodes")
        self.assertEqual(parse_qs(urlsplit(query).query), {
            "userId": ["abcdef"], "adjacentTo": ["abc"], "limit": ["3"],
            "isMissing": ["false"], "enableUserData": ["true"],
        })
        for rows, missing in [([self.movie, following], "previous"), ([previous, self.movie], "next")]:
            self.episode_sequence = rows
            self.assertIsNone(self.call("episodeNeighbors", params)["result"][missing])
        for rows in ([self.movie, self.movie], [previous, following],
                     [self.movie, {**following, "SeriesId": "eee"}],
                     [self.movie, {**following, "IsVirtualItem": True}]):
            self.episode_sequence = rows
            self.assertIn("error", self.call("episodeNeighbors", params))
        self.assertIn("error", self.call("episodeNeighbors", {"playSessionId": "stale"}))
        self.assertIn("error", self.call("play", {"itemId": "abc", "expectedSeriesId": "eee"}))
        self.call("stop")
        self.assertIn("error", self.call("episodeNeighbors", params))
        self.movie["Type"] = "Movie"
        movie = self.call("play", {"itemId": "abc"})["result"]
        self.assertIn("error", self.call("episodeNeighbors", {"playSessionId": movie["playSessionId"]}))
        self.assertEqual(self.session_reports, [])

    def test_audio_track_labels_mapping_and_session_reports(self):
        streams=self.movie["MediaSources"][0]["MediaStreams"]
        streams.extend([{"Type":"Audio","Index":4,"Codec":"aac","Language":"eng","Channels":6},{"Type":"Audio","Index":7,"IsExternal":True},{"Type":"Audio","Index":9,"DisplayTitle":"<b>Greek</b>","Language":"ell","Codec":"aac","Channels":2}])
        play=self.call("play",{"itemId":"abc"})["result"]
        self.assertEqual([t["nativeIndex"] for t in play["audioTracks"]],[0,-1,1]);self.assertEqual(play["audioTracks"][2]["label"],"<b>Greek</b>")
        sample={"playSessionId":play["playSessionId"],"positionMs":20000,"durationMs":100000,"paused":False,"muted":False,"volume":80,"canSeek":True,"subtitleIndex":-1,"audioIndex":9}
        self.call("playback",{**sample,"action":"start"});time.sleep(.25)
        self.assertTrue(any(body.get("AudioStreamIndex")==9 for _,body in self.session_reports))
        self.assertIn("error",self.call("playback",{**sample,"action":"progress","audioIndex":65536}))
    def test_segments_only_return_valid_markers_for_the_active_session(self):
        intro = {"ItemId": "abc", "Type": "Intro", "StartTicks": 0, "EndTicks": 10_000_000}
        self.markers = [
            intro,
            {**intro, "Type": "Recap", "StartTicks": 20_000_000, "EndTicks": 30_000_000},
            {**intro, "Type": "Outro", "StartTicks": 850_000_000, "EndTicks": 1_000_000_000},
            {**intro, "Type": "Preview"},
            {**intro, "ItemId": "def"},
            {**intro, "StartTicks": -1},
            {**intro, "StartTicks": 10_000_000},
            {**intro, "EndTicks": 1_000_000_001},
        ]
        session = self.call("play", {"itemId": "abc"})["result"]["playSessionId"]
        self.assertIn("error", self.call("playbackSegments", {"playSessionId": "stale"}))
        self.assertNotIn("/MediaSegments/abc", self.requests)
        params = {"playSessionId": session}
        self.assertEqual(self.call("playbackSegments", params)["result"]["markers"], [
            {"type": "Intro", "startMs": 0, "endMs": 1000},
            {"type": "Recap", "startMs": 2000, "endMs": 3000},
            {"type": "Outro", "startMs": 85000, "endMs": 100000},
        ])
        self.markers = []
        self.assertEqual(self.call("playbackSegments", params)["result"]["markers"], [])
        self.call("stop")
        self.assertIn("error", self.call("playbackSegments", params))

    def test_play_rechecks_current_account_and_media_permission(self):
        self.policy["EnableMediaPlayback"]=False
        self.assertIn("error",self.call("play",{"itemId":"abc"}))
        self.assertFalse(self.session_reports)
    def test_resume_uses_fresh_server_position_and_does_not_report_unplayed_media(self):
        self.movie["UserData"]["PlaybackPositionTicks"]=650000000
        p=self.call("play",{"itemId":"abc","positionTicks":200000000})["result"]
        self.assertEqual(p["positionMs"],65000)
        self.assertEqual(len(p["playSessionId"]),32)
        self.call("stop")
        p=self.call("play",{"itemId":"abc","fromStart":True})["result"]
        self.assertEqual(p["positionMs"],0)
        self.call("stop")
        time.sleep(.15)
        self.assertEqual(self.session_reports,[])
        self.assertEqual(self.movie["UserData"]["PlaybackPositionTicks"],650000000)

    def test_default_playback_saves_each_stop_and_resumes_latest_position(self):
        self.movie["UserData"]["PlaybackPositionTicks"]=200000000
        for expected, stopped in [(20000,35432),(35432,48765),(48765,26543)]:
            p=self.call("play",{"itemId":"abc"})["result"]
            self.assertTrue(p["reportProgress"])
            self.assertEqual(p["positionMs"],expected)
            session=p["playSessionId"]
            self.call("playback",{**self.sample(session,expected),"action":"start"})
            self.call("stop",self.sample(session,stopped))
            self.wait_for(lambda:self.call("status")["result"]["playbackSync"]["pending"]==0)
            self.assertEqual(self.movie["UserData"]["PlaybackPositionTicks"],stopped*10000)
        self.assertEqual(self.call("play",{"itemId":"abc"})["result"]["positionMs"],26543)
        self.call("stop")

    def test_reporting_can_be_explicitly_disabled_for_diagnostics(self):
        self.crash_backend()
        self.environment["FINARCHY_WATCH_PROGRESS"]="0"
        self.start_backend()
        self.assertFalse(self.call("play",{"itemId":"abc"})["result"]["reportProgress"])
        self.call("stop")
        self.assertEqual(self.session_reports,[])

    def test_playback_rate_keeps_media_time_and_rejects_bad_values(self):
        session=self.call("play",{"itemId":"abc"})["result"]["playSessionId"]
        for rate in [0,0.49,2.1,"1.25",None,True]:
            self.assertIn("error",self.call("playback",{**self.sample(session,playbackRate=rate),"action":"start"}))
        self.assertFalse(self.session_reports)
        self.call("playback",{**self.sample(session,playbackRate=1.5),"action":"start"})
        self.wait_for(lambda:len(self.session_reports)>=1)
        self.assertEqual(self.session_reports[0][1]["PlaybackRate"],1.5)
        self.call("playback",{**self.sample(session,21000,playbackRate=0.75),"action":"progress"})
        self.wait_for(lambda:any(path.endswith("/Progress") for path,_ in self.session_reports))
        body=self.session_reports[-1][1]
        self.assertEqual((body["PlaybackRate"],body["PositionTicks"]),(0.75,210000000))
        self.call("stop",self.sample(session,13000))
        self.wait_for(lambda:any(path.endswith("/Stopped") for path,_ in self.session_reports))
        self.assertEqual(self.session_reports[-1][1]["PositionTicks"],130000000)

    def test_playback_reports_start_pause_seek_and_exact_final_position(self):
        p=self.call("play",{"itemId":"abc"})["result"];session=p["playSessionId"]
        self.call("playback",{**self.sample(session),"action":"start"})
        self.wait_for(lambda:len(self.session_reports)>=1)
        self.assertEqual(self.session_reports[0][0],"/Sessions/Playing")
        self.call("playback",{**self.sample(session,45678,paused=True,subtitleIndex=2),"action":"progress"})
        self.wait_for(lambda:any(path.endswith("/Progress") and body["PositionTicks"]==456780000 for path,body in self.session_reports))
        paused=[body for path,body in self.session_reports if path.endswith("/Progress")][-1]
        self.assertTrue(paused["IsPaused"]);self.assertEqual(paused["SubtitleStreamIndex"],2)
        self.call("stop",self.sample(session,12345,paused=True))  # deliberate backward seek
        self.wait_for(lambda:any(path.endswith("/Stopped") for path,_ in self.session_reports))
        final=self.session_reports[-1][1]
        self.assertEqual(final["PositionTicks"],123450000)
        self.assertEqual(final["MediaSourceId"],"abc");self.assertEqual(final["PlaySessionId"],session)
        self.assertEqual(self.movie["UserData"]["PlaybackPositionTicks"],123450000)
        self.assertEqual(self.call("play",{"itemId":"abc"})["result"]["positionMs"],12345)
        self.call("stop")

    def test_completed_playback_uses_jellyfin_completion_rules(self):
        session=self.call("play",{"itemId":"abc"})["result"]["playSessionId"]
        self.call("playback",{**self.sample(session),"action":"start"})
        self.call("stop",{**self.sample(session,0),"ended":True})  # Qt may reset position before EndOfMedia
        self.wait_for(lambda:any(path.endswith("/Stopped") for path,_ in self.session_reports))
        self.assertEqual(self.session_reports[-1][1]["PositionTicks"],1000000000)
        self.assertTrue(self.movie["UserData"]["Played"])
        self.assertEqual(self.movie["UserData"]["PlaybackPositionTicks"],0)
        self.assertFalse(any("/PlayedItems/" in path for _,path,_ in self.writes))

    def test_playback_rejects_stale_sessions_and_bad_samples(self):
        session=self.call("play",{"itemId":"abc"})["result"]["playSessionId"]
        self.assertIn("error",self.call("playback",{**self.sample(session),"action":"progress"}))
        for sample in [self.sample("old-session"),self.sample(session,-1),self.sample(session,volume=101),self.sample(session,paused="true")]:
            self.assertIn("error",self.call("playback",{**sample,"action":"start"}))
        self.assertEqual(self.session_reports,[])
        self.call("playback",{**self.sample(session),"action":"start"})
        self.assertIn("error",self.call("stop",self.sample("old-session")))
        self.assertIsNotNone(self.call("status")["result"]["playing"])
        self.call("stop",{**self.sample(session,31000),"failed":True})
        self.wait_for(lambda:any(path.endswith("/Stopped") for path,_ in self.session_reports))
        self.assertTrue(self.session_reports[-1][1]["Failed"])
        self.assertEqual(self.movie["UserData"]["PlaybackPositionTicks"],310000000)

    def test_offline_progress_retries_latest_checkpoint_without_storing_tokens(self):
        self.session_failures=100
        session=self.call("play",{"itemId":"abc"})["result"]["playSessionId"]
        self.call("playback",{**self.sample(session),"action":"start"})
        self.wait_for(lambda:len(self.session_reports)>0)
        self.call("playback",{**self.sample(session,40000),"action":"checkpoint"})
        self.call("stop",self.sample(session,42321))
        files=list((Path(self.directory.name)/"data/finarchy").glob("playback-*.json"))
        self.assertEqual(len(files),1)
        text=files[0].read_text();self.assertNotIn("test-token",text);self.assertNotIn("Authorization",text)
        self.assertEqual(files[0].stat().st_mode&0o777,0o600)
        self.wait_for(lambda:self.call("status")["result"]["playbackSync"]["recovery"]==1,timeout=6)
        self.session_failures=0
        self.call("playback",{"action":"retry","confirmed":True})
        self.wait_for(lambda:any(path.endswith("/Stopped") for path,_ in self.session_reports),timeout=6)
        self.assertEqual(self.movie["UserData"]["PlaybackPositionTicks"],423210000)
        self.wait_for(lambda:not files[0].exists())

    def test_recovered_progress_waits_for_explicit_retry(self):
        self.session_failures=100
        session=self.call("play",{"itemId":"abc"})["result"]["playSessionId"]
        self.call("playback",{**self.sample(session,54321),"action":"start"})
        self.wait_for(lambda:len(self.session_reports)>0)
        self.crash_backend();count=len(self.session_reports);self.start_backend()
        status=self.call("status")["result"]
        self.assertEqual(status["playbackSync"]["recovery"],1)
        time.sleep(.2);self.assertEqual(len(self.session_reports),count)
        self.assertIn("error",self.call("playback",{"action":"retry"}))
        self.session_failures=0
        self.call("playback",{"action":"retry","confirmed":True})
        self.wait_for(lambda:any(path.endswith("/Stopped") for path,_ in self.session_reports))
        self.assertEqual(self.movie["UserData"]["PlaybackPositionTicks"],543210000)

    def test_recovery_discard_never_overwrites_another_device(self):
        self.session_failures=100
        session=self.call("play",{"itemId":"abc"})["result"]["playSessionId"]
        self.call("playback",{**self.sample(session,40000),"action":"start"})
        self.wait_for(lambda:len(self.session_reports)>0)
        self.crash_backend();count=len(self.session_reports)
        self.movie["UserData"]["PlaybackPositionTicks"]=700000000
        self.start_backend();self.call("status")
        self.call("playback",{"action":"discard","confirmed":True})
        self.assertEqual(self.movie["UserData"]["PlaybackPositionTicks"],700000000)
        self.assertEqual(len(self.session_reports),count)
        self.assertEqual(self.call("status")["result"]["playbackSync"]["recovery"],0)

    def test_periodic_checkpoints_are_coalesced_and_reported(self):
        session=self.call("play",{"itemId":"abc"})["result"]["playSessionId"]
        self.call("playback",{**self.sample(session),"action":"start"})
        self.wait_for(lambda:len(self.session_reports)>0)
        time.sleep(.15)
        for position in [21000,22000,23000,24000,25000]:
            self.call("playback",{**self.sample(session,position),"action":"checkpoint"})
        time.sleep(.15)
        self.assertFalse(any(path.endswith("/Progress") for path,_ in self.session_reports))
        self.wait_for(lambda:any(path.endswith("/Progress") for path,_ in self.session_reports),timeout=6)
        progress=[body for path,body in self.session_reports if path.endswith("/Progress")]
        self.assertEqual(len(progress),1);self.assertEqual(progress[0]["PositionTicks"],250000000)
        self.call("stop",self.sample(session,25000))

    def test_logout_flushes_final_progress_before_clearing_credentials(self):
        session=self.call("play",{"itemId":"abc"})["result"]["playSessionId"]
        self.call("playback",{**self.sample(session),"action":"start"})
        self.call("playback",{**self.sample(session,33333),"action":"checkpoint"})
        self.assertFalse(self.call("logout")["result"]["configured"])
        self.assertEqual(self.movie["UserData"]["PlaybackPositionTicks"],333330000)
        self.assertTrue(any(path.endswith("/Stopped") for path,_ in self.session_reports))

    def test_slow_subtitles_do_not_block_playback_reports(self):
        session=self.call("play",{"itemId":"abc"})["result"]["playSessionId"]
        self.subtitle_delay=1.5
        self.process.stdin.write(json.dumps({"id":"slow-subtitle","method":"subtitle","params":{"itemId":"abc","index":2}})+"\n");self.process.stdin.flush()
        self.wait_for(lambda:any("/Subtitles/" in p for p in self.requests))
        started=time.monotonic()
        self.call("playback",{**self.sample(session),"action":"start"})
        self.call("stop",self.sample(session,32000))
        self.wait_for(lambda:any(path.endswith("/Stopped") for path,_ in self.session_reports),timeout=1)
        self.assertLess(time.monotonic()-started,1)
        while json.loads(self.process.stdout.readline()).get("id")!="slow-subtitle":pass

    def test_cancel_slow_server_switch_is_immediate_and_can_select_again(self):
        self.profile_user["Id"]="abcdef"
        remote=self.remote_address()
        self.call("server",{"action":"save","local":self.address,"remote":remote})
        self.remote_delay=1.2
        count=len(self.public_tokens)
        self.process.stdin.write(json.dumps({"id":"slow-switch","method":"server","params":{"action":"switch","kind":"remote","operation":"slow"}})+"\n");self.process.stdin.flush()
        self.wait_for(lambda:len(self.public_tokens)>count)
        started=time.monotonic()
        cancelled=self.call("server",{"action":"cancel","operation":"slow"})
        self.assertLess(time.monotonic()-started,.5)
        self.assertEqual(cancelled["result"]["server"],self.address)
        self.assertEqual(self.call("server",{"action":"switch","kind":"local"})["result"]["server"],self.address)
        late=self.wait_response("slow-switch")
        self.assertIn("cancelled",late["error"]["message"])
        self.assertNotIn(urlsplit(remote).netloc,self.me_hosts)
        self.assertEqual(self.call("status")["result"]["server"],self.address)
        config=json.loads((Path(self.directory.name)/"config/finarchy/config.json").read_text())
        self.assertEqual(config["server"],self.address)

    def test_cancel_prepared_server_never_commits(self):
        self.profile_user["Id"]="abcdef"
        remote=self.remote_address()
        self.call("server",{"action":"save","local":self.address,"remote":remote})
        prepared=self.call("server",{"action":"switch","kind":"remote","operation":"prepared"})
        self.assertTrue(prepared["result"]["prepared"])
        self.call("server",{"action":"cancel","operation":"prepared"})
        self.assertIn("error",self.call("server",{"action":"commit","operation":"prepared"}))
        self.assertEqual(self.call("status")["result"]["server"],self.address)

    def test_cancel_crossing_commit_reply_restores_previous_route(self):
        self.profile_user["Id"]="abcdef"
        remote=self.remote_address()
        self.call("server",{"action":"save","local":self.address,"remote":remote})
        self.call("server",{"action":"switch","kind":"remote","operation":"race"})
        committed=self.call("server",{"action":"commit","operation":"race"})
        self.assertEqual(committed["result"]["server"],remote)
        self.assertEqual(self.call("server",{"action":"cancel","operation":"race"})["result"]["server"],self.address)
        config=json.loads((Path(self.directory.name)/"config/finarchy/config.json").read_text())
        self.assertEqual(config["server"],self.address)

    def test_stale_cancel_cannot_change_a_new_server_selection(self):
        self.profile_user["Id"]="abcdef"
        remote=self.remote_address()
        self.call("server",{"action":"save","local":self.address,"remote":remote})
        self.call("server",{"action":"switch","kind":"local","operation":"old"})
        self.call("server",{"action":"switch","kind":"remote","operation":"new"})
        self.call("server",{"action":"cancel","operation":"old"})
        self.assertEqual(self.call("server",{"action":"commit","operation":"new"})["result"]["server"],remote)
        self.assertEqual(self.call("server",{"action":"cancel","operation":"old"})["result"]["server"],remote)

    def test_server_aliases_switch_without_signing_out(self):
        self.profile_user["Id"]="abcdef"
        remote=self.remote_address()
        result=self.call("server",{"action":"save","local":self.address,"remote":remote})["result"]
        self.assertEqual(result["remote"],remote)
        switched=self.call("server",{"action":"switch","kind":"remote"})["result"]
        self.assertEqual(switched["server"],remote);self.assertTrue(switched["configured"])
        self.assertEqual(self.call("server",{"action":"switch","kind":"local"})["result"]["server"],self.address)
        self.assertTrue(all(token is None for token in self.public_tokens))
        self.assertEqual((Path(self.directory.name)/"data/finarchy/token").read_text(),"test-token")
        self.assertEqual(self.writes,[])

    def test_server_alias_mismatch_never_receives_authentication(self):
        remote=self.remote_address()
        self.call("server",{"action":"save","local":self.address,"remote":remote})
        self.remote_public_id="badbad"
        self.assertIn("different Jellyfin",self.call("server",{"action":"switch","kind":"remote"})["error"]["message"])
        self.assertNotIn("/Users/Me",self.requests)
        self.assertEqual(self.call("status")["result"]["server"],self.address)
        self.assertTrue(all(token is None for token in self.public_tokens))

    def test_server_switch_keeps_active_route_when_destination_is_unavailable(self):
        self.call("server",{"action":"save","local":self.address,"remote":"http://127.0.0.1:1"})
        self.assertIn("error",self.call("server",{"action":"switch","kind":"remote"}))
        self.assertEqual(self.call("status")["result"]["server"],self.address)
        for bad in ["file:///tmp/server","http://name:password@example.invalid","http://example.invalid/?api_key=secret"]:
            self.assertIn("error",self.call("server",{"action":"save","local":self.address,"remote":bad}))

    def test_server_switch_does_not_require_the_previous_route(self):
        self.profile_user["Id"]="abcdef"
        remote=self.remote_address()
        self.call("server",{"action":"save","local":self.address,"remote":remote})
        self.process.stdin.close();self.process.wait(timeout=4);self.process.stdout.close()
        path=Path(self.directory.name)/"config/finarchy/config.json"
        config=json.loads(path.read_text());config["server"]="http://127.0.0.1:1";path.write_text(json.dumps(config))
        self.start_backend()
        self.assertEqual(self.call("server",{"action":"switch","kind":"remote"})["result"]["server"],remote)
        self.assertEqual(self.writes,[])

    def test_account_links_and_permissions(self):
        account = self.call("account")["result"]
        self.assertEqual(account["userName"], self.account_name)
        self.assertTrue(account["administrator"])
        self.assertEqual(account["urls"]["profile"], self.address + "/web/#/userprofile")
        self.assertEqual(account["urls"]["settings"], self.address + "/web/#/mypreferencesmenu")
        self.assertEqual(account["urls"]["dashboard"], self.address + "/web/#/dashboard")
        self.assertNotIn("test-token", json.dumps(account))
        self.policy["IsAdministrator"] = False
        regular = self.call("account")["result"]
        self.assertFalse(regular["administrator"])
        self.assertNotIn("dashboard", regular["urls"])
        self.policy["IsAdministrator"] = "true"
        self.assertFalse(self.call("account")["result"]["administrator"])
        self.policy["IsDisabled"] = True
        self.assertIn("disabled", self.call("account")["error"]["message"])
        self.assertEqual(self.writes, [])
        self.call("logout")
        self.assertIn("Not signed in", self.call("account")["error"]["message"])

    def library_detail(self):
        return self.call("libraries",{"action":"get","libraryId":self.library_id})["result"]

    def library_args(self,action):
        detail=self.library_detail()
        return {"action":action,"confirmed":True,"libraryId":self.library_id,"expected":detail["expected"]}

    def test_library_images_resolve_verified_uuid_and_enforce_admin_snapshot(self):
        self.item_overrides={self.library_id:{"Id":self.library_id,"Type":"UserView","Name":"Synthetic library","IsFolder":True}}
        detail=self.library_detail()
        self.assertNotIn("test-token",json.dumps(detail))
        cover=self.call("libraries",{"action":"cover","libraryId":self.library_id})["result"]["image"]
        self.assertEqual(base64.b64decode(cover.split(",",1)[1]),self.logo_bytes)
        self.assertNotIn("test-token",cover)
        args=self.library_args("images.get")
        args.pop("confirmed")
        images=self.call("libraries",args)["result"]["images"]
        self.assertEqual(images[0]["type"],"Primary")
        self.assertIn(f"/Items/{self.library_id}/Images/",images[0]["url"])
        before=len(self.writes)
        delete={**args,"action":"images.delete","imageType":"Primary","index":0}
        self.assertIn("Confirm",self.call("libraries",delete)["error"]["message"])
        self.assertEqual(len(self.writes),before)
        stale={**delete,"confirmed":True,"expected":{**args["expected"],"name":"Stale"}}
        self.assertIn("Reload",self.call("libraries",stale)["error"]["message"])
        self.policy["IsAdministrator"]=False
        self.assertIn("administrator",self.call("libraries",{**delete,"confirmed":True})["error"]["message"])

    def test_library_image_upload_targets_library_not_supplied_item(self):
        self.item_overrides={self.library_id:{"Id":self.library_id,"Type":"UserView","Name":"Synthetic library","IsFolder":True}}
        path=Path(self.directory.name)/"library.png"
        path.write_bytes(self.logo_bytes)
        args={**self.library_args("images.upload"),"itemId":"abc","imageType":"Primary","path":str(path)}
        self.assertIn("result",self.call("libraries",args))
        self.assertEqual(self.writes[-1][1],f"/Items/{self.library_id}/Images/Primary")

    def test_player_choices_follow_episode_and_series(self):
        self.movie.update(Type="Episode", SeriesId="ddd")
        tracks = self.movie["MediaSources"][0]["MediaStreams"]
        tracks.extend([dict(Type="Audio",Index=4,Language="eng"),dict(Type="Audio",Index=9,Language="ell")])
        self.item_overrides={"def":dict(self.movie, Id="def")}
        def play(item):
            return self.call("play",{"itemId":item})["result"]
        sid=play("abc")["playSessionId"]
        def save(key,value):
            return self.call("rememberPlayerChoice",dict(playSessionId=sid,key=key,value=value))
        for key,value in [("audio",55),("size",49),("delayMs",-5001),("skipIntro",1)]:
            self.assertIn("error",save(key,value))
        for key,value in [("audio",9),("size",33),("delayMs",-400),("skipIntro",True)]:
            self.assertIn("result",save(key,value))
        self.call("stop")
        self.crash_backend()
        self.start_backend()
        other=play("def")
        self.assertIn("error",save("size",19))
        self.assertEqual(other["playerChoices"],dict(size=None,delayMs=0,skipIntro=True,skipCredits=False))
        self.assertEqual(other["defaultAudioIndex"],4)
        self.call("stop")
        tracks[-1]["Index"]=12
        restored=play("abc")
        self.assertEqual(restored["defaultAudioIndex"],12)
        self.assertEqual(restored["playerChoices"],dict(size=33,delayMs=-400,skipIntro=True,skipCredits=False))
        self.call("stop")

    def test_auto_quality_requires_consent_and_obeys_limit(self):
        self.policy.update(EnableVideoPlaybackTranscoding=True,EnableAudioPlaybackTranscoding=True,RemoteClientBitrateLimit=4000000)
        self.movie["MediaSources"][0]["Bitrate"]=16000000
        params=dict(itemId="abc",quality="auto")
        self.assertIn("error",self.call("play",params))
        self.assertFalse(getattr(self,"probed",False))
        result=self.call("play",dict(params,confirmed=True))["result"]
        self.assertTrue(result["autoQuality"])
        self.assertTrue(self.probed)
        self.assertIn(result["quality"],["480p","720p"])
        self.assertLessEqual(result["diagnostics"]["targetBps"],4000000)
        self.call("stop")

    def test_volume_is_per_title_and_survives_restart(self):
        self.item_overrides={"def":dict(self.movie, Id="def", Type="Episode")}
        def play(item, **extra):
            return self.call("play", {"itemId":item, **extra})["result"]
        def save(session, level):
            return self.call("rememberVolume", {"playSessionId":session, "volume":level})
        movie = play("abc")
        self.assertIsNone(movie["startVolume"])
        session = movie["playSessionId"]
        for invalid in [-1, 101, "35"]:
            self.assertIn("error", save(session, invalid))
        self.assertIn("result", save(session, 17))
        self.call("stop")
        self.crash_backend()
        self.start_backend()
        episode = play("def")
        self.assertIsNone(episode["startVolume"])
        self.assertIn("error", save(session, 91))
        self.assertIn("result", save(episode["playSessionId"], 0))
        self.call("stop")
        self.assertEqual(play("abc")["startVolume"], 17)
        self.call("stop")
        self.assertEqual(play("def", startVolume=17, inheritVolume=True)["startVolume"], 0)
        self.call("stop")
        self.assertEqual(play("abc", startVolume=42)["startVolume"], 42)
        self.call("stop")
        self.assertEqual(play("abc", fromStart=True)["startVolume"], 17)
        self.call("stop")

    def test_manual_subtitle_survives_home_restart_and_rescan(self):
        source = self.movie["MediaSources"][0]
        source["DefaultSubtitleStreamIndex"] = 3
        greek = source["MediaStreams"][1]
        greek["Language"] = "ell"
        def resume(expected):
            play = self.call("play", {"itemId":"abc"})["result"]
            self.assertEqual(play["selectedSubtitle"], expected)
            return play["playSessionId"]
        session = resume(3)
        params = {"itemId":"abc", "playSessionId":session, "index":2}
        self.assertIn("result", self.call("rememberSubtitle", params))
        self.call("stop")
        self.crash_backend()
        self.start_backend()
        resume(2)
        self.assertIn("error", self.call("rememberSubtitle", dict(params,index=-1)))
        self.call("stop")
        greek["Index"] = 8
        source["MediaStreams"].append(dict(greek, Index=2, Language="eng", DisplayTitle="English"))
        detail = self.call("details", {"itemId":"abc"})["result"]
        self.assertEqual(detail["selectedSubtitle"], 8)
        resume(8)
        self.call("stop")
        source["MediaStreams"].remove(greek)
        resume(3)
        self.call("stop")
        self.assertIn("result", self.call("rememberSubtitle", {"itemId":"abc","index":-1}))
        resume(-1)
        self.call("stop")

    def test_details_choice_beats_priority_only_for_selected_movie(self):
        self.prepare_stored_preferences()
        source = self.movie["MediaSources"][0]
        source["MediaStreams"][1]["Language"] = "gre"
        source["MediaStreams"][2]["Language"] = "eng"
        self.native_settings_save({"autoSubtitles":True, "subtitleLanguages":"eng, ell"})
        detail = self.call("details", {"itemId":"abc"})["result"]
        self.assertEqual(detail["selectedSubtitle"], 3)
        self.assertIn("result", self.call("rememberSubtitle", {
            "itemId":"abc", "index":2, "track":detail["subtitles"][0]}))
        self.item_overrides={"def":dict(self.movie, Id="def")}
        self.assertEqual(self.call("details", {"itemId":"def"})["result"]["selectedSubtitle"], 3)
        self.assertEqual(self.call("play", {"itemId":"abc"})["result"]["selectedSubtitle"], 2)
        self.call("stop")

    def test_remembered_subtitle_is_restored_in_details_and_home_play(self):
        self.movie["MediaSources"][0]["DefaultSubtitleStreamIndex"]=2
        detail=self.call("details",{"itemId":"abc"})["result"]
        self.assertEqual(detail["selectedSubtitle"],2)
        self.assertFalse(self.writes)
        play=self.call("play",{"itemId":"abc"})["result"]
        self.assertEqual(play["selectedSubtitle"],2)
        self.call("stop")

    def test_spotlight_chooses_art_caches_geometry_and_rechecks_tags(self):
        image = Path(__file__).with_name("spotlight-stripes.jpg").read_bytes()
        self.spotlight = [b"not an image", image, b"x" * 262145]
        self.movie["BackdropImageTags"] = ["broken", "stripes", "large", "ignored"]
        self.movie["ImageTags"]["Logo"] = "logo"
        def read():
            return self.call("details", {"itemId":"abc", "spotlight":True})["result"]
        result = read()
        self.assertEqual(result["backdrop"], "data:image/jpeg;base64," + base64.b64encode(image).decode())
        self.assertEqual(result["logo"], "data:image/png;base64," + base64.b64encode(self.logo_bytes).decode())
        self.assertNotIn("test-token", json.dumps(result))
        self.assertGreater(result["frame"]["left"], 0.6)
        self.assertNotIn("streams", result)
        self.assertNotIn("children", result)
        previews = [url for url in self.requests if "/Backdrop/" in url and "maxWidth=384" in url]
        self.assertEqual(len(previews), 3)
        self.assertTrue(all("maxWidth=384" in url and "api_key" not in url for url in previews))
        cache = (Path(self.environment["XDG_DATA_HOME"]) / "finarchy/spotlight-v1.json").read_text()
        for secret in ("test-token", "stripes", "http:", "Movie"):
            self.assertNotIn(secret, cache)
        self.assertEqual(read()["frame"], result["frame"])
        self.assertEqual(self.requests.count(previews[1]), 1)
        self.spotlight[1] = b"invalid"
        self.movie["ImageTags"]["Thumb"] = "thumbnail"
        self.thumb = image
        thumb = read()
        self.assertNotIn("frame", thumb)
        self.assertEqual(thumb["backdrop"], result["backdrop"])
        self.thumb = b"x" * (2 * 1024 * 1024 + 1)
        self.movie["BackdropImageTags"][1] = "changed"
        self.movie["ImageTags"]["Logo"] = "bad&api_key=bad"
        fallback = read()
        self.assertNotIn("frame", fallback)
        self.assertIsNone(fallback["logo"])
        self.assertIsNone(fallback["backdrop"])
        self.assertTrue(all("api_key" not in url and "test-token" not in url for url in self.requests))
        self.assertEqual(fallback["overview"], self.movie["Overview"])
        self.assertFalse(self.writes)

    def test_spotlight_rejects_redirects_and_malformed_logos(self):
        self.spotlight = []
        self.movie.update(BackdropImageTags=[], ImageTags={"Logo":"logo", "Thumb":"thumb"})
        self.redirect_art = True
        params = dict(itemId="abc", spotlight=True)
        result = self.call("details", params)["result"]
        self.assertIsNone(result["backdrop"])
        self.assertIsNone(result["logo"])
        self.assertNotIn("/must-not-follow-spotlight", self.requests)
        self.redirect_art = False
        self.logo_bytes = b"<svg></svg>"
        self.thumb = b"not a jpeg"
        result = self.call("details", params)["result"]
        self.assertIsNone(result["backdrop"])
        self.assertIsNone(result["logo"])
        self.assertNotIn("test-token", json.dumps(result))

    def test_home_pages_follow_library_dates_and_raw_server_offsets(self):
        self.row_catalog = [
            {"Id": format(n, "032x"), "Type": "Series" if n % 2 else "Movie", "Name": f"Title {n}"}
            for n in range(129)
        ]
        self.row_catalog[14]["Type"] = "TvChannel"
        start, ids = 0, []
        for expected in [48, 96, 129]:
            page = self.call("homePage", {"row": "recent", "parentId": "aaa", "start": start})["result"]
            query = parse_qs(urlsplit(self.requests[-1]).query)
            self.assertEqual(query["ParentId"], ["aaa"])
            self.assertEqual(query["Recursive"], ["true"])
            self.assertEqual(query["SortBy"], ["DateCreated,SortName"])
            self.assertEqual(query["SortOrder"], ["Descending"])
            self.assertEqual(query["StartIndex"], [str(start)])
            self.assertEqual(page["nextStart"], expected)
            self.assertEqual(page["hasMore"], expected < len(self.row_catalog))
            ids.extend(item["id"] for item in page["items"])
            start = page["nextStart"]
        self.assertEqual(ids, [item["Id"] for item in self.row_catalog if item["Type"] != "TvChannel"])
        self.assertFalse(self.writes)

    def test_home_paging_validates_scope_and_uses_curated_endpoints(self):
        before = len(self.requests)
        for patch in ({"row": "invalid"}, {"start": -1}, {"parentId": "aaa&unsafe=1"}, {"start": "12"}):
            self.assertIn("error", self.call("homePage", {"row": "recent", "parentId": "aaa", "start": 0, **patch}))
        self.assertEqual(len(self.requests), before)
        for row, path, key in [("continue", "/Users/abcdef/Items/Resume", "StartIndex"),
                               ("nextUp", "/Shows/NextUp", "startIndex")]:
            self.assertIn("result", self.call("homePage", {"row": row, "start": 72}))
            request = urlsplit(self.requests[-1])
            self.assertEqual(request.path, path)
            self.assertEqual(parse_qs(request.query)[key], ["72"])
        self.row_catalog = [
            {"Id": "abc", "Type": "Movie", "UserData": {"IsFavorite": False, "Played": False}},
            {"Id": "def", "Type": "Series", "UserData": {"IsFavorite": True, "Played": True}},
        ]
        for row, expected in [("favorites", "def"), ("unwatched", "abc")]:
            page = self.call("homePage", {"row": row, "start": 0})["result"]
            self.assertEqual([item["id"] for item in page["items"]], [expected])
        self.assertFalse(self.writes)

    def test_viewing_insights_scoped_read_and_summary(self):
        def date(days):
            return time.strftime("%Y-%m-%dT%H:%M:%SZ",time.gmtime(time.time()-86400*days))
        def item(key,age,**kwargs):
            row=dict(Id=key,Name="Sample",Type="Movie",Genres=["Drama","drama"],
                     Path="/private/movie",Overview="sensitive",RunTimeTicks=36000000000,
                     UserData=dict(Played=True,LastPlayedDate=date(age),IsFavorite=True))
            row.update(kwargs)
            return row
        self.home_discovery={"watched":[item("abc",1),item("A-BC",10),
            item("def",9,Type="Episode",SeriesName="Show",SeriesId="ffe",Genres=["Drama","Comedy"]),
            item("eef",41,RunTimeTicks=None),item("aaa",-3),item("bbb",92),
            item("ddd",2,IsMissing=True),item("invalid/id",1),item("ccc",1,Type="Series"),
            item("eee",1,UserData=dict(Played=False,LastPlayedDate=date(1))),
            item("fff",1,UserData=dict(Played=True,LastPlayedDate="bad"))]}
        self.policy["IsAdministrator"]=False
        result=self.call("viewingInsights")["result"]
        week,month,quarter=result["periods"]
        self.assertEqual((week["movies"],week["episodes"],week["runtimeMinutes"]),(1,0,60))
        self.assertEqual((month["activeDays"],month["episodes"],month["favorites"]),(2,1,2))
        self.assertEqual(month["genres"][0],dict(name="Drama",count=2))
        self.assertEqual(month["series"],[dict(name="Show",count=1)])
        self.assertEqual(month["recent"][1]["title"],"Show · Sample")
        self.assertEqual((sum(quarter["activity"]),quarter["unknownRuntime"],quarter["runtimeMinutes"]),(3,1,120))
        for value in ["sensitive","/private","LastPlayedDate","test-token","PlaybackPositionTicks","SeriesId","http://"]:
            self.assertNotIn(value,json.dumps(result))
        queries=[parse_qs(urlsplit(path).query) for path in self.requests if path.startswith("/Users/abcdef/Items?")]
        self.assertEqual(len(queries),1)
        self.assertEqual(queries[0]["Limit"],["250"])
        self.assertEqual(queries[0]["EnableImages"],["false"])
        self.assertFalse(self.writes)

    def test_viewing_insights_rejects_spoofing_and_revoked_access(self):
        self.home_discovery={"watched":[]}
        self.assertIn("error",self.call("viewingInsights",{"userId":"abc"}))
        self.policy["EnableMediaPlayback"]=False
        self.assertIn("error",self.call("viewingInsights"))
        self.policy.update(EnableMediaPlayback=True,IsDisabled=True)
        self.assertIn("error",self.call("viewingInsights"))
        self.assertFalse(any("IsPlayed=" in path for path in self.requests))
        self.assertFalse(self.writes)

    def test_viewing_insights_bounds_and_empty_history(self):
        self.home_discovery={"watched":"malformed"}
        self.assertIn("error",self.call("viewingInsights"))
        self.home_discovery["watched"]=[]
        self.assertEqual(self.call("viewingInsights")["result"]["periods"][0]["recent"],[])
        date=time.strftime("%Y-%m-%dT%H:%M:%SZ",time.gmtime(time.time()-86400))
        self.home_discovery["watched"]=[dict(Id=f"{i:04x}",Name="a"*200,Type="Movie",Genres=[str(i)],
            UserData=dict(Played=True,LastPlayedDate=date)) for i in range(260)]
        result=self.call("viewingInsights")["result"]
        p=result["periods"][0]
        self.assertTrue(result["limited"])
        self.assertEqual((p["movies"],len(p["recent"]),len(p["genres"])),(250,12,5))
        self.assertEqual(len(p["recent"][0]["title"]),140)
        self.assertFalse(self.writes)

    def test_desktop_settings_are_private_and_opt_in(self):
        keys=("desktopMedia","keepAwake","privateBar")
        settings=self.call("profile",{"action":"get"})["result"]["clientSettings"]
        for key in keys:
            self.assertIs(settings[key],False)
            self.assertIn("error",self.native_settings_save({key:1}))
        saved=self.native_settings_save(dict.fromkeys(keys,True))["result"]["clientSettings"]
        self.assertTrue(all(saved[k] for k in keys))
        self.assertFalse(self.writes)

    def test_tonight_private_ranking(self):
        # A three-digit hex ID can occur by chance in signed artwork URLs.
        actor=dict(Id="eed0123456789abcdef0123456789abc",Name="Jo",Type="Actor")
        seed=dict(Id="aaa",Type="Movie",Name="Private watched title",Genres=["Comedy"],People=[actor],UserData=dict(Played=True))
        pick=dict(seed,Id="bbb",Name="Pick",UserData=dict(Played=False),RunTimeTicks=54000000001,CommunityRating=6)
        other=dict(pick,Id="ccc",Name="Other",Genres=["Drama"],People=[],CommunityRating=9)
        self.home_discovery=dict(watched=[seed],unwatched=[other,pick,seed,dict(pick,Id="B-BB"),
            dict(pick,Id="ddd",UserData=dict(Played=False,PlaybackPositionTicks=10)),
            dict(pick,Id="abc",PremiereDate="2099-01-01T00:00:00Z"),dict(pick,Id="def",IsMissing=True)])
        plain=self.call("tonight",{"personalize":False})["result"]
        self.assertEqual([x["id"] for x in plain["items"]],["ccc","bbb"])
        self.assertFalse(any("IsPlayed=true" in path for path in self.requests))
        result=self.call("tonight",{"personalize":True})["result"]
        first=result["items"][0]
        self.assertEqual((first["id"],first["matchActor"],first["matchGenre"],first["minutes"]),("bbb","Jo","Comedy",91))
        for secret in ["Private watched title",actor["Id"],"LastPlayedDate","test-token"]:
            self.assertNotIn(secret,json.dumps(result))
        self.assertFalse(self.writes)

    def test_tonight_history_failure_keeps_sample(self):
        self.home_discovery=dict(unwatched=[dict(Id="abc",Type="Movie",Name="X",UserData=dict(Played=False))],
                                 watched="malformed")
        result=self.call("tonight",{"personalize":True})["result"]
        self.assertTrue(result["historyFailed"])
        self.assertFalse(result["hasHistory"])
        self.assertEqual(result["items"][0]["id"],"abc")
        self.home_discovery["unwatched"]="malformed"
        self.assertIn("error",self.call("tonight",{"personalize":True}))
        self.assertFalse(self.writes)

    def test_tonight_permissions_and_limits(self):
        self.home_discovery=dict(unwatched=[dict(Id=f"{i:04x}",Type="Movie",Name="X",UserData=dict(Played=False)) for i in range(60)])
        for params in [{},{"personalize":1},{"personalize":True,"userId":"abc"}]:
            self.assertIn("error",self.call("tonight",params))
        result=self.call("tonight",{"personalize":True})["result"]
        self.assertEqual(len(result["items"]),48)
        self.assertFalse(result["hasHistory"])
        self.assertFalse(self.call("profile",{"action":"get"})["result"]["clientSettings"]["personalizeTonight"])
        self.assertTrue(self.native_settings_save({"personalizeTonight":True})["result"]["clientSettings"]["personalizeTonight"])
        self.policy["EnableMediaPlayback"]=False
        self.requests.clear()
        self.assertIn("error",self.call("tonight",{"personalize":True}))
        self.assertFalse(any("IsPlayed=" in path for path in self.requests))
        self.assertFalse(self.writes)

    def test_home_smart_dates_and_priority(self):
        def date(days):
            return time.strftime("%Y-%m-%dT%H:%M:%SZ",time.gmtime(time.time()-86400*days))
        def movie(id,days,pos=0):
            return {**self.movie,"Id":id,"PremiereDate":date(days),"RunTimeTicks":10000,
                    "UserData":{"Played":True,"LastPlayedDate":date(days),"PlaybackPositionTicks":pos}}
        self.resume_rows=[movie("aaa",1),movie("bbb",12,50),movie("ccc",2,80)]
        self.home_nextup_items=[{**movie(id,days),"Type":"Episode","SeriesId":id+"1","UserData":{"Played":False}}
                                for id,days in [("abc",5),("def",50),("bbb",-1)]]
        home=self.call("home",{"priorityOnly":True})["result"]
        self.assertEqual([x["id"] for x in home["continue"]],["ccc","bbb","aaa"])
        self.assertEqual([x["newEpisode"] for x in home["nextUp"]],[True,False,False])
        rows=[movie("abc",200),movie("def",30),movie("aaa",-1),movie("bbb",181,50),movie("def",30),
              {**movie("ccc",1),"PremiereDate":"bad","UserData":{"Played":True}}]
        self.home_discovery={"released":rows,"rediscover":rows}
        result=self.call("recommendations")["result"]
        self.assertEqual([i["id"] for i in result["released"]],["def"])
        self.assertEqual([i["id"] for i in result["rediscover"]],["abc"])
        self.assertNotIn("LastPlayedDate",json.dumps(result))
        self.assertFalse(self.writes)

    def test_home_smart_seeds_and_layout(self):
        def movie(i,played=False):
            return {**self.movie,"Id":f"{i:03x}","Name":str(i),"UserData":{"Played":played}}
        self.home_discovery={"watched":[movie(1,True),movie(1,True),movie(2,True)],
            "001":[movie(i) for i in range(10,32)],"002":[movie(10),movie(42)]}
        rows=self.call("recommendations")["result"]
        self.assertEqual([x["name"] for x in rows["recommended"][:2]],["16","42"])
        self.home_discovery["001"]=[]
        self.assertEqual(self.call("recommendations")["result"]["becauseTitle"],"2")
        order="released libraries continue nextUp recommended because favorites unwatched recent rediscover newEpisodes".split()
        settings=self.native_settings_save({"homeOrder":order,"smartSpotlight":False})["result"]["clientSettings"]
        self.assertEqual(settings["homeOrder"],order)
        self.assertFalse(settings["smartSpotlight"])
        self.assertIn("error",self.native_settings_save({"homeOrder":order[:-1]+["released"]}))
        self.assertFalse(self.writes)

    def test_home_discovery_is_account_scoped_unwatched_and_deduplicated(self):
        def movie(number,played=False,favorite=False):
            return {**self.movie,"Id":format(number,"032x"),"Name":f"Movie {number}","UserData":{"Played":played,"IsFavorite":favorite}}
        seed=movie(10,True)
        self.home_discovery={"watched":[seed],"favorites":[movie(20,False,True),movie(21)],
            "unwatched":[movie(30),movie(31,True)],
            seed["Id"]:[seed,movie(40,True)]+[movie(i) for i in range(41,52)]+[movie(41)]}
        result=self.call("recommendations")["result"]
        self.assertEqual([i["id"] for i in result["favorites"]],[format(20,"032x")])
        self.assertEqual([i["id"] for i in result["unwatched"]],[format(30,"032x")])
        self.assertEqual(result["becauseTitle"],seed["Name"])
        because=[i["id"] for i in result["because"]];recommended=[i["id"] for i in result["recommended"]]
        self.assertEqual(len(because),6)
        self.assertEqual(len(because+recommended),len(set(because+recommended)))
        self.assertNotIn(seed["Id"],because+recommended)
        self.assertNotIn(format(40,"032x"),because+recommended)
        similar=[p for p in self.requests if "/Similar?" in p]
        self.assertTrue(similar and all("UserId=abcdef" in p for p in similar))
        self.assertFalse(self.writes)

    def test_home_discovery_empty_history_and_disabled_rows_are_honest(self):
        self.home_discovery={}
        result=self.call("recommendations")["result"]
        self.assertEqual(result["because"],[]);self.assertEqual(result["recommended"],[])
        self.assertIn("Watch",result["recommendationNote"])
        self.assertFalse(any("/Similar" in p for p in self.requests))
        self.native_settings_save({"showFavorites":False,"showUnwatched":False,"showRecommended":False,"showBecause":False,"showReleased":False,"showRediscover":False})
        self.requests.clear()
        self.assertEqual(self.call("recommendations")["result"]["favorites"],[])
        self.assertFalse(self.requests)
        self.assertFalse(self.writes)

    def test_home_discovery_optional_failure_preserves_other_rows(self):
        self.home_discovery={"watched":[{**self.movie,"UserData":{"Played":True}}],"unwatched":[self.movie]}
        self.similar_failure=True
        result=self.call("recommendations")["result"]
        self.assertIn("recommended",result["errors"])
        self.assertEqual(result["unwatched"][0]["id"],"abc")
        self.assertFalse(self.writes)

    def test_local_subtitle_priority_across_details_and_playback(self):
        self.prepare_stored_preferences()
        source = self.movie["MediaSources"][0]
        source["DefaultSubtitleStreamIndex"] = 2
        tracks = source["MediaStreams"]
        tracks[1]["Language"] = "en-US"
        tracks[2]["Language"] = "gre"
        tracks.append(dict(Type="Subtitle", Index=7, Language="ell", IsExternal=True, Codec="pgssub"))
        def check(index):
            self.assertEqual(self.call("details", {"itemId":"abc"})["result"]["selectedSubtitle"], index)
            self.assertEqual(self.call("play", {"itemId":"abc"})["result"]["selectedSubtitle"], index)
            self.call("stop")
        check(2)
        self.native_settings_save({"autoSubtitles":True})
        check(3)
        tracks.append(dict(Type="Subtitle", Index=9, Language="EL", IsExternal=True, Codec="srt"))
        check(9)
        for index in (-1, 3):
            self.assertEqual(self.call("play", {"itemId":"abc","subtitleIndex":index})["result"]["selectedSubtitle"], index)
            self.call("stop")
        self.native_settings_save({"externalFirst":False})
        check(3)
        self.native_settings_save({"subtitleLanguages":"eng, ell"})
        check(2)
        self.native_settings_save({"subtitleLanguages":"fra"})
        check(-1)
        for invalid in ("", "eng,", "Greek", "el, 4"):
            self.assertIn("error", self.native_settings_save({"subtitleLanguages":invalid}))
        self.native_settings_save({"autoSubtitles":False})
        check(2)

    def test_explicit_subtitle_off_overrides_remembered_track(self):
        self.movie["MediaSources"][0]["DefaultSubtitleStreamIndex"]=2
        play=self.call("play",{"itemId":"abc","subtitleIndex":-1})["result"]
        self.assertEqual(play["selectedSubtitle"],-1)
        self.call("stop")
        play=self.call("play",{"itemId":"abc","subtitleIndex":3})["result"]
        self.assertEqual(play["selectedSubtitle"],3)
        self.call("stop")

    def test_removed_or_absent_remembered_subtitle_falls_back_to_off(self):
        for index in (999,-1,None):
            self.movie["MediaSources"][0]["DefaultSubtitleStreamIndex"]=index
            self.assertEqual(self.call("details",{"itemId":"abc"})["result"]["selectedSubtitle"],-1)
            play=self.call("play",{"itemId":"abc"})["result"]
            self.assertEqual(play["selectedSubtitle"],-1)
            self.call("stop")
        self.assertIn("error",self.call("play",{"itemId":"abc","subtitleIndex":999}))

    def test_admin_libraries_read_only_and_allowlisted(self):
        self.managed_libraries[0]["Name"]="<b>Synthetic & library</b>"
        listing=self.call("libraries")["result"]
        self.assertEqual(len(listing["libraries"]),1)
        detail=self.library_detail()
        self.assertEqual(detail["library"]["name"],"<b>Synthetic & library</b>")
        self.assertEqual(detail["library"]["paths"],["/mock/media"])
        self.assertNotIn("private-network",json.dumps(detail))
        self.assertNotIn("TypeOptions",json.dumps(detail))
        self.assertNotIn("test-token",json.dumps(detail))
        self.assertEqual(self.writes,[])

    def test_admin_libraries_permission_confirmation_and_target_guards(self):
        for action in ["create","name.save","options.save","path.add","path.remove","scan","remove"]:
            self.assertIn("Confirm",self.call("libraries",{"action":action})["error"]["message"])
        for value in [False,"true",None]:
            self.policy["IsAdministrator"]=value
            self.assertIn("administrator",self.call("libraries")["error"]["message"])
        self.policy.update(IsAdministrator=True,IsDisabled=True)
        self.assertIn("administrator",self.call("libraries")["error"]["message"])
        self.policy["IsDisabled"]=False
        self.assertIn("UUID",self.call("libraries",{"action":"get","libraryId":"../private"})["error"]["message"])
        self.assertIn("no longer exists",self.call("libraries",{"action":"get","libraryId":"c"*32})["error"]["message"])
        self.assertEqual(self.writes,[])

    def test_admin_libraries_missing_server_identity_fails_closed(self):
        # Pending rows are readable but never acquire a guessed mutation identity.
        good_id = "e" * 32
        self.managed_libraries.append({**self.managed_libraries[0], "ItemId":good_id, "Name":"Still available"})
        for value in ["", None, "missing-key"]:
            if value == "missing-key": self.managed_libraries[0].pop("ItemId", None)
            else: self.managed_libraries[0]["ItemId"] = value
            rows = self.call("libraries")["result"]["libraries"]
            self.assertEqual(rows[0]["id"], "")
            self.assertTrue(rows[0]["identityPending"])
            self.assertEqual(rows[1]["id"], good_id)
            self.assertFalse(rows[1]["identityPending"])
            self.assertEqual(self.call("libraries",{"action":"get","libraryId":good_id})["result"]["library"]["id"], good_id)
            for action in ["get","name.save","options.save","path.add","path.remove","remove","scan"]:
                for target in [self.library_id, ""]:
                    result = self.call("libraries",{"action":action,"confirmed":True,"libraryId":target,"name":"Must not write","confirmName":self.managed_libraries[0]["Name"],"expected":{}})
                    self.assertIn("error", result)
        self.assertEqual(self.writes, [])
        self.managed_libraries[0]["ItemId"] = self.library_id
        self.assertFalse(self.call("libraries",{"action":"get","libraryId":self.library_id})["result"]["library"]["identityPending"])

    def test_admin_libraries_malformed_identity_not_pending(self):
        for bad in ["not-a-guid", " ", 12, False, {}, []]:
            self.managed_libraries[0]["ItemId"] = bad
            self.assertIn("invalid library identifiers", self.call("libraries")["error"]["message"])
        self.assertEqual(self.writes, [])

    def test_admin_libraries_create_and_query_encoding(self):
        args={"action":"create","confirmed":True,"name":"Ταινίες & Shows","collectionType":"movies","paths":["/mock/Movies & TV","/mock/Ταινίες"]}
        self.assertTrue(self.call("libraries",args)["result"]["ok"])
        method,url,body=self.writes[-1];query=parse_qs(urlsplit(url).query)
        self.assertEqual(method,"POST")
        self.assertEqual(query["name"],[args["name"]])
        self.assertEqual(query["paths"],args["paths"])
        self.assertEqual(query["refreshLibrary"],["false"])
        self.assertEqual(body,{})
        self.assertIn("already exists",self.call("libraries",args)["error"]["message"])
        self.assertEqual(len(self.writes),1)

    def test_admin_libraries_reject_unsafe_create_values(self):
        base={"action":"create","confirmed":True,"name":"New synthetic library","collectionType":"movies","paths":["/mock/new"]}
        for patch in [{"name":" ../bad"},{"collectionType":"unknown"},{"paths":[]},{"paths":["/mock/new","/mock/new"]},{"paths":["../private"]},{"paths":["/"]},{"paths":["http://host/media"]},{"paths":["/mock/../private"]}]:
            self.assertIn("error",self.call("libraries",{**base,**patch}))
        self.assertEqual(self.writes,[])

    def test_admin_libraries_rename_paths_and_stale_snapshot(self):
        args=self.library_args("name.save")
        self.assertTrue(self.call("libraries",{**args,"name":"Renamed & synthetic"})["result"]["ok"])
        query=parse_qs(urlsplit(self.writes[-1][1]).query)
        self.assertEqual(query["name"],["Synthetic library"])
        self.assertEqual(query["newName"],["Renamed & synthetic"])
        self.assertIn("changed on Jellyfin",self.call("libraries",{**args,"name":"Other name"})["error"]["message"])
        args=self.library_args("path.add")
        self.assertTrue(self.call("libraries",{**args,"path":"/mock/other & media"})["result"]["ok"])
        self.assertEqual(self.writes[-1][2],{"Name":"Renamed & synthetic","Path":"/mock/other & media"})
        args=self.library_args("path.remove")
        self.assertTrue(self.call("libraries",{**args,"path":"/mock/other & media"})["result"]["ok"])
        query=parse_qs(urlsplit(self.writes[-1][1]).query)
        self.assertEqual(query["path"],["/mock/other & media"])
        self.assertEqual(query["refreshLibrary"],["false"])
        self.assertEqual(self.managed_libraries[0]["Locations"],["/mock/media"])

    def test_admin_libraries_options_fresh_merge_and_conflicts(self):
        args=self.library_args("options.save");detail=self.library_detail()
        args.update(expectedOptions=detail["options"],changes={"EnableRealtimeMonitor":True,"SubtitleDownloadLanguages":["ell","eng"]})
        self.assertTrue(self.call("libraries",args)["result"]["ok"])
        body=self.writes[-1][2]
        self.assertEqual(body["Id"],self.library_id)
        self.assertEqual(body["LibraryOptions"]["FutureField"],7)
        self.assertEqual(body["LibraryOptions"]["PathInfos"][0]["NetworkPath"],"private-network")
        self.assertEqual(body["LibraryOptions"]["TypeOptions"][0]["MetadataFetchers"],["Synthetic provider"])
        args["changes"]={"EnableRealtimeMonitor":False}
        self.assertIn("changed on Jellyfin",self.call("libraries",args)["error"]["message"])
        for changes in [{"PathInfos":[]},{"EnableRealtimeMonitor":"true"},{"AutomaticRefreshIntervalDays":-1},{"SubtitleDownloadLanguages":["http://host"]},{"AllowEmbeddedSubtitles":"unknown"}]:
            self.assertIn("error",self.call("libraries",{**args,"changes":changes}))
        self.assertEqual(len(self.writes),1)

    def test_admin_libraries_targeted_scan_and_typed_removal(self):
        args=self.library_args("scan")
        result=self.call("libraries",args)["result"]
        self.assertIn("not proof",result["message"])
        method,url,_=self.writes[-1];parsed=urlsplit(url);query=parse_qs(parsed.query)
        self.assertEqual(parsed.path,f"/Items/{self.library_id}/Refresh")
        self.assertEqual(query["replaceAllMetadata"],["false"])
        self.assertEqual(query["replaceAllImages"],["false"])
        args=self.library_args("remove")
        self.assertIn("Type the exact",self.call("libraries",{**args,"confirmName":"wrong"})["error"]["message"])
        self.assertTrue(self.call("libraries",{**args,"confirmName":"Synthetic library"})["result"]["ok"])
        self.assertEqual(self.managed_libraries,[])
        self.assertEqual(urlsplit(self.writes[-1][1]).path,"/Library/VirtualFolders")
        self.assertEqual(len(self.writes),2)
        self.assertNotIn("/Library/Refresh",[urlsplit(w[1]).path for w in self.writes])

    def test_admin_libraries_redirect_limits_and_fresh_admin(self):
        args=self.library_args("scan")
        self.library_revoke=True
        self.assertIn("administrator",self.call("libraries",args)["error"]["message"])
        self.library_revoke=False;self.policy["IsAdministrator"]=True
        self.library_status=302
        self.assertIn("error",self.call("libraries"))
        self.assertNotIn("/must-not-follow-libraries",self.requests)
        self.library_status=200
        self.managed_libraries[0]["Name"]="x"*(2*1024*1024+1)
        self.assertIn("too large",self.call("libraries")["error"]["message"])
        self.managed_libraries[0]["Name"]="Synthetic library"
        self.managed_libraries*=501
        self.assertIn("More than 500",self.call("libraries")["error"]["message"])
        self.assertEqual(self.writes,[])

    def prepare_admin_users(self):
        self.crash_backend()
        path=Path(self.directory.name)/"config/finarchy/config.json"
        config=json.loads(path.read_text())
        config["userId"]=self.admin_id
        path.write_text(json.dumps(config))
        self.start_backend()
        self.profile_user["Id"]=self.admin_id
        self.admin_users[self.admin_id]={**self.profile_user,"Name":self.account_name,"Policy":self.policy}

    def test_admin_users_browse_and_privacy(self):
        self.prepare_admin_users()
        listing=self.call("users",{"action":"list"})["result"]
        self.assertEqual(len(listing["users"]),2)
        detail=self.call("users",{"action":"get","userId":self.other_id})["result"]
        self.assertFalse(detail["own"])
        self.assertEqual(detail["libraries"][0]["id"],"d"*32)
        self.assertFalse(next(f for f in detail["policyFields"] if f["key"]=="IsDisabled")["locked"])
        self.assertNotIn("private-",json.dumps(detail))
        self.assertNotIn("PasswordHash",json.dumps(listing))
        self.assertNotIn("FutureField",json.dumps(detail))
        self.assertEqual(self.writes,[])

    def test_admin_users_avatar_summary_and_bounded_read(self):
        self.prepare_admin_users()
        self.admin_users[self.other_id]["PrimaryImageTag"]="synthetic-avatar"
        listing=self.call("users")["result"]["users"]
        self.assertEqual(next(u for u in listing if u["id"]==self.other_id)["imageTag"],"synthetic-avatar")
        result=self.call("users",{"action":"avatar","userId":self.other_id,"imageTag":"synthetic-avatar"})["result"]
        self.assertEqual(result["image"],"data:image/png;base64,"+base64.b64encode(self.avatar_bytes).decode())
        self.assertNotIn("test-token",json.dumps(result))
        self.assertEqual(self.writes,[])

    def test_admin_users_avatar_original_is_bounded_and_resized_by_client(self):
        self.prepare_admin_users()
        self.admin_users[self.other_id]["PrimaryImageTag"]="full-size-avatar"
        def chunk(kind,data):return struct.pack(">I",len(data))+kind+data+struct.pack(">I",zlib.crc32(kind+data))
        self.avatar_bytes=b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",struct.pack(">IIBBBBB",1024,1024,8,0,0,0,0))+chunk(b"IDAT",zlib.compress((b"\0"+b"\x80"*1024)*1024))+chunk(b"IEND",b"")
        result=self.call("users",{"action":"avatar","userId":self.other_id,"imageTag":"full-size-avatar"})["result"]
        self.assertEqual(base64.b64decode(result["image"].split(",",1)[1]),self.avatar_bytes)
        self.assertEqual(self.writes,[])

    def test_admin_users_avatar_missing_and_stale(self):
        self.prepare_admin_users()
        args={"action":"avatar","userId":self.other_id,"imageTag":""}
        self.assertEqual(self.call("users",args)["result"]["image"],"")
        args["imageTag"]="stale-avatar"
        self.assertIn("changed",self.call("users",args)["error"]["message"])
        self.assertFalse(any(p.startswith("/UserImage?") for p in self.requests))
        self.admin_users[self.other_id]["PrimaryImageTag"]="current-avatar"
        args["imageTag"]="current-avatar";self.avatar_status=404
        self.assertEqual(self.call("users",args)["result"]["image"],"")
        self.assertEqual(self.writes,[])

    def test_admin_users_avatar_redirect_and_validation(self):
        self.prepare_admin_users()
        self.admin_users[self.other_id]["PrimaryImageTag"]="synthetic-avatar"
        args={"action":"avatar","userId":self.other_id,"imageTag":"synthetic-avatar"}
        self.avatar_status=302
        self.assertIn("error",self.call("users",args))
        self.assertNotIn("/must-not-follow-avatar",self.requests)
        self.avatar_status=200
        for invalid in (b"not an image",self.logo_bytes+b"x"*(1024*1024),self.logo_bytes[:16]+(10000).to_bytes(4,"big")+self.logo_bytes[20:]):
            self.avatar_bytes=invalid
            self.assertIn("error",self.call("users",args))
        self.assertEqual(self.writes,[])

    def test_admin_users_avatar_authorization_and_bad_tags(self):
        self.prepare_admin_users()
        self.admin_users[self.other_id]["PrimaryImageTag"]="https://invalid.example/?private-token"
        listing=self.call("users")["result"]["users"]
        self.assertEqual(next(u for u in listing if u["id"]==self.other_id)["imageTag"],"")
        self.admin_users[self.other_id]["PrimaryImageTag"]="synthetic-avatar"
        args={"action":"avatar","userId":self.other_id,"imageTag":"synthetic-avatar"}
        self.policy["IsAdministrator"]=False
        self.assertIn("administrator",self.call("users",args)["error"]["message"])
        self.assertFalse(any(p.startswith("/UserImage?") for p in self.requests))
        self.policy["IsAdministrator"]=True;self.avatar_revoke=True
        self.assertIn("administrator",self.call("users",args)["error"]["message"])
        self.assertEqual(self.writes,[])

    def test_admin_users_permissions_confirmation_and_target_validation(self):
        self.prepare_admin_users()
        for action in ["create","name.save","policy.save","password.set","password.remove","delete"]:
            self.assertIn("Confirm",self.call("users",{"action":action,"userId":self.other_id})["error"]["message"])
        for user_id in ["../Me","bad",self.other_id+"?admin=true"]:
            self.assertIn("UUID",self.call("users",{"action":"get","userId":user_id})["error"]["message"])
        self.policy["IsAdministrator"]=False
        self.assertIn("administrator",self.call("users")["error"]["message"])
        self.policy.update(IsAdministrator=True,IsDisabled=True)
        self.assertIn("administrator",self.call("users",{"action":"delete","confirmed":True,"userId":self.other_id})["error"]["message"])
        self.assertEqual(self.writes,[])

    def test_admin_users_create_rename_and_password_actions(self):
        self.prepare_admin_users()
        args={"action":"create","confirmed":True,"name":"Synthetic new account","password":"synthetic-password","confirmPassword":"different"}
        self.assertIn("match",self.call("users",args)["error"]["message"])
        args["confirmPassword"]=args["password"]
        created=self.call("users",args)["result"]
        self.assertTrue(created["ok"])
        self.assertNotIn("private-",json.dumps(created))
        target=self.admin_users[self.other_id]
        base={"userId":self.other_id,"expectedName":target["Name"],"confirmed":True}
        self.assertTrue(self.call("users",{**base,"action":"name.save","name":"Renamed synthetic viewer"})["result"]["ok"])
        self.assertEqual(target["Configuration"],{"SubtitleMode":"Smart"})
        self.assertNotIn("PasswordHash",self.writes[-1][2])
        base["expectedName"]=target["Name"]
        self.assertTrue(self.call("users",{**base,"action":"password.set","password":"new-synthetic-password","confirmPassword":"new-synthetic-password"})["result"]["ok"])
        self.assertEqual(self.writes[-1][1],f"/Users/Password?userId={self.other_id}")
        self.assertIn("Explicitly",self.call("users",{**base,"action":"password.remove"})["error"]["message"])
        self.assertTrue(self.call("users",{**base,"action":"password.remove","removePassword":True})["result"]["ok"])
        self.assertEqual(self.writes[-1][2],{"ResetPassword":True})

    def test_admin_users_policy_preserves_fresh_fields_and_detects_conflicts(self):
        self.prepare_admin_users()
        detail=self.call("users",{"action":"get","userId":self.other_id})["result"]
        args={"action":"policy.save","confirmed":True,"userId":self.other_id,"expectedName":detail["user"]["name"],"expected":detail["policy"],"changes":{"IsDisabled":True,"EnableAllFolders":False,"EnabledFolders":["d"*32]}}
        self.assertTrue(self.call("users",args)["result"]["ok"])
        written=self.writes[-1][2]
        self.assertEqual(written["FutureField"],7)
        self.assertEqual(written["AuthenticationProviderId"],"mock-provider")
        self.assertTrue(written["IsDisabled"])
        args["changes"]={"IsDisabled":False}
        self.assertIn("changed on Jellyfin",self.call("users",args)["error"]["message"])
        for changes in [{"MaxActiveSessions":-1},{"EnabledFolders":["bad"]},{"AuthenticationProviderId":"changed"},{"InvalidLoginAttemptCount":0}]:
            args["changes"]=changes
            self.assertIn("error",self.call("users",args))
        self.assertEqual(len(self.writes),1)

    def test_admin_users_self_protection_and_typed_deletion(self):
        self.prepare_admin_users()
        detail=self.call("users",{"action":"get","userId":self.admin_id})["result"]
        self.assertTrue(detail["own"])
        self.assertTrue(next(f for f in detail["policyFields"] if f["key"]=="IsDisabled")["locked"])
        base={"userId":self.admin_id,"confirmed":True,"expectedName":self.account_name,"confirmName":self.account_name}
        for action in ["delete","password.set","password.remove"]:
            self.assertIn("error",self.call("users",{**base,"action":action}))
        for changes in [{"IsAdministrator":False},{"IsDisabled":True}]:
            self.assertIn("own",self.call("users",{**base,"action":"policy.save","expected":self.policy,"changes":changes})["error"]["message"])
        self.assertEqual(self.writes,[])
        name=self.admin_users[self.other_id]["Name"]
        args={"action":"delete","userId":self.other_id,"confirmed":True,"expectedName":name,"confirmName":"wrong"}
        self.assertIn("Type",self.call("users",args)["error"]["message"])
        args["confirmName"]=name
        self.assertTrue(self.call("users",args)["result"]["ok"])
        self.assertNotIn(self.other_id,self.admin_users)
        self.assertEqual(len(self.writes),1)

    def test_admin_users_stale_target_revocation_limits_and_redirects(self):
        self.prepare_admin_users()
        args={"action":"password.set","userId":self.other_id,"confirmed":True,"expectedName":"old name","password":"synthetic","confirmPassword":"synthetic"}
        self.assertIn("name changed",self.call("users",args)["error"]["message"])
        self.users_status=302
        self.assertIn("error",self.call("users"))
        self.assertNotIn("/must-not-follow-users",self.requests)
        self.users_status=200
        self.admin_users[self.other_id]["Name"]="x"*(1024*1024+1)
        self.assertIn("too large",self.call("users")["error"]["message"])
        self.admin_users[self.other_id]["Name"]="Synthetic"
        self.users_revoke=True
        self.assertIn("administrator",self.call("users",{"action":"get","userId":self.other_id})["error"]["message"])
        self.assertEqual(self.writes,[])

    def test_admin_users_rechecks_before_write_and_refuses_wrong_target(self):
        self.prepare_admin_users()
        name=self.admin_users[self.other_id]["Name"]
        args={"action":"delete","userId":self.other_id,"expectedName":name,"confirmName":name,"confirmed":True}
        self.admin_users[self.other_id]["Id"]="c"*32
        self.assertIn("wrong user",self.call("users",args)["error"]["message"])
        self.admin_users[self.other_id]["Id"]=self.other_id
        self.users_revoke_on_target=True
        self.assertIn("administrator",self.call("users",args)["error"]["message"])
        self.assertEqual(self.writes,[])

    def task_selection(self, action="run", task_id=None):
        task_id=task_id or self.task_id
        d=self.call("tasks",{"action":"get","taskId":task_id})["result"]
        return {"action":action,"confirmed":True,"taskId":task_id,"executionRevision":d["executionRevision"],"scheduleRevision":d["scheduleRevision"]}

    def test_scheduled_tasks_list_detail_are_read_only_and_private(self):
        rows=self.call("tasks")["result"]["tasks"]
        self.assertEqual(len(rows),2)
        self.assertTrue(rows[0]["canRun"])
        self.assertFalse(rows[0]["canCancel"])
        self.assertEqual(rows[1]["progress"],25)
        d=self.call("tasks",{"action":"get","taskId":self.task_id})["result"]
        self.assertTrue(d["canEditTriggers"])
        self.assertTrue(d["task"]["lastResult"]["hasError"])
        self.assertEqual(d["triggers"][0]["TimeOfDayTicks"],72000000000)
        self.assertEqual(len(d["executionRevision"]),64)
        self.assertNotIn("private-",json.dumps(d))
        self.assertNotIn("ErrorMessage",json.dumps(d))
        self.assertEqual(self.writes,[])

    def test_scheduled_tasks_run_and_cancel_target_only_one_task(self):
        args=self.task_selection()
        result=self.call("tasks",args)["result"]
        self.assertIn("completion is not confirmed",result["message"])
        args=self.task_selection("cancel",self.running_task_id)
        result=self.call("tasks",args)["result"]
        self.assertIn("not undone",result["message"])
        self.assertEqual([(m,p) for m,p,b in self.writes],[("POST",f"/ScheduledTasks/Running/{self.task_id}"),("DELETE",f"/ScheduledTasks/Running/{self.running_task_id}")])
        self.assertEqual(self.managed_tasks[1]["State"],"Cancelling")

    def test_scheduled_tasks_state_and_previous_execution_conflicts(self):
        args=self.task_selection()
        self.managed_tasks[0]["State"]="Running"
        self.assertIn("changed",self.call("tasks",args)["error"]["message"])
        self.managed_tasks[0]["State"]="Idle"
        args=self.task_selection()
        self.managed_tasks[0]["LastExecutionResult"]["EndTimeUtc"]="2026-11-05T02:00:00Z"
        self.assertIn("changed",self.call("tasks",args)["error"]["message"])
        args=self.task_selection("run",self.running_task_id)
        self.assertIn("eligible",self.call("tasks",args)["error"]["message"])
        args=self.task_selection("cancel")
        self.assertIn("eligible",self.call("tasks",args)["error"]["message"])
        self.assertEqual(self.writes,[])

    def test_scheduled_tasks_cancel_allows_fresh_progress_but_not_cancelling(self):
        args=self.task_selection("cancel",self.running_task_id)
        self.managed_tasks[1]["CurrentProgressPercentage"]=75
        self.assertTrue(self.call("tasks",args)["result"]["ok"])
        args=self.task_selection("cancel",self.running_task_id)
        self.assertIn("eligible",self.call("tasks",args)["error"]["message"])
        self.assertEqual(len(self.writes),1)

    def test_scheduled_tasks_confirmations_unknown_actions_and_id_injection(self):
        args=self.task_selection()
        for action in ("run","cancel","schedule.save"):
            self.assertIn("Confirm",self.call("tasks",{**args,"action":action,"confirmed":False})["error"]["message"])
        for action in ("restart","delete","run.all","stop.server"):
            self.assertIn("Unknown",self.call("tasks",{**args,"action":action})["error"]["message"])
        self.assertIn("valid task ID",self.call("tasks",{**args,"taskId":"../../System/Restart"})["error"]["message"])
        self.assertEqual(self.writes,[])

    def test_scheduled_tasks_admin_disabled_and_signed_out_checks(self):
        args=self.task_selection()
        for policy in ({"IsAdministrator":False},{"IsAdministrator":True,"IsDisabled":True}):
            self.policy=policy
            for params in ({},args,{"action":"get","taskId":self.task_id}):self.assertIn("active administrator",self.call("tasks",params)["error"]["message"])
        self.call("logout")
        self.assertIn("Not signed in",self.call("tasks")["error"]["message"])
        self.assertEqual(self.writes,[])

    def test_scheduled_tasks_fresh_recheck_after_reads_before_writes(self):
        args=self.task_selection()
        for path in ("/ScheduledTasks",f"/ScheduledTasks/{self.task_id}"):
            self.policy["IsAdministrator"]=True;self.task_revoke_on=path
            self.assertIn("active administrator",self.call("tasks",args)["error"]["message"])
            self.policy["IsAdministrator"]=True
            self.assertIn("active administrator",self.call("tasks",{"action":"get","taskId":self.task_id})["error"]["message"])
        self.assertEqual(self.writes,[])

    def test_scheduled_tasks_hidden_disabled_and_wrong_identity_are_blocked(self):
        args=self.task_selection()
        self.managed_tasks[0]["IsHidden"]=True
        self.assertEqual(len(self.call("tasks")["result"]["tasks"]),1)
        self.assertIn("unavailable",self.call("tasks",args)["error"]["message"])
        self.managed_tasks[0]["IsHidden"]=False;self.task_disabled_ids.add(self.task_id)
        self.assertIn("unavailable",self.call("tasks",args)["error"]["message"])
        self.task_disabled_ids.clear();self.task_wrong_target=True
        self.assertIn("identity changed",self.call("tasks",args)["error"]["message"])
        self.assertEqual(self.writes,[])

    def test_scheduled_tasks_save_all_four_native_trigger_types(self):
        args=self.task_selection("schedule.save")
        proposed=[{"Type":"DailyTrigger","TimeOfDayTicks":0},{"Type":"WeeklyTrigger","TimeOfDayTicks":863990000000,"DayOfWeek":"Friday","MaxRuntimeTicks":36000000000},{"Type":"IntervalTrigger","IntervalTicks":600000000},{"Type":"StartupTrigger"}]
        self.assertTrue(self.call("tasks",{**args,"triggers":proposed})["result"]["ok"])
        self.assertEqual(len(self.writes),1)
        self.assertEqual(self.writes[0][:2],("POST",f"/ScheduledTasks/{self.task_id}/Triggers"))
        self.assertEqual([t["Type"] for t in self.managed_tasks[0]["Triggers"]],[t["Type"] for t in proposed])
        self.assertEqual(self.managed_tasks[0]["Triggers"][3]["MaxRuntimeTicks"],None)
        self.assertEqual(self.managed_tasks[0]["State"],"Idle")

    def test_scheduled_tasks_clear_requires_typed_name_and_explicit_flag(self):
        args={**self.task_selection("schedule.save"),"triggers":[]}
        for patch in ({},{"clearSchedules":True},{"clearSchedules":True,"confirmName":"wrong"}):
            self.assertIn("Type the exact",self.call("tasks",{**args,**patch})["error"]["message"])
        self.assertTrue(self.call("tasks",{**args,"clearSchedules":True,"confirmName":self.managed_tasks[0]["Name"]})["result"]["ok"])
        self.assertEqual(self.managed_tasks[0]["Triggers"],[])
        self.assertEqual(len(self.writes),1)

    def test_scheduled_tasks_schedule_revision_and_running_guards(self):
        args={**self.task_selection("schedule.save"),"triggers":[{"Type":"StartupTrigger"}]}
        self.managed_tasks[0]["Triggers"]=[{"Type":"IntervalTrigger","IntervalTicks":600000000}]
        self.assertIn("changed",self.call("tasks",args)["error"]["message"])
        args={**self.task_selection("schedule.save"),"triggers":[{"Type":"StartupTrigger"}]}
        self.managed_tasks[0]["State"]="Running"
        self.assertIn("idle",self.call("tasks",args)["error"]["message"])
        self.assertEqual(self.writes,[])

    def test_scheduled_tasks_trigger_validation_rejects_precision_bounds_and_unknowns(self):
        args=self.task_selection("schedule.save")
        invalid=[{"Type":"FutureTrigger"},{"Type":"DailyTrigger","TimeOfDayTicks":1},{"Type":"DailyTrigger","TimeOfDayTicks":864000000000},{"Type":"DailyTrigger","TimeOfDayTicks":True},{"Type":"WeeklyTrigger","TimeOfDayTicks":0,"DayOfWeek":"Bad"},{"Type":"IntervalTrigger","IntervalTicks":590000000},{"Type":"IntervalTrigger","IntervalTicks":315360000000001},{"Type":"StartupTrigger","MaxRuntimeTicks":0},{"Type":"StartupTrigger","Extra":"private-field"},{"Type":"StartupTrigger","TimeOfDayTicks":0}]
        for t in invalid:
            with self.subTest(trigger=t):self.assertIn("error",self.call("tasks",{**args,"triggers":[t]}))
        for value in (None,{},"[]",[{"Type":"StartupTrigger"}]*65):self.assertIn("error",self.call("tasks",{**args,"triggers":value}))
        self.assertEqual(self.writes,[])

    def test_scheduled_tasks_unknown_existing_trigger_fields_are_never_lost(self):
        for trigger in ({"Type":"FutureTrigger","secret":"private-value"},{"Type":"DailyTrigger","TimeOfDayTicks":1},{"Type":"StartupTrigger","FutureField":7}):
            self.managed_tasks[0]["Triggers"]=[trigger]
            d=self.call("tasks",{"action":"get","taskId":self.task_id})["result"]
            self.assertFalse(d["canEditTriggers"])
            self.assertNotIn("private-value",json.dumps(d))
            args={"action":"schedule.save","taskId":self.task_id,"scheduleRevision":d["scheduleRevision"],"confirmed":True,"triggers":[{"Type":"StartupTrigger"}]}
            self.assertIn("error",self.call("tasks",args))
            self.assertEqual(self.managed_tasks[0]["Triggers"],[trigger])
        self.assertEqual(self.writes,[])

    def test_scheduled_tasks_noop_saves_and_identity_changes_rejected(self):
        args=self.task_selection("schedule.save")
        self.assertIn("No schedule changes",self.call("tasks",{**args,"triggers":self.managed_tasks[0]["Triggers"]})["error"]["message"])
        self.managed_tasks[0]["Description"]="Different consequences"
        self.assertIn("changed",self.call("tasks",{**args,"triggers":[{"Type":"StartupTrigger"}]})["error"]["message"])
        self.assertEqual(self.writes,[])

    def test_scheduled_tasks_redirects_failures_and_uncertain_mutations(self):
        for path in ("/ScheduledTasks",f"/ScheduledTasks/{self.task_id}"):
            for status in (302,403,503):
                self.task_response_status={path:status}
                self.assertIn("error",self.call("tasks",{"action":"get","taskId":self.task_id}))
        self.task_response_status={}
        args=self.task_selection();self.task_write_status=503
        result=self.call("tasks",args)
        self.assertIn("Refresh",result["error"]["message"])
        self.assertNotIn("private-",json.dumps(result))
        self.assertEqual(len(self.writes),1)
        self.assertEqual(self.managed_tasks[0]["State"],"Running")
        self.assertNotIn("/must-not-follow-tasks",self.requests)

    def test_scheduled_tasks_mutation_redirect_is_not_followed(self):
        args=self.task_selection("cancel",self.running_task_id);self.task_write_status=302
        self.assertIn("error",self.call("tasks",args))
        self.assertNotIn("/must-not-follow-tasks",self.requests)
        self.assertEqual(len(self.writes),1)

    def test_scheduled_tasks_bounds_shapes_and_duplicate_ids(self):
        self.managed_tasks[0]["Description"]="x"*(2*1024*1024+1)
        self.assertIn("too large",self.call("tasks")["error"]["message"])
        self.managed_tasks[0]["Description"]="Synthetic description"
        self.managed_tasks*=251
        self.assertIn("More than 500",self.call("tasks")["error"]["message"])
        self.managed_tasks=self.managed_tasks[:3]
        self.assertIn("duplicate",self.call("tasks")["error"]["message"])
        self.managed_tasks={"unexpected":"shape"}
        self.assertIn("invalid",self.call("tasks")["error"]["message"])

    def plugin_selection(self, action="update", index=0):
        package=self.call("plugins",{"action":"catalog"})["result"]["catalog"][index]
        release=package["versions"][0]
        return {"action":action,"confirmed":True,"pluginId":package["id"],"version":release["version"],"revision":release["revision"]}

    def plugin_uninstall_selection(self, index=0):
        plugin=self.call("plugins")["result"]["installed"][index]
        return {"action":"uninstall","confirmed":True,"pluginId":plugin["id"],"version":plugin["version"],"revision":plugin["revision"],"confirmName":plugin["name"]}

    def test_plugins_installed_catalog_are_read_only_and_allowlisted(self):
        result=self.call("plugins")["result"]
        self.assertEqual(len(result["installed"]),2)
        self.assertFalse(result["installed"][1]["canUninstall"])
        self.assertEqual(result["serverVersion"],"12.4.0")
        self.assertFalse(result["restartPending"])
        self.managed_plugins[0]["Status"]="Restart"
        self.assertTrue(self.call("plugins")["result"]["restartPending"])
        self.managed_plugins[0]["Status"]="Active"
        result["catalog"]=self.call("plugins",{"action":"catalog"})["result"]["catalog"]
        release=result["catalog"][0]["versions"][0]
        self.assertTrue(release["canUpdate"])
        self.assertFalse(release["canInstall"])
        self.assertTrue(result["catalog"][1]["versions"][0]["canInstall"])
        self.assertEqual(release["repositoryHost"],"repo.example.invalid")
        for private in ("private-", "sourceUrl", "repositoryUrl", "imageUrl", "ConfigurationFileName", "test-token"):
            self.assertNotIn(private,json.dumps(result))
        self.assertEqual(self.writes,[])
        self.assertFalse(any("tracker" in p for p in self.requests))

    def test_plugins_install_is_encoded_pinned_and_never_restarts(self):
        args=self.plugin_selection("install",1)
        args["repositoryUrl"]="https://attacker.invalid/repository"
        result=self.call("plugins",args)["result"]
        self.assertTrue(result["ok"])
        self.assertIn("will not restart",result["message"])
        self.assertEqual(len(self.writes),1)
        method,path,body=self.writes[0]
        self.assertEqual(method,"POST")
        self.assertEqual(urlsplit(path).path,"/Packages/Installed/Synthetic%20%26%20%CE%94%2Fplugin")
        self.assertEqual(parse_qs(urlsplit(path).query),{"assemblyGuid":[self.new_plugin_id],"version":["1.0.0.0"],"repositoryUrl":[self.plugin_repositories[0]["Url"]]})
        self.assertNotIn("attacker",path)
        self.assertTrue(self.call("plugins")["result"]["restartPending"])
        self.assertEqual(len(self.writes),1)

    def test_plugins_update_only_to_newer_selected_release(self):
        args=self.plugin_selection()
        self.assertTrue(self.call("plugins",args)["result"]["ok"])
        self.assertEqual(len(self.writes),1)
        self.assertEqual(parse_qs(urlsplit(self.writes[0][1]).query)["version"],["2.0.0.0"])
        self.assertIn("changed",self.call("plugins",args)["error"]["message"])
        self.assertEqual(len(self.writes),1)

    def test_plugins_uninstall_requires_exact_name_and_fresh_revision(self):
        args=self.plugin_uninstall_selection()
        self.assertIn("Type the exact",self.call("plugins",{**args,"confirmName":"wrong"})["error"]["message"])
        self.assertEqual(self.writes,[])
        self.assertTrue(self.call("plugins",args)["result"]["ok"])
        self.assertEqual(self.writes,[("DELETE",f"/Plugins/{self.plugin_id}/1.0.0.0",None)])
        self.assertFalse(self.call("plugins")["result"]["installed"][0]["canUninstall"])

    def test_plugins_bundled_and_stale_installed_versions_cannot_uninstall(self):
        args=self.plugin_uninstall_selection(1)
        self.assertIn("does not allow",self.call("plugins",args)["error"]["message"])
        args=self.plugin_uninstall_selection()
        self.managed_plugins[0]["Status"]="Disabled"
        self.assertIn("changed",self.call("plugins",args)["error"]["message"])
        self.assertEqual(self.writes,[])

    def test_plugins_fresh_admin_disabled_and_signed_out_gates(self):
        args=self.plugin_selection()
        for policy in ({"IsAdministrator":False},{"IsAdministrator":True,"IsDisabled":True}):
            self.policy=policy
            for params in ({"action":"list"},{"action":"catalog"},args):
                self.assertIn("active administrator",self.call("plugins",params)["error"]["message"])
        self.call("logout")
        self.assertIn("Not signed in",self.call("plugins")["error"]["message"])
        self.assertEqual(self.writes,[])

    def test_plugins_recheck_admin_after_reads_and_before_writes(self):
        args=self.plugin_selection()
        uninstall=self.plugin_uninstall_selection()
        for route in ("/Plugins","/Packages","/Repositories"):
            self.policy["IsAdministrator"]=True
            self.plugin_revoke_on=route
            self.assertIn("administrator",self.call("plugins",args)["error"]["message"])
        self.policy["IsAdministrator"]=True
        self.plugin_revoke_on="/Plugins"
        self.assertIn("administrator",self.call("plugins",uninstall)["error"]["message"])
        self.policy["IsAdministrator"]=True
        self.assertIn("administrator",self.call("plugins")["error"]["message"])
        self.assertEqual(self.writes,[])

    def test_plugins_confirmations_actions_and_target_validation(self):
        args=self.plugin_selection()
        for action in ("install","update","uninstall"):
            self.assertIn("Confirm",self.call("plugins",{**args,"action":action,"confirmed":False})["error"]["message"])
        for patch in ({"pluginId":"../../System/Restart"},{"version":"../bad"},{"revision":"bad"}):
            self.assertIn("error",self.call("plugins",{**args,**patch}))
        for action in ("restart","enable","configuration.save","repository.save"):
            self.assertIn("Unknown",self.call("plugins",{**args,"action":action})["error"]["message"])
        self.assertEqual(self.writes,[])

    def test_plugins_package_source_checksum_abi_and_server_conflicts(self):
        for key,value in (("sourceUrl","https://repo.example.invalid/replaced.zip"),("checksum","changed-checksum"),("targetAbi","11.0.0.0"),("repositoryUrl","https://different.invalid/repo")):
            with self.subTest(key=key):
                args=self.plugin_selection()
                self.plugin_packages[0]["versions"][0][key]=value
                self.assertIn("changed",self.call("plugins",args)["error"]["message"])
        args=self.plugin_selection()
        self.dashboard_info["Version"]="12.5.0"
        self.assertIn("changed",self.call("plugins",args)["error"]["message"])
        self.assertEqual(self.writes,[])

    def test_plugins_installed_change_conflicts_with_catalog_selection(self):
        args=self.plugin_selection()
        self.managed_plugins[0]["Version"]="1.1.0.0"
        self.assertIn("changed",self.call("plugins",args)["error"]["message"])
        self.assertEqual(self.writes,[])

    def test_plugins_declared_abi_and_unknown_versions_block_install(self):
        for key,value in (("targetAbi","99.0.0.0"),("targetAbi",None),("targetAbi","unknown"),("version","../bad"),("version","1.0.0-beta")):
            with self.subTest(key=key,value=value):
                self.plugin_packages[1]["versions"][0][key]=value
                result=self.call("plugins",{"action":"catalog"})["result"]["catalog"][1]["versions"][0]
                self.assertFalse(result["canInstall"])
        self.assertEqual(self.writes,[])

    def test_plugins_http_unconfigured_and_disabled_repositories_block_install(self):
        for patch in ({"sourceUrl":"http://repo.example.invalid/file.zip"},{"sourceUrl":"https://user:pass@repo.example.invalid/file.zip"},{"repositoryUrl":"https://other.invalid/manifest.json"},{"repositoryUrl":"http://repo.example.invalid/manifest.json"}):
            with self.subTest(patch=patch):
                self.plugin_packages[1]["versions"][0].update(patch)
                args=self.plugin_selection("install",1)
                self.assertIn("cannot",self.call("plugins",args)["error"]["message"])
        self.plugin_packages[1]["versions"][0]=dict(self.plugin_packages[0]["versions"][0])
        self.plugin_repositories[0]["Enabled"]=False
        args=self.plugin_selection("install",1)
        self.assertIn("cannot",self.call("plugins",args)["error"]["message"])
        self.assertEqual(self.writes,[])

    def test_plugins_downgrade_reinstall_wrong_action_and_pending_restart_blocked(self):
        args=self.plugin_selection("install",0)
        self.assertIn("cannot",self.call("plugins",args)["error"]["message"])
        args=self.plugin_selection("update",1)
        self.assertIn("cannot",self.call("plugins",args)["error"]["message"])
        for v in ("1.0.0.0","0.9.0.0"):
            self.plugin_packages[0]["versions"][0]["version"]=v
            args=self.plugin_selection()
            self.assertIn("cannot",self.call("plugins",args)["error"]["message"])
        self.plugin_packages[0]["versions"][0]["version"]="2.0.0.0"
        self.managed_plugins[0]["Status"]="Restart"
        args=self.plugin_selection()
        self.assertIn("cannot",self.call("plugins",args)["error"]["message"])
        self.assertEqual(self.writes,[])

    def test_plugins_ambiguous_catalog_release_is_not_silently_selected(self):
        self.plugin_packages[0]["versions"]*=2
        args=self.plugin_selection()
        self.assertIn("changed",self.call("plugins",args)["error"]["message"])
        self.assertEqual(self.writes,[])

    def test_plugins_redirects_and_failures_never_follow_or_leak(self):
        for route in ("/Plugins","/Packages","/Repositories"):
            for status in (302,403,503):
                self.plugin_response_status={route:status}
                result=self.call("plugins",{"action":"catalog"})
                self.assertIn("error",result)
                self.assertNotIn("test-token",json.dumps(result))
        self.assertNotIn("/must-not-follow-plugin",self.requests)
        self.assertEqual(self.writes,[])

    def test_plugins_uncertain_write_reports_refresh_without_retry_or_restart(self):
        args=self.plugin_selection()
        self.plugin_write_status=503
        result=self.call("plugins",args)
        self.assertIn("Refresh",result["error"]["message"])
        self.assertNotIn("private-",json.dumps(result))
        self.assertEqual(len(self.writes),1)
        self.assertTrue(self.call("plugins")["result"]["restartPending"])
        self.assertEqual(len(self.writes),1)

    def test_plugins_mutation_redirect_is_rejected_without_following(self):
        args=self.plugin_selection()
        self.plugin_write_status=302
        self.assertIn("error",self.call("plugins",args))
        self.assertEqual(len(self.writes),1)
        self.assertNotIn("/must-not-follow-plugin",self.requests)

    def test_plugins_bounded_reads_and_invalid_shapes(self):
        self.managed_plugins[0]["Description"]="x"*(8*1024*1024+1)
        self.assertIn("too large",self.call("plugins")["error"]["message"])
        self.managed_plugins=[]
        self.plugin_packages={"unexpected":"shape"}
        self.assertIn("invalid",self.call("plugins",{"action":"catalog"})["error"]["message"])
        self.plugin_packages=[{"guid":"bad","name":"Invalid","versions":[]}]
        self.assertIn("invalid",self.call("plugins",{"action":"catalog"})["error"]["message"])

    def test_plugins_list_and_catalog_count_limits(self):
        self.managed_plugins*=251
        self.assertIn("More than 500",self.call("plugins")["error"]["message"])
        self.managed_plugins=[]
        self.plugin_packages*=501
        self.assertIn("More than 1000",self.call("plugins",{"action":"catalog"})["error"]["message"])
        self.plugin_packages=self.plugin_packages[:1]
        self.plugin_packages[0]["versions"]*=257
        self.assertIn("too many",self.call("plugins",{"action":"catalog"})["error"]["message"])

    def test_native_dashboard_overview_is_allowlisted(self):
        result = self.call("dashboard")["result"]
        self.assertEqual(result["server"]["name"], "<b>Mock server</b>")
        self.assertEqual(result["sessionTotal"], 1)
        self.assertTrue(result["sessions"][0]["paused"])
        self.assertTrue(result["sessions"][0]["playing"])
        self.assertEqual(len(result["activity"]), 1)
        self.assertNotIn("private-", json.dumps(result))
        self.assertNotIn("test-token", json.dumps(result))
        self.assertEqual(self.requests.count("/Users/Me"), 2)
        self.assertEqual(self.writes, [])
        self.assertIn("overview, scan status, or explicit", self.call("dashboard", {"action":"restart","confirmed":True})["error"]["message"])

    def test_dashboard_intelligence_counts_all_sessions_without_extra_requests(self):
        self.dashboard_info["HasPendingRestart"] = True
        def watching(method, paused=False, **info):
            return dict(NowPlayingItem={"Name":"Film"}, PlayState=dict(PlayMethod=method, IsPaused=paused),
                        TranscodingInfo=info)
        self.dashboard_sessions = [
            watching("Transcode", IsVideoDirect=False, IsAudioDirect=True, Bitrate=4500000,
                     Width=1920, Height=1080, TranscodeReasons=["VideoCodecNotSupported",
                     "VideoLevelNotSupported", "SubtitleCodecNotSupported", "private-reason"],
                     Path="private-path", VideoCodec="private-codec"),
            watching("Transcode", IsVideoDirect=True, IsAudioDirect=False, Bitrate=500000),
            watching("DirectStream"), watching("private-method"),
            watching("Transcode", True, Bitrate=8000000, IsVideoDirect=False),
            dict(TranscodingInfo={"Bitrate":9000000}),
        ] + [watching("DirectPlay", Bitrate=8000000, IsVideoDirect=False)]*101
        before = len(self.requests)
        result = self.call("dashboard")["result"]
        self.assertEqual(self.requests[before:], ["/Users/Me", "/System/Info", "/Sessions",
                         "/System/ActivityLog/Entries?StartIndex=0&Limit=20", "/Users/Me"])
        self.assertTrue(result["server"]["pendingRestart"])
        self.assertEqual(result["sessionTotal"], 107)
        self.assertEqual(len(result["sessions"]), 100)
        self.assertEqual(result["playback"], dict(playing=105, paused=1, directPlay=101,
                         directStream=1, transcoding=2, unknown=1, videoEncodes=1,
                         ratedTranscodes=2, outputBitrate=5000000))
        first = result["sessions"][0]
        self.assertEqual(first["method"], "Transcode")
        self.assertEqual(first["transcode"], dict(videoDirect=False, audioDirect=True,
                         bitrate=4500000, width=1920, height=1080, reasons=["video","subtitles"]))
        self.assertIsNone(result["sessions"][-1]["transcode"])
        self.assertNotIn("private-", json.dumps(result))
        self.assertFalse(self.writes)

    def test_dashboard_intelligence_rejects_malformed_and_stale_metrics(self):
        self.dashboard_info["HasPendingRestart"] = "true"
        self.dashboard_sessions = [
            {"NowPlayingItem":{}, "PlayState":{"PlayMethod":"Transcode"},
             "TranscodingInfo":{"IsVideoDirect":"false","Bitrate":2**50,
                "Width":-100, "Height":90000, "TranscodeReasons":["private-value"]*32+["DirectPlayError"]}},
            {"PlayState":{"PlayMethod":"Transcode"}, "TranscodingInfo":{"IsVideoDirect":False}},
            {"NowPlayingItem":{}, "PlayState":{"IsPaused":True,"PlayMethod":"Transcode"}},
        ]
        result = self.call("dashboard")["result"]
        self.assertIsNone(result["server"]["pendingRestart"])
        self.assertEqual(result["playback"]["ratedTranscodes"], 0)
        self.assertEqual(result["playback"]["videoEncodes"], 0)
        self.assertEqual(result["sessions"][0]["transcode"], dict(videoDirect=None, audioDirect=None,
                         bitrate=None, width=None, height=None, reasons=[]))
        self.assertIsNone(result["sessions"][1]["transcode"])
        self.assertEqual(result["sessions"][2]["method"], "Idle")
        self.assertFalse(self.writes)

    def test_admin_routes_require_same_active_identity(self):
        self.prepare_admin_users()
        for actor,disabled in [(self.other_id,False),(self.admin_id,"false"),(None,False)]:
            self.profile_user["Id"]=actor
            self.policy["IsDisabled"]=disabled
            account=self.call("account")["result"]
            self.assertFalse(account["administrator"])
            self.assertNotIn("dashboard",account["urls"])
            for method in ["dashboard","libraries","tasks","users","plugins"]:
                before=len(self.requests)
                self.assertIn("error",self.call(method))
                self.assertEqual(self.requests[before:],["/Users/Me"])
            self.assertIn("error",self.call("dashboard",{"action":"scanStatus"}))
        self.assertFalse(self.writes)

    def test_admin_dashboard_rejects_mismatched_known_server(self):
        self.crash_backend()
        path=Path(self.directory.name)/"config/finarchy/config.json"
        config=json.loads(path.read_text())
        config["serverId"]="123456"
        path.write_text(json.dumps(config))
        self.start_backend()
        self.assertIn("error",self.call("dashboard"))
        self.assertNotIn("/Sessions",self.requests)
        self.assertFalse(self.writes)

    def test_profile_operations_require_matching_account(self):
        self.profile_user["Id"]="bbbbbb"
        for action in ["get","policy.save","image.delete","password.change","configuration.save","client.save"]:
            result=self.call("profile",{"action":action,"confirmed":True})
            self.assertIn("account changed",result["error"]["message"])
        self.assertFalse(self.writes)

    def test_dashboard_rejects_wrong_administrator_identity(self):
        self.profile_user["Id"] = "fedcba"
        self.assertIn("error", self.call("dashboard"))
        self.assertIn("error", self.call("dashboard", {"action":"scanAll","confirmed":True}))
        self.assertNotIn("/Sessions", self.requests)
        self.assertFalse(self.writes)

    def test_native_dashboard_devices_prioritize_viewers_and_allowlist_watch_details(self):
        idle = {"DeviceName":"Idle TV", "PlayState":{"PositionTicks":1000,"IsPaused":True}}
        paused = {"DeviceName":"Paused phone", "NowPlayingItem":{"Name":"Film","Type":"Movie","Id":"../private-path","RunTimeTicks":10}, "PlayState":{"IsPaused":True,"PositionTicks":-1}}
        active = {"DeviceName":"Browser","Client":"Jellyfin Web","ApplicationVersion":"12.4.0",
                  "UserName":"Viewer","DeviceId":"private-device","RemoteEndPoint":"private-address",
                  "NowPlayingItem":{"Id":"a"*32,"Name":"Episode","Type":"Episode","SeriesName":"Show",
                      "ParentIndexNumber":0,"IndexNumber":11,"RunTimeTicks":1278*10000000,
                      "ImageTags":{"Thumb":"private-tag"},"BackdropImageTags":["private-tag"],
                      "ParentBackdropItemId":"b"*32},
                  "PlayState":{"PositionTicks":893*10000000}}
        self.dashboard_sessions=[idle]*103+[paused,active]
        result=self.call("dashboard")["result"]
        self.assertEqual(result["sessionTotal"],105)
        self.assertEqual(len(result["sessions"]),100)
        watching, stopped, inactive = result["sessions"][:3]
        self.assertEqual(watching["device"],"Browser")
        self.assertEqual(watching["user"],"Viewer")
        self.assertEqual(watching["clientVersion"],"12.4.0")
        self.assertEqual((watching["series"],watching["season"],watching["episode"]),("Show",0,11))
        self.assertEqual((watching["positionMs"],watching["durationMs"]),(893000,1278000))
        self.assertEqual([url.split("/Images/")[1].split("?")[0] for url in watching["artwork"]],
                         ["Thumb","Backdrop","Primary"])
        self.assertTrue(all(url.endswith("?maxWidth=640&maxHeight=360&quality=80") for url in watching["artwork"]))
        self.assertTrue(stopped["paused"])
        self.assertIsNone(stopped["durationMs"])
        self.assertIsNone(stopped["positionMs"])
        self.assertEqual(stopped["artwork"],[])
        self.assertFalse(inactive["paused"])
        self.assertIsNone(inactive["positionMs"])
        self.assertNotIn("private-",json.dumps(result))
        self.assertNotIn("api_key",json.dumps(result))
        self.assertNotIn("test-token",json.dumps(result))
        active["PlayState"]["PositionTicks"]=2000*10000000
        self.dashboard_sessions=[active]
        overrun=self.call("dashboard")["result"]["sessions"][0]
        self.assertIsNone(overrun["positionMs"])
        self.assertEqual(overrun["durationMs"],1278000)
        self.assertEqual(self.writes,[])

    def test_native_dashboard_scan_requires_explicit_client_intent_and_posts_once(self):
        before=len(self.writes)
        self.assertIn("explicit", self.call("dashboard", {"action":"scanAll"})["error"]["message"])
        self.assertIn("explicit", self.call("dashboard", {"action":"scanAll","confirmed":False})["error"]["message"])
        self.assertEqual(len(self.writes),before)
        result=self.call("dashboard", {"action":"scanAll","confirmed":True})["result"]
        self.assertTrue(result["requested"])
        self.assertEqual(result["message"],"Full-library scan requested.")
        self.assertEqual(self.writes[before:], [("POST","/Library/Refresh","")])
        self.assertEqual(self.requests[-2:], ["/Users/Me","/Library/Refresh"])

    def test_native_dashboard_scan_status_uses_exact_refresh_library_key_and_allowlists_progress(self):
        task={"Id":"c"*32,"Name":"Localized library task","Description":"private-description",
              "Key":"RefreshLibrary","State":"Running","IsHidden":False,
              "CurrentProgressPercentage":37.5,"Triggers":[],
              "LastExecutionResult":{"Status":"Failed","StartTimeUtc":"2026-11-17T01:00:00Z",
                "EndTimeUtc":"2026-11-17T01:01:00Z","ErrorMessage":"private-error-token",
                "LongErrorMessage":"private-stack-path"}}
        self.managed_tasks.append(task)
        result=self.call("dashboard",{"action":"scanStatus"})["result"]
        self.assertEqual(result,{"available":True,"state":"Running","progress":37.5,
            "lastResult":{"status":"Failed","startUtc":"2026-11-17T01:00:00Z",
                "endUtc":"2026-11-17T01:01:00Z","hasError":True}})
        self.assertNotIn("private-",json.dumps(result))
        self.assertEqual(self.writes,[])
        self.assertEqual(self.requests.count("/Users/Me"),2)
        self.assertIn("/ScheduledTasks?isHidden=false&isEnabled=true",self.requests)
        self.assertIn("Library scan status accepts no additional",self.call("dashboard",{"action":"scanStatus","taskId":"c"*32})["error"]["message"])

    def test_native_dashboard_scan_status_progress_bounds_and_ambiguous_key(self):
        task={"Id":"c"*32,"Name":"Library task","Key":"RefreshLibrary","State":"Running",
              "IsHidden":False,"Triggers":[]}
        self.managed_tasks.append(task)
        for raw,expected in [(0,0.0),(100,100.0),(None,None),(-1,None),(101,None)]:
            task["CurrentProgressPercentage"]=raw
            result=self.call("dashboard",{"action":"scanStatus"})["result"]
            self.assertTrue(result["available"])
            self.assertEqual(result["progress"],expected)
        duplicate={**task,"Id":"e"*32,"Name":"Another localized task"}
        self.managed_tasks.append(duplicate)
        result=self.call("dashboard",{"action":"scanStatus"})["result"]
        self.assertEqual(result,{"available":False,"state":"Unavailable","progress":None,"lastResult":None})
        self.managed_tasks.pop()
        self.managed_tasks=[t for t in self.managed_tasks if t is not task]
        result=self.call("dashboard",{"action":"scanStatus"})["result"]
        self.assertEqual(result,{"available":False,"state":"Unavailable","progress":None,"lastResult":None})
        task.pop("Id")
        self.managed_tasks.append(task)
        result=self.call("dashboard",{"action":"scanStatus"})["result"]
        self.assertEqual(result,{"available":False,"state":"Unavailable","progress":None,"lastResult":None})
        task["Id"]="c"*32
        self.managed_tasks.append({**task,"Key":"UnrelatedTask","Name":"Duplicate task identity"})
        result=self.call("dashboard",{"action":"scanStatus"})["result"]
        self.assertEqual(result,{"available":False,"state":"Unavailable","progress":None,"lastResult":None})
        self.assertEqual(self.writes,[])

    def test_native_dashboard_scan_status_rechecks_active_admin(self):
        task={"Id":"c"*32,"Name":"Library task","Key":"RefreshLibrary","State":"Running",
              "CurrentProgressPercentage":50,"IsHidden":False,"Triggers":[]}
        self.managed_tasks.append(task)
        self.task_revoke_on="/ScheduledTasks"
        self.assertIn("active administrator",self.call("dashboard",{"action":"scanStatus"})["error"]["message"])
        self.assertEqual(self.writes,[])

    def test_native_dashboard_scan_rechecks_admin_and_reports_rejection(self):
        self.policy["IsAdministrator"]=False
        before=len(self.writes)
        self.assertIn("administrators",self.call("dashboard",{"action":"scanAll","confirmed":True})["error"]["message"])
        self.assertEqual(len(self.writes),before)
        self.policy["IsAdministrator"]=True
        self.dashboard_scan_revoke_on_admin_check=True
        self.assertIn("administrators",self.call("dashboard",{"action":"scanAll","confirmed":True})["error"]["message"])
        self.assertEqual(len(self.writes),before)
        self.dashboard_scan_revoke_on_admin_check=False
        self.policy["IsAdministrator"]=True
        self.library_refresh_status=503
        self.assertIn("rejected",self.call("dashboard",{"action":"scanAll","confirmed":True})["error"]["message"])
        self.assertEqual(self.writes[before:], [("POST","/Library/Refresh","")])
        self.writes.clear()
        self.library_refresh_status=204
        self.library_refresh_drop_ack=True
        result=self.call("dashboard",{"action":"scanAll","confirmed":True})
        self.assertIn("Could not confirm",result["error"]["message"])
        self.assertIn("may already have been accepted",result["error"]["message"])
        self.assertIn("before retrying",result["error"]["message"])
        self.assertEqual(self.writes,[("POST","/Library/Refresh","")])

    def test_home_next_up_is_bounded_curated_and_filters_invalid_episodes(self):
        self.profile_user["Id"]="abcdef"
        def episode(item_id,series,**extra):
            item=json.loads(json.dumps(self.movie))
            item.update(Id=item_id,Type="Episode",SeriesId=series,SeriesName="Synthetic show",
                        ParentIndexNumber=1,IndexNumber=2,IsFolder=False,IsMissing=False,IsVirtualItem=False,
                        UserData={"Played":False,"PlaybackPositionTicks":0})
            item.update(extra)
            return item
        self.home_nextup_items=[
            episode("abc","ddd"),
            episode("def","eee",UserData={"Played":True,"PlaybackPositionTicks":0}),
            episode("123","fff",UserData={"Played":False,"PlaybackPositionTicks":120}),
            episode("456","111",IsMissing=True),
            episode("789","222",IsVirtualItem=True),
            episode("321","ddd",IndexNumber=3),
            episode("654","333",IndexNumber=1),
        ]
        home=self.call("home")["result"]
        self.assertEqual([item["id"] for item in home["nextUp"]],["abc","654"])
        self.assertEqual([item["seriesId"] for item in home["nextUp"]],["ddd","333"])
        self.assertEqual(home["nextUpError"],"")
        request=next(path for path in self.requests if path.startswith("/Shows/NextUp?") and "seriesId=" not in path)
        query=parse_qs(urlsplit(request).query)
        self.assertEqual(sum(path.startswith("/Shows/NextUp?") and "seriesId=" not in path for path in self.requests),1)
        self.assertEqual(query["userId"],["abcdef"])
        self.assertEqual(query["startIndex"],["0"])
        self.assertEqual(query["limit"],["12"])
        self.assertEqual(query["enableResumable"],["false"])
        self.assertEqual(query["enableRewatching"],["false"])
        self.assertEqual(query["enableUserData"],["true"])
        self.assertEqual(query["Fields"],["PrimaryImageAspectRatio,DateCreated"])
        self.assertNotIn("disableFirstEpisode",query)
        self.assertFalse(self.writes,"Home Next Up is read-only")

    def test_home_next_up_failure_is_optional_and_preserves_other_home_rows(self):
        self.home_nextup_status=503
        home=self.call("home")["result"]
        self.assertEqual(home["nextUp"],[])
        self.assertIn("Could not load Next Up",home["nextUpError"])
        self.assertTrue(home["continue"])
        self.assertTrue(home["libraries"])

    def test_native_dashboard_fresh_admin_permission_required(self):
        for value in [False, "true", None]:
            self.policy["IsAdministrator"] = value
            self.assertIn("administrators", self.call("dashboard")["error"]["message"])
        self.policy.update(IsAdministrator=True, IsDisabled=True)
        self.assertIn("administrators", self.call("dashboard")["error"]["message"])
        self.assertNotIn("/System/Info", self.requests)
        self.policy["IsDisabled"] = False
        self.dashboard_revoke = True
        self.assertIn("administrators", self.call("dashboard")["error"]["message"])
        self.call("logout")
        self.assertIn("Not signed in", self.call("dashboard")["error"]["message"])
        self.assertEqual(self.writes, [])

    def test_native_dashboard_limits_shapes_and_redirect_rejection(self):
        self.dashboard_status = 302
        self.assertIn("error", self.call("dashboard"))
        self.assertNotIn("/redirect-must-not-be-followed", self.requests)
        self.dashboard_status = 403
        self.assertIn("error", self.call("dashboard"))
        self.dashboard_status = 200
        self.dashboard_info = {"ServerName":"x" * (1024 * 1024 + 1)}
        self.assertIn("too large", self.call("dashboard")["error"]["message"])
        self.dashboard_info = []
        self.assertIn("unexpected", self.call("dashboard")["error"]["message"])
        self.dashboard_info = {"ServerName":"x" * 1000}
        self.dashboard_sessions *= 105
        self.dashboard_activity["Items"] *= 25
        result = self.call("dashboard")["result"]
        self.assertEqual(len(result["sessions"]), 100)
        self.assertEqual(result["sessionTotal"], 105)
        self.assertEqual(len(result["activity"]), 20)
        self.assertEqual(len(result["server"]["name"]), 512)
        self.assertEqual(self.writes, [])

    def prepare_stored_preferences(self):
        self.crash_backend()
        path=Path(self.directory.name)/"config/finarchy/config.json"
        config=json.loads(path.read_text());config["userId"]="abcdef"
        path.write_text(json.dumps(config))
        self.profile_user["Id"]="abcdef"
        self.start_backend()

    def test_stored_preferences_merge_preserves_fresh_unedited_settings(self):
        self.prepare_stored_preferences()
        config=self.profile_user["Configuration"]
        config.update(SubtitleLanguagePreference="eng",EnableLocalPassword=True,FutureField={"preserve":7})
        p=self.call("profile",{"action":"get"})["result"]
        self.assertTrue(any(f["key"]=="SubtitleMode" for f in p["configurationFields"]))
        self.assertFalse(any(f["key"]=="EnableLocalPassword" for f in p["configurationFields"]))
        config["RememberSubtitleSelections"]=False
        result=self.call("profile",{"action":"configuration.save","confirmed":True,"changes":{"SubtitleMode":"Always","SubtitleLanguagePreference":"ell"},"expected":p["configuration"]})
        self.assertTrue(result["result"]["ok"])
        self.assertEqual(config["FutureField"],self.profile_user["Configuration"]["FutureField"])
        self.assertFalse(self.profile_user["Configuration"]["RememberSubtitleSelections"])
        self.assertEqual(self.profile_user["Configuration"]["SubtitleLanguagePreference"],"ell")
        self.assertTrue(self.profile_user["Configuration"]["EnableLocalPassword"])
        self.assertEqual(self.writes[-1][1],"/Users/Configuration?userId=abcdef")

    def test_stored_preferences_require_permission_confirmation_and_current_identity(self):
        self.prepare_stored_preferences()
        args={"action":"configuration.save","changes":{"SubtitleMode":"Always"},"expected":{"SubtitleMode":"Smart"}}
        self.assertIn("error",self.call("profile",args))
        self.policy.update(IsAdministrator=False,EnableUserPreferenceAccess=False)
        self.assertIn("cannot edit",self.call("profile",{**args,"confirmed":True})["error"]["message"])
        self.policy["EnableUserPreferenceAccess"]=True
        self.assertIn("error",self.call("profile",{**args,"confirmed":True,"userId":"another"}))
        self.profile_user["Id"]="bbbbbb"
        self.assertIn("account changed",self.call("profile",{**args,"confirmed":True})["error"]["message"])
        self.assertEqual(self.writes,[])

    def test_stored_preferences_normal_user_can_save_and_conflicts_block_stale_writes(self):
        self.prepare_stored_preferences()
        self.policy.update(IsAdministrator=False,EnableUserPreferenceAccess=True)
        args={"action":"configuration.save","confirmed":True,"changes":{"SubtitleMode":"Always"},"expected":{"SubtitleMode":"Smart"}}
        self.assertTrue(self.call("profile",args)["result"]["ok"])
        count=len(self.writes)
        self.assertIn("changed on Jellyfin",self.call("profile",args)["error"]["message"])
        self.assertEqual(len(self.writes),count)

    def test_stored_preferences_reject_invalid_protected_and_missing_fields(self):
        self.prepare_stored_preferences()
        for patch in [{"EnableLocalPassword":False},{"SubtitleMode":"Unexpected"},{"RememberSubtitleSelections":"false"},{"SubtitleLanguagePreference":"<img>"},{"OrderedViews":["../private"]},{"Password":"private"},{}]:
            self.assertIn("error",self.call("profile",{"action":"configuration.save","confirmed":True,"changes":patch,"expected":self.profile_user["Configuration"]}))
        self.assertEqual(self.writes,[])

    def test_stored_preferences_do_not_follow_redirects_or_claim_failed_saves(self):
        self.prepare_stored_preferences()
        for status in [302,403,500]:
            self.preference_write_status=status
            self.assertIn("error",self.call("profile",{"action":"configuration.save","confirmed":True,"changes":{"SubtitleMode":"Always"},"expected":{"SubtitleMode":"Smart"}}))
            self.assertEqual(self.profile_user["Configuration"]["SubtitleMode"],"Smart")
        self.assertFalse(any("must-not-follow-preferences" in p for p in self.requests))

    def native_settings_save(self, changes, expected=None, **extra):
        if expected is None:
            expected=self.call("profile",{"action":"get"})["result"]["clientSettings"]
        return self.call("profile",{"action":"client.save","confirmed":True,"changes":changes,"expected":expected,**extra})

    def test_native_settings_default_read_is_private_local_and_non_mutating(self):
        self.prepare_stored_preferences()
        p=self.call("profile",{"action":"get"})["result"]
        self.assertEqual(p["clientSettings"]["defaultVolume"],80)
        self.assertEqual(len(p["clientSettingsFields"]),49)
        self.assertTrue(p["clientSettings"]["autoplayNext"])
        self.assertEqual({f["section"] for f in p["clientSettingsFields"]},{4,5,6,7,8,9})
        self.assertEqual(self.call("status")["result"]["clientSettings"],p["clientSettings"])
        self.assertFalse(list((Path(self.directory.name)/"data/finarchy").glob("settings-*.json")))
        self.assertEqual(self.writes,[])
        self.assertNotIn("test-token",json.dumps(p["clientSettings"]))

    def test_native_settings_persist_without_jellyfin_writes_and_use_private_files(self):
        self.prepare_stored_preferences()
        result=self.native_settings_save({"defaultVolume":42,"subtitleSize":32,"posterSize":"Large","autoplayNext":False})["result"]
        self.assertTrue(result["ok"])
        self.assertEqual(result["clientSettings"]["showYears"],True)
        files=list((Path(self.directory.name)/"data/finarchy").glob("settings-*.json"))
        self.assertEqual(len(files),1)
        self.assertEqual(files[0].stat().st_mode & 0o777,0o600)
        self.crash_backend();self.start_backend()
        self.assertEqual(self.call("status")["result"]["clientSettings"]["defaultVolume"],42)
        self.assertFalse(self.call("status")["result"]["clientSettings"]["autoplayNext"])
        self.assertEqual(self.writes,[])

    def test_home_order_persists_and_rejects_duplicate_unknown_or_stale_rows(self):
        order=["favorites","libraries","continue","nextUp","recommended","because","unwatched","recent"]
        original=self.call("status")["result"]["clientSettings"]
        saved=self.native_settings_save({"homeOrder":order,"showBecause":False},original)["result"]["clientSettings"]
        self.assertEqual(saved["homeOrder"],order)
        self.assertFalse(saved["showBecause"])
        for invalid in (order[:-1],order[:-1]+["favorites"],order[:-1]+["unknown"]):
            self.assertIn("error",self.native_settings_save({"homeOrder":invalid}))
        self.assertIn("error",self.native_settings_save({"homeOrder":list(reversed(order))},original))
        self.crash_backend();self.start_backend()
        self.assertEqual(self.call("status")["result"]["clientSettings"]["homeOrder"],order)
        self.assertFalse(self.writes)

    def test_native_settings_require_confirmation_and_fresh_current_identity(self):
        self.prepare_stored_preferences()
        before=self.call("profile",{"action":"get"})["result"]["clientSettings"]
        self.assertIn("error",self.native_settings_save({"defaultVolume":42},before,confirmed=False))
        self.assertIn("error",self.native_settings_save({"defaultVolume":42},before,userId="other"))
        self.profile_user["Id"]="bbbbbb"
        self.assertIn("account changed",self.native_settings_save({"defaultVolume":42},before)["error"]["message"])
        self.assertEqual(self.writes,[])

    def test_native_settings_are_available_to_normal_users_without_server_preference_access(self):
        self.prepare_stored_preferences()
        self.policy.update(IsAdministrator=False,EnableUserPreferenceAccess=False)
        self.assertTrue(self.native_settings_save({"seekBack":20})["result"]["ok"])
        self.assertEqual(self.writes,[])
        self.policy["IsDisabled"]=True
        self.assertIn("disabled",self.native_settings_save({"seekBack":25}, {"seekBack":20})["error"]["message"])

    def test_native_settings_reject_invalid_values_unknown_keys_and_noops(self):
        self.prepare_stored_preferences()
        for changes in [{"defaultVolume":101},{"defaultVolume":False},{"subtitleSize":4},{"seekForward":121},{"clickPause":"false"},{"subtitleColor":"<img>"},{"css":"private"},{"server":"other"},{"defaultVolume":80},{}]:
            self.assertIn("error",self.native_settings_save(changes),str(changes))
        self.assertFalse(list((Path(self.directory.name)/"data/finarchy").glob("settings-*.json")))
        self.assertEqual(self.writes,[])

    def test_native_settings_merge_preserves_fresh_values_and_rejects_stale_edits(self):
        self.prepare_stored_preferences()
        before=self.call("profile",{"action":"get"})["result"]["clientSettings"]
        self.assertTrue(self.native_settings_save({"seekBack":20},before)["result"]["ok"])
        result=self.native_settings_save({"defaultVolume":42},before)["result"]["clientSettings"]
        self.assertEqual(result["seekBack"],20)
        self.assertIn("changed",self.native_settings_save({"defaultVolume":45},before)["error"]["message"])
        self.assertEqual(self.writes,[])

    def test_native_settings_do_not_overwrite_corrupt_future_large_or_symlink_files(self):
        self.prepare_stored_preferences()
        self.native_settings_save({"defaultVolume":42})
        path=next((Path(self.directory.name)/"data/finarchy").glob("settings-*.json"))
        for data in [b"broken",json.dumps({"version":2,"values":{}}).encode(),b"x"*65537,json.dumps({"version":1,"values":{"unknown":True}}).encode()]:
            path.write_bytes(data)
            self.assertTrue(self.call("profile",{"action":"get"})["result"]["clientSettingsError"])
            self.assertIn("error",self.native_settings_save({"defaultVolume":12},{"defaultVolume":42}))
            self.assertEqual(path.read_bytes(),data)
        path.unlink();target=path.parent/"untouched";target.write_text("private fixture");path.symlink_to(target)
        self.assertIn("error",self.native_settings_save({"defaultVolume":12},{"defaultVolume":42}))
        self.assertEqual(target.read_text(),"private fixture")
        self.assertEqual(self.writes,[])

    def test_native_settings_scope_isolates_accounts(self):
        self.prepare_stored_preferences();self.native_settings_save({"defaultVolume":42})
        scope=self.call("status")["result"]["seerrScope"]
        self.assertRegex(scope, r"^[0-9a-f]{64}$")
        self.crash_backend();path=Path(self.directory.name)/"config/finarchy/config.json"
        config=json.loads(path.read_text());config["userId"]="other";path.write_text(json.dumps(config));self.start_backend()
        self.assertEqual(self.call("status")["result"]["clientSettings"]["defaultVolume"],80)
        self.assertNotEqual(self.call("status")["result"]["seerrScope"],scope)
        self.crash_backend();config["userId"]="abcdef";path.write_text(json.dumps(config));self.start_backend()
        self.assertEqual(self.call("status")["result"]["clientSettings"]["defaultVolume"],42)
        self.assertEqual(self.call("status")["result"]["seerrScope"],scope)
        self.assertEqual(self.writes,[])

    def test_native_profile_details_and_permissions(self):
        p = self.call("profile", {"action":"get"})["result"]
        self.assertEqual(p["user"]["Id"], "abcdef")
        self.assertEqual(p["configuration"]["SubtitleMode"], "Smart")
        self.assertTrue(p["policy"]["IsAdministrator"])
        self.assertTrue(p["canEdit"])
        self.assertFalse(p["canResetPassword"])
        self.assertIn("/UserImage?userId=abcdef", p["imageUrl"])
        self.assertNotIn("PasswordHash", json.dumps(p))
        self.assertNotIn("test-token", json.dumps(p))
        self.assertEqual(self.writes, [])
        for action in ["image.delete","password.change","password.reset"]:
            self.assertIn("Confirm", self.call("profile", {"action":action})["error"]["message"])
        self.policy["IsAdministrator"] = False
        self.assertFalse(self.call("profile", {"action":"get"})["result"]["canEdit"])
        self.assertIn("cannot edit", self.call("profile", {"action":"image.delete","confirmed":True})["error"]["message"])
        self.assertIn("currently signed-in", self.call("profile", {"action":"image.delete","userId":"another-user","confirmed":True})["error"]["message"])
        self.assertEqual(self.writes, [])

    def test_native_password_change_validation_and_privacy(self):
        args={"action":"password.change","confirmed":True,"currentPassword":"old-test-password","newPassword":"new-test-password","confirmPassword":"different"}
        self.assertIn("do not match", self.call("profile", args)["error"]["message"])
        self.assertEqual(self.writes, [])
        args["confirmPassword"] = args["newPassword"]
        args["currentPassword"] = ""
        self.assertIn("current password", self.call("profile", args)["error"]["message"])
        args["currentPassword"] = "wrong-test-password"
        rejected=self.call("profile", args)
        self.assertIn("Check your current password", rejected["error"]["message"])
        self.assertNotIn("new-test-password", json.dumps(rejected))
        args["currentPassword"] = "old-test-password"
        result=self.call("profile", args)
        self.assertTrue(result["result"]["ok"])
        self.assertNotIn("new-test-password", json.dumps(result))
        self.assertEqual(self.writes[-1][1], "/Users/Password?userId=abcdef")
        self.assertFalse(self.writes[-1][2]["ResetPassword"])

    def test_native_password_reset_requires_explicit_removal(self):
        args={"action":"password.reset","confirmed":True,"removePassword":True}
        self.assertIn("not available", self.call("profile", args)["error"]["message"])
        self.policy.update(IsAdministrator=False, EnableUserPreferenceAccess=True)
        self.assertTrue(self.call("profile", {"action":"get"})["result"]["canResetPassword"])
        self.assertIn("not available", self.call("profile", {**args,"removePassword":False})["error"]["message"])
        self.assertEqual(self.writes, [])
        self.assertTrue(self.call("profile", args)["result"]["ok"])
        self.assertFalse(self.call("profile", {"action":"get"})["result"]["requiresCurrentPassword"])
        self.assertEqual(self.writes[-1][2], {"ResetPassword":True})

    def test_native_profile_avatar_upload_and_delete(self):
        image=Path(self.directory.name)/"avatar.png"
        image.write_bytes(b"\x89PNG\r\n\x1a\nexample")
        self.assertTrue(self.call("profile", {"action":"image.upload","path":str(image),"confirmed":True})["result"]["ok"])
        self.assertEqual(base64.b64decode(self.writes[-1][2]), image.read_bytes())
        self.assertIn("new-avatar", self.call("profile", {"action":"get"})["result"]["imageUrl"])
        self.assertTrue(self.call("profile", {"action":"image.delete","confirmed":True})["result"]["ok"])
        self.assertEqual(self.call("profile", {"action":"get"})["result"]["imageUrl"], "")

    def test_admin_policy_save_merges_fresh_server_state(self):
        self.policy.update(EnableRemoteAccess=True, AuthenticationProviderId="provider", PasswordResetProviderId="reset", FutureServerField=7)
        profile=self.call("profile", {"action":"get"})["result"]
        self.assertTrue(profile["canEditPolicy"])
        self.assertTrue(any(f["key"]=="EnableContentDownloading" for f in profile["policyFields"]))
        self.policy["FutureServerField"] = 9
        self.policy["EnableRemoteAccess"] = False  # unrelated concurrent update
        params={"action":"policy.save","confirmed":True,"changes":{"EnableContentDownloading":False,"MaxActiveSessions":3,"LoginAttemptsBeforeLockout":-1},"expected":profile["policy"]}
        self.assertTrue(self.call("profile", params)["result"]["ok"])
        method,path,body=self.writes[-1]
        self.assertEqual((method,path),("POST","/Users/abcdef/Policy"))
        self.assertFalse(body["EnableContentDownloading"])
        self.assertEqual(body["MaxActiveSessions"],3)
        self.assertEqual(body["LoginAttemptsBeforeLockout"],-1)
        self.assertEqual(body["FutureServerField"],9)
        self.assertFalse(body["EnableRemoteAccess"])
        self.assertEqual(body["AuthenticationProviderId"],"provider")

    def test_policy_requires_confirmation_and_current_administrator(self):
        expected=self.call("profile", {"action":"get"})["result"]["policy"]
        params={"action":"policy.save","changes":{"EnableContentDownloading":False},"expected":expected}
        self.assertIn("Confirm",self.call("profile",params)["error"]["message"])
        self.policy.update(IsAdministrator=False,EnableUserPreferenceAccess=True)
        p=self.call("profile",{"action":"get"})["result"]
        self.assertFalse(p["canEditPolicy"])
        self.assertEqual(p["policyFields"],[])
        self.assertIn("Only administrators",self.call("profile",{**params,"confirmed":True})["error"]["message"])
        self.assertEqual(self.writes,[])

    def test_policy_protects_self_and_server_managed_fields(self):
        self.policy.update(IsDisabled=False,InvalidLoginAttemptCount=2,AuthenticationProviderId="provider",PasswordResetProviderId="reset")
        expected=self.call("profile", {"action":"get"})["result"]["policy"]
        for changes in [{"IsAdministrator":False},{"IsDisabled":True},{"InvalidLoginAttemptCount":0},{"AuthenticationProviderId":"wrong-provider"},{"PasswordResetProviderId":"wrong-reset"},{"NotAPermission":True}]:
            self.assertIn("error",self.call("profile",{"action":"policy.save","confirmed":True,"changes":changes,"expected":expected}))
        self.assertEqual(self.writes,[])

    def test_policy_rejects_stale_fields_and_invalid_types(self):
        expected=self.call("profile", {"action":"get"})["result"]["policy"]
        params={"action":"policy.save","confirmed":True,"expected":expected}
        for changes in [{"EnableContentDownloading":"false"},{"MaxActiveSessions":-1},{"MaxActiveSessions":1.5},{"RemoteClientBitrateLimit":2147483648},{"LoginAttemptsBeforeLockout":-2},{"EnabledFolders":["bad-id"]},{"BlockedTags":[3]},{"SyncPlayAccess":"bad"},{"BlockUnratedItems":["bad"]}]:
            self.assertIn("error",self.call("profile",{**params,"changes":changes}))
        self.policy["EnableContentDownloading"]=False
        self.assertIn("changed on Jellyfin",self.call("profile",{**params,"changes":{"EnableContentDownloading":True}})["error"]["message"])
        self.assertEqual(self.writes,[])

    def test_policy_lists_limits_and_access_schedules(self):
        self.policy.update(MaxParentalRating=15,SyncPlayAccess="None")
        expected=self.call("profile", {"action":"get"})["result"]["policy"]
        changes={"MaxParentalRating":None,"BlockedTags":["private"],"EnabledFolders":["0123456789abcdef0123456789abcdef"],"SyncPlayAccess":"JoinGroups","BlockUnratedItems":["Movie"],"AccessSchedules":[{"DayOfWeek":"Everyday","StartHour":8.5,"EndHour":23}]}
        args={"action":"policy.save","confirmed":True,"expected":expected,"changes":changes}
        self.assertTrue(self.call("profile",args)["result"]["ok"])
        self.assertIsNone(self.policy["MaxParentalRating"])
        self.assertEqual(self.policy["AccessSchedules"][0]["StartHour"],8.5)
        count=len(self.writes)
        expected=self.call("profile", {"action":"get"})["result"]["policy"]
        for schedule in [{"DayOfWeek":"Never","StartHour":1,"EndHour":2},{"DayOfWeek":"Everyday","StartHour":20,"EndHour":5},{"DayOfWeek":"Everyday","StartHour":0,"EndHour":25},{"UserId":"0123456789abcdef0123456789abcdef","DayOfWeek":"Everyday","StartHour":1,"EndHour":2},{"Id":999,"DayOfWeek":"Everyday","StartHour":1,"EndHour":2}]:
            self.assertIn("error",self.call("profile",{**args,"expected":expected,"changes":{"AccessSchedules":[schedule]}}))
        self.assertEqual(len(self.writes),count)

    def test_native_profile_rejects_unsafe_uploads(self):
        image=Path(self.directory.name)/"bad.svg"
        image.write_text("<svg><image href='file:///private'/></svg>")
        self.assertIn("Choose a PNG", self.call("profile", {"action":"image.upload","path":str(image),"confirmed":True})["error"]["message"])
        self.assertIn("regular local", self.call("profile", {"action":"image.upload","path":self.directory.name,"confirmed":True})["error"]["message"])
        image.write_bytes(b"\x89PNG\r\n\x1a\n" + b"x"*(10*1024*1024))
        self.assertIn("too large", self.call("profile", {"action":"image.upload","path":str(image),"confirmed":True})["error"]["message"])
        self.assertEqual(self.writes, [])

    def test_account_response_is_bounded(self):
        self.account_name = "x" * 300000
        self.assertIn("too large", self.call("account")["error"]["message"])
        self.assertEqual(self.writes, [])

    def test_live_tv_is_excluded_from_recently_added_for_all_accounts(self):
        self.views.append({"Id":"live","Name":"Any name","CollectionType":"LiVeTv"})
        self.latest_extras=[{"Id":"channel","Name":"Channel","Type":"TvChannel"},{"Id":"program","Name":"Program","Type":"TvProgram"}]
        for administrator in (True,False):
            self.policy["IsAdministrator"]=administrator
            self.requests.clear()
            home=self.call("home")["result"]
            live=next(s for s in home["libraries"] if s["id"]=="live")
            self.assertFalse(live["recentlyAdded"])
            self.assertEqual(live["items"],[])
            self.assertFalse(any("ParentId=live" in path for path in self.requests))
            movies=next(s for s in home["libraries"] if s["id"]=="aaa")
            self.assertTrue(movies["recentlyAdded"])
            self.assertEqual([i["id"] for i in movies["items"]],["abc"])
        self.assertEqual(self.writes,[])

    def test_server_branding_uses_public_name_and_bounded_png_without_credentials(self):
        result=self.call("branding")["result"]
        self.assertEqual(result["name"],self.branding_name)
        self.assertEqual(base64.b64decode(result["logo"].split(",",1)[1]),self.logo_bytes)
        self.assertTrue(all(token is None for token in self.public_tokens))
        self.assertNotIn("CustomCss",json.dumps(result))
        self.assertNotIn("test-logo.png",json.dumps(result))
        self.assertEqual(self.writes,[])

    def test_server_branding_keeps_name_when_no_usable_logo_exists(self):
        for css in ("", ".other {background:url('/test-logo.png')}", ".pageTitleWithDefaultLogo {background:url('http://other.invalid/logo.png')}"):
            self.branding_css=css
            self.assertEqual(self.call("branding")["result"],{"name":self.branding_name,"logo":""})
        self.branding_css=".pageTitleWithDefaultLogo {background:url('/test-logo.png')}"
        for payload in (b"<svg><script>bad()</script></svg>", b'x'*(512*1024+1)):
            self.logo_bytes=payload
            self.assertEqual(self.call("branding")["result"]["logo"],"")

    def test_branding_retains_last_logo_on_transient_failures_but_clears_removed_artwork(self):
        good=self.call("branding")["result"]["logo"]
        self.logo_status=503
        result=self.call("branding")["result"]
        self.assertEqual(result["logo"],good)
        self.assertTrue(result["logoUnavailable"])
        self.branding_status=503
        self.assertEqual(self.call("branding")["result"]["logo"],good)
        self.branding_status=200;self.branding_css=""
        self.assertEqual(self.call("branding")["result"]["logo"],"")
        self.branding_status=503
        self.assertEqual(self.call("branding")["result"]["logo"],"")

    def test_branding_cache_survives_restart_but_not_identity_change(self):
        self.process.stdin.close();self.process.wait(timeout=5);self.process.stdout.close()
        path=Path(self.directory.name)/"config/finarchy/config.json"
        config=json.loads(path.read_text());config["serverId"]=self.server_public_id;path.write_text(json.dumps(config))
        self.start_backend()
        good=self.call("branding")["result"]["logo"]
        self.assertTrue(good)
        self.process.stdin.close();self.process.wait(timeout=5);self.process.stdout.close()
        self.logo_status=503;self.start_backend()
        self.assertEqual(self.call("branding")["result"]["logo"],good)
        self.public_info_status=503
        self.assertEqual(self.call("branding")["result"]["logo"],good)
        self.public_info_status=200
        self.server_public_id="different-server"
        self.assertIn("identity",self.call("branding")["error"]["message"])

    def test_branding_cache_is_scoped_to_route_and_account(self):
        self.assertTrue(self.call("branding")["result"]["logo"])
        self.logo_status=503
        path=Path(self.directory.name)/"config/finarchy/config.json"
        original=json.loads(path.read_text())
        for change in ({"userId":"different-user"},{"server":self.remote_address()}):
            self.process.stdin.close();self.process.wait(timeout=5);self.process.stdout.close()
            path=Path(self.directory.name)/"config/finarchy/config.json"
            config=dict(original);config.update(change);path.write_text(json.dumps(config))
            self.start_backend()
            self.assertEqual(self.call("branding")["result"]["logo"],"")

    def test_branding_cache_refuses_symlinks_and_oversized_data(self):
        self.call("branding")
        cache=next((Path(self.directory.name)/"data/finarchy").glob("branding-*.json"))
        sentinel=cache.with_name("sentinel");sentinel.write_text("do not overwrite")
        cache.unlink();cache.symlink_to(sentinel)
        self.logo_status=503
        self.assertEqual(self.call("branding")["result"]["logo"],"")
        self.logo_status=200
        self.assertTrue(self.call("branding")["result"]["logo"])
        self.assertEqual(sentinel.read_text(),"do not overwrite")
        cache.unlink();cache.write_text("x"*(3*1024*1024));self.logo_status=503
        self.assertEqual(self.call("branding")["result"]["logo"],"")
        for preserved in ('{"version":2}', '{broken-json'):
            cache.write_text(preserved);self.logo_status=200
            self.assertTrue(self.call("branding")["result"]["logo"])
            self.assertEqual(cache.read_text(),preserved)
            self.logo_status=503
            self.assertEqual(self.call("branding")["result"]["logo"],"")

    def test_branding_rejects_redirects_and_wrong_server_identity(self):
        self.logo_status=302
        self.assertEqual(self.call("branding")["result"]["logo"],"")
        self.assertFalse(any("must-not-follow" in p for p in self.requests))
        self.branding_status=302
        self.assertEqual(self.call("branding")["result"]["name"],self.branding_name)
        self.call("server",{"action":"save","local":self.address,"remote":self.remote_address()})
        self.server_public_id="other-server"
        self.assertIn("identity",self.call("branding")["error"]["message"])

    def test_home_browse_and_embedded_playback(self):
        # Saved fixture identity must match its fresh /Users/Me reply.
        self.profile_user["Id"]="abcdef"
        self.assertTrue(self.call("status")["result"]["configured"])
        home = self.call("home")["result"]
        self.assertEqual(len(home["libraries"]), 2)
        self.assertEqual(home["libraries"][1]["items"], [])
        self.assertEqual(home["continue"][0]["title"], "<b>Movie</b>")
        self.assertTrue(any("GroupItems=true" in url for url in self.requests))
        self.assertIn("/Images/Backdrop", home["continue"][0]["landscapeImages"][0])
        items = self.call("library", {"parentId": "aaa"})["result"]["items"]
        self.assertEqual(items[0]["progress"], 20)
        self.assertFalse(items[0]["isFolder"])
        self.assertIn("error", self.call("library", {"parentId": "aaa&unsafe=1"}))
        playback = self.call("play", {"itemId": "abc", "title": "Movie", "positionTicks": 200000000})["result"]
        self.assertEqual(playback["positionMs"], 20000)
        self.local_media(playback["url"])
        self.assertIn("/Videos/abc/stream?static=true", self.requests[-1])
        self.assertEqual(self.call("status")["result"]["playing"]["itemId"], "abc")
        self.assertFalse(self.call("stop")["result"]["playing"])
        self.assertIsNone(self.call("status")["result"]["playing"])

    def test_poster_user_data_uses_current_user_response_and_defaults_false(self):
        self.profile_user["Id"] = "abcdef"
        self.movie["UserData"] = {"Played": True, "IsFavorite": False}
        home = self.call("home")["result"]
        self.assertTrue(home["continue"][0]["played"])
        self.assertFalse(home["continue"][0]["favorite"])
        self.assertTrue(home["libraries"][0]["items"][0]["played"])
        self.movie.update(Type="Episode", UserData={"Played": False, "IsFavorite": True})
        episode = self.call("library", {"parentId": "aaa"})["result"]["items"][0]
        self.assertFalse(episode["played"])
        self.assertTrue(episode["favorite"])
        self.movie["UserData"] = {"Played": "true", "IsFavorite": None}
        unknown = self.call("library", {"parentId": "aaa"})["result"]["items"][0]
        self.assertFalse(unknown["played"])
        self.assertFalse(unknown["favorite"])
        self.movie.pop("UserData")
        missing = self.call("library", {"parentId": "aaa"})["result"]["items"][0]
        self.assertFalse(missing["played"])
        self.assertFalse(missing["favorite"])
        self.assertTrue(any("/Users/abcdef/Items" in path for path in self.requests))
        self.assertFalse(self.writes)

    def test_episode_codes_are_zero_padded_without_inventing_missing_numbers(self):
        self.profile_user["Id"]="abcdef"
        self.movie.update(Type="Episode",SeriesName="")
        for season,episode,code in [(3,1,"S03E01"),(3,2,"S03E02"),(0,1,"S00E01"),(12,123,"S12E123")]:
            self.movie.update(ParentIndexNumber=season,IndexNumber=episode)
            self.assertEqual(self.call("library",{"parentId":"aaa"})["result"]["items"][0]["episodeCode"],code)
        for season,episode in [(None,1),(3,None),(-1,1),(3,-1)]:
            self.movie.update(ParentIndexNumber=season,IndexNumber=episode)
            self.assertIsNone(self.call("library",{"parentId":"aaa"})["result"]["items"][0]["episodeCode"])
        self.movie.update(Type="Movie",ParentIndexNumber=3,IndexNumber=1)
        self.assertIsNone(self.call("library",{"parentId":"aaa"})["result"]["items"][0]["episodeCode"])
        self.assertFalse(self.writes)

    def test_cinema_timeline_uses_lazy_signed_images_and_valid_chapters(self):
        sheet=dict(Width=160,Height=90,TileWidth=2,TileHeight=2,ThumbnailCount=10,Interval=10000)
        self.movie.update(Trickplay={"abc":{"160":sheet}},Chapters=[
            dict(Name="<b>Start</b>",StartPositionTicks=0,ImageTag="private-tag",ImagePath="/private/file"),
            dict(Name="bad",StartPositionTicks=-1),dict(Name="Part two",StartPositionTicks=500000000),
            dict(StartPositionTicks=500000000),dict(StartPositionTicks=1000000000)])
        timeline=self.call("play",{"itemId":"abc"})["result"]["timeline"]
        self.assertEqual([x["ms"] for x in timeline["chapters"]],[0,50000])
        self.assertNotIn("private",json.dumps(timeline))
        self.assertFalse(any("Trickplay/" in path or "Images/Chapter" in path for path in self.requests))
        urls=timeline["trickplay"]["urls"]
        self.assertEqual(len(urls),3)
        self.assertEqual(self.local_media(urls[1]),self.logo_bytes)
        self.assertIn("/Videos/abc/Trickplay/160/1.jpg?mediaSourceId=abc", self.requests)
        self.assertEqual(self.local_media(timeline["chapters"][0]["image"]),self.logo_bytes)
        self.local_media(urls[1].replace("/1.jpg","/2.jpg"),404)
        self.call("stop")
        self.call("logout")
        self.local_media(urls[1],404)

    def test_cinema_rejects_malformed_and_wrong_edition_sheets(self):
        sheet=dict(Width=320,Height=180,TileWidth=10,TileHeight=10,ThumbnailCount=42,Interval=5000)
        self.movie["Trickplay"]={"def":{"320":sheet},"abc":{"320":dict(sheet,Interval=0),
            "640":dict(sheet,Width=640,TileWidth=9999)}}
        self.movie["Chapters"]=[dict(Name="a"*900,StartPositionTicks=n*10000) for n in range(500)]
        result=self.call("play",{"itemId":"abc"})["result"]["timeline"]
        self.assertIsNone(result["trickplay"])
        self.assertEqual(len(result["chapters"]),128)
        self.assertEqual(len(result["chapters"][0]["name"]),120)

    def test_cinema_settings_are_local_and_opt_in(self):
        defaults=self.call("profile",{"action":"get"})["result"]["clientSettings"]
        self.assertFalse(defaults["ambientLight"] or defaults["trailerAutoplay"])
        changes=dict(ambientLight=True,trailerAutoplay=True,cinematicMotion=False,seekPreviews=False)
        self.assertIn("error",self.native_settings_save({"trailerAutoplay":"true"}))
        saved=self.native_settings_save(changes)["result"]["clientSettings"]
        self.assertEqual({key:saved[key] for key in changes},changes)
        self.assertFalse(self.writes)

    def test_cinema_edition_rechecks_source_and_keeps_paths_private(self):
        self.movie["MediaSources"].append(dict(Id="def",Name="Extended",Container="mkv",
            Path="/private/film",RunTimeTicks=1230000000,MediaStreams=[
                dict(Type="Video",Height=2160,Codec="hevc"),
                dict(Type="Subtitle",Index=7,Codec="subrip",DisplayTitle="Version two")]))
        choice={"itemId":"abc","editionId":"def"}
        detail=self.call("details",choice)["result"]
        self.assertEqual(detail["editions"][1]["label"],"Extended · 2160p")
        self.assertEqual((detail["container"],detail["subtitles"][0]["index"]),("mkv",7))
        self.assertNotIn("/private",json.dumps(detail))
        self.assertIn("error",self.call("play",dict(choice,subtitleIndex=2)))
        play=self.call("play",dict(choice,subtitleIndex=7))["result"]
        self.assertEqual((play["editionId"],play["durationMs"]),("def",123000))
        self.local_media(play["url"])
        self.assertEqual(parse_qs(urlsplit(self.requests[-1]).query)["mediaSourceId"],["def"])
        self.call("stop")
        self.movie["MediaSources"].pop()
        for action in ("play","details"):
            self.assertIn("error",self.call(action,choice))

    def test_cinema_related_titles_and_attributed_scores(self):
        self.spotlight=[]
        self.movie["ImageTags"]["Logo"]="logo"
        self.movie["ProviderRatings"]={"Imdb":8.4,"Tmdb":11,"RottenTomatoes":82}
        detail=self.call("details",{"itemId":"abc"})["result"]
        self.assertEqual([r["name"] for r in detail["ratings"]],["IMDb","Rotten Tomatoes"])
        self.assertEqual(detail["people"][0]["id"],"ddd")
        self.assertNotIn("test-token",detail["logo"])
        self.assertIn("/Items/abc/Images/Logo?",detail["logo"])
        self.related=[self.movie,dict(Id="def",Name="Other",Type="Movie"),dict(Id="DEF",Type="Movie"),
                      dict(Id="abc?token",Type="Series"),dict(Id="bbb",Type="Episode")]
        for p in ({"itemId":"abc"},{"itemId":"abc","personId":"ddd"}):
            titles=self.call("relatedTitles",p)["result"]["items"]
            self.assertEqual([r["id"] for r in titles],["def"])
        self.assertIn("PersonIds=ddd",self.requests[-1])
        self.assertIn("error",self.call("relatedTitles",dict(itemId="abc",personId="ddd&UserId=bbb")))
        self.assertFalse(self.writes)

    def test_cinema_preview_uses_only_local_trailers_and_never_reports(self):
        params=dict(itemId="abc")
        self.local_trailers=[dict(Type="Movie",Id="def",MediaType="Video")]
        self.assertIn("error",self.call("preview",params))
        self.local_trailers[0].update(Type="Trailer",Path="https://invalid.invalid/not-used")
        self.policy["EnableMediaPlayback"]=False
        self.assertIn("error",self.call("preview",params))
        self.policy["EnableMediaPlayback"]=True
        url=self.call("preview",params)["result"]["url"]
        self.assertEqual(self.local_media(url),b"fixture")
        self.assertEqual(self.requests[-1],"/Videos/def/stream?static=true")
        self.call("closePreview",dict(url=url))
        self.local_media(url,404)
        self.assertFalse(self.session_reports)
        play=self.call("play",params)["result"]
        self.assertIn("error",self.call("preview",params))
        self.call("closePreview",dict(url=url))
        self.local_media(play["url"])
        self.call("stop")

    def test_details_and_series_children(self):
        self.profile_user["Id"]="abcdef"
        item = self.call("details", {"itemId": "abc"})["result"]
        self.assertEqual(item["originalTitle"], "Original movie")
        self.assertEqual(item["overview"], self.movie["Overview"])
        self.assertEqual(item["communityRating"], 7.5)
        self.assertEqual(item["people"][0]["name"], "A Director")
        self.assertEqual(item["subtitles"][0]["label"], "Greek - SRT - External")
        self.assertNotIn("Path", item["streams"][0])
        series = self.call("details", {"itemId": "eee"})["result"]
        self.assertEqual(len(series["children"]), 1)
        self.assertIn("error", self.call("details", {"itemId": "bad?query=1"}))

    def test_subtitle_preview_greek_and_permission(self):
        track=self.movie["MediaSources"][0]["MediaStreams"][1]
        track["Language"]="el-GR"
        args={"itemId":"abc","editionId":"abc","index":2}
        self.caption_bytes=("WEBVTT\n\n"+"00:01.000 --> 00:03.500\n<i>Καλημέρα</i>\n\n"*5).encode("cp1253")
        self.assertIn("error",self.call("subtitlePreview",args))
        self.native_settings_save({"repairGreek":True})
        for data in (self.caption_bytes,self.caption_bytes.decode("latin1").encode(),self.caption_bytes.decode("cp1253").encode()):
            self.caption_bytes=data
            rows=self.call("subtitlePreview",args)["result"]["cues"]
            self.assertEqual([x["text"] for x in rows],["Καλημέρα"]*3)
        self.assertIsNone(self.call("status")["result"]["playing"])
        self.requests.clear()
        for patch in ({"editionId":"ddd"},{"index":0},{"index":-1},{"itemId":"../abc"}):
            self.assertIn("error",self.call("subtitlePreview",{**args,**patch}))
        self.policy["EnableMediaPlayback"]=False
        self.assertIn("error",self.call("subtitlePreview",args))
        self.assertFalse(any("/Subtitles/" in path for path in self.requests))
        self.assertFalse(self.writes)

    def test_subtitle_forced_within_language(self):
        tracks=self.movie["MediaSources"][0]["MediaStreams"]
        tracks[1].update(Language="gre",IsForced=False)
        tracks[2].update(Language="Ελληνικά",IsForced=True)
        self.native_settings_save({"autoSubtitles":True,"preferForced":True})
        self.assertEqual(self.call("details",{"itemId":"abc"})["result"]["selectedSubtitle"],3)
        tracks[2]["Language"]="eng"
        self.assertEqual(self.call("details",{"itemId":"abc"})["result"]["selectedSubtitle"],2)
        self.assertFalse(self.writes)

    def test_subtitle_tracks_and_safe_webvtt(self):
        self.assertIn("error", self.call("subtitle", {"itemId": "abc", "index": 2}))
        play = self.call("play", {"itemId": "abc", "subtitleIndex": 2})["result"]
        self.assertEqual(play["selectedSubtitle"], 2)
        self.assertEqual(play["subtitles"][1]["nativeIndex"], 0)
        result = self.call("subtitle", {"itemId": "abc", "index": 2})["result"]
        self.assertEqual(result["cues"], [{"start": 1000, "end": 3500, "text": "Γεια σου & hello"}])
        self.assertTrue(any("/Videos/abc/abc/Subtitles/2/0/Stream.vtt" in url for url in self.requests))
        self.assertIn("error", self.call("subtitle", {"itemId": "def", "index": 2}))
        self.assertIn("error", self.call("subtitle", {"itemId": "abc", "index": 999}))
        self.call("stop")
        self.assertIn("error", self.call("subtitle", {"itemId": "abc", "index": 2}))

    def test_explicit_favorite_action(self):
        result = self.call("userData", {"itemId": "abc", "kind": "favorite", "enabled": True})
        self.assertTrue(result["result"]["IsFavorite"])
        self.assertTrue(self.favorite)
        self.call("userData", {"itemId": "abc", "kind": "favorite", "enabled": False})
        self.assertFalse(self.favorite)
        self.assertIn("error", self.call("userData", {"itemId": "abc", "kind": "delete", "enabled": True}))

    def action(self, action, **params):
        return self.call("itemAction", {"itemId": "abc", "action": action, **params})

    def test_complete_poster_menu_and_permissions(self):
        commands = self.action("menu")["result"]["commands"]
        self.assertEqual([v["id"] for v in commands], ["collection", "playlist", "download", "link", "delete", "metadata", "images", "subtitles", "identify", "info", "refresh"])
        self.assertEqual(self.writes, [])
        self.policy = {"IsAdministrator":False, "EnableContentDownloading":False, "EnableSubtitleManagement":False}
        commands = self.action("menu")["result"]["commands"]
        self.assertFalse(any(v["id"] in ["metadata", "images", "subtitles", "identify", "refresh", "download"] for v in commands))
        self.assertIn("error", self.action("metadata.save", confirmed=True, fields={"Name":"No access"}))
        self.assertEqual(self.writes, [])

    def test_server_mutations_require_confirmation(self):
        for action in ["delete", "refresh", "metadata.save", "images.set", "images.upload", "images.delete", "images.reorder", "subtitles.delete", "subtitles.upload", "subtitles.download", "identify.apply", "collection.add", "playlist.add", "download"]:
            self.assertIn("error", self.action(action), action)
        self.assertEqual(self.writes, [])
        self.assertFalse(self.deleted)

    def test_metadata_edit_and_refresh(self):
        fields = self.action("metadata.get")["result"]["fields"]
        self.assertEqual(fields["Name"], "<b>Movie</b>")
        self.assertNotIn("Path", fields)
        self.assertIn("error", self.action("metadata.save", confirmed=True, fields={"Path":"/unsafe"}))
        result = self.action("metadata.save", confirmed=True, fields={"Name":"Updated movie", "Genres":["Drama", "Action"]})
        self.assertNotIn("error", result)
        self.assertEqual(self.movie["Name"], "Updated movie")
        self.assertEqual(self.movie["OriginalTitle"], "Original movie")
        self.assertNotIn("error", self.action("refresh", confirmed=True))
        self.assertIn("replaceAllImages=false", self.writes[-1][1])

    def test_collections_playlists_identification_and_copy(self):
        self.assertIn("items", self.action("collection.list")["result"])
        self.assertNotIn("error", self.action("collection.add", targetId="aaa", confirmed=True))
        self.assertEqual(self.writes[-1][1], "/Collections/aaa/Items?ids=abc")
        self.assertNotIn("error", self.action("playlist.add", name="New playlist", confirmed=True))
        self.assertEqual(self.writes[-1][2]["Ids"], ["abc"])
        self.assertFalse(self.writes[-1][2]["IsPublic"])
        result = self.action("identify.search", name="Movie", year=2026)["result"]["results"][0]
        self.assertEqual(result["ProviderIds"]["Tmdb"], "123")
        self.assertNotIn("error", self.action("identify.apply", result=result, confirmed=True))
        self.assertIn("replaceAllImages=false", self.writes[-1][1])
        self.assertIn("error", self.action("stream"))
        self.assertEqual(self.action("link")["result"]["url"], self.address + "/web/index.html#!/details?id=abc")

    def test_image_management(self):
        images = self.action("images.get")["result"]["images"]
        self.assertIn("/Items/abc/Images/Primary/0", images[0]["url"])
        self.assertNotIn("Path", images[0])
        self.assertEqual(len(self.action("images.search", imageType="Primary")["result"]["images"]), 1)
        self.assertNotIn("error", self.action("images.set", imageType="Primary", url="https://example.invalid/image.jpg", confirmed=True))
        self.assertIn("imageUrl=https%3A%2F%2F", self.writes[-1][1])
        image = Path(self.directory.name) / "selected.png"
        image.write_bytes(b"example PNG bytes")
        self.assertNotIn("error", self.action("images.upload", imageType="Primary", path=str(image), confirmed=True))
        self.assertEqual(self.writes[-1][2], base64.b64encode(image.read_bytes()).decode())
        self.assertNotIn("error", self.action("images.delete", imageType="Primary", index=0, confirmed=True))
        self.assertEqual(self.writes[-1][:2], ("DELETE", "/Items/abc/Images/Primary/0"))
        self.assertIn("error", self.action("images.set", imageType="Primary", url="file:///etc/passwd", confirmed=True))

    def test_subtitle_management(self):
        self.assertEqual(len(self.action("subtitles.get")["result"]["tracks"]), 2)
        self.assertIn("error", self.action("subtitles.search", language="../unsafe"))
        results = self.action("subtitles.search", language="ell")["result"]["results"]
        self.assertNotIn("error", self.action("subtitles.download", subtitleId=results[0]["Id"], confirmed=True))
        self.assertIn("provider%2Fsubtitle", self.writes[-1][1])
        subtitle = Path(self.directory.name) / "selected.srt"
        subtitle.write_text("1\n00:00:01,000 --> 00:00:02,000\nΓεια\n")
        self.assertNotIn("error", self.action("subtitles.upload", path=str(subtitle), language="ell", forced=True, hearingImpaired=True, confirmed=True))
        body = self.writes[-1][2]
        self.assertEqual(base64.b64decode(body["Data"]), subtitle.read_bytes())
        self.assertTrue(body["IsForced"])
        self.assertIn("error", self.action("subtitles.delete", index=3, confirmed=True))
        self.assertNotIn("error", self.action("subtitles.delete", index=2, confirmed=True))
        self.assertEqual(self.writes[-1][:2], ("DELETE", "/Videos/abc/Subtitles/2"))

    def test_download_limit_preserves_overwrite_destination(self):
        destination = Path(self.directory.name) / "existing.mkv"
        destination.write_bytes(b"keep")
        self.download_length = 32 * 1024**3 + 1
        self.download_release = threading.Event()
        result = self.action("download",path=str(destination),confirmed=True,overwrite=True)
        self.assertTrue(result["result"]["started"])
        self.download_release.set()
        while True:
            event = json.loads(self.process.stdout.readline())
            if event.get("method") == "task.finished":
                self.assertIn("32 GiB",event["params"]["error"])
                break
        self.assertEqual(destination.read_bytes(),b"keep")
        self.assertFalse(list(destination.parent.glob(".finarchy-*.part")))

    def test_explicit_delete_and_atomic_download(self):
        destination = Path(self.directory.name) / "download.mkv"
        result = self.action("download", path=str(destination), confirmed=True)
        self.assertTrue(result["result"]["started"])
        for _ in range(100):
            if destination.exists():
                break
            time.sleep(0.02)
        self.assertEqual(destination.read_bytes(), b"mock movie bytes")
        self.assertIn("error", self.action("download", path=str(destination), confirmed=True))
        self.assertNotIn("error", self.action("delete", confirmed=True))
        self.assertTrue(self.deleted)

    def test_shutdown_preserves_active_playback_and_download(self):
        self.profile_user["Id"] = "abcdef"
        playing = self.call("play", {"itemId": "abc"})["result"]
        result = self.call("shutdown")
        self.assertIn("Stop playback", result["error"]["message"])
        self.call("stop", {"playSessionId": playing["playSessionId"]})

        self.download_release = threading.Event()
        destination = Path(self.directory.name) / "download-before-shutdown.mkv"
        self.assertTrue(self.action("download", path=str(destination), confirmed=True)["result"]["started"])
        try:
            result = self.call("shutdown")
            self.assertIn("downloads to finish", result["error"]["message"])
            self.assertIsNone(self.process.poll())
        finally:
            self.download_release.set()

        while json.loads(self.process.stdout.readline()).get("method") != "task.finished":
            continue
        self.assertEqual(destination.read_bytes(), b"mock movie bytes")
        self.assertTrue(self.call("shutdown")["result"]["shuttingDown"])
        self.assertEqual(self.process.wait(timeout=5), 0)


if __name__ == "__main__":
    unittest.main()
