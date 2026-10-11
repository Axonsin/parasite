"""Verify local-date rollover, restart append, lossless one-time legacy archival, relocation to the app media dir and the storage-window fallback."""
import os, subprocess, tempfile, unittest, time, datetime
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
class DailyLogTests(unittest.TestCase):
    def test_native_stream_midnight_and_restart(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder=Path(tmp);binary=folder/'rdoc-control';clock=folder/'clock';logs=folder/'logs'
            subprocess.run(['cc','-std=c99','-D_DEFAULT_SOURCE',str(ROOT/'module/src/rdoc_control.c'),'-o',str(binary)],check=True)
            env=dict(os.environ,RDOC_LOG_CLOCK_FILE=str(clock),TZ='Asia/Shanghai',RDOC_LOG_DIR=str(logs))
            def epoch(day): return str(int(datetime.datetime.fromisoformat(day).replace(tzinfo=datetime.timezone(datetime.timedelta(hours=8))).timestamp()))
            clock.write_text(epoch('2026-10-10T23:59:59'))
            p=subprocess.Popen([binary,'--log-stream',folder],stdin=subprocess.PIPE,text=True,env=env)
            try:
                p.stdin.write('Parasite before midnight\n');p.stdin.flush()
                end=time.monotonic()+2
                while not (logs/'runtime-2026-10-10.log').exists() and time.monotonic()<end:time.sleep(.01)
                self.assertTrue((logs/'runtime-2026-10-10.log').exists())
                self.assertEqual((logs/'runtime-2026-10-10.log').stat().st_mode&0o777,0o644)
                clock.write_text(epoch('2026-10-11T00:00:01'))
                p.stdin.write('RenderDoc after midnight\n');p.stdin.flush();p.stdin.close();p.wait(timeout=3)
            finally:
                if p.poll() is None:p.kill();p.wait()
            subprocess.run([binary,'--log-stream',folder],input='Parasite same day restart\n',text=True,env=env,check=True)
            self.assertIn('before midnight',(logs/'runtime-2026-10-10.log').read_text())
            self.assertEqual((logs/'runtime-2026-10-11.log').read_text().count('\n'),2)
    def test_native_stream_falls_back_to_legacy_dir(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder=Path(tmp);binary=folder/'rdoc-control';clock=folder/'clock'
            subprocess.run(['cc','-std=c99','-D_DEFAULT_SOURCE',str(ROOT/'module/src/rdoc_control.c'),'-o',str(binary)],check=True)
            blocked=folder/'blocked';blocked.write_text('x')  # a file: mkdir of the log dir under it must fail
            env=dict(os.environ,RDOC_LOG_CLOCK_FILE=str(clock),TZ='Asia/Shanghai',RDOC_LOG_DIR=str(blocked/'logs'))
            subprocess.run([binary,'--log-stream',folder],input='Parasite fallback line\n',text=True,env=env,check=True)
            day=datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=8))).date().isoformat()
            self.assertIn('fallback line',(folder/'logs'/('runtime-%s.log'%day)).read_text())
            self.assertEqual((folder/'logs'/('runtime-%s.log'%day)).stat().st_mode&0o777,0o600)
    def test_rollover_restart_and_legacy_retention(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder=Path(tmp);date=folder/'date';clock=folder/'clock';logs=folder/'logs'
            date.write_text('2026-10-10');clock.write_text('#!/bin/sh\ncat "'+str(date)+'"\n');clock.chmod(0o755)
            (folder/'agent.log').write_bytes(b'original\x00unchanged\n');(folder/'collect.log').write_text('legacy collect\n')
            def run(command):
                subprocess.run(['sh','-c','. "'+str(ROOT/'module/bin/rdoc-logs.sh')+'"; '+command],
                    env=dict(os.environ,DATADIR=str(folder),RDOC_LOG_DATE_COMMAND=str(clock),RDOC_LOG_DIR=str(logs)),check=True)
            run('archive_old_logs; daily_log agent first; daily_log control request-one')
            run('archive_old_logs; daily_log agent after-restart')
            self.assertEqual((folder/'logs/legacy-agent.log-migrated-2026-10-10').read_bytes(),b'original\x00unchanged\n')
            self.assertEqual((logs/'agent-2026-10-10.log').read_text().count('\n'),2)
            self.assertEqual((logs/'agent-2026-10-10.log').stat().st_mode&0o777,0o644)
            date.write_text('2026-10-11');run('archive_old_logs; daily_log agent after-midnight')
            self.assertIn('after-midnight',(logs/'agent-2026-10-11.log').read_text())
            self.assertIn('first',(logs/'agent-2026-10-10.log').read_text())
            self.assertFalse((folder/'logs/legacy-agent.log-migrated-2026-10-11').exists())
            self.assertTrue((logs/'control-2026-10-10.log').exists())
    def test_relocation_to_app_dir_is_idempotent(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder=Path(tmp);date=folder/'date';clock=folder/'clock';logs=folder/'app-logs'
            date.write_text('2026-10-11');clock.write_text('#!/bin/sh\ncat "'+str(date)+'"\n');clock.chmod(0o755)
            (folder/'logs').mkdir();(folder/'app-logs').mkdir()
            (folder/'logs/runtime-2026-10-10.log').write_text('old runtime\n')
            (folder/'logs/agent-2026-10-11.log').write_text('today pre-move\n')
            (folder/'logs/legacy-agent.log-migrated-2026-10-10').write_text('archived\n')
            def run(command):
                subprocess.run(['sh','-c','. "'+str(ROOT/'module/bin/rdoc-logs.sh')+'"; '+command],
                    env=dict(os.environ,DATADIR=str(folder),RDOC_LOG_DATE_COMMAND=str(clock),RDOC_LOG_DIR=str(logs)),check=True)
            run('relocate_logs; relocate_logs')
            self.assertEqual((logs/'runtime-2026-10-10.log').read_text(),'old runtime\n')
            self.assertEqual((logs/'runtime-2026-10-10.log').stat().st_mode&0o777,0o644)
            self.assertEqual((logs/'agent-2026-10-11.log').read_text(),'today pre-move\n')
            self.assertFalse((folder/'logs/runtime-2026-10-10.log').exists())
            # the legacy archives are history too: they move as well, only markers stay
            self.assertTrue((logs/'legacy-agent.log-migrated-2026-10-10').exists())
            self.assertFalse((folder/'logs/legacy-agent.log-migrated-2026-10-10').exists())
            self.assertTrue((folder/'logs/relocated').exists())
            run('daily_log agent post-relocate')
            self.assertIn('post-relocate',(logs/'agent-2026-10-11.log').read_text())
    def test_fallback_dir_when_app_dir_unavailable(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder=Path(tmp);date=folder/'date';clock=folder/'clock'
            date.write_text('2026-10-11');clock.write_text('#!/bin/sh\ncat "'+str(date)+'"\n');clock.chmod(0o755)
            blocked=folder/'blocked';blocked.write_text('x')  # a file: mkdir of the log dir under it must fail
            def run(command):
                subprocess.run(['sh','-c','. "'+str(ROOT/'module/bin/rdoc-logs.sh')+'"; '+command],
                    env=dict(os.environ,DATADIR=str(folder),RDOC_LOG_DATE_COMMAND=str(clock),RDOC_LOG_DIR=str(blocked/'logs')),check=True)
            run('daily_log agent during-storage-window')
            self.assertIn('during-storage-window',(folder/'logs/agent-2026-10-11.log').read_text())
if __name__=='__main__':unittest.main()
