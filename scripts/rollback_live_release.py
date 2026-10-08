"""Verify/apply the v0.7.0 baseline saved before live target control. Preserves public RDCs."""
import argparse,datetime,hashlib,json,shlex,uuid
from pathlib import Path
from validate_release import Device,APP
ROOT=Path(__file__).resolve().parents[1]
def digest(path):
 with path.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--apply',action='store_true');p.add_argument('--device',default='HA29QMVJ')
 p.add_argument('--bundle',type=Path,default=ROOT if (ROOT/'rollback-manifest.json').is_file() else ROOT/'local/live-v0.8.0');args=p.parse_args();w=args.bundle.resolve()
 prepared=json.loads((w/'rollback-manifest.json').read_text(encoding='utf8'));baseline=json.loads((w/'baseline.json').read_text(encoding='utf8'))
 for name,sha in prepared['files'].items():assert digest(w/name)==sha,name
 manifest=json.loads(Path(baseline['backup']+'/captures/manifest.json').read_text(encoding='utf8'))
 assert manifest['complete'] and not manifest['empty']
 for file in manifest['files']:assert digest(Path(file['backup']))==file['sha256']
 print('ROLLBACK CHECK PASS: v0.7.0 / API 4 / same-signature code4 APK and original RDCs verified',flush=True)
 if not args.apply:return
 d=Device(args.device);remote='/data/local/tmp/parasite-live-v07-baseline.tar'
 if d.root('test -f '+remote,check=False).returncode or d.hash(remote)!=prepared['files']['device-baseline.tar']:
  d.adb('push',str(w/'device-baseline.tar'),remote,timeout=300)
 d.adb('shell','am','force-stop',APP);d.root('touch /data/adb/parasite/stopping');d.run('agent','stop');d.run('disarm')
 d.root('. /data/adb/modules/parasite/bin/rdoc-locks.sh; for j in /data/adb/parasite/export-jobs/*; do [ -d "$j" ] || continue; touch "$j/cancel"; for record in worker.pid copy.pid; do if pid_record_alive "$j/$record" rdoc-; then stop_process_tree "$_pr_pid" "$_pr_start" || exit 1; count=0; while pid_record_alive "$j/$record" rdoc-; do count=$((count+1)); [ "$count" -lt 50 ] || exit 1; sleep 0.1; done; fi; done; done')
 recovery='/data/local/tmp/parasite-live-rollback-'+uuid.uuid4().hex
 d.root('test ! -e '+recovery+' && mkdir '+recovery+' && mv /data/adb/modules/parasite '+recovery+'/runtime && mv /data/adb/parasite '+recovery+'/state && tar -xf '+remote+' -C /',timeout=300)
 for prop,value in baseline['props'].items():d.root('/data/adb/ksu/bin/resetprop '+shlex.quote(prop)+' '+shlex.quote(value))
 for key,value in baseline['settings'].items():d.root('settings '+('delete global '+key if value in ('null','') else 'put global '+key+' '+shlex.quote(value)))
 d.root('rm -f /data/user/0/'+APP+'/files/parasite_req /data/user/0/'+APP+'/files/parasite_res')
 d.adb('install','-r',str(w/'rollback-v0.7.0-code4.apk'),timeout=180)
 d.run('agent','start' if baseline['status']['agent']['running'] else 'stop')
 status=d.status();assert status['api']==4 and status['module']['version']=='v0.7.0'
 assert d.root('cat /data/adb/parasite/config.sh').stdout==baseline['config']
 for file in manifest['files']:assert d.hash(file['source'])==file['sha256']
 (w/'rollback-validation.json').write_text(json.dumps({'passed':True,'recovery':recovery,'status':status},ensure_ascii=False,indent=2),encoding='utf8')
 print('ROLLBACK APPLY PASS: baseline App/module/config restored and four original RDC hashes retained')
if __name__=='__main__':main()
