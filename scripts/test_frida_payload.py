"""Exercise the frida payload option through the real shell control API."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SOURCE = 'libVkLayer_GLES_RenderDoc.so'
DEPLOYED = 'libVkLayer_Parasite.so'
BOOTSTRAP = 'libVkLayer_ParasiteFrida.so'
GADGET = 'libfrida_gadget.so'
GADGET_CONFIG = 'libfrida_gadget.config.so'
FRIDA_CONF = 'parasite-frida.conf'


class FridaPayloadTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.module = self.root / 'module'
        shutil.copytree(ROOT / 'module', self.module,
                        ignore=shutil.ignore_patterns('rdoc-capture', 'rdoc-trigger', 'src'))
        self.data = self.root / 'data'
        self.data.mkdir()
        self.config = self.data / 'config.sh'
        self.config.write_text('targets=com.example.game\nso_file=' + SOURCE + '\n')
        self.lib = self.root / 'app/lib/arm64'
        self.lib.mkdir(parents=True)
        self.tools = self.module / 'tools'
        self.tools.mkdir()
        (self.tools / SOURCE).write_bytes(b'capture layer fixture')
        (self.tools / 'BUNDLED_SHA256').write_text(hashlib.sha256((self.tools / SOURCE).read_bytes()).hexdigest()+'\n')
        self.gadget_bytes = b'fake frida gadget fixture'
        (self.tools / BOOTSTRAP).write_bytes(b'fake bootstrap layer fixture')
        (self.tools / GADGET).write_bytes(self.gadget_bytes)
        (self.tools / 'FRIDA_SHA256').write_text(hashlib.sha256(self.gadget_bytes).hexdigest()+'\n')
        checker = self.module / 'bin/rdoc-layer'
        checker.write_text('''#!/bin/sh
[ "$1" != prepare ] || cp "$2" "$3"
printf '{"valid":true,"size":21}\\n'
''')
        checker.chmod(0o755)
        self.bin = self.root / 'bin'
        self.bin.mkdir()
        for command, body in {
            'pm': f"echo package:{self.root}/app/base.apk",
            'ps': 'exit 0', 'pidof': 'exit 0', 'getprop': 'exit 0', 'logcat': 'exit 0',
            'settings': 'echo "$*" >> "$TEST_SETTINGS"',
            'setprop': 'echo "$@" >> "$TEST_PROPS"',
            'resetprop': 'echo "$@" >> "$TEST_PROPS"',
            'chown': 'exit 0', 'chcon': 'exit 0', 'am': 'exit 0',
            # rdoc.sh needs -c formats (size, mtime, owner, mode); use the real stat.
            'stat': f'exec {shutil.which("stat") or "/usr/bin/stat"} "$@"',
        }.items():
            path = self.bin / command
            path.write_text('#!/bin/sh\n' + body + '\n')
            path.chmod(0o755)
        for name in ['bin/rdoc.sh', 'uninstall.sh']:
            path = self.module / name
            path.write_text(path.read_text().replace('DATADIR=/data/adb/parasite',
                                                     f'DATADIR={self.data}'))
        self.env = dict(os.environ, PATH=f'{self.bin}:{os.environ["PATH"]}',
                        TEST_SETTINGS=str(self.root / 'settings.log'),
                        TEST_PROPS=str(self.root / 'props.log'))

    def tearDown(self):
        self.temp.cleanup()

    def run_script(self, *args, script='bin/rdoc.sh', check=True, env=None):
        return subprocess.run(['sh', str(self.module / script), *args],
                              env=dict(self.env, **(env or {})),
                              text=True, capture_output=True, timeout=10, check=check)

    def control(self, command):
        return json.loads(self.run_script('control', command).stdout)

    def test_disabled_frida_keeps_plain_deployment(self):
        state = self.control('arm')
        self.assertTrue(state['state']['armed'])
        self.assertFalse(state['state']['frida']['deployed'])
        for name in (BOOTSTRAP, GADGET, GADGET_CONFIG, FRIDA_CONF):
            self.assertFalse((self.lib / name).exists(), name)
        settings = (self.root / 'settings.log').read_text()
        self.assertIn('put global gpu_debug_layers VK_LAYER_RENDERDOC_Capture', settings)
        self.assertNotIn('ParasiteFrida', settings)

    def test_arm_deploys_payload_and_extends_layer_lists(self):
        self.run_script('set', 'frida', '1')
        state = self.control('arm')
        self.assertTrue(state['state']['armed'])
        self.assertTrue(state['state']['frida']['deployed'])
        self.assertEqual((self.lib / BOOTSTRAP).read_bytes(), (self.tools / BOOTSTRAP).read_bytes())
        self.assertEqual((self.lib / GADGET).read_bytes(), self.gadget_bytes)
        config = (self.lib / GADGET_CONFIG).read_text()
        self.assertIn('"port":27042', config)
        self.assertIn('"on_load":"resume"', config)
        record = (self.lib / FRIDA_CONF).read_text()
        self.assertIn('bootstrap=' + BOOTSTRAP, record)
        self.assertIn('sha256=' + hashlib.sha256(self.gadget_bytes).hexdigest(), record)
        settings = (self.root / 'settings.log').read_text()
        self.assertIn('put global gpu_debug_layers VK_LAYER_RENDERDOC_Capture,VK_LAYER_ParasiteFrida', settings)
        gles = BOOTSTRAP
        self.assertIn('put global gpu_debug_layers_gles ' + DEPLOYED + ':' + gles, settings)
        props = (self.root / 'props.log').read_text()
        self.assertIn('debug.gles.layers ' + DEPLOYED + ':' + gles, props)
        status = json.loads(self.run_script('status').stdout)
        self.assertEqual(status['config']['frida'], 1)
        self.assertTrue(status['frida']['deployed'])
        self.assertEqual(status['frida']['port'], 27042)
        # disarm must leave the lib dir exactly as empty as the plain capture flow
        self.assertTrue(self.control('disarm')['state']['frida']['enabled'])
        self.assertFalse(state is None)
        self.assertEqual(list(self.lib.iterdir()), [])

    def test_missing_payload_fails_arm_and_rolls_back(self):
        (self.tools / GADGET).unlink()
        self.run_script('set', 'frida', '1')
        result = self.run_script('arm', check=False)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('frida payload missing', result.stdout)
        self.assertEqual(list(self.lib.iterdir()), [])

    def test_hash_mismatch_fails_arm(self):
        (self.tools / 'FRIDA_SHA256').write_text('0' * 64 + '\n')
        self.run_script('set', 'frida', '1')
        result = self.run_script('arm', check=False)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('sha256', result.stdout)
        self.assertEqual(list(self.lib.iterdir()), [])

    def test_set_frida_validates_value(self):
        before = self.config.read_bytes()
        self.assertNotEqual(self.run_script('set', 'frida', '2', check=False).returncode, 0)
        self.assertEqual(self.config.read_bytes(), before)
        self.assertIn('frida=1', self.run_script('set', 'frida', '1').stdout)
        self.assertIn("frida='1'", self.config.read_text())

    def test_uninstall_removes_frida_files(self):
        self.run_script('set', 'frida', '1')
        self.control('arm')
        self.run_script('disarm')
        self.control('arm')
        self.run_script(script='uninstall.sh')
        self.assertEqual(list(self.lib.iterdir()), [])


if __name__ == '__main__':
    unittest.main()
