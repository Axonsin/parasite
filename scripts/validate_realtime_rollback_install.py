"""Rehearse only rollback APK replacement, retaining current module, configuration and App data."""
import json,time,hashlib
from validate_release import Device,ROOT,APP
WORK=ROOT/'local/realtime-v0.10.0'
def main():
    d=Device();state=json.loads(d.run('target','status').stdout);assert not state.get('capturing')
    controller=d.hash('/data/adb/modules/parasite/bin/rdoc-control');config=d.root('cat /data/adb/parasite/config.sh').stdout
    d.adb('shell','am','force-stop',APP)
    remote='/data/local/tmp/parasite-rollback-apk-rehearsal';d.root('mkdir -p '+remote+' && chown 2000:2000 '+remote+' && chmod 700 '+remote)
    report={'complete':False}
    try:
        d.adb('push',str(WORK/'rollback.apk'),remote+'/original.apk')
        original=d.root('pm install -r -d '+remote+'/original.apk',check=False)
        report['original_downgrade']={'code':original.returncode,'stdout':original.stdout,'stderr':original.stderr}
        if original.returncode:
            assert 'INSTALL_FAILED_VERSION_DOWNGRADE' in original.stdout+original.stderr
            d.adb('install','-r',str(WORK/'rollback-compatible.apk'))
            report['used_compatible']=True
        else:report['used_compatible']=False
        package=d.adb('shell','dumpsys','package',APP).stdout;assert 'versionName=0.5.0' in package
        installed=d.adb('shell','pm','path',APP).stdout.splitlines()[0].removeprefix('package:')
        expected=WORK/('rollback-compatible.apk' if report['used_compatible'] else 'rollback.apk')
        assert d.hash(installed)==hashlib.sha256(expected.read_bytes()).hexdigest()
        report['rollback_installed_hash']=d.hash(installed)
    finally:
        apk=ROOT/'app/build/app/outputs/flutter-apk/app-release.apk';d.adb('install','-r',str(apk))
        installed=d.adb('shell','pm','path',APP).stdout.splitlines()[0].removeprefix('package:')
        assert d.hash(installed)==hashlib.sha256(apk.read_bytes()).hexdigest()
        assert d.hash('/data/adb/modules/parasite/bin/rdoc-control')==controller
        assert d.root('cat /data/adb/parasite/config.sh').stdout==config
        d.adb('shell','am','start','-n',APP+'/.MainActivity')
    report['complete']=True;report['production_data_not_uninstalled']=True
    (WORK/'rollback-install.json').write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf8');print('ROLLBACK APK ROUND TRIP PASS',flush=True)
if __name__=='__main__':main()
