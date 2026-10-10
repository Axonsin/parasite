"""Exercise the production realtime broker with real procfs identity/socket ownership."""
import json, os, signal, socket, struct, subprocess, tempfile, threading, time, unittest, uuid
from pathlib import Path
from test_native_trigger import packet, text, capture

ROOT = Path(__file__).resolve().parents[1]
def boot_ms(): return time.clock_gettime(time.CLOCK_BOOTTIME)*1000

class RealtimeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.build = tempfile.TemporaryDirectory()
        cls.binary = Path(cls.build.name)/'rdoc-control'
        subprocess.run(['cc', '-std=c99', '-D_DEFAULT_SOURCE', '-Wall', '-Wextra', '-Werror',
                        str(ROOT/'module/src/rdoc_control.c'), '-o', str(cls.binary)], check=True)
    @classmethod
    def tearDownClass(cls): cls.build.cleanup()
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(); self.root = Path(self.temp.name)
        self.data = self.root/'data'; self.app = self.root/'app'; self.mod = self.root/'module'
        for p in (self.data, self.app, self.mod/'bin', self.app/'parasite_realtime'): p.mkdir(parents=True)
        (self.mod/'bin/rdoc-control').symlink_to(self.binary)
        self.pkg = Path('/proc/self/cmdline').read_bytes().split(b'\0')[0].decode()
        (self.data/'config.sh').write_text(f"active_target='{self.pkg}'\ntrigger_wait='3'\n")
        (self.app/'parasite_token').write_text('test-token')
        self.server = self.start(); self.peer = None; self.listener = None; self.peer_errors = []; self.sent = []
    def start(self):
        p = subprocess.Popen([self.binary, '--serve', self.data, self.mod, self.app], stderr=subprocess.PIPE)
        self.wait(lambda: (self.app/'parasite_realtime_ready').exists())
        self.marker = json.loads((self.app/'parasite_realtime_ready').read_text())
        return p
    def tearDown(self):
        self.server.terminate(); self.server.communicate(timeout=5)
        pidfile = self.data/'target-control/worker.pid'
        if pidfile.exists():
            try: os.kill(int(pidfile.read_text().split()[0]), signal.SIGTERM)
            except ProcessLookupError: pass
        if self.listener: self.listener.close()
        if self.peer: self.peer.join(5)
        self.temp.cleanup()
        self.assertEqual(self.peer_errors, [])
    def wait(self, f, seconds=5):
        end=time.monotonic()+seconds
        while time.monotonic()<end:
            try:
                value=f()
                if value:return value
            except (FileNotFoundError,json.JSONDecodeError):pass
            time.sleep(.005)
        self.fail('wait timeout')
    def submit(self,args,id=None,deadline=None,instance=None,token='test-token'):
        id=id or str(uuid.uuid4()); folder=self.app/'parasite_realtime'
        payload=[token,'@protocol=4','@request='+id,'@deadline='+str(deadline or boot_ms()+5000),
                 '@instance='+(instance or self.marker['instance']),*args]
        tmp=folder/(id+'.tmp');tmp.write_text('\n'.join(payload)+'\n');tmp.replace(folder/(id+'.req'))
        return id
    def result(self,id):
        value=self.wait(lambda: (self.app/'parasite_realtime'/(id+'.res')).read_text()).split('\n')
        self.assertEqual(value[:3],['test-token','@protocol=4','@request='+id])
        return int(value[3]),'\n'.join(value[4:])
    def request(self,args,**kw):return self.result(self.submit(args,**kw))
    def socket(self,delay=.1):
        self.listener=socket.socket(socket.AF_UNIX);self.listener.bind('\0renderdoc_38927');self.listener.listen(1)
        def peer():
            try:
                with self.listener.accept()[0] as c:
                    c.settimeout(5);c.recv(64)
                    c.sendall(packet(2,struct.pack('<I',9)+text('fixture')+struct.pack('<I',os.getpid()))+
                              packet(5,struct.pack('<IBB',8,1,1)+text(''))+packet(13,struct.pack('<I',2))+packet(1))
                    while True:
                        b=c.recv(64)
                        if not b:break
                        kind=struct.unpack('<I',b[:4])[0];self.sent.append(kind)
                        if kind==6:
                            time.sleep(delay);path=self.root/('new-'+str(len(self.sent))+'.rdc');path.write_bytes(bytes(4096))
                            value=bytearray(capture(len(self.sent),str(path)));struct.pack_into('<Q',value,12,int(time.time()))
                            c.sendall(value)
            except (ConnectionResetError,BrokenPipeError):pass
            except Exception as e:self.peer_errors.append(repr(e))
        self.peer=threading.Thread(target=peer);self.peer.start()
        candidates=json.loads(self.request(['target','list'])[1])['candidates'];self.assertEqual(len(candidates),1)
        value=candidates[0]
        code,body=self.request(['target','connect',str(value['pid']),value['start_time'],str(value['port'])])
        self.assertEqual(code,0,body);return json.loads(body)['session']
    def test_independent_status_while_slow_agent_lock_is_held(self):
        import fcntl
        with (self.data/'operation.lock').open('w') as f:
            fcntl.flock(f,fcntl.LOCK_EX|fcntl.LOCK_NB)
            started=time.monotonic();code,body=self.request(['target','status'])
            self.assertEqual(code,0);self.assertLess(time.monotonic()-started,.1)
            self.assertEqual(json.loads(body)['state'],'disconnected')
    def test_readonly_requests_do_not_fill_the_durable_journal(self):
        for _ in range(20):self.assertEqual(self.request(['target','status'])[0],0)
        self.assertEqual(list((self.data/'realtime-journal').iterdir()),[])
    def test_expired_or_wrong_instance_has_no_side_effect(self):
        for kw in ({'deadline':boot_ms()-10},{'instance':'old-instance'}):
            code,body=self.request(['target','connect','1','1','38927'],**kw)
            self.assertNotEqual(code,0);self.assertIn('未执行',body)
        self.assertFalse((self.data/'target-control/worker.pid').exists())
    def test_invalid_token_is_not_executed(self):
        id=self.submit(['target','connect','1','1','38927'],token='wrong')
        time.sleep(.1);self.assertFalse((self.app/'parasite_realtime'/(id+'.res')).exists())
    def test_duplicate_capture_is_never_sent_twice_and_ready_has_no_collection_wait(self):
        session=self.socket();id=str(uuid.uuid4());started=boot_ms()
        code,body=self.request(['target','trigger',session,'1'],id=id)
        result=json.loads(body);self.assertEqual(code,0,body);self.assertLess(result['sent_elapsed_ms']-started,100)
        self.assertLess(boot_ms()-result['completed_elapsed_ms'],200)
        (self.app/'parasite_realtime'/(id+'.res')).unlink()
        self.assertEqual(self.request(['target','trigger',session,'1'],id=id),(code,body));self.assertEqual(self.sent.count(6),1)
        self.assertEqual(self.request(['target','trigger',session,'1'])[0],0)
    def test_capture_rejects_switch_and_cycle_but_status_remains_live(self):
        session=self.socket(delay=.5);id=self.submit(['target','trigger',session,'1'])
        self.wait(lambda:json.loads(self.request(['target','status'])[1])['capturing'])
        self.assertNotEqual(self.request(['target','cycle',session])[0],0)
        self.assertNotEqual(self.request(['target','connect',str(os.getpid()),'1','38927'])[0],0)
        self.assertEqual(self.result(id)[0],0)
    def test_query_recovers_original_capture_without_resending(self):
        session=self.socket();id=self.submit(['target','trigger',session,'1'])
        original=self.result(id)
        self.assertEqual(self.request(['target','query',id]),original)
        self.assertEqual(self.sent.count(6),1)
    def test_sync_coalesces_and_does_not_return_previous_done(self):
        (self.data/'sync-state.json').write_text('{"state":"done","request_id":"old"}')
        first=json.loads(self.request(['capture','sync-start'])[1])
        self.assertEqual(first['state'],'queued');self.assertNotEqual(first['request_id'],'old')
        second=json.loads(self.request(['capture','sync-start'])[1])
        self.assertEqual(first,second)
    def test_restart_rejects_old_instance_and_never_replays_pending_command(self):
        old=self.marker['instance'];self.server.terminate();self.server.communicate(timeout=5)
        (self.app/'parasite_realtime_ready').unlink(missing_ok=True);self.server=self.start()
        self.assertNotEqual(self.marker['instance'],old)
        self.assertNotEqual(self.request(['target','cycle','session'],instance=old)[0],0)
        id=str(uuid.uuid4());(self.data/'realtime-journal'/(id+'.pending')).write_text(old)
        code,body=self.request(['target','trigger','session','1'],id=id)
        self.assertNotEqual(code,0);self.assertIn('未重发',body)
    def test_completed_sync_result_survives_a_newer_task(self):
        identity=str(uuid.uuid4());results=self.data/'sync-results';results.mkdir()
        old={'state':'done','request_id':identity,'code':0}
        (results/(identity+'.json')).write_text(json.dumps(old))
        (self.data/'sync-state.json').write_text('{"state":"queued","request_id":"newer"}')
        code,body=self.request(['capture','sync-status',identity])
        self.assertEqual(code,0);self.assertEqual(json.loads(body),old)

if __name__=='__main__':unittest.main()
