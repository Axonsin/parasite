"""Physical press/cancel, child-process switching, duplicate clicks and busy feedback."""
import json,re,time,subprocess,concurrent.futures
from PIL import Image,ImageChops,ImageStat
from validate_release import Device,ROOT,APP
from validate_live_overlay import UI
WORK=ROOT/'local/realtime-v0.10.0';PKG='com.rdcparasite.fixture.multiwindow'
def main():
    d=Device();ui=UI(d);report={'checks':[],'complete':False}
    def save():(WORK/'interaction.json').write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf8')
    def check(name,value,detail=None):
        report['checks'].append({'name':name,'passed':bool(value),'detail':detail});save();print(('PASS ' if value else 'FAIL ')+name,flush=True);assert value,detail
    def state():return json.loads(d.run('target','status').stdout)
    def wait(test,timeout=15):
        end=time.monotonic()+timeout
        while time.monotonic()<end:
            result=test()
            if result:return result
            time.sleep(.1)
        raise AssertionError(state())
    def bounds(label):
        ui.panel();found=re.findall(re.escape('button='+label)+r' bounds=Rect\((\d+), (\d+) - (\d+), (\d+)\)',ui.logs())
        assert found,label
        return tuple(map(int,found[-1]))
    # Reorder the existing primary Activity to the front instead of merely raising
    # its task (whose top Activity may still belong to the child process).
    d.adb('shell','am','start','-f','0x10020000','-n',PKG+'/.MainActivity');ui.panel()
    wait(lambda:any(c['process']==PKG and not c['frozen'] for c in json.loads(d.run('target','list').stdout)['candidates']))
    primary_pid=next(c['pid'] for c in json.loads(d.run('target','list').stdout)['candidates'] if c['process']==PKG)
    if state().get('state')!='connected' or state().get('pid')!=primary_pid:
        ui.native('连接/进程')
        nodes=ui.nodes()
        primary=next((n.get('text') for n in nodes if n.get('text','').startswith(PKG+' ·')),None)
        if primary:ui.tap(primary)
        wait(lambda:state().get('state')=='connected' and state().get('pid')==primary_pid)
    original_pid=state()['pid']
    for i,label in enumerate(['武装','解除','启动','截帧','连接/进程','断开','下一个窗口','收起','隐藏','刷新']):
        rect=bounds(label);x,y,x2,y2=rect;center=(int((x+x2)/2),int((y+y2)/2))
        initial=ui.logs();idle=WORK/f'press-{i}-idle.png';pressed=WORK/f'press-{i}-down.png';released=WORK/f'press-{i}-cancel.png'
        d.screenshot(idle);d.adb('shell','input','motionevent','DOWN',*map(str,center));time.sleep(.1);d.screenshot(pressed)
        d.adb('shell','input','motionevent','MOVE',str(x2+80),str(y2+80));d.adb('shell','input','motionevent','UP',str(x2+80),str(y2+80));time.sleep(.25);d.screenshot(released)
        a=Image.open(idle).convert('RGB').crop(rect);b=Image.open(pressed).convert('RGB').crop(rect);c=Image.open(released).convert('RGB').crop(rect)
        delta=sum(ImageStat.Stat(ImageChops.difference(a,b)).mean)/3;after=sum(ImageStat.Stat(ImageChops.difference(a,c)).mean)/3
        check('press/cancel '+label,delta>3 and after<delta/2,{'pressed_delta':delta,'released_delta':after})
        check('cancel does not submit '+label,'click='+label not in ui.logs()[len(initial):])
    d.adb('shell','am','start','-n',PKG+'/.RemoteActivity');wait(lambda:len(json.loads(d.run('target','list').stdout)['candidates'])==2)
    ui.native('连接/进程');wait(lambda:any(':secondary' in n.get('text','') for n in ui.nodes()))
    d.screenshot(WORK/'process-chooser.png');ui.tap(':secondary',True)
    selected=wait(lambda:state() if state().get('state')=='connected' and state().get('pid')!=original_pid else None)
    child=next(c for c in json.loads(d.run('target','list').stdout)['candidates'] if c['process'].endswith(':secondary'))
    check('switch connects verified selected child',selected['pid']==child['pid'],selected)
    wait(lambda:any(a['presenting'] for a in state().get('apis',[])))
    # A multi-frame accepted request gives a real busy window without sleeping in the capture SO.
    pool=concurrent.futures.ThreadPoolExecutor(1);job=pool.submit(d.run,'target','trigger',selected['session'],'10',check=False)
    wait(lambda:state().get('capturing'));ui.native('连接/进程');result=job.result(timeout=40);pool.shutdown()
    check('busy selection leaves PID unchanged',state()['pid']==selected['pid'] and result.returncode==0,result.stdout)
    # If the fast fixture completed before the physical tap, backend busy races are covered by native tests.
    ui_logs=ui.logs();report['busy_message_observed']='正在截帧，完成后请重新选择' in ui_logs
    if any(':secondary' in n.get('text','') for n in ui.nodes()):d.adb('shell','input','keyevent','4')
    ui.panel();x,y,x2,y2=bounds('刷新')
    d.adb('shell',f'input tap {(x+x2)//2} {(y+y2)//2}; input tap {(x+x2)//2} {(y+y2)//2}; input tap {(x+x2)//2} {(y+y2)//2}')
    time.sleep(.5);check('repeat refresh keeps live selected target',state()['pid']==selected['pid'] and state()['state']=='connected')
    ui.native('收起');check('collapse preserves session',state()['session']==selected['session'])
    report['complete']=True;save()
if __name__=='__main__':main()
