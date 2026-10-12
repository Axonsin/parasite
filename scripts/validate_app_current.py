"""App/overlay/foreground-export acceptance using real Android UI and named fixtures."""
import datetime,json,re,shlex,time,uuid,xml.etree.ElementTree as ET
from pathlib import Path
from validate_release import Device,APP,PRIVATE,COLLECT
from release_spec import ROOT,release_spec
WORK=ROOT/'local'/('repair-'+release_spec()['module_version'])
def main():
 d=Device();checks=[];jobs=[];fixture=None;sharing=False;extra_captures=set();armed_for_test=False
 def check(name,value,detail=None):
  checks.append({'check':name,'passed':bool(value),'detail':detail});(WORK/'app-validation.json').write_text(json.dumps(checks,ensure_ascii=False,indent=2),encoding='utf8')
  assert value,(name,detail); print('PASS '+name,flush=True)
 def ui():
  d.adb('shell','uiautomator','dump','/data/local/tmp/parasite-ui.xml')
  return [n.attrib for n in ET.fromstring(d.adb('shell','cat','/data/local/tmp/parasite-ui.xml').stdout).iter('node')]
 def tap(label,contains=False):
  matches=[n for n in ui() if any(label in n.get(k,'') if contains else label==n.get(k,'') for k in ['text','content-desc'])]
  assert matches,label
  n=next((n for n in matches if n.get('clickable')=='true'),matches[0]);x,y,x2,y2=map(int,re.findall(r'\d+',n['bounds']))
  d.adb('shell','input','tap',str((x+x2)//2),str((y+y2)//2));time.sleep(.6)
 def frames():
  windows=d.adb('shell','dumpsys','window','windows').stdout.split('Window #')
  result=[]
  for block in windows:
   if 'ty=APPLICATION_OVERLAY' in block and APP in block and 'isVisible=true' in block:
    found=re.search(r'Frames:.*? frame=\[(\d+),(\d+)\]\[(\d+),(\d+)\]',block)
    if found:result.append(tuple(map(int,found.groups())))
  return result
 def bubble_tap():
  for _ in range(15):
   candidates=[f for f in frames() if f[2]-f[0]<200 and f[3]-f[1]<200]
   if candidates:break
   time.sleep(.1)
  assert candidates,'Native bubble is not visible'
  x,y,x2,y2=candidates[0];d.adb('shell','input','tap',str((x+x2)//2),str((y+y2)//2));time.sleep(.5)
 def native_tap(label):
  candidates=re.findall(re.escape('button='+label)+r' bounds=Rect\((\d+), (\d+) - (\d+), (\d+)\)',logs())
  assert candidates,label
  x,y,x2,y2=map(int,candidates[-1]);d.adb('shell','input','tap',str((x+x2)//2),str((y+y2)//2));time.sleep(.3)
 def records():
  r=d.root('for f in '+PRIVATE+'/exports/*.json; do [ -f "$f" ] || continue; cat "$f"; echo; done')
  return [json.loads(line) for line in r.stdout.splitlines() if line]
 def write_record(record):
  path=PRIVATE+'/exports/'+record['id']+'.json'
  d.write(path,json.dumps(record));d.root('chown '+owner+' '+path+' '+shlex.quote(record.get('part',path))+' && chmod 660 '+path+' && chcon '+context+' '+path+' '+shlex.quote(record.get('part',path)))
 def service(job):d.root('am start-foreground-service -n '+APP+'/.CaptureExportService --es id '+job)
 def logs():return d.adb('logcat','-d','-s','ParasiteOverlay','AndroidRuntime','ParasiteExport').stdout
 before_op=d.adb('shell','cmd','appops','get',APP,'SYSTEM_ALERT_WINDOW').stdout
 before_records=records(); before_ids={r['id'] for r in before_records}
 download=d.root('find /sdcard/Download/RDCParasite -maxdepth 1 -type f -name "*.rdc" 2>/dev/null',check=False).stdout.splitlines()
 before_hashes={p:d.hash(p) for p in download};(WORK/'downloads-before.json').write_text(json.dumps(before_hashes),encoding='utf8')
 d.adb('shell','am','force-stop',APP)
 d.adb('install','-r',str(ROOT/'app/build/app/outputs/flutter-apk/app-release.apk'))
 d.adb('shell','cmd','appops','set',APP,'SYSTEM_ALERT_WINDOW','allow')
 owner=d.root('stat -c %u:%g /data/user/0/'+APP+'/files').stdout.strip()
 context=d.root('ls -Zd /data/user/0/'+APP+'/files').stdout.split()[0]
 prefix='parasite_ui_'+datetime.datetime.now().strftime('%Y%m%d_%H%M%S')
 try:
  source=min(d.status()['captures'],key=lambda c:c['size'])
  path=COLLECT+'/'+prefix+'.rdc';d.root('cp '+shlex.quote(source['path'])+' '+path);d.run('capture','sync')
  fixture=next(c for c in d.status()['captures'] if c['path']==path)
  d.root('mkdir -p '+PRIVATE+'/exports')
  # Old records: only an exact unique match gains an ID; ambiguous history stays visible.
  legacy=dict(fixture,id=uuid.uuid4().hex,state='copying');legacy.pop('capture_id');jobs.append(legacy['id']);write_record(legacy)
  ambiguous=dict(legacy,id=uuid.uuid4().hex,state='done',name='old-ambiguous.rdc');jobs.append(ambiguous['id']);write_record(ambiguous)
  for record in [legacy,ambiguous]:d.root('touch -m -t 202001010000 '+PRIVATE+'/exports/'+record['id']+'.json')
  d.adb('shell','am','start','-f','0x10008000','-n',APP+'/.MainActivity');time.sleep(3)
  for _ in range(40):
   migrated={r['id']:r for r in records()}
   if migrated[legacy['id']].get('identity_migrated'):break
   time.sleep(.5)
  check('historical unique match migrates and unfinished task is upgrade-aborted',migrated[legacy['id']].get('capture_id')==fixture['capture_id'] and migrated[legacy['id']]['state']=='error',migrated[legacy['id']])
  check('ambiguous historical record and timestamp are retained',migrated[ambiguous['id']].get('identity_ambiguous') and migrated[ambiguous['id']]['state']=='done' and int(d.root('stat -c %Y '+PRIVATE+'/exports/'+ambiguous['id']+'.json').stdout)==1577808000)
  check('App sees coordinated API 4',any('API 4' in n.get('content-desc','') for n in ui()))
  tap('产物',True);time.sleep(2)
  tap('更多操作 '+fixture['name']);tap('导出到 Download');time.sleep(.3)
  # Two explicit starts arrive while the UI export is still running; one malformed initialization.
  for kind in ['bad','next']:
   identity=uuid.uuid4().hex;part=PRIVATE+'/exports/'+identity+'.part';d.root('touch '+part)
   record=dict(fixture,id=identity,state='queued',bytes=0,total=fixture['size'],cancel=False,name=prefix+'_'+kind+'.rdc',part=part)
   if kind=='bad':record.pop('part')
   jobs.append(identity);write_record(record);service(identity)
  for _ in range(90):
   current=records();new=[r for r in current if r['id'] not in before_ids and r['id'] not in [legacy['id'],ambiguous['id']]]
   if len(new)>=3 and all(r['state'] in ['done','error','cancelled'] for r in new):break
   time.sleep(.5)
  jobs.extend(r['id'] for r in new if r['id'] not in jobs)
  check('App asynchronous init failure is recorded and subsequent export succeeds',len(new)==3 and sum(r['state']=='done' for r in new)==2 and sum(r['state']=='error' for r in new)==1,new)
  successful=[r for r in new if r['state']=='done']
  check('consecutive foreground exports retain capture ID and published hash',all(r['capture_id']==fixture['capture_id'] and r['sha256']==d.hash('/sdcard/'+r['path'])==d.hash(fixture['path']) for r in successful))
  tap('分享 RDC',True);sharing=True;time.sleep(1)
  tree=ui();check('published file opens Android sharing UI',any(n.get('package') in ['android','com.android.intentresolver','com.zui.resolver'] for n in tree),tree[:3]);d.screenshot(WORK/'share.png');d.adb('shell','input','keyevent','BACK');sharing=False
  # Activity replacement invokes bridge cleanup, then fresh channel requests still work.
  d.adb('shell','am','start','-f','0x10008000','-n',APP+'/.MainActivity');time.sleep(2)
  restored=False
  for _ in range(10):
   restored=any('API 4' in n.get('content-desc','') for n in ui())
   if restored:break
   time.sleep(.5)
  check('Activity/engine recreation leaves a working channel',restored)
  d.adb('logcat','-c')
  for _ in range(4):
   tap('悬浮窗');time.sleep(.4)
   bubble_tap()
   native_tap('刷新');native_tap('隐藏');time.sleep(.3)
  check('rapid overlay stop with pending requests does not crash',not any(word in logs() for word in ['FATAL EXCEPTION','RejectedExecutionException']),logs()[-2000:])
  tap('悬浮窗');time.sleep(.5)
  bubble_tap()
  d.screenshot(WORK/'overlay.png');native_tap('收起');check('panel collapse restores bubble',any(f[2]-f[0]<200 for f in frames()))
  # Exercise an actual game command while destroying the overlay instance.
  target=d.status()['config']['active_target']
  original_capture_ids={c['capture_id'] for c in d.status()['captures']}
  bubble_tap();native_tap('附加');armed_for_test=True
  for _ in range(20):
   if d.status()['armed']:break
   time.sleep(.5)
  check('overlay arm reaches verified module deployment',d.status()['armed'])
  native_tap('启动')
  for _ in range(30):
   if d.root('pidof '+target,check=False).stdout.strip():break
   time.sleep(.5)
  check('overlay launch starts the current target through the agent',bool(d.root('pidof '+target,check=False).stdout.strip()))
  time.sleep(15);d.screenshot(WORK/'overlay-game.png')
  agent_before=d.root('cat /data/adb/parasite/agent.log').stdout
  native_tap('截帧')
  submitted=False
  for _ in range(60):
   if any(marker in d.root('cat /data/adb/parasite/agent.log').stdout[len(agent_before):] for marker in ['request trigger ', 'request target operation=trigger ']):submitted=True;break
   time.sleep(.2)
  check('overlay capture request is submitted before closing',submitted)
  native_tap('隐藏')
  fresh=[]
  for _ in range(45):
   fresh=[c for c in d.status()['captures'] if c['capture_id'] not in original_capture_ids and c['package']==target]
   if fresh:break
   time.sleep(.5)
  extra_captures.update(c['capture_id'] for c in fresh)
  check('closing overlay during a real trigger preserves capture and does not crash',bool(fresh) and 'FATAL EXCEPTION' not in logs(),fresh)
  d.run('disarm',d.status()['config']['active_target']);armed_for_test=False
  # Revoke permission to exercise actual WindowManager bubble failure and safe service termination.
  d.adb('shell','cmd','appops','set',APP,'SYSTEM_ALERT_WINDOW','deny');d.root('am stopservice -n '+APP+'/.OverlayService',check=False)
  d.root('am start-foreground-service -n '+APP+'/.OverlayService',check=False);time.sleep(1)
  failure=logs();check('WindowManager attach failure stops or restores an entry','OverlayService' not in d.adb('shell','dumpsys','activity','services',APP).stdout and 'FATAL EXCEPTION' not in failure,failure[-2000:])
  d.adb('shell','cmd','appops','set',APP,'SYSTEM_ALERT_WINDOW','allow')
 finally:
  if sharing: d.adb('shell','input','keyevent','BACK')
  if armed_for_test:d.run('disarm',d.status()['config']['active_target'],check=False)
  for identity in extra_captures:d.run('capture','delete',identity,check=False)
  d.adb('shell','am','force-stop',APP)
  for record in records():
   if record['id'] in jobs:
    if record.get('uri'):d.root('content delete --uri '+shlex.quote(record['uri']),check=False)
    if record.get('path','').startswith('Download/RDCParasite/'+prefix):d.root('rm -f '+shlex.quote('/sdcard/'+record['path']),check=False)
    d.root('rm -f '+PRIVATE+'/exports/'+record['id']+'.json '+PRIVATE+'/exports/'+record['id']+'.part',check=False)
  if fixture:d.run('capture','delete',fixture['capture_id'],check=False)
  mode=re.search('SYSTEM_ALERT_WINDOW: (allow|ignore|deny|default)',before_op)
  d.adb('shell','cmd','appops','set',APP,'SYSTEM_ALERT_WINDOW',mode.group(1) if mode else 'default')
  check('existing Download files and export records are preserved',all(d.hash(p)==h for p,h in before_hashes.items()) and {r['id'] for r in records()}==before_ids)
  (WORK/'overlay.log').write_text(logs(),encoding='utf8')
 print('APP ACCEPTANCE PASS',flush=True)
if __name__=='__main__':main()