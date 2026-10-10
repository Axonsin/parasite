"""30 physical overlay captures with phase timing and background work."""
import concurrent.futures,json,re,time,uuid,subprocess
from validate_release import Device,ROOT,PRIVATE
from validate_live_overlay import UI

WORK=ROOT/'local/realtime-v0.10.0'
def percentile(values,p=.95):return sorted(values)[min(len(values)-1,int(len(values)*p))]
def main():
    d=Device();ui=UI(d);report={'captures':[],'background':[],'complete':False}
    def save():(WORK/'timing.json').write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf8')
    # Background full scan/status and logcat subscription are active throughout this run.
    pool=concurrent.futures.ThreadPoolExecutor(max_workers=3)
    scan=pool.submit(d.run,'capture','sync',check=False)
    diagnostic=pool.submit(d.run,'status',check=False)
    log_path=WORK/'timing-logcat.txt'; log_file=log_path.open('w',encoding='utf8')
    log_stream=subprocess.Popen(d.command+['logcat','-v','threadtime','-s','ParasiteTiming:I','*:S'],stdout=log_file,stderr=subprocess.STDOUT)
    time.sleep(.2)
    seen=set(re.findall(r'capture request=(\S+)',log_path.read_text(encoding='utf8',errors='replace')))
    try:
        for index in range(30):
            ui.native('截帧')
            end=time.monotonic()+10
            while time.monotonic()<end:
                logs=log_path.read_text(encoding='utf8',errors='replace')
                matches=re.findall(r'capture request=(\S+) started=(\d+) sent=([0-9.Ee+-]+) completed=([0-9.Ee+-]+) ready=(\d+)',logs)
                fresh=[row for row in matches if row[0] not in seen]
                if fresh:
                    id,started,sent,completed,ready=fresh[-1]
                    clicks=[int(value) for value in re.findall(r'click=截帧 elapsed_ms=(\d+)',logs) if int(value)<=int(started)]
                    assert clicks,'Missing physical click timestamp'
                    row={'index':index,'id':id,'submit_started_ms':int(started),'click_ms':max(clicks),'sent_ms':float(sent),'completed_ms':float(completed),'ready_ms':int(ready)}
                    row['click_to_send_ms']=row['sent_ms']-row['click_ms'];row['complete_to_ready_ms']=row['ready_ms']-row['completed_ms']
                    report['captures'].append(row);seen.add(id);save();print('CAPTURE',index+1,row['click_to_send_ms'],row['complete_to_ready_ms'],flush=True);break
                time.sleep(.03)
            else:raise AssertionError('Capture did not complete; '+d.run('target','status').stdout)
            if index==4:
                # Real thumbnail and copy jobs on a test-owned fixture file.
                caps=json.loads(d.run('capture','list').stdout)
                samples=[c for c in caps if c['package']=='com.rdcparasite.fixture.multiwindow']
                originals=[c for c in caps if c['package']!='com.rdcparasite.fixture.multiwindow']
                sample=samples[0];exported=max(originals,key=lambda c:c['size']) if originals else samples[1]
                report['export_job_id']=uuid.uuid4().hex
                report['reader_sources']={'thumbnail':sample,'export':exported}
                target=PRIVATE+'/realtime-acceptance';d.root('mkdir -p '+target+'; touch '+target+'/thumb.jpg '+target+'/export.rdc')
                thumb=pool.submit(d.run,'capture','thumbnail',sample['capture_id'],target+'/thumb.jpg',check=False)
                export=pool.submit(d.run,'capture','export-start',exported['capture_id'],target+'/export.rdc',report['export_job_id'],check=False)
        for name,job in [('scan',scan),('diagnostic',diagnostic),('thumbnail',thumb),('export',export)]:
            result=job.result(timeout=90);report['background'].append({'name':name,'code':result.returncode,'output':result.stdout,'error':result.stderr})
            assert result.returncode == 0, (name, result.stdout, result.stderr)
    finally:
        log_stream.terminate();log_stream.wait(timeout=5);log_file.close()
        pool.shutdown()
    job=json.loads(d.run('capture','export-status',report['export_job_id']).stdout)
    assert job['state']=='done',job
    assert job['sha256']==d.hash(report['reader_sources']['export']['path'])==d.hash(PRIVATE+'/realtime-acceptance/export.rdc')
    report['export_final']=job
    report['click_to_send_p95_ms']=percentile([c['click_to_send_ms'] for c in report['captures']])
    report['complete_to_ready_p95_ms']=percentile([c['complete_to_ready_ms'] for c in report['captures']])
    report['complete']=True;save()
    d.screenshot(WORK/'after-30-captures.png')
    print('P95',report['click_to_send_p95_ms'],report['complete_to_ready_p95_ms'],flush=True)
    assert report['click_to_send_p95_ms']<=100
    assert report['complete_to_ready_p95_ms']<=200
if __name__=='__main__':main()
