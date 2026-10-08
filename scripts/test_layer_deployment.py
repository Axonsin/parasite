"""Exercise deployment-name migration through the real shell control API."""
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


class DeploymentTests(unittest.TestCase):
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
        checker=self.module/'bin/rdoc-layer'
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
            'stat': "python3 -c 'import os,sys; print(os.stat(sys.argv[-1]).st_size)' \"$@\"",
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

    def run_script(self, *args, script='bin/rdoc.sh', check=True):
        return subprocess.run(['sh', str(self.module / script), *args], env=self.env,
                              text=True, capture_output=True, timeout=10, check=check)

    def control(self, command):
        return json.loads(self.run_script('control', command).stdout)

    def test_stock_deploys_alias_and_removes_legacy_file(self):
        (self.lib / SOURCE).write_bytes(b'old deployed layer')
        state = self.control('arm')
        self.assertTrue(state['state']['armed'])
        self.assertEqual((self.lib / DEPLOYED).read_bytes(), (self.tools / SOURCE).read_bytes())
        self.assertFalse((self.lib / SOURCE).exists())
        self.assertIn('put global gpu_debug_layers_gles ' + DEPLOYED,
                      (self.root / 'settings.log').read_text())
        # The EGL loader reads the GLES layer list from the debug.gles.layers property,
        # not from the settings above; without it GLES-only apps never load the layer.
        props = (self.root / 'props.log').read_text()
        self.assertIn('debug.gles.layers ' + DEPLOYED, props)
        self.assertTrue(json.loads(self.run_script('status').stdout)['targets'][0]['deployed'])
        # An alias deployment must still block changing/removing its source configuration.
        self.assertNotEqual(self.run_script('set', 'so_file', 'custom.so', check=False).returncode, 0)
        self.assertFalse(self.control('disarm')['state']['armed'])
        self.assertFalse((self.lib / DEPLOYED).exists())
        # Disarm must clear the property again; the log is append-only, so only the
        # last debug.gles.layers entry may carry a library name.
        gles = [line for line in (self.root / 'props.log').read_text().splitlines()
                if line.startswith('debug.gles.layers')]
        self.assertEqual(gles[-1].strip(), 'debug.gles.layers')

    def test_legacy_state_and_both_names_are_cleaned(self):
        (self.lib / SOURCE).write_bytes(b'legacy')
        self.assertTrue(json.loads(self.run_script('status').stdout)['armed'])
        (self.lib / DEPLOYED).write_bytes(b'alias')
        self.control('disarm')
        self.assertEqual(list(self.lib.iterdir()), [])

    def test_custom_filename_is_retired_without_changing_config(self):
        before=self.config.read_bytes()
        self.assertNotEqual(self.run_script('set', 'so_file', 'libVkLayer_Custom.so', check=False).returncode,0)
        self.assertNotEqual(self.run_script('import-layer', '/sdcard/Download/custom.so', check=False).returncode,0)
        self.assertEqual(self.config.read_bytes(),before)

    def test_missing_source_does_not_destroy_existing_deployment(self):
        (self.lib / SOURCE).write_bytes(b'legacy')
        (self.tools / SOURCE).unlink()
        result = self.run_script('control', 'arm', check=False)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual((self.lib / SOURCE).read_bytes(), b'legacy')

    def test_failed_stop_does_not_replace_a_running_apps_layer(self):
        (self.lib / SOURCE).write_bytes(b'currently mapped')
        (self.bin / 'ps').write_text('#!/bin/sh\necho "1234 com.example.game:child"\n')
        (self.bin / 'am').write_text('#!/bin/sh\nexit 1\n')
        result = self.run_script('control', 'arm', check=False)
        self.assertNotEqual(result.returncode, 0)
        self.assertTrue(json.loads(result.stdout)['state']['armed'])
        self.assertEqual((self.lib / SOURCE).read_bytes(), b'currently mapped')
        self.assertFalse((self.lib / DEPLOYED).exists())

    def test_uninstall_reads_lowercase_config_and_cleans_both_names(self):
        (self.lib / SOURCE).write_bytes(b'legacy')
        (self.lib / DEPLOYED).write_bytes(b'alias')
        self.run_script(script='uninstall.sh')
        self.assertEqual(list(self.lib.iterdir()), [])
        self.assertFalse(self.data.exists())

    def test_profiles_are_isolated_and_applied_at_arm(self):
        self.run_script('target-add', 'com.example.second')
        self.run_script('compat-set', 'com.example.game', 'hook_policy', 'legacy')
        self.run_script('compat-set', 'com.example.game', 'deployment_name', 'original')
        self.control('arm')
        self.assertTrue((self.lib / SOURCE).exists())
        self.assertFalse((self.lib / DEPLOYED).exists())
        self.assertEqual((self.lib / 'parasite-compat.conf').read_text(), 'hook_policy=legacy\n')
        result = self.run_script('compat-set', 'com.example.game', 'hook_policy', 'auto', check=False)
        self.assertNotEqual(result.returncode, 0)
        self.control('disarm')
        self.assertFalse((self.lib / 'parasite-compat.conf').exists())
        self.run_script('select-target', 'com.example.second')
        state = json.loads(self.run_script('status').stdout)['compatibility']
        self.assertEqual(state['hook_policy'], 'auto')
        self.assertEqual(state['deployment_name'], 'parasite')
        self.assertEqual(state['runtime_hook'], 'unknown')
        self.control('arm')
        self.assertTrue((self.lib / DEPLOYED).exists())
        self.assertEqual((self.lib / 'parasite-compat.conf').read_text(), 'hook_policy=auto\n')
        self.control('disarm')
        self.run_script('select-target', 'com.example.game')
        self.assertEqual(json.loads(self.run_script('status').stdout)['compatibility']['hook_policy'], 'legacy')

    def test_gles_prop_lists_every_deployed_name(self):
        # Targets may deploy under different names via per-target compat; the EGL
        # loader reads a comma list, so arming several targets must cover them all.
        self.run_script('target-add', 'com.example.second')
        self.run_script('compat-set', 'com.example.game', 'deployment_name', 'original')
        self.run_script('arm', 'com.example.game', 'com.example.second')
        self.assertIn('debug.gles.layers ' + SOURCE + ',' + DEPLOYED,
                      (self.root / 'props.log').read_text())
        self.control('disarm')
        gles = [line for line in (self.root / 'props.log').read_text().splitlines()
                if line.startswith('debug.gles.layers')]
        self.assertEqual(gles[-1].strip(), 'debug.gles.layers')

    def test_disguise_aliases_deploy_and_clean(self):
        # khronos deploys under Android's own validation-layer name; random rolls a
        # fresh suffix every arm. Both must be recorded in the profile so removal
        # still finds them, and a re-arm must not leave the previous alias behind.
        self.control('disarm')
        self.run_script('compat-set', 'com.example.game', 'deployment_name', 'khronos')
        self.control('arm')
        self.assertTrue((self.lib / 'libVkLayer_khronos_validation.so').exists())
        self.assertIn('deployed_name=libVkLayer_khronos_validation.so',
                      (self.lib / 'parasite-compat.conf').read_text())
        props = (self.root / 'props.log').read_text()
        self.assertIn('debug.gles.layers libVkLayer_khronos_validation.so', props)

        self.control('disarm')
        self.assertFalse((self.lib / 'libVkLayer_khronos_validation.so').exists())
        self.run_script('compat-set', 'com.example.game', 'deployment_name', 'random')
        self.control('arm')
        names = [p.name for p in self.lib.iterdir() if p.name.startswith('libVkLayer_')]
        self.assertEqual(len(names), 1)
        first = names[0]
        self.assertRegex(first, r'^libVkLayer_GLES_[0-9a-f]{6}\.so$')
        self.assertIn('debug.gles.layers ' + first,
                      (self.root / 'props.log').read_text())
        self.assertIn('deployed_name=' + first,
                      (self.lib / 'parasite-compat.conf').read_text())
        # a second arm rolls a different suffix and removes the old alias
        self.control('arm')
        names2 = [p.name for p in self.lib.iterdir() if p.name.startswith('libVkLayer_')]
        self.assertEqual(len(names2), 1)
        self.assertNotEqual(names2[0], first)
        props = (self.root / 'props.log').read_text()
        self.assertEqual(props.count('debug.gles.layers ' + first), 1)
        self.assertIn('debug.gles.layers ' + names2[0], props)
        self.control('disarm')
        self.assertEqual(
            [p.name for p in self.lib.iterdir() if p.name.startswith('libVkLayer_')], [])

    def test_invalid_profile_does_not_write(self):
        for args in [('com.unknown.game', 'hook_policy', 'legacy'),
                     ('../escape', 'hook_policy', 'auto'),
                     ('com.example.game', 'hook_policy', 'invalid'),
                     ('com.example.game', 'unexpected', 'auto')]:
            self.assertNotEqual(self.run_script('compat-set', *args, check=False).returncode, 0)
        self.assertFalse((self.data / 'compat').exists())


if __name__ == '__main__':
    unittest.main()
