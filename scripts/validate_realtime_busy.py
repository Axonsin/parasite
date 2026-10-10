"""Hold the test process briefly to observe real capture-busy feedback and row cancellation."""
import json,re,time
from PIL import Image,ImageChops,ImageStat
from validate_release import Device,ROOT
from validate_live_overlay import UI
WORK=ROOT/'local/realtime-v0.10.0'
def main():
    d=Device();u=UI(d);before=json.loads(d.run('target','status').stdout)
    pid=before['pid'];candidate=next(c for c in json.loads(d.run('target','list').stdout)['candidates'] if c['pid']==pid)
    assert candidate['package']=='com.rdcparasite.fixture.multiwindow' and not candidate['frozen']
    report={'complete':False,'pid':pid}
    def save():(WORK/'busy-final.json').write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf8')
    try:
        d.root('kill -STOP '+str(pid))
        u.native('截帧');u.native('连接/进程')
        assert '正在截帧，完成后请重新选择' in u.logs()
        d.screenshot(WORK/'busy-final.png')
        report['busy_switch_reason']=True
        u.native('截帧')
        assert '正在执行操作，完成后请重新截帧' in u.logs()
        report['duplicate_capture_reason']=True
        assert json.loads(d.run('target','status').stdout)['pid']==pid
    finally:d.root('kill -CONT '+str(pid))
    end=time.monotonic()+15
    while time.monotonic()<end:
        live=json.loads(d.run('target','status').stdout)
        if not live['capturing']:break
        time.sleep(.1)
    assert not live['capturing']
    u.native('连接/进程')
    rows=[n for n in u.nodes() if n.get('text','').startswith('com.rdcparasite.fixture.multiwindow')]
    assert len(rows)==2
    report['rows']=[]
    for index,row in enumerate(rows):
        bounds=tuple(map(int,re.findall(r'\d+',row['bounds'])));x,y,x2,y2=bounds
        idle=WORK/f'row-final-{index}-idle.png';down=WORK/f'row-final-{index}-down.png';cancel=WORK/f'row-final-{index}-cancel.png'
        d.screenshot(idle);d.adb('shell','input','motionevent','DOWN',str((x+x2)//2),str((y+y2)//2));time.sleep(.1);d.screenshot(down)
        d.adb('shell','input','motionevent','MOVE',str(x2+80),str(y2+80));d.adb('shell','input','motionevent','UP',str(x2+80),str(y2+80));time.sleep(.3);d.screenshot(cancel)
        def difference(a,b):return sum(ImageStat.Stat(ImageChops.difference(Image.open(a).convert('RGB').crop(bounds),Image.open(b).convert('RGB').crop(bounds))).mean)/3
        pressed=difference(idle,down);released=difference(idle,cancel)
        assert pressed>3 and released<pressed/2
        report['rows'].append({'process':row['text'],'pressed_delta':pressed,'released_delta':released})
    d.adb('shell','input','keyevent','4') # Dismiss the verified chooser, not the target Activity.
    assert json.loads(d.run('target','status').stdout)['session']==before['session']
    report['complete']=True;save();print('BUSY AND BOTH ROWS PASS',flush=True)
if __name__=='__main__':main()
