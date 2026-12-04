#!/usr/bin/env python3
"""Offline capture/preflight regressions; Python + Node, no desktop/server writes.

Execute the actual QML capture/guard JavaScript with stubbed capture callbacks.
This is harness unit evidence, never native rendering or playback evidence.
"""
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

HERE = Path(__file__).resolve().parent
SOURCE = (HERE / 'endurance.qml').read_text()
CAPTURE = re.search(r'  function capture\(name\) \{.*?\n  \}', SOURCE, re.S).group()
GUARD = re.search(r'        if\(h.step<99&&h.captureBusy.*?\n        \}', SOURCE, re.S).group()


class CaptureTests(unittest.TestCase):
    def js(self, body):
        program = '''
const vm=require('node:vm'),assert=require('node:assert/strict');
const ctx={captureBusy:false,captureStarted:0,captureName:'',step:2,
  window:{visible:false,active:false},media:{position:120000},checks:[],
  console:{log:()=>{}},Date:{now:()=>100},
  Quickshell:{env:()=>'/private-fixture'}};
ctx.h=ctx;ctx.verify=(ok,label)=>ctx.checks.push(ok);
vm.createContext(ctx);
const capture=CAPTURE,guard=GUARD;
''' .replace('CAPTURE', json.dumps(CAPTURE)).replace('GUARD', json.dumps(GUARD))
        subprocess.run(['node', '-e', program + body], check=True, capture_output=True, text=True, timeout=10)

    def test_immediate_capture_rejection(self):
        self.js('''ctx.player={grabToImage:()=>false};
assert.throws(()=>vm.runInContext(capture+';capture("end")',ctx),/could not be scheduled/);
assert.equal(ctx.captureBusy,false);''')

    def test_successful_capture_and_failed_write_are_asserted(self):
        self.js('''for(const saved of [true,false]){
ctx.player={grabToImage:cb=>{cb({saveToFile:()=>saved});return true}};
vm.runInContext(capture+';capture("end")',ctx);
assert.equal(ctx.captureBusy,false);assert.equal(ctx.checks.at(-1),saved);
}''')

    def test_pending_callback_has_bounded_deadline(self):
        self.js('''ctx.player={grabToImage:()=>true};
vm.runInContext(capture+';capture("end")',ctx);assert.equal(ctx.captureBusy,true);
ctx.Date.now=()=>5100;vm.runInContext(guard,ctx);
ctx.Date.now=()=>5101;
assert.throws(()=>vm.runInContext(guard,ctx),/Native capture deadline exceeded/);
ctx.step=99;vm.runInContext(guard,ctx);''')


class PreflightTests(unittest.TestCase):
    def test_off_locked_or_disabled_display_rejected_before_lab_access(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for monitors, locked in [([{'dpmsStatus': False}], 'no'),
                                     ([{'dpmsStatus': True}], 'yes'),
                                     ([{'dpmsStatus': True, 'disabled': True}], 'no')]:
                with self.subTest(monitors=monitors, locked=locked):
                    for name, output in [('hyprctl', json.dumps(monitors)), ('loginctl', 'LockedHint='+locked+'\nUser='+str(os.getuid())+'\nActive=yes')]:
                        p = root / name
                        p.write_text('#!/usr/bin/python3\nprint(' + repr(output) + ')\n')
                        p.chmod(0o700)
                    result = subprocess.run(['python3', str(HERE / 'run-playback.py'), '--scenario', 'endurance',
                                             '--platform', 'wayland', '--lab-root', str(root / 'absent-lab')],
                                            env={**os.environ, 'XDG_SESSION_ID': 'testsession', 'PATH': str(root) + ':' + os.environ['PATH']},
                                            capture_output=True, text=True, timeout=10)
                    self.assertEqual(result.returncode, 2)
                    self.assertIn('awake, unlocked display', result.stderr)
                    self.assertNotIn('FileNotFoundError', result.stderr)

    def test_session_must_be_explicit_owned_and_active(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for uid, active, session in [(os.getuid()+1, 'yes', 'testsession'),
                                         (os.getuid(), 'no', 'testsession'),
                                         (os.getuid(), 'yes', '')]:
                with self.subTest(uid=uid, active=active, session=session):
                    for name, output in [('hyprctl', '[{"dpmsStatus":true}]'),
                                         ('loginctl', 'LockedHint=no\nUser='+str(uid)+'\nActive='+active)]:
                        p = root / name
                        p.write_text('#!/usr/bin/python3\nprint(' + repr(output) + ')\n')
                        p.chmod(0o700)
                    result = subprocess.run(['python3', str(HERE / 'run-playback.py'), '--scenario', 'endurance',
                                             '--platform', 'wayland', '--lab-root', str(root / 'absent-lab')],
                                            env={**os.environ, 'XDG_SESSION_ID': session, 'PATH': str(root)+':'+os.environ['PATH']},
                                            capture_output=True, text=True, timeout=10)
                    self.assertEqual(result.returncode, 2)
                    self.assertIn('cannot verify an awake, unlocked desktop', result.stderr)
                    self.assertNotIn('FileNotFoundError', result.stderr)


if __name__ == '__main__':
    unittest.main()
