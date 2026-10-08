"""Stop the real agent while its initial sync waits on a controlled operation lock."""
import concurrent.futures,json,time,shlex
from pathlib import Path
from validate_release import Device
from release_spec import ROOT
WORK=ROOT/'local/live-v0.8.0'
def main():
 d=Device();checks=[];report={'passed':False,'checks':checks};marker='/data/local/tmp/parasite-live-lock-owner'
 def check(name,value,detail=None):
  checks.append({'check':name,'passed':bool(value),'detail':detail});(WORK/'agent-device-validation.json').write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf8');print(('PASS ' if value else 'FAIL ')+name,flush=True);assert value,detail
 d.run('agent','stop');d.root('rm -f '+marker)
 command='. /data/adb/modules/parasite/bin/rdoc-locks.sh; exec 8>/data/adb/parasite/operation.lock; MODDIR=/data/adb/modules/parasite; lock_fd 8 || exit 1; echo $$ $(process_start $$) > '+marker+'; sleep 20'
 owner=None
 with concurrent.futures.ThreadPoolExecutor() as pool:
  blocker=pool.submit(d.root,command,check=False,timeout=40)
  try:
   end=time.monotonic()+5
   while time.monotonic()<end:
    value=d.root('cat '+marker,check=False).stdout.split()
    if len(value)==2:owner=value;break
    time.sleep(.05)
   check('controlled independent operation lock is held',owner is not None)
   d.run('agent','start')
   agent=d.root('cat /data/adb/parasite/agent.pid').stdout.split()[0]
   children=[line.split()[0] for line in d.root('ps -A -o PID,PPID,ARGS').stdout.splitlines() if len(line.split())>2 and line.split()[1]==agent and line.strip().endswith('sh /data/adb/modules/parasite/bin/rdoc.sh capture sync')]
   check('actual initial sync is waiting as an agent child',len(children)==1,children)
   start=time.monotonic();result=d.run('agent','stop',check=False);elapsed=time.monotonic()-start
   check('stop finishes before the independent lock is released',result.returncode==0 and not blocker.done() and elapsed<10,{'seconds':elapsed,'output':result.stdout})
   check('sync worker is reaped and agent PID record removed',d.root('test ! -e /proc/'+children[0]+' && test ! -e /data/adb/parasite/agent.pid',check=False).returncode==0)
   report['passed']=True
  finally:
   if owner:d.root('. /data/adb/modules/parasite/bin/rdoc-locks.sh; process_matches '+owner[0]+' '+owner[1]+' parasite-live-lock-owner && kill '+owner[0],check=False)
   blocker.result();d.root('rm -f '+marker);d.run('agent','start')
   (WORK/'agent-device-validation.json').write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf8')
if __name__=='__main__':main()
