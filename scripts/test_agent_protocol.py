"""Real shell-agent compatibility tests, without Android or root."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
BASH = r'C:\Program Files\Git\bin\bash.exe' if os.name == 'nt' else 'bash'

def posix(path):
    value = str(path).replace('\\', '/')
    return '/' + value[0].lower() + value[2:] if os.name == 'nt' else value

class AgentProtocol(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.app = self.root / 'app'
        self.app.mkdir()
        self.data = self.root / 'data'
        self.script = self.root / 'echo.sh'
        self.script.write_text('printf "%s\\n" "$#"; for arg in "$@"; do printf "[%s]\\n" "$arg"; done\n', encoding='utf-8')
        (self.app / 'parasite_token').write_text('test-token')

    def tearDown(self):
        self.temp.cleanup()

    def send(self, lines):
        (self.app / 'parasite_req').write_text('\n'.join(lines) + '\n', encoding='utf-8', newline='\n')
        env = dict(os.environ, APPDIR=posix(self.app), DATADIR=posix(self.data), RDOC_SCRIPT=posix(self.script))
        subprocess.run([BASH, posix(ROOT / 'module/bin/rdoc-agent.sh'), '--once'], env=env, check=True, timeout=10)
        reply = self.app / 'parasite_res'
        return reply.read_text().splitlines() if reply.exists() else None

    def test_legacy_status_is_read_only_discovery(self):
        result = self.send(['test-token', 'status'])
        self.assertEqual(result[:3], ['test-token', '0', '1'])
        result = self.send(['test-token', 'set', 'launch_activity', ''])
        self.assertEqual(result[1], '1')
        self.assertIn('API 4', result[2])

    def test_api4_arguments_preserve_spaces_quotes_and_empty(self):
        result = self.send(['test-token', '@protocol=4', '@request=first-123', 'set', 'launch_activity', '', "name with 'quotes'.rdc"])
        self.assertEqual(result[:5], ['test-token', '@protocol=4', '@request=first-123', '0', '4'])
        self.assertEqual(result[5:], ['[set]', '[launch_activity]', '[]', "[name with 'quotes'.rdc]"])
        self.assertFalse((self.app / 'parasite_req').exists())

    def test_old_correlated_mutation_requires_upgrade(self):
        result = self.send(['test-token', '@request=second-456', 'trigger', '1'])
        self.assertEqual(result[2], '1')
        self.assertIn('API 4', result[3])

    def test_shell_is_removed_even_with_correct_api4_framing(self):
        result = self.send(['test-token', '@protocol=4', '@request=shell-id', 'shell', 'printf "SHELL_OK"; exit 7'])
        self.assertEqual(result[3], '64')
        self.assertNotIn('SHELL_OK', '\n'.join(result))

    def test_bad_token_never_executes(self):
        self.assertIsNone(self.send(['wrong-token', 'shell', 'echo forbidden']))
        self.assertFalse((self.app / 'parasite_req').exists())

if __name__ == '__main__':
    unittest.main()
