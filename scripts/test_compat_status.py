"""Regression coverage for streaming compatibility status from large layer logs."""
import json
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / 'module/bin/rdoc-compat.sh'


class CompatibilityStatusTests(unittest.TestCase):
    def status(self, records, pid='42', fork=True):
        with tempfile.TemporaryDirectory() as directory:
            log = Path(directory) / 'session.log'
            log.write_text(records)
            # Force external printf like Android mksh, so log-sized arguments fail.
            script = '''
. "$1"
printf() { /usr/bin/printf "$@"; }
first_target() { echo com.example.game; }
app_libdir() { echo /app/lib; }
deployed_layer() { echo /app/lib/libVkLayer_Parasite.so; }
_first_target_pid() { echo "$TEST_PID"; }
ls() { echo "$TEST_LOG"; }
json_escape() { printf '%s' "$1"; }
compat_value() { echo auto; }
layer_has() { [ "$TEST_FORK" = 1 ]; }
TEST_LOG=$2
TEST_PID=$3
TEST_FORK=$4
compat_status
'''
            result = subprocess.run(['sh', '-c', script, 'test', str(SOURCE), str(log), pid, '1' if fork else '0'],
                                    text=True, capture_output=True, timeout=10, check=True)
            self.assertEqual(result.stderr, '')
            return json.loads(result.stdout)

    def test_large_live_session_is_bounded_and_latest_policy_wins(self):
        records = 'RDOC 000042: filler ' + ('x' * 160000) + '\n'
        records *= 30
        records += ('RDOC 000042: PARASITE_COMPAT policy=auto vulkan=inline\n'
                    'RDOC 000042: PARASITE_COMPAT policy=legacy vulkan=short\n'
                    "RDOC 000042: VKINJECT: engine='Unity'\n"
                    'RDOC 000042: Initialised capture layer in Vulkan instance\n'
                    'RDOC 000099: PARASITE_COMPAT policy=auto vulkan=fallback\n')
        state = self.status(records)
        self.assertEqual(state['runtime_policy'], 'legacy')
        self.assertEqual(state['runtime_hook'], 'short')
        self.assertEqual(state['engine_capture'], 'observed')
        self.assertEqual(state['graphics_api'], 'vulkan')

    def test_other_process_records_cannot_complete_capture_evidence(self):
        state = self.status("RDOC 000042: VKINJECT: engine='Unity'\n"
                            'RDOC 000099: Initialised capture layer in Vulkan instance\n')
        self.assertEqual(state['engine_capture'], 'unknown')

    def test_hwui_alone_is_not_engine_capture(self):
        state = self.status("RDOC 000042: VKINJECT: engine='hwui'\n"
                            'RDOC 000042: Initialised capture layer in Vulkan instance\n')
        self.assertEqual(state['graphics_api'], 'unknown')

    def test_gles_capture(self):
        state = self.status('RDOC 000042: Initialising Android GLES layer\n'
                            'RDOC 000042: Adding OpenGLES frame capturer\n')
        self.assertEqual(state['graphics_api'], 'gles')
        self.assertEqual(state['engine_capture'], 'observed')

    def test_empty_log_and_stopped_process(self):
        self.assertEqual(self.status('')['runtime_hook'], 'unknown')
        self.assertEqual(self.status('RDOC 000042: PARASITE_COMPAT policy=auto vulkan=short\n',
                                     pid='')['runtime_hook'], 'unknown')

    def test_unconfirmed_external_cannot_report_fork_hook_support(self):
        state = self.status('RDOC 000042: PARASITE_COMPAT policy=auto vulkan=short\n', fork=False)
        self.assertEqual(state['runtime_hook'], 'unsupported')
        self.assertEqual(state['runtime_policy'], 'unsupported')
        self.assertEqual(state['effective_hook_policy'], 'unsupported')


if __name__ == '__main__':
    unittest.main()
