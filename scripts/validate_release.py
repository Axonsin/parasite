"""Current API/device acceptance. Versions come from source; destructive checks use named fixtures only."""
import argparse
import os
import base64
import datetime
import hashlib
import json
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import time
import tempfile
import uuid
from release_spec import ROOT, release_spec, canonical_component

SH='/data/adb/modules/parasite/bin/rdoc.sh'
APP='com.rdcparasite.console'
COLLECT='/sdcard/Android/media/'+APP+'/files/RenderDoc'
PRIVATE='/data/user/0/'+APP+'/files/captures'

class Device:
    def __init__(self,serial=None,adb=None):
        binary=adb or shutil.which('adb') or r'C:\Program Files\ADB\platform-tools\adb.exe'
        self.command=[binary]+(['-s',serial] if serial else [])
    def adb(self,*args,check=True,timeout=180):
        result=subprocess.run(self.command+list(args),capture_output=True,encoding='utf-8',errors='replace',timeout=timeout)
        if check and result.returncode: raise RuntimeError(result.stdout+result.stderr)
        return result
    def root(self,command,check=True,timeout=180):
        return self.adb('shell','su -c '+shlex.quote(command),check=check,timeout=timeout)
    def run(self,*args,check=True,timeout=180):
        return self.root('sh '+SH+' '+' '.join(map(shlex.quote,args)),check=check,timeout=timeout)
    def status(self): return json.loads(self.run('status').stdout)
    def write(self,path,value):
        encoded=base64.b64encode(value.encode()).decode()
        if len(encoded)>8000:
            remote='/data/local/tmp/parasite-write-'+uuid.uuid4().hex
            with tempfile.TemporaryDirectory() as folder:
                local=Path(folder)/'payload'; local.write_bytes(value.encode())
                self.adb('push',str(local),remote)
                try:
                    return self.root('cat '+shlex.quote(remote)+' > '+shlex.quote(path+'.tmp')+' && mv -f '+shlex.quote(path+'.tmp')+' '+shlex.quote(path))
                finally: self.root('rm -f '+shlex.quote(remote),check=False)
        return self.root("printf %s '"+encoded+"' | base64 -d > "+shlex.quote(path+'.tmp')+' && mv -f '+shlex.quote(path+'.tmp')+' '+shlex.quote(path))
    def hash(self,path): return self.root('sha256sum '+shlex.quote(path)).stdout.split()[0]
    def screenshot(self,path):
        remote='/data/local/tmp/parasite-acceptance.png'
        self.adb('shell','screencap','-p',remote)
        self.adb('pull',remote,str(path))

PROPS=['ro.force.debuggable','debug.gles.layers','debug.vulkan.layers','debug.rdoc.IGNORE_LAYERS',
       'debug.rdoc.injectfrom','debug.rdoc.foreigndestroy','debug.rdoc.capturenow','debug.rdoc.overlay']
SETTINGS=['enable_gpu_debug_layers','gpu_debug_app','gpu_debug_layer_app','gpu_debug_layers','gpu_debug_layers_gles']

def snapshot(device):
    return {'config':device.root('cat /data/adb/parasite/config.sh').stdout,
            'props':{key:device.root('getprop '+key).stdout.strip() for key in PROPS},
            'settings':{key:device.root('settings get global '+key).stdout.strip() for key in SETTINGS},
            'status':device.status()}

def restore(device,before):
    device.run('disarm',before['status']['config']['active_target'])
    device.write('/data/adb/parasite/config.sh',before['config'])
    if before['status']['armed']: device.run('arm')
    for key,value in before['props'].items():
        device.root('/data/adb/ksu/bin/resetprop '+shlex.quote(key)+' '+shlex.quote(value))
    for key,value in before['settings'].items():
        device.root('settings '+('delete global '+key if value in ('null','') else 'put global '+key+' '+shlex.quote(value)))
    device.run('agent','start' if before['status']['agent']['running'] else 'stop')


