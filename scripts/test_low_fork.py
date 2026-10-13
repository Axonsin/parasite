"""Offline regressions for low-fork helpers; no adb/device access."""
import json
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
LOCKS = ROOT / 'module/bin/rdoc-locks.sh'

class LowForkTests(unittest.TestCase):
    def test_start_matches_proc_without_external_helpers(self):
        with tempfile.TemporaryDirectory() as empty:
            result = subprocess.run(['sh', '-c',
                '. "$1"; PATH="$2"; process_start_read $$ || exit 1; '
                'echo "$$ $_ps_start"; IFS= read -r line < /proc/$$/stat; echo "$line"',
                'sh', str(LOCKS), empty], capture_output=True, text=True, check=True)
            actual, stat = result.stdout.splitlines()
            self.assertEqual(actual.split()[1], stat.rsplit(') ', 1)[1].split()[19])

    def test_matches_with_bash_uses_no_external_helpers_and_rejects_wrong_birth(self):
        with tempfile.TemporaryDirectory() as empty:
            result = subprocess.run(['bash', '-c',
                '. "$1"; PATH="$2"; process_start_read $$ || exit 10; birth=$_ps_start; '
                'process_matches $$ "$birth" low-fork-probe || exit 11; '
                'process_matches $$ 0 low-fork-probe && exit 12; '
                'missing=not-the-; missing=${missing}command; '
                'process_matches $$ "$birth" "$missing" && exit 13; exit 0',
                'low-fork-probe', str(LOCKS), empty], capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stderr)

    def test_json_fast_path_preserves_escaping_and_unicode(self):
        source = (ROOT / 'module/bin/rdoc-platform.sh').read_text(encoding='utf-8')
        function = source[source.index('json_escape() {'):source.index('\n# longest mount-point')]
        values = ['', 'plain/path with space.rdc', '-n', 'quote"slash\\',
                  'line\nreturn\rtab\t', '\x01\x1f', '繁體中文 é 😀']
        for value in values:
            result = subprocess.run(['sh', '-c', function + '\njson_escape "$1"',
                                     'sh', value], capture_output=True, check=True)
            self.assertEqual(json.loads(b'"' + result.stdout + b'"'), value)

    def test_decode_empty_needs_no_external_command(self):
        source = (ROOT / 'module/bin/rdoc-catalog.sh').read_text(encoding='utf-8')
        function = source[source.index('decode() {'):source.index('\ncapture_signature()')]
        with tempfile.TemporaryDirectory() as empty:
            result = subprocess.run(['sh', '-c', function + '\nPATH="$1"; decode ""',
                                     'sh', empty], capture_output=True)
            self.assertEqual((result.returncode, result.stdout, result.stderr), (0, b'', b''))

if __name__ == '__main__':
    unittest.main()
