"""Verify artifact refresh shows background progress without hiding the existing list."""
import json,time
from validate_release import Device,ROOT,APP
from validate_live_overlay import UI

WORK=ROOT/'local/realtime-v0.10.0'

def main():
    d=Device();u=UI(d);baseline=json.loads((WORK/'baseline.json').read_text(encoding='utf8'))
    d.adb('shell','am','start','-n',APP+'/.MainActivity')
    end=time.monotonic()+30
    while time.monotonic()<end:
        if any('API 4' in n.get('content-desc','') for n in u.nodes()):break
        time.sleep(.2)
    u.tap('产物',True)
    d.adb('shell','input','swipe','1500','380','1500','1200','650')
    report={'complete':False,'observed':[]};end=time.monotonic()+100;seen_running=False
    while time.monotonic()<end:
        nodes=u.nodes()
        messages=[n.get('text','') or n.get('content-desc','') for n in nodes]
        progress=[s for s in messages if '后台同步' in s]
        if progress:
            assert any('20 个产物' in s for s in messages),messages
            assert any(n.get('content-desc','').startswith('更多操作 ') and n.get('clickable')=='true' for n in nodes)
            report['observed'].append({'progress':progress,'list_retained':True})
            if any('排队' in s or '正在后台同步' in s or '准备后台同步' in s for s in progress) and not seen_running:
                d.screenshot(WORK/'sync-progress.png');seen_running=True
            if any('后台同步完成' in s for s in progress):
                d.screenshot(WORK/'sync-complete.png');break
        time.sleep(.2)
    else:raise AssertionError(report)
    assert seen_running,report
    assert set(baseline['capture_hashes'])=={c['capture_id'] for c in json.loads(d.run('capture','index').stdout)}
    report['complete']=True
    (WORK/'sync-ui.json').write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf8')
    print('ARTIFACT PROGRESS AND RETAINED 20 ITEM LIST PASS',flush=True)

if __name__=='__main__':main()
