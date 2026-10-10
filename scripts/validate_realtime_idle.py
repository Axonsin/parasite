"""Idle 1/5/15 minutes, lock/resume and broker recovery during a slow legacy request."""
import json,time,concurrent.futures
from validate_release import Device,ROOT,APP
from validate_live_overlay import UI
WORK=ROOT/'local/realtime-v0.10.0'
def main():
    d=Device();ui=UI(d);report={'checks':[],'complete':False}
    def save():(WORK/'idle.json').write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf8')
    def state():return json.loads(d.run('target','status').stdout)
    def check(name,value,detail):
        report['checks'].append({'name':name,'passed':bool(value),'detail':detail});save();print(('PASS ' if value else 'FAIL ')+name,flush=True);assert value,detail
    initial=state();assert initial['state']=='connected' and not initial['capturing']
    process=next(c['process'] for c in json.loads(d.run('target','list').stdout)['candidates'] if c['pid']==initial['pid'])
    activity='.RemoteActivity' if process.endswith(':secondary') else '.MainActivity'
    d.adb('shell','am','start','-n','com.rdcparasite.fixture.multiwindow/'+activity)
    time.sleep(1)
    started=time.monotonic();report['started_at']=time.time();save()
    for elapsed in (60,300,900):
        while time.monotonic()-started<elapsed:time.sleep(min(1,elapsed-(time.monotonic()-started)))
        current=state();check(f'idle {elapsed//60} minutes',current['state']=='connected' and current['session']==initial['session'],current)
    d.adb('shell','input','keyevent','223');locked=time.monotonic();time.sleep(60)
    during=state();report['lock_snapshot']=during;d.adb('shell','input','keyevent','224');d.adb('shell','wm','dismiss-keyguard')
    resumed=time.monotonic();d.adb('shell','am','start','-n','com.rdcparasite.fixture.multiwindow/'+activity)
    while time.monotonic()-resumed<5:
        current=state()
        if current['state']=='connected' and not current.get('target_frozen'):break
        time.sleep(.1)
    check('screen resume within 5 seconds',current['state']=='connected',{'recovery_seconds':time.monotonic()-resumed,'state':current})
    # Freeze only the test process, never change Android's global freezer policy.
    group=d.root('cat /proc/'+str(initial['pid'])+'/cgroup').stdout.split('0::',1)[1].splitlines()[0]
    assert group.startswith('/uid_') and '/pid_'+str(initial['pid']) in group
    freezer='/sys/fs/cgroup'+group+'/cgroup.freeze'
    freeze_start=time.monotonic()
    try:
        d.root('echo 1 > '+freezer)
        time.sleep(12)
        frozen=state();check('frozen target is reported explicitly',frozen.get('target_frozen') and frozen['state']=='disconnected',frozen)
        session=frozen['session'];time.sleep(3)
        still=state();check('frozen target does not repeatedly reconnect',still['session']==session and still.get('target_frozen'),still)
    finally:d.root('echo 0 > '+freezer)
    resumed=time.monotonic()
    while time.monotonic()-resumed<5:
        current=state()
        if current['state']=='connected' and not current.get('target_frozen'):break
        time.sleep(.05)
    check('unfrozen target reconnects within 5 seconds',current['state']=='connected' and current['pid']==initial['pid'],{'recovery_seconds':time.monotonic()-resumed,'state':current})
    # Killing the broker while a full diagnostic runs must not wait for the legacy request queue.
    pool=concurrent.futures.ThreadPoolExecutor(1);slow=pool.submit(d.run,'status',check=False)
    recorded=d.root('cat /data/adb/parasite/realtime.pid').stdout.split();assert len(recorded)==2
    old=recorded[0];start=time.monotonic();d.root('kill -KILL '+old)
    while time.monotonic()-start<5:
        marker=d.root('cat /data/adb/parasite/realtime.pid',check=False).stdout.split()
        if marker and marker[0]!=old:break
        time.sleep(.05)
    check('broker recovers during diagnostic within 5 seconds',bool(marker) and marker[0]!=old,{'recovery_seconds':time.monotonic()-start,'pid':marker})
    slow.result(timeout=60);pool.shutdown();ui.panel();ui.native('刷新');time.sleep(.5)
    check('refresh preserves selected target after broker restart',state()['pid']==initial['pid'] and state()['state']=='connected',state())
    worker=d.root('cat /data/adb/parasite/target-control/worker.pid').stdout.split()
    before=state()['session'];start=time.monotonic();d.root('kill -TERM '+worker[0])
    while time.monotonic()-start<5:
        current=state()
        if current['state']=='connected' and current['session']!=before:break
        time.sleep(.05)
    check('same verified target reconnects after controller exit',current['state']=='connected' and current['pid']==initial['pid'] and current['session']!=before,{'recovery_seconds':time.monotonic()-start,'state':current})
    d.screenshot(WORK/'idle-restored.png');ui.native('收起');report['complete']=True;save()
if __name__=='__main__':main()
