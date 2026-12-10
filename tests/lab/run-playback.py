#!/usr/bin/env python3
"""Real playback against the explicitly approved local lab; private logs/state only.

Requires a running marked lab, credentials.json and prepared playback-items.json.
Never installs/reloads the desktop plugin or reads its real saved profile.
"""
import argparse
import json
import os
from pathlib import Path
import signal
import subprocess
import time
import urllib.request

REPO = Path(__file__).resolve().parents[2]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--platform", choices=["offscreen", "wayland"], default="offscreen")
parser.add_argument("--scenario", choices=["playback", "recovery", "direct-recovery", "hls-recovery", "expired", "endurance"], default="playback")
parser.add_argument("--recovery-action", choices=["retry", "discard"], default="retry")
parser.add_argument("--lab-root", type=Path, default=Path.home() / ".local/share/finarchy-validation-lab")
parser.add_argument("--endurance-seconds", type=int, default=1800, help="120..1800; shorter runs are smoke tests, not 30-minute evidence")
parser.add_argument("--endurance-quality", choices=["direct", "480p"], default="direct", help="explicit endurance preset; 480p is real HLS, direct remains the default")
args = parser.parse_args()
if args.endurance_quality != "direct" and args.scenario != "endurance":
    parser.error("--endurance-quality requires --scenario endurance")
if args.scenario == "endurance" and (args.platform != "wayland" or not 120 <= args.endurance_seconds <= 1800):
    parser.error("endurance requires Wayland and 120..1800 real-time seconds")
if args.recovery_action != "retry" and args.scenario != "recovery":
    parser.error("--recovery-action discard requires --scenario recovery")
def native_desktop_state():
    monitors = json.loads(subprocess.check_output(["hyprctl", "monitors", "-j"], timeout=5))
    # Agent workers may not themselves belong to a logind session ("self").
    # Inspect the explicitly inherited desktop session and verify its owner/state.
    session = os.environ.get("XDG_SESSION_ID", "")
    if not session or not session.isalnum():
        raise RuntimeError("explicit desktop session unavailable")
    text = subprocess.check_output(["loginctl", "show-session", session, "-p", "LockedHint", "-p", "User", "-p", "Active"], text=True, timeout=5)
    state = dict(line.split("=", 1) for line in text.splitlines() if "=" in line)
    if state.get("User") != str(os.getuid()) or state.get("Active") != "yes" or state.get("LockedHint") not in ("yes", "no"):
        raise RuntimeError("active owned desktop session unavailable")
    return {"monitors": len(monitors), "awakeMonitors": sum(bool(m.get("dpmsStatus")) and not m.get("disabled", False) for m in monitors), "locked": state["LockedHint"] == "yes"}


native_before = None
if args.scenario == "endurance":
    try:
        native_before = native_desktop_state()
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError):
        parser.error("cannot verify an awake, unlocked desktop for native capture")
    if native_before["locked"] or not native_before["awakeMonitors"]:
        parser.error("native endurance requires an awake, unlocked display; no automatic wake/unlock or idle-setting changes")
root = args.lab_root.resolve()
assert json.loads((root / ".finarchy-lab").read_text())["project"] == "finarchy-validation-lab"
credentials = json.loads((root / "credentials.json").read_text())
assert credentials["url"] == "http://127.0.0.1:18096"


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        raise RuntimeError("lab redirects are not allowed")


opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())
with opener.open(credentials["url"] + "/System/Info/Public", timeout=5) as response:
    assert json.load(response)["Id"] == credentials["serverId"], "wrong lab server"
container = json.loads(subprocess.check_output(["docker", "inspect", "finarchy-validation-lab-jellyfin-1"]))[0]
assert container["Config"]["Labels"]["com.docker.compose.project"] == "finarchy-validation-lab"
assert container["State"]["Running"] and container["HostConfig"]["ReadonlyRootfs"]
assert set(container["NetworkSettings"]["Networks"]) == {"finarchy-validation-lab_sandbox"}
assert all(Path(m["Source"]).parent == root for m in container["Mounts"] if m["Type"] == "bind")
network = json.loads(subprocess.check_output(["docker", "network", "inspect", "finarchy-validation-lab_sandbox"]))[0]
assert network["Internal"] is True
items = json.loads((root / "operations/playback-items.json").read_text())
assert items["serverId"] == credentials["serverId"]
os.umask(0o077)
work = root / "runs" / (time.strftime("%Y%m%d-%H%M%S") + "-" + args.platform)
work.mkdir(parents=True, exist_ok=False)
if native_before is not None:
    (work / "native-desktop-before.private.json").write_text(json.dumps(native_before))
