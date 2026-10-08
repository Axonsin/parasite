"""Exercise the real read-only shell command and package hash binding without Android/root."""
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('stage_build_info', ROOT / 'scripts/stage_build_info.py')
staging = importlib.util.module_from_spec(spec)
spec.loader.exec_module(staging)


class AboutTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        shutil.copytree(ROOT / 'module', self.root / 'module', ignore=shutil.ignore_patterns('rdoc-capture', 'rdoc-trigger', 'src'))
        self.module = self.root / 'module'
        files = self.module / 'bin/rdoc-files.sh'
        files.write_text(files.read_text().replace('/sdcard/Download', str(self.root / 'Download')))
        (self.module / 'tools').mkdir()
        self.layer = self.module / 'tools/libVkLayer_GLES_RenderDoc.so'
        self.layer.write_bytes(b'ELF fixture debug.rdoc.capturenow')
        self.sha = hashlib.sha256(self.layer.read_bytes()).hexdigest()
        self.record = self.module / 'tools/BUILD_INFO.json'
        self.record.write_text(json.dumps({'artifacts': [{'file': 'stripped.so', 'sha256': self.sha}]}))
        self.bin = self.root / 'bin'
        self.bin.mkdir()
        for command, body in {
            'timeout': 'shift; exec "$@"',
            'stat': "python3 -c 'import os,sys; print(os.stat(sys.argv[1]).st_size)' \"$3\"",
            'pm': 'exit 0', 'pidof': 'exit 0', 'getprop': 'exit 0',
            'settings': 'echo null', 'logcat': 'exit 0', 'getenforce': 'echo Enforcing',
            'dumpsys': "printf 'GLES: Vendor, GPU, Driver\\n'",
        }.items():
            path = self.bin / command
            path.write_text('#!/bin/sh\n' + body + '\n')
            path.chmod(0o755)
        # Replace only the fixture data directory; production paths remain unchanged.
        script = self.module / 'bin/rdoc.sh'
        script.write_text(script.read_text().replace('DATADIR=/data/adb/parasite', f'DATADIR={self.root}/data'))

    def tearDown(self):
        self.temp.cleanup()

    def command(self, name, *args):
        result = subprocess.run(['sh', str(self.module / 'bin/rdoc.sh'), name, *args], capture_output=True,
                                text=True, env=dict(os.environ, PATH=f'{self.bin}:{os.environ["PATH"]}'), timeout=10, check=True)
        return json.loads(result.stdout)

    def test_about_is_read_only_and_returns_current_layer(self):
        before = {p.relative_to(self.root): p.read_bytes() for p in self.root.rglob('*') if p.is_file()}
        data = self.command('about')
        self.assertEqual(data['status']['layer']['sha256'], self.sha)
        self.assertTrue(data['status']['capabilities']['about'])
        self.assertEqual(data['module_details']['version_code'], dict(line.split('=',1) for line in (ROOT/'module/module.prop').read_text().splitlines() if '=' in line)['versionCode'])
        self.assertEqual(data['environment']['gles'], 'GLES: Vendor, GPU, Driver')
        self.assertEqual(data['build_record_state'], 'present')
        after = {p.relative_to(self.root): p.read_bytes() for p in self.root.rglob('*') if p.is_file()}
        self.assertEqual(before, after)
        self.assertFalse((self.root / 'data').exists())

    def test_missing_and_oversized_records_do_not_break_status(self):
        self.record.unlink()
        self.assertEqual(self.command('about')['build_record_state'], 'missing')
        self.record.write_bytes(b'X' * 262145)
        self.assertEqual(self.command('about')['build_record_state'], 'invalid_size')
        self.assertEqual(self.command('about')['status']['layer']['sha256'], self.sha)

    def test_diagnostics_includes_app_snapshot_without_executing_text(self):
        import base64
        summary = '应用版本：0.2.0\n设备：test phone\n$(touch SHOULD_NOT_EXECUTE)'
        argument = base64.b64encode(summary.encode()).decode()
        result = subprocess.run(['sh', str(self.module / 'bin/rdoc.sh'), 'diagnostics',
                                 '--app-summary-base64', argument], capture_output=True, text=True,
                                env=dict(os.environ, PATH=f'{self.bin}:{os.environ["PATH"]}'), check=True)
        report = Path(result.stdout.strip()).read_text()
        self.assertIn(summary, report)
        self.assertIn('== about ==', report)
        self.assertFalse((self.root / 'SHOULD_NOT_EXECUTE').exists())
        self.assertEqual(len(list((self.root / 'Download').glob('*.txt'))), 1)

    def test_packager_binds_renamed_variant_and_refuses_stale_record(self):
        output = self.root / 'packaged.json'
        self.assertTrue(staging.stage(self.record, self.layer, output))
        self.assertEqual(json.loads(output.read_text())['deployment']['source_artifact'], 'stripped.so')
        self.layer.write_bytes(b'replacement SO')
        with self.assertRaises(ValueError):
            staging.stage(self.record, self.layer, output)

    def test_missing_provenance_preserves_legacy_packaging(self):
        self.record.unlink()
        self.assertFalse(staging.stage(self.record, self.layer, self.root / 'packaged.json'))


if __name__ == '__main__':
    unittest.main()
