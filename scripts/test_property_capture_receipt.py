"""Exercise production property completion logic without a device or real sleeps."""
import json
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]

class PropertyReceiptTests(unittest.TestCase):
    def run_case(self,partial=False):
        with tempfile.TemporaryDirectory() as folder:
            root=Path(folder);directory=root/'Android/media/com.example.game/files/RenderDoc';directory.mkdir(parents=True)
            (directory/'old.rdc').write_bytes(b'old')
            source=(ROOT/'module/bin/rdoc.sh').read_text(encoding='utf8')
            source=source[source.index('trigger_prop() {'):source.index('wait_for_capture() {')]
            source=source.replace('/sdcard/',str(root)+'/')
            script=root/'test.sh'
            script.write_text('''first_target() { echo com.example.game; }
prop_set() { :; }
json_escape() { printf '%s' "$1" | sed 's/\\\\/\\\\\\\\/g;s/"/\\\\"/g'; }
RDOC_REQUEST_ID=property-request
TRIGGER_WAIT=5
_ticks=0
sleep() {
  _ticks=$((_ticks+1))
  if [ "$_ticks" = 1 ]; then printf 1234 > "'''+str(directory)+'''/first frame.rdc"; fi
'''+('' if partial else '''  if [ "$_ticks" = 2 ]; then printf x > "'''+str(directory)+'''/second.rdc"; fi
  if [ "$_ticks" = 3 ]; then printf 12345678 > "'''+str(directory)+'''/second.rdc"; fi
''')+'''}
'''+source+'\ntrigger_prop 2 5\n',encoding='utf8')
            result=subprocess.run(['sh',str(script)],capture_output=True,text=True,timeout=5)
            if partial:
                self.assertNotEqual(result.returncode,0)
                self.assertNotIn('"captures"',result.stdout)
            else:
                self.assertEqual(result.returncode,0,result.stderr)
                receipt=json.loads(next(line for line in result.stdout.splitlines() if line.startswith('{')))
                self.assertEqual(receipt['request_id'],'property-request')
                self.assertEqual([c['name'] for c in receipt['captures']],['first frame.rdc','second.rdc'])
                self.assertEqual([c['size'] for c in receipt['captures']],[4,8])
                self.assertTrue(all(c['package']=='com.example.game' and c['mtime']>0 for c in receipt['captures']))
    def test_waits_for_all_requested_files_and_stable_sizes(self):self.run_case()
    def test_partial_capture_is_not_reported_as_complete(self):self.run_case(partial=True)

if __name__=='__main__':unittest.main()
