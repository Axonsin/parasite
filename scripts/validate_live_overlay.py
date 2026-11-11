"""Real overlay process chooser, takeover, independent lease and selected-target capture.

UI selectors below are the app's default English strings (App language = English): Dart labels
come from app/lib/l10n/app_en.arb, native overlay button/dialog labels from NativeStrings.kt.
If the device or the in-app language was switched to Chinese/Japanese, set
Settings -> Language -> English again before running this script.
"""
import json,re,time,xml.etree.ElementTree as ET,socket,struct,subprocess
from validate_release import Device,APP,snapshot,restore,make_check,make_wait,make_publish
from release_spec import ROOT
from test_native_trigger import packet,text
WORK=ROOT/'local/live-v0.8.0';PKG='com.rdcparasite.fixture.multiwindow'
class UI:
 def __init__(self,d):self.d=d
 def nodes(self):
  self.d.adb('shell','uiautomator','dump','/data/local/tmp/parasite-live-ui.xml')
  return [n.attrib for n in ET.fromstring(self.d.adb('shell','cat','/data/local/tmp/parasite-live-ui.xml').stdout).iter('node')]
 def tap(self,label,contains=False):
  matches=[n for n in self.nodes() if any((label in n.get(k,'')) if contains else label==n.get(k,'') for k in ['text','content-desc'])]
  assert matches,label
  n=next((n for n in matches if n.get('clickable')=='true'),matches[0]);x,y,x2,y2=map(int,re.findall(r'\d+',n['bounds']))
  self.d.adb('shell','input','tap',str((x+x2)//2),str((y+y2)//2));time.sleep(.3)
 def logs(self):return self.d.adb('logcat','-d','-s','ParasiteOverlay','AndroidRuntime').stdout
 def bubble(self):
  for _ in range(40):
   windows=self.d.adb('shell','dumpsys','window','windows').stdout.split('Window #')
   for b in windows:
    if 'ty=APPLICATION_OVERLAY' in b and APP in b and 'isVisible=true' in b:
     found=re.search(r'Frames:.*? frame=\[(\d+),(\d+)\]\[(\d+),(\d+)\]',b)
     if found:
      x,y,x2,y2=map(int,found.groups())
      if x2-x<200 and y2-y<200:
       self.d.adb('shell','input','tap',str((x+x2)//2),str((y+y2)//2));time.sleep(.5);return
   time.sleep(.2)
  raise AssertionError('bubble not visible')
 def panel(self):
  windows=self.d.adb('shell','dumpsys','window','windows').stdout.split('Window #')
  for block in windows:
   if 'ty=APPLICATION_OVERLAY' in block and APP in block and 'isVisible=true' in block:
    frame=re.search(r'Frames:.*? frame=\[(\d+),(\d+)\]\[(\d+),(\d+)\]',block)
    if frame:
     x,y,x2,y2=map(int,frame.groups())
     if x2-x>200 and y2-y>200:
      self.d.adb('shell','input','tap',str(x+45),str(y+35));return
  self.bubble()
 def native(self,label,requireEnabled=False):
  end=time.monotonic()+30
  while time.monotonic()<end:
   self.panel()
   found=re.findall(re.escape('button='+label)+r' bounds=Rect\((\d+), (\d+) - (\d+), (\d+)\) enabled=(true|false)',self.logs())
   if found and (not requireEnabled or found[-1][4]=='true'):
    x,y,x2,y2=map(int,found[-1][:4]);self.d.adb('shell','input','tap',str((x+x2)//2),str((y+y2)//2));time.sleep(.3);return
   time.sleep(.3)
  raise AssertionError('button unavailable before submitting: '+label)
 def start(self):
  self.d.adb('shell','am','start','-f','0x10008000','-n',APP+'/.MainActivity')
  for _ in range(20):
   if any('API 4' in n.get('content-desc','') for n in self.nodes()):break
   time.sleep(.5)
  self.tap('Overlay')
def main():
 d=Device();ui=UI(d);before=snapshot(d);report={'checks':[],'complete':False,'before':before};owned=set();fixture=False;desktop=None;forward=None
 log_file=(WORK/'overlay-logcat.txt').open('w',encoding='utf8')
 log_stream=subprocess.Popen(d.command+['logcat','-v','time','-s','ParasiteOverlay','AndroidRuntime'],stdout=log_file,stderr=subprocess.STDOUT)
 original={c['capture_id']:d.hash(c['path']) for c in before['status']['captures']}
 publish=make_publish(WORK/'overlay-device-validation.json',report)
 check=make_check(report['checks'],publish)
 def state():return json.loads(d.run('target','status').stdout)
 wait=make_wait(40,.3,lambda value:'wait timeout: '+str(state()))
 def capture(label):
  old={c['capture_id'] for c in d.status()['captures']}
  log_before=ui.logs()
  ui.native('Capture',requireEnabled=True)
  end=time.monotonic()+65;new=[]
  while time.monotonic()<end:
   now=d.status();new=[c for c in now['captures'] if c['capture_id'] not in old]
   if new:break
   time.sleep(.3)
  owned.update(c['capture_id'] for c in new)
  wait(lambda:not state().get('capturing',False),20)
  time.sleep(1)
  check(label+' overlay-selected capture',len(new)==1,new)
  return new
 try:
  d.adb('shell','am','force-stop',APP);d.adb('logcat','-c')
  d.adb('shell','cmd','appops','set',APP,'SYSTEM_ALERT_WINDOW','allow')
  check('UI fixture package initially absent',not d.root('pm path '+PKG,check=False).stdout.strip())
  d.adb('install','--no-incremental',str(WORK/'fixture/fixture.apk'));fixture=True
  d.run('target-add',PKG);d.run('select-target',PKG);d.run('set','trigger_wait','30');d.run('arm');d.run('launch')
  candidate=wait(lambda:next(iter(json.loads(d.run('target','list').stdout)['candidates']),None))
  forward=d.adb('forward','tcp:0','localabstract:renderdoc_'+str(candidate['port'])).stdout.strip()
  desktop=socket.create_connection(('127.0.0.1',int(forward)),timeout=5);desktop.sendall(packet(2,struct.pack('<I',9)+text('Overlay Acceptance Desktop')+b'\0'));desktop.recv(64)
  ui.start();d.adb('shell','am','start','-n',PKG+'/.MainActivity')
  wait(lambda:state()['state']=='busy');ui.panel();d.screenshot(WORK/'overlay-busy.png')
  check('automatic unique connect never takes over occupied desktop',state()['state']=='busy' and state()['client']=='Overlay Acceptance Desktop',state())
  ui.native('Connect');time.sleep(.5)
  if not any('Take over the connection'==n.get('text') for n in ui.nodes()):
   wait(lambda:state()['state']=='busy');ui.native('Connect');time.sleep(.5)
  check('native explicit takeover confirmation is visible',any('Take over the connection'==n.get('text') for n in ui.nodes()))
  d.screenshot(WORK/'overlay-takeover.png');ui.tap('Take over')
  connected=wait(lambda:state() if state()['state']=='connected' else None)
  check('overlay takeover holds verified PID and lease',connected['pid']==candidate['pid'] and connected['owner']=='overlay',connected)
  wait(lambda:any(a['presenting'] and a['supported'] for a in state()['apis']) and state()['windows']==2)
  time.sleep(3);d.screenshot(WORK/'overlay-connected-gles.png')
  capture('two-window GLES');ui.native('Next window');time.sleep(.5)
  check('overlay cycle reports send result', wait(lambda:state().get('message')=='切换命令已发送'))  # module-side text (rdoc_control.c), not localized
  session=state()['session'];ui.native('Collapse');time.sleep(16)
  check('collapsed bubble renews connection past lease timeout',state()['state']=='connected' and state()['session']==session,state())
  ui.panel();ui.native('Disconnect');wait(lambda:state()['state']=='disconnected');time.sleep(3)
  beforelog=ui.logs();ui.native('Capture');time.sleep(1)
  check('capture button disabled without a live session','execute=target trigger' not in ui.logs()[len(beforelog):])
  d.adb('shell','am','start','-n',PKG+'/.RemoteActivity')
  wait(lambda:len(json.loads(d.run('target','list').stdout)['candidates'])==2)
  ui.native('Connect');time.sleep(.5)
  check('native process chooser displays both instances',wait(lambda:any(':secondary' in n.get('text','') for n in ui.nodes()),20))
  d.screenshot(WORK/'overlay-process-chooser.png');ui.tap(':secondary',True)
  selected=wait(lambda:state() if state()['state']=='connected' else None)
  child=next(c for c in json.loads(d.run('target','list').stdout)['candidates'] if c['process'].endswith(':secondary'))
  check('overlay selects requested child PID',selected['pid']==child['pid'],selected)
  time.sleep(3);capture('selected child');ui.native('Hide');wait(lambda:state()['state']=='disconnected',20)
  check('closing overlay releases its own idle lease',state()['state']=='disconnected')
  # Manual owners are independent of overlay lifetime.
  d.run('target','connect',str(child['pid']),child['start_time'],str(child['port']))
  manual=state()['session'];ui.start();d.adb('shell','am','start','-n',PKG+'/.RemoteActivity');ui.panel();ui.native('Hide');time.sleep(2)
  check('closing overlay preserves manually owned connection',state()['state']=='connected' and state()['session']==manual and state()['owner']=='manual',state())
  d.run('target','release',manual)
  d.run('disarm',PKG);d.run('select-target',before['status']['config']['active_target'])
  d.run('arm');d.run('launch');ui.start()
  # Module launch resolved the real Activity already; return to that task after starting overlay.
  d.run('launch')
  live=wait(lambda:state() if state()['state']=='connected' and state()['windows'] and any(a['presenting'] and a['supported'] for a in state()['apis']) else None,90)
  report['real_game']=live;publish();ui.panel();time.sleep(3);d.screenshot(WORK/'overlay-connected-game.png')
  new=capture('current game')
  check('actual game capture uses selected session without property fallback',state()['session']==live['session'] and d.root('getprop debug.rdoc.capturenow').stdout.strip()==before['props']['debug.rdoc.capturenow'])
  ui.native('Hide');wait(lambda:state()['state']=='disconnected',20)
  check('overlay lifecycle leaves no fatal callback errors','FATAL EXCEPTION' not in ui.logs() and 'RejectedExecutionException' not in ui.logs(),ui.logs()[-2000:])
  report['complete']=True;publish()
 except Exception:
  d.screenshot(WORK/'overlay-failure.png')
  (WORK/'overlay-failure-ui.json').write_text(json.dumps(ui.nodes(),ensure_ascii=False,indent=2),encoding='utf8')
  raise
 finally:
  if desktop:desktop.close()
  if forward:d.adb('forward','--remove','tcp:'+forward,check=False)
  d.adb('shell','am','force-stop',APP);d.run('disarm',check=False)
  for identity in owned:d.run('capture','delete',identity,check=False)
  if fixture:d.adb('uninstall',PKG,check=False)
  restore(d,before);final=d.status()
  report['final']=final;report['preserved']=original=={c['capture_id']:d.hash(c['path']) for c in final['captures'] if c['capture_id'] in original};publish()
  check('overlay acceptance preserves four original RDCs and configuration',report['preserved'] and d.root('cat /data/adb/parasite/config.sh').stdout==before['config'])
  log_stream.terminate();log_stream.wait(timeout=10);log_file.close()
if __name__=='__main__':main()
