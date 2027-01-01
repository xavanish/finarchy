"""Compare offline progress RPCs against a generated, private catalog."""
import hashlib
import json
import statistics
import time
from pathlib import Path

from protocol import ProtocolTest


def digest(text):
    return hashlib.sha256(text.encode()).hexdigest()


def benchmark():
    fixture = ProtocolTest()
    fixture.setUp()
    try:
        scope = digest(fixture.address + "\0abcdef")
        base = Path(fixture.directory.name) / "data/finarchy" / ("offline-" + scope)
        for i in range(250):
            item_id = f"{i:032x}"
            path = base / digest(item_id)
            path.mkdir(parents=True)
            (path / "video").write_bytes(b"x")
            item = dict(version=1, id=item_id, title=f"Fixture {i}", kind="Movie",
                        source=item_id, bytes=1, durationMs=60000, audioTracks=[],
                        subtitles=[], defaultAudio=-1, selectedSubtitle=-1, positionMs=0,
                        completed=False, baseline={}, pending=False, changedAt="", conflict=None)
            (path / "item.json").write_text(json.dumps(item))
        assert len(fixture.offline("list")["items"]) == 250
        for action in ["list", "transfers"]:
            samples = []
            for _ in range(21):
                start = time.perf_counter()
                response = fixture.offline(action)
                samples.append((time.perf_counter() - start) * 1000)
                assert response["transfers"] == []
                assert ("items" in response) == (action == "list")
            print(action, "median ms:", round(statistics.median(samples), 3),
                  "JSON bytes:", len(json.dumps(response, separators=(",", ":"))))
        assert not fixture.requests
    finally:
        fixture.tearDown()


if __name__ == "__main__":
    benchmark()
