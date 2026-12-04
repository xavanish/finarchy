#!/usr/bin/env python3
"""Host-only relay for Docker internal networks whose ports are not published.

No credential/request logging. Refuses non-lab containers, external networks and
container replacements; restart explicitly after an approved lab recreation.
"""
import asyncio
import contextlib
import json
import subprocess

NAME = "finarchy-validation-lab-jellyfin-1"
NETWORK = "finarchy-validation-lab_sandbox"
PROJECT = "finarchy-validation-lab"


def inspect():
    info = json.loads(subprocess.check_output(["docker", "inspect", NAME], stderr=subprocess.DEVNULL))[0]
    assert info["State"]["Running"], "lab container is not running"
    labels = info["Config"]["Labels"]
    assert labels["com.docker.compose.project"] == PROJECT
    assert labels["com.docker.compose.service"] == "jellyfin"
    assert set(info["NetworkSettings"]["Networks"]) == {NETWORK}
    return info["Id"], info["NetworkSettings"]["Networks"][NETWORK]["IPAddress"]


async def copy(reader, writer):
    while data := await reader.read(65536):
        writer.write(data)
        await writer.drain()
    with contextlib.suppress(OSError, RuntimeError):
        writer.write_eof()


async def main():
    expected_id, address = inspect()
    network = json.loads(subprocess.check_output(["docker", "network", "inspect", NETWORK]))[0]
    assert network["Internal"] is True, "lab must have no external network"
    slots = asyncio.Semaphore(64)

    async def handle(reader, writer):
        upstream = None
        if slots.locked():
            writer.close()
            return
        async with slots:
            try:
                current_id, current_address = await asyncio.to_thread(inspect)
                assert (current_id, current_address) == (expected_id, address), "lab replaced; restart relay"
                incoming, upstream = await asyncio.wait_for(asyncio.open_connection(address, 8096), timeout=5)
                # No idle timer: a sustained media response can legitimately have
                # no further client writes for longer than the movie's duration.
                await asyncio.gather(copy(reader, upstream), copy(incoming, writer))
            except (OSError, AssertionError, subprocess.SubprocessError, asyncio.TimeoutError):
                pass  # No requests, credentials, upstream responses or tokens in logs.
            finally:
                for stream in [writer, upstream]:
                    if stream is not None:
                        stream.close()
                        with contextlib.suppress(OSError):
                            await stream.wait_closed()

    server = await asyncio.start_server(handle, "127.0.0.1", 18096, backlog=64)
    print("Lab relay ready on http://127.0.0.1:18096 (loopback only).", flush=True)
    async with server:
        await server.serve_forever()


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        pass
