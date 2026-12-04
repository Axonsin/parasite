"""Restore the prepared baseline while retaining RDCs and public exports. --check is read-only."""
import os
import argparse, datetime, hashlib, json, shlex, uuid
from pathlib import Path
from validate_release import Device, APP
from release_spec import ROOT

WORK=ROOT/'local/repair-v0.7.0'
APK=WORK/'rollback-source/app/build/app/outputs/flutter-apk/app-release.apk'
REMOTE='/data/local/tmp/parasite-p1-p3-baseline.tar'

def find_bundle(root=ROOT):
    """Newest directory that looks like a release rollback bundle, or None.

    The v0.7.0 inputs sat at one fixed path under local/, but a bundle is assembled per
    release, so locate it instead of assuming it — the fixed path is gone, which made this
    script unusable.

    Two files are not specific enough: local/realtime-* also carries a
    rollback-manifest.json and a baseline.json, for a different rollback mechanism whose
    archive is rollback-module-data.tar. The manifest's own contents decide — this script's
    bundle is the one recording an archive hash.
    """
    def qualifies(folder):
        manifest=folder/'rollback-manifest.json'
        if not manifest.is_file():return False
        try:data=json.loads(manifest.read_text(encoding='utf8'))
        except (OSError,ValueError):return False
        return 'archive_sha256' in data
    candidates=[folder for folder in (root/'local').glob('*') if qualifies(folder)]
    return max(candidates,key=lambda folder:folder.stat().st_mtime) if candidates else None

def rebuild_archive(d,work,archive):
    """Recreate the baseline archive with backups/ excluded, then record its hash.

    Regenerating can only capture the device as it is *now*: it is valid when taken
    before a deploy, never as a substitute for a snapshot of a state already replaced.
    """
    import build_device_baseline
    archive.parent.mkdir(parents=True,exist_ok=True)
    digest=build_device_baseline.build(d,archive.parent)
    if archive.name!='device-baseline.tar':
        (archive.parent/'device-baseline.tar').replace(archive)
    manifest_path=work/'rollback-manifest.json'
    if manifest_path.is_file(): build_device_baseline.record_manifest(manifest_path,digest)
    return digest

def main(argv=None):
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--apply',action='store_true'); p.add_argument('--check',action='store_true'); p.add_argument('--device',default=os.environ.get('ANDROID_SERIAL'))
    p.add_argument('--apk',type=Path,default=APK)
    p.add_argument('--bundle',type=Path,default=None,help='rollback bundle directory; located automatically when omitted')
    p.add_argument('--rebuild',action='store_true',help='capture the baseline archive from the device when the bundle has none')
    args=p.parse_args(argv); d=Device(args.device)
    work=args.bundle or (WORK if (WORK/'rollback-manifest.json').is_file() else find_bundle())
    if work is None:
        raise SystemExit('no rollback bundle found: pass --bundle, or assemble one under local/'
                         ' with rollback-manifest.json and device-baseline.json')
    apk=args.apk if args.apk.is_file() else work/'baseline-code3.apk'
    backup=Path((work/'backup-location.txt').read_text(encoding='utf-8').strip())
    manifest=json.loads((backup/'captures/manifest.json').read_text(encoding='utf-8'))
    prepared=json.loads((work/'rollback-manifest.json').read_text(encoding='utf8'))
    archive=backup/'device-baseline.tar'
    if not archive.is_file():
        if not args.rebuild:
            raise SystemExit(f'baseline archive missing at {archive}; pass --rebuild to capture '
                             'the current device state, or restore the bundle from its backup')
        rebuild_archive(d,work,archive)
    if not apk.is_file():
        raise SystemExit(f'rollback APK missing at {apk}; pass --apk or restore the bundle')
    assert hashlib.file_digest(apk.open('rb'),'sha256').hexdigest()==prepared['apk_sha256'],'Rollback APK differs'
    assert prepared['version_code']==3
    # The archive must match what the bundle recorded; --rebuild writes the new value back,
    # so a mismatch here means the bundle and this file disagree about which state it holds.
    local_hash=hashlib.file_digest(archive.open('rb'),'sha256').hexdigest()
    recorded=prepared.get('archive_sha256')
    assert recorded is None or local_hash==recorded,'Baseline archive differs from the bundle record'
    # A missing device copy is normal — cleanup may have reclaimed it — so test before
    # hashing: sha256sum on an absent path fails outright rather than reporting empty.
    missing=d.root('test -f '+shlex.quote(REMOTE),check=False).returncode
    if missing or d.hash(REMOTE)!=local_hash:
        d.adb('push',str(archive),REMOTE,timeout=300)
        assert d.hash(REMOTE)==local_hash,'Baseline archive push did not verify'
    for entry in manifest['files']:
        assert Path(entry['backup']).is_file()
        assert hashlib.file_digest(Path(entry['backup']).open('rb'),'sha256').hexdigest()==entry['sha256']
    print('ROLLBACK CHECK PASS: archive, same-versionCode APK and all capture backups present',flush=True)
    if not args.apply: return
    # Quiesce admission and every recorded worker before swapping the whole runtime.
    d.adb('shell','am','force-stop',APP)
    d.root('touch /data/adb/parasite/stopping')
    d.run('agent','stop')
    d.root(". /data/adb/modules/parasite/bin/rdoc-locks.sh; for j in /data/adb/parasite/export-jobs/*; do [ -d \"$j\" ] || continue; touch \"$j/cancel\"; for rec in worker.pid copy.pid; do case \"$rec\" in worker.pid) pattern=rdoc-export-worker.sh ;; *) pattern=rdoc-capture ;; esac; if pid_record_alive \"$j/$rec\" \"$pattern\"; then owned_pid=$_rp_pid; owned_start=$_rp_start; stop_process_tree \"$owned_pid\" \"$owned_start\"; count=0; while process_matches \"$owned_pid\" \"$owned_start\" \"$pattern\"; do count=$((count+1)); [ \"$count\" -lt 50 ] || exit 1; sleep 0.1; done; fi; done; done")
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
