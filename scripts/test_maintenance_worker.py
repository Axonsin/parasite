"""Restart the production scheduler and verify task identity, cache publication and durable results."""
import json,os,subprocess,tempfile,time,unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
class MaintenanceTests(unittest.TestCase):
    def test_restart_resumes_id_and_completed_result_survives_next_task(self):
        with tempfile.TemporaryDirectory() as directory:
            data=Path(directory);script=data/'cli.sh'
            script.write_text('#!/bin/sh\nprintf "%s:%s\\n" "$RDOC_BACKGROUND_MAINTENANCE" "$*" >> "$DATADIR/calls"\ncase "$*" in "capture list") echo "[]";; status) echo "{}";; esac\n')
            (data/'sync-state.json').write_text('{"state":"running","request_id":"original-job"}')
            process=subprocess.Popen(['sh',str(ROOT/'module/bin/rdoc-maintenance.sh'),str(ROOT/'module'),str(data)],env=dict(os.environ,DATADIR=str(data),RDOC_SCRIPT=str(script)),stdout=subprocess.PIPE,stderr=subprocess.PIPE)
            def wait(identity):
                path=data/'sync-results'/(identity+'.json');end=time.monotonic()+5
                while time.monotonic()<end:
                    if path.exists():return json.loads(path.read_text())
                    time.sleep(.02)
                self.fail('Missing completed result '+identity)
            try:
                old=wait('original-job');self.assertEqual(old['state'],'done')
                self.assertEqual((data/'captures-cache.json').read_text().strip(),'[]')
                (data/'sync-request').write_text('new-job')
                self.assertEqual(wait('new-job')['state'],'done')
                self.assertEqual(json.loads((data/'sync-results/original-job.json').read_text()),old)
                self.assertIn('1:capture sync',(data/'calls').read_text())
            finally:
                process.terminate();output,error=process.communicate(timeout=5)
                self.assertEqual(error,b'',error.decode(errors='replace'))
if __name__=='__main__':unittest.main()
