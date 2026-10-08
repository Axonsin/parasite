"""Publish an external Vulkan capture through the App service and open Android sharing."""
import json,re,shlex,time,uuid
from validate_release import Device,APP,PRIVATE,snapshot,restore
from validate_live_overlay import UI
from release_spec import ROOT
WORK=ROOT/'local/layer-v0.9.0';PKG='com.rdcparasite.fixture.vulkan'
def main():
 d=Device();ui=UI(d);before=snapshot(d);owned=set();installed=False;job=uuid.uuid4().hex;published=None
 report={'checks':[],'complete':False};original={c['capture_id']:d.hash(c['path']) for c in before['status']['captures']}
 def records():
  result=d.root('for f in '+PRIVATE+'/exports/*.json; do [ ! -f "$f" ] || { cat "$f";echo; };done')
  return [json.loads(line) for line in result.stdout.splitlines() if line]
 previous={r['id'] for r in records()}
 def publish():(WORK/'publish-validation.json').write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf8')
 def check(name,value,detail=None):
  report['checks'].append({'check':name,'passed':bool(value),'detail':detail});publish();print(('PASS ' if value else 'FAIL ')+name,flush=True);assert value,(name,detail)
 def wait(fn,seconds=80):
  end=time.monotonic()+seconds
  while time.monotonic()<end:
   value=fn()
   if value:return value
   time.sleep(.4)
  raise AssertionError('publish wait timed out')
 def live():return json.loads(d.run('target','status').stdout)
 try:
  d.adb('shell','am','force-stop',APP);d.run('agent','stop');d.run('disarm')
  check('publish Vulkan fixture absent',not d.root('pm path '+PKG,check=False).stdout.strip())
  d.adb('install','--no-incremental',str(WORK/'vulkan-fixture/fixture.apk'));installed=True
  d.run('target-add',PKG);d.run('select-target',PKG);d.run('set','trigger_wait','30');d.run('layer','select','extended','org.renderdoc.renderdoccmd.arm64');d.run('arm');d.run('launch')
  candidate=wait(lambda:next(iter(json.loads(d.run('target','list').stdout)['candidates']),None))
  d.run('target','connect',str(candidate['pid']),candidate['start_time'],str(candidate['port']))
  value=wait(lambda:live() if live().get('windows') and any(a['name']=='Vulkan' and a['presenting'] for a in live().get('apis',[])) else None)
  old={c['capture_id'] for c in d.status()['captures']};d.run('target','trigger',value['session'],'1')
  new=[c for c in d.status()['captures'] if c['capture_id'] not in old];owned.update(c['capture_id'] for c in new)
  check('fresh external capture for foreground publish',len(new)==1,new);file=new[0]
  d.run('disarm');d.run('agent','start')
  # Initialize exactly one task with the actual capture ID, as the Flutter channel does.
  part=PRIVATE+'/exports/'+job+'.part';record=dict(file,id=job,state='queued',bytes=0,total=file['size'],cancel=False,part=part,name='parasite_layer_publish_'+job+'.rdc')
  path=PRIVATE+'/exports/'+job+'.json';d.root('mkdir -p '+PRIVATE+'/exports && touch '+part);d.write(path,json.dumps(record))
  owner=d.root('stat -c %u:%g /data/user/0/'+APP+'/files').stdout.strip();context=d.root('ls -Zd /data/user/0/'+APP+'/files').stdout.split()[0]
  d.root('chown '+owner+' '+path+' '+part+' && chmod 660 '+path+' '+part+' && chcon '+context+' '+path+' '+part)
  d.root('am start-foreground-service -n '+APP+'/.CaptureExportService --es id '+job)
  def terminal():
   value=next(r for r in records() if r['id']==job)
   return value if value['state'] in ('done','error','cancelled') else None
  done=wait(terminal);report['record']=done;publish()
  if done.get('path'):published='/sdcard/'+done['path']
  check('App foreground external export published byte-identically',done['state']=='done' and done['capture_id']==file['capture_id'] and done['sha256']==d.hash(file['path'])==d.hash(published),done)
  d.adb('shell','am','start','-f','0x10008000','-n',APP+'/.MainActivity');time.sleep(3);ui.tap('产物',True);time.sleep(2)
  ui.tap('分享 RDC',True);time.sleep(1)
  nodes=ui.nodes();check('external capture opens Android share sheet',any(n.get('package') in ('android','com.android.intentresolver','com.zui.resolver') for n in nodes),nodes[:4])
  d.screenshot(WORK/'external-share.png');d.adb('shell','input','keyevent','KEYCODE_BACK')
  report['complete']=True;publish()
 finally:
  d.adb('shell','am','force-stop',APP);d.run('agent','stop');d.run('disarm',check=False)
  if published and published.startswith('/sdcard/Download/RDCParasite/parasite_layer_publish_'+job):d.root('rm -f '+shlex.quote(published),check=False)
  d.root('rm -f '+PRIVATE+'/exports/'+job+'.json '+PRIVATE+'/exports/'+job+'.part',check=False)
  d.root('rm -rf /data/adb/parasite/export-jobs/'+job,check=False)
  for identity in owned:d.run('capture','delete',identity,check=False)
  if installed:d.adb('uninstall',PKG,check=False)
  restore(d,before)
  check('publish cleanup preserves original history and RDC',previous=={r['id'] for r in records()} and original=={c['capture_id']:d.hash(c['path']) for c in d.status()['captures']})
  publish()
 print('EXTERNAL PUBLISH ACCEPTANCE PASS',flush=True)
if __name__=='__main__':main()
