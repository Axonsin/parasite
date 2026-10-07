"""Fault acceptance on Android's real shell/native runtime, isolated from production state."""
import json, shlex, time
from pathlib import Path
from validate_release import Device
from release_spec import ROOT
WORK=ROOT/'local/repair-v0.7.0'; SB='/data/local/tmp/parasite-api4-faults'
def main():
 d=Device(); checks=[]
 def root(s,check=True):return d.root(s,check=check)
 def cmd(*args,check=True):return root('PATH='+SB+'/stubs:$PATH sh '+SB+'/module/bin/rdoc.sh '+' '.join(map(shlex.quote,args)),check)
 def test(name,value,detail=None):
  checks.append({'check':name,'passed':bool(value),'detail':detail});(WORK/'device-faults.json').write_text(json.dumps(checks,indent=2),encoding='utf8')
  assert value,(name,detail);print('PASS '+name,flush=True)
 root('test ! -e '+SB+' && mkdir -p '+SB+'/stubs '+SB+'/app/captures '+SB+'/state && cp -R /data/adb/modules/parasite '+SB+'/module')
 for path in (ROOT/'module').rglob('*.sh'):
  remote=SB+'/module/'+path.relative_to(ROOT/'module').as_posix()
  text=path.read_text(encoding='utf8').replace('/data/adb/parasite',SB+'/state').replace('/data/user/0/com.rdcparasite.console/files',SB+'/app').replace('/data/data/com.rdcparasite.console/files',SB+'/app').replace('/sdcard/',SB+'/storage/').replace('/data/media/0/',SB+'/lower/').replace('/data/adb/ksu/bin/resetprop',SB+'/stubs/resetprop').replace('/data/adb/magisk/resetprop',SB+'/stubs/resetprop').replace('PATH=/system/bin:/system/xbin:/data/adb/ksu/bin:$PATH','PATH='+SB+'/stubs:$PATH')
  d.write(remote,text)
 for name in ['getprop','settings','resetprop','setprop','chcon','chown','am','content','logcat','pidof']:
  d.write(SB+'/stubs/'+name,'#!/system/bin/sh\nexit 0\n')
 d.write(SB+'/stubs/pm','#!/system/bin/sh\necho package:'+SB+'/game/base.apk\n')
 root('chmod 755 '+SB+'/stubs/* && mkdir -p '+SB+'/game/lib/arm64 && printf previous > '+SB+'/game/lib/arm64/libVkLayer_Parasite.so')
 d.write(SB+'/state/config.sh',"targets='com.fixture.game'\ncollect=1\nagent=1\n")
 src=SB+'/storage/Android/media/com.fixture.game/files/RenderDoc/fault.rdc'
 root('mkdir -p '+shlex.quote(src.rsplit('/',1)[0])+' && dd if=/dev/zero of='+src+' bs=65536 count=8 2>/dev/null && touch -t 202001010000 '+src)
 cmd('capture','sync');cid=json.loads(cmd('status').stdout)['captures'][0]['capture_id']
 root('cp '+SB+'/module/bin/rdoc-capture '+SB+'/module/bin/copy-native')
 d.write(SB+'/module/bin/rdoc-capture','''#!/system/bin/sh
[ "$1" = copy ] || exit 1
while [ ! -f "$5" ]; do sleep 0.1; done
exit 130
''')
 root('chmod 755 '+SB+'/module/bin/rdoc-capture')
 def start(job):
  output=SB+'/app/captures/'+job+'.part';root('touch '+output)
  cmd('capture','export-start',cid,output,job)
  for _ in range(30):
   if root('test -f '+SB+'/state/export-jobs/'+job+'/copy.pid',False).returncode==0:break
   time.sleep(.1)
  return output
 start('aa11')
 cmd('collect','quick')
 test('mksh worker actually inherits source pin',root('test -f '+src,False).returncode==0 and cmd('capture','delete',cid,check=False).returncode!=0)
 cmd('capture','export-cancel','aa11')
 for _ in range(40):
  state=json.loads(cmd('capture','export-status','aa11').stdout)
  if state['state']!='copying':break
  time.sleep(.1)
 test('physical cancellation publishes terminal state',state['state']=='cancelled',state)
 start('bb22')
 pid=root('cat '+SB+'/state/export-jobs/bb22/worker.pid').stdout.split()[0]
 root('kill -9 '+pid);time.sleep(.2)
 state=json.loads(cmd('capture','export-status','bb22').stdout)
 test('worker death recovers error and releases inherited pin',state['state']=='error',state)
 test('source can be operated on after worker death',cmd('capture','delete',cid,check=False).returncode==0)
 # Native copy failures must not modify the source.
 root('dd if=/dev/zero of='+src+' bs=65536 count=8 2>/dev/null')
 before=d.hash(src)
 native='LD_LIBRARY_PATH='+SB+'/module/tools '+SB+'/module/bin/copy-native copy '+src+' '
 r=root(native+'/dev/full '+SB+'/progress.json '+SB+'/absent-cancel',False)
 test('physical ENOSPC reports failure and preserves source',r.returncode!=0 and 'No space left' in r.stdout+r.stderr and d.hash(src)==before,r.stdout+r.stderr)
 r=root(native+SB+'/app/captures/progress-fail.part '+SB+'/absent/progress.json '+SB+'/absent-cancel',False)
 test('native progress publication failure is reported',r.returncode!=0,r.stdout+r.stderr)
 r=root('exec 8>'+SB+'/fd.lock; '+SB+'/module/bin/rdoc-trigger --lock-fd 3 3>&8; /system/bin/flock -n 4 4>'+SB+'/fd.lock; echo $?',False)
 test('native fallback owns parent lock under mksh',r.stdout.strip()=='1',r.stdout+r.stderr)
 r=root('/system/bin/flock -n 4 4>'+SB+'/fd.lock; echo $?')
 test('process exit releases native fallback lock',r.stdout.strip()=='0')
 cmd('capture','sync');cid=json.loads(cmd('status').stdout)['captures'][0]['capture_id']
 start('cc33')
 # Uninstall on a sandbox exercises actual process cancellation and ordering.
 r=root('PATH='+SB+'/stubs:$PATH sh '+SB+'/module/uninstall.sh',False)
 test('physical uninstall cancels worker before removing state',r.returncode==0 and root('test ! -d '+SB+'/state',False).returncode==0,r.stdout+r.stderr)
 test('sandbox uninstall retains RDC',root('test -f '+src,False).returncode==0 and d.hash(src)==before)
 # A cleanup failure must leave the stop marker and configuration for retry.
 root('mkdir -p '+SB+'/state '+SB+'/game/lib/arm64 && printf layer > '+SB+'/game/lib/arm64/libVkLayer_Parasite.so')
 d.write(SB+'/state/config.sh',"targets='com.fixture.game'\n")
 d.write(SB+'/stubs/rm','#!/system/bin/sh\ncase "$*" in *libVkLayer_Parasite.so*) exit 1 ;; esac\nexec /system/bin/rm "$@"\n')
 root('chmod 755 '+SB+'/stubs/rm')
 r=root('PATH='+SB+'/stubs:$PATH sh '+SB+'/module/uninstall.sh',False)
 test('uninstall failure retains recovery state',r.returncode!=0 and root('test -f '+SB+'/state/config.sh -a -f '+SB+'/state/stopping',False).returncode==0,r.stdout+r.stderr)
 root('rm -f '+SB+'/stubs/rm')
 root('PATH='+SB+'/stubs:$PATH sh '+SB+'/module/uninstall.sh')
 test('uninstall can retry incomplete cleanup',root('test ! -d '+SB+'/state',False).returncode==0)
 # Only this isolated fixture tree is removed.
 root('rm -rf '+SB)
 print('FAULT ACCEPTANCE PASS',flush=True)
if __name__=='__main__':main()