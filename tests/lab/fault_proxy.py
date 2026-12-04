"""Streaming fault proxy for an already identity/mount/network-validated local lab.

No request/token logging, redirects or arbitrary upstreams. Control affects only
Stopped or HLS media on this proxy; no shared relay, Docker or host-network modifications.
"""
import http.server
import json
import threading
import urllib.error
import urllib.request


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


class LabFaultProxy:
    def __init__(self, upstream, control):
        if upstream != "http://127.0.0.1:18096":
            raise ValueError("Only the fixed local validation lab is allowed")
        owner = self
        self.rejected = 0
        self.rejected_media = 0
        self.lock = threading.Lock()
        self.opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())

        class Handler(http.server.BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def do_GET(self):
                self.forward()

            def do_POST(self):
                self.forward()

            def forward(self):
                try:
                    if not self.path.startswith("/") or self.path.startswith("//"):
                        return
                    length = int(self.headers.get("Content-Length", "0"))
                    if not 0 <= length <= 2 * 1024 * 1024:
                        return
                    body = self.rfile.read(length) if length else None
                    path = self.path.split("?", 1)[0]
                    try:
                        faults = json.loads(control.read_text())
                    except (OSError, ValueError):
                        faults = {"rejectStop": True, "rejectMedia": True}
                    media_fault = self.command == "GET" and path.lower().startswith("/videos/") and path.lower().endswith((".m3u8", ".ts", ".m4s", ".mp4")) and faults.get("rejectMedia", False)
                    if media_fault:
                        with owner.lock:
                            owner.rejected_media += 1
                        self.send_response(503); self.send_header("Content-Length", "0"); self.end_headers()
                        return
                    if path == "/Sessions/Playing/Stopped":
                        if faults.get("rejectStop", True):
                            with owner.lock:
                                owner.rejected += 1
                            self.send_response(503); self.send_header("Content-Length", "0"); self.end_headers()
                            return
                    headers = {k: v for k, v in self.headers.items() if k.lower() not in ("host", "connection", "transfer-encoding", "content-length")}
                    req = urllib.request.Request(upstream + self.path, data=body, headers=headers, method=self.command)
                    try:
                        response = owner.opener.open(req, timeout=20)
                    except urllib.error.HTTPError as error:
                        response = error
                    with response:
                        if 300 <= response.status < 400:
                            self.send_response(502); self.send_header("Content-Length", "0"); self.end_headers()
                            return
                        self.send_response(response.status)
                        for k, v in response.headers.items():
                            if k.lower() not in ("connection", "transfer-encoding", "location"):
                                self.send_header(k, v)
                        self.end_headers()
                        # Bounded memory and socket backpressure, including video/ranges.
                        while chunk := response.read(65536):
                            self.wfile.write(chunk)
                except (OSError, ValueError):
                    pass
                finally:
                    self.close_connection = True

        self.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.address = "http://127.0.0.1:" + str(self.server.server_port)
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()

    def close(self):
        self.server.shutdown()
        self.server.server_close()
        self.thread.join(timeout=3)
