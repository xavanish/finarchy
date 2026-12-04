#!/usr/bin/env python3
"""Setup regressions in a synthetic HOME/toolchain; never use the live shell."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
ID = "io.github.xavanish.finarchy"


class SetupTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="finarchy-setup-")
        self.base = Path(self.tmp.name)
        self.root = self.base / "checkout with spaces"
        (self.root / "scripts").mkdir(parents=True)
        shutil.copy2(ROOT / "scripts/finarchy-setup", self.root / "scripts/finarchy-setup")
        shutil.copy2(ROOT / "Makefile", self.root / "Makefile")
        shutil.copy2(ROOT / "Cargo.toml", self.root / "Cargo.toml")
        shutil.copy2(ROOT / "manifest.json", self.root / "manifest.json")
        self.home = self.base / "home"
        self.config = self.home / "custom-config"
        self.data = self.home / "custom-data"
        self.private = self.config / "finarchy/config.json"
        self.private.parent.mkdir(parents=True)
        self.private.write_text('{"synthetic":"must remain untouched"}')
        self.data.mkdir(parents=True)
        (self.data / "private-state").write_text("synthetic state must survive")
        self.tools = self.base / "tools"
        self.tools.mkdir()
        self.log = self.base / "commands.jsonl"
        self.enable_state = self.base / "synthetic-enable-state.json"
        self.inventory_state = self.base / "synthetic-inventory-state.json"
        self.qml = self.base / "qml"
        for module in ["QtMultimedia", "Quickshell"]:
            (self.qml / module).mkdir(parents=True)
            (self.qml / module / "qmldir").write_text("# synthetic module")
        self.plugins = self.base / "qt-plugins"
        (self.plugins / "multimedia").mkdir(parents=True)
        (self.plugins / "multimedia/libffmpegmediaplugin.so").touch()
        self.kit = self.base / "omarchy"
        (self.kit / "shell/Ui").mkdir(parents=True)
        (self.kit / "shell/Ui/KeyboardPanel.qml").touch()
        (self.kit / "shell/Commons").mkdir()
        self.env = {**os.environ, "HOME": str(self.home), "XDG_CONFIG_HOME": str(self.config),
                    "XDG_DATA_HOME": str(self.data), "PATH": str(self.tools) + ":" + os.environ["PATH"],
                    "CARGO": str(self.tools / "cargo"), "OMARCHY_PATH": str(self.kit),
                    "SETUP_LOG": str(self.log), "SETUP_QML": str(self.qml),
                    "SETUP_PLUGINS": str(self.plugins),
                    "SETUP_ENABLE_STATE": str(self.enable_state),
                    "SETUP_INVENTORY_STATE": str(self.inventory_state)}
        self.env.pop("PLUGIN_DIR", None)
        self.tool("cargo", '''import os,sys,json
from pathlib import Path
with open(os.environ['SETUP_LOG'],'a') as f:f.write(json.dumps(['cargo',*sys.argv[1:]])+'\\n')
if os.environ.get('FAIL_BUILD'):sys.exit(17)
if sys.argv[1]=='build':
 assert '--locked' in sys.argv
 out=Path(sys.argv[sys.argv.index('--target-dir')+1])/'release/finarchy'
 out.parent.mkdir(parents=True,exist_ok=True)
 out.write_text('#!/bin/sh\\nprintf "synthetic backend\\\\n"\\n');out.chmod(0o755)
''')
        self.tool("qmake6", '''import os,sys
if os.environ.get('FAIL_QMAKE_QUERY')==sys.argv[-1]:sys.exit(23)
print(os.environ['SETUP_QML' if sys.argv[-1]=='QT_INSTALL_QML' else 'SETUP_PLUGINS'])
''')
        self.tool("omarchy", '''import os,sys,json
from pathlib import Path
with open(os.environ['SETUP_LOG'],'a') as f:f.write(json.dumps(['omarchy',*sys.argv[1:]])+'\\n')
a=sys.argv[1:]
if a==['plugin','list','--json']:
 if os.environ.get('BROKEN_PLUGIN_INVENTORY'):print('not-json')
 else:
  state=Path(os.environ['SETUP_INVENTORY_STATE'])
  count=json.loads(state.read_text())['count']+1 if state.exists() else 1
  state.write_text(json.dumps({'count':count}))
  delayed=int(os.environ.get('DELAYED_DISCOVERY_POLLS','0'))
  found=count>delayed and not os.environ.get('UNDISCOVERED_PLUGIN')
  enabled=Path(os.environ['SETUP_ENABLE_STATE']).is_file()
  rows=[{'id':'io.github.xavanish.finarchy','enabled':enabled}] if found else []
  if enabled and os.environ.get('AMBIGUOUS_ENABLED_INVENTORY'):rows*=2
  print(json.dumps(rows))
elif len(a)>=2 and a[:2]==['plugin','disable'] and os.environ.get('FAIL_DISABLE'):sys.exit(18)
elif len(a)>=2 and a[:2]==['plugin','enable'] and os.environ.get('APPLY_THEN_FAIL_ENABLE'):
 Path(os.environ['SETUP_ENABLE_STATE']).write_text(json.dumps({'enabled':True}))
 sys.exit(20)
elif len(a)>=2 and a[:2]==['plugin','enable'] and os.environ.get('FAIL_ENABLE'):sys.exit(20)
elif len(a)>=2 and a[:2] in [['plugin','validate'],['plugin','enable'],['plugin','disable']]:pass
else:sys.exit(90)
''')
        self.tool("omarchy-shell", '''import os,sys,json
with open(os.environ['SETUP_LOG'],'a') as f:f.write(json.dumps(['omarchy-shell',*sys.argv[1:]])+'\\n')
assert sys.argv[1:]==['shell','rescanPlugins']
if os.environ.get('FAIL_RESCAN'):sys.exit(19)
''')
        self.tool("quickshell", "pass\n")
        self.tool("secret-tool", "pass\n")
        self.target = self.config / "omarchy/plugins" / ID

    def tool(self, name, body):
        p = self.tools / name
        p.write_text("#!/usr/bin/env python3\n" + body)
        p.chmod(0o755)

    def run_setup(self, *args, ok=True):
        result = subprocess.run([str(self.root / "scripts/finarchy-setup"), *args], env=self.env,
                                text=True, capture_output=True, timeout=15)
        if ok:
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        else:
            self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
        return result

    def events(self):
        return [json.loads(line) for line in self.log.read_text().splitlines()] if self.log.exists() else []

    def install(self):
        self.run_setup("install")

    def candidate_backend(self):
        git = ["git", "-C", str(self.root)]
        subprocess.run([*git, "init", "-q"], env=self.env, check=True)
        subprocess.run([*git, "add", "."], env=self.env, check=True)
        subprocess.run([*git, "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
                        "commit", "-qm", "Synthetic checkout"], env=self.env, check=True)
        commit = subprocess.check_output([*git, "rev-parse", "HEAD"], env=self.env, text=True).strip()
        package = self.base / "candidate package"
        package.mkdir()
        backend = package / f"finarchy-linux-x86_64-{commit}"
        backend.write_bytes(b"synthetic candidate build\n")
        self.tool("uname", "import sys\nprint('Linux' if sys.argv[1:] == ['-s'] else 'x86_64')\n")
        self.env["CARGO"] = "cargo-must-not-be-needed"
        return backend, hashlib.sha256(backend.read_bytes()).hexdigest()

    def tearDown(self):
        try:
            self.assertEqual(self.private.read_text(), '{"synthetic":"must remain untouched"}')
            self.assertEqual((self.data / "private-state").read_text(), "synthetic state must survive")
            self.assertFalse(any("restart" in part for event in self.events() for part in event))
        finally:
            self.tmp.cleanup()

    def test_check_does_not_build_install_or_touch_profile(self):
        self.run_setup("check")
        self.assertEqual(self.events(), [])
        self.assertFalse((self.root / "bin").exists())
        self.assertFalse(self.target.parent.exists())

    def test_missing_multimedia_backend_stops_before_build(self):
        (self.plugins / "multimedia/libffmpegmediaplugin.so").unlink()
        self.assertIn("FFmpeg backend", self.run_setup("install", ok=False).stderr)
        self.assertEqual(self.events(), [])

    def assert_prebuild_refusal_preserves_binary(self, diagnostic):
        binary = self.root / "bin/finarchy"
        binary.parent.mkdir(exist_ok=True)
        before = b"synthetic existing executable must survive prerequisite refusal\n"
        binary.write_bytes(before)
        binary.chmod(0o755)
        result = self.run_setup("install", ok=False)
        self.assertIn(diagnostic, result.stderr)
        self.assertEqual(binary.read_bytes(), before)
        self.assertEqual(binary.stat().st_mode & 0o777, 0o755)
        self.assertEqual(list(binary.parent.glob(".finarchy-install.*")), [])
        self.assertEqual(self.events(), [], "prerequisite failure must precede build/shell calls")
        self.assertFalse(self.target.parent.exists())

    def test_missing_quickshell_qml_preserves_existing_binary_before_build(self):
        (self.qml / "Quickshell/qmldir").unlink()
        self.assert_prebuild_refusal_preserves_binary("Quickshell QML module is missing")

    def test_missing_multimedia_qml_preserves_existing_binary_before_build(self):
        (self.qml / "QtMultimedia/qmldir").unlink()
        self.assert_prebuild_refusal_preserves_binary("Qt Multimedia QML module is missing")

    def test_missing_shell_kit_components_stop_before_build(self):
        for relative in ["shell/Ui/KeyboardPanel.qml", "shell/Commons"]:
            with self.subTest(component=relative):
                target = self.kit / relative
                is_directory = target.is_dir()
                if is_directory:
                    target.rmdir()
                else:
                    target.unlink()
                try:
                    self.assert_prebuild_refusal_preserves_binary("Omarchy shell kit is missing or too old")
                finally:
                    if is_directory:
                        target.mkdir()
                    else:
                        target.touch()

    def test_failed_qt_path_queries_stop_before_build(self):
        for query, diagnostic in [("QT_INSTALL_QML", "Cannot locate Qt QML modules"),
                                  ("QT_INSTALL_PLUGINS", "Cannot locate Qt plugins")]:
            with self.subTest(query=query):
                self.env["FAIL_QMAKE_QUERY"] = query
                self.assert_prebuild_refusal_preserves_binary(diagnostic)

    def test_relative_qt_paths_stop_before_build(self):
        for key in ["SETUP_QML", "SETUP_PLUGINS"]:
            with self.subTest(variable=key):
                before = self.env[key]
                self.env[key] = "relative/unsafe-install-path"
                try:
                    self.assert_prebuild_refusal_preserves_binary("Qt returned invalid installation paths")
                finally:
                    self.env[key] = before

    def test_install_is_locked_atomic_and_not_an_enable(self):
        self.install()
        binary = self.root / "bin/finarchy"
        self.assertTrue(os.access(binary, os.X_OK))
        self.assertEqual(binary.stat().st_mode & 0o777, 0o755)
        self.assertEqual(list(binary.parent.glob(".finarchy-install.*")), [])
        self.assertEqual([e[0] for e in self.events()], ["cargo"])
        self.assertIn("--locked", self.events()[0])
        self.assertFalse(self.target.exists())

    def test_prebuilt_installs_without_cargo_or_shell_calls(self):
        candidate, digest = self.candidate_backend()
        self.run_setup("install-prebuilt", str(candidate), digest)
        binary = self.root / "bin/finarchy"
        self.assertEqual(binary.read_bytes(), candidate.read_bytes())
        self.assertEqual(binary.stat().st_mode & 0o777, 0o755)
        self.assertEqual(self.events(), [])
        self.assertFalse(self.target.exists())

    def test_bad_prebuilt_checksum_preserves_existing_backend(self):
        candidate, digest = self.candidate_backend()
        self.run_setup("install-prebuilt", str(candidate), digest)
        candidate.write_bytes(b"changed after packaging")
        result = self.run_setup("install-prebuilt", str(candidate), digest, ok=False)
        self.assertIn("SHA-256 does not match", result.stderr)
        self.assertEqual((self.root / "bin/finarchy").read_bytes(), b"synthetic candidate build\n")
        self.assertEqual(list((self.root / "bin").glob(".finarchy-install.*")), [])

    def test_prebuilt_rejects_a_different_commit_or_edited_checkout(self):
        candidate, digest = self.candidate_backend()
        wrong_commit = candidate.with_name("finarchy-linux-x86_64-" + "0" * 40)
        shutil.copyfile(candidate, wrong_commit)
        self.assertIn("does not match this checkout commit",
                      self.run_setup("install-prebuilt", str(wrong_commit), digest, ok=False).stderr)
        (self.root / "manifest.json").write_text("{}")
        self.assertIn("Tracked files differ",
                      self.run_setup("install-prebuilt", str(candidate), digest, ok=False).stderr)
        self.assertFalse((self.root / "bin/finarchy").exists())

    def test_failed_build_preserves_installed_binary_and_profile(self):
        self.install()
        binary = self.root / "bin/finarchy"
        before = binary.read_bytes()
        self.env["FAIL_BUILD"] = "1"
        self.run_setup("install", ok=False)
        self.assertEqual(binary.read_bytes(), before)
        self.assertFalse(self.target.exists())

    def test_atomic_update_keeps_old_executable_running(self):
        (self.root / "bin").mkdir()
        binary = self.root / "bin/finarchy"
        shutil.copy2(shutil.which("sleep"), binary)
        running = subprocess.Popen([str(binary), "30"])
        try:
            self.install()
            self.assertIsNone(running.poll(), "setup killed the old backend")
            self.assertEqual(subprocess.check_output([str(binary)], text=True).strip(), "synthetic backend")
        finally:
            running.terminate()
            running.wait(timeout=5)

    def test_missing_binary_cannot_be_linked(self):
        self.assertIn("Backend is missing", self.run_setup("link", ok=False).stderr)
        self.assertFalse(self.target.parent.exists())
        self.assertEqual(self.events(), [])

    def test_link_and_unlink_respect_xdg_and_keep_state(self):
        self.install()
        self.run_setup("link")
        self.assertTrue(self.target.is_symlink())
        self.assertEqual(self.target.resolve(), self.root)
        self.assertFalse((self.home / ".config").exists())
        before = self.events()
        self.run_setup("link")
        self.assertEqual(self.events(), before, "same-checkout relink must not reload an active app")
        self.run_setup("unlink")
        self.assertFalse(self.target.is_symlink())
        self.assertIn(["omarchy", "plugin", "disable", ID], self.events())

    def test_foreign_symlink_is_never_replaced_or_disabled(self):
        self.install()
        other = self.base / "other-checkout"
        other.mkdir()
        self.target.parent.mkdir(parents=True)
        self.target.symlink_to(other)
        self.run_setup("link", ok=False)
        self.run_setup("unlink", ok=False)
        self.assertEqual(self.target.resolve(), other)
        self.assertEqual([e[0] for e in self.events()], ["cargo"])

    def test_real_directory_is_never_modified(self):
        self.install()
        self.target.mkdir(parents=True)
        sentinel = self.target / "keep"
        sentinel.write_text("untouched")
        self.run_setup("link", ok=False)
        self.run_setup("unlink", ok=False)
        self.assertEqual(sentinel.read_text(), "untouched")

    def test_disable_failure_preserves_link(self):
        self.install()
        self.run_setup("link")
        self.env["FAIL_DISABLE"] = "1"
        self.run_setup("unlink", ok=False)
        self.assertTrue(self.target.is_symlink())

    def test_rescan_failure_keeps_link_and_does_not_enable_or_restart(self):
        self.install()
        self.env["FAIL_RESCAN"] = "1"
        self.run_setup("link", ok=False)
        self.assertTrue(self.target.is_symlink())
        self.assertNotIn(["omarchy", "plugin", "enable", ID], self.events())

    def assert_discovery_refusal_never_enables(self, scenario):
        self.install()
        binary = self.root / "bin/finarchy"
        before = binary.read_bytes()
        self.env[scenario] = "1"
        result = self.run_setup("link", ok=False)
        self.assertIn("plugin discovery timed out", result.stderr)
        self.assertNotIn("Linked and enabled", result.stdout)
        self.assertEqual(self.target.resolve(), self.root)
        self.assertEqual(binary.read_bytes(), before)
        events = self.events()
        self.assertEqual(events.count(["omarchy-shell", "shell", "rescanPlugins"]), 1)
        self.assertEqual(events.count(["omarchy", "plugin", "list", "--json"]), 40)
        self.assertFalse(any(e[:3] == ["omarchy", "plugin", action]
                             for e in events for action in ["enable", "disable"]))

    def test_undiscovered_plugin_preserves_partial_link_without_enabling(self):
        self.assert_discovery_refusal_never_enables("UNDISCOVERED_PLUGIN")

    def test_malformed_inventory_never_counts_as_discovery_or_enables(self):
        self.assert_discovery_refusal_never_enables("BROKEN_PLUGIN_INVENTORY")

    def test_delayed_discovery_enables_only_after_plugin_appears(self):
        self.install()
        self.env["DELAYED_DISCOVERY_POLLS"] = "3"
        result = self.run_setup("link")
        self.assertIn("Linked and enabled " + ID, result.stdout)
        self.assertEqual(json.loads(self.inventory_state.read_text()), {"count": 4})
        self.assertEqual(self.target.resolve(), self.root)
        self.assertTrue((self.root / "bin/finarchy").is_file())
        events = self.events()
        reads = [i for i, event in enumerate(events)
                 if event == ["omarchy", "plugin", "list", "--json"]]
        enables = [i for i, event in enumerate(events)
                   if event == ["omarchy", "plugin", "enable", ID]]
        self.assertEqual(len(reads), 4)
        self.assertEqual(len(enables), 1)
        self.assertGreater(enables[0], reads[-1])
        self.assertEqual(events.count(["omarchy-shell", "shell", "rescanPlugins"]), 1)
        self.assertFalse(any(event[:3] == ["omarchy", "plugin", "disable"] for event in events))

    def test_explicit_plugin_dir_is_respected(self):
        self.install()
        override = self.base / "separate-plugins"
        self.env["PLUGIN_DIR"] = str(override)
        self.run_setup("link")
        self.assertTrue((override / ID).is_symlink())
        self.assertFalse(self.target.parent.exists())

    def test_install_refuses_symlinked_binary_directory(self):
        outside = self.base / "outside"
        outside.mkdir()
        (self.root / "bin").symlink_to(outside)
        self.run_setup("install", ok=False)
        self.assertEqual(list(outside.iterdir()), [])

    def test_help_and_invalid_arguments_have_no_side_effects(self):
        self.run_setup("--help")
        self.run_setup("bad-command", ok=False)
        self.run_setup("install", "extra", ok=False)
        self.assertEqual(self.events(), [])
        self.assertFalse(self.target.parent.exists())

    def test_foreign_dangling_link_is_preserved(self):
        self.install()
        self.target.parent.mkdir(parents=True)
        missing = self.base / "missing-checkout"
        self.target.symlink_to(missing)
        self.run_setup("link", ok=False)
        self.run_setup("unlink", ok=False)
        self.assertTrue(self.target.is_symlink())
        self.assertEqual(os.readlink(self.target), str(missing))
        self.assertEqual([e[0] for e in self.events()], ["cargo"])

    def test_enable_failure_preserves_partial_state_without_retry(self):
        self.install()
        self.env["FAIL_ENABLE"] = "1"
        result = self.run_setup("link", ok=False)
        self.assertIn("enable failed or its result is uncertain", result.stderr)
        self.assertIn("The plugin may already be enabled", result.stderr)
        self.assertIn("inspect actual plugin state before retrying", result.stderr)
        self.assertNotIn("Linked and enabled", result.stdout)
        self.assertFalse(self.enable_state.exists())
        self.assertTrue(self.target.is_symlink())
        self.assertEqual(self.events().count(["omarchy", "plugin", "enable", ID]), 1)
        self.assertNotIn(["omarchy", "plugin", "disable", ID], self.events())

    def test_applied_enable_without_ack_is_confirmed_without_rollback_or_replay(self):
        self.install()
        binary = self.root / "bin/finarchy"
        before = binary.read_bytes()
        self.env["APPLY_THEN_FAIL_ENABLE"] = "1"
        result = self.run_setup("link")
        self.assertIn("its plugin inventory confirms Finarchy is enabled", result.stdout)
        self.assertIn("Linked and enabled", result.stdout)
        self.assertEqual(self.events().count(["omarchy", "plugin", "list", "--json"]), 2)
        self.assertEqual(json.loads(self.enable_state.read_text()), {"enabled": True})
        self.assertEqual(binary.read_bytes(), before)
        self.assertEqual(self.target.resolve(), self.root)
        self.assertEqual(self.events().count(["omarchy", "plugin", "enable", ID]), 1)
        self.assertEqual(self.events().count(["omarchy-shell", "shell", "rescanPlugins"]), 1)
        self.assertNotIn(["omarchy", "plugin", "disable", ID], self.events())

    def test_ambiguous_enable_confirmation_preserves_the_link_and_reports_failure(self):
        self.install()
        self.env["APPLY_THEN_FAIL_ENABLE"] = "1"
        self.env["AMBIGUOUS_ENABLED_INVENTORY"] = "1"
        result = self.run_setup("link", ok=False)
        self.assertIn("enable failed or its result is uncertain", result.stderr)
        self.assertNotIn("Linked and enabled", result.stdout)
        self.assertEqual(self.target.resolve(), self.root)
        self.assertEqual(self.events().count(["omarchy", "plugin", "enable", ID]), 1)

    def test_acknowledged_enable_success_still_reports_success(self):
        self.install()
        result = self.run_setup("link")
        self.assertIn("Linked and enabled " + ID, result.stdout)
        self.assertNotIn("result is uncertain", result.stderr)
        self.assertEqual(self.target.resolve(), self.root)
        self.assertEqual(self.events().count(["omarchy", "plugin", "enable", ID]), 1)

    def test_failed_copy_cleans_temporary_and_preserves_old_binary(self):
        self.install()
        binary = self.root / "bin/finarchy"
        before = binary.read_bytes()
        self.tool("install", '''import sys
from pathlib import Path
Path(sys.argv[-1]).write_text('partial synthetic copy')
sys.exit(21)
''')
        self.run_setup("install", ok=False)
        self.assertEqual(binary.read_bytes(), before)
        self.assertEqual(list(binary.parent.glob(".finarchy-install.*")), [])

    def test_failed_rename_cleans_temporary_and_preserves_old_binary(self):
        self.install()
        binary = self.root / "bin/finarchy"
        before = binary.read_bytes()
        self.tool("mv", "import sys\nsys.exit(22)\n")
        self.run_setup("install", ok=False)
        self.assertEqual(binary.read_bytes(), before)
        self.assertEqual(list(binary.parent.glob(".finarchy-install.*")), [])

    def test_relative_destination_is_rejected(self):
        self.install()
        self.env["PLUGIN_DIR"] = "relative/path"
        self.run_setup("link", ok=False)
        self.assertFalse(self.target.parent.exists())

    def test_make_test_has_no_install_or_real_session_status(self):
        result = subprocess.run(["make", "-n", "test"], cwd=self.root, env=self.env,
                                text=True, capture_output=True, check=True)
        self.assertNotIn("finarchy-setup install", result.stdout)
        self.assertNotIn('"method":"status"', result.stdout)
        self.assertIn("target/release/finarchy", result.stdout)
        self.assertEqual(self.events(), [])


if __name__ == "__main__":
    unittest.main()
