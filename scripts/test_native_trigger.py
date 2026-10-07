"""Stream-level tests for the actual standalone RenderDoc 1.46 trigger implementation."""
import os
from pathlib import Path
import socket
import struct
import subprocess
import tempfile
import threading
import time
import unittest

ROOT = Path(__file__).resolve().parents[1]

def text(value):
    value = value.encode(); return struct.pack('<I', len(value)) + value

def packet(kind, body=b''):
    value = struct.pack('<II', kind, 0) + body
    return value + b'\0' * (-len(value) % 64)

def handshake():
    return packet(2, struct.pack('<I', 9) + text('fixture') + struct.pack('<I', 123))

def capture(identity, path):
    value = struct.pack('<II', 4, 0) + struct.pack('<IQ', identity, 1) + text(path)
    thumb = b'/sdcard/THIS_IS_NOT_A_CAPTURE.rdc\0' * 3
    value += struct.pack('<Q', len(thumb)); value += b'\0' * (-len(value) % 64)
    value += thumb + struct.pack('<IIQ', 8, 100, 4096) + text('title')
    return value + b'\0' * (-len(value) % 64)


class NativeStreamTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp = tempfile.TemporaryDirectory()
        cls.binary = str(Path(cls.temp.name) / 'trigger')
        subprocess.run(['cc','-std=c99','-D_DEFAULT_SOURCE','-Wall','-Wextra','-Werror',
                        str(ROOT / 'module/src/rdoc_trigger.c'),'-o',cls.binary],check=True)

    @classmethod
    def tearDownClass(cls): cls.temp.cleanup()

    def run_peer(self, handler, wait=0.3):
        port = 45000 + os.getpid() % 10000
        listener = socket.socket(socket.AF_UNIX,socket.SOCK_STREAM)
        listener.bind('\0renderdoc_' + str(port)); listener.listen(1)
        errors = []
        def serve():
            try:
                with listener.accept()[0] as conn:
                    conn.settimeout(5); handler(conn)
            except (BrokenPipeError, ConnectionResetError): pass
            except Exception as error: errors.append(error)
            finally: listener.close()
        thread = threading.Thread(target=serve); thread.start()
        started = time.monotonic()
        result = subprocess.run([self.binary,'-p',str(port),'-w',str(wait),'-t','1'],capture_output=True,text=True,timeout=8)
        duration = time.monotonic()-started; thread.join(6)
        self.assertFalse(thread.is_alive()); self.assertEqual(errors,[])
        return result,duration

    def test_fragmented_handshake_and_coalesced_history_keep_capture_identity(self):
        def peer(conn):
            conn.recv(64)
            initial = handshake() + capture(1,'/sdcard/old.rdc') + packet(5,struct.pack('<IBB',8,1,1)+text(''))
            for offset in range(0,len(initial),7): conn.sendall(initial[offset:offset+7])
            self.assertEqual(struct.unpack('<I',conn.recv(64)[:4])[0],6)
            conn.sendall(capture(1,'/sdcard/old.rdc')+capture(2,'/sdcard/new.rdc'))
            time.sleep(.1)
        result,_ = self.run_peer(peer)
        self.assertEqual(result.returncode,0,result.stderr)
        self.assertIn('CAPTURE /sdcard/new.rdc',result.stdout)
        self.assertNotIn('CAPTURE /sdcard/old.rdc',result.stdout)
        self.assertNotIn('THIS_IS_NOT',result.stdout)

    def test_capture_path_split_over_multiple_reads(self):
        def peer(conn):
            conn.recv(64); conn.sendall(handshake()); conn.recv(64)
            value = capture(5,'/sdcard/path with space.rdc')
            for offset in range(0,len(value),11): conn.sendall(value[offset:offset+11]); time.sleep(.001)
            time.sleep(.1)
        result,_=self.run_peer(peer)
        self.assertEqual(result.returncode,0,result.stderr)
        self.assertIn('CAPTURE /sdcard/path with space.rdc',result.stdout)

    def test_post_trigger_continuous_messages_obey_total_timeout(self):
        def peer(conn):
            conn.recv(64); conn.sendall(handshake()); conn.recv(64)
            for _ in range(80): conn.sendall(packet(11,struct.pack('<f',.5))); time.sleep(.01)
        result,duration=self.run_peer(peer,wait=.2)
        self.assertNotEqual(result.returncode,0)
        self.assertIn('NO_CAPTURE',result.stdout)
        self.assertLess(duration,2)

    def test_disconnect_in_partial_packet_is_error(self):
        def peer(conn):
            conn.recv(64); conn.sendall(handshake()); conn.recv(64); conn.sendall(capture(2,'/sdcard/new.rdc')[:35])
        result,_=self.run_peer(peer)
        self.assertNotEqual(result.returncode,0)
        self.assertIn('disconnected',result.stderr)

    def test_disconnect_before_write_does_not_die_from_sigpipe(self):
        result,_=self.run_peer(lambda conn: None)
        self.assertGreater(result.returncode,0)

    def test_fd_fallback_keeps_lock_in_parent_and_process_exit_releases(self):
        import fcntl
        lock=Path(self.temp.name)/'lock'
        with lock.open('w') as first, lock.open('w') as second:
            self.assertEqual(subprocess.run([self.binary,'--lock-fd',str(first.fileno())],pass_fds=(first.fileno(),)).returncode,0)
            with self.assertRaises(BlockingIOError): fcntl.flock(second,fcntl.LOCK_EX|fcntl.LOCK_NB)
        with lock.open('w') as third: fcntl.flock(third,fcntl.LOCK_EX|fcntl.LOCK_NB)