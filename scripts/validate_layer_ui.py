"""Real Flutter settings/source choices and external-layer native overlay acceptance."""
import json,re,time
from validate_release import Device,APP,snapshot,restore
from validate_live_overlay import UI
from release_spec import ROOT
WORK=ROOT/'local/layer-v0.9.0';PKG='com.rdcparasite.fixture.multiwindow'
def main():
 d=Device();ui=UI(d);before=snapshot(d);owned=set();installed=False
 report={'checks':[],'complete':False,'before':before};original={c['capture_id']:d.hash(c['path']) for c in before['status']['captures']}
 def publish():(WORK/'ui-validation.json').write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf8')
 def check(name,value,detail=None):
  report['checks'].append({'check':name,'passed':bool(value),'detail':detail});publish();print(('PASS ' if value else 'FAIL ')+name,flush=True);assert value,(name,detail)
 def wait(fn,seconds=60):
  end=time.monotonic()+seconds
  while time.monotonic()<end:
   value=fn()
   if value:return value
   time.sleep(.6)
  raise AssertionError('UI wait timed out')
 def matches(label):return [n for n in ui.nodes() if any(label in n.get(k,'') for k in ('text','content-desc'))]
 def reach(label):
  for _ in range(12):
   nodes=matches(label)
   if nodes:return nodes
   d.adb('shell','input','swipe','950','2350','950','950','450');time.sleep(.4)
  raise AssertionError('UI label not found: '+label)
 def top():
  for _ in range(10):d.adb('shell','input','swipe','950','900','950','2450','120')
 def settings():
  d.adb('shell','am','start','-f','0x10008000','-n',APP+'/.MainActivity');wait(lambda:matches('API 4'))
  ui.tap('设置',True);time.sleep(1)
 def source(value):
  reach('捕获层来源');ui.tap('捕获层来源',True);ui.tap('内置 bundled' if value=='bundled' else '外部 extended',True)
  wait(lambda:json.loads(d.run('layer','status').stdout)['source']==value)
  time.sleep(2)
 def live():return json.loads(d.run('target','status').stdout)
 try:
  d.adb('shell','am','force-stop',APP);d.run('agent','stop');d.run('disarm')
  check('GLES UI fixture absent',not d.root('pm path '+PKG,check=False).stdout.strip())
  d.adb('install','--no-incremental',str(ROOT/'local/live-v0.8.0/fixture/fixture.apk'));installed=True
  d.run('layer','select','bundled');d.run('set','trigger_mode','prop');d.run('overlay','0')
  d.run('target-add',PKG);d.run('select-target',PKG);d.run('compat-set',PKG,'hook_policy','auto');d.run('set','trigger_wait','30')
  d.run('agent','start');settings();top();reach('层内文字显示')
  check('bundled overlay setting enabled',any(n.get('enabled')=='true' and n.get('clickable')=='true' for n in matches('层内文字显示')),matches('层内文字显示'))
  d.screenshot(WORK/'settings-bundled.png');source('extended');d.screenshot(WORK/'settings-extended-source.png')
  check('Flutter source selection persisted',json.loads(d.run('layer','status').stdout)['source']=='extended')
  top();nodes=reach('层内文字显示')
  check('external overlay control disabled',all(n.get('clickable')!='true' for n in nodes),nodes)
  check('external effective socket matches disabled-settings screenshot',json.loads(d.run('layer','status').stdout)['effective_trigger_mode']=='socket')
  d.screenshot(WORK/'settings-extended-disabled.png');ui.tap('触发方式',True)
  nodes=matches('属性（debug.rdoc.capturenow）');check('external property menu has no enabled click target',all(n.get('clickable')!='true' for n in nodes),nodes)
  d.screenshot(WORK/'settings-disabled-prop.png');d.adb('shell','input','keyevent','KEYCODE_BACK')
  reach('Vulkan hook 策略');check('external Vulkan hook setting disabled',all(n.get('clickable')!='true' for n in matches('Vulkan hook 策略')))
  d.screenshot(WORK/'settings-disabled-hook.png')
  # Scan stays usable without mutating the selected source.
  reach('扫描 RenderDocCmd');ui.tap('扫描 RenderDocCmd',True)
  wait(lambda:matches('入口校验通过；协议待握手验证'));d.screenshot(WORK/'settings-external-candidates.png')
  check('external scan displays checked candidates and handshake pending',bool(matches('入口校验通过；协议待握手验证')))
  d.adb('shell','am','force-stop',APP);d.run('agent','stop');d.run('arm');d.run('launch');d.run('agent','start');settings()
  reach('来源已锁定');check('armed source UI locked',all(n.get('clickable')!='true' for n in matches('捕获层来源')),matches('捕获层来源'))
  d.screenshot(WORK/'settings-source-locked.png')
  top();ui.tap('控制',True);ui.tap('悬浮窗',True);d.run('launch')
  value=wait(lambda:live() if live()['state']=='connected' and live().get('windows')==2 else None)
  check('external overlay owns real GLES connection',value['owner']=='overlay' and any(a['name']=='OpenGLES' and a['presenting'] for a in value['apis']),value)
  ui.panel();time.sleep(3);d.screenshot(WORK/'overlay-extended-connected.png')
  ui.native('下一个窗口',requireEnabled=True);wait(lambda:live()['message']=='切换命令已发送')
  check('external overlay window cycle enabled',live()['message']=='切换命令已发送')
  old={c['capture_id'] for c in d.status()['captures']};nonce=d.root('getprop debug.rdoc.capturenow').stdout
  ui.native('截帧',requireEnabled=True)
  added=wait(lambda:[c for c in d.status()['captures'] if c['capture_id'] not in old]);owned.update(c['capture_id'] for c in added)
  check('external native overlay selected socket capture',len(added)==1 and live()['session']==value['session'] and nonce==d.root('getprop debug.rdoc.capturenow').stdout,added)
  ui.native('隐藏');wait(lambda:live()['state']=='disconnected')
  d.adb('shell','am','force-stop',APP);d.run('agent','stop');d.run('disarm');d.run('agent','start');settings();source('bundled')
  check('Flutter return to bundled restores saved prefs',"trigger_mode='prop'" in d.root('cat /data/adb/parasite/config.sh').stdout and "overlay='0'" in d.root('cat /data/adb/parasite/config.sh').stdout)
  # Missing source simulation selects a non-installed fixture package, never uninstalls RenderDocCmd.
  d.adb('shell','am','force-stop',APP);d.run('agent','stop');d.run('layer','select','extended','org.renderdoc.renderdoccmd.fixture_missing');d.run('agent','start');settings()
  reach('未扫描到可使用的 SO');check('real UI missing source warning',bool(matches('所选 RenderDocCmd 未安装')))
  d.screenshot(WORK/'settings-external-missing.png')
  check('missing source cannot inject',d.run('arm',check=False).returncode!=0)
  report['complete']=True;publish()
 except Exception:
  d.screenshot(WORK/'ui-failure.png');report['failure_nodes']=ui.nodes();publish();raise
 finally:
  d.adb('shell','am','force-stop',APP);d.run('agent','stop');d.run('disarm',check=False)
  for identity in owned:d.run('capture','delete',identity,check=False)
  if installed:d.adb('uninstall',PKG,check=False)
  restore(d,before)
  check('UI test restores RDC/config and service',original=={c['capture_id']:d.hash(c['path']) for c in d.status()['captures']} and d.root('cat /data/adb/parasite/config.sh').stdout==before['config'])
  report['final']=d.status();publish()
 print('LAYER UI ACCEPTANCE PASS',flush=True)
if __name__=='__main__':main()
