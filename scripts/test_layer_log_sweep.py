"""Exercise layer session log pruning through the real shell control API.

The layer's RenderDoc_app_*.log files stay in each game's RenderDoc folder (compat_status reads
the newest one there), so collection never moves them - the sweep deletes the expired ones
instead: everything past layer_log_keep days goes, the newest file per directory always stays.
It runs after disarm and at boot; these tests drive it through the layer-logs command, disarm,
and the catalog-known-package path. The harness patches the hardcoded /sdcard and
/data/media/0 prefixes in a copy of the module so the whole flow runs against a temporary tree,
with stubs for every device-only binary. The sweep reads the lower-fs tree, so log fixtures are
created there directly.
"""
import json
import os
import time
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]

GAME = 'com.example.game'
OTHER = 'com.other.game'
GONE = 'com.gone.game'
DAY = 86400

STAT_STUB = '''#!/usr/bin/env python3
import os, sys
args = sys.argv[1:]
fmt = args[args.index('-c') + 1] if '-c' in args else ''
path = args[-1]
st = os.stat(path)
value = fmt or '%s'
for key, item in {'%d':st.st_dev, '%i':st.st_ino, '%s':st.st_size, '%Y':int(st.st_mtime), '%y':st.st_mtime_ns}.items():
    value = value.replace(key, str(item))
print(value)
'''


class LayerLogSweepTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.module = self.root / 'module'
        shutil.copytree(ROOT / 'module', self.module,
                        ignore=shutil.ignore_patterns('rdoc-capture', 'rdoc-trigger', 'src'))
        self.data = self.root / 'data'
        self.data.mkdir()
        self.config = self.data / 'config.sh'
        self.config.write_text(f"targets='{GAME} {OTHER}'\ncollect=1\n")
        self.sdcard = self.root / 'sdcard'
        for name in [str(path.relative_to(self.module)) for path in (self.module / 'bin').glob('*.sh')]:
            path = self.module / name
            text = path.read_text()
            # keep the trailing slash: str(Path) would drop it and glue the next segment on
            text = text.replace('/data/media/0/', f'{self.root}/data/media/0/')
            text = text.replace('/sdcard/', str(self.sdcard) + '/')
            path.write_text(text)
        for name in ('bin/rdoc.sh', 'uninstall.sh'):
            path = self.module / name
            path.write_text(path.read_text().replace('DATADIR=/data/adb/parasite',
                                                     f'DATADIR={self.data}'))
        # disarm resolves each target's libdir through pm path; give it a real empty directory
        (self.root / 'app/lib/arm64').mkdir(parents=True)
        self.lower = self.root / 'data/media/0'
        self.bin = self.root / 'bin'
        self.bin.mkdir()
        for command, body in {
            'pm': f"echo package:{self.root}/app/base.apk",
            'ps': 'exit 0', 'pidof': 'exit 0', 'getprop': 'exit 0', 'logcat': 'exit 0',
            'settings': 'exit 0', 'setprop': 'exit 0', 'resetprop': 'exit 0',
            'chown': 'exit 0', 'chcon': 'exit 0', 'am': 'exit 0',
            'sha256sum': 'echo fixedhash',
            'sleep': 'exit 0',
            'content': 'exit 0',
            'stat': STAT_STUB,
        }.items():
            path = self.bin / command
            path.write_text(body if body.startswith('#!') else '#!/bin/sh\n' + body + '\n')
            path.chmod(0o755)
        self.env = dict(os.environ, PATH=f'{self.bin}:{os.environ["PATH"]}')

    def tearDown(self):
        self.temp.cleanup()

    def run_script(self, *args, check=True, env=None):
        return subprocess.run(['sh', str(self.module / 'bin/rdoc.sh'), *args],
                              env=dict(self.env, **(env or {})), text=True,
                              capture_output=True, timeout=20, check=check)

    def log_dir(self, package, origin='media'):
        return self.lower / 'Android' / origin / package / 'files/RenderDoc'

    def layer_log(self, package, name, age_seconds, origin='media'):
        directory = self.log_dir(package, origin)
        directory.mkdir(parents=True, exist_ok=True)
        path = directory / name
        path.write_bytes(b'RDOC 000123: log fixture\n')
        os.utime(path, (time.time() - age_seconds,) * 2)
        return path

    def status_config(self):
        return json.loads(self.run_script('status').stdout)['config']

    def test_prunes_expired_and_keeps_recent_and_newest(self):
        stale = self.layer_log(GAME, 'RenderDoc_app_2026.10.01.log', 10 * DAY)
        fresh = self.layer_log(GAME, 'RenderDoc_app_2026.10.20.log', DAY)
        result = self.run_script('layer-logs')
        self.assertFalse(stale.exists())
        self.assertTrue(fresh.is_file())

    def test_newest_survives_even_when_expired(self):
        older = self.layer_log(GAME, 'RenderDoc_app_2026.09.28.log', 12 * DAY)
        newest = self.layer_log(GAME, 'RenderDoc_app_2026.09.30.log', 11 * DAY)
        self.run_script('layer-logs')
        self.assertFalse(older.exists())
        self.assertTrue(newest.is_file())

    def test_data_origin_dir_is_covered(self):
        stale = self.layer_log(GAME, 'RenderDoc_app_2026.10.01.log', 10 * DAY, origin='data')
        newest = self.layer_log(GAME, 'RenderDoc_app_2026.10.20.log', DAY, origin='data')
        self.run_script('layer-logs')
        self.assertFalse(stale.exists())
        self.assertTrue(newest.is_file())

    def test_seven_day_boundary_is_strict(self):
        # a runtime gap between utime and the sweep's date must not flip the verdict
        inside = self.layer_log(GAME, 'RenderDoc_app_2026.10.21.log', 7 * DAY - 3600)
        outside = self.layer_log(GAME, 'RenderDoc_app_2026.10.14.log', 8 * DAY)
        self.run_script('layer-logs')
        self.assertTrue(inside.is_file())
        self.assertFalse(outside.exists())

    def test_keep_zero_disables_pruning(self):
        stale = self.layer_log(GAME, 'RenderDoc_app_2026.09.01.log', 40 * DAY)
        self.run_script('set', 'layer_log_keep', '0')
        result = self.run_script('layer-logs')
        self.assertTrue(stale.is_file())
        self.assertIn('layer logs pruned: 0', result.stdout)

    def test_set_validation_and_status_roundtrip(self):
        for bad in ('abc', '-1', '366'):
            self.run_script('set', 'layer_log_keep', bad, check=False)
            self.assertEqual(self.status_config()['layer_log_keep'], 7)
        self.run_script('set', 'layer_log_keep', '14')
        self.assertEqual(self.status_config()['layer_log_keep'], 14)

    def test_set_normalizes_leading_zeros_for_status_json(self):
        # 014 would reach status JSON as an invalid literal and shell arithmetic as octal
        self.run_script('set', 'layer_log_keep', '014')
        self.assertEqual(self.status_config()['layer_log_keep'], 14)
        self.run_script('set', 'layer_log_keep', '000')
        self.assertEqual(self.status_config()['layer_log_keep'], 0)
        self.run_script('set', 'trigger_wait', '007')
        self.assertEqual(self.status_config()['trigger_wait'], 7)

    def test_config_load_normalizes_leading_zeros_too(self):
        # values persisted before the fix (or hand-edited) must not reach status JSON raw
        self.config.write_text(
            f"targets='{GAME}'\ntrigger_wait='007'\nlayer_log_keep='014'\n")
        cfg = self.status_config()
        self.assertEqual(cfg['trigger_wait'], 7)
        self.assertEqual(cfg['layer_log_keep'], 14)

    def test_other_files_are_untouched(self):
        foreign_log = self.layer_log(GAME, 'game.log', 40 * DAY)
        capture = self.layer_log(GAME, f'{GAME}_2026.10.01_01.07_frame1.rdc', 40 * DAY)
        stale = self.layer_log(GAME, 'RenderDoc_app_2026.10.01.log', 40 * DAY)
        self.layer_log(GAME, 'RenderDoc_app_2026.10.28.log', 60)
        self.run_script('layer-logs')
        self.assertTrue(foreign_log.is_file())
        self.assertTrue(capture.is_file())
        self.assertFalse(stale.exists())

    def test_catalog_known_package_outside_targets_is_swept(self):
        # GONE is not in targets; register it by collecting one of its captures first
        fuse_dir = self.sdcard / 'Android/media' / GONE / 'files/RenderDoc'
        fuse_dir.mkdir(parents=True)
        (fuse_dir / f'{GONE}_2026.10.01_01.07_frame1.rdc').write_bytes(b'x' * 64)
        os.utime(fuse_dir / f'{GONE}_2026.10.01_01.07_frame1.rdc', (time.time() - 300,) * 2)
        self.run_script('collect', 'quick')
        stale = self.layer_log(GONE, 'RenderDoc_app_2026.10.01.log', 10 * DAY)
        newest = self.layer_log(GONE, 'RenderDoc_app_2026.10.20.log', DAY)
        self.run_script('layer-logs')
        self.assertFalse(stale.exists())
        self.assertTrue(newest.is_file())

    def test_missing_dirs_and_empty_dirs_are_noop(self):
        result = self.run_script('layer-logs')
        self.assertEqual(result.returncode, 0)
        self.assertIn('layer logs pruned: 0', result.stdout)

    def test_disarm_prunes_without_failing(self):
        stale = self.layer_log(GAME, 'RenderDoc_app_2026.10.01.log', 10 * DAY)
        newest = self.layer_log(GAME, 'RenderDoc_app_2026.10.28.log', 60)
        self.run_script('disarm')
        self.assertFalse(stale.exists())
        self.assertTrue(newest.is_file())


if __name__ == '__main__':
    unittest.main(defaultTest='LayerLogSweepTests')
