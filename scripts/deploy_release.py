"""Stage/verify a complete module before installing the matching signed APK and activating API 4."""
import datetime, hashlib, json, shlex, time, zipfile
from pathlib import Path
from validate_release import Device, APP
from release_spec import ROOT, release_spec
WORK=ROOT/'local'/('repair-'+release_spec()['module_version'])

def quiesce_upgrade(d):
 # The App is force-stopped and admission/agent are stopped before this function.
 records=[]
 for folder in ['/data/adb/parasite/export-jobs','/data/user/0/'+APP+'/files/captures/exports']:
  pattern='state.json' if folder.startswith('/data/adb/') else '*.json'
  listing=d.root('find '+shlex.quote(folder)+' -type f -name '+shlex.quote(pattern)+' 2>/dev/null',check=False).stdout.splitlines()
  for path in listing:
   record=json.loads(d.root('cat '+shlex.quote(path)).stdout)
   records.append({'path':path,'record':record})
 (WORK/'upgrade-task-state.json').write_text(json.dumps(records,ensure_ascii=False,indent=2),encoding='utf8')
 for item in records:
  path=item['path'];record=item['record']
  if record.get('state') in ('done','error','cancelled'):continue
  folder=path.rsplit('/',1)[0]
  if path.startswith('/data/adb/parasite/export-jobs/'):
   d.root('touch '+shlex.quote(folder+'/cancel'))
   for name,pattern in [('worker.pid','rdoc-export-worker.sh'),('copy.pid','rdoc-capture')]:
    fields=d.root('cat '+shlex.quote(folder+'/'+name),check=False).stdout.split()
    if not fields or not fields[0].isdigit():continue
    pid=fields[0]
    def owned():
     stat=d.root('cat /proc/'+pid+'/stat',check=False).stdout
     if not stat:return False
     start=stat.rsplit(') ',1)[-1].split()[19]
     command=d.root('cat /proc/'+pid+'/cmdline',check=False).stdout.replace('\x00',' ')
     return pattern in command and folder in command and (len(fields)<2 or fields[1]==start)
    for _ in range(10):
     if not owned():break
     time.sleep(.1)
    if owned():d.root('kill '+pid,check=False)
    for _ in range(20):
     if not owned():break
     time.sleep(.1)
    if owned():d.root('kill -9 '+pid,check=False)
    assert not owned(),'Upgrade worker did not stop: '+pid
  record['state']='error';record['error']='升级中止，请重新选择文件导出';record['code']=-1
  owner=d.root('stat -c %u:%g '+shlex.quote(path)).stdout.strip()
  context=d.root('ls -Zd '+shlex.quote(path)).stdout.split()[0]
  d.write(path,json.dumps(record,ensure_ascii=False))
  d.root('chown '+owner+' '+shlex.quote(path)+' && chmod 660 '+shlex.quote(path)+' && chcon '+context+' '+shlex.quote(path))

def main():
 WORK.mkdir(parents=True,exist_ok=True)
 d=Device(); spec=release_spec(); bundle=ROOT/'local'/spec['module_zip']
 stage=WORK/'module-stage'; stage.mkdir(exist_ok=True)
 hashes={}
 with zipfile.ZipFile(bundle) as z:
  assert not any('.til' in n or n.startswith('src/') for n in z.namelist())
  for n in z.namelist():
   if n.endswith('/'): continue
   assert '..' not in Path(n).parts and not n.startswith('/')
   z.extract(n,stage); hashes[n]=hashlib.sha256(z.read(n)).hexdigest()
 remote='/data/local/tmp/parasite-api4-stage-'+datetime.datetime.now().strftime('%H%M%S'); old='/data/local/tmp/parasite-old-runtime'
 d.adb('shell','am','force-stop',APP)
 d.root('touch /data/adb/parasite/stopping')
 d.run('agent','stop')
 d.run('disarm')
 quiesce_upgrade(d)
 d.root('rm -f /data/user/0/'+APP+'/files/parasite_req /data/user/0/'+APP+'/files/parasite_res /data/user/0/'+APP+'/files/parasite_res.tmp')
 d.root('test ! -e '+remote)
 previous=old if d.root('test -e '+old,check=False).returncode else '/data/local/tmp/parasite-rejected-api4-'+datetime.datetime.now().strftime('%H%M%S')
 d.adb('push',str(stage),remote,timeout=180)
 for n,h in hashes.items(): assert d.hash(remote+'/'+n)==h,n
 report={'expected':spec,'files':hashes,'staged_verified':True,'activated':False,'timestamp':datetime.datetime.now().isoformat()}
 (WORK/'deployment.json').write_text(json.dumps(report,indent=2),encoding='utf-8')
 d.adb('install','-r',str(ROOT/'app/build/app/outputs/flutter-apk/app-release.apk'),timeout=180)
 d.root('chmod 755 '+remote+'/*.sh '+remote+'/bin/* && mv /data/adb/modules/parasite '+previous+' && mv '+remote+' /data/adb/modules/parasite && rm -f /data/adb/parasite/stopping')
 d.run('agent','start')
 state=d.status(); assert state['api']==spec['api'] and state['module']['version']==spec['module_version']
 report['activated']=True; report['status']=state
 (WORK/'deployment.json').write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf-8')
 # Reclaim older staging and displaced trees now that this deploy is verified. The tree
 # this run displaced is the newest of its family, so keep_recovery=1 leaves the undo path
 # for the deploy that just landed while the accumulated ones go.
 import clean_device
 try:
  count,freed=clean_device.clean(d,keep_recovery=1)
  if count: print('clean: reclaimed '+str(count)+' leftovers',flush=True)
 except Exception as error:
  print('clean: skipped ('+str(error)+')',flush=True)
 print('DEPLOY PASS: staged module verified; matching APK/API activated; captures='+str(len(state['captures'])),flush=True)

if __name__=='__main__': main()
