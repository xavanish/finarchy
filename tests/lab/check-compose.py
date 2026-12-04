#!/usr/bin/env python3
"""Validate Compose isolation offline: no pull, container creation or daemon calls."""
import json
import os
from pathlib import Path
import subprocess
import tempfile

COMPOSE = Path(__file__).with_name("compose.yaml")
with tempfile.TemporaryDirectory(prefix="finarchy-lab-definition-") as temporary:
    root = Path(temporary)
    for name in ["config", "cache", "media"]:
        (root / name).mkdir()
    env = {**os.environ, "FINARCHY_LAB_ROOT": str(root), "FINARCHY_LAB_UID": "1000",
           "FINARCHY_LAB_GID": "1000", "FINARCHY_LAB_IMAGE": "jellyfin/jellyfin@sha256:" + "0" * 64}
    definition = json.loads(subprocess.check_output(
        ["docker", "compose", "-f", str(COMPOSE), "config", "--format", "json"], env=env))
    assert set(definition["services"]) == {"jellyfin"}
    service = definition["services"]["jellyfin"]
    assert service["user"] == "1000:1000"
    assert service["read_only"] is True and service["restart"] == "no"
    assert service["cap_drop"] == ["ALL"]
    assert service["security_opt"] == ["no-new-privileges:true"]
    assert float(service["cpus"]) == 2 and int(service["mem_limit"]) == 2 * 1024 ** 3
    assert int(service["memswap_limit"]) == 2 * 1024 ** 3 and service["pids_limit"] == 256
    assert not service.get("ports"), "host access must use the explicit loopback-only relay"
    assert set(definition["networks"]) == {"sandbox"} and definition["networks"]["sandbox"]["internal"] is True
    assert set(service["networks"]) == {"sandbox"}
    mounts = service["volumes"]
    assert len(mounts) == 3
    for mount in mounts:
        # Compose v2 omits false/default values in JSON; v5 emits explicit false.
        # The YAML still explicitly disables host-directory creation for every bind.
        assert mount["type"] == "bind" and mount.get("bind", {}).get("create_host_path", False) is False
        assert mount["target"] in ["/config", "/cache", "/media"]
        assert Path(mount["source"]) == root / mount["target"].lstrip("/")
        if mount["target"] == "/media":
            assert mount["read_only"] is True
    assert not service.get("privileged") and not service.get("devices") and not service.get("network_mode")
print("PASS: lab Compose definition has no published ports; internal-network, non-root, resource-bounded and mount-scoped.")
print("No container/image/daemon action was performed.")