fault_proxy = None
server = credentials["url"]
direct_probe = args.scenario == "direct-recovery"
if args.scenario in ("recovery", "direct-recovery", "hls-recovery"):
    from fault_proxy import LabFaultProxy
    control = work / "faults.json"
    control.write_text('{"rejectStop":false}\n')
    fault_proxy = LabFaultProxy(server, control, direct_probe=direct_probe)
    server = fault_proxy.address
home = work / "home"
home.mkdir()
guards = work / "guards"
guards.mkdir()
secret = guards / "secret-tool"
secret.write_text("#!/bin/sh\nexit 1\n")
secret.chmod(0o755)
env = {**os.environ, "HOME": str(home), "XDG_CONFIG_HOME": str(home / "config"),
       "XDG_DATA_HOME": str(home / "data"), "XDG_CACHE_HOME": str(home / "cache"),
       "PATH": str(guards) + ":" + os.environ["PATH"], "FINARCHY_BIN": str(REPO / "target/release/finarchy"),
       "FINARCHY_WATCH_PROGRESS": "1", "QT_QPA_PLATFORM": args.platform,
       "FINARCHY_LAB_AUDIT_PREFIX": "expired" if args.scenario == "expired" else "discard",
       "FINARCHY_LAB_TOKEN_HELPER": str(REPO / "tests/lab/owned_token.py"), "FINARCHY_LAB_LOGIN_INPUT": str(work / "login.private.json"),
       "FINARCHY_LAB_CONTAINER_ID": container["Id"], "FINARCHY_LAB_HLS_PROBE": str(REPO / "tests/lab/hls_probe.py"),
       "FINARCHY_LAB_HLS_STATE": str(work / "hls-state.private.json"),
       "FINARCHY_LAB_RECOVERY_ACTION": args.recovery_action, "FINARCHY_LAB_JOURNAL_PROBE": str(REPO / "tests/lab/journal_snapshot.py"),
       "FINARCHY_LAB_ENDURANCE_QUALITY": args.endurance_quality, "FINARCHY_LAB_ENDURANCE_PROBE": str(REPO / "tests/lab/endurance_probe.py"),
       "FINARCHY_LAB_DIRECT_PROBE": "1" if direct_probe else "0",
       "FINARCHY_LAB_SERVER": server, "FINARCHY_LAB_ENDURANCE_SECONDS": str(args.endurance_seconds), "FINARCHY_LAB_FAULTS": str(work / "faults.json"),
       "FINARCHY_LAB_OUTPUT": str(work), "FINARCHY_LAB_MOVIE": items["movieId"], "FINARCHY_LAB_EPISODE1": items["episode1"],
       "FINARCHY_LAB_EPISODE2": items["episode2"], "QT_FORCE_STDERR_LOGGING": "1",
       "NO_PROXY": "127.0.0.1,localhost", "QT_FFMPEG_PROTOCOL_WHITELIST": "file,http,tcp,crypto,data"}
