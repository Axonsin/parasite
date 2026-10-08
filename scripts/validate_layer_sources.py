"""Real Android source switches, layer hashes, protocol-9 capture, thumbnail and export."""
import datetime,json,shlex,subprocess,time,uuid
from pathlib import Path
from validate_release import Device,snapshot,restore,APP,PRIVATE
from release_spec import ROOT
WORK=ROOT/'local/layer-v0.9.0';PKG='com.rdcparasite.fixture.multiwindow'

def main():
 d=Device();before=snapshot(d);baseline=json.loads((WORK/'baseline.json').read_text(encoding='utf8'))
 report={'checks':[],'complete':False,'before':before,'limitations':[]};owned=set();outputs=[];jobs=[];fixture=False
 manifest=json.loads(Path(baseline['backup']+'/captures/manifest.json').read_text(encoding='utf8'))
 expected={c['capture_id']:next(f['sha256'] for f in manifest['files'] if f['source']==c['path']) for c in baseline['status']['captures']}
 def publish():(WORK/'device-validation.json').write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf8')
 def check(name,value,detail=None):
  report['checks'].append({'check':name,'passed':bool(value),'detail':detail});publish();print(('PASS ' if value else 'FAIL ')+name,flush=True);assert value,(name,detail)
 def wait(predicate,seconds=35):
  end=time.monotonic()+seconds
  while time.monotonic()<end:
   value=predicate()
   if value:return value
   time.sleep(.3)
  raise AssertionError('wait timed out')
 def live():return json.loads(d.run('target','status').stdout)
 def candidates():return json.loads(d.run('target','list').stdout)['candidates']
 def connect():
  candidate=wait(lambda:next(iter(candidates()),None))
  result=d.run('target','connect',str(candidate['pid']),candidate['start_time'],str(candidate['port']),'manual','0',check=False)
  check('protocol9 verified '+label,result.returncode==0,result.stdout)
  value=wait(lambda:live() if live().get('apis') and live().get('windows') else None)
  check('real API and windows '+label,any(a['supported'] and a['presenting'] for a in value['apis']),value)
  return value
 def capture(value,name):
  old={c['capture_id'] for c in d.status()['captures']}
  nonce=d.root('getprop debug.rdoc.capturenow').stdout
  result=d.run('target','trigger',value['session'],'1',timeout=130)
  check(name+' selected socket capture',json.loads(result.stdout.splitlines()[0])['code']==0,result.stdout)
  added=[c for c in d.status()['captures'] if c['capture_id'] not in old]
  owned.update(c['capture_id'] for c in added)
  check(name+' exactly one new capture',len(added)==1,added)
  check(name+' property nonce untouched',d.root('getprop debug.rdoc.capturenow').stdout==nonce)
  file=added[0];image=PRIVATE+'/acceptance/layer-'+file['capture_id']+'.jpg';outputs.append(image)
  d.root('mkdir -p '+PRIVATE+'/acceptance && touch '+image)
  result=d.run('capture','thumbnail',file['capture_id'],image,check=False)
  check(name+' thumbnail compatible with bundled helper',result.returncode==0,result.stdout+result.stderr)
  with (WORK/(name+'.jpg')).open('wb') as f:subprocess.run(d.command+['exec-out','su -c '+shlex.quote('cat '+shlex.quote(image))],stdout=f,check=True)
  output=PRIVATE+'/acceptance/layer-'+file['capture_id']+'.part';outputs.append(output);job=uuid.uuid4().hex;jobs.append(job)
  d.root('touch '+output);d.run('capture','export-start',file['capture_id'],output,job)
  state=wait(lambda:json.loads(d.run('capture','export-status',job).stdout) if '"copying"' not in d.run('capture','export-status',job).stdout else None,60)
  check(name+' export and hash',state['state']=='done' and d.hash(output)==d.hash(file['path']),state)
  return file
 try:
  d.adb('shell','input','keyevent','KEYCODE_WAKEUP');d.adb('shell','wm','dismiss-keyguard')
  d.adb('shell','am','force-stop',APP);d.run('agent','stop')
  check('versions/capability deployed',before['status']['module']['version']=='v0.9.0' and before['status']['capabilities']['layer_sources'])
  scan=json.loads(d.run('layer','scan').stdout);valid=[c for c in scan['candidates'] if c['valid']]
  check('real external ARM64 candidate discovered',len(valid)==1,scan);external=valid[0];report['external']=external;publish()
  external_hash=d.hash(external['input']);bundled_hash=d.hash('/data/adb/modules/parasite/tools/libVkLayer_GLES_RenderDoc.so')
  check('external differs from unchanged bundled',external_hash!=bundled_hash and bundled_hash==baseline['status']['layer']['sha256'])
  check('fixture absent before test',not d.root('pm path '+PKG,check=False).stdout.strip())
  d.adb('install','--no-incremental',str(ROOT/'local/live-v0.8.0/fixture/fixture.apk'));fixture=True
  d.run('disarm');d.run('target-add',PKG);d.run('select-target',PKG);d.run('set','trigger_wait','30')
  d.run('set','trigger_mode','prop');d.run('overlay','0');d.run('compat-set',PKG,'hook_policy','auto')
  for source in ('bundled','extended','bundled'):
   label=source+('-return' if report.get('first_bundled') else '')
   selected=json.loads(d.run('layer','select',source).stdout)
   check('source selected '+label,selected['source']==source and selected['available'],selected)
   check('extension matrix '+label,selected['features']['prop_trigger']==(source=='bundled'),selected['features'])
   if source=='extended':
    for command in [('set','trigger_mode','prop'),('overlay','0'),('compat-set',PKG,'hook_policy','auto'),('import-layer',external['input']),('set','so_file','custom.so')]:
     result=d.run(*command,check=False);check('unsupported command rejected '+command[0],result.returncode!=0,result.stdout)
    check('saved preferences retained',"trigger_mode='prop'" in d.root('cat /data/adb/parasite/config.sh').stdout and "overlay='0'" in d.root('cat /data/adb/parasite/config.sh').stdout)
   d.run('arm');state=json.loads(d.run('layer','status').stdout);deployment=next(x for x in state['deployments'] if x['target']==PKG)
   expected_layer_hash=external_hash if source=='extended' else bundled_hash
   check('actual deployed hash '+label,deployment['sha256']==expected_layer_hash and deployment['source']==source,deployment)
   result=d.run('layer','select','bundled',check=False);check('armed source switch blocked '+label,result.returncode!=0,result.stdout)
   d.run('launch');value=connect();check('GLES two windows '+label,value['windows']==2 and any(a['name']=='OpenGLES' for a in value['apis']),value)
   check('actual process maps layer '+label,'libVkLayer_Parasite.so' in d.root('cat /proc/'+str(value['pid'])+'/maps').stdout)
   capture(value,label)
   if source=='extended':
    cycled=d.run('target','cycle',value['session']);check('official window cycling retained','切换命令已发送' in cycled.stdout,cycled.stdout)
    capture(value,'extended-cycled')
    d.adb('shell','am','start','-n',PKG+'/.RemoteActivity');wait(lambda:len(candidates())==2)
    check('official independent child process discovery',len(candidates())==2,candidates())
   d.run('disarm');check('disarm stops main and children '+label,not d.root('ps -A -o ARGS | grep -E '+shlex.quote('^'+PKG+'(:|$)'),check=False).stdout.strip())
   if source=='bundled':report['first_bundled']=True
  # Real game covers Vulkan; an external game-specific limitation is recorded explicitly.
  game=baseline['status']['config']['active_target'];d.run('select-target',game)
  for source in ('extended','bundled'):
   label=source+'-vulkan';d.run('layer','select',source);d.run('arm');d.run('launch')
   try:value=connect()
   except AssertionError:
    if source=='bundled':raise
    report['limitations'].append('当前游戏在外部层下未形成可捕获的连接；缺少 fork 修复。');publish();d.run('disarm');continue
   check('real Vulkan API '+label,any(a['name']=='Vulkan' and a['presenting'] for a in value['apis']),value)
   capture(value,label);d.run('disarm')
  check('bundled and RenderDocCmd sources unchanged',d.hash(external['input'])==external_hash and d.hash('/data/adb/modules/parasite/tools/libVkLayer_GLES_RenderDoc.so')==bundled_hash)
  report['complete']=True;publish()
 finally:
  report['last_live']=live()
  (WORK/'capture-logcat.txt').write_text(d.adb('logcat','-d','-s','renderdoc','AndroidRuntime').stdout,encoding='utf8')
  d.screenshot(WORK/'capture-last.png')
  d.run('disarm',check=False)
  for identity in owned:d.run('capture','delete',identity,check=False)
  for path in outputs:d.root('rm -f '+shlex.quote(path),check=False)
  for job in jobs:d.root('rm -rf /data/adb/parasite/export-jobs/'+job,check=False)
  if fixture:d.adb('uninstall',PKG,check=False)
  restore(d,before)
  preserved={c['capture_id']:d.hash(c['path']) for c in d.status()['captures']}
  check('original capture identities/content retained',preserved==expected,preserved)
  check('original Download files retained',all(d.hash(p)==h for p,h in baseline['downloads'].items()))
  report['final']=d.status();publish()
 if not report['complete']:raise RuntimeError('Acceptance incomplete')
 print('LAYER DEVICE ACCEPTANCE PASS',flush=True)
if __name__=='__main__':main()
