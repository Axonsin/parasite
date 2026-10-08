"""Physical acceptance for persistent target control, registered GL windows, identity and leases."""
import datetime,json,shlex,time,subprocess,socket,struct
from pathlib import Path
from PIL import Image,ImageStat
from validate_release import Device,snapshot,restore,APP,PRIVATE
from release_spec import ROOT
from test_native_trigger import packet,text
WORK=ROOT/'local/live-v0.8.0';PKG='com.rdcparasite.fixture.multiwindow'
def main():
 d=Device();before=snapshot(d);checks=[];owned=set();fixture_installed=False
 initial={c['capture_id']:d.hash(c['path']) for c in before['status']['captures']}
 report={'date':datetime.datetime.now().astimezone().isoformat(),'before':before,'original_hashes':initial,'checks':checks,'complete':False}
 def publish():(WORK/'target-device-validation.json').write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf8')
 def check(name,value,detail=None):
  checks.append({'check':name,'passed':bool(value),'detail':detail});publish();print(('PASS ' if value else 'FAIL ')+name,flush=True);assert value,detail
 def status():return json.loads(d.run('target','status').stdout)
 def wait(predicate,seconds=20):
  end=time.monotonic()+seconds;value=None
  while time.monotonic()<end:
   value=predicate()
   if value:return value
   time.sleep(.4)
  raise AssertionError('wait failed: '+str(value))
 def candidates():return json.loads(d.run('target','list').stdout)['candidates']
 def connect(candidate,force=0):
  return d.run('target','connect',str(candidate['pid']),candidate['start_time'],str(candidate['port']),'manual',str(force),check=False,timeout=40)
 def capture_frame(session,label):
  old={c['capture_id'] for c in d.status()['captures']}
  result=d.run('target','trigger',session,'1',timeout=60)
  response=json.loads(result.stdout.splitlines()[0]);check(label+' socket capture',response['code']==0 and bool(response['capture']),response)
  now=d.status();new=[c for c in now['captures'] if c['capture_id'] not in old and c['package']==PKG]
  owned.update(c['capture_id'] for c in new);assert len(new)==1,new
  c=new[0];path=PRIVATE+'/acceptance/live-'+c['capture_id']+'.jpg'
  d.root('mkdir -p '+PRIVATE+'/acceptance && touch '+path)
  d.run('capture','thumbnail',c['capture_id'],path)
  dest=WORK/(label+'.jpg')
  with dest.open('wb') as f:
   subprocess.run(d.command+['exec-out','su -c '+shlex.quote('cat '+path)],stdout=f,check=True)
  d.root('rm -f '+path)
  with Image.open(dest) as image:rgb=ImageStat.Stat(image.convert('RGB')).mean
  report.setdefault('thumbnails',[]).append({'label':label,'capture':c,'rgb':rgb});publish()
  return 'red' if rgb[0]>rgb[1]+100 else 'green' if rgb[1]>rgb[0]+100 else 'unknown'
 try:
  # Isolate backend acceptance from the agent's periodic MediaStore collection.
  d.run('agent','stop')
  check('new feature capability with unchanged SO',before['status']['capabilities'].get('live_target_control') and before['status']['layer']['sha256']==json.loads((WORK/'baseline.json').read_text(encoding='utf8'))['status']['layer']['sha256'])
  check('fixture package is absent before test',d.root('pm path '+PKG,check=False).stdout.strip()=='')
  d.adb('install','--no-incremental',str(WORK/'fixture/fixture.apk'));fixture_installed=True
  d.run('target-add',PKG);d.run('select-target',PKG);d.run('set','trigger_wait','30');d.run('arm');d.run('launch')
  candidate=wait(lambda:next(iter(candidates()),None));report['candidate']=candidate;publish()
  check('actual procfs candidate is owned by selected package',candidate['package']==PKG and candidate['process']==PKG,candidate)
  result=connect(candidate);check('verified protocol9 persistent handshake',result.returncode==0,result.stdout)
  live=status();session=live['session'];report['connected']=live
  check('two real registered GL windows and actual API',live['windows']==2 and any(a['name']=='OpenGLES' and a['presenting'] and a['supported'] for a in live['apis']),live)
  check('discovery deduplicates accepted sockets',len(candidates())==1,candidates())
  bad=d.run('target','cycle','old-session',check=False);check('stale session is rejected on physical device',bad.returncode!=0,bad.stdout)
  colors=[]
  for index in range(3):
   colors.append(capture_frame(session,'window-'+str(index)))
   if index<2:
    cycled=d.run('target','cycle',session);check('cycle '+str(index)+' sends real command without inferred index','切换命令已发送' in cycled.stdout,cycled.stdout);time.sleep(.3)
  check('real GL cycle changes red/green window and wraps',colors[0] in ('red','green') and colors[0]!=colors[1] and colors[0]==colors[2],colors)
  previous={c['capture_id'] for c in d.status()['captures']}
  multi=d.run('target','trigger',session,'2',timeout=60)
  added=[c for c in d.status()['captures'] if c['capture_id'] not in previous and c['package']==PKG]
  owned.update(c['capture_id'] for c in added)
  check('physical two-frame operation waits for both new captures',len(added)==2 and json.loads(multi.stdout.splitlines()[0])['code']==0,multi.stdout)
  d.run('target','release',session);wait(lambda:status()['state']=='disconnected')
  stale=dict(candidate,start_time='1');rejected=connect(stale);check('stale process start time rejected',rejected.returncode!=0,rejected.stdout)
  forward=d.adb('forward','tcp:0','localabstract:renderdoc_'+str(candidate['port'])).stdout.strip()
  desktop=socket.create_connection(('127.0.0.1',int(forward)),timeout=5);desktop.sendall(packet(2,struct.pack('<I',9)+text('Acceptance Desktop')+b'\0'));desktop.recv(64)
  try:
   busy=connect(candidate);value=json.loads(busy.stdout)
   check('ordinary connect reports occupied client and does not take over',busy.returncode!=0 and value['state']=='busy' and value['client']=='Acceptance Desktop',value)
   taken=connect(candidate,1);check('explicit takeover connects to the same verified process',taken.returncode==0,taken.stdout)
   session=status()['session'];d.run('target','release',session);wait(lambda:status()['state']=='disconnected')
  finally:desktop.close();d.adb('forward','--remove','tcp:'+forward)
  d.adb('shell','am','start','-n',PKG+'/.RemoteActivity');many=wait(lambda:candidates() if len(candidates())==2 else None)
  check('multiple target process instances are independently identified',len({c['pid'] for c in many})==2 and {c['process'] for c in many}=={PKG,PKG+':secondary'},many)
  child=next(c for c in many if c['process'].endswith(':secondary'))
  result=connect(child);check('chosen child process handshake matches its PID',result.returncode==0 and status()['pid']==child['pid'],result.stdout)
  live=status();colors.append(capture_frame(live['session'],'selected-child'))
  record=d.root('cat /data/adb/parasite/target-control/worker.pid').stdout.split();d.root('kill -9 '+record[0]);wait(lambda:status()['state']=='disconnected')
  check('worker death clears published connection capability',status()['apis']==[] and status()['windows'] is None,status())
  result=connect(child);check('process death releases controller FD lock',result.returncode==0,result.stdout)
  d.run('target','release',status()['session']);wait(lambda:status()['state']=='disconnected')
  report['complete']=True;publish()
 finally:
  d.run('disarm',PKG,check=False)
  for identity in owned:d.run('capture','delete',identity,check=False)
  if fixture_installed:d.adb('uninstall',PKG,check=False)
  restore(d,before)
  final=d.status();report['final']=final
  preserved={c['capture_id']:d.hash(c['path']) for c in final['captures'] if c['capture_id'] in initial}
  report['preserved']=preserved==initial and d.root('cat /data/adb/parasite/config.sh').stdout==before['config'];publish()
  check('original RDC hashes and configuration preserved',report['preserved'])
if __name__=='__main__':main()
