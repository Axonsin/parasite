"""Verify socket-to-process ownership discovery against real procfs, without connecting."""
import json,os,socket,subprocess,tempfile,unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
class DiscoveryTests(unittest.TestCase):
 def test_real_inode_owner_and_readonly_status(self):
  listener=socket.socket(socket.AF_UNIX,socket.SOCK_STREAM)
  try:
   listener.bind('\0renderdoc_38927');listener.listen(1)
   with tempfile.TemporaryDirectory() as folder:
    pkg=Path('/proc/self/cmdline').read_bytes().split(b'\0')[0].decode()
    source=f'DATADIR={folder}; MODDIR={ROOT}/module; ACTIVE_TARGET={pkg}; json_escape() {{ printf %s "$1"; }}; . "$MODDIR/bin/rdoc-locks.sh"; . "$MODDIR/bin/rdoc-target.sh"; target_list; target_status'
    result=subprocess.run(['sh','-c',source],check=True,capture_output=True,text=True,timeout=10)
    items=result.stdout.splitlines();candidates=json.loads(items[0])['candidates']
    self.assertEqual(len(candidates),1);self.assertEqual(candidates[0]['pid'],os.getpid());self.assertEqual(candidates[0]['port'],38927)
    self.assertEqual(json.loads(items[1])['state'],'disconnected');self.assertEqual(list(Path(folder).iterdir()),[])
  finally:listener.close()

 def test_stopping_rejects_new_control_operations_before_acquiring_locks(self):
  with tempfile.TemporaryDirectory() as folder:
   root=Path(folder);(root/'stopping').touch()
   source=f'DATADIR={folder}; MODDIR={ROOT}/module; operation_lock() {{ touch "{folder}/unexpected-lock"; }}; . "$MODDIR/bin/rdoc-target.sh"; cmd_target trigger stale 1'
   result=subprocess.run(['sh','-c',source],capture_output=True,text=True,timeout=2)
   self.assertNotEqual(result.returncode,0);self.assertIn('stopping',result.stdout);self.assertFalse((root/'unexpected-lock').exists())
