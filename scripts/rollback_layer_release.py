"""Verify or restore the pre-v0.9 module/config and same-signature versionCode 5 APK."""
import argparse,hashlib,json,shlex,uuid
from pathlib import Path
from validate_release import Device,APP
ROOT=Path(__file__).resolve().parents[1]
HERE=Path(__file__).resolve().parent
def digest(path):
 with path.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--apply',action='store_true');p.add_argument('--device',default='HA29QMVJ');p.add_argument('--bundle',type=Path,default=HERE if (HERE/'rollback-manifest.json').exists() else ROOT/'local/layer-v0.9.0');a=p.parse_args();w=a.bundle.resolve()
 manifest=json.loads((w/'rollback-manifest.json').read_text(encoding='utf8'));b=json.loads((w/'baseline.json').read_text(encoding='utf8'))
 for name,sha in manifest['files'].items():assert digest(w/name)==sha,name
 captures=json.loads(Path(b['backup']+'/captures/manifest.json').read_text(encoding='utf8'))
 assert captures['complete'] and captures['actual_count']==captures['expected_count']
 for record in captures['files']:assert digest(Path(record['backup']))==record['sha256']
 print('ROLLBACK VERIFIED: v0.8.0 / code5 APK, archive and RDC backup',flush=True)
 if not a.apply:return
 d=Device(a.device);remote='/data/local/tmp/parasite-layer-baseline.tar'
 if d.root('test -f '+remote,check=False).returncode or d.hash(remote)!=manifest['files']['device-baseline.tar']:d.adb('push',str(w/'device-baseline.tar'),remote,timeout=300)
 d.adb('shell','am','force-stop',APP);d.root('touch /data/adb/parasite/stopping');d.run('agent','stop');d.run('disarm')
 recovery='/data/local/tmp/parasite-layer-rollback-'+uuid.uuid4().hex
 d.root('test ! -e '+recovery+' && mkdir '+recovery+' && mv /data/adb/modules/parasite '+recovery+'/runtime && mv /data/adb/parasite '+recovery+'/state && tar -xf '+remote+' -C /',timeout=300)
 for prop,value in b['props'].items():d.root('/data/adb/ksu/bin/resetprop '+shlex.quote(prop)+' '+shlex.quote(value))
 for key,value in b['settings'].items():d.root('settings '+('delete global '+key if value in ('null','') else 'put global '+key+' '+shlex.quote(value)))
 d.root('rm -f /data/user/0/'+APP+'/files/parasite_req /data/user/0/'+APP+'/files/parasite_res')
 d.adb('install','-r',str(w/'rollback-v0.8.0-code5.apk'),timeout=180)
 d.run('agent','start' if b['status']['agent']['running'] else 'stop')
 state=d.status();assert state['module']['version']=='v0.8.0' and state['api']==4
 assert d.root('cat /data/adb/parasite/config.sh').stdout==b['config']
 for record in captures['files']:assert d.hash(record['source'])==record['sha256']
 for path,sha in b['downloads'].items():assert d.hash(path)==sha,path
 (w/'rollback-validation.json').write_text(json.dumps({'passed':True,'recovery':recovery,'status':state},ensure_ascii=False,indent=2),encoding='utf8')
 print('ROLLBACK APPLY PASS: baseline App/module/config, RDC and Download hashes retained',flush=True)
if __name__=='__main__':main()