for key in ["DBUS_SESSION_BUS_ADDRESS", "HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "http_proxy", "https_proxy", "all_proxy"]:
    env.pop(key, None)
if args.platform == "offscreen":
    env["QT_QUICK_BACKEND"] = "software"
request = {"jsonrpc": "2.0", "id": "seed", "method": "login", "params": {
    "server": server, "user": credentials["viewer"]["username"], "password": credentials["viewer"]["password"]}}
seed = subprocess.run([env["FINARCHY_BIN"]], input=json.dumps(request) + "\n", env=env,
                      capture_output=True, text=True, timeout=60, check=True)
assert "error" not in json.loads(seed.stdout), "isolated lab login failed"
if args.scenario == "expired":
    control_home = work / "control-home"
    control_home.mkdir()
    control_env = {**env, "HOME": str(control_home), "XDG_CONFIG_HOME": str(control_home / "config"),
                   "XDG_DATA_HOME": str(control_home / "data"), "XDG_CACHE_HOME": str(control_home / "cache")}
    control_seed = subprocess.run([env["FINARCHY_BIN"]], input=json.dumps(request) + "\n", env=control_env,
                                  capture_output=True, text=True, timeout=60, check=True)
    assert "error" not in json.loads(control_seed.stdout), "independent lab login failed"
    (work / "login.private.json").write_text(json.dumps({"server": server, "user": credentials["viewer"]["username"],
                                                       "password": credentials["viewer"]["password"]}))
if args.scenario == "hls-recovery":
    (work / "hls-state.private.json").write_text('{"action":"baseline","finalPosition":0}')
if args.scenario == "endurance" or direct_probe:
    (work / "endurance-state.private.json").write_text('{"action":"baseline","finalPosition":0}')
for module in ["Commons", "services"]:
    (work / module).symlink_to(Path("/usr/share/omarchy/shell") / module)
(work / "ui").symlink_to(REPO / "ui")
kit = Path("/usr/share/omarchy/shell/Ui")
if args.platform == "offscreen":
    (work / "Ui").mkdir()
    for source in kit.iterdir():
        (work / "Ui" / source.name).symlink_to(source)
    (work / "Ui/KeyboardPanel.qml").unlink()
    (work / "Ui/KeyboardPanel.qml").symlink_to(REPO / "tests/keyboard-panel-offscreen.qml")
else:
    (work / "Ui").symlink_to(kit)
(work / "shell.qml").write_text((REPO / ("tests/lab/" + args.scenario + ".qml")).read_text())
focus = None
if args.platform == "wayland":
    focus = json.loads(subprocess.check_output(["hyprctl", "activewindow", "-j"]))
resources = []
with (work / "runtime.private.log").open("w") as log:
    process = subprocess.Popen(["quickshell", "--no-color", "-p", str(work / "shell.qml")],
                               env=env, stdout=log, stderr=log, start_new_session=True)
    try:
        if args.scenario == "endurance":
            from resource_sample import sample
            started = time.monotonic()
            deadline = started + args.endurance_seconds + 120
            while process.poll() is None:
                if time.monotonic() > deadline:
                    raise subprocess.TimeoutExpired("owned endurance client", args.endurance_seconds + 120)
                metric = sample(process.pid)
                metric["elapsedSeconds"] = round(time.monotonic() - started, 2)
                try:
                    metric["nativeDesktop"] = native_desktop_state()
                except (OSError, ValueError, RuntimeError, subprocess.SubprocessError):
                    metric["nativeDesktop"] = {"error": "desktop state unavailable"}
                try:
                    stats = json.loads(subprocess.check_output(["docker", "stats", "--no-stream", "--format", "{{json .}}", container["Id"]], timeout=10))
                    metric["labContainer"] = {k: stats[k] for k in ("CPUPerc", "MemUsage", "PIDs", "NetIO")}
                except (OSError, ValueError, subprocess.SubprocessError, KeyError):
                    metric["labContainer"] = {"error": "resource sample unavailable"}
                resources.append(metric)
                (work / "resources.private.json").write_text(json.dumps(resources, indent=2) + "\n")
                try:
                    process.wait(timeout=30)
                except subprocess.TimeoutExpired:
                    pass
        else:
            process.wait(timeout=480)
    except (subprocess.TimeoutExpired, KeyboardInterrupt):
        process.terminate()
        try:
            process.wait(timeout=15)
        except subprocess.TimeoutExpired:
            os.killpg(process.pid, signal.SIGKILL)
            process.wait()
if focus and focus.get("address"):
    clients = json.loads(subprocess.check_output(["hyprctl", "clients", "-j"]))
    if any(c["address"] == focus["address"] for c in clients):
        subprocess.run(["hyprctl", "eval", 'hl.dispatch(hl.dsp.focus({window="address:' + focus["address"] + '"}))'],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
if fault_proxy:
    fault_proxy.close()
text = (work / "runtime.private.log").read_text()
# Full Qt/FFmpeg logs may contain authenticated media URLs: NEVER publish them.
results = [json.loads(line.split("LAB_RESULT: ", 1)[1]) for line in text.splitlines() if "LAB_RESULT: " in line]
checks = [line.split("LAB_OK: ", 1)[1] for line in text.splitlines() if "LAB_OK: " in line]
failures = [line.split("LAB_FAIL: ", 1)[1] for line in text.splitlines() if "LAB_FAIL: " in line]
runtime_errors = sum(any(pattern in line for pattern in ["TypeError", "ReferenceError", "Binding loop", "Cannot assign", "Unable to assign", "Failed to load configuration"]) for line in text.splitlines())
if fault_proxy and not direct_probe and fault_proxy.rejected == 0:
    failures.append("fault injection did not reject a real Stopped request")
if args.scenario == "hls-recovery" and fault_proxy.rejected_media == 0:
    failures.append("fault injection did not reject a real native HLS media request")
if direct_probe:
    if not {"recover", "persistent", "cancel", "replace"} <= fault_proxy.direct_stalls or not fault_proxy.rejected_direct:
        failures.append("proxy did not exercise each Direct Play interruption and reject its persistent retry")
    if "recover" not in fault_proxy.direct_ranges:
        failures.append("proxy did not serve a new nonzero byte range after interruption")
from frame_check import generated_picture
frame_results = {}
frame_names = ["hls-fault-playing", "hls-fault-resumed", "hls-fault-direct"] if args.scenario == "hls-recovery" else ["expired-playing", "expired-resumed"] if args.scenario == "expired" else ["endurance-start", "endurance-end"] if args.scenario == "endurance" else (["discard-playing"] if args.recovery_action == "discard" else ["recovery-resumed"]) if args.scenario == "recovery" else ["direct-initial-paused", "hls-initial-paused-480p", "hls-initial-paused-720p", "hls-initial-paused-1080p", "hls-audio-paused"]
if direct_probe:
    frame_names = ["direct-reconnected"]
# The software scene graph used offscreen does not render Qt video textures.
# Keep its state checks, but require real rendered-pixel evidence on native Wayland.
for name in frame_names if args.platform == "wayland" else []:
    try:
        frame_results[name] = generated_picture(work / (name + ".png"))
        if frame_results[name]["passed"]:
            checks.append("rendered generated picture: " + name)
        else:
            failures.append("missing rendered generated picture: " + name)
    except (OSError, ValueError, subprocess.SubprocessError):
        failures.append("could not inspect rendered picture: " + name)
resource_summary = {}
if resources:
    warm = next((m for m in resources if m["elapsedSeconds"] >= 180), resources[-1])
    last = resources[-1]
    resource_summary = {"samples": len(resources), "warmRssKiB": warm["rssKiB"], "lastRssKiB": last["rssKiB"],
                        "peakRssKiB": max(m["rssKiB"] for m in resources), "warmFds": warm["fds"], "lastFds": last["fds"],
                        "lastProcessCount": len(last["processes"]), "elapsedSeconds": last["elapsedSeconds"]}
    steady = [m for m in resources if m["elapsedSeconds"] >= warm["elapsedSeconds"]]
    resource_summary.update(steadyPeakRssKiB=max(m["rssKiB"] for m in steady), steadyPeakFds=max(m["fds"] for m in steady))
    if any(m["rssKiB"] > warm["rssKiB"] + 128 * 1024 or m["fds"] > warm["fds"] + 16 for m in steady):
        failures.append("endurance resources exceeded the documented warm-up growth allowance")
discard_cleanup = {}
if args.scenario == "recovery" and args.recovery_action == "discard" and results and not results[-1]["failures"] and not failures and not runtime_errors and process.returncode == 0:
    from discard_cleanup import cleanup_owned_discard
    try:
        discard_cleanup = cleanup_owned_discard(home, work, credentials["url"], server, credentials["serverId"], items["movieId"], opener)
        checks.append("only the run-owned server session was released without changing watch data")
    except (OSError, ValueError, KeyError, RuntimeError) as error:
        (work / "discard-cleanup.private.log").write_text(repr(error) + "\n")
        failures.append("owned Discard-session cleanup failed; inspect private evidence")
expired_cleanup = {}
if args.scenario == "expired" and results and not results[-1]["failures"] and not failures and not runtime_errors and process.returncode == 0:
    cleanup = subprocess.run(["python3", str(REPO / "tests/lab/owned_token.py"), "cleanup"], env=env,
                             capture_output=True, text=True, timeout=60)
    (work / "expired-cleanup.private.log").write_text(cleanup.stdout + cleanup.stderr)
    if cleanup.returncode == 0:
        expired_cleanup = json.loads(cleanup.stdout)
        checks.append("only both run-owned test tokens were released after successful final save")
    else:
        failures.append("owned expired-login cleanup failed; inspect private evidence")
hls_cleanup = {}
if args.scenario == "hls-recovery" and results and not results[-1]["failures"] and not failures and not runtime_errors and process.returncode == 0:
    state = json.loads((work / "hls-state.private.json").read_text())
    state["action"] = "cleanup"
    (work / "hls-state.private.json").write_text(json.dumps(state))
    cleanup = subprocess.run(["python3", str(REPO / "tests/lab/hls_probe.py")], env=env, capture_output=True, text=True, timeout=60)
    (work / "hls-cleanup.private.log").write_text(cleanup.stdout + cleanup.stderr)
    if cleanup.returncode == 0:
        hls_cleanup = json.loads(cleanup.stdout)
        checks.append("post-client-exit own session, journal, final server sample and encoder cleanup verified")
    else:
        failures.append("HLS cleanup verification failed; inspect private evidence, no forced cleanup attempted")
endurance_cleanup = {}
direct_cleanup = {}
if (args.scenario == "endurance" or direct_probe) and results and not results[-1]["failures"] and not failures and not runtime_errors and process.returncode == 0:
    state = json.loads((work / "endurance-state.private.json").read_text())
    state["action"] = "cleanup"
    (work / "endurance-state.private.json").write_text(json.dumps(state))
    cleanup = subprocess.run(["python3", str(REPO / "tests/lab/endurance_probe.py")], env=env, capture_output=True, text=True, timeout=60)
    cleanup_log = "direct-cleanup.private.log" if direct_probe else "endurance-cleanup.private.log"
    (work / cleanup_log).write_text(cleanup.stdout + cleanup.stderr)
    if cleanup.returncode == 0:
        if direct_probe:
            direct_cleanup = json.loads(cleanup.stdout)
            checks.append("post-exit Direct Play session, final server position and empty journal verified")
        else:
            endurance_cleanup = json.loads(cleanup.stdout)
            checks.append("post-exit endurance own-session, final-save, journal and observed-encoder verification")
    else:
        failures.append("playback post-exit verification failed; inspect private evidence, no forced cleanup")
report = {"enduranceQuality": args.endurance_quality if args.scenario == "endurance" else None, "enduranceCleanup": endurance_cleanup, "platform": args.platform, "hlsCleanup": hls_cleanup, "rejectedMedia": fault_proxy.rejected_media if fault_proxy else 0, "expiredCleanup": expired_cleanup, "discardCleanup": discard_cleanup, "recoveryAction": args.recovery_action if args.scenario == "recovery" else None, "resources": resource_summary, "scenario": args.scenario, "frames": frame_results, "frameValidation": "native colour-bar pixels" if args.platform == "wayland" else "NOT RUN: software scene graph does not render video textures", "rejectedStops": fault_proxy.rejected if fault_proxy else 0, "checksPassed": checks, "failures": failures, "qmlRuntimeErrors": runtime_errors,
           "summary": results[-1] if results else {"error": "test did not finish; inspect private log"},
           "processExit": process.returncode, "scope": "disposable lab only; actual backend/App/Qt playback"}
if direct_probe:
    report["directRecovery"] = {"stalls": sorted(fault_proxy.direct_stalls), "rangedReopens": sorted(fault_proxy.direct_ranges),
                                "rejectedReopens": fault_proxy.rejected_direct, "cleanup": direct_cleanup}
(work / "report.json").write_text(json.dumps(report, indent=2) + "\n")
print(json.dumps(report, indent=2))
print("Private evidence directory:", work)
raise SystemExit(0 if results and not results[-1]["failures"] and not failures and not runtime_errors and process.returncode == 0 else 1)
