"""Run the production launch/profile shell API with stub Android commands."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
A, B = 'com.example.a', 'com.example.b'


class LaunchTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.module = self.root / 'module'
        shutil.copytree(ROOT / 'module', self.module,
                        ignore=shutil.ignore_patterns('rdoc-capture', 'rdoc-trigger', 'src'))
        self.data = self.root / 'data'
        self.data.mkdir()
        self.config = self.data / 'config.sh'
        self.configure()
        script = self.module / 'bin/rdoc.sh'
        script.write_text(script.read_text().replace('DATADIR=/data/adb/parasite', f'DATADIR={self.data}'))
        self.bin = self.root / 'bin'
        self.bin.mkdir()
        for name, body in {
            'cmd': 'for arg do pkg=$arg; done; [ ! -f "$TEST_ROOT/no-default" ] && echo "$pkg/.Default"',
            'am': 'echo "$*" >> "$TEST_ROOT/launched"',
            'monkey': 'echo "monkey $*" >> "$TEST_ROOT/launched"',
            'pidof': 'echo 123', 'sleep': ':', 'pm': ':', 'getprop': ':',
            'settings': ':', 'logcat': ':',
        }.items():
            path = self.bin / name
            path.write_text('#!/bin/sh\n' + body + '\n')
            path.chmod(0o755)
        self.env = dict(os.environ, PATH=f'{self.bin}:{os.environ["PATH"]}', TEST_ROOT=str(self.root))

    def configure(self, legacy=''):
        self.config.write_text(f"targets='{A} {B}'\nactive_target='{A}'\nlaunch_activity='{legacy}'\n")

    def tearDown(self):
        self.tmp.cleanup()

    def run_cmd(self, *args, check=True):
        return subprocess.run(['sh', str(self.module / 'bin/rdoc.sh'), *args],
                              env=self.env, text=True, capture_output=True, timeout=10, check=check)

    def info(self, pkg=A):
        return json.loads(self.run_cmd('launch-info', pkg).stdout)

    def test_info_is_read_only_and_matches_launch(self):
        info = self.info()
        self.assertEqual(info['default_activity'], f'{A}/.Default')
        self.assertEqual(info['override_activity'], '')
        self.assertFalse((self.data / 'launch').exists())
        self.run_cmd('launch')
        self.assertEqual((self.root / 'launched').read_text().strip(), f'start -n {info["effective_activity"]}')

    def test_switching_keeps_distinct_overrides_and_clear_stays_empty(self):
        self.configure('.Legacy')
        self.run_cmd('select-target', B)  # Migrates before changing target.
        self.assertEqual(self.info(A)['override_activity'], f'{A}/.Legacy')
        self.assertEqual(self.info(B)['override_activity'], '')
        self.run_cmd('set', 'launch_activity', '.Other')
        self.assertEqual(self.info(B)['override_activity'], f'{B}/.Other')
        self.run_cmd('select-target', A)
        self.run_cmd('launch-set', A, '')
        self.run_cmd('launch-migrate')
        self.assertEqual(self.info(A)['override_activity'], '')
        self.assertEqual(self.info(B)['override_activity'], f'{B}/.Other')
        self.assertEqual((self.data / 'launch/.legacy-activity').read_text().strip(), '.Legacy')
        self.run_cmd('launch')
        self.assertIn(f'{A}/.Default', (self.root / 'launched').read_text())

    def test_mismatched_legacy_is_backed_up_and_never_used(self):
        self.configure(f'{B}/.Wrong')
        self.assertTrue(self.info()['warning'])
        self.run_cmd('launch-migrate')
        self.assertTrue(self.info()['warning'])
        self.assertEqual(self.info()['override_activity'], '')
        self.assertEqual((self.data / 'launch/.legacy-activity').read_text().strip(), f'{B}/.Wrong')
        self.run_cmd('launch-set', A, '')
        self.assertEqual(self.info()['warning'], '')
        self.run_cmd('select-target', B)
        self.assertEqual(self.info(B)['override_activity'], '')

    def test_rejects_invalid_or_cross_package_without_overwriting(self):
        self.run_cmd('launch-set', A, '.Good')
        for value in [f'{B}/.Main', f'{A}/', f'{A}/.Main/extra', '.Bad;id', '.Bad\nline', '..Bad']:
            self.assertNotEqual(self.run_cmd('launch-set', A, value, check=False).returncode, 0, value)
        self.assertEqual(self.info()['override_activity'], f'{A}/.Good')
        self.assertNotEqual(self.run_cmd('launch-set', '../outside', '.Main', check=False).returncode, 0)
        self.assertNotEqual(self.run_cmd('launch-set', 'com.missing', '.Main', check=False).returncode, 0)
        self.run_cmd('launch-set', A, 'com.engine.Main$Nested')
        self.run_cmd('launch')
        self.assertIn(f'{A}/com.engine.Main$Nested', (self.root / 'launched').read_text())

    def test_resolve_failure_reports_empty_and_preserves_monkey_fallback(self):
        (self.root / 'no-default').touch()
        self.assertEqual(self.info()['default_activity'], '')
        self.run_cmd('launch')
        self.assertIn(f'monkey -p {A}', (self.root / 'launched').read_text())

    def test_extra_arguments_are_atomic_per_target_and_legacy_set_preserves_them(self):
        extras = '--es mode "test value" --ez debug true'
        self.run_cmd('launch-set', A, '.Custom', extras)
        self.assertEqual(self.info()['extra_arguments'], extras)
        self.assertTrue(self.info()['extra_arguments_supported'])
        self.assertEqual(self.info(B)['extra_arguments'], '')
        self.run_cmd('set', 'launch_activity', '.Other')
        self.assertEqual(self.info()['extra_arguments'], extras)
        for invalid in ['--es missing', '--es key "unterminated', '-n com.other/.Main', '--user 10', '--es key one\n--ez debug true']:
            self.assertNotEqual(self.run_cmd('launch-set', A, '.Bad', invalid, check=False).returncode, 0)
            self.assertEqual(self.info()['override_activity'], f'{A}/.Other')
            self.assertEqual(self.info()['extra_arguments'], extras)
        self.run_cmd('launch-set', A, '', '')
        self.assertEqual(self.info()['extra_arguments'], '')

    def test_arguments_are_passed_literally_with_spaces_quotes_and_empty_values(self):
        am = self.bin / 'am'
        am.write_text('#!/usr/bin/env python3\nimport json, os, sys\nopen(os.environ["TEST_ROOT"] + "/argv.json", "w").write(json.dumps(sys.argv[1:]))\n')
        am.chmod(0o755)
        payload = f'$(touch {self.root}/injected); * `id`'
        extras = f"--es text '{payload}' --es empty \"\" --ei count 2 --es last ''"
        self.run_cmd('launch-set', A, '', extras, '1')
        self.run_cmd('launch')
        self.assertEqual(json.loads((self.root / 'argv.json').read_text()), [
            'start', '-n', f'{A}/.Default', '--es', 'text', payload,
            '--es', 'empty', '', '--ei', 'count', '2', '--es', 'last', '',
        ])
        self.assertFalse((self.root / 'injected').exists())

    def test_extra_arguments_do_not_silently_disappear_when_resolver_fails(self):
        (self.root / 'no-default').touch()
        self.run_cmd('launch-set', A, '', '--ez debug true', '1')
        self.assertNotEqual(self.run_cmd('launch', check=False).returncode, 0)
        self.assertFalse((self.root / 'launched').exists())

    def test_extra_toggle_defaults_off_and_preserves_disabled_arguments(self):
        extras = '--es mode test'
        self.run_cmd('launch-set', A, '', extras)
        self.assertEqual(self.info()['extra_arguments_enabled'], 0)
        self.run_cmd('launch')
        self.assertNotIn('--es', (self.root / 'launched').read_text())
        self.run_cmd('launch-set', A, '', extras, '1')
        self.run_cmd('launch')
        self.assertIn('--es mode test', (self.root / 'launched').read_text())
        self.run_cmd('launch-set', A, '', extras, '0')
        self.assertEqual(self.info()['extra_arguments'], extras)
        self.assertEqual(self.info()['extra_arguments_enabled'], 0)
        self.assertEqual(self.info(B)['extra_arguments_enabled'], 0)


if __name__ == '__main__':
    unittest.main()
