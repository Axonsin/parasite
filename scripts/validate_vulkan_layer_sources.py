"""Physical Vulkan fixture acceptance for both libraries; owns all cleanup identities."""
import json,shlex,time,uuid,subprocess
from validate_release import Device,APP,PRIVATE,snapshot,restore
from release_spec import ROOT
WORK=ROOT/'local/layer-v0.9.0';PKG='com.rdcparasite.fixture.vulkan'
def main():
 d=Device();before=snapshot(d);owned=set();outputs=[];jobs=[];installed=False
 report={'checks':[],'complete':False,'before':before}
 original={c['capture_id']:d.hash(c['path']) for c in before['status']['captures']}
 def publish():(WORK/'vulkan-validation.json').write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf8')
 def check(name,value,detail=None):
  report['checks'].append({'check':name,'passed':bool(value),'detail':detail});publish();print(('PASS ' if value else 'FAIL ')+name,flush=True);assert value,(name,detail)
 def wait(fn,seconds=40):
  end=time.monotonic()+seconds
  while time.monotonic()<end:
   value=fn()
   if value:return value
   time.sleep(.4)
  raise AssertionError('wait timed out')
 def live():return json.loads(d.run('target','status').stdout)
 try:
  d.adb('shell','am','force-stop',APP);d.run('agent','stop');d.run('disarm')
  check('independent Vulkan fixture absent',not d.root('pm path '+PKG,check=False).stdout.strip())
  d.adb('install','--no-incremental',str(WORK/'vulkan-fixture/fixture.apk'));installed=True
  d.run('target-add',PKG);d.run('select-target',PKG);d.run('set','trigger_wait','30')
  d.run('layer','select','bundled');d.run('compat-set',PKG,'hook_policy','auto')
  for source in ('extended','bundled'):
   selected=json.loads(d.run('layer','select',source).stdout);d.run('arm');d.run('launch')
   candidate=wait(lambda:next(iter(json.loads(d.run('target','list').stdout)['candidates']),None))
   d.run('target','connect',str(candidate['pid']),candidate['start_time'],str(candidate['port']),'manual','0')
   value=wait(lambda:live() if live().get('windows') and any(a['name']=='Vulkan' and a['supported'] and a['presenting'] for a in live().get('apis',[])) else None)
   check(source+' Vulkan protocol9 and real window',value['state']=='connected' and value['windows']==1,value)
   deployment=next(x for x in json.loads(d.run('layer','status').stdout)['deployments'] if x['target']==PKG)
   check(source+' deployed content matches selected source',deployment['sha256']==selected['sha256'] and deployment['source']==source,deployment)
   check(source+' process actually loads deployed library','libVkLayer_Parasite.so' in d.root('cat /proc/'+str(value['pid'])+'/maps').stdout)
   nonce=d.root('getprop debug.rdoc.capturenow').stdout
   if source=='extended':
    result=d.run('trigger','1','prop',check=False)
    check('explicit unsupported prop refused even with live socket',result.returncode!=0,result.stdout)
    check('external arm leaves saved overlay unapplied',not d.root('getprop debug.rdoc.overlay').stdout.strip())
   old={c['capture_id'] for c in d.status()['captures']}
   result=d.run('target','trigger',value['session'],'1',timeout=100)
   new=[c for c in d.status()['captures'] if c['capture_id'] not in old];owned.update(c['capture_id'] for c in new)
   check(source+' selected Vulkan capture',len(new)==1 and json.loads(result.stdout.splitlines()[0])['code']==0,new)
   check(source+' capture never changes property nonce',d.root('getprop debug.rdoc.capturenow').stdout==nonce)
   file=new[0];image=PRIVATE+'/acceptance/vulkan-'+file['capture_id']+'.jpg';outputs.append(image)
   output=PRIVATE+'/acceptance/vulkan-'+file['capture_id']+'.part';outputs.append(output)
   d.root('mkdir -p '+PRIVATE+'/acceptance && touch '+image+' '+output)
   result=d.run('capture','thumbnail',file['capture_id'],image,check=False)
   check(source+' Vulkan thumbnail parses',result.returncode==0,result.stdout+result.stderr)
   # Private files require root streaming.
   with (WORK/(source+'-fixture-vulkan.jpg')).open('wb') as f:subprocess.run(d.command+['exec-out','su -c '+shlex.quote('cat '+image)],stdout=f,check=True)
   job=uuid.uuid4().hex;jobs.append(job);d.run('capture','export-start',file['capture_id'],output,job)
   def done():
    state=json.loads(d.run('capture','export-status',job).stdout)
    return state if state['state']!='copying' else None
   state=wait(done,60);check(source+' Vulkan byte export and hash',state['state']=='done' and d.hash(output)==d.hash(file['path']),state)
   result=d.run('target','cycle',value['session'],check=False)
   check(source+' single-window cycling correctly refused',result.returncode!=0 and '没有多个可轮换窗口' in result.stdout,result.stdout)
   d.screenshot(WORK/(source+'-vulkan-device.png'));d.run('disarm')
  report['complete']=True;publish()
 finally:
  (WORK/'vulkan-logcat.txt').write_text(d.adb('logcat','-d','-s','ParasiteVulkan','renderdoc','AndroidRuntime').stdout,encoding='utf8')
  d.run('disarm',check=False)
  for identity in owned:d.run('capture','delete',identity,check=False)
  for path in outputs:d.root('rm -f '+shlex.quote(path),check=False)
  for job in jobs:d.root('rm -rf /data/adb/parasite/export-jobs/'+job,check=False)
  if installed:d.adb('uninstall',PKG,check=False)
  restore(d,before)
  check('original RDC hashes/config restored',original=={c['capture_id']:d.hash(c['path']) for c in d.status()['captures']} and d.root('cat /data/adb/parasite/config.sh').stdout==before['config'])
  report['final']=d.status();publish()
 if not report['complete']:raise RuntimeError('Vulkan acceptance incomplete')
 print('VULKAN SOURCE ACCEPTANCE PASS',flush=True)
if __name__=='__main__':main()
