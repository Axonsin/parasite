"""Check/apply the original App/module/config backup; preserve public RDCs and all new logs."""
import argparse,hashlib,json,os,shlex,tarfile,uuid
from pathlib import Path
from validate_release import Device,APP,ROOT

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    here=Path(__file__).resolve().parent
    parser.add_argument('--bundle',type=Path,default=here if (here/'rollback-manifest.json').exists() else ROOT/'local/realtime-v0.10.0')
    parser.add_argument('--device',default=os.environ.get('ANDROID_SERIAL'));parser.add_argument('--apply',action='store_true')
    args=parser.parse_args();folder=args.bundle.resolve()
    manifest=json.loads((folder/'rollback-manifest.json').read_text(encoding='utf8'))
    baseline=json.loads((folder/'baseline.json').read_text(encoding='utf8'))
    for name,digest in manifest['files'].items():
        assert Path(name).name==name
        assert hashlib.sha256((folder/name).read_bytes()).hexdigest()==digest,name
    with tarfile.open(folder/'rollback-module-data.tar') as archive:
        for entry in archive:
            assert '..' not in Path(entry.name).parts and not entry.name.startswith('/')
            assert entry.name.startswith(('data/adb/modules/parasite','data/adb/parasite'))
    print('ROLLBACK CHECK PASS: original APK, module/data archive and capture hash manifest',flush=True)
    if not args.apply:return
    d=Device(args.device);live=json.loads(d.run('target','status').stdout)
    assert not live.get('capturing'), 'Wait for the accepted capture to finish'
    # Install first: a rejected production downgrade must leave the current module/data intact.
    remote='/data/local/tmp/parasite-realtime-rollback-'+uuid.uuid4().hex
    d.root('mkdir '+remote+' && chown 2000:2000 '+remote+' && chmod 700 '+remote);d.adb('push',str(folder/'rollback.apk'),remote+'/original.apk')
    assert d.hash(remote+'/original.apk')==manifest['files']['rollback.apk']
    d.adb('shell','am','force-stop',APP)
    result=d.root('pm install -r -d '+remote+'/original.apk',check=False)
    if result.returncode and 'INSTALL_FAILED_VERSION_DOWNGRADE' in result.stdout+result.stderr:
        d.adb('push',str(folder/'rollback-compatible.apk'),remote+'/compatible.apk')
        assert d.hash(remote+'/compatible.apk')==manifest['files']['rollback-compatible.apk']
        result=d.root('pm install -r '+remote+'/compatible.apk',check=False)
    assert result.returncode==0 and 'Success' in result.stdout, 'Original APK downgrade rejected; current module/data retained: '+result.stdout+result.stderr
    d.root('touch /data/adb/parasite/stopping');d.run('agent','stop');d.run('disarm')
    d.adb('push',str(folder/'rollback-module-data.tar'),remote+'/original.tar')
    assert d.hash(remote+'/original.tar')==manifest['files']['rollback-module-data.tar']
    d.root('mkdir '+remote+'/previous && mv /data/adb/modules/parasite '+remote+'/previous/module && mv /data/adb/parasite '+remote+'/previous/data && tar -xf '+remote+'/original.tar -C /')
    # Keep post-upgrade daily history at the normal location as well as in the recovery snapshot.
    d.root('if [ -d '+remote+'/previous/data/logs ]; then mkdir -p /data/adb/parasite/logs; cp -n '+remote+'/previous/data/logs/* /data/adb/parasite/logs/; fi')
    for key,value in baseline['props'].items():d.root('/data/adb/ksu/bin/resetprop '+shlex.quote(key)+' '+shlex.quote(value))
    for key,value in baseline['settings'].items():d.root('settings '+('delete global '+key if value in ('','null') else 'put global '+key+' '+shlex.quote(value)))
    d.run('agent','start' if baseline['status']['agent']['running'] else 'stop')
    status=d.status();assert status['module']['version']==baseline['status']['module']['version']
    assert d.root('cat /data/adb/parasite/config.sh').stdout==baseline['config']
    caps={c['capture_id']:c for c in status['captures']}
    for identity,digest in baseline['capture_hashes'].items():assert d.hash(caps[identity]['path'])==digest,identity
    (folder/'rollback-validation.json').write_text(json.dumps({'passed':True,'recovery':remote,'state':status},ensure_ascii=False,indent=2),encoding='utf8')
    print('ROLLBACK APPLY PASS: original App/module/config and original RDC hashes restored',flush=True)
if __name__=='__main__':main()
