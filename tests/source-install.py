#!/usr/bin/env python3
"""Optional real offline build/install smoke in a copied tree and temporary profile.

Requires cached Cargo dependencies, installed Rust and Qt/Omarchy prerequisites.
Does not link/enable a plugin, call live shell IPC, or read a saved Jellyfin session.
This is not a cold/second-machine desktop installation test.
"""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def checksum(path):
    return hashlib.sha256(path.read_bytes()).hexdigest() if path.is_file() else None


def main():
    installed_before = checksum(ROOT / "bin/finarchy")
    original_home = Path.home()
    with tempfile.TemporaryDirectory(prefix="finarchy-source-install-") as temporary:
        base = Path(temporary)
        checkout = base / "fresh source with spaces"
        checkout.mkdir()
        paths = subprocess.check_output(["git", "-C", str(ROOT), "ls-files", "-z"]).decode().split("\0")
        # The helper may still be untracked during its first local validation.
        for relative in sorted(set(filter(None, paths)) | {"scripts/finarchy-setup"}):
            source = ROOT / relative
            if not source.is_file():
                continue
            target = checkout / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source, target)
        home = base / "home"
        home.mkdir()
        tools = base / "guard-tools"
        tools.mkdir()
        for name in ["omarchy", "omarchy-shell", "quickshell", "secret-tool"]:
            tool = tools / name
            tool.write_text("#!/bin/sh\necho 'Forbidden shell/credential service execution during isolated install smoke' >&2\nexit 91\n")
            tool.chmod(0o755)
        env = {**os.environ, "HOME": str(home), "XDG_CONFIG_HOME": str(home / "config"),
               "XDG_DATA_HOME": str(home / "data"), "XDG_CACHE_HOME": str(home / "cache"),
               "CARGO_HOME": os.environ.get("CARGO_HOME", str(original_home / ".cargo")),
               "RUSTUP_HOME": os.environ.get("RUSTUP_HOME", str(original_home / ".rustup")),
               "CARGO_NET_OFFLINE": "true", "CARGO_BUILD_JOBS": "2",
               "PATH": str(tools) + ":" + os.environ["PATH"]}
        env.pop("PLUGIN_DIR", None)
        env.pop("DBUS_SESSION_BUS_ADDRESS", None)
        subprocess.run([str(checkout / "scripts/finarchy-setup"), "install"], env=env, check=True)
        backend = checkout / "bin/finarchy"
        request = json.dumps({"jsonrpc": "2.0", "id": "isolated-smoke", "method": "status", "params": {}}) + "\n"
        result = subprocess.run([str(backend)], input=request, env=env, text=True,
                                capture_output=True, check=True, timeout=15)
        response = json.loads(result.stdout)
        assert "error" not in response, response
        status = response["result"]
        assert status["configured"] is False and status["server"] == "" and status["playing"] is None
        assert not (home / "config/omarchy/plugins").exists()
        assert checksum(ROOT / "bin/finarchy") == installed_before, "live checkout binary changed"
        print("PASS: real offline build/atomic install in a copied source tree and isolated HOME;")
        print("fresh backend is unconfigured; live binary unchanged; shell/credential IPC guarded.")
        print("NOT PROVEN: cold dependency install, second-machine compatibility or desktop first launch.")


if __name__ == "__main__":
    main()
