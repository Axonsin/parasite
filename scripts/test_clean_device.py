"""Cleanup reclaims staging and older displaced trees, and keeps the newest undo path.

The families are decided by pattern, so the checks below are about the two rules that
matter: staging always goes, and every recovery family keeps its newest entry.
"""
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

import clean_device

REMOTE = '/data/local/tmp'


class LocalDevice:
    """Maps device paths onto a temp directory and records what was asked for."""

    def __init__(self, folder):
        self.folder = folder
        self.calls = []
        # sh globs the mapped pattern itself, so the paths it is handed have to be
        # shell-shaped: a Windows path with backslashes never matches anything.
        self.as_posix = Path(folder, 'tmp').as_posix()

    def map(self, text):
        return text.replace(REMOTE, self.as_posix)

    def root(self, command, check=True):
        self.calls.append(command)
        result = subprocess.run(['sh', '-c', self.map(command)],
                                capture_output=True, text=True, check=check)
        # Listings come back as local paths; report them the way the device would, so the
        # assertions below stay about patterns and not about this machine's temp dir.
        result.stdout = result.stdout.replace(self.as_posix, REMOTE)
        return result


class CleanupTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.folder = Path(self.temp.name)
        self.tmp = self.folder / 'tmp'
        self.tmp.mkdir()
        self.device = LocalDevice(self.folder)

    def tearDown(self):
        self.temp.cleanup()

    def make(self, name, mtime):
        path = self.tmp / name
        path.mkdir(parents=True)
        (path / 'payload').write_text('x' * 32)
        os.utime(path, (mtime, mtime))
        return name

    def test_staging_is_reclaimed_and_the_newest_recovery_snapshot_survives(self):
        self.make('parasite-api4-stage-120000', 1000)
        self.make('parasite-realtime-update-abc', 1100)
        # Both of these are the same undo slot: deploy_release.py writes one or the other.
        self.make('parasite-rejected-api4-120000', 2000)
        self.make('parasite-old-runtime', 2100)
        doomed, kept = clean_device.collect(self.device)
        # Staging is consumed by the run that made it, so both copies go.
        self.assertIn('/data/local/tmp/parasite-api4-stage-120000', doomed)
        self.assertIn('/data/local/tmp/parasite-realtime-update-abc', doomed)
        # One slot, one survivor: the newest of the two names is the undo path.
        self.assertIn('/data/local/tmp/parasite-rejected-api4-120000', doomed)
        self.assertEqual(kept, ['/data/local/tmp/parasite-old-runtime'])
        self.assertNotIn('/data/local/tmp/parasite-old-runtime', doomed)

    def test_baseline_archives_are_only_touched_when_asked(self):
        path = self.tmp / 'parasite-layer-baseline.tar'
        path.write_text('layer')
        doomed, _ = clean_device.collect(self.device)
        self.assertNotIn('/data/local/tmp/parasite-layer-baseline.tar', doomed)
        doomed, _ = clean_device.collect(self.device, baselines=True)
        self.assertIn('/data/local/tmp/parasite-layer-baseline.tar', doomed)

    def test_keep_recovery_zero_reclaims_every_snapshot(self):
        self.make('parasite-layer-rollback-aa', 1000)
        self.make('parasite-layer-rollback-bb', 2000)
        _, kept = clean_device.collect(self.device, keep_recovery=1)
        self.assertEqual(kept, ['/data/local/tmp/parasite-layer-rollback-bb'])
        doomed, kept = clean_device.collect(self.device, keep_recovery=0)
        self.assertEqual(kept, [])
        self.assertEqual(len([p for p in doomed if 'layer-rollback' in p]), 2)

    def test_apply_removes_only_the_collected_paths(self):
        self.make('parasite-api4-stage-120000', 1000)
        self.make('parasite-old-runtime', 2000)
        survivor = self.tmp / 'unrelated'
        survivor.mkdir()
        count, freed = clean_device.clean(self.device, log=None)
        self.assertEqual(count, 1)
        self.assertGreater(freed, 0)
        self.assertFalse((self.tmp / 'parasite-api4-stage-120000').exists())
        self.assertTrue((self.tmp / 'parasite-old-runtime').is_dir())
        self.assertTrue(survivor.is_dir())

    def test_nothing_under_data_adb_is_named(self):
        # A regression guard: these patterns must stay inside /data/local/tmp. They are
        # deletable by design, and the module's own state lives under /data/adb.
        patterns = list(clean_device.STAGING_FAMILIES) + list(clean_device.BASELINES)
        for group in clean_device.RECOVERY_FAMILIES:
            patterns.extend(group)
        for pattern in patterns:
            self.assertTrue(pattern.startswith('/data/local/tmp/'), pattern)


if __name__ == '__main__':
    unittest.main(defaultTest='CleanupTests')
