"""Exercise capture collection through the real shell control API.

Collection moves finished .rdc files from each game's RenderDoc folder into the console's own
media folder. The tests patch the hardcoded /sdcard and /data/media/0 prefixes in a copy of the
module so the whole flow runs against a temporary tree, with stubs for every device-only binary.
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
SOURCE = 'libVkLayer_GLES_RenderDoc.so'

GAME = 'com.example.game'
OTHER = 'com.other.game'

STAT_STUB = '''#!/usr/bin/env python3
import os, sys
args = sys.argv[1:]
fmt = args[args.index('-c') + 1] if '-c' in args else ''
path = args[-1]
grow = os.environ.get('STAT_GROW', '')
# only size queries grow; mtime queries must answer the real timestamp for the age check
if grow and '%Y' not in fmt and os.path.exists(grow + '.growcount') \\
        and os.path.abspath(path) == os.path.abspath(grow):
    n = int(open(grow + '.growcount').read() or 0)
    open(grow + '.growcount', 'w').write(str(n + 1))
    print(n * 1000)
    sys.exit(0)
st = os.stat(path)
value = fmt or '%s'
for key, item in {'%d':st.st_dev, '%i':st.st_ino, '%s':st.st_size, '%Y':int(st.st_mtime), '%y':st.st_mtime_ns}.items():
    value = value.replace(key, str(item))
print(value)
'''


class CollectTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.module = self.root / 'module'
        shutil.copytree(ROOT / 'module', self.module,
                        ignore=shutil.ignore_patterns('rdoc-capture', 'rdoc-trigger', 'src'))
        self.data = self.root / 'data'
        self.data.mkdir()
        self.config = self.data / 'config.sh'
        # config.sh is sourced: values with spaces must be quoted like cmd_set writes them
        self.config.write_text(f"targets='{GAME} {OTHER}'\nso_file={SOURCE}\ncollect=1\n")
        self.sdcard = self.root / 'sdcard'
        # the two roots the module scripts hardcode; patch both files so everything lands here
        for name in [str(path.relative_to(self.module)) for path in (self.module / 'bin').glob('*.sh')]:
            path = self.module / name
            text = path.read_text()
            text = text.replace('/data/media/0/', str(self.root / 'data/media/0/'))
            text = text.replace('/sdcard/', str(self.sdcard) + '/')
            # app_output whitelists the console's private captures folder; relocate it too
            text = text.replace('/data/user/0/com.rdcparasite.console/files/captures',
                                str(self.root / 'appuser/captures'))
            text = text.replace('/data/data/com.rdcparasite.console/files/captures',
                                str(self.root / 'appuser/captures'))
            path.write_text(text)
        for name in ('bin/rdoc.sh', 'uninstall.sh'):
            path = self.module / name
            path.write_text(path.read_text().replace('DATADIR=/data/adb/parasite',
                                                     f'DATADIR={self.data}'))
        self.game_dir = self.sdcard / 'Android/media' / GAME / 'files/RenderDoc'
        self.collect_dir = self.sdcard / ('Android/media/com.rdcparasite.console/files/RenderDoc')
        self.collect_lower = self.root / 'data/media/0' / (
            'Android/media/com.rdcparasite.console/files/RenderDoc')
        self.bin = self.root / 'bin'
        self.bin.mkdir()
        for command, body in {
            'pm': f"echo package:{self.root}/app/base.apk",
            'pidof': 'exit 0', 'getprop': 'exit 0', 'logcat': 'exit 0',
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

    def status(self):
        self.run_script('capture', 'sync')
        return json.loads(self.run_script('status').stdout)

    def capture(self, package, name, age_seconds=300, size=64):
        self.game_dir.mkdir(parents=True, exist_ok=True)
        path = self.game_dir / name
        path.write_bytes(b'x' * size)
        os.utime(path, (time.time() - age_seconds,) * 2)
        return path

    def test_quick_collects_finished_captures_and_status_reports_them(self):
        self.capture(GAME, f'{GAME}_2026.10.04_01.07_frame100.rdc', size=128)
        self.run_script('collect', 'quick')
        state = self.status()
        collected = self.collect_dir / f'{GAME}_2026.10.04_01.07_frame100.rdc'
        self.assertTrue(collected.is_file())
        self.assertEqual(collected.read_bytes(), b'x' * 128)
        self.assertEqual(list(self.game_dir.glob('*.rdc')), [])
        self.assertEqual(len(state['captures']), 1)
        entry = state['captures'][0]
        self.assertEqual(entry['package'], GAME)
        self.assertEqual(entry['origin'], 'media')
        self.assertEqual(entry['name'], collected.name)
        self.assertEqual(entry['path'], str(collected))
        self.assertEqual(entry['size'], 128)
        self.assertEqual(state['config']['collect'], 1)
        # idempotent: the second pass must not duplicate or lose the entry
        self.assertEqual(len(self.status()['captures']), 1)

    def test_quick_leaves_fresh_captures_and_full_collects_them(self):
        name = f'{GAME}_2026.10.04_02.00_frame200.rdc'
        self.capture(GAME, name, age_seconds=0)
        state = self.status()
        self.assertTrue((self.game_dir / name).is_file())
        self.assertEqual(state['captures'][0]['path'], str(self.game_dir / name))
        self.assertEqual(state['captures'][0]['package'], GAME)
        result = self.run_script('collect', 'full', '3')
        self.assertIn('COLLECT ', result.stdout)
        self.assertFalse((self.game_dir / name).exists())
        self.assertTrue((self.collect_dir / name).is_file())

    def test_full_reports_pending_while_the_size_grows(self):
        name = f'{GAME}_2026.10.04_03.00_frame300.rdc'
        path = self.capture(GAME, name, age_seconds=0)
        (self.bin / 'stat').write_text(STAT_STUB)
        Path(str(path) + '.growcount').write_text('0')
        result = self.run_script('collect', 'full', '4', check=False,
                                 env={'STAT_GROW': str(path)})
        self.assertIn('COLLECT pending', result.stdout)
        self.assertTrue(path.is_file())
        self.assertFalse((self.collect_dir / name).exists())
        # once the layer stops writing, the next pass collects it
        (Path(str(path) + '.growcount')).unlink()
        result = self.run_script('collect', 'full', '4', env={'STAT_GROW': str(path)})
        self.assertIn('COLLECT ', result.stdout)
        self.assertTrue((self.collect_dir / name).is_file())

    def test_collect_disabled_keeps_files_in_place(self):
        self.config.write_text(f"targets='{GAME}'\nso_file={SOURCE}\ncollect=0\n")
        name = f'{GAME}_2026.10.04_04.00_frame400.rdc'
        self.capture(GAME, name)
        self.run_script('collect', 'full', '3', check=False)
        state = self.status()
        self.assertTrue((self.game_dir / name).is_file())
        self.assertEqual(state['captures'][0]['path'], str(self.game_dir / name))
        self.assertEqual(state['config']['collect'], 0)
        # a central folder that predates the switch is still enumerated
        self.collect_dir.mkdir(parents=True, exist_ok=True)
        old = self.collect_dir / f'{GAME}_2026.10.03_00.00_frame1.rdc'
        old.write_bytes(b'old')
        entries = {e['name']: e for e in self.status()['captures']}
        self.assertEqual(entries[old.name]['path'], str(old))
        self.assertEqual(entries[old.name]['package'], GAME)

    def test_capture_delete_resolves_collected_file(self):
        name = f'{GAME}_2026.10.04_05.00_frame500.rdc'
        self.capture(GAME, name)
        self.run_script('collect', 'quick')
        cid = self.status()['captures'][0]['capture_id']
        self.run_script('capture', 'delete', cid)
        self.assertFalse((self.collect_dir / name).exists())
        result = self.run_script('capture', 'delete', cid, check=False)
        self.assertNotEqual(result.returncode, 0)

    def test_capture_ops_work_for_packages_no_longer_configured(self):
        # the console timeline lists captures of targets that were removed from
        # config later; their delete must not fail with "target not configured"
        removed = 'com.example.removed'
        self.collect_dir.mkdir(parents=True, exist_ok=True)
        stray = self.collect_dir / f'{removed}_2026.10.04_11.00_frame1100.rdc'
        stray.write_bytes(b'stray')
        cid = self.status()['captures'][0]['capture_id']
        self.run_script('capture', 'delete', cid)
        self.assertFalse(stray.exists())
        result = self.run_script('capture', 'delete-all', removed, check=False)
        self.assertEqual(result.returncode, 0)

    def test_export_start_reads_the_collected_copy(self):
        name = f'{GAME}_2026.10.04_06.00_frame600.rdc'
        self.capture(GAME, name, size=512)
        self.run_script('collect', 'quick')
        cid = self.status()['captures'][0]['capture_id']
        # app_output requires an existing plain file inside the (relocated) app captures folder
        app_captures = self.root / 'appuser/captures'
        app_captures.mkdir(parents=True)
        part = app_captures / 'export.part'
        part.write_bytes(b'')
        out = json.loads(self.run_script(
            'capture', 'export-start', cid, str(part), '0a0a0a0a').stdout)
        state = json.loads(self.run_script('capture', 'export-status', out['job']).stdout)
        self.assertEqual(state['total'], 512)

    def test_delete_all_only_touches_its_own_package(self):
        mine = f'{GAME}_2026.10.04_07.00_frame700.rdc'
        theirs = f'{OTHER}_2026.10.04_08.00_frame800.rdc'
        self.collect_dir.mkdir(parents=True, exist_ok=True)
        (self.collect_dir / mine).write_bytes(b'mine')
        (self.collect_dir / theirs).write_bytes(b'theirs')
        self.run_script('capture', 'delete-all', GAME)
        self.assertFalse((self.collect_dir / mine).exists())
        self.assertTrue((self.collect_dir / theirs).exists())

    def test_unparseable_name_still_shows_with_empty_package(self):
        self.collect_dir.mkdir(parents=True, exist_ok=True)
        odd = self.collect_dir / 'weird_capture.rdc'
        odd.write_bytes(b'odd')
        entry = self.status()['captures'][0]
        self.assertEqual(entry['name'], 'weird_capture.rdc')
        self.assertEqual(entry['package'], '')
        self.assertEqual(entry['path'], str(odd))

    def test_duplicate_keeps_every_copy_with_unique_id(self):
        name = f'{GAME}_2026.10.04_09.00_frame900.rdc'
        self.collect_dir.mkdir(parents=True, exist_ok=True)
        collected = self.collect_dir / name
        collected.write_bytes(b'already collected')
        stale = self.capture(GAME, name, age_seconds=600)
        os.utime(stale, (time.time() - 600,) * 2)
        os.utime(collected, (time.time(),) * 2)
        result = self.run_script('collect', 'quick')
        self.assertIn('COLLECT', result.stdout)
        self.assertEqual(len(list(self.collect_dir.glob('*.rdc'))), 2)
        self.assertEqual(sorted(p.read_bytes() for p in self.collect_dir.glob('*.rdc')), sorted([b'already collected', b'x' * 64]))
        self.assertEqual(len({c['capture_id'] for c in self.status()['captures']}), 2)
        self.assertFalse(stale.exists())
        self.assertEqual(collected.read_bytes(), b'already collected')


if __name__ == '__main__':
    unittest.main(defaultTest='CollectTests')
