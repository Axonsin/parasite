"""Deploy the coordinated realtime release after a lossless baseline backup."""
import hashlib,json,shlex,zipfile
from pathlib import Path
from validate_release import Device,ROOT,APP,SH
from release_spec import release_spec

WORK=ROOT/'local/realtime-v0.10.0'
def main():
    d=Device();spec=release_spec();baseline=json.loads((WORK/'baseline.json').read_text(encoding='utf8'))
    assert (WORK/'rollback.apk').is_file() and (WORK/'rollback-module-data.tar').is_file()
    stage=WORK/'module-stage';stage.mkdir(exist_ok=True);hashes={}
    with zipfile.ZipFile(ROOT/'local'/spec['module_zip']) as z:
        for name in z.namelist():
            if name.endswith('/'):continue
            assert '..' not in Path(name).parts and not name.startswith('/')
            z.extract(name,stage);hashes[name]=hashlib.sha256(z.read(name)).hexdigest()
    remote='/data/local/tmp/parasite-realtime-stage';old='/data/local/tmp/parasite-before-realtime'
    assert d.root('test ! -e '+old,check=False).returncode==0,'Previous checkout already exists; do not replace it'
    d.adb('shell','am','force-stop',APP)
    d.root('touch /data/adb/parasite/stopping');d.run('agent','stop');d.run('disarm')
    d.adb('push',str(stage),remote,timeout=180)
    for name,digest in hashes.items():assert d.hash(remote+'/'+name)==digest,name
    d.adb('install','-r',str(ROOT/'app/build/app/outputs/flutter-apk/app-release.apk'),timeout=180)
    d.root('chmod 755 '+remote+'/*.sh '+remote+'/bin/* && mv /data/adb/modules/parasite '+old+' && mv '+remote+' /data/adb/modules/parasite && rm -f /data/adb/parasite/stopping')
    d.root('LAYER_LEGACY_MODULE='+shlex.quote(old)+' sh '+SH+' layer migrate')
    d.run('agent','start');d.adb('shell','am','start','-n',APP+'/.MainActivity')
    state=d.status()
    assert state['api']==4 and state['capabilities']['realtime_control']
    assert state['layer']['sha256']==baseline['status']['layer']['sha256']
    (WORK/'deployment.json').write_text(json.dumps({'versions':spec,'hashes':hashes,'state':state,'capture_so_unchanged':True},ensure_ascii=False,indent=2),encoding='utf8')
    print('DEPLOY PASS',spec,flush=True)
if __name__=='__main__':main()
