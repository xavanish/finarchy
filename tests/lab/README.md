# Disposable Jellyfin lab

These are opt-in tests for generated media and disposable accounts. The default CI and `make test` do not start Jellyfin or write live server state.

The [Compose file](compose.yaml) expects `FINARCHY_LAB_ROOT`, `FINARCHY_LAB_UID`, `FINARCHY_LAB_GID`, and `FINARCHY_LAB_IMAGE`. Use a new private root with `config`, `cache`, and `media` directories, an official Jellyfin image pinned to a verified digest, and no existing media or config mounts. The container runs unprivileged on an internal network. The [relay](loopback-relay.py) binds only `127.0.0.1:18096`, validates the container and network, and is started separately.

```sh
python3 tests/lab/generate-media.py --output /path/to/disposable-lab/media
docker compose --env-file /path/to/disposable-lab/lab.env -f tests/lab/compose.yaml config --quiet
```

For the run scripts, use the expected lab root (`~/.local/share/finarchy-validation-lab`), a private `.finarchy-lab` marker with `{"project":"finarchy-validation-lab"}`, and disposable `admin` and `viewer` credentials. `credentials.json` uses `url`, `serverId`, and `admin`/`viewer` objects with `userId`, `username`, `password`, and `token` as needed by each runner. The lab route must be `http://127.0.0.1:18096`; the library roots must be `/media/Movies` and `/media/Shows`. After indexing the generated library, `prepare-playback.py` adds the longer generated clip and writes the fixture IDs into the lab’s private `operations` directory.

Keep the lab and its logs, identifiers, screenshots, and tokens outside Git. Run one native test at a time in a separate Finarchy profile, with no production users, media, or server configuration.

Run `python3 tests/lab/run-playback.py --scenario direct-recovery --platform wayland`
to test a stalled Direct Play response, a successful ranged reopen, a persistent
media fault with manual Resume, and stopping or changing items during reconnect.
The proxy only interrupts the test client's media. The read-only Jellyfin check
verifies watch progress and session cleanup, including what happens when the
checkpoint is earlier than the server's resume threshold.
