"""Drive the App's actual artifact menu and verify the FilesActivity directory browser."""
import json,time,re
from validate_release import Device,ROOT,APP
from validate_live_overlay import UI
WORK=ROOT/'local/realtime-v0.10.0'
def main():
    d=Device();u=UI(d);u.native('收起');d.adb('shell','am','start','-n',APP+'/.MainActivity');time.sleep(1)
    u.tap('产物',True)
    end=time.monotonic()+10
    while time.monotonic()<end:
        more=next((n.get('content-desc','') for n in u.nodes() if n.get('content-desc','').startswith('更多操作 ')),None)
        if more:break
        time.sleep(.1)
    assert more
    u.tap(more);u.tap('打开所在文件夹');time.sleep(.5)
    nodes=u.nodes();activity=d.adb('shell','dumpsys','activity','activities').stdout
    resumed=re.findall(r'topResumedActivity=.*|mResumedActivity:.*',activity)
    assert any('com.android.documentsui/.files.FilesActivity' in line for line in resumed),resumed
    assert not any('使用此文件夹' in n.get('text','') or '使用此文件夹' in n.get('content-desc','') for n in nodes)
    assert any('RenderDoc' in n.get('text','') for n in nodes)
    d.screenshot(WORK/'folder-final.png')
    (WORK/'folder-final.json').write_text(json.dumps({'complete':True,'artifact_menu':more,'activity':resumed,'nodes':nodes,'permission_picker_absent':True},ensure_ascii=False,indent=2),encoding='utf8')
    print('REAL FOLDER BROWSER PASS',flush=True)
if __name__=='__main__':main()
