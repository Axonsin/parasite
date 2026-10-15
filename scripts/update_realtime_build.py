"""Install a rebuilt API 4 App/controller without changing target configuration or capture SO."""
import hashlib,json,uuid
from validate_release import Device,ROOT,APP

def main():
    d=Device();work=ROOT/'local/realtime-v0.10.0'
    assert (work/'rollback.apk').is_file() and (work/'rollback-module-data.tar').is_file()
    live=json.loads(d.run('target','status').stdout)
    assert not live.get('capturing'), 'Wait for the accepted capture to finish before upgrading'
    d.adb('shell','am','force-stop',APP)
    d.root('touch /data/adb/parasite/stopping');d.run('agent','stop')
    staging=work/'update';staging.mkdir(exist_ok=True)
    for f in (ROOT/'module/bin').glob('*'):
        if f.is_file():
            (staging/f.name).write_bytes(f.read_bytes().replace(b'\r\n',b'\n') if f.suffix=='.sh' else f.read_bytes())
    remote='/data/local/tmp/parasite-realtime-update-'+uuid.uuid4().hex
    d.adb('push',str(staging),remote)
    d.root('cp '+remote+'/* /data/adb/modules/parasite/bin/ && chmod 755 /data/adb/modules/parasite/bin/* && rm -f /data/adb/parasite/stopping')
    d.adb('install','-r',str(ROOT/'app/build/app/outputs/flutter-apk/app-release.apk'))
    d.run('agent','start');d.adb('shell','am','start','-n',APP+'/.MainActivity')
    hashes={f.name:hashlib.sha256(f.read_bytes()).hexdigest() for f in staging.glob('*')}
    assert all(d.hash('/data/adb/modules/parasite/bin/'+name)==digest for name,digest in hashes.items())
    (work/'installed-build.json').write_text(json.dumps({'hashes':hashes,'apk_sha256':hashlib.sha256((ROOT/'app/build/app/outputs/flutter-apk/app-release.apk').read_bytes()).hexdigest()},indent=2),encoding='utf8')
    # The staging dir is consumed by the copy above; reclaim it and any older leftovers.
    import clean_device
    try:
        count,freed=clean_device.clean(d,keep_recovery=1)
        if count:print('clean: reclaimed '+str(count)+' leftovers',flush=True)
    except Exception as error:
        print('clean: skipped ('+str(error)+')',flush=True)
    print('UPDATE PASS',flush=True)
if __name__=='__main__':main()
