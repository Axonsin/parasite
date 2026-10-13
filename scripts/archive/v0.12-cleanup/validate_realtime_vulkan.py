"""Three real Vulkan captures, correlating UI/broker elapsed time with SO logcat timestamps."""
import argparse,json,re,subprocess,time
from validate_release import Device,ROOT
from validate_live_overlay import UI
WORK=ROOT/'local/realtime-v0.10.0';PKG='com.studiobside.starMain'
def main():
    parser=argparse.ArgumentParser();parser.add_argument('--label',default='vulkan');args=parser.parse_args()
    label=args.label;assert re.fullmatch('vulkan(?:-steady)?',label)
    d=Device();u=UI(d);state=json.loads(d.run('target','status').stdout)
    assert state['state']=='connected' and state['package']==PKG
    assert any(a['driver']==8 and a['presenting'] and a['supported'] for a in state['apis'])
    report={'complete':False,'captures':[],'initial':state}
    path=WORK/(label+'-logcat.txt');output=path.open('w',encoding='utf8')
    stream=subprocess.Popen(d.command+['logcat','-v','epoch','-v','usec','-T','1','-s','renderdoc:I','ParasiteTiming:I','*:S'],stdout=output,stderr=subprocess.STDOUT)
    time.sleep(.2);seen=set()
    def save():(WORK/(label+'.json')).write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf8')
    try:
        for index in range(3):
            start_offset=len(path.read_text(encoding='utf8',errors='replace'));u.native('截帧');end=time.monotonic()+120
            while time.monotonic()<end:
                logs=path.read_text(encoding='utf8',errors='replace')[start_offset:]
                matches=re.findall(r'capture request=(\S+) started=(\d+) sent=([0-9.Ee+-]+) completed=([0-9.Ee+-]+) ready=(\d+)',logs)
                if matches and matches[-1][0] not in seen:break
                time.sleep(.05)
            else:raise AssertionError(d.run('target','status').stdout)
            identity,started,sent,completed,ready=matches[-1];seen.add(identity)
            receipt=json.loads(d.run('target','query',identity).stdout);assert receipt['code']==0
            clicks=list(map(int,re.findall(r'click=截帧 elapsed_ms=(\d+)',logs)));assert clicks
            beginnings=re.findall(r'(\d+\.\d+).*Starting capture',logs)
            endings=re.findall(r'(\d+\.\d+).*Finished capture, Frame (\d+)',logs)
            duration=re.findall(r'Captured Vulkan frame with ([0-9.]+) MB capture section in ([0-9.]+) seconds',logs)
            assert beginnings and endings and duration,'Missing production SO phase markers'
            row={'index':index+1,'request_id':identity,'click_ms':clicks[-1],'sent_ms':float(sent),'completed_ms':float(completed),'ready_ms':int(ready),'receipt':receipt,
                 'so_start_unix_ms':float(beginnings[-1])*1000,'so_end_frame_unix_ms':float(endings[-1][0])*1000,'so_frame':int(endings[-1][1]),'so_capture_section_mb':float(duration[-1][0]),'so_reported_capture_seconds':float(duration[-1][1])}
            row['click_to_send_ms']=row['sent_ms']-row['click_ms'];row['complete_to_ready_ms']=row['ready_ms']-row['completed_ms']
            row['send_to_so_start_ms']=row['so_start_unix_ms']-receipt['sent_unix_ms']
            row['so_start_to_end_frame_ms']=row['so_end_frame_unix_ms']-row['so_start_unix_ms']
            row['so_start_elapsed_ms']=receipt['sent_elapsed_ms']+row['send_to_so_start_ms']
            report['captures'].append(row);save();d.screenshot(WORK/f'{label}-capture-{index+1}.png')
            print('VULKAN',index+1,row['click_to_send_ms'],row['send_to_so_start_ms'],row['so_start_to_end_frame_ms'],row['complete_to_ready_ms'],flush=True)
    finally:stream.terminate();stream.wait(timeout=5);output.close()
    d.run('capture','sync',timeout=660);caps=json.loads(d.run('capture','index').stdout)
    for row in report['captures']:
        name=row['receipt']['capture'].rsplit('/',1)[-1]
        capture=next(c for c in caps if c['name']==name and c['package']==PKG)
        row['artifact']=capture;row['sha256']=d.hash(capture['path'])
        assert capture['size']>1024
    report['pure_so_preparation_available']=False
    report['so_phase_note']='Starting capture 到 Finished capture 包含 GPU 准备与一帧工作；当前 release SO 没有 Attempting capture 调试标记，不能单独精确拆出纯准备时间。'
    report['complete']=True;save();print('VULKAN THREE PASS',flush=True)
if __name__=='__main__':main()
