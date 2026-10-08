"""Close the Android overlay while the selected real-game socket captures ten frames."""
import concurrent.futures,json,shlex,time
from pathlib import Path
from validate_release import Device,snapshot,restore,APP
from validate_live_overlay import UI,WORK

def main():
 d=Device();ui=UI(d);before=snapshot(d);checks=[];owned=set();original={c['capture_id']:d.hash(c['path']) for c in before['status']['captures']}
 report={'checks':checks,'complete':False,'before':before}
 def publish():(WORK/'inflight-device-validation.json').write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf8')
 def check(name,value,detail=None):
  checks.append({'check':name,'passed':bool(value),'detail':detail});publish();print(('PASS ' if value else 'FAIL ')+name,flush=True);assert value,detail
 def state():return json.loads(d.run('target','status').stdout)
 def stop_agent():
  if not d.status()['agent']['running']:return
  stopped=d.run('agent','stop',check=False)
  end=time.monotonic()+30
  while d.status()['agent']['running'] and time.monotonic()<end:time.sleep(.3)
  assert not d.status()['agent']['running'],stopped.stdout
 try:
  d.adb('shell','am','force-stop',APP);d.run('agent','stop')
  # This test targets lease destruction; leave file collection to an explicit sync afterward.
  d.run('set','collect','0');d.run('arm');d.run('launch')
  activity=json.loads(d.run('launch-info',before['status']['config']['active_target']).stdout)['effective_activity']
  d.run('agent','start');ui.start();d.adb('shell','am','start','-n',activity)
  end=time.monotonic()+90
  while time.monotonic()<end:
   live=state()
   if live.get('state')=='connected' and live.get('windows') and any(a['supported'] and a['presenting'] for a in live['apis']):break
   time.sleep(.5)
  check('in-flight test owns a real overlay session',live.get('state')=='connected' and live['owner']=='overlay',live)
  ui.panel();time.sleep(3);d.screenshot(WORK/'overlay-final-game.png')
  previous={c['capture_id'] for c in d.status()['captures']}
  watcher='/data/local/tmp/parasite-inflight-watch'
  command=('count=0; while ! grep -q '+shlex.quote('"capturing":true')+
   ' /data/adb/parasite/target-control/status.json; do count=$((count+1)); [ "$count" -lt 3000 ] || exit 1; sleep 0.01; done; '
   'cat /data/adb/parasite/target-control/status.json > '+watcher+'.before; '
   'am stopservice -n '+APP+'/.OverlayService; count=0; '
   'while [ "$(cat /data/user/0/'+APP+'/files/parasite_target_lease)" != released ]; '
   'do count=$((count+1)); [ "$count" -lt 300 ] || exit 1; sleep 0.01; done; '
   'cat /data/adb/parasite/target-control/status.json > '+watcher+'.closed')
  with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
   stopped=pool.submit(d.root,command,timeout=60)
   time.sleep(.2)
   capture=d.run('target','trigger',live['session'],'10',check=False,timeout=180)
   stopped.result()
  accepted=json.loads(d.root('cat '+watcher+'.before').stdout);closed=json.loads(d.root('cat '+watcher+'.closed').stdout)
  check('overlay destruction occurred with capture still in flight',accepted['capturing'] and closed['capturing'],{'before_close':accepted,'after_lease_release':closed})
  report['capture_result']={'returncode':capture.returncode,'stdout':capture.stdout};publish()
  d.adb('shell','am','force-stop',APP);stop_agent();d.run('capture','sync')
  added=[c for c in d.status()['captures'] if c['capture_id'] not in previous and c['package']==before['status']['config']['active_target']]
  owned.update(c['capture_id'] for c in added)
  check('all ten selected-session frames finish after closing',capture.returncode==0 and len(added)==10,{'output':capture.stdout,'count':len(added)})
  final=state();check('connection is released after the last frame',final['state']=='disconnected' and not final['capturing'],final)
  report['complete']=True;publish()
 finally:
  d.adb('shell','am','force-stop',APP)
  # Do not resend stop: observe its accepted termination before catalog cleanup.
  stop_agent()
  d.run('disarm',check=False)
  if 'previous' in locals():d.run('capture','sync')
  # Record any completed frames even if a late callback or acceptance assertion failed.
  if 'previous' in locals():owned.update(c['capture_id'] for c in d.status()['captures'] if c['capture_id'] not in previous and c['package']==before['status']['config']['active_target'])
  for identity in owned:d.run('capture','delete',identity,check=False)
  restore(d,before);report['preserved']=original=={c['capture_id']:d.hash(c['path']) for c in d.status()['captures'] if c['capture_id'] in original};publish();check('in-flight acceptance preserves original RDCs',report['preserved'])
if __name__=='__main__':main()
