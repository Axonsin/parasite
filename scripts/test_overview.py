"""Exercise overview through the real shell API, forbidding expensive probes."""
import json
import os
from pathlib import Path
import subprocess
import unittest
from test_layer_deployment import DeploymentTests


class OverviewTests(unittest.TestCase):
    setUp = DeploymentTests.setUp
    tearDown = DeploymentTests.tearDown
    run_script = DeploymentTests.run_script
    def overview(self):
        result = self.run_script('overview')
        self.assertEqual(result.stderr, '')
        return json.loads(result.stdout)

    def test_metadata_only_even_with_a_large_layer(self):
        # stat is allowed since v0.11: the install probe's cache identity is one cheap
        # size/mtime stat, not a content scan (documented in API_4.md).
        for command in ('sha256sum', 'logcat', 'dumpsys', 'ls', 'settings', 'getprop'):
            path = self.bin / command
            path.write_text('#!/bin/sh\necho forbidden:' + command + ' >> "$PROBE_LOG"\nexit 99\n')
            path.chmod(0o755)
        # These functions must not run either, regardless of which shell utilities they use.
        script = self.module / 'bin/rdoc.sh'
        script.write_text(script.read_text().replace('  overview) cmd_overview ;;', '''  overview)
    file_sha() { echo hash >> "$PROBE_LOG"; return 99; }
    layer_supports_prop() { echo layer-scan >> "$PROBE_LOG"; return 99; }
    compat_status() { echo compat-log >> "$PROBE_LOG"; return 99; }
    cmd_captures() { echo captures >> "$PROBE_LOG"; return 99; }
    cmd_overview ;;'''))
        probes = self.root / 'probes'
        self.env['PROBE_LOG'] = str(probes)
        with (self.tools / 'libVkLayer_GLES_RenderDoc.so').open('wb') as layer:
            layer.truncate(400 * 1024 * 1024)
        before = self.config.read_bytes()
        state = self.overview()
        self.assertFalse(probes.exists(), probes.read_text() if probes.exists() else '')
        self.assertEqual(self.config.read_bytes(), before)
        self.assertEqual(state['api'], 4)
        self.assertTrue(state['capabilities']['overview'])
        self.assertFalse(state['armed'])
        self.assertFalse(state['agent']['running'])
        self.assertTrue(state['app']['installed'])
        self.assertNotIn('captures', state)
        self.assertNotIn('layer', state)
        self.assertEqual(state['target']['package'], state['active_target'])

    def test_deployed_alias_and_live_process(self):
        (self.lib / 'custom-alias.so').write_bytes(b'layer')
        (self.lib / 'parasite-compat.conf').write_text('deployed_name=custom-alias.so\n')
        (self.bin / 'pidof').write_text('#!/bin/sh\necho "123 124"\n')
        state = self.overview()
        self.assertTrue(state['armed'])
        self.assertTrue(state['target']['deployed'])
        self.assertEqual(state['target']['pid'], '123 124')

    def test_missing_target_and_console(self):
        (self.bin / 'pm').write_text('#!/bin/sh\nexit 1\n')
        state = self.overview()
        self.assertFalse(state['target']['installed'])
        self.assertFalse(state['app']['installed'])
        self.assertFalse(state['armed'])

    def test_agent_state_and_boot_setting(self):
        # A live unrelated PID must not be reported as our agent (PID reuse protection).
        start = Path(f'/proc/{os.getpid()}/stat').read_text().rsplit(') ', 1)[1].split()[19]
        (self.data / 'agent.pid').write_text(f'{os.getpid()} {start}')
        self.config.write_text(self.config.read_text() + 'agent=0\n')
        state = self.overview()
        self.assertFalse(state['agent']['running'])
        self.assertEqual(state['agent']['enabled'], 0)
        self.assertEqual(state['agent']['pid'], str(os.getpid()))


if __name__ == '__main__':
    unittest.main(defaultTest='OverviewTests')
