"""Exercise the frida payload (rolled aliases + port) through the real shell control API."""
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SOURCE = 'libVkLayer_GLES_RenderDoc.so'
DEPLOYED = 'libVkLayer_Parasite.so'
BOOTSTRAP = 'libVkLayer_ParasiteFrida.so'
GADGET = 'libfrida_gadget.so'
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

    def frida_conf(self):
        lines = (self.lib / FRIDA_CONF).read_text().splitlines()
        return dict(l.split('=', 1) for l in lines if '=' in l)

    def frida_audit_log(self):
        # the harness cannot write /data/media, so daily_log falls back to $DATADIR/logs
        files = sorted((self.data / 'logs').glob('frida-*.log')) if (self.data / 'logs').exists() else []
        return files[-1].read_text() if files else ''

    def arm_frida(self):
        self.run_script('set', 'frida', '1')
        return self.control('arm')['state']

    def test_disabled_frida_keeps_plain_deployment(self):
        state = self.control('arm')['state']
        self.assertTrue(state['armed'])
        self.assertFalse(state['frida']['deployed'])
        for name in (BOOTSTRAP, GADGET, FRIDA_CONF):
            self.assertFalse((self.lib / name).exists(), name)
        self.assertEqual([p.name for p in self.lib.iterdir() if 'rs' in p.name or 'P' in p.name],
                         [DEPLOYED])
        settings = (self.root / 'settings.log').read_text()
        self.assertIn('put global gpu_debug_layers VK_LAYER_RENDERDOC_Capture', settings)
        self.assertNotIn('VK_LAYER_P', settings)

    def test_arm_deploys_rolled_aliases_and_lists(self):
        state = self.arm_frida()
        self.assertTrue(state['armed'])
        self.assertTrue(state['frida']['deployed'])
        conf = self.frida_conf()
        self.assertEqual(conf['preload'], '')
        # thread renaming is on unless a target opts out; code restoration is per target
        self.assertEqual(conf['rename'], '1')
        self.assertEqual(conf['unhook'], '0')
        boot, gadget, config = conf['bootstrap'], conf['gadget'], conf['config']
        self.assertRegex(boot, r'^libVkLayer_P[0-9a-f]{6}\.so$')
        self.assertRegex(gadget, r'^librs[0-9a-f]{6}\.so$')
        self.assertRegex(config, r'^librs[0-9a-f]{6}\.config\.so$')
        # the shared hex ties gadget to bootstrap so the C side can derive it
        self.assertEqual(boot[12:-3], gadget[5:-3])
        self.assertEqual((self.lib / boot).read_bytes(), (self.tools / BOOTSTRAP).read_bytes())
        self.assertEqual((self.lib / gadget).read_bytes(), self.gadget_bytes)
        self.assertFalse((self.lib / BOOTSTRAP).exists())
        self.assertFalse((self.lib / GADGET).exists())
        port = int(conf['port'])
        self.assertTrue(27000 <= port <= 27999, port)
        self.assertEqual(conf['port_roll'], '1')
        self.assertEqual(conf['sha256'], hashlib.sha256(self.gadget_bytes).hexdigest())
        config_text = (self.lib / config).read_text()
        self.assertIn(f'"port":{port}', config_text)
        self.assertIn('"on_load":"resume"', config_text)
        settings = (self.root / 'settings.log').read_text()
        self.assertIn('put global gpu_debug_layers VK_LAYER_RENDERDOC_Capture,VK_LAYER_P' + boot[12:-3], settings)
        self.assertIn('put global gpu_debug_layers_gles ' + DEPLOYED + ':' + boot, settings)
        props = (self.root / 'props.log').read_text()
        self.assertIn('debug.gles.layers ' + DEPLOYED + ':' + boot, props)
        audit = self.frida_audit_log()
        self.assertIn(f'armed pkg=com.example.game bootstrap={boot}', audit)
        self.assertIn(f'port={port}', audit)
        self.assertIn(f'sha256={hashlib.sha256(self.gadget_bytes).hexdigest()}', audit)
        status = json.loads(self.run_script('status').stdout)
        self.assertEqual(status['config']['frida'], 1)
        self.assertEqual(status['config']['frida_port_roll'], 1)
        self.assertEqual(status['config']['frida_source'], 'bundled')
        self.assertTrue(status['frida']['deployed'])
        self.assertEqual(status['frida']['port'], port)

    def test_second_arm_rolls_fresh_names(self):
        self.arm_frida()
        first = self.frida_conf()
        self.control('disarm')
        self.arm_frida()
        second = self.frida_conf()
        self.assertNotEqual(first['bootstrap'], second['bootstrap'])
        self.assertNotEqual(first['gadget'], second['gadget'])
        self.assertFalse((self.lib / first['bootstrap']).exists())
        self.assertFalse((self.lib / first['gadget']).exists())

    def test_port_roll_disabled_pins_default(self):
        self.run_script('set', 'frida', '1')
        self.run_script('set', 'frida_port_roll', '0')
        self.control('arm')
        conf = self.frida_conf()
        self.assertEqual(conf['port'], '27042')
        self.assertEqual(conf['port_roll'], '0')
        self.assertIn('"port":27042', (self.lib / conf['config']).read_text())
        status = json.loads(self.run_script('status').stdout)
        self.assertEqual(status['frida']['port'], 27042)

    def test_per_target_preload_is_recorded_and_validated(self):
        self.run_script('compat-set', 'com.example.game', 'frida_preload', 'libmsaoaidauth.so')
        self.arm_frida()
        conf = self.frida_conf()
        self.assertEqual(conf['preload'], 'libmsaoaidauth.so')
        status = json.loads(self.run_script('status').stdout)
        self.assertEqual(status['compatibility']['frida_preload'], 'libmsaoaidauth.so')
        for invalid in ('../libbad.so', 'lib bad.so', 'libbad/so'):
            result = self.run_script('compat-set', 'com.example.game', 'frida_preload', invalid,
                                     check=False)
            self.assertNotEqual(result.returncode, 0, invalid)
        self.assertEqual(self.frida_conf()['preload'], 'libmsaoaidauth.so')
        self.control('disarm')
        self.run_script('compat-set', 'com.example.game', 'frida_preload', '')
        self.arm_frida()
        self.assertEqual(self.frida_conf()['preload'], '')

    def test_per_target_frida_trace_policy_is_recorded_and_validated(self):
        self.run_script('compat-set', 'com.example.game', 'frida_rename', '0')
        self.run_script('compat-set', 'com.example.game', 'frida_unhook', '20')
        self.arm_frida()
        conf = self.frida_conf()
        self.assertEqual(conf['rename'], '0')
        self.assertEqual(conf['unhook'], '20')
        status = json.loads(self.run_script('status').stdout)
        self.assertEqual(status['compatibility']['frida_rename'], '0')
        self.assertEqual(status['compatibility']['frida_unhook'], '20')
        self.control('disarm')
        for key, invalid in (('frida_rename', '2'), ('frida_unhook', '601'), ('frida_unhook', '20s')):
            result = self.run_script('compat-set', 'com.example.game', key, invalid, check=False)
            self.assertNotEqual(result.returncode, 0, f'{key}={invalid}')
        self.run_script('compat-set', 'com.example.game', 'frida_unhook', '600')
        self.run_script('compat-set', 'com.example.game', 'frida_unhook', '')
        self.arm_frida()
        conf = self.frida_conf()
        # an empty value clears the window and is recorded as 0
        self.assertEqual(conf['unhook'], '0')
        self.assertEqual(conf['rename'], '0')

    def test_legacy_fixed_names_are_cleaned(self):
        (self.lib / BOOTSTRAP).write_bytes(b'legacy bootstrap')
        (self.lib / GADGET).write_bytes(b'legacy gadget')
        (self.lib / 'libfrida_gadget.config.so').write_bytes(b'{}')
        self.arm_frida()
        conf = self.frida_conf()
        self.assertFalse((self.lib / BOOTSTRAP).exists())
        self.assertFalse((self.lib / GADGET).exists())
        self.assertFalse((self.lib / 'libfrida_gadget.config.so').exists())
        self.assertTrue((self.lib / conf['bootstrap']).exists())

    def test_armed_state_rejects_frida_config_changes(self):
        self.arm_frida()
        before = self.config.read_bytes()
        for key, value in [('frida', '0'), ('frida_port_roll', '0'), ('frida_source', 'bundled')]:
            result = self.run_script('set', key, value, check=False)
            self.assertNotEqual(result.returncode, 0, key)
            self.assertIn('请先解除附加', result.stdout)
        self.assertEqual(self.config.read_bytes(), before)
        self.control('disarm')
        self.assertIn('frida_port_roll=0', self.run_script('set', 'frida_port_roll', '0').stdout)

    def test_set_validations(self):
        before = self.config.read_bytes()
        for key, value in [('frida', '2'), ('frida_port_roll', '2'), ('frida_source', 'official'), ('frida_source', 'extended')]:
            self.assertNotEqual(self.run_script('set', key, value, check=False).returncode, 0, key)
        self.assertEqual(self.config.read_bytes(), before)
        self.assertIn('frida_source=bundled', self.run_script('set', 'frida_source', 'bundled').stdout)

    def test_missing_payload_fails_arm_and_rolls_back(self):
        (self.tools / GADGET).unlink()
        self.run_script('set', 'frida', '1')
        result = self.run_script('arm', check=False)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('frida payload missing', result.stdout)
        self.assertIn('arm blocked reason=payload-missing', self.frida_audit_log())
        self.assertEqual(list(self.lib.iterdir()), [])

    def test_hash_mismatch_fails_arm(self):
        (self.tools / 'FRIDA_SHA256').write_text('0' * 64 + '\n')
        self.run_script('set', 'frida', '1')
        result = self.run_script('arm', check=False)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('sha256', result.stdout)
        self.assertEqual(list(self.lib.iterdir()), [])

    def test_disarm_removes_everything_and_audits(self):
        self.arm_frida()
        conf_before = self.frida_conf()
        self.control('disarm')
        self.assertEqual(list(self.lib.iterdir()), [])
        audit = self.frida_audit_log()
        self.assertIn('disarmed pkg=com.example.game', audit)
        self.assertIn(conf_before['bootstrap'], audit)
        self.assertIn(conf_before['gadget'], audit)

    def test_uninstall_removes_frida_files(self):
        self.arm_frida()
        self.run_script(script='uninstall.sh')
        self.assertEqual(list(self.lib.iterdir()), [])


if __name__ == '__main__':
    unittest.main()
