"""Exercise the production persistent controller against protocol-9 UNIX peers."""
import json,os,socket,struct,subprocess,tempfile,threading,time,unittest
from pathlib import Path
from test_native_trigger import packet,text,capture as old_capture
CAPTURE_BASE=''
def capture(identity,path):
 path=str(Path(CAPTURE_BASE)/Path(path).name);Path(path).write_bytes(bytes(4096))
 value=bytearray(old_capture(identity,path));struct.pack_into("<Q",value,12,int(time.time()));return bytes(value)
ROOT=Path(__file__).resolve().parents[1]
class PersistentTests(unittest.TestCase):
 @classmethod
 def setUpClass(cls):
  cls.temp=tempfile.TemporaryDirectory();cls.binary=str(Path(cls.temp.name)/'control')
  subprocess.run(['cc','-std=c99','-D_DEFAULT_SOURCE','-Wall','-Wextra','-Werror',str(ROOT/'module/src/rdoc_control.c'),'-o',cls.binary],check=True)
 @classmethod
 def tearDownClass(cls):cls.temp.cleanup()
 def run_controller(self,peer,test,force=0,overlay=False):
  with tempfile.TemporaryDirectory() as folder:
   global CAPTURE_BASE
   CAPTURE_BASE=folder
   root=Path(folder);lease=root/'lease';lease.write_text('owner\n')
   port=47000+os.getpid()%10000;listener=socket.socket(socket.AF_UNIX,socket.SOCK_STREAM)
   listener.bind('\0renderdoc_'+str(port));listener.listen(1);errors=[]
   def serve():
    try:
     with listener.accept()[0] as c:c.settimeout(5);peer(c)
    except (BrokenPipeError,ConnectionResetError):pass
    except Exception as e:errors.append(e)
    finally:listener.close()
   t=threading.Thread(target=serve);t.start()
   pid=os.getpid();start=Path('/proc/self/stat').read_text().rsplit(') ',1)[1].split()[19]
   pkg=Path('/proc/self/cmdline').read_bytes().split(b'\0')[0].decode()
   p=subprocess.Popen([self.binary,folder,str(port),str(pid),start,pkg,'session',str(force),str(lease) if overlay else '', 'owner'],stdout=subprocess.PIPE,stderr=subprocess.PIPE)
   try:test(root,p)
   finally:p.terminate();p.communicate(timeout=5);t.join(6)
   self.assertFalse(t.is_alive());self.assertEqual(errors,[])
 def wait(self,root,predicate):
  end=time.monotonic()+6
  while time.monotonic()<end:
   try:
    value=json.loads((root/'status.json').read_text())
    if predicate(value):return value
   except (FileNotFoundError,json.JSONDecodeError):pass
   time.sleep(.05)
  self.fail('state timeout')
 def request(self,root,id,op,session='session',frames=1,wait=1):
  tmp=root/'request.tmp';tmp.write_text(f'{id} {session} {op} {frames} {wait}\n');tmp.replace(root/'request')
  end=time.monotonic()+4
  while time.monotonic()<end:
   try:return json.loads((root/(id+'.reply')).read_text())
   except (FileNotFoundError,json.JSONDecodeError):time.sleep(.05)
  self.fail('reply timeout')
 def initial(self,c,windows=2):
  hello=c.recv(64);self.assertEqual(hello[24],0)
  data=packet(2,struct.pack('<I',9)+text('fixture')+struct.pack('<I',os.getpid()))
  data+=capture(1,'/sdcard/history.rdc')
  data+=packet(5,struct.pack('<IBB',8,1,1)+text(''))+packet(5,struct.pack('<IBB',9,0,0)+text('unavailable "device"'))
  if windows is not None:data+=packet(13,struct.pack('<I',windows))
  data+=packet(1)
  for i in range(0,len(data),11):c.sendall(data[i:i+11])
 def test_state_cycle_history_and_capture_share_one_connection(self):
  def peer(c):
   self.initial(c)
   self.assertEqual(struct.unpack('<I',c.recv(64)[:4])[0],12)
   self.assertEqual(struct.unpack('<I',c.recv(64)[:4])[0],6)
   c.sendall(capture(1,'/sdcard/history.rdc')+capture(2,'/sdcard/new.rdc'))
   time.sleep(.3)
  def test(root,p):
   s=self.wait(root,lambda s:s['state']=='connected')
   self.assertEqual(s['windows'],2);self.assertEqual([a['name'] for a in s['apis']],['Vulkan','OpenGLES'])
   self.assertEqual(s['apis'][1]['supportMessage'],'unavailable "device"')
   self.assertNotEqual(self.request(root,'stale','cycle',session='old')['code'],0)
   self.assertEqual(self.request(root,'cycle','cycle')['message'],'切换命令已发送')
   self.assertEqual(self.request(root,'capture','trigger')['capture'],str(root/'new.rdc'))
  self.run_controller(peer,test)
 def test_missing_window_notification_remains_unknown_and_capture_disabled(self):
  def peer(c):self.initial(c,None);time.sleep(2)
  def test(root,p):
   s=self.wait(root,lambda s:s['state']=='connected');self.assertIsNone(s['windows'])
   self.assertNotEqual(self.request(root,'capture','trigger')['code'],0)
  self.run_controller(peer,test)
 def test_busy_name_and_explicit_takeover_bit(self):
  def peer(c):
   hello=c.recv(64);self.assertEqual(hello[24],1)
   c.sendall(packet(3,struct.pack('<I',9)+text('fixture')+text('Desktop RenderDoc')))
  def test(root,p):
   s=self.wait(root,lambda s:s['state']=='busy');self.assertEqual(s['client'],'Desktop RenderDoc');self.assertEqual(s['apis'],[])
  self.run_controller(peer,test,force=1)
 def test_handshake_pid_mismatch_is_rejected(self):
  def peer(c):c.recv(64);c.sendall(packet(2,struct.pack('<I',9)+text('fixture')+struct.pack('<I',1)));time.sleep(.3)
  def test(root,p):self.assertIn('PID',self.wait(root,lambda s:s['state']=='disconnected')['message'])
  self.run_controller(peer,test)
 def test_capture_deadline_under_continuous_messages(self):
  def peer(c):
   self.initial(c);c.recv(64)
   for _ in range(180):c.sendall(packet(11,struct.pack('<f',.5)));time.sleep(.01)
  def test(root,p):
   self.wait(root,lambda s:s['state']=='connected');start=time.monotonic()
   self.assertNotEqual(self.request(root,'capture','trigger')['code'],0);self.assertLess(time.monotonic()-start,2)
  self.run_controller(peer,test)
 def test_close_lease_during_capture_finishes_then_releases(self):
  def peer(c):
   self.initial(c);c.recv(64);time.sleep(1);c.sendall(capture(2,'/sdcard/new.rdc'));time.sleep(2)
  def test(root,p):
   self.wait(root,lambda s:s['state']=='connected')
   # Eliminate startup grace, but a capture remains in flight when release is observed.
   tmp=root/'request.tmp';tmp.write_text('capture session trigger 1 20\n');tmp.replace(root/'request')
   self.wait(root,lambda s:s['capturing'])
   (root/'lease').write_text('released\n')
   self.assertNotEqual(self.request(root,'cycle-during-capture','cycle')['code'],0)
   self.wait(root,lambda s:s['state']=='disconnected')
   self.assertEqual(json.loads((root/'capture.reply').read_text())['capture'],str(root/'new.rdc'))
  self.run_controller(peer,test,overlay=True)
 def test_closing_overlay_lease_releases_idle_connection(self):
  def peer(c):self.initial(c);time.sleep(2)
  def test(root,p):
   self.wait(root,lambda s:s['state']=='connected');(root/'lease').write_text('released\n')
   self.wait(root,lambda s:s['state']=='disconnected')
  self.run_controller(peer,test,overlay=True)
 def test_duplicate_worker_cannot_acquire_lifetime_lock(self):
  def peer(c):self.initial(c);time.sleep(2)
  def test(root,p):
   self.wait(root,lambda s:s['state']=='connected')
   second=subprocess.run(p.args,capture_output=True,timeout=2)
   self.assertNotEqual(second.returncode,0);self.assertIsNone(p.poll())
  self.run_controller(peer,test)
 def test_multiframe_holds_session_and_ignores_late_historical_timestamp(self):
  def peer(c):
   self.initial(c);request=c.recv(64);self.assertEqual(struct.unpack('<I',request[8:12])[0],2)
   c.sendall(old_capture(99,'/sdcard/late-history.rdc')+capture(2,'/sdcard/new-first.rdc'))
   time.sleep(.8);c.sendall(capture(3,'/sdcard/new-last.rdc'));time.sleep(.2)
  def test(root,p):
   self.wait(root,lambda s:s['state']=='connected')
   tmp=root/'request.tmp';tmp.write_text('capture session trigger 2 3\n');tmp.replace(root/'request')
   self.wait(root,lambda s:s['capturing']);self.assertFalse((root/'capture.reply').exists())
   self.assertNotEqual(self.request(root,'cycle-inflight','cycle')['code'],0)
   end=time.monotonic()+4
   while not (root/'capture.reply').exists() and time.monotonic()<end:time.sleep(.05)
   result=json.loads((root/'capture.reply').read_text())
   self.assertEqual(result['capture'],str(root/'new-last.rdc'))
   self.assertEqual([c['name'] for c in result['captures']],['new-first.rdc','new-last.rdc'])
   self.assertEqual([c['size'] for c in result['captures']],[4096,4096])
   self.assertTrue(all(c['package'] and c['mtime']>0 for c in result['captures']))
  self.run_controller(peer,test)
 def test_missing_capture_file_returns_failure_and_releases_session(self):
  def peer(c):
   self.initial(c);c.recv(64);value=capture(2,'/sdcard/missing.rdc');(Path(CAPTURE_BASE)/'missing.rdc').unlink();c.sendall(value);time.sleep(.2)
  def test(root,p):
   self.wait(root,lambda s:s['state']=='connected')
   self.assertNotEqual(self.request(root,'capture','trigger')['code'],0)
   self.wait(root,lambda s:s['state']=='disconnected')
  self.run_controller(peer,test)
 def test_pid_publish_failure_cannot_leave_an_unmanaged_worker(self):
  import fcntl
  with tempfile.TemporaryDirectory() as folder:
   root=Path(folder);(root/'worker.pid.tmp').symlink_to('/dev/full')
   start=Path('/proc/self/stat').read_text().rsplit(') ',1)[1].split()[19]
   pkg=Path('/proc/self/cmdline').read_bytes().split(bytes([0]))[0].decode()
   result=subprocess.run([self.binary,folder,'38927',str(os.getpid()),start,pkg,'session','0','','owner'],capture_output=True,timeout=2)
   self.assertNotEqual(result.returncode,0);self.assertFalse((root/'worker.pid').exists())
   with (root/'lifetime.lock').open('w') as fd:fcntl.flock(fd,fcntl.LOCK_EX|fcntl.LOCK_NB)
if __name__=='__main__':unittest.main()
