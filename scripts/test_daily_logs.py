"""Verify local-date rollover, restart append and lossless one-time legacy archival."""
import os, subprocess, tempfile, unittest, time, datetime
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
class DailyLogTests(unittest.TestCase):
    def test_native_stream_midnight_and_restart(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder=Path(tmp);binary=folder/'rdoc-control';clock=folder/'clock'
            subprocess.run(['cc','-std=c99','-D_DEFAULT_SOURCE',str(ROOT/'module/src/rdoc_control.c'),'-o',str(binary)],check=True)
            env=dict(os.environ,RDOC_LOG_CLOCK_FILE=str(clock),TZ='Asia/Shanghai')
            def epoch(day): return str(int(datetime.datetime.fromisoformat(day).replace(tzinfo=datetime.timezone(datetime.timedelta(hours=8))).timestamp()))
            clock.write_text(epoch('2026-10-10T23:59:59'))
            p=subprocess.Popen([binary,'--log-stream',folder],stdin=subprocess.PIPE,text=True,env=env)
            try:
                p.stdin.write('Parasite before midnight\n');p.stdin.flush()
                end=time.monotonic()+2
                while not (folder/'logs/runtime-2026-10-10.log').exists() and time.monotonic()<end:time.sleep(.01)
                self.assertTrue((folder/'logs/runtime-2026-10-10.log').exists())
                clock.write_text(epoch('2026-10-11T00:00:01'))
                p.stdin.write('RenderDoc after midnight\n');p.stdin.flush();p.stdin.close();p.wait(timeout=3)
            finally:
                if p.poll() is None:p.kill();p.wait()
            subprocess.run([binary,'--log-stream',folder],input='Parasite same day restart\n',text=True,env=env,check=True)
            self.assertIn('before midnight',(folder/'logs/runtime-2026-10-10.log').read_text())
            self.assertEqual((folder/'logs/runtime-2026-10-11.log').read_text().count('\n'),2)
    def test_rollover_restart_and_legacy_retention(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder=Path(tmp);date=folder/'date';clock=folder/'clock'
            date.write_text('2026-10-10');clock.write_text('#!/bin/sh\ncat "'+str(date)+'"\n');clock.chmod(0o755)
            (folder/'agent.log').write_bytes(b'original\x00unchanged\n');(folder/'collect.log').write_text('legacy collect\n')
            def run(command):
                subprocess.run(['sh','-c','. "'+str(ROOT/'module/bin/rdoc-logs.sh')+'"; '+command],
                    env=dict(os.environ,DATADIR=str(folder),RDOC_LOG_DATE_COMMAND=str(clock)),check=True)
            run('archive_old_logs; daily_log agent first; daily_log control request-one')
            run('archive_old_logs; daily_log agent after-restart')
            self.assertEqual((folder/'logs/legacy-agent.log-migrated-2026-10-10').read_bytes(),b'original\x00unchanged\n')
            self.assertEqual((folder/'logs/agent-2026-10-10.log').read_text().count('\n'),2)
            date.write_text('2026-10-11');run('archive_old_logs; daily_log agent after-midnight')
            self.assertIn('after-midnight',(folder/'logs/agent-2026-10-11.log').read_text())
            self.assertIn('first',(folder/'logs/agent-2026-10-10.log').read_text())
            self.assertFalse((folder/'logs/legacy-agent.log-migrated-2026-10-11').exists())
            self.assertTrue((folder/'logs/control-2026-10-10.log').exists())
if __name__=='__main__':unittest.main()
