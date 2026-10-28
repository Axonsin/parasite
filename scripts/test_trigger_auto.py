"""Auto trigger mode prefers the socket client and only falls back to the property trigger.

The floating window's live path is socket-only; auto now matches that caliber: socket first,
property only when the socket produced no capture and the layer supports it - the property
trigger's real audience is manual adb debugging. The harness re-defines the trigger helpers in
a patched copy of rdoc.sh right before dispatch, so the ordering is asserted directly.
"""
import os
import subprocess
import tempfile
import unittest
from pathlib import Path
import shutil

ROOT = Path(__file__).resolve().parents[1]

OVERRIDES = '''trigger_socket() { echo "SOCKET-ATTEMPT $1"; _trigger_locked=0; echo "LOCK-RELEASED"; [ -z "${CAPTURING_MIDWAY:-}" ] || touch "$CAPTURING_MIDWAY"; return "${TRIGGER_SOCKET_RC:-0}"; }
trigger_prop() { echo "PROP-ATTEMPT $1 $2"; }
layer_supports_prop() { [ "${LAYER_PROP:-1}" = 1 ]; }
# injected before dispatch, so this covers the calls made from inside cmd_trigger (reacquire)
# but not the silent entry lock at the top of rdoc.sh; LOCK_FAIL makes reacquire fail
operation_lock() {
  if [ -n "${LOCK_FAIL:-}" ]; then
    echo '模块正在执行其他操作，请稍后重试'; return 1
  fi
  echo "LOCK-TAKEN"; return 0
}
# a target-control worker "appears" only once the socket attempt is underway (CAPTURING_MIDWAY):
# at the entry check none exists yet, so cmd_trigger takes the non-live path like the real flow
pid_record_alive() {
  [ -n "${CAPTURING_MIDWAY:-}" ] && [ -f "$CAPTURING_MIDWAY" ] && [ "${2:-}" = rdoc-control ]
}
'''


class TriggerAutoTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.module = self.root / 'module'
        shutil.copytree(ROOT / 'module', self.module,
                        ignore=shutil.ignore_patterns('rdoc-capture', 'rdoc-trigger', 'src'))
        self.data = self.root / 'data'
        self.data.mkdir()
        (self.data / 'config.sh').write_text('targets=com.example.game\n')
        # keep every hardcoded path inside the temp tree so the host stays clean
        for name in [str(path.relative_to(self.module)) for path in (self.module / 'bin').glob('*.sh')]:
            path = self.module / name
            text = path.read_text()
            text = text.replace('/data/media/0/', f'{self.root}/data/media/0/')
            text = text.replace('/sdcard/', str(self.root / 'sdcard') + '/')
            if name == 'bin/rdoc.sh':
                text = text.replace('DATADIR=/data/adb/parasite', f'DATADIR={self.data}')
                # the dispatch case calls the helpers by name: override them in place. Other
                # functions also match 'case "$1" in', so anchor on the last one (the dispatch).
                at = text.rindex('case "$1" in')
                text = text[:at] + OVERRIDES + text[at:]
            path.write_text(text)
        self.bin = self.root / 'bin'
        self.bin.mkdir()
        stub = self.bin / 'pidof'
        stub.write_text('#!/bin/sh\necho 4242\n')
        stub.chmod(0o755)
        self.env = dict(os.environ, PATH=f'{self.bin}:{os.environ["PATH"]}')

    def tearDown(self):
        self.temp.cleanup()

    def run_script(self, *args, check=True, env=None):
        return subprocess.run(['sh', str(self.module / 'bin/rdoc.sh'), *args],
                              env=dict(self.env, **(env or {})), text=True,
                              capture_output=True, timeout=20, check=check)

    def test_auto_tries_socket_first_and_stops_there_on_success(self):
        result = self.run_script('trigger', '1', 'auto')
        self.assertIn('SOCKET-ATTEMPT 1', result.stdout)
        self.assertNotIn('PROP-ATTEMPT', result.stdout)
        # no lock re-acquisition happens on the success path (the entry lock is the real one)
        self.assertNotIn('LOCK-TAKEN', result.stdout)

    def test_auto_falls_back_to_prop_when_socket_produces_nothing(self):
        result = self.run_script('trigger', '2', 'auto', check=False,
                                 env={'TRIGGER_SOCKET_RC': '1', 'LAYER_PROP': '1'})
        self.assertEqual(result.returncode, 0)
        self.assertLess(result.stdout.index('SOCKET-ATTEMPT'),
                        result.stdout.index('PROP-ATTEMPT'))
        self.assertIn('falling back to debug.rdoc.capturenow', result.stdout)
        # the socket attempt drops operation.lock for the broker; the property fallback must
        # take it back before writing the capture nonce
        self.assertLess(result.stdout.index('LOCK-RELEASED'),
                        result.stdout.index('LOCK-TAKEN'))
        self.assertLess(result.stdout.index('LOCK-TAKEN'),
                        result.stdout.index('PROP-ATTEMPT'))

    def test_auto_skips_prop_fallback_when_the_lock_cannot_be_retaken(self):
        result = self.run_script('trigger', '1', 'auto', check=False,
                                 env={'TRIGGER_SOCKET_RC': '1', 'LAYER_PROP': '1',
                                      'LOCK_FAIL': '1'})
        self.assertEqual(result.returncode, 1)
        self.assertIn('property fallback skipped', result.stdout)
        self.assertNotIn('PROP-ATTEMPT', result.stdout)

    def test_auto_skips_prop_fallback_while_a_worker_exists(self):
        # the broker releases its admission lock right after queuing, so a request can be
        # pending before status.json even shows capturing: any verified worker blocks the
        # fallback, matching the entry live-session branch
        midway = self.root / 'capturing-midway'
        result = self.run_script('trigger', '1', 'auto', check=False,
                                 env={'TRIGGER_SOCKET_RC': '1', 'LAYER_PROP': '1',
                                      'CAPTURING_MIDWAY': str(midway)})
        self.assertEqual(result.returncode, 1)
        self.assertIn('a socket capture may still be in progress', result.stdout)
        self.assertNotIn('PROP-ATTEMPT', result.stdout)

    def test_auto_without_prop_support_fails_after_socket(self):
        result = self.run_script('trigger', '1', 'auto', check=False,
                                 env={'TRIGGER_SOCKET_RC': '1', 'LAYER_PROP': '0'})
        self.assertEqual(result.returncode, 1)
        self.assertIn('SOCKET-ATTEMPT', result.stdout)
        self.assertNotIn('PROP-ATTEMPT', result.stdout)


if __name__ == '__main__':
    unittest.main(defaultTest='TriggerAutoTests')
