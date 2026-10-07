"""Backup must cover central/removed/unknown files, reject changes/omissions and report empty explicitly."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT=Path(__file__).resolve().parents[1]
FAKE='''#!/usr/bin/env python3
import hashlib,json,os,pathlib,shlex,sys
state=pathlib.Path(os.environ['BACKUP_TEST_STATE']); config=json.loads(state.read_text())
command=shlex.split(sys.argv[-1])[2]
fault=os.environ.get('BACKUP_TEST_FAULT','')
if command.startswith('for d in '):
    config['scans']=config.get('scans',0)+1; state.write_text(json.dumps(config))
    paths=list(config['files'])
    if fault=='omit' and config['scans']>1: paths=paths[:-1]
    print('\\n'.join(paths)); sys.exit(0)
words=shlex.split(command); path=pathlib.Path(config['files'][words[-1]])
if words[0]=='stat':
    st=path.stat(); print(f'{st.st_dev}:{st.st_ino}:{st.st_size}:{int(st.st_mtime)}')
elif words[0]=='sha256sum': print(hashlib.sha256(path.read_bytes()).hexdigest()+'  '+words[-1])
elif words[0]=='cat':
    sys.stdout.buffer.write(path.read_bytes()); sys.stdout.flush()
    if fault=='change': path.write_bytes(path.read_bytes()+b'changed')
else: sys.exit(2)
'''

class BackupTests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory(); self.folder=Path(self.temp.name)
        self.adb=self.folder/'adb'; self.adb.write_text(FAKE); self.adb.chmod(0o755)
        self.state=self.folder/'state.json'; self.output=self.folder/'backup'
        self.files={}
        for n,source in enumerate(['/sdcard/Android/media/com.removed.game/files/RenderDoc/same.rdc',
                                    '/sdcard/Android/data/com.other.game/files/RenderDoc/same.rdc',
                                    '/sdcard/Android/media/com.rdcparasite.console/files/RenderDoc/unknown.rdc']):
            local=self.folder/f'file{n}'; local.write_bytes(bytes([n])*100); self.files[source]=str(local)
        self.state.write_text(json.dumps({'files':self.files}))
    def tearDown(self): self.temp.cleanup()
    def run_backup(self,fault=''):
        return subprocess.run([sys.executable,str(ROOT/'scripts/backup_captures.py'),'--adb',str(self.adb),
                               '--output',str(self.output)],capture_output=True,text=True,
                              env=dict(os.environ,BACKUP_TEST_STATE=str(self.state),BACKUP_TEST_FAULT=fault),timeout=20)
    def test_complete_inventory_and_duplicate_basenames(self):
        result=self.run_backup(); self.assertEqual(result.returncode,0,result.stderr)
        manifest=json.loads((self.output/'manifest.json').read_text())
        self.assertEqual(manifest['expected_count'],manifest['actual_count']); self.assertEqual(manifest['actual_count'],3)
        self.assertEqual(len({c['backup'] for c in manifest['files']}),3)
        self.assertTrue(all(c['sha256']==c['device_sha256'] for c in manifest['files']))
        self.assertTrue(manifest['complete'])
    def test_source_change_fails_and_never_claims_complete(self):
        result=self.run_backup('change'); self.assertNotEqual(result.returncode,0)
        self.assertNotIn('BACKUP_VERIFIED',result.stdout)
        self.assertFalse(json.loads((self.output/'manifest.json').read_text())['complete'])
    def test_inventory_omission_fails(self):
        result=self.run_backup('omit'); self.assertNotEqual(result.returncode,0)
        self.assertIn('inventory changed',result.stderr)
    def test_empty_is_reported_as_empty(self):
        self.state.write_text(json.dumps({'files':{}}))
        result=self.run_backup(); self.assertEqual(result.returncode,0,result.stderr)
        self.assertIn('BACKUP_EMPTY',result.stdout); self.assertNotIn('BACKUP_VERIFIED',result.stdout)
        manifest=json.loads((self.output/'manifest.json').read_text())
        self.assertTrue(manifest['empty']); self.assertFalse(manifest['complete'])