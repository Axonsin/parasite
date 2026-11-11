"""Exercise capture collection through the real shell control API.

Collection moves finished .rdc files from each game's RenderDoc folder into the console's own
media folder. The tests patch the hardcoded /sdcard and /data/media/0 prefixes in a copy of the
module so the whole flow runs against a temporary tree, with stubs for every device-only binary.
"""
import hashlib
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

COPY_STUB = '''#!/usr/bin/env python3
import os, shutil, sys, time
mode, source, dest, progress, cancel = sys.argv[1:6]
if mode == 'copy-exclusive':
    flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, 'O_NOFOLLOW', 0)
    try:
        fd = os.open(dest, flags, 0o600)
    except OSError:
        sys.exit(3)
    out = os.fdopen(fd, 'wb')
else:
    out = open(dest, 'wb')
behavior = os.environ.get('COPY_STUB_BEHAVIOR', '')
if behavior == 'wait-cancel':
    deadline = time.time() + 5
    while not os.path.exists(cancel) and time.time() < deadline:
        time.sleep(0.01)
    out.close()
    sys.exit(2)
with open(source, 'rb') as src:
    shutil.copyfileobj(src, out)
out.close()
if behavior == 'replace-source':
    with open(source, 'wb') as changed:
        changed.write(b'replaced')
if behavior == 'fail':
    sys.exit(1)
with open(progress, 'w') as record:
    record.write('{"state":"copying","bytes":%d,"total":%d}\\n' %
                 (os.path.getsize(source), os.path.getsize(source)))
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

    def prepare_public_export(self, behavior=''):
        (self.bin / 'sha256sum').write_text('#!/bin/sh\nexec /usr/bin/sha256sum "$@"\n')
        tool = self.module / 'bin/rdoc-capture'
        tool.write_text(COPY_STUB)
        tool.chmod(0o755)
        self.env['COPY_STUB_BEHAVIOR'] = behavior

    def wait_export(self, job):
        for _ in range(100):
            state = json.loads(self.run_script('capture', 'export-status', job).stdout)
            if state['state'] in ('done', 'error', 'cancelled'):
                return state
            time.sleep(0.02)
        self.fail(f'export {job} did not finish')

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
    def test_help_and_capture_lookup(self):
        self.assertIn('target use PACKAGE', self.run_script('help').stdout)
        self.assertIn('export CAPTURE_ID', self.run_script('help', 'capture').stdout)
        self.assertIn('connect PID START_TIME PORT', self.run_script('help', 'target').stdout)
        self.assertNotEqual(self.run_script('help', 'unknown', check=False).returncode, 0)

        source = self.capture(GAME, 'quote" 中文 frame.rdc')
        current = self.status()['captures'][0]
        shown = json.loads(self.run_script('capture', 'show', current['capture_id']).stdout)
        self.assertEqual(shown, current)
        path = self.run_script('capture', 'path', current['capture_id']).stdout.strip()
        self.assertEqual(path, str(source))
        self.assertNotEqual(self.run_script('capture', 'show', '0' * 32, check=False).returncode, 0)
        source.write_bytes(b'replaced')
        self.assertNotEqual(self.run_script('capture', 'path', current['capture_id'], check=False).returncode, 0)

    def test_public_export_preserves_source_and_never_overwrites(self):
        name = 'quote" 中文 frame.rdc'
        source = self.capture(GAME, name, size=128)
        cid = self.status()['captures'][0]['capture_id']
        self.prepare_public_export()

        accepted = json.loads(self.run_script('capture', 'export', cid).stdout)
        state = self.wait_export(accepted['job'])
        output = Path(accepted['output'])
        expected_hash = hashlib.sha256(source.read_bytes()).hexdigest()
        self.assertEqual(state['state'], 'done')
        self.assertEqual(state['path'], str(output))
        self.assertEqual(state['sha256'], expected_hash)
        self.assertEqual(state['bytes'], 128)
        self.assertEqual(output.read_bytes(), source.read_bytes())
        self.assertEqual(output.stat().st_mode & 0o777, 0o644)
        self.assertEqual(source.read_bytes(), b'x' * 128)

        second = json.loads(self.run_script('capture', 'export', cid).stdout)
        second_state = self.wait_export(second['job'])
        second_output = Path(second['output'])
        self.assertEqual(second_state['state'], 'done')
        self.assertEqual(second_output.name, f'{Path(name).stem}--{cid}.rdc')
        self.assertEqual(second_output.read_bytes(), source.read_bytes())

        conflict = self.run_script('capture', 'export', cid, check=False)
        self.assertNotEqual(conflict.returncode, 0)
        self.assertIn('export_exists', conflict.stdout + conflict.stderr)
        self.assertEqual(output.read_bytes(), source.read_bytes())
        self.assertEqual(second_output.read_bytes(), source.read_bytes())
        self.assertEqual(list(output.parent.glob('.*.part')), [])

    def test_public_export_cancel_and_failure_clean_temporary_files(self):
        cancelled_source = self.capture(GAME, 'cancel.rdc')
        cancelled_id = next(c['capture_id'] for c in self.status()['captures']
                            if c['name'] == cancelled_source.name)
        self.prepare_public_export('wait-cancel')
        accepted = json.loads(self.run_script('capture', 'export', cancelled_id).stdout)
        self.run_script('capture', 'export-cancel', accepted['job'])
        state = self.wait_export(accepted['job'])
        self.assertEqual(state['state'], 'cancelled')
        self.assertFalse(Path(accepted['output']).exists())
        self.assertTrue(cancelled_source.exists())

        failed_source = self.capture(GAME, 'failed.rdc')
        failed_id = next(c['capture_id'] for c in self.status()['captures']
                         if c['name'] == failed_source.name)
        self.prepare_public_export('fail')
        accepted = json.loads(self.run_script('capture', 'export', failed_id).stdout)
        state = self.wait_export(accepted['job'])
        self.assertEqual(state['state'], 'error')
        self.assertFalse(Path(accepted['output']).exists())
        self.assertTrue(failed_source.exists())
        public_dir = self.sdcard / 'Download/RDCParasite'
        self.assertEqual(list(public_dir.glob('.*.part')), [])

    def test_public_export_rejects_source_replacement_and_cleans_part(self):
        source = self.capture(GAME, 'replacement.rdc')
        cid = self.status()['captures'][0]['capture_id']
        self.prepare_public_export('replace-source')
        accepted = json.loads(self.run_script('capture', 'export', cid).stdout)
        state = self.wait_export(accepted['job'])
        self.assertEqual(state['state'], 'error')
        self.assertEqual(state['sha256'], '')
        self.assertEqual(source.read_bytes(), b'replaced')
        self.assertFalse(Path(accepted['output']).exists())
        public_dir = self.sdcard / 'Download/RDCParasite'
        self.assertEqual(list(public_dir.glob('.*.part')), [])

    def test_public_worker_preserves_preexisting_temp_symlink(self):
        source = self.capture(GAME, 'source.rdc')
        self.prepare_public_export()
        job = self.data / 'export-jobs/exclusive'
        job.mkdir(parents=True)
        public_dir = self.sdcard / 'Download/RDCParasite'
        public_dir.mkdir(parents=True)
        part = public_dir / '.source.rdc.exclusive.part'
        victim = self.root / 'victim'
        victim.write_bytes(b'keep')
        part.symlink_to(victim)
        final = public_dir / 'source.rdc'
        st = source.stat()
        signature = f'{st.st_dev}:{st.st_ino}:{st.st_size}:{st.st_mtime_ns}'
        subprocess.run([
            'sh', str(self.module / 'bin/rdoc-export-worker.sh'), str(self.module),
            str(source), str(part), str(job), signature, str(final),
        ], env=self.env, capture_output=True, text=True, timeout=20, check=True)
        state = json.loads((job / 'state.json').read_text())
        self.assertEqual((state['state'], state['code']), ('error', 3))
        self.assertTrue(part.is_symlink())
        self.assertEqual(victim.read_bytes(), b'keep')
        self.assertFalse(final.exists())


if __name__ == '__main__':
    unittest.main(defaultTest='CollectTests')
