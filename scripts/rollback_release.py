"""Restore the prepared baseline while retaining RDCs and public exports. --check is read-only."""
import argparse, datetime, hashlib, json, shlex, shutil, uuid
from pathlib import Path
from validate_release import Device, APP, SH
from release_spec import ROOT

WORK=ROOT/'local/repair-v0.7.0'
APK=WORK/'rollback-source/app/build/app/outputs/flutter-apk/app-release.apk'
BASELINE=WORK/'device-baseline.json'
REMOTE='/data/local/tmp/parasite-p1-p3-baseline.tar'

def main(argv=None):
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--apply',action='store_true'); p.add_argument('--check',action='store_true'); p.add_argument('--device',default='HA29QMVJ')
    p.add_argument('--apk',type=Path,default=APK); p.add_argument('--baseline',type=Path,default=BASELINE)
    args=p.parse_args(argv); d=Device(args.device)
    backup=Path((WORK/'backup-location.txt').read_text(encoding='utf-8').strip())
    manifest=json.loads((backup/'captures/manifest.json').read_text(encoding='utf-8'))
    assert args.apk.is_file() and args.baseline.is_file()
    prepared=json.loads((WORK/'rollback-manifest.json').read_text(encoding='utf8'))
    assert hashlib.file_digest(args.apk.open('rb'),'sha256').hexdigest()==prepared['apk_sha256'],'Rollback APK differs'
    assert prepared['version_code']==3
    archive=backup/'device-baseline.tar'; assert archive.is_file()
    local_hash=hashlib.file_digest(archive.open('rb'),'sha256').hexdigest()
    assert local_hash==prepared['archive_sha256']==d.hash(REMOTE),'Baseline archive differs'
    for entry in manifest['files']:
        assert Path(entry['backup']).is_file()
        assert hashlib.file_digest(Path(entry['backup']).open('rb'),'sha256').hexdigest()==entry['sha256']
    print('ROLLBACK CHECK PASS: archive, same-versionCode APK and all capture backups present',flush=True)
    if not args.apply: return
    # Quiesce admission and every recorded worker before swapping the whole runtime.
    d.adb('shell','am','force-stop',APP)
    d.root('touch /data/adb/parasite/stopping')
    d.run('agent','stop')
    d.root(". /data/adb/modules/parasite/bin/rdoc-locks.sh; for j in /data/adb/parasite/export-jobs/*; do [ -d \"$j\" ] || continue; touch \"$j/cancel\"; for rec in worker.pid copy.pid; do case \"$rec\" in worker.pid) pattern=rdoc-export-worker.sh ;; *) pattern=rdoc-capture ;; esac; if pid_record_alive \"$j/$rec\" \"$pattern\"; then owned_pid=$_pr_pid; owned_start=$_pr_start; stop_process_tree \"$owned_pid\" \"$owned_start\"; count=0; while process_matches \"$owned_pid\" \"$owned_start\" \"$pattern\"; do count=$((count+1)); [ \"$count\" -lt 50 ] || exit 1; sleep 0.1; done; fi; done; done")
    d.run('disarm')
    # Restore original locations from independently checked backups if migration changed them.
    for entry in manifest['files']:
        result=d.root('test -f '+shlex.quote(entry['source']),check=False)
        if result.returncode or d.hash(entry['source'])!=entry['sha256']:
            temporary='/data/local/tmp/parasite-rollback-capture.rdc'
            d.adb('push',str(entry['backup']),temporary)
            d.root('mkdir -p '+shlex.quote(str(Path(entry['source']).parent).replace('\\','/'))+' && cp '+temporary+' '+shlex.quote(entry['source']))
            assert d.hash(entry['source'])==entry['sha256']
    recovery='/data/local/tmp/parasite-rollback-'+datetime.datetime.now().strftime('%Y%m%d-%H%M%S')+'-'+uuid.uuid4().hex[:8]
    d.root('test ! -e '+recovery+'-runtime && test ! -e '+recovery+'-state && mv /data/adb/modules/parasite '+recovery+'-runtime && mv /data/adb/parasite '+recovery+'-state && tar -xf '+REMOTE+' -C /')
    for key,value in prepared['properties'].items():
        d.root('/data/adb/ksu/bin/resetprop '+shlex.quote(key)+' '+shlex.quote(value))
    for key,value in prepared['settings'].items():
        d.root('settings '+('delete global '+key if value in ('null','') else 'put global '+key+' '+shlex.quote(value)))
    (WORK/'rollback-last.json').write_text(json.dumps({'saved_runtime':recovery+'-runtime','saved_state':recovery+'-state'},indent=2),encoding='utf8')
    d.root('rm -f /data/user/0/'+APP+'/files/parasite_req /data/user/0/'+APP+'/files/parasite_res /data/user/0/'+APP+'/files/parasite_res.tmp')
    d.adb('install','-r',str(args.apk),timeout=180)
    d.run('agent','start')
    status=json.loads(d.run('status').stdout)
    assert status['api']==3 and not status['armed']
    for entry in manifest['files']: assert d.hash(entry['source'])==entry['sha256']
    print('ROLLBACK APPLY PASS: baseline runtime/App restored; original captures verified')

if __name__=='__main__': main()
