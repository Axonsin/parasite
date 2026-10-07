"""Upgrade quiescence executes actual process checks against an isolated filesystem."""
import json, os, shlex, subprocess, tempfile, unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch
import deploy_release

ROOT_JOBS='/data/adb/parasite/export-jobs'
APP_JOBS='/data/user/0/com.rdcparasite.console/files/captures/exports'
class LocalDevice:
 def __init__(self,folder):self.folder=folder;self.calls=[]
 def map(self,text):return text.replace(ROOT_JOBS,str(self.folder/'root')).replace(APP_JOBS,str(self.folder/'app'))
 def root(self,command,check=True):
  self.calls.append(command)
  if command.startswith('chown '):return SimpleNamespace(stdout='',returncode=0)
  if command.startswith('ls -Zd '):return SimpleNamespace(stdout='u:object_r:app_data_file:s0 file',returncode=0)
  result=subprocess.run(['sh','-c',self.map(command)],capture_output=True,text=True,check=check)
  if command.startswith('find '):result.stdout=result.stdout.replace(str(self.folder/'root'),ROOT_JOBS).replace(str(self.folder/'app'),APP_JOBS)
  return result
 def write(self,path,value):Path(self.map(path)).write_text(value,encoding='utf8')
class UpgradeTests(unittest.TestCase):
 def setUp(self):
  self.temp=tempfile.TemporaryDirectory();self.folder=Path(self.temp.name)
  (self.folder/'root').mkdir();(self.folder/'app').mkdir();self.device=LocalDevice(self.folder)
 def tearDown(self):self.temp.cleanup()
 def record(self,path,value):
  target=Path(self.device.map(path));target.parent.mkdir(parents=True,exist_ok=True);target.write_text(json.dumps(value));return target
 def run_upgrade(self):
  with patch.object(deploy_release,'WORK',self.folder):deploy_release.quiesce_upgrade(self.device)
 def test_pending_tasks_are_aborted_but_completed_history_and_progress_are_retained(self):
  pending=self.record(ROOT_JOBS+'/abc/state.json',{'state':'copying','bytes':4,'total':8})
  complete=self.record(APP_JOBS+'/done.json',{'state':'done','uri':'existing://file'})
  app=self.record(APP_JOBS+'/queued.json',{'state':'queued','capture_id':'original'})
  progress=self.record(ROOT_JOBS+'/abc/progress.json',{'bytes':4,'total':8});original=complete.read_bytes()
  self.run_upgrade()
  self.assertEqual(json.loads(pending.read_text())['state'],'error')
  self.assertEqual(json.loads(app.read_text())['capture_id'],'original')
  self.assertEqual(complete.read_bytes(),original);self.assertEqual(json.loads(progress.read_text()),{'bytes':4,'total':8})
  self.assertEqual(len(json.loads((self.folder/'upgrade-task-state.json').read_text())),3)
 def process_case(self,reused):
  path=ROOT_JOBS+'/abc';state=self.record(path+'/state.json',{'state':'copying'})
  child=subprocess.Popen(['python3','-c','import time;time.sleep(30)','rdoc-export-worker.sh',path])
  try:
   start=Path('/proc/'+str(child.pid)+'/stat').read_text().rsplit(') ',1)[-1].split()[19]
   Path(self.device.map(path+'/worker.pid')).write_text(str(child.pid)+' '+('wrong-start' if reused else start))
   self.run_upgrade()
   self.assertEqual(json.loads(state.read_text())['state'],'error')
   if reused:self.assertIsNone(child.poll());self.assertFalse(any(c.startswith('kill ') for c in self.device.calls))
   else:self.assertIsNotNone(child.wait(timeout=2))
  finally:
   if child.poll() is None:child.kill();child.wait()
 def test_owned_active_worker_is_stopped_before_upgrade_error_is_published(self):self.process_case(False)
 def test_reused_pid_is_never_killed(self):self.process_case(True)
