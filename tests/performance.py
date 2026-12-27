"""Reproducible, isolated Home and artwork workload. No saved account needed."""
import json
import os
import statistics
import threading
import time
from pathlib import Path

from protocol import ProtocolTest


def benchmark():
    if not Path(os.environ["FINARCHY_TEST_BIN"]).is_file():
        raise SystemExit("Set FINARCHY_TEST_BIN to the backend under test")
    fixture = ProtocolTest()
    fixture.setUp()
    try:
        fixture.views = [dict(Id=f"{i+16:x}", Name=f"Library {i}") for i in range(9)]
        handler = fixture.server.RequestHandlerClass
        get = handler.do_GET
        lock = threading.Lock()
        active = peak = 0

        def delayed(request):
            nonlocal active, peak
            with lock:
                active += 1
                peak = max(active, peak)
            try:
                time.sleep(0.040)
                get(request)
            finally:
                with lock:
                    active -= 1

        handler.do_GET = delayed
        fixture.call("status")
        homes, details = [], []
        for _ in range(5):
            start = time.perf_counter()
            home = fixture.call("home")["result"]
            homes.append(time.perf_counter() - start)
            assert [v["id"] for v in home["libraries"]] == [v["Id"] for v in fixture.views]
            assert all(v["items"] for v in home["libraries"])
            start = time.perf_counter()
            detail = fixture.call("details", {"itemId": "abc"})["result"]
            details.append(time.perf_counter() - start)
        art = next(url for url in detail["images"] if "/Images/Primary?" in url)
        start = time.perf_counter()
        for _ in range(10):
            assert fixture.local_media(art) == fixture.logo_bytes
        print(json.dumps({
            "home_ms_median": round(statistics.median(homes) * 1000, 1),
            "details_rpc_ms_median": round(statistics.median(details) * 1000, 1),
            "peak_requests": peak,
            "ten_art_reads_ms": round((time.perf_counter() - start) * 1000, 1),
            "art_upstream_requests": sum("/Images/Primary?" in url for url in fixture.requests),
            "backend_peak_rss_kib": int(next(line.split()[1] for line in
                Path(f"/proc/{fixture.process.pid}/status").read_text().splitlines()
                if line.startswith("VmHWM:"))),
        }))
    finally:
        fixture.tearDown()


if __name__ == "__main__":
    benchmark()