def make_check(checks,publish,key='check',named=False):
    """Shared acceptance check: record, persist, print PASS/FAIL, then assert.

    Variants kept as parameters instead of being unified: report key ('check' vs 'name')
    and the assertion payload (detail vs (name,detail)).
    """
    def check(name,value,detail=None):
        checks.append({key:name,'passed':bool(value),'detail':detail});publish()
        print(('PASS ' if value else 'FAIL ')+name,flush=True)
        assert value,((name,detail) if named else detail)
    return check

def make_wait(seconds,interval=.4,detail=None):
    """Shared poll loop. `detail(value)` builds the timeout AssertionError payload;
    the default message is 'wait timed out' when detail is omitted."""
    def wait(predicate,override=None):
        end=time.monotonic()+(seconds if override is None else override);value=None
        while time.monotonic()<end:
            value=predicate()
            if value:return value
            time.sleep(interval)
        raise AssertionError(detail(value) if detail else 'wait timed out')
    return wait

def make_publish(path,report):
    """Shared report persistence for the physical acceptance scripts."""
    def publish():path.write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf8')
    return publish


def main(argv=None):
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--device',default=None); parser.add_argument('--adb')
    parser.add_argument('--output',default=str(ROOT/'local'/('repair-'+release_spec()['module_version'])/'device-validation.json'))
    parser.add_argument('--exercise',action='store_true'); parser.add_argument('--real-capture',action='store_true')
    args=parser.parse_args(argv)
    device=Device(args.device,args.adb); expected=release_spec()
    output=Path(args.output).resolve(); output.parent.mkdir(parents=True,exist_ok=True)
    report={'device':args.device,'date':datetime.datetime.now().astimezone().isoformat(),'expected':expected,'checks':[],'complete':False}
    def publish(): output.write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf-8')
    def check(name,value,detail=None):
        report['checks'].append({'check':name,'passed':bool(value),'detail':detail}); publish()
        if not value: raise AssertionError(name+': '+str(detail))
        print('PASS '+name,flush=True)
    original_ids=set(); fixture_ids=set(); parts=[]; fixture_paths=[]; before=None
    try:
        status=device.status(); report['initial']=status
        check('coordinated module/API version',status['api']==expected['api'] and status['module']['version']==expected['module_version'])
        package=device.adb('shell','dumpsys','package',APP).stdout
        check('installed App version and Android 26 support', 'versionName='+expected['app_version'] in package and
              re.search(r'versionCode='+str(expected['app_version_code'])+r'\b',package) and 'minSdk=26' in package)
        check('original package retained',APP in package)
        component=device.root('cmd package resolve-activity --brief '+APP).stdout.strip().splitlines()[-1]
        check('canonical main Activity',canonical_component(component)==expected['activity'],component)
        check('capture identities are present and unique',all(re.fullmatch('[a-f0-9]{32}',c['capture_id']) for c in status['captures']) and
              len({c['capture_id'] for c in status['captures']})==len(status['captures']))
        layer=hashlib.sha256((ROOT/'tools/libVkLayer_GLES_RenderDoc_patched.so').read_bytes()).hexdigest()
        check('capture SO unchanged and matches runtime',status['layer']['sha256']==layer)
        if not args.exercise:
            report['complete']=True; publish(); return
        before=snapshot(device); report['before']=before
        check('acceptance starts from disarmed baseline',not before['status']['armed'])
        original_ids={c['capture_id'] for c in status['captures']}
        original_hashes={c['capture_id']:device.hash(c['path']) for c in status['captures']}
        report['original_hashes']=original_hashes
        name='parasite_accept_'+datetime.datetime.now().strftime('%Y%m%d_%H%M%S')+'.rdc'
        target=status['config']['active_target']; source=status['captures'][0]['path']
        folders=[COLLECT,'/sdcard/Android/media/'+target+'/files/RenderDoc','/sdcard/Android/data/'+target+'/files/RenderDoc']
        for folder in folders:
            path=folder+'/'+name
            fixture_paths.append(path)
            device.root('mkdir -p '+shlex.quote(folder)+' && test ! -e '+shlex.quote(path)+' && cp '+shlex.quote(source)+' '+shlex.quote(path)+' && touch -t 202001010000 '+shlex.quote(path))
        device.run('capture','sync')
        captures=[c for c in device.status()['captures'] if c['name']==name]
        fixture_ids={c['capture_id'] for c in captures}; report['fixture_ids']=sorted(fixture_ids)
        check('physical same-name same-content identities',len(fixture_ids)==3 and len({device.hash(c['path']) for c in captures})==1)
        device.run('collect','quick')
        captures=[c for c in device.status()['captures'] if c['capture_id'] in fixture_ids]
        check('physical lossless flat collection',len(captures)==3 and len({c['storage_name'] for c in captures})==3 and all(c['location']=='collected' for c in captures))
        check('unknown legacy source is preserved',any(c['package']=='' and c['origin']=='legacy' for c in captures))
        selected=captures[0]
        unique='c0'+datetime.datetime.now().strftime('%Y%m%d%H%M%S')
        part=PRIVATE+'/acceptance/'+unique+'.part'; parts.append(part)
        image=PRIVATE+'/acceptance/'+unique+'.jpg'; parts.append(image)
        device.root('mkdir -p '+shlex.quote(PRIVATE+'/acceptance')+' && touch '+shlex.quote(part)+' '+shlex.quote(image))
        device.run('capture','thumbnail',selected['capture_id'],image)
        check('physical capture-ID thumbnail',int(device.root('stat -c %s '+shlex.quote(image)).stdout)>100)
        job=json.loads(device.run('capture','export-start',selected['capture_id'],part,unique).stdout)['job']
        for _ in range(80):
            state=json.loads(device.run('capture','export-status',job).stdout)
            if state['state']!='copying': break
            time.sleep(.25)
        report['root_export']=state
        check('physical export preserves source hash',state['state']=='done' and state['sha256']==device.hash(selected['path'])==device.hash(part))
        device.run('capture','delete',selected['capture_id']); fixture_ids.remove(selected['capture_id'])
        check('physical delete only targets one ID',len([c for c in device.status()['captures'] if c['name']==name])==2)
        # Kernel locks arbitrate concurrent lifecycle entry points on the real device.
        device.root('for n in 1 2 3 4; do sh '+SH+' agent start >/dev/null 2>&1 & done; wait')
        agents=[line for line in device.root('ps -A -o PID,ARGS').stdout.splitlines() if line.strip().endswith('sh /data/adb/modules/parasite/bin/rdoc-agent.sh')]
        check('physical concurrent start keeps one agent',len(agents)==1,agents)
        if args.real_capture:
            armed=json.loads(device.run('control','arm').stdout)
            check('physical arm verifies actual deployment',armed['code']==0 and armed['state']['armed'])
            device.run('launch'); time.sleep(15)
            report['trigger']=device.run('trigger','1','socket',check=False,timeout=status['config']['trigger_wait']+40).stdout
            device.run('capture','sync')
            current=device.status()
            new=[c for c in current['captures'] if c['capture_id'] not in original_ids|fixture_ids]
            fixture_ids.update(c['capture_id'] for c in new)
            check('physical new frame from current target',bool(new) and ('CAPTURE ' in report['trigger'] or '"code":0,' in report['trigger']),report['trigger'])
            report['real_captures']=new
            device.run('disarm',before['status']['config']['active_target'])
        report['complete']=True
    finally:
        if before is not None:
            for identity in fixture_ids: device.run('capture','delete',identity,check=False)
            for path in parts+fixture_paths: device.root('rm -f '+shlex.quote(path),check=False)
            restore(device,before)
            final=device.status(); report['final']=final
            report['config_restored']=device.root('cat /data/adb/parasite/config.sh').stdout==before['config']
            preserved={c['capture_id']:device.hash(c['path']) for c in final['captures'] if c['capture_id'] in original_ids}
            report['original_hashes_preserved']=preserved==report['original_hashes']
            check('physical original RDC/config/state preservation',report['config_restored'] and report['original_hashes_preserved'] and
                  final['armed']==before['status']['armed'] and final['config']==before['status']['config'])
        publish()

if __name__=='__main__': main()